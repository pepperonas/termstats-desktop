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
        if !wanted {
            if activeFor != nil { stop() }
            return
        }
        if let current = activeFor, current == deviceUID { return }
        if activeFor != nil { stop() }
        start(deviceUID: deviceUID)
    }

    func start(deviceUID: String?) {
        activeFor = .some(deviceUID)
        if let bpm = Self.fakeBPM {
            startFake(bpm: bpm)
            return
        }
        let hasUsage = Bundle.main.object(forInfoDictionaryKey: Self.usageKey) != nil
        // Without a usage description nothing audio-related is touched at all, not even TCC's status.
        let device = hasUsage ? Self.device(uid: deviceUID) : nil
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
            bridge.setAudioState(state)
            if !hasUsage { outcome("microphone: no usage description (not running from the app bundle)") }
            else { outcome("microphone: \(state == .noDevice ? "no input device" : "no permission")") }
        case .run:
            startEngine(device: device!, explicit: deviceUID != nil)
        }
    }

    /// The system prompt was answered: decide again (it is not asked a second time).
    private func answered() {
        guard let uid = activeFor else { return }
        activeFor = nil
        start(deviceUID: uid)
    }

    func stop() {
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
        if activeFor != nil { outcome("microphone: stopped") }
        activeFor = nil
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
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            bridge.setAudioState(.noDevice)
            outcome("microphone: the input has no channels")
            return
        }
        let feed = AudioFeed(bridge: bridge)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in feed.push(buffer) }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            feed.close()
            bridge.setAudioState(.noDevice)
            outcome("microphone: the engine did not start: \(error.localizedDescription)")
            return
        }
        self.engine = engine
        self.feed = feed
        bridge.setAudioState(.running)
        outcome("microphone: listening, \(format.channelCount) ch at \(Int(format.sampleRate)) Hz")
        // A device change (unplugged, another default) invalidates the engine: start afresh.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let uid = self.activeFor else { return }
                Ticker.note("microphone: configuration changed, restarting")
                self.stop()
                self.start(deviceUID: uid)
            }
        }
        startStats()
    }

    // MARK: The debug signal

    private func startFake(bpm: Double) {
        let feed = AudioFeed(bridge: bridge)
        let source = FakeAudioSource(signal: BeatSignal(bpm: bpm, sampleRate: 48000), feed: feed)
        source.start()
        self.fake = source
        self.feed = feed
        bridge.setAudioState(.running)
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

    static func permission() -> MicrophoneDecision.Permission {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .authorized
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .denied
        }
    }

    /// The chosen device, else (unknown or unplugged uid, or none chosen) the system default.
    static func device(uid: String?) -> AudioDeviceID? {
        if let uid, let id = AudioDevices.inputDevice(uid: uid) { return id }
        if uid != nil { Ticker.note("microphone: input device \(uid!) not found, using the default") }
        return AudioDevices.defaultInput()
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
