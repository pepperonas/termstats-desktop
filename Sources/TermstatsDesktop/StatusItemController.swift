import AppKit
import DesktopCore
import ServiceManagement

/// The menu-bar item: Pause/Resume, Settings…, Launch at Login, Quit. Titles and states are
/// rebuilt each time the menu opens, so they always match the settings.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let isPaused: () -> Bool
    private let togglePause: () -> Void
    private let openSettings: () -> Void
    private let menuOpened: () -> Void

    /// `SMAppService.mainApp` only works from an app bundle; the bare binary cannot register.
    static var runsFromBundle: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    /// `SMAppService.mainApp.status` in words (read only; logged at launch).
    static var loginStatusText: String {
        guard runsFromBundle else { return "not available (bare binary)" }
        switch SMAppService.mainApp.status {
        case .enabled: return "enabled"
        case .notRegistered: return "not registered"
        case .requiresApproval: return "requires approval (System Settings > General > Login Items)"
        case .notFound: return "not found"
        @unknown default: return "unknown"
        }
    }

    init(isPaused: @escaping () -> Bool, togglePause: @escaping () -> Void, openSettings: @escaping () -> Void,
         menuOpened: @escaping () -> Void = {}) {
        self.menuOpened = menuOpened
        self.isPaused = isPaused
        self.togglePause = togglePause
        self.openSettings = openSettings
        super.init()
        if let button = item.button {
            let image = NSImage(systemSymbolName: "gauge.with.dots.needle.33percent", accessibilityDescription: "termstats Desktop")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "termstats Desktop"
        }
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        rebuildMenu()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menuOpened()
        rebuildMenu()
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        let pause = NSMenuItem(title: L10n.text(isPaused() ? .menuResume : .menuPause),
                               action: #selector(pauseClicked), keyEquivalent: "")
        pause.target = self
        menu.addItem(pause)

        let settings = NSMenuItem(title: L10n.text(.menuSettings), action: #selector(settingsClicked), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        let login = NSMenuItem(title: L10n.text(.menuLaunchAtLogin), action: #selector(loginClicked), keyEquivalent: "")
        login.target = self
        if Self.runsFromBundle {
            login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        } else {
            login.title += " " + L10n.text(.menuNeedsInstalledApp)
            login.isEnabled = false
        }
        menu.addItem(login)

        menu.addItem(.separator())
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let about = NSMenuItem(title: AppVersion.line(app: short, core: CoreBridge.version), action: nil, keyEquivalent: "")
        about.isEnabled = false
        menu.addItem(about)
        let quit = NSMenuItem(title: L10n.text(.menuQuit), action: #selector(quitClicked), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func pauseClicked() { togglePause() }
    @objc private func settingsClicked() { openSettings() }
    @objc private func quitClicked() { NSApp.terminate(nil) }

    @objc private func loginClicked() {
        guard Self.runsFromBundle else { return }
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            WallpaperController.note("launch at login: \(error.localizedDescription)")
        }
    }
}
