import DesktopCore
import Foundation

@MainActor
enum TickPolicyTests {
    /// Every condition that lets the dashboard run.
    static func ok(_ settings: Settings = Settings()) -> TickPolicy.Conditions {
        TickPolicy.Conditions(userPaused: false, anyWindowVisible: true, visibilityKnown: true, displayAsleep: false,
                              sessionActive: true, screenLocked: false, onBattery: false, lowPower: false, settings: settings)
    }

    static func plan(_ change: (inout TickPolicy.Conditions) -> Void = { _ in }, invisibleFor: Double = 0) -> TickPolicy.Plan {
        var c = ok()
        change(&c)
        return TickPolicy.plan(c, invisibleFor: invisibleFor)
    }

    static func run() {
        let t = TestRunner.shared
        t.suite("TickPolicy") {
            t.runTest(name: "all conditions met: running at the interval, every tick samples, no microphone") {
                let p = plan()
                try assertTrue(p.running)
                try assertEqual(p.framePeriod, 2.0)
                try assertEqual(p.sampleEvery, 1)
                try assertFalse(p.microphone)
                try assertEqual(p.reason, "ok")
            }
            t.runTest(name: "paused by the user: not running") {
                let p = plan { $0.userPaused = true }
                try assertFalse(p.running)
                try assertEqual(p.reason, "paused")
            }
            t.runTest(name: "display asleep: not running") {
                let p = plan { $0.displayAsleep = true }
                try assertFalse(p.running)
                try assertEqual(p.reason, "display asleep")
            }
            t.runTest(name: "session inactive (fast user switching): not running") {
                let p = plan { $0.sessionActive = false }
                try assertFalse(p.running)
                try assertEqual(p.reason, "session inactive")
            }
            t.runTest(name: "screen locked: not running") {
                let p = plan { $0.screenLocked = true }
                try assertFalse(p.running)
                try assertEqual(p.reason, "locked")
            }
            t.runTest(name: "on battery with pause-on-battery: not running") {
                let p = plan { $0.onBattery = true; $0.settings.pauseOnBattery = true }
                try assertFalse(p.running)
                try assertEqual(p.reason, "on battery")
            }
            t.runTest(name: "on battery without pause-on-battery: running") {
                try assertTrue(plan { $0.onBattery = true }.running)
            }
            t.runTest(name: "pause-on-battery on the power adapter: running") {
                try assertTrue(plan { $0.settings.pauseOnBattery = true }.running)
            }
            t.runTest(name: "not visible for 9.9 s: still running (occlusion is unreliable)") {
                let p = plan({ $0.anyWindowVisible = false }, invisibleFor: 9.9)
                try assertTrue(p.running)
                try assertEqual(p.reason, "ok")
            }
            t.runTest(name: "not visible for 10 s: not running") {
                let p = plan({ $0.anyWindowVisible = false }, invisibleFor: 10)
                try assertFalse(p.running)
                try assertEqual(p.reason, "not visible")
            }
            t.runTest(name: "visible again: a stale invisibleFor does not stop it") {
                try assertTrue(plan(invisibleFor: 60).running)
            }
            t.runTest(name: "the first stopping condition names the reason (paused before display asleep before locked)") {
                try assertEqual(plan { $0.userPaused = true; $0.displayAsleep = true }.reason, "paused")
                try assertEqual(plan { $0.displayAsleep = true; $0.sessionActive = false }.reason, "display asleep")
                try assertEqual(plan { $0.sessionActive = false; $0.screenLocked = true }.reason, "session inactive")
                try assertEqual(plan { $0.screenLocked = true; $0.onBattery = true; $0.settings.pauseOnBattery = true }.reason, "locked")
            }
            t.runTest(name: "flipping equalizer: frame 2.0 -> 1/20 s (default fps), microphone on") {
                let before = plan()
                let after = plan { $0.settings.equalizer = true }
                try assertEqual(before.framePeriod, 2.0)
                try assertFalse(before.microphone)
                try assertEqual(after.framePeriod, 1.0 / 20)
                try assertTrue(after.microphone)
            }
            t.runTest(name: "audio view: sampleEvery = round(interval * fps)") {
                try assertEqual(plan { $0.settings.equalizer = true }.sampleEvery, 40)
                try assertEqual(plan { $0.settings.bpm = true; $0.settings.audioFPS = 25; $0.settings.interval = 0.5 }.sampleEvery, 13)
            }
            t.runTest(name: "each audio view (bpm, level) turns the audio cadence and the microphone on") {
                for p in [plan { $0.settings.bpm = true }, plan { $0.settings.level = true }] {
                    try assertEqual(p.framePeriod, 1.0 / 20)
                    try assertTrue(p.microphone)
                }
            }
            t.runTest(name: "no microphone while not running, even with an audio view") {
                let p = plan { $0.settings.level = true; $0.screenLocked = true }
                try assertFalse(p.microphone)
            }
            t.runTest(name: "low power: interval doubled") {
                let p = plan { $0.lowPower = true }
                try assertEqual(p.framePeriod, 4.0)
                try assertEqual(p.sampleEvery, 1)
            }
            t.runTest(name: "low power with an audio view: fps halved, sampling at the doubled interval") {
                let p = plan { $0.lowPower = true; $0.settings.equalizer = true; $0.settings.audioFPS = 30 }
                try assertEqual(p.framePeriod, 1.0 / 15)
                try assertEqual(p.sampleEvery, 60)   // 4 s * 15 fps
            }
            t.runTest(name: "low power never halves fps below 10") {
                let p = plan { $0.lowPower = true; $0.settings.equalizer = true; $0.settings.audioFPS = 12 }
                try assertEqual(p.framePeriod, 1.0 / 10)
            }
            t.runTest(name: "the smallest sampleEvery is 5 (clamped 0.5 s x 10 fps)") {
                // The max(1, ...) guard in the policy is unreachable through clamped settings (an
                // equivalent mutant); this pins the minimum the clamp really gives.
                let p = plan { $0.settings.equalizer = true; $0.settings.audioFPS = 1; $0.settings.interval = 0.01 }
                try assertEqual(p.sampleEvery, 5)
            }
            t.runTest(name: "settings out of range are clamped (interval 0.5...60)") {
                try assertEqual(plan { $0.settings.interval = 0 }.framePeriod, 0.5)
                try assertEqual(plan { $0.settings.interval = .nan }.framePeriod, 2.0)
            }
            t.runTest(name: "samplePeriod is framePeriod * sampleEvery") {
                let p = plan { $0.settings.equalizer = true }
                try assertTrue(abs(p.samplePeriod - 2.0) < 1e-9, "\(p.samplePeriod)")
            }
            t.runTest(name: "the log line names every field") {
                let p = plan { $0.settings.equalizer = true; $0.settings.audioFPS = 30 }
                try assertEqual(p.logLine, "plan: running=true frame=0.033 sampleEvery=60 mic=true reason=ok")
                try assertEqual(plan { $0.screenLocked = true }.logLine,
                                "plan: running=false frame=2.000 sampleEvery=1 mic=false reason=locked")
            }
            t.runTest(name: "the ticker re-arms only on running/frame/sampleEvery, not on a new reason") {
                let a = plan { $0.screenLocked = true }, b = plan { $0.displayAsleep = true }
                try assertTrue(a.sameCadence(as: b))
                try assertFalse(plan().sameCadence(as: plan { $0.settings.interval = 5 }))
                try assertFalse(plan().sameCadence(as: a))
            }
            t.runTest(name: "not visible before .visible was ever seen on these windows: running") {
                let p = plan({ $0.anyWindowVisible = false; $0.visibilityKnown = false }, invisibleFor: 60)
                try assertTrue(p.running)
                try assertEqual(p.reason, "ok")
            }
            t.runTest(name: "pauseWhenHidden off: invisibility never stops it") {
                let p = plan({ $0.anyWindowVisible = false; $0.settings.pauseWhenHidden = false }, invisibleFor: 60)
                try assertTrue(p.running)
            }
            t.runTest(name: "blocked names the stop reasons other than visibility") {
                try assertEqual(TickPolicy.blocked(ok()), nil)
                var c = ok(); c.screenLocked = true
                try assertEqual(TickPolicy.blocked(c), "locked")
                c = ok(); c.anyWindowVisible = false
                try assertEqual(TickPolicy.blocked(c), nil)
            }
            t.runTest(name: "mayRedraw: running, user pause, battery, not visible yes; asleep, locked, session switched no") {
                try assertTrue(plan().mayRedraw)
                try assertTrue(plan { $0.userPaused = true }.mayRedraw)
                try assertTrue(plan { $0.onBattery = true; $0.settings.pauseOnBattery = true }.mayRedraw)
                try assertTrue(plan({ $0.anyWindowVisible = false }, invisibleFor: 60).mayRedraw)
                try assertFalse(plan { $0.displayAsleep = true }.mayRedraw)
                try assertFalse(plan { $0.screenLocked = true }.mayRedraw)
                try assertFalse(plan { $0.sessionActive = false }.mayRedraw)
            }
            t.runTest(name: "invisibleRemaining: how long until occlusion may stop it (re-evaluate then)") {
                try assertEqual(TickPolicy.invisibleRemaining(invisibleFor: 3), 7)
                try assertEqual(TickPolicy.invisibleRemaining(invisibleFor: 12), 0)
            }
        }
    }
}
