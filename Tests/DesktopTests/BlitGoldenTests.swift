import CTermstatsCore
import DesktopCore
import Foundation

/// The optimised `Blitter` must write exactly the bytes a plain, obviously-correct renderer
/// writes: random frames (text, bold, braille, block elements, shades, quadrants, cell colours,
/// default colours), both alphas, a padded row stride, full and incremental blits.
@MainActor
enum BlitGoldenTests {
    // MARK: The reference: one cell at a time, every pixel computed on its own.

    static func premultiplied(_ rgb: UInt32, _ a: UInt32) -> UInt32 {
        let r = ((rgb >> 16) & 255) * a, g = ((rgb >> 8) & 255) * a, b = (rgb & 255) * a
        return a << 24 | ((r + 127) / 255) << 16 | ((g + 127) / 255) << 8 | ((b + 127) / 255)
    }

    static func over(_ rgb: UInt32, _ a: UInt32, _ under: UInt32) -> UInt32 {
        if a == 0 { return under }
        let na = 255 - a
        let r = (((rgb >> 16) & 255) * a + ((under >> 16) & 255) * na + 127) / 255
        let g = (((rgb >> 8) & 255) * a + ((under >> 8) & 255) * na + 127) / 255
        let b = ((rgb & 255) * a + (under & 255) * na + 127) / 255
        let alpha = (255 * a + (under >> 24) * na + 127) / 255
        return alpha << 24 | r << 16 | g << 8 | b
    }

    /// Coverage (0...255) of pixel (x, y) of a cell `w` x `h` showing a braille or block character.
    static func shapeCoverage(_ ch: UInt32, _ x: Int, _ y: Int, _ w: Int, _ h: Int, _ ca: UInt32) -> UInt32? {
        func inside(_ rx: Int, _ ry: Int, _ rw: Int, _ rh: Int) -> Bool { x >= rx && x < rx + rw && y >= ry && y < ry + rh }
        if ch >= 0x2800 && ch <= 0x28FF {
            let bits = ch - 0x2800
            let dots: [(UInt32, Int, Int)] = [(0x01, 0, 0), (0x02, 0, 1), (0x04, 0, 2), (0x40, 0, 3),
                                              (0x08, 1, 0), (0x10, 1, 1), (0x20, 1, 2), (0x80, 1, 3)]
            let dw = w / 2, dh = h / 4, pw = max(1, dw * 6 / 10), ph = max(1, dh * 6 / 10)
            for (bit, cx, cy) in dots where bits & bit != 0
                && pw > 0 && ph > 0 && inside(cx * dw + (dw - pw) / 2, cy * dh + (dh - ph) / 2, pw, ph) { return ca }
            return 0
        }
        guard ch >= 0x2580 && ch <= 0x259F else { return nil }
        let hw = w / 2, hh = h / 2
        switch ch {
        case 0x2580: return inside(0, 0, w, hh) ? ca : 0
        case 0x2581...0x2588: let e = h * Int(ch - 0x2580) / 8; return inside(0, h - e, w, e) ? ca : 0
        case 0x2589...0x258F: return inside(0, 0, w * Int(0x2590 - ch) / 8, h) ? ca : 0
        case 0x2590: return inside(hw, 0, w - hw, h) ? ca : 0
        case 0x2591...0x2593: return ca * (ch - 0x2590) / 4
        case 0x2594: return inside(0, 0, w, max(1, h / 8)) ? ca : 0
        case 0x2595: let e = max(1, w / 8); return inside(w - e, 0, e, h) ? ca : 0
        default:
            let table: [UInt8] = [4, 8, 1, 13, 9, 7, 11, 2, 6, 14]
            let q = table[Int(ch - 0x2596)]
            if q & 1 != 0 && inside(0, 0, hw, hh) { return ca }
            if q & 2 != 0 && inside(hw, 0, w - hw, hh) { return ca }
            if q & 4 != 0 && inside(0, hh, hw, h - hh) { return ca }
            if q & 8 != 0 && inside(hw, hh, w - hw, h - hh) { return ca }
            return 0
        }
    }

    /// The whole frame, every cell, into `px` (stride in pixels); cells outside the frame are blank.
    static func reference(_ cells: [TsCell], fw: Int, fh: Int, cols: Int, rows: Int, metrics m: GridMetrics,
                          atlas: GlyphAtlas, themeBG: UInt32, themeText: UInt32, bgAlpha: UInt8, contentAlpha: UInt8,
                          into px: inout [UInt32], stride: Int) {
        let ca = UInt32(contentAlpha)
        let base = premultiplied(themeBG & 0xFF_FFFF, UInt32(bgAlpha))
        let text = themeText & 0xFF_FFFF
        for cy in 0..<rows {
            for cx in 0..<cols {
                var ch: UInt32 = 0x20, fg = text, bg = GridCell.defaultColor, bold = false
                if cx < min(cols, fw) && cy < min(rows, fh) {
                    let c = cells[cy * fw + cx]
                    ch = c.ch
                    fg = c.fg == GridCell.defaultColor ? text : c.fg & 0xFF_FFFF
                    bg = c.bg == GridCell.defaultColor ? GridCell.defaultColor : c.bg & 0xFF_FFFF
                    bold = c.bold != 0
                }
                let under = bg == GridCell.defaultColor ? base : over(bg, ca, base)
                let mask = ch > 0x20 && shapeCoverage(ch, 0, 0, m.cellW, m.cellH, ca) == nil
                    ? atlas.mask(ch: ch, bold: bold) : nil
                for y in 0..<m.cellH {
                    for x in 0..<m.cellW {
                        var value = under
                        if ch > 0x20 {
                            if let cov = shapeCoverage(ch, x, y, m.cellW, m.cellH, ca) {
                                value = over(fg, cov, under)
                            } else if let mask {
                                let a = UInt32(mask[y * m.cellW + x])
                                value = over(fg, contentAlpha == 255 ? a : a * ca / 255, under)
                            }
                        }
                        px[(cy * m.cellH + y) * stride + cx * m.cellW + x] = value
                    }
                }
            }
        }
    }

    // MARK: Random frames

    struct RNG {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state >> 11
        }
        mutating func pick<T>(_ xs: [T]) -> T { xs[Int(next() % UInt64(xs.count))] }
    }

    static func randomCells(_ rng: inout RNG, _ count: Int) -> [TsCell] {
        let chars: [UInt32] = [0x20, 0x41, 0x67, 0x30, 0x25, 0x2E, 0x7C, 0xE9, 0x2500, 0x2502, 0x256D, 0x2588, 0x2584,
                               0x2581, 0x258C, 0x2590, 0x2580, 0x2591, 0x2592, 0x2593, 0x2594, 0x2595, 0x2596, 0x259F,
                               0x2800, 0x2801, 0x28FF, 0x2847, 0x28B8, 0x00, 0x09] + Array(0x2580...0x259F)
        let colours: [UInt32] = [GridCell.defaultColor, 0xFF_0000, 0x3A_A898, 0xC0_922C, 0x12_3456, 0xFF_FFFF, 0x00_0000]
        return (0..<count).map { _ in
            TsCell(ch: rng.pick(chars), fg: rng.pick(colours), bg: rng.next() % 4 == 0 ? rng.pick(colours) : GridCell.defaultColor,
                   bold: UInt8(rng.next() % 3 == 0 ? 1 : 0), _pad: (0, 0, 0))
        }
    }

    static func run() {
        let t = TestRunner.shared
        t.suite("Blitter golden (byte-identical to a reference renderer)") {
            for (pt, scale) in [(12.0, 1.0), (12.0, 2.0), (16.0, 2.0)] {
                for (bgAlpha, contentAlpha) in [(UInt8(255), UInt8(255)), (230, 255), (200, 180), (0, 77)] {
                    t.runTest(name: "\(Int(pt)) pt @\(Int(scale))x, alphas \(bgAlpha)/\(contentAlpha): full and incremental blits") {
                        try check(pt: pt, scale: scale, bgAlpha: bgAlpha, contentAlpha: contentAlpha)
                    }
                }
            }
        }
    }

    static func check(pt: Double, scale: Double, bgAlpha: UInt8, contentAlpha: UInt8) throws {
        let m = GridMetrics(pointSize: CGFloat(pt), scale: CGFloat(scale))
        let (cols, rows) = (13, 6)
        let stride = cols * m.cellW + 7                                  // padded rows
        let blitter = Blitter(metrics: m, cols: cols, rows: rows)
        let refAtlas = GlyphAtlas(metrics: m)
        var rng = RNG(state: UInt64(pt * 100 + scale) &+ UInt64(bgAlpha) << 8 &+ UInt64(contentAlpha) << 16)
        var px = [UInt32](repeating: 0xDEAD_BEEF, count: stride * rows * m.cellH)
        var ref = px
        var cells = randomCells(&rng, cols * rows)
        let themeBG: UInt32 = 0x1A_1B26, themeText: UInt32 = 0xB2_B2B2
        // Frame sizes: full, then smaller (cells outside it are blank), then full again.
        for (step, (fw, fh)) in [(cols, rows), (cols, rows), (cols - 3, rows - 2), (cols, rows), (cols, rows)].enumerated() {
            if step > 0 {
                for _ in 0..<(cols * rows / 3) { cells[Int(rng.next() % UInt64(cells.count))] = randomCells(&rng, 1)[0] }
            }
            let frameCells = Array(cells.prefix(fw * fh))
            let dirty = Array(0..<fh)
            frameCells.withUnsafeBufferPointer { buf in
                let frame = GridFrame(width: fw, height: fh, cells: buf, dirtyRows: dirty, themeBG: themeBG, themeText: themeText)
                px.withUnsafeMutableBytes { p in
                    _ = blitter.blit(frame: frame, into: p.baseAddress!, bytesPerRow: stride * 4, bgAlpha: bgAlpha,
                                     contentAlpha: contentAlpha, force: step == 0)
                }
            }
            reference(frameCells, fw: fw, fh: fh, cols: cols, rows: rows, metrics: m, atlas: refAtlas, themeBG: themeBG,
                      themeText: themeText, bgAlpha: bgAlpha, contentAlpha: contentAlpha, into: &ref, stride: stride)
            var differ = 0, first = -1
            for y in 0..<(rows * m.cellH) {
                for x in 0..<(cols * m.cellW) where px[y * stride + x] != ref[y * stride + x] {
                    differ += 1
                    if first < 0 { first = y * stride + x }
                }
                // The padding past the grid is never written.
                for x in (cols * m.cellW)..<stride where px[y * stride + x] != 0xDEAD_BEEF { differ += 1 }
            }
            if differ > 0 {
                throw TestFailure(message: "step \(step): \(differ) pixels differ, first at \(first): " +
                                  String(format: "%08x vs %08x", px[first], ref[first]), file: #file, line: #line)
            }
        }
    }
}
