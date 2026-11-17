import CoreGraphics
import DesktopCore
import Foundation

/// Final review wave: audio cadence only while the microphone delivers, permission re-check,
/// effective interval to the core, core options only on change, screen signatures, log-once.
@MainActor
enum FinalWaveTests {
    static func conditions(audioLive: Bool, lowPower: Bool = false, _ change: (inout Settings) -> Void = { _ in })
        -> TickPolicy.Conditions {
        var s = Settings()
        change(&s)
        return TickPolicy.Conditions(userPaused: false, anyWindowVisible: true, visibilityKnown: true, displayAsleep: false,
                                     sessionActive: true, screenLocked: false, onBattery: false, lowPower: lowPower,
                                     audioLive: audioLive, settings: s)
    }

    static func run() {
        let t = TestRunner.shared
        t.suite("Audio cadence needs a live microphone") {
            t.runTest(name: "audio view on, microphone not delivering: dashboard interval, microphone still wanted") {
                let p = TickPolicy.plan(conditions(audioLive: false) { $0.equalizer = true }, invisibleFor: 0)
                try assertTrue(p.running)
                try assertEqual(p.framePeriod, 2.0)
                try assertEqual(p.sampleEvery, 1)
                try assertTrue(p.microphone, "still wanted, so it can start and report back")
            }
            t.runTest(name: "audio view on, microphone delivering: audio frame rate") {
                let p = TickPolicy.plan(conditions(audioLive: true) { $0.equalizer = true }, invisibleFor: 0)
                try assertEqual(p.framePeriod, 1.0 / 20)
                try assertEqual(p.sampleEvery, 40)
                try assertTrue(p.microphone)
            }
            t.runTest(name: "no audio view: audioLive changes nothing") {
                let a = TickPolicy.plan(conditions(audioLive: true), invisibleFor: 0)
                let b = TickPolicy.plan(conditions(audioLive: false), invisibleFor: 0)
                try assertEqual(a, b)
                try assertFalse(a.microphone)
            }
        }
        t.suite("Effective interval") {
            t.runTest(name: "the plan carries the sampling interval: settings, doubled on low power") {
                try assertEqual(TickPolicy.plan(conditions(audioLive: false), invisibleFor: 0).interval, 2.0)
                try assertEqual(TickPolicy.plan(conditions(audioLive: false, lowPower: true), invisibleFor: 0).interval, 4.0)
                try assertEqual(TickPolicy.plan(conditions(audioLive: true, lowPower: true) { $0.level = true },
                                                invisibleFor: 0).interval, 4.0)
            }
            t.runTest(name: "core options take the effective interval") {
                var s = Settings()
                s.interval = 3
                try assertEqual(s.coreOptions(interval: 6).interval, 6.0)
                try assertEqual(s.coreOptions(interval: 6).views, s.coreOptions.views)
                try assertEqual(s.coreOptions.interval, 3.0)
            }
        }
        t.suite("CoreOptionsSync") {
            t.runTest(name: "first options are sent, the same ones again are not, a change is") {
                var sync = CoreOptionsSync()
                let a = Settings().coreOptions(interval: 2)
                try assertTrue(sync.needsUpdate(a))
                try assertFalse(sync.needsUpdate(a), "pause, opacity, device: options unchanged")
                var b = a
                b.interval = 4
                try assertTrue(sync.needsUpdate(b), "low power doubled the interval")
                try assertFalse(sync.needsUpdate(b))
                var c = b
                c.theme = "nord"
                try assertTrue(sync.needsUpdate(c))
            }
            t.runTest(name: "started with the options the bridge was created with: those are not sent again") {
                let a = Settings().coreOptions(interval: 2)
                var sync = CoreOptionsSync(sent: a)
                try assertFalse(sync.needsUpdate(a))
                var b = a
                b.compact = true
                try assertTrue(sync.needsUpdate(b))
            }
        }
        t.suite("Permission re-check") {
            t.runTest(name: "re-check only when wanted, last shown 'no permission', and now authorized") {
                try assertTrue(MicrophoneDecision.recheck(active: true, lastShown: .noPermission, permission: .authorized))
                try assertFalse(MicrophoneDecision.recheck(active: false, lastShown: .noPermission, permission: .authorized))
                try assertFalse(MicrophoneDecision.recheck(active: true, lastShown: .noPermission, permission: .denied))
                try assertFalse(MicrophoneDecision.recheck(active: true, lastShown: .noPermission, permission: .notDetermined))
                try assertFalse(MicrophoneDecision.recheck(active: true, lastShown: .running, permission: .authorized))
                try assertFalse(MicrophoneDecision.recheck(active: true, lastShown: .noDevice, permission: .authorized))
                try assertFalse(MicrophoneDecision.recheck(active: true, lastShown: nil, permission: .authorized))
            }
        }
        t.suite("ScreenSignature") {
            let a = ScreenSignature.Screen(id: "A", frame: CGRect(x: 0, y: 0, width: 1496, height: 967),
                                           visibleFrame: CGRect(x: 0, y: 0, width: 1496, height: 934), scale: 2)
            let b = ScreenSignature.Screen(id: "B", frame: CGRect(x: 1496, y: 0, width: 1920, height: 1080),
                                           visibleFrame: CGRect(x: 1496, y: 0, width: 1920, height: 1050), scale: 1)
            t.runTest(name: "same screens: no rebuild") {
                try assertEqual(ScreenSignature([a, b]), ScreenSignature([a, b]))
            }
            t.runTest(name: "a changed scale, frame, visible frame or set of screens: rebuild") {
                // Built through the initialiser, as WallpaperController.signature does.
                let scaled = ScreenSignature.Screen(id: b.id, frame: b.frame, visibleFrame: b.visibleFrame, scale: 2)
                let moved = ScreenSignature.Screen(id: b.id, frame: b.frame.offsetBy(dx: -1496, dy: 0),
                                                   visibleFrame: b.visibleFrame, scale: b.scale)
                let dock = ScreenSignature.Screen(id: a.id, frame: a.frame,
                                                  visibleFrame: a.frame.insetBy(dx: 0, dy: 40), scale: a.scale)
                try assertTrue(ScreenSignature([a, b]) != ScreenSignature([a, scaled]))
                try assertTrue(ScreenSignature([a, b]) != ScreenSignature([a, moved]))
                try assertTrue(ScreenSignature([a, b]) != ScreenSignature([dock, b]))
                try assertTrue(ScreenSignature([a, b]) != ScreenSignature([a]))
                var other = b; other.id = "C"
                try assertTrue(ScreenSignature([a, b]) != ScreenSignature([a, other]))
            }
        }
        t.suite("OnceLog") {
            t.runTest(name: "the first failure of each kind is reported, repeats are not") {
                var once = OnceLog()
                try assertTrue(once.first("sample"))
                try assertFalse(once.first("sample"))
                try assertTrue(once.first("draw"))
                try assertFalse(once.first("draw"))
            }
        }
    }
}
