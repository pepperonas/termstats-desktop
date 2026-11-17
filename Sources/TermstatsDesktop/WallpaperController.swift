import AppKit
import DesktopCore
import os

/// One borderless window per screen, just above the wallpaper and below Finder's icons, each
/// showing the same `cols x rows` grid: the bridge draws once, every display blits that frame
/// at its own scale. The grid is the smallest fit across the screens, capped at 200x60.
/// Rebuilt when the screens change.
@MainActor
final class WallpaperController {
    static let maxCols = 200
    static let maxRows = 60
    private static let log = Logger(subsystem: "io.celox.termstats-desktop", category: "wallpaper")

    /// Logs to the unified log and to stderr (the bare binary is run from a shell in this task).
    static func note(_ message: String) {
        log.info("\(message, privacy: .public)")
        FileHandle.standardError.write(Data(("termstats-desktop: " + message + "\n").utf8))
    }

    struct Display {
        let screen: NSScreen
        let window: NSWindow
        let surface: SurfaceLayer
        let margins: [CALayer]
    }

    let bridge: CoreBridge
    var bgAlpha: UInt8 = 230
    var contentAlpha: UInt8 = 255
    private(set) var displays: [Display] = []
    private(set) var cols = 0
    private(set) var rows = 0
    private var marginColor: UInt32?
    private var screenObserver: NSObjectProtocol?
    /// Called after a rebuild so the owner can draw at once instead of waiting for the next tick.
    var onRebuild: (() -> Void)?

    init(bridge: CoreBridge) {
        self.bridge = bridge
        rebuild()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Self.note("screens changed: rebuilding")
                self.rebuild()
                self.onRebuild?()
            }
        }
    }

    /// Closes every window and opens one per screen.
    func rebuild() {
        for display in displays { display.window.orderOut(nil); display.window.close() }
        displays = []
        marginColor = nil
        let screens = NSScreen.screens
        guard !screens.isEmpty else { cols = 0; rows = 0; return }
        let fits = screens.map {
            GridMetrics.fit(area: $0.visibleFrame.size, scale: $0.backingScaleFactor, pointSize: nil,
                            maxCols: Self.maxCols, maxRows: Self.maxRows)
        }
        cols = fits.map(\.cols).min() ?? GridMetrics.minCols
        rows = fits.map(\.rows).min() ?? GridMetrics.minRows
        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
        for (screen, fit) in zip(screens, fits) {
            guard let surface = SurfaceLayer(metrics: fit.metrics, cols: cols, rows: rows) else {
                Self.note("no IOSurface for \(screen.localizedName)")
                continue
            }
            surface.bgAlpha = bgAlpha
            surface.contentAlpha = contentAlpha
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.level = level
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
            window.ignoresMouseEvents = true
            window.isOpaque = false
            window.hasShadow = false
            window.backgroundColor = .clear
            window.isReleasedWhenClosed = false
            window.animationBehavior = .none

            let root = CALayer()
            root.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
            let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.layer = root
            view.wantsLayer = true
            window.contentView = view

            // The grid, centred in the visible frame (menu bar and Dock excluded), on whole pixels.
            let scale = fit.metrics.scale
            let size = surface.pointSize
            let visible = screen.visibleFrame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
            let x0 = ((visible.minX + (visible.width - size.width) / 2) * scale).rounded() / scale
            let y0 = ((visible.minY + (visible.height - size.height) / 2) * scale).rounded() / scale
            let grid = CGRect(origin: CGPoint(x: x0, y: y0), size: size)
            surface.layer.frame = grid

            // The rest of the screen gets the dashboard's background too: four plain layers around
            // the grid, not one under it - the surface is translucent and alpha would add up.
            let bounds = CGRect(origin: .zero, size: screen.frame.size)
            let margins = [
                CGRect(x: 0, y: 0, width: bounds.width, height: grid.minY),
                CGRect(x: 0, y: grid.maxY, width: bounds.width, height: bounds.height - grid.maxY),
                CGRect(x: 0, y: grid.minY, width: grid.minX, height: grid.height),
                CGRect(x: grid.maxX, y: grid.minY, width: bounds.width - grid.maxX, height: grid.height)
            ].map { rect -> CALayer in
                let layer = CALayer()
                layer.frame = rect.width > 0 && rect.height > 0 ? rect : .zero
                layer.actions = ["backgroundColor": NSNull(), "bounds": NSNull(), "position": NSNull()]
                root.addSublayer(layer)
                return layer
            }
            root.addSublayer(surface.layer)

            window.setFrame(screen.frame, display: false)
            window.orderFrontRegardless()
            displays.append(Display(screen: screen, window: window, surface: surface, margins: margins))
            Self.note("window \(window.windowNumber) on \(screen.localizedName): \(Int(screen.frame.width))x\(Int(screen.frame.height)) pt @\(scale)x, "
                      + "\(fit.metrics.pointSize) pt, cell \(fit.metrics.cellW)x\(fit.metrics.cellH) px, fits \(fit.cols)x\(fit.rows), grid \(cols)x\(rows)")
        }
    }

    /// Draws the dashboard once and presents it on every display. Returns the cells written.
    @discardableResult
    func draw(now: Double) -> Int {
        guard cols > 0, rows > 0, let frame = bridge.draw(width: cols, height: rows, now: now) else { return 0 }
        if marginColor != frame.themeBG {
            marginColor = frame.themeBG
            let rgb = frame.themeBG
            let color = CGColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                                blue: CGFloat(rgb & 255) / 255, alpha: CGFloat(bgAlpha) / 255)
            for display in displays { for margin in display.margins { margin.backgroundColor = color } }
        }
        var written = 0
        for display in displays { written += display.surface.present(frame: frame) }
        return written
    }
}
