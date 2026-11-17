import AppKit
import DesktopCore

/// Starts the core and the wallpaper windows and drives them with a fixed timer (Task 4; the
/// tick policy with pauses comes later). SIGTERM/SIGINT log the CPU time used and exit.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let interval: Double = 2
    /// The first sample only primes the counters; the second, this long after it, gives rates.
    static let primeDelay: Double = 0.5

    private var bridge: CoreBridge?
    private var controller: WallpaperController?
    private var timer: DispatchSourceTimer?
    private var signals: [DispatchSourceSignal] = []
    private var ticks = 0
    private var tickNanos: UInt64 = 0
    private var cellsWritten = 0
    private let started = Date()

    static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let options = CoreOptions(views: CoreOptions.dashboardViews,
                                  chrome: CoreOptions.Chrome.header | CoreOptions.Chrome.clock | CoreOptions.Chrome.footer,
                                  interval: Self.interval, theme: "default")
        guard let bridge = CoreBridge(options: options) else {
            WallpaperController.note("the core refused the options")
            NSApp.terminate(nil)
            return
        }
        self.bridge = bridge
        let controller = WallpaperController(bridge: bridge)
        controller.onRebuild = { [weak self] in self?.redraw() }
        self.controller = controller
        installSignalHandlers()

        bridge.sample(now: Self.now())
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.primeDelay) {
            MainActor.assumeIsolated {
                self.tick()
                self.startTimer()
            }
        }
    }

    private func startTimer() {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + Self.interval, repeating: Self.interval, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.resume()
        self.timer = timer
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

    /// Draw without sampling (after a rebuild: new windows must not wait for the next tick).
    private func redraw() {
        guard let controller, ticks > 0 else { return }
        cellsWritten += controller.draw(now: Self.now())
    }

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
