import DesktopCore
import Foundation
import os

/// Drives sampling and drawing by a `TickPolicy.Plan`: one `DispatchSourceTimer` on the main
/// queue at the plan's frame period (leeway 10 %), every `sampleEvery`-th frame also samples.
/// Re-armed only when the cadence changes. Stopping cancels the timer (the windows keep their
/// last frame). Resuming after a stop takes one sample WITHOUT drawing (a new baseline - the
/// core averages rates over the gap since the previous sample, so a frame right after a pause
/// would show the pause's average), waits one sample period, then samples, draws with a forced
/// full blit and arms the timer.
@MainActor
final class Ticker {
    private static let log = Logger(subsystem: "io.celox.termstats-desktop", category: "ticker")
    private static let toStderr = ProcessInfo.processInfo.environment["TSD_LOG"] == "1"

    static func note(_ message: String) {
        log.info("\(message, privacy: .public)")
        if toStderr { FileHandle.standardError.write(Data(("termstats-desktop: " + message + "\n").utf8)) }
    }

    private enum State { case idle, stopped, resuming, running }

    private let sample: (Double) -> Void
    private let draw: (Double, Bool) -> Int
    private let now: () -> Double
    private var state = State.idle
    private(set) var plan: TickPolicy.Plan?
    private var timer: DispatchSourceTimer?
    private var resume: DispatchWorkItem?
    private var frame = 0

    // Exit statistics.
    private(set) var ticks = 0
    private(set) var samples = 0
    private(set) var nanos: UInt64 = 0
    private(set) var cellsWritten = 0

    /// `draw(now, force)` returns the cells written.
    init(sample: @escaping (Double) -> Void, draw: @escaping (Double, Bool) -> Int, now: @escaping () -> Double) {
        self.sample = sample
        self.draw = draw
        self.now = now
    }

    /// The launch path has already primed and drawn a first frame: a running plan arms the timer
    /// directly (no baseline), anything later that resumes from a stop takes the baseline.
    func apply(_ next: TickPolicy.Plan) {
        let previous = plan
        plan = next
        if previous != next { Self.note(next.logLine) }
        if let previous, previous.sameCadence(as: next), state != .idle { return }

        guard next.running else {
            if state == .running || state == .resuming || state == .idle {
                Self.note("paused: \(next.reason)")
            }
            cancel()
            state = .stopped
            return
        }
        switch state {
        case .idle:
            arm(next)
        case .running:
            arm(next)   // new cadence
        case .resuming:
            break       // the pending resume arms with the current plan
        case .stopped:
            startResume(next)
        }
    }

    /// Baseline now, sample + forced draw one sample period later, then the timer.
    private func startResume(_ p: TickPolicy.Plan) {
        cancel()
        state = .resuming
        let t0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        sample(now())
        samples += 1
        nanos += clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t0
        Self.note(String(format: "resumed: baseline sample, first frame in %.3f s", p.samplePeriod))
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.state == .resuming, let plan = self.plan, plan.running else { return }
                self.resume = nil
                let cells = self.tick(sampling: true, force: true)
                Self.note("resume: sample + forced full blit, \(cells) cells written")
                self.arm(plan)
            }
        }
        resume = work
        DispatchQueue.main.asyncAfter(deadline: .now() + p.samplePeriod, execute: work)
    }

    private func arm(_ p: TickPolicy.Plan) {
        cancel()
        state = .running
        frame = 0
        let period = p.framePeriod
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + period, repeating: period,
                   leeway: .nanoseconds(max(1, Int(period * 0.1 * 1e9))))
        t.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let plan = self.plan else { return }
                self.frame += 1
                self.tick(sampling: self.frame % plan.sampleEvery == 0, force: false)
            }
        }
        t.resume()
        timer = t
    }

    private func cancel() {
        timer?.cancel()
        timer = nil
        resume?.cancel()
        resume = nil
    }

    /// Sample (when due) and draw. Also used once by the launch path.
    @discardableResult
    func tick(sampling: Bool, force: Bool) -> Int {
        let t0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let t = now()
        if sampling { sample(t); samples += 1 }
        let cells = draw(t, force)
        cellsWritten += cells
        nanos += clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t0
        ticks += 1
        return cells
    }
}
