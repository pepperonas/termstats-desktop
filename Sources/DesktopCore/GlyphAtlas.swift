import CoreGraphics
import CoreText

/// 8-bit alpha masks of `cellW x cellH` pixels, one per character and weight, rasterised once
/// with CoreText and kept for the atlas' lifetime. Row 0 of a mask is the top of the cell.
/// A character the font lacks is drawn with CoreText's fallback font; one no font has is an
/// empty mask.
public final class GlyphAtlas {
    public let metrics: GridMetrics
    private var masks: [UInt32: UnsafeMutableBufferPointer<UInt8>] = [:]
    private let gray = CGColorSpaceCreateDeviceGray()

    public init(metrics: GridMetrics) {
        self.metrics = metrics
    }

    deinit {
        for buffer in masks.values { buffer.deallocate() }
    }

    /// How many masks are cached.
    public var count: Int { masks.count }

    /// The mask for `ch` (a Unicode scalar). The buffer lives as long as the atlas.
    public func mask(ch: UInt32, bold: Bool) -> UnsafeBufferPointer<UInt8> {
        let key = (ch & 0x7FFF_FFFF) | (bold ? 0x8000_0000 : 0)
        if let cached = masks[key] { return UnsafeBufferPointer(cached) }
        let w = metrics.cellW, h = metrics.cellH
        let buffer = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: w * h)
        buffer.initialize(repeating: 0)
        render(ch: ch, bold: bold, into: buffer)
        masks[key] = buffer
        return UnsafeBufferPointer(buffer)
    }

    private func render(ch: UInt32, bold: Bool, into buffer: UnsafeMutableBufferPointer<UInt8>) {
        guard let scalar = Unicode.Scalar(ch), ch >= 0x20 else { return }
        var units = Array(String(scalar).utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        var font = bold ? metrics.boldFont : metrics.font
        if !CTFontGetGlyphsForCharacters(font, &units, &glyphs, units.count) {
            let string = String(scalar) as CFString
            font = CTFontCreateForString(font, string, CFRange(location: 0, length: CFStringGetLength(string)))
            guard CTFontGetGlyphsForCharacters(font, &units, &glyphs, units.count) else { return }
        }
        guard let ctx = CGContext(data: buffer.baseAddress, width: metrics.cellW, height: metrics.cellH,
                                  bitsPerComponent: 8, bytesPerRow: metrics.cellW, space: gray,
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        if ch >= 0x2500 && ch <= 0x257F {
            // Box drawing is designed to span the advance and the line box; the cell is that
            // box rounded to whole pixels, so stretch it onto the cell or lines break between rows.
            var advance = CGSize.zero
            CTFontGetAdvancesForGlyphs(font, .horizontal, &glyphs, &advance, 1)
            let line = CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)
            ctx.scaleBy(x: advance.width > 0 ? CGFloat(metrics.cellW) / advance.width : metrics.scale,
                        y: line > 0 ? CGFloat(metrics.cellH) / line : metrics.scale)
        } else {
            ctx.scaleBy(x: metrics.scale, y: metrics.scale)
        }
        ctx.setFillColor(gray: 1, alpha: 1)
        var position = CGPoint(x: 0, y: metrics.descent)
        CTFontDrawGlyphs(font, &glyphs, &position, 1, ctx)
    }
}
