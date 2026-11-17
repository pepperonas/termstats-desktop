import CTermstatsCore
import os

/// What the core draws: sections (`views`), header/footer content (`chrome`), the sampling
/// interval the chart titles are computed from, and the theme by name (see `CoreBridge.themes`).
public struct CoreOptions: Equatable, Sendable {
    /// Bits of `views` (the header's TS_VIEW_*).
    public enum View {
        public static let cpu: UInt32 = 1
        public static let memory: UInt32 = 2
        public static let network: UInt32 = 4
        public static let disk: UInt32 = 8
        public static let charts: UInt32 = 16
        public static let processes: UInt32 = 32
        /// The microphone views (ABI 2): fed through `CoreBridge.feed`, analysed inside `draw`.
        public static let equalizer: UInt32 = 64
        public static let bpm: UInt32 = 128
        public static let level: UInt32 = 256
    }

    /// Bits of `chrome` (the header's TS_CHROME_*).
    public enum Chrome {
        public static let header: UInt32 = 1
        public static let clock: UInt32 = 2
        public static let version: UInt32 = 4
        public static let footer: UInt32 = 8
        public static let hint: UInt32 = 16
        public static let brand: UInt32 = 32
    }

    public static let dashboardViews: UInt32 = 63
    public static let audioViews: UInt32 = 448
    public static let allChrome: UInt32 = 63

    public var views: UInt32
    public var chrome: UInt32
    public var interval: Double
    public var compact: Bool
    public var noBorder: Bool
    public var theme: String

    public init(views: UInt32 = CoreOptions.dashboardViews, chrome: UInt32 = CoreOptions.allChrome,
                interval: Double = 1.0, compact: Bool = false, noBorder: Bool = false, theme: String = "default") {
        self.views = views
        self.chrome = chrome
        self.interval = interval
        self.compact = compact
        self.noBorder = noBorder
        self.theme = theme
    }

    /// The C struct, or nil when the theme name does not fit its 32 bytes with the NUL
    /// (or carries a NUL itself) - truncating could turn it into another, valid name.
    func cOptions() -> TsOptions? {
        let name = Array(theme.utf8)
        guard name.count < 32, !name.contains(0) else { return nil }
        var opts = TsOptions()
        opts.views = views
        opts.chrome = chrome
        opts.interval = interval
        opts.compact = compact ? 1 : 0
        opts.no_border = noBorder ? 1 : 0
        withUnsafeMutableBytes(of: &opts.theme) { bytes in
            for (i, byte) in name.enumerated() { bytes[i] = byte }
        }
        return opts
    }
}

/// One cell of the grid. `ch` is a Unicode scalar; `fg`/`bg` are 0xRRGGBB or
/// `GridCell.defaultColor` ("the surface's own colour").
public struct GridCell: Equatable, Sendable {
    public static let defaultColor: UInt32 = 0xFF00_0000

    public var ch: UInt32
    public var fg: UInt32
    public var bg: UInt32
    public var bold: Bool

    public init(ch: UInt32, fg: UInt32, bg: UInt32, bold: Bool) {
        self.ch = ch
        self.fg = fg
        self.bg = bg
        self.bold = bold
    }

    public init(_ cell: TsCell) {
        self.init(ch: cell.ch, fg: cell.fg, bg: cell.bg, bold: cell.bold != 0)
    }

    /// The character, a space for anything that is not a printable scalar.
    public var character: Character {
        guard ch >= 0x20, let scalar = Unicode.Scalar(ch) else { return " " }
        return Character(scalar)
    }
}

/// One drawn frame. ⚠️ `cells` points into the core's memory and is valid only until the
/// next call on the same `CoreBridge` (any of `set`, `sample`, `draw`) or until the bridge
/// is released: read it, copy what you need, never keep it.
public struct GridFrame {
    public let width: Int
    public let height: Int
    /// `width * height` cells, row-major.
    public let cells: UnsafeBufferPointer<TsCell>
    /// The rows that differ from the previous `draw` (all of them after a size or options change), ascending.
    public let dirtyRows: [Int]
    public let themeBG: UInt32
    public let themeText: UInt32

    public init(width: Int, height: Int, cells: UnsafeBufferPointer<TsCell>, dirtyRows: [Int],
                themeBG: UInt32, themeText: UInt32) {
        self.width = width
        self.height = height
        self.cells = cells
        self.dirtyRows = dirtyRows
        self.themeBG = themeBG
        self.themeText = themeText
    }

    public func cell(x: Int, y: Int) -> GridCell {
        GridCell(cells[y * width + x])
    }

    /// Row `y` as plain text, trailing spaces kept.
    public func text(row y: Int) -> String {
        var line = ""
        line.reserveCapacity(width)
        for x in 0..<width { line.append(cell(x: x, y: y).character) }
        return line
    }
}

/// Which parts of a frame `CoreBridge.draw` draws anew (the header's TS_REGION_*). A part not
/// asked for keeps its cells from the previous draw; a new size or new options draw both anyway.
public struct Regions: OptionSet, Equatable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let dashboard = Regions(rawValue: 1)
    public static let audio = Regions(rawValue: 2)
    public static let all: Regions = [.dashboard, .audio]
}

/// What the audio panels say when they cannot listen (the header's TS_AUDIO_*): the core draws
/// the explanation itself.
public enum AudioState: Int32, Sendable {
    case running = 0
    case noPermission = 1
    case noDevice = 2
}

/// The termstats core: samples the machine and draws the dashboard into a cell grid.
/// Not thread-safe - use one bridge from one thread at a time, with ONE exception: `feed` may
/// be called from any thread (the audio thread) while another one draws. ⚠️ No feed may run
/// or follow once the bridge is released (`ts_free`): hand the audio thread an `AudioFeed`,
/// which holds the bridge, so the bridge cannot be freed while a tap can still call it.
public final class CoreBridge {
    private let core: OpaquePointer
    private static let log = Logger(subsystem: "io.celox.termstats-desktop", category: "core")
    /// The first failure of each kind is logged once (a frozen wallpaper leaves an explanation).
    private var failures = OnceLog()

    /// nil when the options are refused (unknown theme, interval not a positive number).
    public init?(options: CoreOptions) {
        guard var opts = options.cOptions(), let core = ts_create(&opts) else { return nil }
        self.core = core
    }

    deinit {
        ts_free(core)
    }

    /// Changes what is drawn; the samples stay. Returns false (and changes nothing) when refused.
    @discardableResult
    public func set(options: CoreOptions) -> Bool {
        guard var opts = options.cOptions() else { return false }
        return ts_set_options(core, &opts) == 0
    }

    /// Reads the machine. `now` is a monotonic time in seconds.
    public func sample(now: Double) {
        let code = ts_sample(core, now)
        if code != 0 && failures.first("sample") {
            Self.log.error("ts_sample failed (\(code, privacy: .public)); later failures are not logged")
        }
    }

    /// Draws `regions` of the frame into a grid of `width` x `height` cells (clamped by the core
    /// to 40...1000 x 8...500; the frame carries the sizes used) and analyses the audio fed
    /// since the last draw. See `GridFrame` for how long it lives.
    public func draw(width: Int, height: Int, now: Double, regions: Regions = .all) -> GridFrame? {
        let w = UInt32(clamping: max(width, 0))
        let h = UInt32(clamping: max(height, 0))
        var out = TsFrame()
        let code = ts_draw(core, w, h, now, regions.rawValue, &out)
        guard code == 0, let cells = out.cells else {
            if failures.first("draw") {
                Self.log.error("ts_draw failed (\(code, privacy: .public), cells \(out.cells == nil ? "missing" : "present", privacy: .public)); later failures are not logged")
            }
            return nil
        }
        let dirty = out.dirty_len == 0 || out.dirty_rows == nil
            ? [] : UnsafeBufferPointer(start: out.dirty_rows, count: Int(out.dirty_len)).map(Int.init)
        return GridFrame(width: Int(out.w), height: Int(out.h),
                         cells: UnsafeBufferPointer(start: cells, count: Int(out.w) * Int(out.h)),
                         dirtyRows: dirty, themeBG: out.theme_bg, themeText: out.theme_text)
    }

    /// Mono samples in -1...1 at `sampleRate` (4000...768000 Hz). ANY thread, also while another
    /// thread draws: the core only copies them into a guarded ring of two seconds. Returns false
    /// when refused (rate out of range).
    @discardableResult
    public func feed(_ samples: UnsafePointer<Float>, count: Int, sampleRate: Double) -> Bool {
        guard count > 0 else { return true }
        return ts_feed_audio(core, samples, count, sampleRate) == 0
    }

    /// What the audio panels show: the analysis, or why there is none.
    public func setAudioState(_ state: AudioState) {
        _ = ts_audio_state(core, state.rawValue)
    }

    /// The ABI the linked core speaks (the header's TS_ABI must agree).
    public static var abiVersion: UInt32 { ts_abi_version() }

    /// The theme names the core knows, in its order.
    public static var themes: [String] {
        (0..<ts_theme_count()).compactMap { ts_theme_name($0).map { String(cString: $0) } }
    }

    /// The core's version (termstats-native's crate version).
    public static var version: String { String(cString: ts_version()) }
}
