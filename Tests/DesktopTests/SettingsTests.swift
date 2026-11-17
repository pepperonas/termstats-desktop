import CoreGraphics
import DesktopCore
import Foundation

@MainActor
enum SettingsTests {
    static func decode(_ json: String) -> Settings { Settings.decode(Data(json.utf8)) }

    /// A UserDefaults domain of its own, removed afterwards.
    static func scratchDefaults() -> (UserDefaults, String) {
        let name = "io.celox.termstats-desktop.tests.\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    static func run() {
        let t = TestRunner.shared
        t.suite("Settings") {
            t.runTest(name: "the defaults survive a round trip") {
                let s = Settings()
                let back = Settings.decode(try JSONEncoder().encode(s))
                try assertEqual(back, s)
            }
            t.runTest(name: "the defaults are the documented values") {
                let s = Settings()
                try assertTrue(s.cpu && s.memory && s.network && s.disk && s.charts && s.processes)
                try assertFalse(s.equalizer || s.bpm || s.level)
                try assertTrue(s.showHeader && s.showClock)
                try assertFalse(s.showVersion || s.showBrand || s.compact || s.noBorder || s.paused || s.pauseOnBattery)
                try assertEqual(s.theme, "default")
                try assertTrue(s.fontSize == nil)
                try assertEqual(s.backgroundOpacity, 0.9)
                try assertEqual(s.contentOpacity, 1.0)
                try assertEqual(s.anchor, .center)
                try assertEqual(s.inset, 24.0)
                try assertEqual(s.maxColumns, 200)
                try assertEqual(s.maxRows, 60)
                try assertEqual(s.interval, 2.0)
                try assertEqual(s.audioFPS, 20)
                try assertEqual(s.displayIDs, [])
                try assertTrue(s.inputDeviceUID == nil)
            }
            t.runTest(name: "keepMemoryResident: on by default, kept in a partial blob, read when stored, default on a wrong type") {
                try assertTrue(Settings().keepMemoryResident)
                try assertTrue(Settings.decode(Data(#"{"theme":"nord"}"#.utf8)).keepMemoryResident)
                try assertFalse(Settings.decode(Data(#"{"keepMemoryResident":false}"#.utf8)).keepMemoryResident)
                try assertTrue(Settings.decode(Data(#"{"keepMemoryResident":0}"#.utf8)).keepMemoryResident)
                var s = Settings(); s.keepMemoryResident = false
                try assertFalse(Settings.decode(try JSONEncoder().encode(s)).keepMemoryResident, "round trip")
            }
            t.runTest(name: "pauseWhenHidden: on by default, kept in a partial blob, read when stored, default on a wrong type") {
                try assertTrue(Settings().pauseWhenHidden)
                try assertTrue(Settings.decode(Data(#"{"theme":"nord"}"#.utf8)).pauseWhenHidden)
                try assertFalse(Settings.decode(Data(#"{"pauseWhenHidden":false}"#.utf8)).pauseWhenHidden)
                try assertTrue(Settings.decode(Data(#"{"pauseWhenHidden":"no"}"#.utf8)).pauseWhenHidden)
                var s = Settings(); s.pauseWhenHidden = false
                try assertFalse(Settings.decode(try JSONEncoder().encode(s)).pauseWhenHidden, "round trip")
            }
            t.runTest(name: "a blob with only a theme keeps every other default") {
                var expected = Settings()
                expected.theme = "nord"
                try assertEqual(decode(#"{"theme":"nord"}"#), expected)
            }
            t.runTest(name: "a blob from an older version with a wrongly typed field keeps the rest") {
                let s = decode(#"{"theme":"nord","cpu":"yes","inset":10}"#)
                try assertEqual(s.theme, "nord")
                try assertEqual(s.inset, 10)
                try assertTrue(s.cpu, "a field of the wrong type falls back to its default")
            }
            t.runTest(name: "garbage data gives the defaults") {
                try assertEqual(Settings.decode(Data([0xFF, 0x00, 0x13])), Settings())
                try assertEqual(decode("[1,2,3]"), Settings())
                try assertEqual(Settings.decode(Data()), Settings())
            }
            t.runTest(name: "interval 0 clamps to 0.5, 1000 to 60") {
                try assertEqual(decode(#"{"interval":0}"#).interval, 0.5)
                try assertEqual(decode(#"{"interval":1000}"#).interval, 60)
            }
            t.runTest(name: "audioFPS clamps to 10...60") {
                try assertEqual(decode(#"{"audioFPS":1}"#).audioFPS, 10)
                try assertEqual(decode(#"{"audioFPS":500}"#).audioFPS, 60)
            }
            t.runTest(name: "opacities clamp to 0...1, size limits to what the core draws") {
                let s = decode(#"{"backgroundOpacity":4,"contentOpacity":-1,"maxColumns":5,"maxRows":9000,"inset":-3,"fontSize":2}"#)
                try assertEqual(s.backgroundOpacity, 1)
                try assertEqual(s.contentOpacity, 0)
                try assertEqual(s.maxColumns, 40)
                try assertEqual(s.maxRows, 500)
                try assertEqual(s.inset, 0)
                try assertEqual(s.fontSize, Settings.fontSizes.lowerBound)
            }
            t.runTest(name: "an unknown anchor gives .center, a known one is kept") {
                try assertEqual(decode(#"{"anchor":"sideways"}"#).anchor, .center)
                try assertEqual(decode(#"{"anchor":"topLeft"}"#).anchor, .topLeft)
            }
            t.runTest(name: "there are nine anchors") {
                try assertEqual(Anchor.allCases.count, 9)
            }
            t.runTest(name: "coreOptions.views has exactly the bits of the enabled views") {
                try assertEqual(Settings().coreOptions.views, CoreOptions.dashboardViews)
                var s = Settings()
                s.memory = false
                s.charts = false
                s.equalizer = true
                try assertEqual(s.coreOptions.views,
                                CoreOptions.View.cpu | CoreOptions.View.network | CoreOptions.View.disk
                                    | CoreOptions.View.processes | CoreOptions.View.equalizer)
                var none = Settings()
                (none.cpu, none.memory, none.network, none.disk, none.charts, none.processes) = (false, false, false, false, false, false)
                try assertEqual(none.coreOptions.views, 0)
                var audio = none
                (audio.equalizer, audio.bpm, audio.level) = (true, true, true)
                try assertEqual(audio.coreOptions.views, 64 | 128 | 256)
            }
            t.runTest(name: "the view bits are the header's") {
                try assertEqual([CoreOptions.View.cpu, CoreOptions.View.memory, CoreOptions.View.network,
                                 CoreOptions.View.disk, CoreOptions.View.charts, CoreOptions.View.processes,
                                 CoreOptions.View.equalizer, CoreOptions.View.bpm, CoreOptions.View.level],
                                [1, 2, 4, 8, 16, 32, 64, 128, 256])
            }
            t.runTest(name: "default chrome: header and clock, no version, brand, footer or hint") {
                try assertEqual(Settings().coreOptions.chrome, CoreOptions.Chrome.header | CoreOptions.Chrome.clock)
            }
            t.runTest(name: "showVersion=false clears VERSION only") {
                // Every combination of the other three switches: flipping showVersion moves one bit.
                for mask in 0..<8 {
                    var on = Settings()
                    (on.showHeader, on.showClock, on.showBrand) = (mask & 1 != 0, mask & 2 != 0, mask & 4 != 0)
                    on.showVersion = true
                    var off = on
                    off.showVersion = false
                    try assertEqual(on.coreOptions.chrome ^ off.coreOptions.chrome, CoreOptions.Chrome.version, "mask \(mask)")
                    try assertTrue(on.coreOptions.chrome & CoreOptions.Chrome.version != 0)
                }
            }
            t.runTest(name: "the footer goes with the brand, the hint never shows") {
                var s = Settings()
                s.showBrand = true
                let chrome = s.coreOptions.chrome
                try assertTrue(chrome & CoreOptions.Chrome.footer != 0)
                try assertTrue(chrome & CoreOptions.Chrome.brand != 0)
                try assertEqual(chrome & CoreOptions.Chrome.hint, 0)
                s.showBrand = false
                try assertEqual(s.coreOptions.chrome & (CoreOptions.Chrome.footer | CoreOptions.Chrome.brand), 0)
            }
            t.runTest(name: "coreOptions carries theme, interval, compact and noBorder") {
                var s = Settings()
                (s.theme, s.interval, s.compact, s.noBorder) = ("nord", 5, true, true)
                let o = s.coreOptions
                try assertEqual(o.theme, "nord")
                try assertEqual(o.interval, 5)
                try assertTrue(o.compact && o.noBorder)
            }
            t.runTest(name: "save and load go through one blob in the given domain") {
                let (defaults, name) = scratchDefaults()
                defer { defaults.removePersistentDomain(forName: name) }
                try assertEqual(Settings.load(from: defaults), Settings(), "nothing stored = defaults")
                var s = Settings()
                (s.theme, s.anchor, s.displayIDs, s.fontSize) = ("gruvbox", .bottomRight, ["A-B"], 14)
                s.save(to: defaults)
                try assertTrue(defaults.data(forKey: Settings.key) != nil, "stored as Data under \(Settings.key)")
                try assertEqual(Settings.load(from: defaults), s)
            }
            t.runTest(name: "the reload notification and the domain have their documented names") {
                try assertEqual(Settings.domain, "io.celox.termstats-desktop")
                try assertEqual(Settings.key, "io.celox.termstats-desktop.settings")
                try assertEqual(Settings.reloadNotification.rawValue, "io.celox.termstats-desktop.reload")
            }
            t.runTest(name: "unchecking a display from 'all' keeps the others, all checked again is []") {
                let connected = ["A", "B", "C"]
                var ids = Settings.displays([], setting: "B", on: false, connected: connected)
                try assertEqual(ids, ["A", "C"])
                ids = Settings.displays(ids, setting: "B", on: true, connected: connected)
                try assertEqual(ids, [])
            }
            t.runTest(name: "the last checked display cannot be unchecked") {
                try assertEqual(Settings.displays(["A"], setting: "A", on: false, connected: ["A", "B"]), ["A"])
            }
            t.runTest(name: "a stored display that is not connected stays stored") {
                let ids = Settings.displays(["A", "X"], setting: "B", on: true, connected: ["A", "B"])
                try assertEqual(Set(ids), ["A", "B", "X"])
            }
            t.runTest(name: "geometry changes and other changes are told apart") {
                var s = Settings()
                s.theme = "nord"
                s.backgroundOpacity = 0.5
                s.cpu = false
                try assertFalse(s.geometryDiffers(from: Settings()))
                for change in [{ (x: inout Settings) in x.anchor = .top }, { $0.inset = 3 }, { $0.fontSize = 12 },
                               { $0.maxColumns = 100 }, { $0.maxRows = 20 }, { $0.displayIDs = ["A"] }] {
                    var g = Settings()
                    change(&g)
                    try assertTrue(g.geometryDiffers(from: Settings()), "\(g)")
                }
            }
        }
        t.suite("Placement") {
            let visible = CGRect(x: 0, y: 25, width: 1000, height: 700)
            let size = CGSize(width: 400, height: 300)
            t.runTest(name: "centre ignores the inset") {
                let o = Anchor.center.origin(in: visible, size: size, inset: 50, scale: 2)
                try assertEqual(o, CGPoint(x: 300, y: 225))
            }
            t.runTest(name: "top left sits inset points from the top and left edges (y up)") {
                let o = Anchor.topLeft.origin(in: visible, size: size, inset: 24, scale: 2)
                try assertEqual(o, CGPoint(x: 24, y: 25 + 700 - 300 - 24))
            }
            t.runTest(name: "bottom right sits inset points from the bottom and right edges") {
                let o = Anchor.bottomRight.origin(in: visible, size: size, inset: 24, scale: 2)
                try assertEqual(o, CGPoint(x: 1000 - 400 - 24, y: 25 + 24))
            }
            t.runTest(name: "top centres horizontally") {
                let o = Anchor.top.origin(in: visible, size: size, inset: 10, scale: 2)
                try assertEqual(o, CGPoint(x: 300, y: 25 + 700 - 300 - 10))
            }
            t.runTest(name: "origins land on whole pixels") {
                let o = Anchor.center.origin(in: CGRect(x: 0, y: 0, width: 1001, height: 701), size: size, inset: 0, scale: 2)
                try assertEqual(o.x * 2, (o.x * 2).rounded())
                try assertEqual(o.y * 2, (o.y * 2).rounded())
            }
            t.runTest(name: "a grid larger than the area is not pushed off its anchored edge") {
                let o = Anchor.topLeft.origin(in: CGRect(x: 0, y: 0, width: 300, height: 200), size: size, inset: 24, scale: 1)
                try assertEqual(o.x, 24)
            }
            t.runTest(name: "the fit area shrinks by the inset except at the centre") {
                try assertEqual(Anchor.center.fitArea(visible.size, inset: 24), visible.size)
                try assertEqual(Anchor.left.fitArea(visible.size, inset: 24), CGSize(width: 952, height: 652))
                try assertEqual(Anchor.left.fitArea(CGSize(width: 10, height: 10), inset: 24), .zero)
            }
        }
        t.suite("L10n") {
            t.runTest(name: "every key has a non-empty English and German text") {
                try assertEqual(L10n.missingKeys, [])
                for key in L10n.Key.allCases {
                    for lang in L10n.Language.allCases {
                        let s = L10n.text(key, lang)
                        try assertFalse(s.trimmingCharacters(in: .whitespaces).isEmpty, "\(key) \(lang)")
                    }
                }
            }
            t.runTest(name: "German and English differ for the tab names") {
                try assertTrue(L10n.text(.tabViews, .de) != L10n.text(.tabViews, .en))
            }
            t.runTest(name: "the language follows the first preferred language") {
                try assertEqual(L10n.language(for: ["de-DE", "en-US"]), .de)
                try assertEqual(L10n.language(for: ["de"]), .de)
                try assertEqual(L10n.language(for: ["en-GB", "de-DE"]), .en)
                try assertEqual(L10n.language(for: ["fr-FR"]), .en)
                try assertEqual(L10n.language(for: []), .en)
            }
            t.runTest(name: "the audio note is the agreed wording") {
                try assertEqual(L10n.text(.audioMicrophoneNote, .en),
                                "Uses the microphone. The orange indicator in the menu bar stays on while an audio view is active.")
                try assertEqual(L10n.text(.audioMicrophoneNote, .de),
                                "Nutzt das Mikrofon. Der orangefarbene Punkt in der Menüleiste leuchtet, solange eine Audio-Ansicht aktiv ist.")
            }
        }
    }
}
