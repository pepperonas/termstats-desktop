import CoreGraphics
import Foundation

/// Where the grid sits inside a screen's visible frame.
public enum Anchor: String, Codable, CaseIterable, Sendable {
    case topLeft, top, topRight, left, center, right, bottomLeft, bottom, bottomRight

    /// An unknown name (a newer version's anchor, a typo) is the centre, not an error.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Anchor(rawValue: raw) ?? .center
    }

    /// -1 left/bottom, 0 centre, +1 right/top (AppKit's y points up).
    var horizontal: Int {
        switch self {
        case .topLeft, .left, .bottomLeft: return -1
        case .top, .center, .bottom: return 0
        case .topRight, .right, .bottomRight: return 1
        }
    }

    var vertical: Int {
        switch self {
        case .topLeft, .top, .topRight: return 1
        case .left, .center, .right: return 0
        case .bottomLeft, .bottom, .bottomRight: return -1
        }
    }

    /// The area a grid may fill: the visible frame less the inset on every side, the whole
    /// visible frame for the centre (which ignores the inset).
    public func fitArea(_ visible: CGSize, inset: Double) -> CGSize {
        guard self != .center else { return visible }
        return CGSize(width: max(0, visible.width - 2 * inset), height: max(0, visible.height - 2 * inset))
    }

    /// The grid's origin (points, AppKit coordinates) inside `visible`, on whole pixels:
    /// `inset` points from the anchored edges, centred on the other axis; the centre ignores
    /// the inset. A grid larger than the area keeps its anchored edge.
    public func origin(in visible: CGRect, size: CGSize, inset: Double, scale: CGFloat) -> CGPoint {
        let inset = CGFloat(inset)   // a centred axis does not read it
        func place(_ side: Int, _ lo: CGFloat, _ length: CGFloat, _ extent: CGFloat) -> CGFloat {
            switch side {
            case -1: return lo + inset
            case 1: return lo + length - extent - inset
            default: return lo + (length - extent) / 2
            }
        }
        let x = place(horizontal, visible.minX, visible.width, size.width)
        let y = place(vertical, visible.minY, visible.height, size.height)
        let s = max(scale, 1)
        return CGPoint(x: (x * s).rounded() / s, y: (y * s).rounded() / s)
    }
}

/// Everything the user can choose, stored as ONE JSON blob (Data) under `key` in the defaults
/// domain `domain`. Every field decodes on its own (`decodeIfPresent ?? default`, a value of
/// the wrong type counts as absent), so a blob from an older or newer version keeps what it
/// can, and garbage gives the defaults. Values are clamped to what the app can draw.
public struct Settings: Codable, Equatable, Sendable {
    // Views
    public var cpu = true
    public var memory = true
    public var network = true
    public var disk = true
    public var charts = true
    public var processes = true
    public var equalizer = false
    public var bpm = false
    public var level = false
    // Header and footer
    public var showHeader = true
    public var showClock = true
    public var showVersion = false
    public var showBrand = false
    // Appearance
    public var theme = "default"
    public var compact = false
    public var noBorder = false
    /// Points; nil = automatic (`GridMetrics.fit`).
    public var fontSize: Double? = nil
    public var backgroundOpacity = 0.9
    public var contentOpacity = 1.0
    // Placement
    public var anchor: Anchor = .center
    public var inset = 24.0
    public var maxColumns = 200
    public var maxRows = 60
    // Performance
    public var interval = 2.0
    /// 20, not 30: measured 3.0-3.7 % of a core with the equalizer alone at 30 fps (Task 8).
    public var audioFPS = 20
    public var pauseOnBattery = false
    /// Pause while macOS reports every wallpaper window covered (after a grace period).
    public var pauseWhenHidden = true
    /// Keep the drawing surfaces wired while running (`MemoryWiring`): fewer page faults, about
    /// 50 MB that the system cannot compress or swap.
    public var keepMemoryResident = true
    /// Display UUID strings (`CGDisplayCreateUUIDFromDisplayID`); empty = every display.
    public var displayIDs: [String] = []
    public var inputDeviceUID: String? = nil
    public var paused = false

    public static let domain = "io.celox.termstats-desktop"
    public static let key = "io.celox.termstats-desktop.settings"
    /// Posted in-process after the settings were saved (the app applies them).
    public static let didChange = Notification.Name("io.celox.termstats-desktop.settings.didChange")
    /// A DISTRIBUTED notification: re-read the settings from the defaults (Scripts/setting.sh).
    public static let reloadNotification = Notification.Name("io.celox.termstats-desktop.reload")

    public static let intervalRange: ClosedRange<Double> = 0.5...60
    public static let audioFPSRange: ClosedRange<Int> = 10...60
    public static let fontSizes: ClosedRange<Double> = 8...32
    public static let columnRange: ClosedRange<Int> = 40...1000   // the core's clamp
    public static let rowRange: ClosedRange<Int> = 8...500
    public static let insetRange: ClosedRange<Double> = 0...400

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case cpu, memory, network, disk, charts, processes, equalizer, bpm, level
        case showHeader, showClock, showVersion, showBrand
        case theme, compact, noBorder, fontSize, backgroundOpacity, contentOpacity
        case anchor, inset, maxColumns, maxRows
        case interval, audioFPS, pauseOnBattery, pauseWhenHidden, keepMemoryResident, displayIDs, inputDeviceUID, paused
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        /// The field, or the default when it is absent or of another type.
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        cpu = get(.cpu, d.cpu)
        memory = get(.memory, d.memory)
        network = get(.network, d.network)
        disk = get(.disk, d.disk)
        charts = get(.charts, d.charts)
        processes = get(.processes, d.processes)
        equalizer = get(.equalizer, d.equalizer)
        bpm = get(.bpm, d.bpm)
        level = get(.level, d.level)
        showHeader = get(.showHeader, d.showHeader)
        showClock = get(.showClock, d.showClock)
        showVersion = get(.showVersion, d.showVersion)
        showBrand = get(.showBrand, d.showBrand)
        theme = get(.theme, d.theme)
        compact = get(.compact, d.compact)
        noBorder = get(.noBorder, d.noBorder)
        fontSize = get(.fontSize, d.fontSize)
        backgroundOpacity = get(.backgroundOpacity, d.backgroundOpacity)
        contentOpacity = get(.contentOpacity, d.contentOpacity)
        anchor = get(.anchor, d.anchor)
        inset = get(.inset, d.inset)
        maxColumns = get(.maxColumns, d.maxColumns)
        maxRows = get(.maxRows, d.maxRows)
        interval = get(.interval, d.interval)
        audioFPS = get(.audioFPS, d.audioFPS)
        pauseOnBattery = get(.pauseOnBattery, d.pauseOnBattery)
        pauseWhenHidden = get(.pauseWhenHidden, d.pauseWhenHidden)
        keepMemoryResident = get(.keepMemoryResident, d.keepMemoryResident)
        displayIDs = get(.displayIDs, d.displayIDs)
        inputDeviceUID = get(.inputDeviceUID, d.inputDeviceUID)
        paused = get(.paused, d.paused)
        self = clamped()
    }

    /// The same settings with every number inside its range (NaN takes the default).
    public func clamped() -> Settings {
        func clamp<T: Comparable>(_ v: T, _ r: ClosedRange<T>) -> T { min(max(v, r.lowerBound), r.upperBound) }
        func finite(_ v: Double, _ fallback: Double) -> Double { v.isFinite ? v : fallback }
        let d = Settings()
        var s = self
        s.interval = clamp(finite(interval, d.interval), Self.intervalRange)
        s.audioFPS = clamp(audioFPS, Self.audioFPSRange)
        s.backgroundOpacity = clamp(finite(backgroundOpacity, d.backgroundOpacity), 0...1)
        s.contentOpacity = clamp(finite(contentOpacity, d.contentOpacity), 0...1)
        s.inset = clamp(finite(inset, d.inset), Self.insetRange)
        s.maxColumns = clamp(maxColumns, Self.columnRange)
        s.maxRows = clamp(maxRows, Self.rowRange)
        s.fontSize = fontSize.map { clamp(finite($0, Self.fontSizes.lowerBound), Self.fontSizes) }
        return s
    }

    /// What the core draws.
    /// `coreOptions` with the interval in effect (the plan's: doubled on low power).
    public func coreOptions(interval: Double) -> CoreOptions {
        var o = coreOptions
        o.interval = interval
        return o
    }

    public var coreOptions: CoreOptions {
        typealias V = CoreOptions.View
        typealias C = CoreOptions.Chrome
        let views: [(Bool, UInt32)] = [(cpu, V.cpu), (memory, V.memory), (network, V.network), (disk, V.disk),
                                       (charts, V.charts), (processes, V.processes),
                                       (equalizer, V.equalizer), (bpm, V.bpm), (level, V.level)]
        // The footer only carries the brand line here, so it goes with it; the key hint never
        // shows (nobody types into the desktop).
        let chrome: [(Bool, UInt32)] = [(showHeader, C.header), (showClock, C.clock), (showVersion, C.version),
                                        (showBrand, C.brand), (showBrand, C.footer)]
        return CoreOptions(views: views.reduce(0) { $1.0 ? $0 | $1.1 : $0 },
                           chrome: chrome.reduce(0) { $1.0 ? $0 | $1.1 : $0 },
                           interval: clamped().interval, compact: compact, noBorder: noBorder, theme: theme)
    }

    /// True when a change between the two needs the windows rebuilt (grid size or place).
    public func geometryDiffers(from other: Settings) -> Bool {
        fontSize != other.fontSize || anchor != other.anchor || inset != other.inset
            || maxColumns != other.maxColumns || maxRows != other.maxRows || displayIDs != other.displayIDs
    }

    /// `displayIDs` after the user (un)checks `id`. `[]` means every display: unchecking one
    /// from there keeps the other connected ones, checking the last unchecked one gives `[]`
    /// again, and the last checked display cannot be unchecked. Stored ids of displays that
    /// are not connected stay.
    public static func displays(_ ids: [String], setting id: String, on: Bool, connected: [String]) -> [String] {
        var chosen = ids.isEmpty ? connected : ids
        if on {
            if !chosen.contains(id) { chosen.append(id) }
        } else {
            let rest = chosen.filter { $0 != id }
            guard rest.contains(where: connected.contains) else { return ids }
            chosen = rest
        }
        return connected.allSatisfy(chosen.contains) && chosen.allSatisfy(connected.contains) ? [] : chosen
    }

    // MARK: Storage

    /// The defaults domain the app uses: `domain` either way. Inside the bundle (id == domain)
    /// that is `.standard` - UserDefaults rejects a suite named like the own bundle id; the bare
    /// binary and the tests name the suite explicitly (`defaultsChoice`).
    public static var store: UserDefaults {
        switch defaultsChoice(bundleIdentifier: Bundle.main.bundleIdentifier) {
        case .standard: return .standard
        case .suite(let name): return UserDefaults(suiteName: name) ?? .standard
        }
    }

    /// The settings in `data`, the defaults for anything unreadable.
    public static func decode(_ data: Data) -> Settings {
        (try? JSONDecoder().decode(Settings.self, from: data)) ?? Settings()
    }

    public static func load(from defaults: UserDefaults = Settings.store) -> Settings {
        defaults.data(forKey: key).map(decode) ?? Settings()
    }

    public func save(to defaults: UserDefaults = Settings.store) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(self) { defaults.set(data, forKey: Self.key) }
    }
}
