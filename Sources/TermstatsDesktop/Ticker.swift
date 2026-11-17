import DesktopCore
import Foundation
import os

/// The app's shell around `TickMachine` (DesktopCore, unit-tested): a main-queue scheduler, the
/// clock, CPU accounting and the log. The state machine itself lives in the machine.
@MainActor
final class Ticker {
    private static let log = Logger(subsystem: "io.celox.termstats-desktop", category: "ticker")
    private static let toStderr = ProcessInfo.processInfo.environment["TSD_LOG"] == "1"

    static func note(_ message: String) {
        log.info("\(message, privacy: .public)")
        if toStderr { FileHandle.standardError.write(Data(("termstats-desktop: " + message + "\n").utf8)) }
    }

    /// `DispatchSourceTimer` (leeway 10 % of the period) and `asyncAfter` on the main queue.
    private final class MainScheduler: TickScheduler {
        final class Job: TickTimer {
            let cancelBody: () -> Void
            init(_ cancel: @escaping () -> Void) { cancelBody = cancel }
            func cancel() { cancelBody() }
        }

        func after(_ seconds: Double, _ fire: @escaping @MainActor () -> Void) -> TickTimer {
            let work = DispatchWorkItem { MainActor.assumeIsolated { fire() } }
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
            return Job { work.cancel() }
        }

        func every(_ seconds: Double, _ fire: @escaping @MainActor () -> Void) -> TickTimer {
            let t = DispatchSource.makeTimerSource(queue: .main)
            t.schedule(deadline: .now() + seconds, repeating: seconds,
                       leeway: .nanoseconds(max(1, Int(seconds * 0.1 * 1e9))))
            t.setEventHandler { MainActor.assumeIsolated { fire() } }
            t.resume()
            return Job { t.cancel() }
        }
    }

    private let scheduler = MainScheduler()
    private var machine: TickMachine!
    /// Thread CPU time spent in sample + draw.
    private(set) var nanos: UInt64 = 0

    var ticks: Int { machine.ticks }
    var cellsWritten: Int { machine.cellsWritten }
    var plan: TickPolicy.Plan? { machine.plan }
    var state: TickMachine.State { machine.state }

    /// `draw(now, force, regions)` returns the cells written.
    init(sample: @escaping (Double) -> Void, draw: @escaping (Double, Bool, Regions) -> Int, now: @escaping () -> Double) {
        machine = TickMachine(
            scheduler: scheduler,
            sample: { [unowned self] in self.timed { sample(now()) } },
            draw: { [unowned self] force, regions in self.timed { draw(now(), force, regions) } },
            note: { Self.note($0) })
    }

    private func timed<T>(_ body: () -> T) -> T {
        let t0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        defer { nanos += clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t0 }
        return body()
    }

    func apply(_ plan: TickPolicy.Plan) { machine.apply(plan) }

    @discardableResult
    func tick(sampling: Bool, force: Bool) -> Int { machine.tick(sampling: sampling, force: force) }
}
