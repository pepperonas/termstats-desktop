// THROWAWAY: answers what a desktop-level window does on this macOS and what it costs.
// usage: Spike --frame ansi.txt [--fps N] [--band ROWS] [--seconds S] [--font PT] [--level-offset N]
import AppKit
import CoreText

struct Cell { var ch: UInt32 = 32; var fg: UInt32 = 0xC8C8C8; var bold = false }

func parseANSI(_ text: String) -> [[Cell]] {
    var rows: [[Cell]] = []
    for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
        var row: [Cell] = []
        var fg: UInt32 = 0xC8C8C8
        var bold = false
        var it = line.unicodeScalars.makeIterator()
        while let s = it.next() {
            if s.value == 0x1B {
                guard it.next()?.value == 0x5B else { continue }
                var params = ""
                while let p = it.next() {
                    if p.value >= 0x40 && p.value <= 0x7E { break }
                    params.unicodeScalars.append(p)
                }
                let n = params.split(separator: ";").map { Int($0) ?? 0 }
                var i = 0
                if n.isEmpty { fg = 0xC8C8C8; bold = false }
                while i < n.count {
                    switch n[i] {
                    case 0: fg = 0xC8C8C8; bold = false
                    case 1: bold = true
                    case 22: bold = false
                    case 39: fg = 0xC8C8C8
                    case 38 where i + 4 < n.count && n[i + 1] == 2:
                        fg = UInt32(n[i + 2]) << 16 | UInt32(n[i + 3]) << 8 | UInt32(n[i + 4]); i += 4
                    default: break
                    }
                    i += 1
                }
            } else {
                row.append(Cell(ch: s.value, fg: fg, bold: bold))
            }
        }
        rows.append(row)
    }
    while let l = rows.last, l.isEmpty { rows.removeLast() }
    return rows
}

nonisolated(unsafe) var colorCache: [UInt64: CGColor] = [:]
func cg(_ rgb: UInt32, _ a: CGFloat = 1) -> CGColor {
    let key = UInt64(rgb) << 8 | UInt64(a * 255)
    if let c = colorCache[key] { return c }
    let c = CGColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: a)
    colorCache[key] = c
    return c
}

final class Grid: NSObject, CALayerDelegate {
    var rows: [[Cell]]
    let cols: Int
    let cw: CGFloat, chh: CGFloat, descent: CGFloat
    let font: CTFont, bold: CTFont
    var layers: [CALayer] = []
    var missing = Set<UInt32>()
    var drawNs: UInt64 = 0
    var draws = 0

    init(rows: [[Cell]], pt: CGFloat, scale: CGFloat) {
        self.rows = rows
        cols = rows.map(\.count).max() ?? 0
        let f = NSFont.monospacedSystemFont(ofSize: pt, weight: .regular)
        let b = NSFont.monospacedSystemFont(ofSize: pt, weight: .semibold)
        font = f as CTFont; bold = b as CTFont
        var g: CGGlyph = 0; var u: UniChar = 77; var adv = CGSize.zero
        CTFontGetGlyphsForCharacters(font, &u, &g, 1)
        CTFontGetAdvancesForGlyphs(font, .horizontal, &g, &adv, 1)
        cw = (adv.width * scale).rounded() / scale
        let h = CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)
        chh = (h * scale).rounded(.up) / scale
        descent = CTFontGetDescent(font)
    }

    func build(into root: CALayer, size: CGSize, scale: CGFloat) {
        let w = CGFloat(cols) * cw, h = CGFloat(rows.count) * chh
        let x0 = ((size.width - w) / 2 * scale).rounded() / scale
        let y0 = ((size.height - h) / 2 * scale).rounded() / scale
        for r in 0..<rows.count {
            let l = CALayer()
            l.frame = CGRect(x: x0, y: y0 + h - CGFloat(r + 1) * chh, width: w, height: chh)
            l.contentsScale = scale
            if CommandLine.arguments.contains("--rgba8") { l.contentsFormat = .RGBA8Uint }
            if CommandLine.arguments.contains("--opaque") { l.isOpaque = true }
            l.delegate = self
            l.setValue(r, forKey: "row")
            l.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
            l.setNeedsDisplay()
            root.addSublayer(l)
            layers.append(l)
        }
    }

    func draw(_ layer: CALayer, in ctx: CGContext) {
        let r = layer.value(forKey: "row") as! Int
        let t0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID); defer { drawNs += clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t0; draws += 1 }
        let row = rows[r]
        if layer.isOpaque { ctx.setFillColor(cg(0x0B0D12)); ctx.fill(layer.bounds) }
        var i = 0
        var glyphs: [CGGlyph] = [], pos: [CGPoint] = []
        while i < row.count {
            let c = row[i]
            let x = CGFloat(i) * cw
            if c.ch >= 0x2800 && c.ch <= 0x28FF {
                let bits = c.ch - 0x2800
                ctx.setFillColor(cg(c.fg))
                let dw = cw / 2, dh = chh / 4
                let map: [(UInt32, Int, Int)] = [(1,0,0),(2,0,1),(4,0,2),(0x40,0,3),(8,1,0),(0x10,1,1),(0x20,1,2),(0x80,1,3)]
                for (bit, cx, cy) in map where bits & bit != 0 {
                    ctx.fill(CGRect(x: x + CGFloat(cx) * dw + dw * 0.2, y: chh - CGFloat(cy + 1) * dh + dh * 0.2,
                                    width: dw * 0.6, height: dh * 0.6))
                }
                i += 1; continue
            }
            if c.ch >= 0x2581 && c.ch <= 0x2588 {
                ctx.setFillColor(cg(c.fg))
                ctx.fill(CGRect(x: x, y: 0, width: cw, height: chh * CGFloat(c.ch - 0x2580) / 8))
                i += 1; continue
            }
            if c.ch >= 0x2589 && c.ch <= 0x258F {
                ctx.setFillColor(cg(c.fg))
                ctx.fill(CGRect(x: x, y: 0, width: cw * CGFloat(0x2590 - c.ch) / 8, height: chh))
                i += 1; continue
            }
            if c.ch >= 0x2591 && c.ch <= 0x2593 {
                ctx.setFillColor(cg(c.fg, CGFloat(c.ch - 0x2590) / 4))
                ctx.fill(CGRect(x: x, y: 0, width: cw, height: chh))
                i += 1; continue
            }
            if c.ch == 32 { i += 1; continue }
            // a run of glyphs in one colour and weight
            glyphs.removeAll(keepingCapacity: true); pos.removeAll(keepingCapacity: true)
            let f = c.bold ? bold : font
            var j = i
            while j < row.count, row[j].fg == c.fg, row[j].bold == c.bold {
                let ch = row[j].ch
                if (ch >= 0x2800 && ch <= 0x28FF) || (ch >= 0x2581 && ch <= 0x2593) { break }
                if ch != 32, ch <= 0xFFFF {
                    var u = UniChar(ch); var g: CGGlyph = 0
                    if CTFontGetGlyphsForCharacters(f, &u, &g, 1) {
                        glyphs.append(g); pos.append(CGPoint(x: CGFloat(j) * cw, y: descent))
                    } else { missing.insert(ch) }
                }
                j += 1
            }
            ctx.setFillColor(cg(c.fg))
            CTFontDrawGlyphs(f, glyphs, pos, glyphs.count, ctx)
            i = max(j, i + 1)
        }
    }
}

final class App: NSObject, NSApplicationDelegate {
    var windows: [NSWindow] = []
    var grids: [Grid] = []
    var blitGrids: [BlitGrid] = []
    var timer: DispatchSourceTimer?
    var ticks = 0
    let args = CommandLine.arguments
    func arg(_ name: String) -> String? {
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
    func log(_ s: String) { FileHandle.standardError.write(("spike: " + s + "\n").data(using: .utf8)!) }

    func applicationDidFinishLaunching(_ n: Notification) {
        let text = (try? String(contentsOfFile: arg("--frame") ?? "", encoding: .utf8)) ?? "no frame"
        let rows = parseANSI(text)
        let pt = CGFloat(Double(arg("--font") ?? "12") ?? 12)
        let offset = Int(arg("--level-offset") ?? "-1") ?? -1
        let iconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
        log("desktop level \(CGWindowLevelForKey(.desktopWindow)) icon level \(iconLevel) using \(iconLevel + offset)")
        for screen in NSScreen.screens {
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = NSWindow.Level(rawValue: iconLevel + offset)
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
            w.ignoresMouseEvents = true
            w.isOpaque = false
            w.hasShadow = false
            w.backgroundColor = .clear
            w.isReleasedWhenClosed = false
            let v = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            v.wantsLayer = true
            v.layer!.backgroundColor = cg(0x0B0D12, 0.92)
            w.contentView = v
            let scale = screen.backingScaleFactor
            if args.contains("--blit") {
                let b = BlitGrid(rows: rows, pt: pt, scale: scale)
                let bw = CGFloat(b.cols * b.cwPx) / scale, bh = CGFloat(rows.count * b.chPx) / scale
                b.layer.frame = CGRect(x: ((screen.frame.width - bw) / 2 * scale).rounded() / scale,
                                       y: ((screen.frame.height - bh) / 2 * scale).rounded() / scale, width: bw, height: bh)
                v.layer!.addSublayer(b.layer)
                b.blit()
                blitGrids.append(b)
            }
            let g = Grid(rows: rows, pt: pt, scale: scale)
            if !args.contains("--blit") { g.build(into: v.layer!, size: screen.frame.size, scale: scale) }
            grids.append(g)
            w.setFrame(screen.frame, display: true)
            w.orderFrontRegardless()
            windows.append(w)
            log("window \(w.windowNumber)")
            log("screen \(screen.localizedName) \(Int(screen.frame.width))x\(Int(screen.frame.height)) @\(scale)x cell \(g.cw)x\(g.chh) grid \(g.cols)x\(rows.count) fits \(Int(screen.frame.width / g.cw))x\(Int(screen.frame.height / g.chh))")
            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: w, queue: .main) { [weak self] _ in
                self?.log("occlusion \(screen.localizedName): visible=\(w.occlusionState.contains(.visible))")
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.log("space changed; visible=\(self?.windows.map { $0.occlusionState.contains(.visible) } ?? [])")
        }
        let fps = Double(arg("--fps") ?? "0") ?? 0
        let band = Int(arg("--band") ?? "20") ?? 20
        if fps > 0 {
            let t = DispatchSource.makeTimerSource(queue: .main)
            t.schedule(deadline: .now() + 1, repeating: 1 / fps, leeway: .milliseconds(Int(100 / fps)))
            t.setEventHandler { [weak self] in
                guard let self else { return }
                self.ticks += 1
                for b in self.blitGrids {
                    for r in 0..<min(band, b.rows.count) { b.rows[r].append(b.rows[r].removeFirst()) }
                    b.blit()
                }
                if !self.blitGrids.isEmpty { return }
                for g in self.grids {
                    let n = min(band, g.rows.count)
                    for r in 0..<n where !g.rows[r].isEmpty {
                        g.rows[r].append(g.rows[r].removeFirst())
                        g.layers[r].setNeedsDisplay()
                    }
                }
            }
            t.resume(); timer = t
        }
        let secs = Double(arg("--seconds") ?? "20") ?? 20
        let start = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + secs) { [weak self] in
            var u = rusage(); getrusage(RUSAGE_SELF, &u)
            let cpu = Double(u.ru_utime.tv_sec) + Double(u.ru_utime.tv_usec) / 1e6 + Double(u.ru_stime.tv_sec) + Double(u.ru_stime.tv_usec) / 1e6
            let wall = Date().timeIntervalSince(start)
            self?.log(String(format: "cpu %.3f s over %.1f s = %.2f %% of a core; ticks %d; maxrss %.1f MB", cpu, wall, cpu / wall * 100, self?.ticks ?? 0, Double(u.ru_maxrss) / 1048576))
            for g in self?.grids ?? [] { self?.log(String(format: "draw: %d calls, %.3f s cpu in draw, %.0f us each", g.draws, Double(g.drawNs) / 1e9, Double(g.drawNs) / 1e3 / Double(max(g.draws, 1)))) }
            for b in self?.blitGrids ?? [] { self?.log(String(format: "blit: %d calls, %.3f s cpu, %.0f us each, %d cells, %d masks", b.blits, Double(b.blitNs) / 1e9, Double(b.blitNs) / 1e3 / Double(max(b.blits, 1)), b.cellsDrawn, b.masks.count)) }
            let miss = self?.grids.first?.missing.sorted().map { String(format: "U+%04X", $0) }.joined(separator: " ") ?? ""
            self?.log("glyphs missing in font: \(miss.isEmpty ? "none" : miss)")
            NSApp.terminate(nil)
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = App()
app.delegate = delegate
app.run()
