import CTermstatsCore
import DesktopCore
import Foundation

/// A scheduler that runs nothing by itself: the test fires jobs.
@MainActor
final class FakeScheduler: TickScheduler {
    final class Job: TickTimer {
        let delay: Double
        let repeating: Bool
        let fire: @MainActor () -> Void
        var cancelled = false
        init(delay: Double, repeating: Bool, fire: @escaping @MainActor () -> Void) {
            self.delay = delay; self.repeating = repeating; self.fire = fire
        }
        func cancel() { cancelled = true }
    }
    var jobs: [Job] = []
    var live: [Job] { jobs.filter { !$0.cancelled } }

    func after(_ seconds: Double, _ fire: @escaping @MainActor () -> Void) -> TickTimer {
        let j = Job(delay: seconds, repeating: false, fire: fire); jobs.append(j); return j
    }
    func every(_ seconds: Double, _ fire: @escaping @MainActor () -> Void) -> TickTimer {
        let j = Job(delay: seconds, repeating: true, fire: fire); jobs.append(j); return j
    }
    /// Fires a live job (a one-shot is spent afterwards).
    func run(_ j: Job) { guard !j.cancelled else { return }; if !j.repeating { j.cancelled = true }; j.fire() }
}

@MainActor
final class MachineBench {
    let scheduler = FakeScheduler()
    var calls: [String] = []
    lazy var machine = TickMachine(scheduler: scheduler,
                                   sample: { [unowned self] in self.calls.append("sample") },
                                   draw: { [unowned self] force, regions in
                                       self.calls.append((force ? "draw!" : "draw") + (regions == .audio ? "(audio)" : ""))
                                       return 1 },
                                   note: { _ in })

    static func plan(running: Bool = true, frame: Double = 2, every: Int = 1) -> TickPolicy.Plan {
        TickPolicy.Plan(running: running, framePeriod: frame, sampleEvery: every, microphone: false,
                        reason: running ? "ok" : "locked")
    }
}

@MainActor
enum TickMachineTests {
    static func run() {
        let t = TestRunner.shared
        t.suite("TickMachine") {
            t.runTest(name: "launch (idle) with a running plan: timer armed, no baseline") {
                let b = MachineBench()
                b.machine.apply(MachineBench.plan())
                try assertEqual(b.calls, [])
                try assertEqual(b.scheduler.live.count, 1)
                try assertTrue(b.scheduler.live[0].repeating)
                try assertEqual(b.machine.state, .running)
            }
            t.runTest(name: "while stopped nothing is scheduled") {
                let b = MachineBench()
                b.machine.apply(MachineBench.plan())
                b.machine.apply(MachineBench.plan(running: false))
                try assertEqual(b.scheduler.live.count, 0)
                try assertEqual(b.machine.state, .stopped)
            }
            t.runTest(name: "stop -> start: baseline sample, then exactly one forced draw, then the timer") {
                let b = MachineBench()
                b.machine.apply(MachineBench.plan(running: false))
                b.machine.apply(MachineBench.plan())
                try assertEqual(b.calls, ["sample"], "baseline without drawing")
                try assertEqual(b.machine.state, .resuming)
                let pending = b.scheduler.live
                try assertEqual(pending.count, 1)
                try assertFalse(pending[0].repeating)
                try assertEqual(pending[0].delay, 2)
                b.scheduler.run(pending[0])
                try assertEqual(b.calls, ["sample", "sample", "draw!"])
                try assertEqual(b.machine.state, .running)
                let timer = b.scheduler.live
                try assertEqual(timer.count, 1)
                try assertTrue(timer[0].repeating)
                b.scheduler.run(timer[0])
                try assertEqual(b.calls, ["sample", "sample", "draw!", "sample", "draw"], "later ticks are not forced")
            }
            t.runTest(name: "cancel during the resume wait draws nothing") {
                let b = MachineBench()
                b.machine.apply(MachineBench.plan(running: false))
                b.machine.apply(MachineBench.plan())
                let pending = b.scheduler.live[0]
                b.machine.apply(MachineBench.plan(running: false))
                try assertTrue(pending.cancelled, "the stop cancels the pending resume")
                try assertEqual(b.scheduler.live.count, 0, "while stopped nothing is scheduled")
                b.scheduler.run(pending)   // a no-op: cancelled
                pending.fire()             // even if the scheduler fired it anyway
                try assertEqual(b.calls, ["sample"])
                try assertEqual(b.scheduler.live.count, 0)
            }
            t.runTest(name: "a cadence change during the resume wait ends in the new cadence") {
                let b = MachineBench()
                b.machine.apply(MachineBench.plan(running: false))
                b.machine.apply(MachineBench.plan())
                let pending = b.scheduler.live[0]
                b.machine.apply(MachineBench.plan(frame: 1.0 / 30, every: 60))
                b.scheduler.run(pending)
                let timer = b.scheduler.live
                try assertEqual(timer.count, 1)
                try assertEqual(timer[0].delay, 1.0 / 30)
                try assertEqual(b.calls.filter { $0 == "draw!" }.count, 1)
            }
            t.runTest(name: "sampleEvery: only every n-th frame samples") {
                let b = MachineBench()
                b.machine.apply(MachineBench.plan(frame: 0.1, every: 3))
                let timer = b.scheduler.live[0]
                for _ in 0..<6 { b.scheduler.run(timer) }
                try assertEqual(b.calls.filter { $0 == "sample" }.count, 2)
                try assertEqual(b.calls.filter { $0.hasPrefix("draw") }.count, 6)
            }
            t.runTest(name: "frames between samples draw only the audio region, sampling frames all") {
                let b = MachineBench()
                b.machine.apply(MachineBench.plan(frame: 0.1, every: 3))
                let timer = b.scheduler.live[0]
                for _ in 0..<3 { b.scheduler.run(timer) }
                try assertEqual(b.calls, ["draw(audio)", "draw(audio)", "sample", "draw"])
                try assertEqual(TickMachine.regions(sampling: true), .all)
                try assertEqual(TickMachine.regions(sampling: false), .audio)
            }
            t.runTest(name: "the forced resume frame draws everything") {
                let b = MachineBench()
                b.machine.apply(MachineBench.plan(running: false))
                b.machine.apply(MachineBench.plan(frame: 0.1, every: 3))
                b.scheduler.run(b.scheduler.live[0])
                try assertEqual(b.calls, ["sample", "sample", "draw!"])
            }
            t.runTest(name: "a new reason with the same cadence re-arms nothing") {
                let b = MachineBench()
                b.machine.apply(MachineBench.plan(running: false))
                var other = MachineBench.plan(running: false); other.reason = "display asleep"
                b.machine.apply(other)
                try assertEqual(b.scheduler.jobs.count, 0)
                b.machine.apply(MachineBench.plan())
                b.scheduler.run(b.scheduler.live[0])   // resume done: running
                try assertEqual(b.machine.state, .running)
                var same = MachineBench.plan(); same.microphone = true
                let before = b.scheduler.jobs.count
                b.machine.apply(same)
                try assertEqual(b.scheduler.jobs.count, before)
            }
            t.runTest(name: "a new cadence while running re-arms once") {
                let b = MachineBench()
                b.machine.apply(MachineBench.plan())
                b.machine.apply(MachineBench.plan(frame: 4))
                try assertEqual(b.scheduler.live.count, 1)
                try assertEqual(b.scheduler.live[0].delay, 4)
                try assertEqual(b.calls, [], "no baseline: it never stopped")
            }
        }

        t.suite("VisibilityClock") {
            t.runTest(name: "not seen visible yet: unknown") {
                var c = VisibilityClock()
                _ = c.update(visible: false, blocked: false, now: 0)
                try assertFalse(c.sawVisible)
            }
            t.runTest(name: "counts from the first invisible report after visible") {
                var c = VisibilityClock()
                _ = c.update(visible: true, blocked: false, now: 0)
                try assertEqual(c.update(visible: false, blocked: false, now: 5), 0)
                try assertEqual(c.update(visible: false, blocked: false, now: 12), 7)
                try assertTrue(c.sawVisible)
            }
            t.runTest(name: "visible resets the clock") {
                var c = VisibilityClock()
                _ = c.update(visible: false, blocked: false, now: 0)
                _ = c.update(visible: true, blocked: false, now: 20)
                try assertEqual(c.update(visible: false, blocked: false, now: 21), 0)
            }
            t.runTest(name: "the clock restarts when another stop reason clears (a real grace after wake)") {
                var c = VisibilityClock()
                _ = c.update(visible: true, blocked: false, now: 0)
                _ = c.update(visible: false, blocked: false, now: 1)
                try assertEqual(c.update(visible: false, blocked: true, now: 100), 0)
                try assertEqual(c.update(visible: false, blocked: false, now: 200), 0)
                try assertEqual(c.update(visible: false, blocked: false, now: 203), 3)
            }
            t.runTest(name: "a rebuild forgets that .visible was seen") {
                var c = VisibilityClock()
                _ = c.update(visible: true, blocked: false, now: 0)
                c.rebuilt()
                try assertFalse(c.sawVisible)
                try assertEqual(c.update(visible: false, blocked: false, now: 5), 0)
            }
        }

        t.suite("SystemState") {
            func reading(asleep: Bool = false, console: Bool = true, locked: Bool = false) -> SystemReading {
                SystemReading(displayAsleep: asleep, onConsole: console, locked: locked)
            }
            t.runTest(name: "a missed unlock heals on the wake notification (re-read)") {
                var s = SystemState(displayAsleep: true, sessionActive: true, screenLocked: true)
                s.apply(.displayWake, reading: reading())
                try assertEqual(s, SystemState(displayAsleep: false, sessionActive: true, screenLocked: false))
            }
            t.runTest(name: "a missed wake heals on unlock; a missed session-active on space change") {
                var s = SystemState(displayAsleep: true, sessionActive: false, screenLocked: true)
                s.apply(.unlocked, reading: reading(console: false))
                try assertEqual(s, SystemState(displayAsleep: false, sessionActive: false, screenLocked: false))
                s.apply(.spaceChanged, reading: reading())
                try assertTrue(s.sessionActive)
            }
            t.runTest(name: "session active re-reads all three") {
                var s = SystemState(displayAsleep: true, sessionActive: false, screenLocked: true)
                s.apply(.sessionActive, reading: reading())
                try assertEqual(s, SystemState(displayAsleep: false, sessionActive: true, screenLocked: false))
            }
            t.runTest(name: "the event's own field wins over a stale reading") {
                var s = SystemState(displayAsleep: true, sessionActive: false, screenLocked: true)
                s.apply(.displayWake, reading: reading(asleep: true, console: false, locked: true))
                try assertFalse(s.displayAsleep)
                s.apply(.sessionActive, reading: reading(asleep: false, console: false, locked: true))
                try assertTrue(s.sessionActive)
                s.apply(.unlocked, reading: reading(asleep: false, console: true, locked: true))
                try assertFalse(s.screenLocked)
            }
            t.runTest(name: "space change takes the reading for every field") {
                var s = SystemState(displayAsleep: false, sessionActive: true, screenLocked: false)
                s.apply(.spaceChanged, reading: reading(asleep: true, console: false, locked: true))
                try assertEqual(s, SystemState(displayAsleep: true, sessionActive: false, screenLocked: true))
            }
            t.runTest(name: "stop edges set their field and keep the others") {
                var s = SystemState(displayAsleep: false, sessionActive: true, screenLocked: false)
                s.apply(.displaySleep, reading: reading())
                s.apply(.locked, reading: reading())
                s.apply(.sessionResign, reading: reading())
                try assertEqual(s, SystemState(displayAsleep: true, sessionActive: false, screenLocked: true))
            }
        }

        t.suite("PresentBook") {
            t.runTest(name: "a fresh book (new windows after a rebuild): every row of BOTH surfaces, forced") {
                var p = PresentBook(rows: 3)
                let first = p.prepare(dirty: [1], force: false, alphasChanged: false, behind: false)
                try assertEqual(first?.back, 0)
                try assertEqual(first?.scan, [0, 1, 2])
                try assertEqual(first?.force, true)
                p.presented(0)
                let second = p.prepare(dirty: [1], force: false, alphasChanged: false, behind: false)
                try assertEqual(second?.back, 1)
                try assertEqual(second?.scan, [0, 1, 2])
                try assertEqual(second?.force, true)
                p.presented(1)
                let third = p.prepare(dirty: [1], force: false, alphasChanged: false, behind: false)
                try assertEqual(third?.scan, [1])
                try assertEqual(third?.force, false)
            }
            t.runTest(name: "rebuild path: fresh book + two fresh blitters, frames with one dirty row -> both buffers hold every row") {
                let metrics = GridMetrics(pointSize: 12, scale: 1)
                let (cols, rows) = (4, 3)
                let blitters = [Blitter(metrics: metrics, cols: cols, rows: rows), Blitter(metrics: metrics, cols: cols, rows: rows)]
                let width = cols * metrics.cellW, height = rows * metrics.cellH
                var buffers = [[UInt32](repeating: 0, count: width * height), [UInt32](repeating: 0, count: width * height)]
                // Every cell a full red block: a row that was drawn is red, one left out stays 0.
                let cells = [TsCell](repeating: TsCell(ch: 0x2588, fg: 0xFF_0000, bg: GridCell.defaultColor, bold: 0, _pad: (0, 0, 0)),
                                     count: cols * rows)
                var book = PresentBook(rows: rows)
                for _ in 0..<2 {
                    // The shared bridge was not reset by the rebuild: it reports only row 1 as changed.
                    guard let step = book.prepare(dirty: [1], force: false, alphasChanged: false, behind: false) else {
                        throw TestFailure(message: "present skipped", file: #file, line: #line)
                    }
                    cells.withUnsafeBufferPointer { cellBuf in
                        let frame = GridFrame(width: cols, height: rows, cells: cellBuf, dirtyRows: [1],
                                              themeBG: 0x10_2030, themeText: 0xC0_C0C0)
                        buffers[step.back].withUnsafeMutableBytes { px in
                            _ = blitters[step.back].blit(frame: frame, rows: step.scan, into: px.baseAddress!,
                                                         bytesPerRow: width * 4, bgAlpha: 255, contentAlpha: 255, force: step.force)
                        }
                    }
                    book.presented(step.back)
                }
                for (i, buffer) in buffers.enumerated() {
                    for y in 0..<rows {
                        let row = buffer[(y * metrics.cellH + metrics.cellH / 2) * width ..< (y * metrics.cellH + metrics.cellH / 2 + 1) * width]
                        try assertTrue(row.allSatisfy { $0 == 0xFF_FF0000 }, "surface \(i) row \(y) not drawn")
                    }
                }
            }
            t.runTest(name: "first present: surface 0, every row") {
                var p = PresentBook(rows: 3)
                let step = p.prepare(dirty: [0, 1, 2], force: false, alphasChanged: false, behind: false)
                try assertEqual(step?.back, 0)
                try assertEqual(step?.scan, [0, 1, 2])
            }
            t.runTest(name: "nothing changed: no present") {
                var p = PresentBook(rows: 3)
                p.presented(0)
                try assertTrue(p.prepare(dirty: [], force: false, alphasChanged: false, behind: false) == nil)
            }
            t.runTest(name: "a forced present redraws its surface, and the OTHER surface's next present too") {
                var p = PresentBook(rows: 3)
                _ = p.prepare(dirty: [0, 1, 2], force: false, alphasChanged: false, behind: false); p.presented(0)
                _ = p.prepare(dirty: [1], force: false, alphasChanged: false, behind: false); p.presented(1)
                let forced = p.prepare(dirty: [], force: true, alphasChanged: false, behind: false)
                try assertEqual(forced?.back, 0)
                try assertEqual(forced?.force, true)
                try assertEqual(forced?.scan, [0, 1, 2])
                p.presented(0)
                let other = p.prepare(dirty: [2], force: false, alphasChanged: false, behind: false)
                try assertEqual(other?.back, 1)
                try assertEqual(other?.force, true, "the other surface is redrawn in full as well")
                try assertEqual(other?.scan, [0, 1, 2])
                p.presented(1)
                let after = p.prepare(dirty: [2], force: false, alphasChanged: false, behind: false)
                try assertEqual(after?.force, false)
                try assertEqual(after?.scan, [2])
            }
            t.runTest(name: "rows dirtied for a surface stay pending until it is written") {
                var p = PresentBook(rows: 4)
                _ = p.prepare(dirty: [0, 1, 2, 3], force: false, alphasChanged: false, behind: false); p.presented(0)
                _ = p.prepare(dirty: [1], force: false, alphasChanged: false, behind: false); p.presented(1)
                let s = p.prepare(dirty: [3], force: false, alphasChanged: false, behind: false)
                try assertEqual(s?.back, 0)
                try assertEqual(s?.scan, [1, 3])
            }
            t.runTest(name: "a skipped present (behind) is retried with no new dirty rows") {
                var p = PresentBook(rows: 2)
                _ = p.prepare(dirty: [0, 1], force: false, alphasChanged: false, behind: false); p.presented(0)
                try assertTrue(p.prepare(dirty: [], force: false, alphasChanged: false, behind: true) != nil)
                try assertTrue(p.prepare(dirty: [], force: false, alphasChanged: true, behind: false) != nil)
            }
        }
    }
}
