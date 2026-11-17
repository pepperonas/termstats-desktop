// Draws the app icon: a dark rounded square with four horizontal meter bars in the termstats
// default theme's ramp (teal -> amber -> coral) on a track, like the dashboard's meters.
//
//   swift Scripts/make_icon.swift <out.iconset>     then: iconutil -c icns <out.iconset>
//
// Sources/TermstatsDesktop/Resources/AppIcon.icns is committed; Scripts/build_app.sh runs both
// steps to draw it again when that file is missing (delete it to regenerate).
import AppKit
import CoreGraphics

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

// termstats theme "default": ramp stops and colours.
let stops: [(CGFloat, UInt32)] = [(0.00, 0x5f7f80), (0.30, 0x3aa898), (0.60, 0xc0922c), (1.00, 0xff7b78)]
let bg = rgb(0x1a1b26)
let border = rgb(0x4b5160)
let track = rgb(0x2a2c3a)

func draw(size: Int) -> CGImage {
    let s = CGFloat(size)
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // macOS icon grid: the tile is 824/1024 of the canvas, corner radius ~185/1024.
    let inset = s * 100 / 1024
    let tile = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let radius = s * 185 / 1024
    let path = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)
    // Soft drop shadow, then the tile.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 10 / 1024), blur: s * 28 / 1024, color: rgb(0x000000, 0.45))
    ctx.addPath(path)
    ctx.setFillColor(bg)
    ctx.fillPath()
    ctx.restoreGState()
    // A faint vertical sheen and the panel border.
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let sheen = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                           colors: [rgb(0xffffff, 0.07), rgb(0xffffff, 0.0)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sheen, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.midY), options: [])
    ctx.restoreGState()
    ctx.addPath(path)
    ctx.setStrokeColor(border)
    ctx.setLineWidth(max(1, s * 8 / 1024))
    ctx.strokePath()

    // Four meters: track + filled part, the fill graded along the ramp up to its own level.
    let levels: [CGFloat] = [0.92, 0.48, 0.71, 0.30]
    let left = tile.minX + tile.width * 0.16
    let width = tile.width * 0.68
    let barH = tile.height * 0.095
    let gap = tile.height * 0.075
    let total = CGFloat(levels.count) * barH + CGFloat(levels.count - 1) * gap
    var y = tile.midY + total / 2 - barH
    let ramp = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                          colors: stops.map { rgb($0.1) } as CFArray, locations: stops.map { $0.0 })!
    for level in levels {
        let r = barH / 2
        let full = CGRect(x: left, y: y, width: width, height: barH)
        ctx.addPath(CGPath(roundedRect: full, cornerWidth: r, cornerHeight: r, transform: nil))
        ctx.setFillColor(track)
        ctx.fillPath()
        let filled = CGRect(x: left, y: y, width: max(barH, width * level), height: barH)
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: filled, cornerWidth: r, cornerHeight: r, transform: nil))
        ctx.clip()
        // The ramp spans the whole meter: a short bar stays teal, a full one reaches coral.
        ctx.drawLinearGradient(ramp, start: CGPoint(x: left, y: 0), end: CGPoint(x: left + width, y: 0), options: [])
        ctx.restoreGState()
        y -= barH + gap
    }
    return ctx.makeImage()!
}

let args = CommandLine.arguments
guard args.count == 2 else {
    FileHandle.standardError.write(Data("usage: make_icon.swift <out.iconset>\n".utf8))
    exit(2)
}
let dir = URL(fileURLWithPath: args[1])
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
    let rep = NSBitmapImageRep(cgImage: draw(size: points * scale))
    try rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name))
}
print("make_icon: \(dir.path)")
