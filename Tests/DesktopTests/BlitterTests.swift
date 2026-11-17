import CTermstatsCore
import DesktopCore
import Foundation

/// A frame in test memory plus a BGRA buffer to blit it into.
@MainActor
final class BlitBench {
    static let bg: UInt32 = 0x10_2030
    static let text: UInt32 = 0xC0_C0C0
    static let red: UInt32 = 0xFF_0000

    let metrics: GridMetrics
    let cols: Int
    let rows: Int
    let blitter: Blitter
    var cells: [TsCell]
    var pixels: [UInt32]
    var width: Int { cols * metrics.cellW }

    init(cols: Int = 4, rows: Int = 3, scale: CGFloat = 2) {
        metrics = GridMetrics(pointSize: 12, scale: scale)
        self.cols = cols
        self.rows = rows
        blitter = Blitter(metrics: metrics, cols: cols, rows: rows)
        cells = Array(repeating: TsCell(ch: 32, fg: GridCell.defaultColor, bg: GridCell.defaultColor,
                                        bold: 0, _pad: (0, 0, 0)), count: cols * rows)
        pixels = Array(repeating: 0, count: cols * metrics.cellW * rows * metrics.cellH)
    }

    func set(_ x: Int, _ y: Int, _ ch: UInt32, fg: UInt32 = GridCell.defaultColor, bg: UInt32 = GridCell.defaultColor) {
        cells[y * cols + x] = TsCell(ch: ch, fg: fg, bg: bg, bold: 0, _pad: (0, 0, 0))
    }

    @discardableResult
    func blit(dirty: [Int]? = nil, bgAlpha: UInt8 = 255, contentAlpha: UInt8 = 255, force: Bool = false) -> Int {
        let rowsDirty = dirty ?? Array(0..<rows)
        let (c, r, w) = (cols, rows, width)
        return cells.withUnsafeBufferPointer { cellBuf in
            let frame = GridFrame(width: c, height: r, cells: cellBuf, dirtyRows: rowsDirty,
                                  themeBG: Self.bg, themeText: Self.text)
            return pixels.withUnsafeMutableBytes { px in
                blitter.blit(frame: frame, into: px.baseAddress!, bytesPerRow: w * 4,
                             bgAlpha: bgAlpha, contentAlpha: contentAlpha, force: force)
            }
        }
    }

    func pixel(_ x: Int, _ y: Int) -> UInt32 { pixels[y * width + x] }

    /// The pixels of cell (cx, cy), row by row.
    func cellPixels(_ cx: Int, _ cy: Int) -> [[UInt32]] {
        (0..<metrics.cellH).map { yy in
            (0..<metrics.cellW).map { xx in pixel(cx * metrics.cellW + xx, cy * metrics.cellH + yy) }
        }
    }

    /// Opaque BGRA as the 32-bit little-endian word the buffer holds.
    static func opaque(_ rgb: UInt32) -> UInt32 { 0xFF00_0000 | rgb }
}

@MainActor
enum BlitterTests {
    static func run() {
        let t = TestRunner.shared
        t.suite("Blitter") {
            t.runTest(name: "a full block fills every pixel of its cell with the fg colour") {
                let b = BlitBench()
                b.set(1, 1, 0x2588, fg: BlitBench.red)
                b.blit()
                let px = b.cellPixels(1, 1).flatMap { $0 }
                try assertEqual(px.count, b.metrics.cellW * b.metrics.cellH)
                try assertTrue(px.allSatisfy { $0 == BlitBench.opaque(BlitBench.red) },
                               "\(Set(px).map { String($0, radix: 16) })")
            }
            t.runTest(name: "a space leaves the background colour") {
                let b = BlitBench()
                b.blit()
                let px = b.cellPixels(2, 0).flatMap { $0 }
                try assertTrue(px.allSatisfy { $0 == BlitBench.opaque(BlitBench.bg) },
                               "\(Set(px).map { String($0, radix: 16) })")
            }
            t.runTest(name: "the background is premultiplied with bgAlpha") {
                let b = BlitBench()
                b.blit(bgAlpha: 128)
                // 0x10 * 128 / 255 = 8, 0x20 -> 16, 0x30 -> 24 (rounded)
                try assertEqual(String(b.pixel(0, 0), radix: 16), String(0x8008_1018 as UInt32, radix: 16))
            }
            t.runTest(name: "default fg means the theme's text colour") {
                let b = BlitBench()
                b.set(0, 0, 0x2588)
                b.blit()
                try assertEqual(b.pixel(3, 3), BlitBench.opaque(BlitBench.text))
            }
            t.runTest(name: "a cell bg that is not default fills that colour") {
                let b = BlitBench()
                b.set(3, 2, 32, bg: 0x00_8000)
                b.blit()
                let px = b.cellPixels(3, 2).flatMap { $0 }
                try assertTrue(px.allSatisfy { $0 == BlitBench.opaque(0x00_8000) },
                               "\(Set(px).map { String($0, radix: 16) })")
            }
            t.runTest(name: "braille full cell draws 8 dots that do not touch the cell edge") {
                for scale in [CGFloat(2), 1] {
                    let b = BlitBench(scale: scale)
                    b.set(0, 0, 0x28FF, fg: BlitBench.red)
                    b.blit()
                    let px = b.cellPixels(0, 0)
                    let on = px.map { $0.map { $0 == BlitBench.opaque(BlitBench.red) } }
                    let w = b.metrics.cellW, h = b.metrics.cellH
                    for x in 0..<w {
                        try assertFalse(on[0][x] || on[h - 1][x], "scale \(scale): dot on the top/bottom edge at x \(x)")
                    }
                    for y in 0..<h {
                        try assertFalse(on[y][0] || on[y][w - 1], "scale \(scale): dot on the left/right edge at y \(y)")
                    }
                    try assertEqual(components(on), 8, "scale \(scale)")
                }
            }
            t.runTest(name: "braille with one bit draws one dot") {
                let b = BlitBench()
                b.set(0, 0, 0x2801, fg: BlitBench.red)
                b.blit()
                let on = b.cellPixels(0, 0).map { $0.map { $0 == BlitBench.opaque(BlitBench.red) } }
                try assertEqual(components(on), 1)
                // bit 1 is the top-left dot
                let firstRow = on.firstIndex { $0.contains(true) } ?? -1
                try assertLessThan(firstRow, b.metrics.cellH / 4)
                try assertLessThan(on[firstRow].firstIndex(of: true) ?? 99, b.metrics.cellW / 2)
            }
            t.runTest(name: "lower half block fills the bottom half, upper half stays bg") {
                let b = BlitBench()
                b.set(0, 0, 0x2584, fg: BlitBench.red)
                b.blit()
                let px = b.cellPixels(0, 0)
                let h = b.metrics.cellH
                try assertEqual(px[h - 1][0], BlitBench.opaque(BlitBench.red))
                try assertEqual(px[0][0], BlitBench.opaque(BlitBench.bg))
                let lit = px.filter { $0[0] == BlitBench.opaque(BlitBench.red) }.count
                try assertEqual(lit, h * 4 / 8)
            }
            t.runTest(name: "a letter is drawn with the font: some pixels fg, the cell corner bg") {
                let b = BlitBench()
                b.set(0, 0, 0x4D, fg: BlitBench.red)   // M
                b.blit()
                let px = b.cellPixels(0, 0).flatMap { $0 }
                try assertTrue(px.contains(BlitBench.opaque(BlitBench.red)))
                try assertEqual(b.pixel(0, 0), BlitBench.opaque(BlitBench.bg))
            }
            t.runTest(name: "box-drawing lines reach every edge they point to, so rows join") {
                for (pt, scale) in [(CGFloat(12), CGFloat(1)), (12, 2), (16, 1), (16, 2), (10, 1)] {
                    let m = GridMetrics(pointSize: pt, scale: scale)
                    let atlas = GlyphAtlas(metrics: m)
                    let vertical = atlas.mask(ch: 0x2502, bold: false)   // │
                    let horizontal = atlas.mask(ch: 0x2500, bold: false) // ─
                    let w = m.cellW, h = m.cellH
                    let top = (0..<w).map { vertical[$0] }.max()!
                    let bottom = (0..<w).map { vertical[(h - 1) * w + $0] }.max()!
                    let left = (0..<h).map { horizontal[$0 * w] }.max()!
                    let right = (0..<h).map { horizontal[$0 * w + w - 1] }.max()!
                    try assertTrue(top > 0 && bottom > 0, "\(pt) pt @\(scale)x: │ top \(top) bottom \(bottom)")
                    try assertTrue(left > 0 && right > 0, "\(pt) pt @\(scale)x: ─ left \(left) right \(right)")
                }
            }
            t.runTest(name: "contentAlpha below 255 blends a full block over the background") {
                let b = BlitBench()
                b.set(0, 0, 0x2588, fg: 0xFF_FFFF)
                b.blit(contentAlpha: 128)
                // channel = (255*128 + bg*127) / 255: R 0x10 -> 136, G 0x20 -> 144, B 0x30 -> 152
                try assertEqual(String(b.pixel(2, 2), radix: 16), String(0xFF88_9098 as UInt32, radix: 16))
            }
            t.runTest(name: "the first blit writes every cell, an unchanged second frame writes 0") {
                let b = BlitBench()
                b.set(1, 1, 0x41)
                try assertEqual(b.blit(), b.cols * b.rows)
                try assertEqual(b.blit(dirty: []), 0)
                try assertEqual(b.blit(), 0, "all rows listed but nothing changed")
            }
            t.runTest(name: "a changed cell in a dirty row is written alone") {
                let b = BlitBench()
                b.blit()
                b.set(2, 1, 0x41)
                try assertEqual(b.blit(dirty: [1]), 1)
            }
            t.runTest(name: "force writes every cell") {
                let b = BlitBench()
                b.blit()
                try assertEqual(b.blit(dirty: [], force: true), b.cols * b.rows)
            }
            t.runTest(name: "a new bgAlpha redraws every cell") {
                let b = BlitBench()
                b.blit()
                try assertEqual(b.blit(dirty: [], bgAlpha: 200), b.cols * b.rows)
            }
            t.runTest(name: "a row not listed in dirtyRows is not scanned") {
                let b = BlitBench()
                b.blit()
                let sentinel: UInt32 = 0x1234_5678
                let x = 1 * b.metrics.cellW + 2, y = 2 * b.metrics.cellH + 2
                b.pixels[y * b.width + x] = sentinel
                b.set(1, 2, 0x2588, fg: BlitBench.red)   // changed, but row 2 is not listed
                b.set(0, 0, 0x2588, fg: BlitBench.red)   // changed and listed
                try assertEqual(b.blit(dirty: [0]), 1)
                try assertEqual(b.pixels[y * b.width + x], sentinel)
                try assertEqual(b.pixel(1, 1), BlitBench.opaque(BlitBench.red))
            }
            t.runTest(name: "a frame larger than the blitter is clipped, not overrun") {
                let b = BlitBench(cols: 2, rows: 2)
                var big = Array(repeating: TsCell(ch: 0x2588, fg: BlitBench.red, bg: GridCell.defaultColor,
                                                  bold: 0, _pad: (0, 0, 0)), count: 5 * 4)
                let n = big.withUnsafeMutableBufferPointer { buf in
                    let frame = GridFrame(width: 5, height: 4, cells: UnsafeBufferPointer(buf), dirtyRows: [0, 1, 2, 3],
                                          themeBG: BlitBench.bg, themeText: BlitBench.text)
                    return b.pixels.withUnsafeMutableBytes { px in
                        b.blitter.blit(frame: frame, into: px.baseAddress!, bytesPerRow: b.width * 4,
                                       bgAlpha: 255, contentAlpha: 255, force: false)
                    }
                }
                try assertEqual(n, 4)
                try assertTrue(b.pixels.allSatisfy { $0 == BlitBench.opaque(BlitBench.red) })
            }
            t.runTest(name: "a padded stride is honoured and the padding survives") {
                let b = BlitBench(cols: 2, rows: 2)
                let pad = 16
                let stride = b.width + pad
                let sentinel: UInt32 = 0xDEAD_BEEF
                var buf = [UInt32](repeating: sentinel, count: stride * b.rows * b.metrics.cellH)
                b.set(1, 1, 0x2588, fg: BlitBench.red)
                let n = b.cells.withUnsafeBufferPointer { cells in
                    let frame = GridFrame(width: 2, height: 2, cells: cells, dirtyRows: [0, 1],
                                          themeBG: BlitBench.bg, themeText: BlitBench.text)
                    return buf.withUnsafeMutableBytes { px in
                        b.blitter.blit(frame: frame, into: px.baseAddress!, bytesPerRow: stride * 4,
                                       bgAlpha: 255, contentAlpha: 255, force: false)
                    }
                }
                try assertEqual(n, 4)
                for y in 0..<(b.rows * b.metrics.cellH) {
                    for x in b.width..<stride {
                        try assertEqual(buf[y * stride + x], sentinel, "padding at (\(x), \(y))")
                    }
                }
                // Last pixel of the red cell sits on the last row, just before the padding.
                try assertEqual(buf[(b.rows * b.metrics.cellH - 1) * stride + b.width - 1], BlitBench.opaque(BlitBench.red))
                try assertEqual(buf[0], BlitBench.opaque(BlitBench.bg))
            }
            t.runTest(name: "a stride narrower than the pixel width writes nothing") {
                let b = BlitBench(cols: 2, rows: 2)
                let sentinel: UInt32 = 0xDEAD_BEEF
                var buf = [UInt32](repeating: sentinel, count: b.width * b.rows * b.metrics.cellH)
                let n = b.cells.withUnsafeBufferPointer { cells in
                    let frame = GridFrame(width: 2, height: 2, cells: cells, dirtyRows: [0, 1],
                                          themeBG: BlitBench.bg, themeText: BlitBench.text)
                    return buf.withUnsafeMutableBytes { px in
                        b.blitter.blit(frame: frame, into: px.baseAddress!, bytesPerRow: b.width * 4 - 4,
                                       bgAlpha: 255, contentAlpha: 255, force: false)
                    }
                }
                try assertEqual(n, 0)
                try assertTrue(buf.allSatisfy { $0 == sentinel })
            }
            t.runTest(name: "a malformed first frame does not prime: the next good one draws everything") {
                let b = BlitBench(cols: 2, rows: 2)
                var short = [TsCell](repeating: TsCell(ch: 32, fg: GridCell.defaultColor, bg: GridCell.defaultColor,
                                                       bold: 0, _pad: (0, 0, 0)), count: 1)
                let bad = short.withUnsafeMutableBufferPointer { buf in
                    let frame = GridFrame(width: 2, height: 2, cells: UnsafeBufferPointer(buf), dirtyRows: [0, 1],
                                          themeBG: BlitBench.bg, themeText: BlitBench.text)
                    return b.pixels.withUnsafeMutableBytes { px in
                        b.blitter.blit(frame: frame, into: px.baseAddress!, bytesPerRow: b.width * 4,
                                       bgAlpha: 255, contentAlpha: 255, force: false)
                    }
                }
                try assertEqual(bad, 0)
                // A good frame that lists no dirty rows: only a blitter that never drew scans them all.
                try assertEqual(b.blit(dirty: []), 4)
                try assertTrue(b.pixels.allSatisfy { $0 == BlitBench.opaque(BlitBench.bg) })
            }
            t.runTest(name: "a frame smaller than the grid clears the rest to the background") {
                let b = BlitBench(cols: 4, rows: 3)
                var small = [TsCell](repeating: TsCell(ch: 0x2588, fg: BlitBench.red, bg: GridCell.defaultColor,
                                                       bold: 0, _pad: (0, 0, 0)), count: 2 * 2)
                let n = small.withUnsafeMutableBufferPointer { buf in
                    let frame = GridFrame(width: 2, height: 2, cells: UnsafeBufferPointer(buf), dirtyRows: [0, 1],
                                          themeBG: BlitBench.bg, themeText: BlitBench.text)
                    return b.pixels.withUnsafeMutableBytes { px in
                        b.blitter.blit(frame: frame, into: px.baseAddress!, bytesPerRow: b.width * 4,
                                       bgAlpha: 255, contentAlpha: 255, force: false)
                    }
                }
                try assertEqual(n, 12, "4 frame cells + 8 cleared")
                try assertTrue(b.cellPixels(1, 1).joined().allSatisfy { $0 == BlitBench.opaque(BlitBench.red) })
                for (cx, cy) in [(2, 0), (3, 1), (0, 2), (3, 2)] {
                    try assertTrue(b.cellPixels(cx, cy).joined().allSatisfy { $0 == BlitBench.opaque(BlitBench.bg) },
                                   "cell (\(cx), \(cy)) is not background")
                }
            }
            t.runTest(name: "a full frame after a small one draws the cells the small one left blank") {
                let b = BlitBench(cols: 4, rows: 3)
                var small = [TsCell](repeating: TsCell(ch: 32, fg: GridCell.defaultColor, bg: GridCell.defaultColor,
                                                       bold: 0, _pad: (0, 0, 0)), count: 2 * 2)
                _ = small.withUnsafeMutableBufferPointer { buf in
                    let frame = GridFrame(width: 2, height: 2, cells: UnsafeBufferPointer(buf), dirtyRows: [0, 1],
                                          themeBG: BlitBench.bg, themeText: BlitBench.text)
                    return b.pixels.withUnsafeMutableBytes { px in
                        b.blitter.blit(frame: frame, into: px.baseAddress!, bytesPerRow: b.width * 4,
                                       bgAlpha: 255, contentAlpha: 255, force: false)
                    }
                }
                b.set(3, 2, 0x2588, fg: BlitBench.red)
                // The core marks every row dirty after a size change; even if it did not, a size
                // change must not leave the outside cells stale.
                b.blit(dirty: [])
                try assertTrue(b.cellPixels(3, 2).joined().allSatisfy { $0 == BlitBench.opaque(BlitBench.red) })
            }
        }
    }

    /// 4-connected components of `true` pixels.
    static func components(_ on: [[Bool]]) -> Int {
        var seen = on.map { $0.map { _ in false } }
        var count = 0
        for y in on.indices {
            for x in on[y].indices where on[y][x] && !seen[y][x] {
                count += 1
                var stack = [(x, y)]
                seen[y][x] = true
                while let (cx, cy) = stack.popLast() {
                    for (nx, ny) in [(cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)]
                    where ny >= 0 && ny < on.count && nx >= 0 && nx < on[ny].count && on[ny][nx] && !seen[ny][nx] {
                        seen[ny][nx] = true
                        stack.append((nx, ny))
                    }
                }
            }
        }
        return count
    }
}
