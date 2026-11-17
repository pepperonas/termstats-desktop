import CoreGraphics
import DesktopCore
import Foundation

@MainActor
enum GridMetricsTests {
    static func run() {
        let t = TestRunner.shared
        t.suite("GridMetrics") {
            t.runTest(name: "12 pt at 2x is 15x29 pixels") {
                let m = GridMetrics(pointSize: 12, scale: 2)
                try assertEqual(m.cellW, 15)
                try assertEqual(m.cellH, 29)
            }
            t.runTest(name: "12 pt at 1x is 7x15 pixels") {
                let m = GridMetrics(pointSize: 12, scale: 1)
                try assertEqual(m.cellW, 7)
                try assertEqual(m.cellH, 15)
            }
            t.runTest(name: "the descent is positive and inside the cell") {
                let m = GridMetrics(pointSize: 12, scale: 2)
                try assertTrue(m.descent > 0 && m.descent * 2 < CGFloat(m.cellH), "descent \(m.descent)")
            }
            t.runTest(name: "fit divides the area by the cell size") {
                let fit = GridMetrics.fit(area: CGSize(width: 700, height: 300), scale: 1, pointSize: 12,
                                          maxCols: 1000, maxRows: 1000)
                try assertEqual(fit.cols, 100)
                try assertEqual(fit.rows, 20)
            }
            t.runTest(name: "fit is capped by maxCols and maxRows") {
                let fit = GridMetrics.fit(area: CGSize(width: 3000, height: 2000), scale: 2, pointSize: 12,
                                          maxCols: 200, maxRows: 60)
                try assertEqual(fit.cols, 200)
                try assertEqual(fit.rows, 60)
            }
            t.runTest(name: "fit never returns fewer than 40x8") {
                for (w, h, cols, rows) in [(10.0, 10.0, 1000, 1000), (0.0, 0.0, 1000, 1000), (5000.0, 5000.0, 3, 2)] {
                    let fit = GridMetrics.fit(area: CGSize(width: w, height: h), scale: 2, pointSize: nil,
                                              maxCols: cols, maxRows: rows)
                    try assertTrue(fit.cols >= 40 && fit.rows >= 8, "\(w)x\(h) cap \(cols)x\(rows) -> \(fit.cols)x\(fit.rows)")
                }
            }
            t.runTest(name: "auto size picks the largest of 10...16 pt that gives 140x42") {
                let area = CGSize(width: 1920, height: 1055)
                let fit = GridMetrics.fit(area: area, scale: 1, pointSize: nil, maxCols: 200, maxRows: 60)
                let size = fit.metrics.pointSize
                try assertTrue(size >= 10 && size <= 16, "size \(size)")
                let raw = { (m: GridMetrics) in (Int(area.width) / m.cellW, Int(area.height) / m.cellH) }
                let chosen = raw(fit.metrics)
                try assertTrue(chosen.0 >= 140 && chosen.1 >= 42, "\(size) pt gives \(chosen)")
                if size < 16 {
                    let bigger = raw(GridMetrics(pointSize: size + 1, scale: 1))
                    try assertFalse(bigger.0 >= 140 && bigger.1 >= 42, "\(size + 1) pt would also fit: \(bigger)")
                }
            }
            t.runTest(name: "auto size falls back to 10 pt when nothing gives 140x42") {
                let fit = GridMetrics.fit(area: CGSize(width: 400, height: 300), scale: 1, pointSize: nil,
                                          maxCols: 200, maxRows: 60)
                try assertEqual(fit.metrics.pointSize, 10)
            }
        }
    }
}
