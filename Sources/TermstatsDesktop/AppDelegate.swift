import AppKit
import DesktopCore

/// Starts the core, the wallpaper windows, the menu-bar item and drives the windows through a
/// `Ticker` that follows `TickPolicy` (pauses for display sleep, lock, session switch, battery,
/// invisible windows; audio cadence; low power).
/// Settings come from the settings window (saved, then applied) or from outside: the
/// distributed notification `Settings.reloadNotification` re-reads them from the defaults.
/// SIGTERM/SIGINT log the CPU time used and exit.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The first sample only primes the counters; the second, this long after it, gives rates.
    static let primeDelay: Double = 0.5

    /// The one source of truth: the menu, the settings window and the reload all go through it.
    private let store = SettingsStore(Settings.load()) { $0.save() }
    private var settings: Settings { store.current }
    private var bridge: CoreBridge?
    private var controller: WallpaperController?
    private var statusItem: StatusItemController?
    private var settingsWindow: SettingsWindowController?
    private var ticker: Ticker?
    private var power: PowerState?
    private var microphone: Microphone?
    private var deviceWatcher: AudioDeviceWatcher?
    /// Set after the launch frame: before it, no plan is applied.
    private var launched = false
    /// The "not visible" rule's clock and whether `.visible` was seen since the last rebuild.
    private var visibility = VisibilityClock()
    /// The last occlusion macOS reported (logged on change).
    private var lastReportedVisible: Bool?
    private var graceCheck: DispatchWorkItem?
    private var signals: [DispatchSourceSignal] = []
    private var reloadObserver: NSObjectProtocol?
    private var activeObserver: NSObjectProtocol?
    private let started = Date()
    /// Debug: write snapshots here after each reload (TSD_SNAPSHOT_DIR).
    private let snapshotDir = ProcessInfo.processInfo.environment["TSD_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) }
    private var snapshots = 0

    static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // One bridge; the default theme only when the stored one is refused.
        var fallback = settings.coreOptions
        fallback.theme = "default"
        let first = CoreBridge(options: settings.coreOptions)
        if first == nil { WallpaperController.note("the core refused theme '\(settings.theme)': using default") }
        guard let bridge = first ?? CoreBridge(options: fallback) else {
            WallpaperController.note("the core refused the options")
            NSApp.terminate(nil)
            return
        }
        self.bridge = bridge
        let controller = WallpaperController(bridge: bridge, settings: settings)
        self.controller = controller
        let ticker = Ticker(sample: { bridge.sample(now: $0) },
                            draw: { [weak controller] now, force, regions in
                                controller?.draw(now: now, force: force, regions: regions) ?? 0 },
                            now: { Self.now() })
        self.ticker = ticker
        let microphone = Microphone(bridge: bridge)
        // Sound started or stopped arriving: the audio frame rate follows (asynchronous callback).
        microphone.onLiveChange = { [weak self] in self?.evaluate() }
        self.microphone = microphone
        // A microphone plugged in or out: the microphone may switch device or recover from "no
        // input device", an open settings window lists the inputs afresh.
        deviceWatcher = AudioDeviceWatcher { [weak self] in
            Ticker.note("audio devices: list changed")
            self?.microphone?.devicesChanged()
            self?.settingsWindow?.refreshDevicesIfOpen()
        }
        // A rebuild (screens changed): occlusion of the new windows is unknown again; re-read it.
        // The new windows get a frame at once unless nobody can see them (resume redraws in full).
        controller.onRebuild = { [weak self] in self?.rebuilt() }
        controller.onVisibilityChange = { [weak self] in self?.evaluate() }
        let power = PowerState()
        power.onChange = { [weak self] in
            self?.microphone?.recheckPermission()   // unlock / session active: access may be on now
            self?.evaluate()
        }
        self.power = power
        installSignalHandlers()
        logLaunch()

        statusItem = StatusItemController(
            isPaused: { [weak self] in self?.settings.paused ?? false },
            togglePause: { [weak self] in self?.store.update(from: .menu) { $0.paused.toggle() } },
            openSettings: { [weak self] in self?.openSettings() },
            menuOpened: { [weak self] in self?.microphone?.recheckPermission() })
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.microphone?.recheckPermission() } }

        reloadObserver = DistributedNotificationCenter.default().addObserver(
            forName: Settings.reloadNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                WallpaperController.note("reload: settings re-read from the defaults")
                self.store.replace(Settings.load(), from: .reload)
                self.snapshot()
            }
        }

        store.observe { [weak self] old, new, _ in
            NotificationCenter.default.post(name: Settings.didChange, object: nil)
            self?.apply(old: old, new: new)
        }

        // Even a paused dashboard shows one frame: prime, then draw once, then follow the policy.
        bridge.sample(now: Self.now())
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.primeDelay) {
            MainActor.assumeIsolated {
                self.ticker?.tick(sampling: true, force: false)
                self.snapshot()
                self.launched = true
                self.evaluate()
            }
        }

        let env = ProcessInfo.processInfo.environment
        if env["TSD_OPEN_SETTINGS"] == "1" {
            openSettings(tab: env["TSD_SETTINGS_TAB"].flatMap(Int.init))
        }
    }

    /// Version, settings domain and Launch at Login as the app sees them (read only).
    private func logLaunch() {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        Ticker.note("launch: \(AppVersion.line(app: short, core: CoreBridge.version)), bundle \(Bundle.main.bundleURL.path)")
        let domain: String
        switch Settings.defaultsChoice(bundleIdentifier: Bundle.main.bundleIdentifier) {
        case .standard: domain = "standard defaults (bundle id \(Settings.domain))"
        case .suite(let name): domain = "suite \(name)"
        }
        Ticker.note("settings: read from \(domain); theme=\(settings.theme) audio=\(settings.equalizer || settings.bpm || settings.level)")
        Ticker.note("launch at login: \(StatusItemController.loginStatusText)")
    }

    /// Menu Quit (and any other terminate): the microphone is closed first.
    func applicationWillTerminate(_ notification: Notification) {
        microphone?.stop()
        deviceWatcher?.invalidate()
    }

    /// Debug: snapshots of every window (and the settings window, if open), numbered.
    private func snapshot() {
        guard let snapshotDir else { return }
        snapshots += 1
        let prefix = "snap\(snapshots)"
        controller?.snapshot(to: snapshotDir, prefix: prefix)
        settingsWindow?.snapshot(to: snapshotDir.appendingPathComponent("\(prefix)-settings.png"))
    }

    // MARK: Settings

    /// Called by the store after every change (it has already saved a change from the app).
    private func apply(old: Settings, new: Settings) {
        let rebuilds = new.geometryDiffers(from: old)
        controller?.apply(new)
        if rebuilds { visibility.rebuilt() }
        evaluate()   // first: a change while asleep/locked must not draw; resume blits in full
        redraw()
    }

    private func rebuilt() {
        visibility.rebuilt()
        evaluate()
        redraw()
    }

    private func openSettings(tab: Int? = nil) {
        microphone?.recheckPermission()
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(store: store)
        }
        settingsWindow?.show(tab: tab)
    }

    // MARK: Ticks

    /// Gathers the conditions (re-reading the windows' occlusion), asks the policy, hands the
    /// plan to the ticker. Called on every condition change, settings change and rebuild; while
    /// windows are invisible within the grace period, once more when the grace period ends.
    private func evaluate() {
        guard launched, let ticker, let power, let controller else { return }
        let now = Self.now()
        let reported = controller.anyWindowVisible
        if reported != lastReportedVisible {
            lastReportedVisible = reported
            Ticker.note("occlusion: \(reported ? "visible" : "not visible") (\(controller.displays.count) windows)")
        }
        let visible = power.value("anyWindowVisible", reported)
        var conditions = TickPolicy.Conditions(
            userPaused: settings.paused, anyWindowVisible: visible, visibilityKnown: false,
            displayAsleep: power.value("displayAsleep", power.displayAsleep),
            sessionActive: power.value("sessionActive", power.sessionActive),
            screenLocked: power.value("screenLocked", power.screenLocked),
            onBattery: power.value("onBattery", power.onBattery),
            lowPower: power.value("lowPower", power.lowPower),
            audioLive: microphone?.isLive ?? false,
            settings: settings)
        let blocked = TickPolicy.blocked(conditions) != nil
        let invisibleFor = visibility.update(visible: visible, blocked: blocked, now: now)
        conditions.visibilityKnown = power.value("visibilityKnown", visibility.sawVisible)
        let plan = TickPolicy.plan(conditions, invisibleFor: invisibleFor)
        ticker.apply(plan)
        controller.setCoreInterval(plan.interval)
        controller.setWired(MemoryWiring.wanted(running: plan.running, keepResident: settings.keepMemoryResident))
        // The microphone is open exactly while an audio view runs (paused, locked, asleep: closed).
        microphone?.set(wanted: plan.microphone, deviceUID: settings.inputDeviceUID)

        graceCheck?.cancel()
        graceCheck = nil
        let remaining = TickPolicy.invisibleRemaining(invisibleFor: invisibleFor)
        if !visible && !blocked && conditions.visibilityKnown && settings.pauseWhenHidden && remaining > 0 {
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.evaluate() } }
            graceCheck = work
            DispatchQueue.main.asyncAfter(deadline: .now() + remaining + 0.05, execute: work)
        }
    }

    /// Draw without sampling (after a rebuild or a settings change: no waiting for the next tick).
    /// Not while nobody can see the screen, and not during a resume (its baseline sample spans
    /// the pause; the resume's forced blit follows).
    private func redraw() {
        guard let controller, let ticker, ticker.ticks > 0, let plan = ticker.plan else { return }
        let allowed = ticker.state == .running || (!plan.running && plan.mayRedraw)
        guard allowed else { Ticker.note("redraw skipped: \(plan.running ? "resuming" : plan.reason)"); return }
        let cells = controller.draw(now: Self.now())
        Ticker.note("redraw: \(cells) cells")
    }

    // MARK: Exit

    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.finish() }
            }
            source.resume()
            signals.append(source)
        }
    }

    private func finish() {
        microphone?.stop()
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let cpu = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1e6
            + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1e6
        let wall = Date().timeIntervalSince(started)
        WallpaperController.note(String(format: "exit: cpu %.3f s over %.1f s = %.3f %% of a core; %d ticks, %.2f ms cpu per tick, %d cells written, maxrss %.1f MB",
                                         cpu, wall, cpu / wall * 100, ticker?.ticks ?? 0,
                                         Double(ticker?.nanos ?? 0) / 1e6 / Double(max(ticker?.ticks ?? 0, 1)),
                                         ticker?.cellsWritten ?? 0, Double(usage.ru_maxrss) / 1_048_576))
        exit(0)
    }
}
