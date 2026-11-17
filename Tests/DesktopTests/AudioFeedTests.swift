import AVFAudio
import CTermstatsCore
import DesktopCore
import Foundation

@MainActor
enum AudioFeedTests {
    static func everything(_ frame: GridFrame) -> String {
        (0..<frame.height).map { frame.text(row: $0) }.joined(separator: "\n")
    }

    /// The number after "BPM " in the status line, nil while it shows "---".
    static func bpm(_ text: String) -> Int? {
        guard let r = text.range(of: #"BPM +(\d+)"#, options: .regularExpression) else { return nil }
        return Int(text[r].split(separator: " ").last ?? "")
    }

    static func audioCore(_ views: UInt32 = CoreOptions.dashboardViews | CoreOptions.audioViews) throws -> CoreBridge {
        var opts = CoreOptions(views: views, interval: 1)
        opts.chrome = CoreOptions.Chrome.header
        guard let core = CoreBridge(options: opts) else { throw CoreBridgeTests.failure("no bridge") }
        core.sample(now: 100)
        core.sample(now: 100.5)
        return core
    }

    /// Feeds `seconds` of the beat signal in 1024-frame buffers, drawing `regions` after each.
    static func play(_ core: CoreBridge, feed: AudioFeed, signal: inout BeatSignal, seconds: Double,
                     regions: Regions, size: (Int, Int) = (200, 60)) -> String {
        var text = ""
        let start = signal.elapsed
        while signal.elapsed - start < seconds {
            feed.push(signal.next(frames: 1024))
            if let f = core.draw(width: size.0, height: size.1, now: 100.5 + signal.elapsed, regions: regions) {
                text = everything(f)
            }
        }
        return text
    }

    static func run() {
        let t = TestRunner.shared
        t.suite("AudioFeed") {
            t.runTest(name: "the beat signal fed through the feed gives a tempo of 124...128 and the three panels") {
                let core = try audioCore()
                let feed = AudioFeed(bridge: core)
                var signal = BeatSignal(bpm: 126)
                let text = play(core, feed: feed, signal: &signal, seconds: 8, regions: .all)
                let tempo = bpm(text)
                try assertTrue(tempo.map { (124...128).contains($0) } ?? false, "BPM \(String(describing: tempo))\n\(text)")
                for title in ["equalizer", "level", "tempo", "cpu"] {
                    try assertTrue(text.contains(title), "\(title) missing\n\(text)")
                }
            }
            t.runTest(name: "a dashboard-only draw keeps the audio cells; an audio draw shows the tempo") {
                let core = try audioCore()
                let feed = AudioFeed(bridge: core)
                guard let first = core.draw(width: 200, height: 60, now: 100.5) else { throw CoreBridgeTests.failure("no frame") }
                try assertTrue(bpm(everything(first)) == nil, "no tempo before any audio")
                var signal = BeatSignal(bpm: 126)
                let dashboardOnly = play(core, feed: feed, signal: &signal, seconds: 8, regions: .dashboard)
                try assertTrue(bpm(dashboardOnly) == nil, "the audio region was not asked for:\n\(dashboardOnly)")
                let audio = play(core, feed: feed, signal: &signal, seconds: 1, regions: .audio)
                let tempo = bpm(audio)
                try assertTrue(tempo.map { (124...128).contains($0) } ?? false, "BPM \(String(describing: tempo))\n\(audio)")
            }
            t.runTest(name: "audio state 1 and 2: the panels say why, the dashboard still draws") {
                let core = try audioCore()
                core.setAudioState(.noPermission)
                guard let a = core.draw(width: 200, height: 60, now: 101) else { throw CoreBridgeTests.failure("no frame") }
                try assertTrue(everything(a).contains("microphone access is off"), everything(a))
                try assertTrue(everything(a).contains("cpu"))
                core.setAudioState(.noDevice)
                guard let b = core.draw(width: 200, height: 60, now: 101) else { throw CoreBridgeTests.failure("no frame") }
                try assertTrue(everything(b).contains("no input device"), everything(b))
                core.setAudioState(.running)
                guard let c = core.draw(width: 200, height: 60, now: 101) else { throw CoreBridgeTests.failure("no frame") }
                try assertFalse(everything(c).contains("no input device"))
            }
            t.runTest(name: "a closed feed feeds nothing") {
                let core = try audioCore()
                let feed = AudioFeed(bridge: core)
                var signal = BeatSignal(bpm: 126)
                feed.close()
                try assertTrue(feed.isClosed)
                try assertEqual(feed.push(signal.next(frames: 1024)), 0)
                try assertEqual(feed.takeStats().frames, 0)
            }
            t.runTest(name: "the feed keeps the bridge alive: ts_free only after the feed is gone") {
                weak var weakCore: CoreBridge?
                var feed: AudioFeed?
                do {
                    let core = try audioCore()
                    weakCore = core
                    feed = AudioFeed(bridge: core)
                }
                // Everyone else let go of the bridge; the audio thread's handle still holds it.
                try assertTrue(weakCore != nil, "freed while a feed could still call it")
                var signal = BeatSignal(bpm: 126)
                try assertEqual(feed?.push(signal.next(frames: 512)), 512)
                feed?.close()
                try assertTrue(weakCore != nil, "close alone does not free: a push may still hold the feed")
                feed = nil
                try assertTrue(weakCore == nil, "the bridge is freed once the feed is released")
            }
            t.runTest(name: "feeding from another thread while the main thread draws") {
                let core = try audioCore()
                let feed = AudioFeed(bridge: core)
                let done = DispatchSemaphore(value: 0)
                DispatchQueue.global().async {
                    var signal = BeatSignal(bpm: 126)
                    for _ in 0..<200 { feed.push(signal.next(frames: 1024)) }
                    done.signal()
                }
                var frames = 0
                while done.wait(timeout: .now()) == .timedOut {
                    if core.draw(width: 120, height: 40, now: 101, regions: .audio) != nil { frames += 1 }
                }
                try assertTrue(frames > 0)
                try assertEqual(feed.takeStats().frames, 200 * 1024)
            }
        }
        t.suite("MicrophoneDecision") {
            typealias D = MicrophoneDecision
            t.runTest(name: "no usage string: never touch the microphone, show 'no permission'") {
                for p: D.Permission in [.authorized, .notDetermined, .denied, .restricted] {
                    for device in [true, false] {
                        try assertEqual(D.decide(permission: p, hasDevice: device, hasUsageString: false, alreadyAsked: false),
                                        .show(.noPermission), "\(p) \(device)")
                    }
                }
            }
            t.runTest(name: "denied or restricted: show 'no permission', never ask") {
                for p: D.Permission in [.denied, .restricted] {
                    for asked in [true, false] {
                        try assertEqual(D.decide(permission: p, hasDevice: true, hasUsageString: true, alreadyAsked: asked),
                                        .show(.noPermission))
                    }
                }
            }
            t.runTest(name: "not determined: ask once, then not again (no retry loop)") {
                try assertEqual(D.decide(permission: .notDetermined, hasDevice: true, hasUsageString: true, alreadyAsked: false),
                                .requestAccess)
                try assertEqual(D.decide(permission: .notDetermined, hasDevice: true, hasUsageString: true, alreadyAsked: true),
                                .show(.noPermission))
            }
            t.runTest(name: "authorized: run with a device, 'no device' without") {
                try assertEqual(D.decide(permission: .authorized, hasDevice: true, hasUsageString: true, alreadyAsked: false), .run)
                try assertEqual(D.decide(permission: .authorized, hasDevice: false, hasUsageString: true, alreadyAsked: true),
                                .show(.noDevice))
            }
        }
        t.suite("AudioDevices") {
            t.runTest(name: "inputs: every entry has a uid and a name, uids are unique and resolve") {
                let inputs = AudioDevices.inputs()
                try assertEqual(Set(inputs.map(\.uid)).count, inputs.count)
                for d in inputs {
                    try assertFalse(d.uid.isEmpty || d.name.isEmpty)
                    try assertTrue(AudioDevices.inputDevice(uid: d.uid) != nil, d.uid)
                }
                try assertTrue(AudioDevices.inputDevice(uid: "no-such-device-uid") == nil)
            }
        }
    }
}
