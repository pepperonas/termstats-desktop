import Foundation

/// The app's own texts (menu and settings window) in English and German, picked by the first
/// preferred language. The dashboard itself is not translated.
public enum L10n {
    public enum Language: String, CaseIterable, Sendable { case en, de }

    public enum Key: String, CaseIterable, Sendable {
        // Menu
        case menuPause, menuResume, menuSettings, menuLaunchAtLogin, menuNeedsInstalledApp, menuQuit
        // Window
        case windowTitle, tabViews, tabAppearance, tabPlacement, tabPerformance, tabAudio
        // Views tab
        case sectionDashboard, sectionAudio, sectionHeaderFooter
        case viewCPU, viewMemory, viewNetwork, viewDisk, viewCharts, viewProcesses
        case viewEqualizer, viewBPM, viewLevel, audioMicrophoneNote
        case showHeader, showClock, showVersion, showBrand
        // Appearance tab
        case theme, compact, noBorder, fontSize, fontSizeAuto, backgroundOpacity, contentOpacity
        // Placement tab
        case anchor, inset, maxColumns, maxRows, displays, displaysNote
        case anchorTopLeft, anchorTop, anchorTopRight, anchorLeft, anchorCenter, anchorRight
        case anchorBottomLeft, anchorBottom, anchorBottomRight
        // Performance tab
        case interval, paused, pauseOnBattery, pauseWhenHidden, keepMemoryResident, audioFPS
        // Audio tab
        case inputDevice, inputDeviceDefault
    }

    private static let table: [Key: (en: String, de: String)] = [
        .menuPause: ("Pause", "Pausieren"),
        .menuResume: ("Resume", "Fortsetzen"),
        .menuSettings: ("Settings…", "Einstellungen …"),
        .menuLaunchAtLogin: ("Launch at Login", "Bei Anmeldung starten"),
        .menuNeedsInstalledApp: ("(needs the installed app)", "(nur in der installierten App)"),
        .menuQuit: ("Quit termstats Desktop", "termstats Desktop beenden"),
        .windowTitle: ("termstats Desktop Settings", "termstats Desktop – Einstellungen"),
        .tabViews: ("Views", "Ansichten"),
        .tabAppearance: ("Appearance", "Darstellung"),
        .tabPlacement: ("Placement", "Platzierung"),
        .tabPerformance: ("Performance", "Leistung"),
        .tabAudio: ("Audio", "Audio"),
        .sectionDashboard: ("Dashboard", "Dashboard"),
        .sectionAudio: ("Microphone", "Mikrofon"),
        .sectionHeaderFooter: ("Header and footer", "Kopf- und Fußzeile"),
        .viewCPU: ("CPU", "CPU"),
        .viewMemory: ("Memory", "Arbeitsspeicher"),
        .viewNetwork: ("Network", "Netzwerk"),
        .viewDisk: ("Disks", "Datenträger"),
        .viewCharts: ("Charts", "Verlaufsgrafiken"),
        .viewProcesses: ("Processes", "Prozesse"),
        .viewEqualizer: ("Equalizer", "Equalizer"),
        .viewBPM: ("Tempo (BPM)", "Tempo (BPM)"),
        .viewLevel: ("Level (dB)", "Pegel (dB)"),
        .audioMicrophoneNote: ("Uses the microphone. The orange indicator in the menu bar stays on while an audio view is active.",
                               "Nutzt das Mikrofon. Der orangefarbene Punkt in der Menüleiste leuchtet, solange eine Audio-Ansicht aktiv ist."),
        .showHeader: ("Header line", "Kopfzeile"),
        .showClock: ("Clock", "Uhrzeit"),
        .showVersion: ("Version", "Version"),
        .showBrand: ("Brand line", "Markenzeile"),
        .theme: ("Theme", "Farbschema"),
        .compact: ("Compact", "Kompakt"),
        .noBorder: ("No borders", "Ohne Rahmen"),
        .fontSize: ("Font size", "Schriftgröße"),
        .fontSizeAuto: ("Automatic", "Automatisch"),
        .backgroundOpacity: ("Background opacity", "Deckkraft Hintergrund"),
        .contentOpacity: ("Content opacity", "Deckkraft Inhalt"),
        .anchor: ("Position", "Position"),
        .inset: ("Distance from the edge", "Abstand zum Rand"),
        .maxColumns: ("Maximum columns", "Höchstens Spalten"),
        .maxRows: ("Maximum rows", "Höchstens Zeilen"),
        .displays: ("Displays", "Bildschirme"),
        .displaysNote: ("All checked = every display, also ones connected later.",
                        "Alle angehakt = jeder Bildschirm, auch später angeschlossene."),
        .anchorTopLeft: ("Top left", "Oben links"),
        .anchorTop: ("Top", "Oben"),
        .anchorTopRight: ("Top right", "Oben rechts"),
        .anchorLeft: ("Left", "Links"),
        .anchorCenter: ("Centre", "Mitte"),
        .anchorRight: ("Right", "Rechts"),
        .anchorBottomLeft: ("Bottom left", "Unten links"),
        .anchorBottom: ("Bottom", "Unten"),
        .anchorBottomRight: ("Bottom right", "Unten rechts"),
        .interval: ("Update every", "Aktualisieren alle"),
        .paused: ("Paused", "Pausiert"),
        .pauseOnBattery: ("Pause on battery", "Im Akkubetrieb pausieren"),
        .pauseWhenHidden: ("Pause while the desktop is covered", "Pausieren, solange der Schreibtisch verdeckt ist"),
        .keepMemoryResident: ("Keep the drawing memory resident (less CPU, pins that memory)",
                              "Zeichenspeicher im RAM festhalten (weniger CPU, belegt diesen Speicher fest)"),
        .audioFPS: ("Audio frames per second", "Audio-Bilder pro Sekunde"),
        .inputDevice: ("Input device", "Eingabegerät"),
        .inputDeviceDefault: ("System default", "Systemstandard")
    ]

    /// The language for a list of preferred languages: German when the first one is German.
    public static func language(for preferred: [String]) -> Language {
        preferred.first?.lowercased().hasPrefix("de") == true ? .de : .en
    }

    public static var current: Language { language(for: Locale.preferredLanguages) }

    public static func text(_ key: Key, _ language: Language) -> String {
        guard let entry = table[key] else { return key.rawValue }
        return language == .de ? entry.de : entry.en
    }

    public static func text(_ key: Key) -> String { text(key, current) }

    /// Keys without an entry in the table (a test requires none).
    public static var missingKeys: [Key] { Key.allCases.filter { table[$0] == nil } }

    public static func anchorName(_ anchor: Anchor, _ language: Language = current) -> String {
        let key: Key = switch anchor {
        case .topLeft: .anchorTopLeft
        case .top: .anchorTop
        case .topRight: .anchorTopRight
        case .left: .anchorLeft
        case .center: .anchorCenter
        case .right: .anchorRight
        case .bottomLeft: .anchorBottomLeft
        case .bottom: .anchorBottom
        case .bottomRight: .anchorBottomRight
        }
        return text(key, language)
    }
}
