import AppKit
import DesktopCore

/// Starts the core, the wallpaper windows, the menu-bar item and drives the windows with a
/// timer at the settings' interval (the tick policy with automatic pauses comes later).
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
    private var timer: DispatchSourceTimer?
    private var timerInterval: Double = 0
    /// A tick is due after `primeDelay` (start, resume); no timer before it.
    private var priming = false
    private var signals: [DispatchSourceSignal] = []
    private var reloadObserver: NSObjectProtocol?
    private var ticks = 0
    private var tickNanos: UInt64 = 0
    private var cellsWritten = 0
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
        controller.onRebuild = { [weak self] in self?.redraw() }
        self.controller = controller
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

        // Even a paused dashboard shows one frame: prime, then draw once.
        bridge.sample(now: Self.now())
        primeThenRun()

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
        if new.paused != old.paused {
            WallpaperController.note(new.paused ? "paused" : "resumed")
            if new.paused {
                stopTimer()
            } else {
                bridge?.sample(now: Self.now())   // a fresh baseline: rates over the pause would mislead
                primeThenRun()
            }
        } else if !new.paused && timer != nil && new.interval != timerInterval {
            startTimer()
        }
        redraw()
    }

    private func openSettings(tab: Int? = nil) {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(store: store)
        }
        settingsWindow?.show(tab: tab)
    }

    // MARK: Ticks

    private func primeThenRun() {
        guard !priming else { return }
        priming = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.primeDelay) {
            MainActor.assumeIsolated {
                self.priming = false
                self.tick()
                self.snapshot()
                if !self.settings.paused { self.startTimer() }
            }
        }
    }

    private func startTimer() {
        stopTimer()
        let interval = settings.interval
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(Int(interval * 100)))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.resume()
        self.timer = timer
        timerInterval = interval
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    /// Sample, draw, present.
    private func tick() {
        guard let bridge, let controller else { return }
        let t0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let now = Self.now()
        bridge.sample(now: now)
        cellsWritten += controller.draw(now: now)
        tickNanos += clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t0
        ticks += 1
    }

    /// Draw without sampling (after a rebuild or a settings change: no waiting for the next tick).
    private func redraw() {
        guard let controller, ticks > 0 else { return }
        cellsWritten += controller.draw(now: Self.now())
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
                                         cpu, wall, cpu / wall * 100, ticks, Double(tickNanos) / 1e6 / Double(max(ticks, 1)),
                                         cellsWritten, Double(usage.ru_maxrss) / 1_048_576))
        exit(0)
    }
}
