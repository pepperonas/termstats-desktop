import CTermstatsCore
import DesktopCore
import Foundation

/// `swift run -c release DesktopTests --bench`: prints what the blitter costs per cell on real
/// dashboard frames. Never fails - a figure to read, not a pin. (A debug build is ~30x slower.)
@MainActor
enum BlitBenchmark {
    struct Recorded {
        let width: Int, height: Int
        let cells: [TsCell]
        let dirty: [Int]
        let bg: UInt32, text: UInt32
    }

    /// `count` consecutive frames of the default dashboard, sampled `gap` seconds apart.
    static func record(cols: Int, rows: Int, count: Int, gap: Double) -> [Recorded] {
        guard let core = CoreBridge(options: CoreOptions()) else { return [] }
        let t0 = ProcessInfo.processInfo.systemUptime
        core.sample(now: t0)
        var out: [Recorded] = []
        for i in 0..<count {
            Thread.sleep(forTimeInterval: gap)
            let now = t0 + Double(i + 1) * gap
            core.sample(now: now)
            guard let f = core.draw(width: cols, height: rows, now: now) else { break }
            out.append(Recorded(width: f.width, height: f.height, cells: Array(f.cells), dirty: f.dirtyRows,
                                bg: f.themeBG, text: f.themeText))
        }
        return out
    }

    static func time(_ body: () -> Void) -> Double {
        let t = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        body()
        return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t) / 1000   // µs
    }

    static func blit(_ b: Blitter, _ r: Recorded, _ px: inout [UInt32], stride: Int, rows: [Int]? = nil,
                     force: Bool, bgAlpha: UInt8 = 230, contentAlpha: UInt8 = 255) -> Int {
        r.cells.withUnsafeBufferPointer { cells in
            let frame = GridFrame(width: r.width, height: r.height, cells: cells, dirtyRows: r.dirty,
                                  themeBG: r.bg, themeText: r.text)
            return px.withUnsafeMutableBytes { p in
                b.blit(frame: frame, rows: rows ?? r.dirty, into: p.baseAddress!, bytesPerRow: stride * 4,
                       bgAlpha: bgAlpha, contentAlpha: contentAlpha, force: force)
            }
        }
    }

    static func run() {
        #if DEBUG
        print("blit benchmark: DEBUG build - run `swift run -c release DesktopTests --bench` for real figures")
        #endif
        let (cols, rows) = (149, 44)
        let frames = record(cols: cols, rows: rows, count: 12, gap: 0.25)
        guard frames.count >= 2 else { print("blit benchmark: the core gave no frames"); return }
        print("blit benchmark: \(frames.count) dashboard frames \(cols)x\(rows)")
        for (pt, scale) in [(12.0, 1.0), (16.0, 1.0), (12.0, 2.0), (16.0, 2.0)] {
            let m = GridMetrics(pointSize: CGFloat(pt), scale: CGFloat(scale))
            let b = Blitter(metrics: m, cols: cols, rows: rows)
            let stride = cols * m.cellW
            var px = [UInt32](repeating: 0, count: stride * rows * m.cellH)
            _ = blit(b, frames[0], &px, stride: stride, force: true)   // warm: atlas filled
            // Full redraws: every cell.
            var cells = 0
            let reps = ProcessInfo.processInfo.environment["BENCH_REPS"].flatMap(Int.init) ?? 20
            let full = time { for _ in 0..<reps { cells += blit(b, frames[0], &px, stride: stride, force: true) } }
            // Tick-like: consecutive frames, the dirty rows of each, changed cells only.
            var changed = 0
            let ticks = time {
                for r in 0..<5 { for f in frames.dropFirst() { changed += blit(b, f, &px, stride: stride, force: false) }
                    _ = r; changed += blit(b, frames[0], &px, stride: stride, rows: Array(0..<rows), force: false) }
            }
            let tickCount = 5 * frames.count
            print(String(format: "  %4.0f pt @%.0fx cell %2dx%2d (%3d px): full %.3f µs/cell (%.2f ms/frame); ticks %.3f µs/changed cell, %.0f cells %.3f ms per tick",
                         pt, scale, m.cellW, m.cellH, m.cellW * m.cellH, full / Double(cells),
                         full / Double(reps) / 1000, ticks / Double(max(changed, 1)), Double(changed) / Double(tickCount),
                         ticks / Double(tickCount) / 1000))
        }
    }
}
