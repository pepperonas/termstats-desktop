// THROWAWAY second renderer: own software blitter into an IOSurface, glyph masks cached.
import AppKit
import CoreText
import IOSurface

final class BlitGrid {
    var rows: [[Cell]]
    var shown: [[Cell]] = []
    let cols: Int, cwPx: Int, chPx: Int, scale: CGFloat
    let font: CTFont, bold: CTFont, descent: CGFloat
    let surface: IOSurface
    let layer = CALayer()
    var masks: [UInt32: [UInt8]] = [:]
    var blitNs: UInt64 = 0, blits = 0, cellsDrawn = 0
    let bg: (UInt8, UInt8, UInt8) = (0x12, 0x0D, 0x0B)   // b, g, r

    init(rows: [[Cell]], pt: CGFloat, scale: CGFloat) {
        self.scale = scale
        cols = rows.map(\.count).max() ?? 0
        self.rows = rows.map { $0 + Array(repeating: Cell(), count: (rows.map(\.count).max() ?? 0) - $0.count) }
        font = NSFont.monospacedSystemFont(ofSize: pt, weight: .regular) as CTFont
        bold = NSFont.monospacedSystemFont(ofSize: pt, weight: .semibold) as CTFont
        var g: CGGlyph = 0; var u: UniChar = 77; var adv = CGSize.zero
        CTFontGetGlyphsForCharacters(font, &u, &g, 1)
        CTFontGetAdvancesForGlyphs(font, .horizontal, &g, &adv, 1)
        cwPx = Int((adv.width * scale).rounded())
        chPx = Int(((CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)) * scale).rounded(.up))
        descent = CTFontGetDescent(font)
        surface = IOSurface(properties: [.width: cols * cwPx, .height: rows.count * chPx, .bytesPerElement: 4,
                                         .pixelFormat: 0x42475241 as UInt32])!
        IOSurfaceSetValue(unsafeBitCast(surface, to: IOSurfaceRef.self), kIOSurfaceColorSpace,
                          CGColorSpace(name: CGColorSpace.sRGB)!.copyPropertyList()!)
        layer.contents = surface
        layer.contentsScale = scale
        layer.isOpaque = true
        layer.actions = ["contents": NSNull()]
    }

    func mask(_ ch: UInt32, _ isBold: Bool) -> [UInt8] {
        let key = ch | (isBold ? 0x8000_0000 : 0)
        if let m = masks[key] { return m }
        var data = [UInt8](repeating: 0, count: cwPx * chPx)
        data.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: cwPx, height: chPx, bitsPerComponent: 8, bytesPerRow: cwPx,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            ctx.scaleBy(x: scale, y: scale)
            ctx.setFillColor(gray: 1, alpha: 1)
            let f = isBold ? bold : font
            var u = UniChar(truncatingIfNeeded: ch); var g: CGGlyph = 0
            if ch <= 0xFFFF, CTFontGetGlyphsForCharacters(f, &u, &g, 1) {
                var p = CGPoint(x: 0, y: descent)
                CTFontDrawGlyphs(f, &g, &p, 1, ctx)
            }
        }
        masks[key] = data
        return data
    }

    @inline(__always) func fill(_ base: UnsafeMutablePointer<UInt8>, _ stride: Int, _ x: Int, _ y: Int, _ w: Int, _ h: Int,
                                _ b: UInt8, _ g: UInt8, _ r: UInt8) {
        guard w > 0, h > 0 else { return }
        for yy in y..<(y + h) {
            var p = base + yy * stride + x * 4
            for _ in 0..<w { p[0] = b; p[1] = g; p[2] = r; p[3] = 255; p += 4 }
        }
    }

    func blit(force: Bool = false) {
        let t0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        surface.lock(options: [], seed: nil)
        let base = surface.baseAddress.assumingMemoryBound(to: UInt8.self)
        let stride = surface.bytesPerRow
        if shown.isEmpty { shown = rows.map { $0.map { _ in Cell(ch: 0, fg: 0, bold: false) } } }
        var changed = false
        for r in 0..<rows.count {
            for c in 0..<cols {
                let cell = rows[r][c], old = shown[r][c]
                if !force && cell.ch == old.ch && cell.fg == old.fg && cell.bold == old.bold { continue }
                shown[r][c] = cell; changed = true; cellsDrawn += 1
                let x = c * cwPx, y = r * chPx
                let fr = UInt8((cell.fg >> 16) & 255), fgc = UInt8((cell.fg >> 8) & 255), fb = UInt8(cell.fg & 255)
                fill(base, stride, x, y, cwPx, chPx, bg.0, bg.1, bg.2)
                let ch = cell.ch
                if ch == 32 { continue }
                if ch >= 0x2800 && ch <= 0x28FF {
                    let bits = ch - 0x2800, dw = cwPx / 2, dh = chPx / 4
                    let map: [(UInt32, Int, Int)] = [(1,0,0),(2,0,1),(4,0,2),(0x40,0,3),(8,1,0),(0x10,1,1),(0x20,1,2),(0x80,1,3)]
                    for (bit, cx, cy) in map where bits & bit != 0 {
                        let pw = max(1, dw * 6 / 10), ph = max(1, dh * 6 / 10)
                        fill(base, stride, x + cx * dw + (dw - pw) / 2, y + cy * dh + (dh - ph) / 2, pw, ph, fb, fgc, fr)
                    }
                } else if ch >= 0x2581 && ch <= 0x2588 {
                    let h = chPx * Int(ch - 0x2580) / 8
                    fill(base, stride, x, y + chPx - h, cwPx, h, fb, fgc, fr)
                } else if ch >= 0x2589 && ch <= 0x258F {
                    fill(base, stride, x, y, cwPx * Int(0x2590 - ch) / 8, chPx, fb, fgc, fr)
                } else {
                    let m = mask(ch, cell.bold)
                    m.withUnsafeBufferPointer { mp in
                        for yy in 0..<chPx {
                            var p = base + (y + yy) * stride + x * 4
                            let mrow = mp.baseAddress! + yy * cwPx
                            for xx in 0..<cwPx {
                                let a = Int(mrow[xx])
                                if a != 0 {
                                    p[0] = UInt8((Int(fb) * a + Int(bg.0) * (255 - a)) / 255)
                                    p[1] = UInt8((Int(fgc) * a + Int(bg.1) * (255 - a)) / 255)
                                    p[2] = UInt8((Int(fr) * a + Int(bg.2) * (255 - a)) / 255)
                                }
                                p += 4
                            }
                        }
                    }
                }
            }
        }
        surface.unlock(options: [], seed: nil)
        if changed {
            let sel = Selector(("setContentsChanged"))
            if layer.responds(to: sel) { layer.perform(sel) } else { layer.contents = nil; layer.contents = surface }
        }
        blitNs += clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t0; blits += 1
    }
}
