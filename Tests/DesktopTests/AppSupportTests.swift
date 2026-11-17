import DesktopCore
import Foundation

/// The pure pieces of the app bundle: restart budget, settings domain, input device choice, VERSION.
@MainActor
enum AppSupportTests {
    /// The repository root, from this file's path (Tests/DesktopTests/AppSupportTests.swift).
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    static func run() {
        let t = TestRunner.shared
        t.suite("RestartBudget") {
            t.runTest(name: "three restarts within a minute are allowed, the fourth is not") {
                var b = RestartBudget()
                try assertTrue(b.allow(now: 0))
                try assertTrue(b.allow(now: 10))
                try assertTrue(b.allow(now: 20))
                try assertFalse(b.allow(now: 30), "a fourth restart within 60 s")
            }
            t.runTest(name: "a refused restart does not use up the budget") {
                var b = RestartBudget()
                for s in [0.0, 1, 2] { _ = b.allow(now: s) }
                for s in [3.0, 4, 5, 6] { try assertFalse(b.allow(now: s)) }
                try assertTrue(b.allow(now: 60.5), "the first restart is a minute old")
            }
            t.runTest(name: "restarts older than the window are forgotten") {
                var b = RestartBudget()
                for s in [0.0, 10, 20] { _ = b.allow(now: s) }
                try assertFalse(b.allow(now: 59.9))
                try assertTrue(b.allow(now: 60.0), "exactly a minute later the first one is out of the window")
            }
            t.runTest(name: "the limits are three per sixty seconds") {
                try assertEqual(RestartBudget.limit, 3)
                try assertEqual(RestartBudget.window, 60)
            }
            t.runTest(name: "reset gives the whole budget back") {
                var b = RestartBudget()
                for s in [0.0, 1, 2] { _ = b.allow(now: s) }
                b.reset()
                try assertTrue(b.allow(now: 3))
            }
        }
        t.suite("Settings domain") {
            t.runTest(name: "inside the bundle with the same id: the standard defaults") {
                try assertEqual(Settings.defaultsChoice(bundleIdentifier: Settings.domain), .standard)
            }
            t.runTest(name: "a bare binary (no bundle id): the named suite") {
                try assertEqual(Settings.defaultsChoice(bundleIdentifier: nil), .suite(Settings.domain))
            }
            t.runTest(name: "another bundle id (tests, a host): the named suite") {
                try assertEqual(Settings.defaultsChoice(bundleIdentifier: "com.apple.dt.xctest.tool"), .suite(Settings.domain))
            }
            t.runTest(name: "the domain is the bundle id the app ships with") {
                let plist = root.appendingPathComponent("Sources/TermstatsDesktop/Resources/Info.plist")
                let dict = NSDictionary(contentsOf: plist)
                try assertEqual(dict?["CFBundleIdentifier"] as? String, Settings.domain)
            }
        }
        t.suite("InputDeviceChoice") {
            t.runTest(name: "no stored device: the system default") {
                try assertTrue(InputDeviceChoice.explicit(stored: nil, connected: ["a", "b"]) == nil)
            }
            t.runTest(name: "a stored device that is connected is chosen explicitly") {
                try assertEqual(InputDeviceChoice.explicit(stored: "b", connected: ["a", "b"]), "b")
            }
            t.runTest(name: "a stored device that is not connected: the system default") {
                try assertTrue(InputDeviceChoice.explicit(stored: "usb-mic", connected: ["a", "b"]) == nil)
                try assertTrue(InputDeviceChoice.explicit(stored: "usb-mic", connected: []) == nil)
            }
            t.runTest(name: "devices changed: restart when the effective device changes") {
                // the stored mic is plugged in while running on the default
                try assertTrue(InputDeviceChoice.restart(running: .some(nil), stored: "usb", connected: ["a", "usb"],
                                                         noDevice: false))
                // the stored mic is unplugged
                try assertTrue(InputDeviceChoice.restart(running: .some("usb"), stored: "usb", connected: ["a"],
                                                         noDevice: false))
            }
            t.runTest(name: "devices changed: restart when there was no device") {
                try assertTrue(InputDeviceChoice.restart(running: .some(nil), stored: nil, connected: ["a"],
                                                         noDevice: true))
            }
            t.runTest(name: "devices changed: nothing to do when the effective device is the same and working") {
                try assertFalse(InputDeviceChoice.restart(running: .some(nil), stored: nil, connected: ["a", "b"],
                                                          noDevice: false))
                try assertFalse(InputDeviceChoice.restart(running: .some("b"), stored: "b", connected: ["a", "b"],
                                                          noDevice: false))
            }
            t.runTest(name: "devices changed: the microphone is off - nothing to do") {
                try assertFalse(InputDeviceChoice.restart(running: nil, stored: "usb", connected: ["usb"], noDevice: true))
            }
        }
        t.suite("Version") {
            t.runTest(name: "VERSION is a plain semver") {
                let raw = try String(contentsOf: root.appendingPathComponent("VERSION"), encoding: .utf8)
                try assertTrue(AppVersion.isPlainSemver(raw.trimmingCharacters(in: .newlines)), "VERSION: \(raw)")
                try assertTrue(raw.hasSuffix("\n") && !raw.dropLast().contains("\n"), "one line with a newline")
            }
            t.runTest(name: "plain semver: three numbers, no prefix, no suffix, no leading zeros") {
                for good in ["0.1.0", "1.2.3", "10.20.30"] { try assertTrue(AppVersion.isPlainSemver(good), good) }
                for bad in ["v0.1.0", "0.1", "0.1.0-beta", "0.1.0 ", "01.1.0", "0.1.0.1", "", "a.b.c", "0.1.0\n"] {
                    try assertFalse(AppVersion.isPlainSemver(bad), bad)
                }
            }
            t.runTest(name: "the about line names app and core") {
                try assertEqual(AppVersion.line(app: "0.1.0", core: "0.12.0"), "termstats Desktop 0.1.0 · core 0.12.0")
                try assertEqual(AppVersion.line(app: nil, core: "0.12.0"), "termstats Desktop (dev build) · core 0.12.0")
            }
        }
    }
}
