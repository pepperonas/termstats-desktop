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
    /// Set after the launch frame: before it, no plan is applied.
    private var launched = false
    /// When `anyWindowVisible` last went false (nil while visible).
    private var invisibleSince: Double?
    private var graceCheck: DispatchWorkItem?
    private var signals: [DispatchSourceSignal] = []
    private var reloadObserver: NSObjectProtocol?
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
                            draw: { [weak controller] now, force in controller?.draw(now: now, force: force) ?? 0 },
                            now: { Self.now() })
        self.ticker = ticker
        // A rebuild (screens changed) gets a frame at once, even while paused: the new windows
        // must not stay empty until the next resume (which forces a full blit anyway).
        controller.onRebuild = { [weak self] in self?.redraw(); self?.evaluate() }
        controller.onVisibilityChange = { [weak self] in self?.evaluate() }
        let power = PowerState()
        power.onChange = { [weak self] in self?.evaluate() }
        self.power = power
        installSignalHandlers()

        statusItem = StatusItemController(
            isPaused: { [weak self] in self?.settings.paused ?? false },
            togglePause: { [weak self] in self?.store.update(from: .menu) { $0.paused.toggle() } },
            openSettings: { [weak self] in self?.openSettings() })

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
        controller?.apply(new)
        redraw()
        evaluate()
    }

    private func openSettings(tab: Int? = nil) {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(store: store)
        }
        settingsWindow?.show(tab: tab)
    }

    // MARK: Ticks

    /// Gathers the conditions, asks the policy, hands the plan to the ticker. Called on every
    /// change of a condition; while windows are invisible but within the grace period, once more
    /// when the grace period ends.
    private func evaluate() {
        guard launched, let ticker, let power, let controller else { return }
        let now = Self.now()
        let visible = power.value("anyWindowVisible", controller.anyWindowVisible)
        if visible { invisibleSince = nil } else if invisibleSince == nil { invisibleSince = now }
        let invisibleFor = invisibleSince.map { now - $0 } ?? 0
        let conditions = TickPolicy.Conditions(
            userPaused: settings.paused, anyWindowVisible: visible,
            displayAsleep: power.value("displayAsleep", power.displayAsleep),
            sessionActive: power.value("sessionActive", power.sessionActive),
            screenLocked: power.value("screenLocked", power.screenLocked),
            onBattery: power.value("onBattery", power.onBattery),
            lowPower: power.value("lowPower", power.lowPower),
            settings: settings)
        ticker.apply(TickPolicy.plan(conditions, invisibleFor: invisibleFor))

        graceCheck?.cancel()
        graceCheck = nil
        let remaining = TickPolicy.invisibleRemaining(invisibleFor: invisibleFor)
        if !visible && remaining > 0 {
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.evaluate() } }
            graceCheck = work
            DispatchQueue.main.asyncAfter(deadline: .now() + remaining + 0.05, execute: work)
        }
    }

    /// Draw without sampling (after a rebuild or a settings change: no waiting for the next tick).
    private func redraw() {
        guard let controller, let ticker, ticker.ticks > 0 else { return }
        _ = controller.draw(now: Self.now())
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
