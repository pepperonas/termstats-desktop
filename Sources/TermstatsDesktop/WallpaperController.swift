import AppKit
import DesktopCore
import os

/// One borderless window per chosen screen, just above the wallpaper and below Finder's icons,
/// each showing the same `cols x rows` grid: the bridge draws once, every display blits that
/// frame at its own scale. The grid is the smallest fit across the screens, capped by the
/// settings, and placed by the settings' anchor and inset. Rebuilt when the screens or a
/// geometry setting change.
@MainActor
final class WallpaperController {
    private static let log = Logger(subsystem: "io.celox.termstats-desktop", category: "wallpaper")
    private static let toStderr = ProcessInfo.processInfo.environment["TSD_LOG"] == "1"

    /// Logs to the unified log, and to stderr with TSD_LOG=1.
    static func note(_ message: String) {
        log.info("\(message, privacy: .public)")
        if toStderr { FileHandle.standardError.write(Data(("termstats-desktop: " + message + "\n").utf8)) }
    }

    struct Display {
        let screen: NSScreen
        let window: NSWindow
        let surface: SurfaceLayer
        let margins: [CALayer]
    }

    let bridge: CoreBridge
    private(set) var settings: Settings
    private(set) var bgAlpha: UInt8 = 230
    private(set) var contentAlpha: UInt8 = 255
    private(set) var displays: [Display] = []
    /// The surfaces' pages are wired while the dashboard runs (`setWired`), new ones follow.
    private var wired = false
    /// Core options are sent only when they change (`ts_set_options` marks every row dirty).
    private var optionsSync: CoreOptionsSync
    /// The sampling interval in effect (the plan's); nil until the first plan.
    private var coreInterval: Double?
    /// What the selected screens looked like at the last rebuild.
    private var screenSignature: ScreenSignature?
    private(set) var cols = 0
    private(set) var rows = 0
    /// What the margins were last painted with (theme bg, bgAlpha).
    private var marginLook: (UInt32, UInt8)?
    private var screenObserver: NSObjectProtocol?
    private var occlusionObserver: NSObjectProtocol?
    /// Called after a rebuild so the owner can draw at once instead of waiting for the next tick.
    var onRebuild: (() -> Void)?
    /// Called when any of the windows' occlusion state changes.
    var onVisibilityChange: (() -> Void)?

    /// Whether macOS says any of the windows is (partly) visible. ⚠️ Unreliable (spike): it said
    /// "visible" on fully covered displays - the tick policy stops only after a grace period.
    var anyWindowVisible: Bool {
        displays.contains { $0.window.occlusionState.contains(.visible) }
    }

    init(bridge: CoreBridge, settings: Settings) {
        self.bridge = bridge
        self.settings = settings
        optionsSync = CoreOptionsSync(sent: settings.coreOptions)   // the bridge was created with them
        setAlphas(settings)
        rebuild()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let last = self.screenSignature, last == Self.signature(self.chosenScreens()) {
                    Self.note("screens changed: the selected screens are the same, no rebuild")
                    return
                }
                Self.note("screens changed: rebuilding")
                self.rebuild()
                self.onRebuild?()
            }
        }
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main
        ) { [weak self] note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let self, let window, self.displays.contains(where: { $0.window === window }) else { return }
                self.onVisibilityChange?()
            }
        }
    }

    // MARK: Displays

    /// The display's UUID string (stable across reboots and ports, unlike the CGDirectDisplayID).
    static func uuid(of screen: NSScreen) -> String? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    /// Every connected display: (uuid, name).
    static func connectedDisplays() -> [(id: String, name: String)] {
        NSScreen.screens.compactMap { screen in uuid(of: screen).map { ($0, screen.localizedName) } }
    }

    /// The screens the settings choose; all of them when none is chosen or none of the chosen
    /// ones is connected (a desktop without the dashboard because a display was unplugged
    /// would look like a crash).
    private func chosenScreens() -> [NSScreen] {
        let screens = NSScreen.screens
        guard !settings.displayIDs.isEmpty else { return screens }
        let chosen = screens.filter { Self.uuid(of: $0).map(settings.displayIDs.contains) ?? false }
        if chosen.isEmpty { Self.note("none of the chosen displays is connected: using all") }
        return chosen.isEmpty ? screens : chosen
    }

    // MARK: Settings

    private func setAlphas(_ s: Settings) {
        bgAlpha = Settings.alpha(s.backgroundOpacity)
        contentAlpha = Settings.alpha(s.contentOpacity)
    }

    /// Applies new settings: core options, opacities, and - only when the grid's size or place
    /// changes - new windows. The caller redraws afterwards.
    func apply(_ new: Settings) {
        let old = settings
        settings = new
        syncCoreOptions()
        setAlphas(new)
        for display in displays {
            display.surface.bgAlpha = bgAlpha
            display.surface.contentAlpha = contentAlpha
        }
        if new.geometryDiffers(from: old) {
            Self.note("geometry changed: rebuilding")
            rebuild()
        }
    }

    /// The interval the plan samples at (doubled on low power): the core's chart titles follow it.
    func setCoreInterval(_ interval: Double) {
        guard interval > 0, interval != coreInterval else { return }
        coreInterval = interval
        syncCoreOptions()
    }

    /// Sends the core options when they differ from the last ones sent; a refused theme falls back
    /// to "default".
    private func syncCoreOptions() {
        let options = settings.coreOptions(interval: coreInterval ?? settings.clamped().interval)
        guard optionsSync.needsUpdate(options) else { return }
        if !bridge.set(options: options) {
            Self.note("the core refused theme '\(options.theme)': using default")
            var fallback = options
            fallback.theme = "default"
            bridge.set(options: fallback)
        }
    }

    static func signature(_ screens: [NSScreen]) -> ScreenSignature {
        ScreenSignature(screens.map {
            ScreenSignature.Screen(id: uuid(of: $0) ?? $0.localizedName, frame: $0.frame,
                                   visibleFrame: $0.visibleFrame, scale: $0.backingScaleFactor)
        })
    }

    // MARK: Windows

    /// Closes every window and opens one per chosen screen.
    func rebuild() {
        for display in displays { display.window.orderOut(nil); display.window.close(); display.surface.release() }
        displays = []
        marginLook = nil
        let screens = chosenScreens()
        screenSignature = Self.signature(screens)
        guard !screens.isEmpty else { cols = 0; rows = 0; return }
        let fits = screens.map {
            GridMetrics.fit(area: settings.anchor.fitArea($0.visibleFrame.size, inset: settings.inset),
                            scale: $0.backingScaleFactor, pointSize: settings.fontSize.map { CGFloat($0) },
                            maxCols: settings.maxColumns, maxRows: settings.maxRows)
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
            surface.setWired(wired)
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

            // The grid inside the visible frame (menu bar and Dock excluded), on whole pixels.
            let scale = fit.metrics.scale
            let size = surface.pointSize
            let visible = screen.visibleFrame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
            let grid = CGRect(origin: settings.anchor.origin(in: visible, size: size, inset: settings.inset, scale: scale),
                              size: size)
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
                      + "\(fit.metrics.pointSize) pt, cell \(fit.metrics.cellW)x\(fit.metrics.cellH) px, fits \(fit.cols)x\(fit.rows), grid \(cols)x\(rows), "
                      + "anchor \(settings.anchor.rawValue) at \(Int(grid.minX)),\(Int(grid.minY))")
        }
    }

    /// Debug (TSD_SNAPSHOT_DIR): writes what each window holds - margins in their colour, the
    /// shown surface at its grid frame - as `<prefix>-w<windowNumber>.png`. Works while the
    /// screen is locked or asleep, when the window server refuses `screencapture -l`.
    func snapshot(to dir: URL, prefix: String) {
        for display in displays {
            guard let image = display.surface.shownImage() else { continue }
            let scale = display.surface.metrics.scale
            let size = display.screen.frame.size
            let w = Int(size.width * scale), h = Int(size.height * scale)
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.setFillColor(CGColor(gray: 0.5, alpha: 1))   // grey = the wallpaper under translucent parts
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.scaleBy(x: scale, y: scale)
            for margin in display.margins {
                if let color = margin.backgroundColor { ctx.setFillColor(color); ctx.fill(margin.frame) }
            }
            ctx.draw(image, in: display.surface.layer.frame)
            guard let out = ctx.makeImage() else { continue }
            let url = dir.appendingPathComponent("\(prefix)-w\(display.window.windowNumber).png")
            let rep = NSBitmapImageRep(cgImage: out)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            Self.note("snapshot \(url.lastPathComponent)")
        }
    }

    /// Wired while the dashboard runs and `keepMemoryResident` is on, unwired otherwise
    /// (display asleep, locked, paused, setting off). New layers follow the current state.
    func setWired(_ on: Bool) {
        guard on != wired else { return }
        wired = on
        for display in displays { display.surface.setWired(on) }
        Self.note("surfaces \(on ? "wired" : "unwired")")
    }

    /// Draws the dashboard once and presents it on every CURRENT display (a rebuild drops the
    /// windows of removed screens first, so their surfaces are never written again). `force`
    /// redraws every cell (after a pause); `regions` = what the core draws anew (frames between
    /// samples: only the audio). Returns the cells written.
    @discardableResult
    func draw(now: Double, force: Bool = false, regions: Regions = .all) -> Int {
        guard cols > 0, rows > 0, let frame = bridge.draw(width: cols, height: rows, now: now, regions: regions) else { return 0 }
        // Margins follow the theme AND the opacity (both can change without a rebuild).
        if marginLook.map({ $0 != (frame.themeBG, bgAlpha) }) ?? true {
            marginLook = (frame.themeBG, bgAlpha)
            let rgb = frame.themeBG
            let color = CGColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                                blue: CGFloat(rgb & 255) / 255, alpha: CGFloat(bgAlpha) / 255)
            for display in displays { for margin in display.margins { margin.backgroundColor = color } }
        }
        var written = 0
        for display in displays { written += display.surface.present(frame: frame, force: force) }
        return written
    }
}
