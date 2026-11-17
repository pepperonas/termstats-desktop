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
    private var pending: [[Bool]] = []
    private var front = -1
    private var lastAlphas: (UInt8, UInt8)?
    private var lockFailureNoted = false
    /// A present was skipped: the screen does not show the latest frame.
    private var behind = false
    /// Debug (TSD_VERIFY=1): after each present, compare the shown surface with a full render.
    private let verify: Blitter?
    private(set) var cellsWritten = 0
    private(set) var presents = 0

    /// The layer's size in points.
    var pointSize: CGSize {
        CGSize(width: CGFloat(cols * metrics.cellW) / metrics.scale, height: CGFloat(rows * metrics.cellH) / metrics.scale)
    }

    init?(metrics: GridMetrics, cols: Int, rows: Int) {
        self.metrics = metrics
        self.cols = cols
        self.rows = rows
        let width = cols * metrics.cellW, height = rows * metrics.cellH
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList()
        for _ in 0..<2 {
            guard let surface = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4,
                                                      .pixelFormat: 0x4247_5241 as UInt32])   // 'BGRA'
            else { return nil }
            if let srgb {
                IOSurfaceSetValue(unsafeBitCast(surface, to: IOSurfaceRef.self), kIOSurfaceColorSpace, srgb)
            }
            surfaces.append(surface)
            blitters.append(Blitter(metrics: metrics, cols: cols, rows: rows))
            pending.append(Array(repeating: false, count: rows))
        }
        verify = ProcessInfo.processInfo.environment["TSD_VERIFY"] == "1"
            ? Blitter(metrics: metrics, cols: cols, rows: rows) : nil
        layer.contentsScale = metrics.scale
        layer.contentsGravity = .bottomLeft
        layer.isOpaque = false
        layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
    }

    /// Writes `frame` and shows it. Returns the cells written. `force` (after a pause): every
    /// row of both surfaces counts as pending and the blitter redraws every cell.
    @discardableResult
    func present(frame: GridFrame, force: Bool = false) -> Int {
        for i in pending.indices {
            if force { pending[i] = Array(repeating: true, count: rows); continue }
            for row in frame.dirtyRows where row >= 0 && row < rows { pending[i][row] = true }
        }
        let alphas = (bgAlpha, contentAlpha)
        // Remembered only once a frame was shown with them: a skipped present must not hide the change.
        let alphasChanged = lastAlphas.map { $0 != alphas } ?? true
        // The surface on screen already shows the previous frame: nothing new, nothing to do
        // (unless a present was skipped, then the screen is behind).
        if !force && front >= 0 && frame.dirtyRows.isEmpty && !alphasChanged && !behind { return 0 }

        let back = front < 0 ? 0 : 1 - front
        let surface = surfaces[back]
        let scan = (0..<rows).filter { pending[back][$0] }
        // A surface that cannot be locked is not written and not shown: its rows stay pending.
        let locked = surface.lock(options: [], seed: nil)
        guard locked == KERN_SUCCESS else {
            if !lockFailureNoted {
                lockFailureNoted = true
                WallpaperController.note("IOSurface lock failed (\(locked)): frame skipped")
            }
            behind = true
            return 0
        }
        let written = blitters[back].blit(frame: frame, rows: scan, into: surface.baseAddress,
                                          bytesPerRow: surface.bytesPerRow, bgAlpha: bgAlpha,
                                          contentAlpha: contentAlpha, force: force)
        if let verify { check(surface, frame: frame, against: verify) }
        surface.unlock(options: [], seed: nil)
        pending[back] = Array(repeating: false, count: rows)
        layer.contents = surface
        front = back
        lastAlphas = alphas
        behind = false
        cellsWritten += written
        presents += 1
        return written
    }

    /// The surface on screen as an image (debug snapshots), nil before the first present.
    func shownImage() -> CGImage? {
        guard front >= 0 else { return nil }
        let surface = surfaces[front]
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
