import Foundation

/// A cancellable scheduled job.
@MainActor
public protocol TickTimer: AnyObject {
    func cancel()
}

/// Where the machine's waits come from: the app uses DispatchSourceTimer / asyncAfter on the main
/// queue, the tests a fake they fire by hand.
@MainActor
public protocol TickScheduler: AnyObject {
    func after(_ seconds: Double, _ fire: @escaping @MainActor () -> Void) -> TickTimer
    func every(_ seconds: Double, _ fire: @escaping @MainActor () -> Void) -> TickTimer
}

/// The ticker's state machine, pure: follows `TickPolicy.Plan`s. One repeating job at the plan's
/// frame period, every `sampleEvery`-th frame also samples; re-armed only when the cadence
/// changes (a new reason alone changes nothing). Stopping cancels every job. Resuming after a
/// stop samples once WITHOUT drawing (a new baseline - the core averages rates over the gap since
/// the previous sample), waits one sample period, then samples, draws with `force` and arms the
/// timer with the plan current at that moment. From `idle` (launch, which has already primed and
/// drawn) a running plan arms the timer directly.
@MainActor
public final class TickMachine {
    public enum State: Equatable, Sendable { case idle, stopped, resuming, running }

    public private(set) var state = State.idle
    public private(set) var plan: TickPolicy.Plan?
    public private(set) var ticks = 0
    public private(set) var samples = 0
    public private(set) var cellsWritten = 0

    private let scheduler: TickScheduler
    private let sample: @MainActor () -> Void
    private let draw: @MainActor (Bool, Regions) -> Int
    private let note: @MainActor (String) -> Void
    private var timer: TickTimer?
    private var resume: TickTimer?
    private var frame = 0

    /// `draw(force, regions)` returns the cells written; `note` receives the log lines.
    /// A frame that samples draws everything; a frame between samples (the audio cadence) draws
    /// only the audio region - the dashboard's numbers did not change, its cells stay.
    public init(scheduler: TickScheduler, sample: @escaping @MainActor () -> Void,
                draw: @escaping @MainActor (Bool, Regions) -> Int, note: @escaping @MainActor (String) -> Void) {
        self.scheduler = scheduler
        self.sample = sample
        self.draw = draw
        self.note = note
    }

    public func apply(_ next: TickPolicy.Plan) {
        let previous = plan
        plan = next
        if previous != next { note(next.logLine) }
        if let previous, previous.sameCadence(as: next), state != .idle { return }

        guard next.running else {
            if state != .stopped { note("paused: \(next.reason)") }
            cancel()
            state = .stopped
            return
        }
        switch state {
        case .idle, .running: arm(next)
        case .resuming: break   // the pending resume arms with the plan current when it fires
        case .stopped: startResume(next)
        }
    }

    private func startResume(_ p: TickPolicy.Plan) {
        cancel()
        state = .resuming
        sample()
        samples += 1
        note(String(format: "resumed: baseline sample, first frame in %.3f s", p.samplePeriod))
        resume = scheduler.after(p.samplePeriod) { [weak self] in
            guard let self, self.state == .resuming, let plan = self.plan, plan.running else { return }
            self.resume = nil
            let cells = self.tick(sampling: true, force: true)
            self.note("resume: sample + forced full blit, \(cells) cells written")
            self.arm(plan)
        }
    }

    private func arm(_ p: TickPolicy.Plan) {
        cancel()
        state = .running
        frame = 0
        timer = scheduler.every(p.framePeriod) { [weak self] in
            guard let self, self.state == .running, let plan = self.plan else { return }
            self.frame += 1
            self.tick(sampling: self.frame % plan.sampleEvery == 0, force: false)
        }
    }

    private func cancel() {
        timer?.cancel()
        timer = nil
        resume?.cancel()
        resume = nil
    }

    /// What a frame draws: everything when it sampled, else only the audio region.
    public static func regions(sampling: Bool) -> Regions {
        sampling ? .all : .audio
    }

    /// Sample (when due) and draw. Also used once by the launch path.
    @discardableResult
    public func tick(sampling: Bool, force: Bool) -> Int {
        if sampling { sample(); samples += 1 }
        let cells = draw(force, Self.regions(sampling: sampling))
        cellsWritten += cells
        ticks += 1
        return cells
    }
}
