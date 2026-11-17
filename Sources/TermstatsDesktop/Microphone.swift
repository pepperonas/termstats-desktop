import AVFoundation
import CoreAudio
import DesktopCore
import Foundation

/// Opens the microphone while an audio view runs and feeds the core.
///
/// Threading (the core's contract: no `ts_feed_audio` may run or follow `ts_free`): the tap's
/// closure holds an `AudioFeed`, and the feed holds the bridge - so the bridge cannot be freed
/// while a tap can still call it, whoever else lets go of it. `stop()` is synchronous: it removes
/// the tap and stops the engine (or stops the debug signal and waits for its queue), THEN closes
/// the feed, then drops it.
///
/// Permission (`MicrophoneDecision`, tested): asked at most once per run; denied/restricted, a
/// missing device or a process without a usage description (the bare binary) never listen -
/// the core's audio panels say why, the dashboard keeps running.
@MainActor
final class Microphone {
    static let usageKey = "NSMicrophoneUsageDescription"

    private let bridge: CoreBridge
    private var engine: AVAudioEngine?
    private var fake: FakeAudioSource?
    private var feed: AudioFeed?
    private var configObserver: NSObjectProtocol?
    private var statsTimer: DispatchSourceTimer?
    /// A permission request was made this run: never again.
    private var asked = false
    /// Started for this device (whatever the outcome); nil when stopped.
    private var activeFor: String??
    private var lastOutcome = ""
    /// The device the engine was started for: `.some(uid)` explicit, `.some(nil)` the system
    /// default; nil while off or while the answer depends on the permission (not on devices).
    private var effective: String??
    /// The last start (or a given-up restart) found no usable input: a device change retries.
    private var noDevice = false
    /// `AVAudioEngineConfigurationChange` restarts: at most 3 a minute, then it stays stopped.
    private var budget = RestartBudget()
    /// What the core's audio panels were last told (nil before the first start).
    private(set) var shownState: AudioState?
    /// Sound arrives (the engine or the debug signal runs). The tick policy draws at the audio
    /// frame rate only then; `onLiveChange` reports a change (asynchronously, never re-entrant).
    var isLive: Bool { engine != nil || fake != nil }
    var onLiveChange: (() -> Void)?
    private var reportedLive = false

    /// Debug signal instead of the microphone: `TSD_FAKE_AUDIO=<bpm>`, only with `TSD_LOG=1`.
    static let fakeBPM: Double? = {
        let env = ProcessInfo.processInfo.environment
        guard env["TSD_LOG"] == "1", let raw = env["TSD_FAKE_AUDIO"], let bpm = Double(raw), bpm >= 30, bpm <= 300
        else { return nil }
        return bpm
    }()

    init(bridge: CoreBridge) {
        self.bridge = bridge
    }

    /// Called after every plan: opens or closes the microphone; a new device restarts it. Nothing
    /// happens when it already is in the wanted state - no retry loop on a failure.
    func set(wanted: Bool, deviceUID: String?) {
        defer { reportLive() }
        if !wanted {
            if activeFor != nil { stop() }
            return
        }
        if let current = activeFor, current == deviceUID { return }
        if activeFor != nil { stop() }
        start(deviceUID: deviceUID)
    }

    /// The permission may have been granted in System Settings since the panels said "no
    /// permission": one status read, and a start when it is granted now. Called on events only
    /// (menu or settings window opened, unlock, session active, app active) - no timer, no loop.
    func recheckPermission() {
        guard Self.fakeBPM == nil, Self.hasUsage, let uid = activeFor,
              MicrophoneDecision.recheck(active: true, lastShown: shownState, permission: Self.permission())
        else { return }
        Ticker.note("microphone: access was granted meanwhile, starting")
        stop()
        start(deviceUID: uid)
        reportLive()
    }

    private func show(_ state: AudioState) {
        shownState = state
        bridge.setAudioState(state)
    }

    private func reportLive() {
        guard isLive != reportedLive else { return }
        reportedLive = isLive
        Ticker.note("microphone: \(isLive ? "live" : "not live")")
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.onLiveChange?() } }
    }

    func start(deviceUID: String?) {
        activeFor = .some(deviceUID)
        if let bpm = Self.fakeBPM {
            startFake(bpm: bpm)
            return
        }
        let hasUsage = Self.hasUsage
        // Without a usage description nothing audio-related is touched at all, not even TCC's status.
        // A stored device that is not connected is never selected explicitly: the system default,
        // and `devicesChanged` picks the stored one up again when it is plugged in.
        let explicit = hasUsage ? InputDeviceChoice.explicit(stored: deviceUID, connected: AudioDevices.inputs().map(\.uid)) : nil
        if hasUsage, let deviceUID, explicit == nil {
            outcome("microphone: input device \(deviceUID) not connected, using the system default")
        }
        let device = hasUsage ? (explicit.flatMap(AudioDevices.inputDevice(uid:)) ?? AudioDevices.defaultInput()) : nil
        let permission = hasUsage ? Self.permission() : .denied
        let action = MicrophoneDecision.decide(permission: permission, hasDevice: device != nil,
                                               hasUsageString: hasUsage, alreadyAsked: asked)
        switch action {
        case .requestAccess:
            asked = true
            outcome("microphone: asking for access")
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.answered() } }
            }
        case .show(let state):
            show(state)
            if state == .noDevice { effective = .some(explicit); noDevice = true }
            if !hasUsage { outcome("microphone: no usage description (not running from the app bundle)") }
            else { outcome("microphone: \(state == .noDevice ? "no input device" : "no permission")") }
        case .run:
            effective = .some(explicit)
            startEngine(device: device!, explicit: explicit != nil)
        }
    }

    /// The system prompt was answered: decide again (it is not asked a second time).
    private func answered() {
        guard let uid = activeFor else { return }
        activeFor = nil
        start(deviceUID: uid)
        reportLive()
    }

    func stop() {
        teardown()
        if activeFor != nil { outcome("microphone: stopped") }
        activeFor = nil
        effective = nil
        noDevice = false
    }

    /// Engine (or debug signal), feed, observer and stats timer gone; synchronous (see the type).
    private func teardown() {
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        fake?.stop()
        feed?.close()
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        statsTimer?.cancel()
        engine = nil
        fake = nil
        feed = nil
        configObserver = nil
        statsTimer = nil
    }

    /// The device list changed (plugged in or out): restart when the device to use is another
    /// one now, or when there was none - through the same `RestartBudget` as configuration
    /// changes (a flapping USB device must not restart the engine in a loop either). Off,
    /// waiting for the permission or without a usage description: nothing.
    func devicesChanged() {
        guard let uid = activeFor, Self.fakeBPM == nil, Self.hasUsage else { return }
        let connected = AudioDevices.inputs().map(\.uid)
        guard InputDeviceChoice.restart(running: effective, stored: uid, connected: connected, noDevice: noDevice)
        else { return }
        guard budget.allow(now: ProcessInfo.processInfo.systemUptime) else {
            outcome("microphone: input devices changed, but \(RestartBudget.limit) restarts within \(Int(RestartBudget.window)) s already - not restarting")
            return
        }
        Ticker.note("microphone: input devices changed, restarting")
        stop()
        start(deviceUID: uid)
        reportLive()
    }

    // MARK: The real input

    private func startEngine(device: AudioDeviceID, explicit: Bool) {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        if explicit, let unit = input.audioUnit {
            var id = device
            let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                              &id, UInt32(MemoryLayout<AudioDeviceID>.size))
            if status != noErr { Ticker.note("microphone: could not select the device (\(status)), using the default") }
        }
        // installTap raises an Objective-C exception (which Swift cannot catch) on a format with
        // 0 Hz / 0 channels or one that does not match the hardware. So: the hardware side and the
        // node's output side must both be usable and agree, and the tap takes the node's own
        // format (`format: nil`) - after a device switch nothing stale is handed in.
        let hardware = input.inputFormat(forBus: 0)
        let format = input.outputFormat(forBus: 0)
        guard hardware.channelCount > 0, hardware.sampleRate > 0, format.channelCount > 0, format.sampleRate > 0 else {
            show(.noDevice)
            noDevice = true
            outcome("microphone: the input has no channels")
            return
        }
        guard hardware.sampleRate == format.sampleRate else {
            show(.noDevice)
            noDevice = true
            outcome("microphone: input format mismatch (\(Int(hardware.sampleRate)) Hz vs \(Int(format.sampleRate)) Hz), not listening")
            return
        }
        let feed = AudioFeed(bridge: bridge)
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in feed.push(buffer) }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            feed.close()
            show(.noDevice)
            noDevice = true
            outcome("microphone: the engine did not start: \(error.localizedDescription)")
            return
        }
        self.engine = engine
        self.feed = feed
        noDevice = false
        show(.running)
        outcome("microphone: listening, \(format.channelCount) ch at \(Int(format.sampleRate)) Hz")
        // A device change (unplugged, another default) invalidates the engine: start afresh -
        // at most `RestartBudget.limit` times a minute, then stay stopped ("no input device")
        // until the views, the device or the device list change.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.configurationChanged() }
        }
        startStats()
    }

    private func configurationChanged() {
        guard let uid = activeFor else { return }
        if budget.allow(now: ProcessInfo.processInfo.systemUptime) {
            Ticker.note("microphone: configuration changed, restarting")
            stop()
            start(deviceUID: uid)
            reportLive()
        } else {
            // Stays "started" for this device (set() does not retry), but without an engine.
            teardown()
            noDevice = true
            show(.noDevice)
            outcome("microphone: configuration changed \(RestartBudget.limit) times within \(Int(RestartBudget.window)) s, stopped")
            reportLive()
        }
    }

    // MARK: The debug signal

    private func startFake(bpm: Double) {
        let feed = AudioFeed(bridge: bridge)
        let source = FakeAudioSource(signal: BeatSignal(bpm: bpm, sampleRate: 48000), feed: feed)
        source.start()
        self.fake = source
        self.feed = feed
        show(.running)
        outcome("microphone: debug signal at \(bpm) BPM (TSD_FAKE_AUDIO), no device opened")
        startStats()
    }

    // MARK: Helpers

    private func startStats() {
        guard ProcessInfo.processInfo.environment["TSD_LOG"] == "1", let feed else { return }
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(100))
        t.setEventHandler {
            let (frames, rate) = feed.takeStats()
            Ticker.note("audio: fed=\(frames) rate=\(Int(rate))")
        }
        t.resume()
        statsTimer = t
    }

    private func outcome(_ line: String) {
        if line != lastOutcome { Ticker.note(line) }
        lastOutcome = line
    }

    static var hasUsage: Bool { Bundle.main.object(forInfoDictionaryKey: usageKey) != nil }

    static func permission() -> MicrophoneDecision.Permission {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .authorized
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .denied
        }
    }

}

/// The debug signal at real-time pace: 1024-frame stereo buffers on a background queue, pushed
/// through the same `AudioFeed` (downmix + feed) the tap uses.
final class FakeAudioSource: @unchecked Sendable {
    static let block = 1024
    private let queue = DispatchQueue(label: "io.celox.termstats-desktop.fake-audio", qos: .userInitiated)
    private var signal: BeatSignal   // touched only on `queue`
    private let feed: AudioFeed
    private var timer: DispatchSourceTimer?
    private var started: UInt64 = 0

    init(signal: BeatSignal, feed: AudioFeed) {
        self.signal = signal
        self.feed = feed
    }

    func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        let period = Double(Self.block) / signal.sampleRate
        t.schedule(deadline: .now() + period, repeating: period, leeway: .milliseconds(2))
        t.setEventHandler { [self] in pump() }
        queue.sync { started = DispatchTime.now().uptimeNanoseconds }
        timer = t
        t.resume()
    }

    /// Produces whole blocks until the signal has caught up with the wall clock.
    private func pump() {
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - started) / 1e9
        while signal.elapsed + Double(Self.block) / signal.sampleRate <= elapsed {
            feed.push(signal.next(frames: Self.block))
        }
    }

    /// Synchronous: after it returns no push is running or to come.
    func stop() {
        timer?.cancel()
        queue.sync {}
        timer = nil
    }
}

/// Tells the app when the Mac's audio device list changes (a microphone plugged in or out).
/// A HAL property listener only: it opens no device and asks for no permission.
@MainActor
final class AudioDeviceWatcher {
    private var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
    private let block: AudioObjectPropertyListenerBlock

    init(onChange: @escaping @MainActor () -> Void) {
        block = { _, _ in MainActor.assumeIsolated { onChange() } }
        let status = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block)
        if status != noErr { Ticker.note("audio devices: could not watch the device list (\(status))") }
    }

    func invalidate() {
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block)
    }
}
