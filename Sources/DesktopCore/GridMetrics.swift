import AppKit
import CoreText

/// The pixel size of one cell for a font size on a display scale. Cells are whole pixels:
/// the width is the monospaced advance rounded, the height the line height rounded up, so
/// a grid never drifts across the screen and every cell edge sits on a pixel edge.
public struct GridMetrics {
    /// The smallest grid `fit` returns, whatever the area (the core clamps to the same).
    public static let minCols = 40
    public static let minRows = 8
    /// The automatic font size is the largest of these that still gives `autoCols x autoRows`.
    public static let autoSizes: ClosedRange<Int> = 10...16
    public static let autoCols = 140
    public static let autoRows = 42

    public let pointSize: CGFloat
    public let scale: CGFloat
    public let font: CTFont
    public let boldFont: CTFont
    /// Cell size in pixels.
    public let cellW: Int
    public let cellH: Int
    /// The font's descent in points: the baseline sits this far above the cell bottom.
    public let descent: CGFloat

    public init(pointSize: CGFloat, scale: CGFloat) {
        self.pointSize = pointSize
        self.scale = scale
        font = NSFont.monospacedSystemFont(ofSize: pointSize, weight: .regular) as CTFont
        boldFont = NSFont.monospacedSystemFont(ofSize: pointSize, weight: .semibold) as CTFont
        var unit: UniChar = 0x4D   // M
        var glyph: CGGlyph = 0
        var advance = CGSize.zero
        CTFontGetGlyphsForCharacters(font, &unit, &glyph, 1)
        CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
        cellW = max(1, Int((advance.width * scale).rounded()))
        let line = CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)
        cellH = max(1, Int((line * scale).rounded(.up)))
        descent = CTFontGetDescent(font)
    }

    /// How many cells of `metrics` fit `area` (points) without any cap.
    static func rawFit(_ metrics: GridMetrics, area: CGSize) -> (cols: Int, rows: Int) {
        let w = max(0, area.width * metrics.scale), h = max(0, area.height * metrics.scale)
        guard w.isFinite, h.isFinite else { return (0, 0) }
        return (Int(w) / metrics.cellW, Int(h) / metrics.cellH)
    }

    /// The metrics and grid for an area in points. `pointSize == nil` picks the largest size
    /// of `autoSizes` that gives at least `autoCols x autoRows` (before the cap), else the
    /// smallest. The grid is capped by `maxCols x maxRows` and never smaller than 40x8.
    public static func fit(area: CGSize, scale: CGFloat, pointSize: CGFloat?, maxCols: Int, maxRows: Int)
        -> (metrics: GridMetrics, cols: Int, rows: Int) {
        let metrics: GridMetrics
        if let pointSize {
            metrics = GridMetrics(pointSize: pointSize, scale: scale)
        } else {
            metrics = autoSizes.reversed().lazy
                .map { GridMetrics(pointSize: CGFloat($0), scale: scale) }
                .first { let r = rawFit($0, area: area); return r.cols >= autoCols && r.rows >= autoRows }
                ?? GridMetrics(pointSize: CGFloat(autoSizes.lowerBound), scale: scale)
        }
        let raw = rawFit(metrics, area: area)
        let cols = max(minCols, min(raw.cols, maxCols))
        let rows = max(minRows, min(raw.rows, maxRows))
        return (metrics, cols, rows)
    }
}
