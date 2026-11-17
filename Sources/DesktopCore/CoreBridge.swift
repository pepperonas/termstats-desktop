import CTermstatsCore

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
        /// The audio views. ⚠️ The linked core (ABI 1) does not draw them yet and ignores
        /// their bits; they arrive with the audio core.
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

/// The termstats core: samples the machine and draws the dashboard into a cell grid.
/// Not thread-safe - use one bridge from one thread at a time.
public final class CoreBridge {
    private let core: OpaquePointer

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
        _ = ts_sample(core, now)
    }

    /// Draws the dashboard into a grid of `width` x `height` cells (clamped by the core to
    /// 40...1000 x 8...500; the frame carries the sizes used). See `GridFrame` for how long it lives.
    public func draw(width: Int, height: Int, now: Double) -> GridFrame? {
        let w = UInt32(clamping: max(width, 0))
        let h = UInt32(clamping: max(height, 0))
        var out = TsFrame()
        guard ts_draw(core, w, h, now, &out) == 0, let cells = out.cells else { return nil }
        let dirty = out.dirty_len == 0 || out.dirty_rows == nil
            ? [] : UnsafeBufferPointer(start: out.dirty_rows, count: Int(out.dirty_len)).map(Int.init)
        return GridFrame(width: Int(out.w), height: Int(out.h),
                         cells: UnsafeBufferPointer(start: cells, count: Int(out.w) * Int(out.h)),
                         dirtyRows: dirty, themeBG: out.theme_bg, themeText: out.theme_text)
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
