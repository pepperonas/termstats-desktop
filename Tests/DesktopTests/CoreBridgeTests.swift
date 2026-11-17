import CTermstatsCore
import DesktopCore
import Foundation

@MainActor
enum CoreBridgeTests {
    static func dashboard(theme: String = "default") -> CoreOptions {
        CoreOptions(views: CoreOptions.dashboardViews, chrome: CoreOptions.allChrome, interval: 0.5,
                    compact: false, noBorder: false, theme: theme)
    }

    static func run() {
        let t = TestRunner.shared
        t.suite("CoreBridge") {
            t.runTest(name: "the linked core speaks the header's ABI") {
                try assertEqual(ts_abi_version(), UInt32(TS_ABI))
                try assertEqual(CoreBridge.abiVersion, UInt32(TS_ABI))
            }
            t.runTest(name: "themes contains default and nord") {
                let themes = CoreBridge.themes
                try assertTrue(themes.contains("default"), "\(themes)")
                try assertTrue(themes.contains("nord"), "\(themes)")
                try assertEqual(themes.count, Int(ts_theme_count()))
            }
            t.runTest(name: "version is the core's crate version") {
                let v = CoreBridge.version
                try assertTrue(v.split(separator: ".").count == 3, "got '\(v)'")
            }
            t.runTest(name: "an unknown theme gives no bridge") {
                try assertTrue(CoreBridge(options: dashboard(theme: "no-such-theme")) == nil)
            }
            t.runTest(name: "a theme name longer than 31 bytes gives no bridge") {
                try assertTrue(CoreBridge(options: dashboard(theme: String(repeating: "x", count: 40))) == nil)
            }
            t.runTest(name: "the dashboard draws 120x36 and row 0 says TERMSTATS") {
                guard let core = CoreBridge(options: dashboard()) else { throw failure("no bridge") }
                core.sample(now: 0)
                core.sample(now: 0.5)
                guard let frame = core.draw(width: 120, height: 36, now: 0.5) else { throw failure("no frame") }
                try assertEqual(frame.width, 120)
                try assertEqual(frame.height, 36)
                try assertEqual(frame.cells.count, 120 * 36)
                try assertTrue(frame.text(row: 0).contains("TERMSTATS"), "row 0: '\(frame.text(row: 0))'")
            }
            t.runTest(name: "the first frame marks every row dirty, an unchanged second one none") {
                var opts = dashboard()
                opts.chrome = CoreOptions.Chrome.header   // no wall clock: it may tick between the draws
                guard let core = CoreBridge(options: opts) else { throw failure("no bridge") }
                core.sample(now: 0)
                guard let first = core.draw(width: 80, height: 24, now: 0) else { throw failure("no frame") }
                try assertEqual(first.dirtyRows, Array(0..<24))
                guard let second = core.draw(width: 80, height: 24, now: 0) else { throw failure("no frame") }
                try assertEqual(second.dirtyRows, [])
            }
            t.runTest(name: "sizes are clamped to what the core accepts") {
                guard let core = CoreBridge(options: dashboard()) else { throw failure("no bridge") }
                guard let frame = core.draw(width: 10, height: 2, now: 0) else { throw failure("no frame") }
                try assertEqual(frame.width, 40)
                try assertEqual(frame.height, 8)
            }
            t.runTest(name: "the frame carries the theme's colours") {
                guard let core = CoreBridge(options: dashboard(theme: "nord")),
                      let frame = core.draw(width: 80, height: 24, now: 0) else { throw failure("no frame") }
                try assertTrue(frame.themeBG <= 0xFFFFFF && frame.themeText <= 0xFFFFFF)
                try assertTrue(frame.themeBG != frame.themeText)
            }
            t.runTest(name: "a cell converts with its character, colours and weight") {
                var raw = TsCell()
                raw.ch = 0x2588
                raw.fg = 0x112233
                raw.bg = TS_COLOR_DEFAULT
                raw.bold = 1
                try assertEqual(GridCell(raw), GridCell(ch: 0x2588, fg: 0x112233, bg: 0xFF00_0000, bold: true))
            }
            t.runTest(name: "set(options:) refuses an unknown theme and keeps drawing") {
                guard let core = CoreBridge(options: dashboard()) else { throw failure("no bridge") }
                try assertFalse(core.set(options: dashboard(theme: "nope")))
                try assertTrue(core.set(options: dashboard(theme: "nord")))
                try assertTrue(core.draw(width: 80, height: 24, now: 0) != nil)
            }
            t.runTest(name: "views decide what is drawn: CPU only has no process table") {
                var opts = dashboard()
                opts.views = CoreOptions.View.cpu
                guard let core = CoreBridge(options: opts),
                      let frame = core.draw(width: 120, height: 36, now: 0) else { throw failure("no frame") }
                let all = (0..<frame.height).map { frame.text(row: $0) }.joined(separator: "\n")
                try assertTrue(all.contains("TOTAL"), all)
                try assertFalse(all.lowercased().contains("processes"), all)
                try assertTrue(core.set(options: dashboard()))
                guard let full = core.draw(width: 120, height: 36, now: 0) else { throw failure("no frame") }
                let everything = (0..<full.height).map { full.text(row: $0) }.joined(separator: "\n")
                try assertTrue(everything.lowercased().contains("processes"), "the check above must be able to fail")
            }
        }
    }

    static func failure(_ message: String, file: StaticString = #file, line: UInt = #line) -> TestFailure {
        TestFailure(message: message, file: file, line: line)
    }
}
