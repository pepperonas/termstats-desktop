import CTermstatsCore
import CoreGraphics

/// Writes a `GridFrame` into a BGRA premultiplied pixel buffer (`cols*cellW x rows*cellH`),
/// one cell at a time. It remembers what it wrote (a shadow grid) and only scans the rows it
/// is told to scan, so an unchanged frame costs nothing and a changed one only its cells.
///
/// Colours: the theme background at `bgAlpha` under every cell; a cell's own bg, braille dots,
/// block elements and glyphs are blended over it with `contentAlpha`. Braille (U+2800-28FF)
/// and block elements (U+2580-259F) are drawn as rectangles, everything else from `GlyphAtlas`.
///
/// The shadow describes the buffer this blitter wrote last: one blitter per buffer.
public final class Blitter {
    public let metrics: GridMetrics
    public let cols: Int
    public let rows: Int
    public let atlas: GlyphAtlas

    /// What each cell of the buffer shows: resolved colours, so a theme change is a change.
    private struct Shown: Equatable {
        var ch: UInt32
        var fg: UInt32
        var bg: UInt32
        var bold: Bool
    }

    /// `cols * rows` cells; a raw buffer so the per-cell compare carries no exclusivity checks.
    private let shadow: UnsafeMutablePointer<Shown>
    /// Colour tables for glyph cells: entry `a` is the text colour at coverage `a` over the cell's
    /// background, keyed by (fg, background pixel, content alpha). A glyph cell is then ONE pass
    /// of table lookups - no background fill first, no blend arithmetic per pixel.
    private var tables: [UInt64: UnsafeMutablePointer<UInt32>] = [:]
    private var lastTable: (key: UInt64, table: UnsafeMutablePointer<UInt32>)?
    static let maxTables = 512
    private var primed = false
    private var lastLook: (bg: UInt32, text: UInt32, bgAlpha: UInt8, contentAlpha: UInt8)?
    /// The part of the grid the last drawn frame covered.
    private var lastSize: (w: Int, h: Int)?

    public init(metrics: GridMetrics, cols: Int, rows: Int) {
        self.metrics = metrics
        self.cols = max(0, cols)
        self.rows = max(0, rows)
        atlas = GlyphAtlas(metrics: metrics)
        shadow = .allocate(capacity: max(1, self.cols * self.rows))
        shadow.initialize(repeating: Shown(ch: 0, fg: 0, bg: 0, bold: false), count: max(1, self.cols * self.rows))
    }

    deinit {
        shadow.deallocate()
        for table in tables.values { table.deallocate() }
    }

    /// The pixel buffer size this blitter writes.
    public var pixelWidth: Int { cols * metrics.cellW }
    public var pixelHeight: Int { rows * metrics.cellH }

    /// Scans `frame.dirtyRows` (every row when `force`, on the first call, or when the theme
    /// colours or alphas changed) and writes the cells that differ from what this buffer shows.
    /// Returns the number of cells written.
    @discardableResult
    public func blit(frame: GridFrame, into buffer: UnsafeMutableRawPointer, bytesPerRow: Int,
                     bgAlpha: UInt8, contentAlpha: UInt8, force: Bool) -> Int {
        blit(frame: frame, rows: frame.dirtyRows, into: buffer, bytesPerRow: bytesPerRow,
             bgAlpha: bgAlpha, contentAlpha: contentAlpha, force: force)
    }

    /// As above, scanning `rows` instead of the frame's dirty rows: a buffer that missed
    /// frames needs the rows dirtied since it was last written, not only the latest ones.
    @discardableResult
    public func blit(frame: GridFrame, rows scan: [Int], into buffer: UnsafeMutableRawPointer, bytesPerRow: Int,
                     bgAlpha: UInt8, contentAlpha: UInt8, force: Bool) -> Int {
        let look = (frame.themeBG & 0xFF_FFFF, frame.themeText & 0xFF_FFFF, bgAlpha, contentAlpha)
        let w = min(cols, frame.width), h = min(rows, frame.height)
        // Nothing is drawn (and nothing remembered) for a frame or buffer that cannot be read
        // or written whole: the next good frame must still be a first frame.
        guard cols > 0, rows > 0, w > 0, h > 0, frame.cells.count >= frame.width * frame.height,
              bytesPerRow >= pixelWidth * 4 else { return 0 }

        var all = force || !primed
        if let last = lastLook, last != look { all = true }
        // A frame of another size than the last one: the cells it no longer covers are stale.
        if let last = lastSize, last != (w, h) { all = true }
        lastLook = look
        lastSize = (w, h)
        primed = true

        let stride = bytesPerRow / 4
        let pixels = buffer.assumingMemoryBound(to: UInt32.self)
        let ctx = Paint(bg: look.0, text: look.1, bgAlpha: bgAlpha, contentAlpha: contentAlpha)
        // What a cell outside the frame shows: the background, like a space.
        let blank = Shown(ch: 0x20, fg: ctx.text, bg: GridCell.defaultColor, bold: false)
        var written = 0
        let cellW = metrics.cellW, cellH = metrics.cellH
        let cells = frame.cells.baseAddress!

        func scanRow(_ y: Int) {
            let shadowRow = shadow + y * cols
            let pixelRow = pixels + y * cellH * stride
            for x in 0..<cols {
                let cell: Shown
                if y < h && x < w {
                    let raw = cells[y * frame.width + x]
                    cell = Shown(ch: raw.ch,
                                 fg: raw.fg == GridCell.defaultColor ? ctx.text : raw.fg & 0xFF_FFFF,
                                 bg: raw.bg == GridCell.defaultColor ? GridCell.defaultColor : raw.bg & 0xFF_FFFF,
                                 bold: raw.bold != 0)
                } else {
                    cell = blank
                }
                if !all && shadowRow[x] == cell { continue }
                shadowRow[x] = cell
                draw(cell, at: pixelRow + x * cellW, stride: stride, ctx)
                written += 1
            }
        }

        if all {
            for y in 0..<rows { scanRow(y) }
        } else {
            for y in scan where y >= 0 && y < h { scanRow(y) }
        }
        return written
    }

    /// The colour table for `fg` over the pixel `base` at content alpha `contentAlpha`.
    @inline(__always)
    private func table(fg: UInt32, base: UInt32, contentAlpha: UInt32) -> UnsafeMutablePointer<UInt32> {
        let key = UInt64(fg & 0xFF_FFFF) << 40 | UInt64(contentAlpha & 255) << 32 | UInt64(base)
        if let last = lastTable, last.key == key { return last.table }
        let table: UnsafeMutablePointer<UInt32>
        if let cached = tables[key] {
            table = cached
        } else {
            if tables.count >= Self.maxTables {
                for t in tables.values { t.deallocate() }
                tables.removeAll(keepingCapacity: true)
            }
            table = .allocate(capacity: 256)
            for a in 0..<256 { table[a] = Paint.over(fg, UInt32(a) * contentAlpha / 255, base) }
            tables[key] = table
        }
        lastTable = (key, table)
        return table
    }

    /// Premultiplied colour arithmetic for one blit.
    private struct Paint {
        let text: UInt32
        let base: UInt32          // theme bg at bgAlpha, premultiplied BGRA
        let contentAlpha: UInt32

        init(bg: UInt32, text: UInt32, bgAlpha: UInt8, contentAlpha: UInt8) {
            self.text = text
            base = Paint.premultiplied(bg, alpha: UInt32(bgAlpha))
            self.contentAlpha = UInt32(contentAlpha)
        }

        static func premultiplied(_ rgb: UInt32, alpha a: UInt32) -> UInt32 {
            let r = ((rgb >> 16) & 255) * a, g = ((rgb >> 8) & 255) * a, b = (rgb & 255) * a
            return a << 24 | ((r + 127) / 255) << 16 | ((g + 127) / 255) << 8 | ((b + 127) / 255)
        }

        /// `rgb` with coverage `a` (0...255) over the premultiplied pixel `under`.
        @inline(__always)
        static func over(_ rgb: UInt32, _ a: UInt32, _ under: UInt32) -> UInt32 {
            if a == 0 { return under }
            let na = 255 - a
            let r = (((rgb >> 16) & 255) * a + ((under >> 16) & 255) * na + 127) / 255
            let g = (((rgb >> 8) & 255) * a + ((under >> 8) & 255) * na + 127) / 255
            let b = ((rgb & 255) * a + (under & 255) * na + 127) / 255
            let alpha = (255 * a + (under >> 24) * na + 127) / 255
            return alpha << 24 | r << 16 | g << 8 | b
        }
    }

    @inline(__always)
    private func fill(_ p: UnsafeMutablePointer<UInt32>, stride: Int, _ x: Int, _ y: Int, _ w: Int, _ h: Int,
                      _ value: UInt32) {
        guard w > 0, h > 0 else { return }
        for yy in y..<(y + h) {
            (p + yy * stride + x).update(repeating: value, count: w)
        }
    }

    // Braille dot bit -> (column, row) of the 2x4 grid.
    private static let brailleDots: [(bit: UInt32, cx: Int, cy: Int)] = [
        (0x01, 0, 0), (0x02, 0, 1), (0x04, 0, 2), (0x40, 0, 3),
        (0x08, 1, 0), (0x10, 1, 1), (0x20, 1, 2), (0x80, 1, 3)
    ]

    // Quadrants U+2596-259F as bits: 1 upper-left, 2 upper-right, 4 lower-left, 8 lower-right.
    private static let quadrants: [UInt8] = [4, 8, 1, 1 | 4 | 8, 1 | 8, 1 | 2 | 4, 1 | 2 | 8, 2, 2 | 4, 2 | 4 | 8]

    private func draw(_ cell: Shown, at p: UnsafeMutablePointer<UInt32>, stride: Int, _ ctx: Paint) {
        let cw = metrics.cellW, chh = metrics.cellH
        let base = cell.bg == GridCell.defaultColor ? ctx.base : Paint.over(cell.bg, ctx.contentAlpha, ctx.base)
        let ch = cell.ch
        let isShape = (ch >= 0x2800 && ch <= 0x28FF) || (ch >= 0x2580 && ch <= 0x259F)
        if ch > 0x20 && !isShape {
            drawGlyph(cell, at: p, stride: stride, base: base, contentAlpha: ctx.contentAlpha)
            return
        }
        let solid = Paint.over(cell.fg, ctx.contentAlpha, base)
        // Shapes that cover the whole cell need no background under them.
        if ch == 0x2588 { fill(p, stride: stride, 0, 0, cw, chh, solid); return }
        if ch >= 0x2591 && ch <= 0x2593 {
            fill(p, stride: stride, 0, 0, cw, chh, Paint.over(cell.fg, ctx.contentAlpha * (ch - 0x2590) / 4, base))
            return
        }
        fill(p, stride: stride, 0, 0, cw, chh, base)
        if ch <= 0x20 { return }

        if ch >= 0x2800 && ch <= 0x28FF {
            let bits = ch - 0x2800
            let dw = cw / 2, dh = chh / 4
            let pw = max(1, dw * 6 / 10), ph = max(1, dh * 6 / 10)
            for dot in Self.brailleDots where bits & dot.bit != 0 {
                fill(p, stride: stride, dot.cx * dw + (dw - pw) / 2, dot.cy * dh + (dh - ph) / 2, pw, ph, solid)
            }
            return
        }
        if ch >= 0x2580 && ch <= 0x259F {
            let halfW = cw / 2, halfH = chh / 2
            switch ch {
            case 0x2580:                       // upper half
                fill(p, stride: stride, 0, 0, cw, halfH, solid)
            case 0x2581...0x2588:              // lower eighths
                let hh = chh * Int(ch - 0x2580) / 8
                fill(p, stride: stride, 0, chh - hh, cw, hh, solid)
            case 0x2589...0x258F:              // left eighths
                fill(p, stride: stride, 0, 0, cw * Int(0x2590 - ch) / 8, chh, solid)
            case 0x2590:                       // right half
                fill(p, stride: stride, halfW, 0, cw - halfW, chh, solid)
            case 0x2591...0x2593:              // shades: drawn above (whole cell)
                break
            case 0x2594:                       // upper eighth
                fill(p, stride: stride, 0, 0, cw, max(1, chh / 8), solid)
            case 0x2595:                       // right eighth
                let ew = max(1, cw / 8)
                fill(p, stride: stride, cw - ew, 0, ew, chh, solid)
            default:                           // quadrants
                let q = Self.quadrants[Int(ch - 0x2596)]
                if q & 1 != 0 { fill(p, stride: stride, 0, 0, halfW, halfH, solid) }
                if q & 2 != 0 { fill(p, stride: stride, halfW, 0, cw - halfW, halfH, solid) }
                if q & 4 != 0 { fill(p, stride: stride, 0, halfH, halfW, chh - halfH, solid) }
                if q & 8 != 0 { fill(p, stride: stride, halfW, halfH, cw - halfW, chh - halfH, solid) }
            }
            return
        }

    }

    /// A glyph cell in one pass: every pixel is `table[mask]` (entry 0 is the background).
    private func drawGlyph(_ cell: Shown, at p: UnsafeMutablePointer<UInt32>, stride: Int, base: UInt32,
                           contentAlpha: UInt32) {
        let cw = metrics.cellW, chh = metrics.cellH
        guard let m = atlas.mask(ch: cell.ch, bold: cell.bold).baseAddress else {
            fill(p, stride: stride, 0, 0, cw, chh, base)
            return
        }
        let table = table(fg: cell.fg, base: base, contentAlpha: contentAlpha)
        for yy in 0..<chh {
            let row = p + yy * stride
            let mrow = m + yy * cw
            for xx in 0..<cw { row[xx] = table[Int(mrow[xx])] }
        }
    }
}
