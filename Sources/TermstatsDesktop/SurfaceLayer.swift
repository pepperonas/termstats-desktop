import AppKit
import DesktopCore
import IOSurface
import QuartzCore

/// One display's picture: a `CALayer` whose contents is an IOSurface (BGRA, premultiplied,
/// sRGB) that a `Blitter` writes changed cells into.
///
/// Telling Core Animation the pixels changed: the public way is to hand the layer a different
/// object. So there are two surfaces; each frame is written into the one not on screen and
/// then swapped in. Each surface has its own blitter (its shadow describes that surface) and
/// remembers the rows dirtied since it was last written - a frame's `dirtyRows` describe the
/// change since the previous frame, which the other surface showed.
@MainActor
final class SurfaceLayer {
    let layer = CALayer()
    let metrics: GridMetrics
    let cols: Int
    let rows: Int
    var bgAlpha: UInt8 = 230
    var contentAlpha: UInt8 = 255

    private var surfaces: [IOSurface] = []
    private var blitters: [Blitter] = []
    /// Which surface is shown, the rows each has missed, which must be redrawn in full.
    private var book: PresentBook
    private var lastAlphas: (UInt8, UInt8)?
    private var lockFailureNoted = false
    /// A present was skipped: the screen does not show the latest frame.
    private var behind = false
    /// Debug (TSD_VERIFY=1): after each present, compare the shown surface with a full render.
    private let verify: Blitter?
    private(set) var cellsWritten = 0
    /// The surfaces' pages, wired while the dashboard runs (see `MemoryWiring`).
    private let wiring = MemoryWiring()
    private static var wiringFailureNoted = false
    /// Debug (TSD_PROFILE=1): per-present costs, logged every 20 presents.
    private static let profile = ProcessInfo.processInfo.environment["TSD_PROFILE"] == "1"
    private var prof = (presents: 0, cells: 0, faults: 0, lockNs: UInt64(0), blitNs: UInt64(0), unlockNs: UInt64(0))
    private(set) var presents = 0

    /// The layer's size in points.
    var pointSize: CGSize {
        CGSize(width: CGFloat(cols * metrics.cellW) / metrics.scale, height: CGFloat(rows * metrics.cellH) / metrics.scale)
    }

    init?(metrics: GridMetrics, cols: Int, rows: Int) {
        self.metrics = metrics
        self.cols = cols
        self.rows = rows
        book = PresentBook(rows: rows)
        let width = cols * metrics.cellW, height = rows * metrics.cellH
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList()
        for _ in 0..<2 {
            guard let surface = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4,
                                                      .pixelFormat: 0x4247_5241 as UInt32])   // 'BGRA'
            else { return nil }
            if let srgb {
                IOSurfaceSetValue(unsafeBitCast(surface, to: IOSurfaceRef.self), kIOSurfaceColorSpace, srgb)
            }
            // The base address is only known valid under a lock: no lock, no wiring for this one.
            if surface.lock(options: [], seed: nil) == KERN_SUCCESS {
                wiring.add(UnsafeRawPointer(surface.baseAddress), surface.allocationSize, owner: surface)
                surface.unlock(options: [], seed: nil)
            } else {
                WallpaperController.note("IOSurface lock failed at creation: this surface is not wired")
            }
            surfaces.append(surface)
            blitters.append(Blitter(metrics: metrics, cols: cols, rows: rows))
        }
        verify = ProcessInfo.processInfo.environment["TSD_VERIFY"] == "1"
            ? Blitter(metrics: metrics, cols: cols, rows: rows) : nil
        layer.contentsScale = metrics.scale
        layer.contentsGravity = .bottomLeft
        layer.isOpaque = false
        layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
    }

    /// Writes `frame` and shows it. Returns the cells written. `force` (after a pause): the
    /// surface written now is redrawn in full, and so is the other one at its next write.
    @discardableResult
    func present(frame: GridFrame, force: Bool = false) -> Int {
        let alphas = (bgAlpha, contentAlpha)
        // Remembered only once a frame was shown with them: a skipped present must not hide the change.
        let alphasChanged = lastAlphas.map { $0 != alphas } ?? true
        // nil: the surface on screen already shows this frame (and no present was skipped).
        guard let step = book.prepare(dirty: frame.dirtyRows, force: force, alphasChanged: alphasChanged, behind: behind)
        else { return 0 }
        let back = step.back
        let surface = surfaces[back]
        // A surface that cannot be locked is not written and not shown: its rows stay pending.
        let t0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID), f0 = Self.profile ? Self.faults() : 0
        let locked = surface.lock(options: [], seed: nil)
        let t1 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        guard locked == KERN_SUCCESS else {
            if !lockFailureNoted {
                lockFailureNoted = true
                WallpaperController.note("IOSurface lock failed (\(locked)): frame skipped")
            }
            behind = true
            return 0
        }
        let written = blitters[back].blit(frame: frame, rows: step.scan, into: surface.baseAddress,
                                          bytesPerRow: surface.bytesPerRow, bgAlpha: bgAlpha,
                                          contentAlpha: contentAlpha, force: step.force)
        let t2 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        if let verify { check(surface, frame: frame, against: verify) }
        surface.unlock(options: [], seed: nil)
        if Self.profile { account(written: written, faults: Self.faults() - f0, t0, t1, t2, clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) }
        book.presented(back)
        layer.contents = surface
        lastAlphas = alphas
        behind = false
        cellsWritten += written
        presents += 1
        return written
    }

    private static func faults() -> Int {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        return u.ru_minflt
    }

    private func account(written: Int, faults: Int, _ t0: UInt64, _ t1: UInt64, _ t2: UInt64, _ t3: UInt64) {
        prof.presents += 1
        prof.cells += written
        prof.faults += faults
        prof.lockNs += t1 - t0
        prof.blitNs += t2 - t1
        prof.unlockNs += t3 - t2
        guard prof.presents == 20 else { return }
        let n = Double(prof.presents)
        WallpaperController.note(String(format: "profile %dx%d @%.0fx: per present %.0f cells, %.0f faults, lock %.3f ms, blit %.3f ms (%.3f µs/cell), unlock %.3f ms",
                                        cols, rows, metrics.scale, Double(prof.cells) / n, Double(prof.faults) / n,
                                        Double(prof.lockNs) / n / 1e6, Double(prof.blitNs) / n / 1e6,
                                        Double(prof.blitNs) / 1000 / Double(max(prof.cells, 1)), Double(prof.unlockNs) / n / 1e6))
        prof = (0, 0, 0, 0, 0, 0)
    }

    /// Wires the surfaces' pages (running) or lets the system page them again (stopped).
    func setWired(_ wired: Bool) {
        let failed = wiring.set(wired: wired)
        if failed > 0 && !Self.wiringFailureNoted {
            Self.wiringFailureNoted = true
            let code = wiring.lastError   // captured at the failing mlock
            WallpaperController.note("could not wire \(failed) surface(s) (errno \(code): \(String(cString: strerror(code)))): writes may page-fault")
        }
    }

    /// Before the layer goes away: nothing stays wired.
    func release() { wiring.set(wired: false) }

    /// The surface on screen as an image (debug snapshots), nil before the first present.
    func shownImage() -> CGImage? {
        guard book.front >= 0 else { return nil }
        let surface = surfaces[book.front]
        guard surface.lock(options: .readOnly, seed: nil) == KERN_SUCCESS else { return nil }
        defer { surface.unlock(options: .readOnly, seed: nil) }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let ctx = CGContext(data: surface.baseAddress, width: surface.width, height: surface.height,
                                  bitsPerComponent: 8, bytesPerRow: surface.bytesPerRow, space: space, bitmapInfo: info)
        else { return nil }
        return ctx.makeImage()
    }

    /// Renders `frame` in full into a scratch buffer and counts pixels that differ from `surface`.
    private func check(_ surface: IOSurface, frame: GridFrame, against reference: Blitter) {
        let width = cols * metrics.cellW, height = rows * metrics.cellH
        var scratch = [UInt32](repeating: 0, count: width * height)
        scratch.withUnsafeMutableBytes { buf in
            _ = reference.blit(frame: frame, into: buf.baseAddress!, bytesPerRow: width * 4,
                               bgAlpha: bgAlpha, contentAlpha: contentAlpha, force: true)
        }
        let stride = surface.bytesPerRow / 4
        let shown = surface.baseAddress.assumingMemoryBound(to: UInt32.self)
        var differ = 0
        for y in 0..<height {
            for x in 0..<width where shown[y * stride + x] != scratch[y * width + x] { differ += 1 }
        }
        WallpaperController.note("verify surface \(surfaces.firstIndex(of: surface) ?? -1): \(differ) pixels differ from a full render")
    }
}
