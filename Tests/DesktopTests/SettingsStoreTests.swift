import DesktopCore
import Foundation

/// Stands in for the settings window: shows what the store tells it, writes one field at a time.
@MainActor
final class FakeWindow {
    let store: SettingsStore
    private(set) var shown: Settings
    init(store: SettingsStore) {
        self.store = store
        shown = store.current
        store.observe { [weak self] _, new, _ in self?.shown = new }
    }
    func setTheme(_ name: String) { store.update(from: .window) { $0.theme = name } }
}

@MainActor
enum SettingsStoreTests {
    static func run() {
        let t = TestRunner.shared
        t.suite("SettingsStore") {
            t.runTest(name: "the menu's Pause is visible to an open window before its next write") {
                let store = SettingsStore(Settings())
                let window = FakeWindow(store: store)
                store.update(from: .menu) { $0.paused.toggle() }
                try assertTrue(window.shown.paused, "the window still shows the old pause state")
            }
            t.runTest(name: "a window write after the menu's Pause does not revert the pause") {
                let store = SettingsStore(Settings())
                let window = FakeWindow(store: store)
                store.update(from: .menu) { $0.paused = true }
                window.setTheme("nord")
                try assertTrue(store.current.paused, "the window's theme change resumed the dashboard")
                try assertEqual(store.current.theme, "nord")
            }
            t.runTest(name: "a reload while the window is open: visible, and not reverted by the next write") {
                var saved: [Settings] = []
                let store = SettingsStore(Settings()) { saved.append($0) }
                let window = FakeWindow(store: store)
                var reloaded = Settings()
                (reloaded.anchor, reloaded.processes) = (.topLeft, false)
                store.replace(reloaded, from: .reload)
                try assertEqual(window.shown.anchor, .topLeft)
                try assertEqual(saved.count, 0, "a reload came from the defaults: not saved back")
                window.setTheme("gruvbox")
                try assertEqual(store.current.anchor, .topLeft)
                try assertFalse(store.current.processes)
                try assertEqual(saved.last?.theme, "gruvbox")
                try assertEqual(saved.last?.anchor, .topLeft)
            }
            t.runTest(name: "observers hear old, new and the source") {
                let store = SettingsStore(Settings())
                var heard: [(Bool, Bool, SettingsStore.Source)] = []
                store.observe { old, new, source in heard.append((old.paused, new.paused, source)) }
                store.update(from: .menu) { $0.paused = true }
                try assertEqual(heard.count, 1)
                try assertTrue(!heard[0].0 && heard[0].1 && heard[0].2 == .menu)
            }
            t.runTest(name: "an update is clamped and persisted") {
                var saved: Settings?
                let store = SettingsStore(Settings()) { saved = $0 }
                store.update(from: .window) { $0.interval = 0 }
                try assertEqual(store.current.interval, 0.5)
                try assertEqual(saved?.interval, 0.5)
            }
            t.runTest(name: "unobserve stops the calls") {
                let store = SettingsStore(Settings())
                var calls = 0
                let token = store.observe { _, _, _ in calls += 1 }
                store.unobserve(token)
                store.update(from: .menu) { $0.paused = true }
                try assertEqual(calls, 0)
            }
            t.runTest(name: "opacity to alpha clamps and never traps") {
                try assertEqual(Settings.alpha(0.5), 128)
                try assertEqual(Settings.alpha(1), 255)
                try assertEqual(Settings.alpha(2), 255)
                try assertEqual(Settings.alpha(-1), 0)
                try assertEqual(Settings.alpha(.nan), 0)
                try assertEqual(Settings.alpha(.infinity), 255)
                try assertEqual(Settings.alpha(-.infinity), 0)
            }
        }
    }
}
