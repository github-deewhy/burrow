// Renders Burrow's app icon (a burrow in perspective, glowing at the end, in a deep-indigo squircle) and builds Resources/AppIcon.icns.
// Usage: swift tools/make_icon.swift
import AppKit

func render(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: px, height: px)
    NSGraphicsContext.saveGraphicsState()
    let gc = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = gc
    let ctx = gc.cgContext
    let s = CGFloat(px) / 1024
    ctx.scaleBy(x: s, y: s)

    // Tile (macOS grid: 824pt square centred in 1024).
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 186, yRadius: 186)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    NSColor.black.setFill(); tilePath.fill()
    ctx.restoreGState()

    ctx.saveGState()
    tilePath.addClip()
    let cs = CGColorSpaceCreateDeviceRGB()
    let bg = CGGradient(colorsSpace: cs, colors: [
        NSColor(red: 0.05, green: 0.03, blue: 0.20, alpha: 1).cgColor,
        NSColor(red: 0.16, green: 0.10, blue: 0.52, alpha: 1).cgColor,
        NSColor(red: 0.04, green: 0.45, blue: 0.80, alpha: 1).cgColor,
    ] as CFArray, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 160, y: 924), end: CGPoint(x: 900, y: 100), options: [])

    // Burrow in perspective: eccentric discs receding toward a light at the end.
    func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
    let n = 8
    var lastCenter = CGPoint.zero
    var lastRadius: CGFloat = 0
    var mouth = NSBezierPath()
    for i in 0..<n {
        let s = CGFloat(i) / CGFloat(n - 1)
        let radius = 345 * pow(0.115, s)
        let center = CGPoint(x: 462 + 175 * s, y: 560 - 190 * s)
        // Dark at the mouth, glowing indigo -> cyan toward the end.
        let (r, g, b): (CGFloat, CGFloat, CGFloat) = s < 0.6
            ? (lerp(0.015, 0.30, s / 0.6), lerp(0.015, 0.24, s / 0.6), lerp(0.09, 0.92, s / 0.6))
            : (lerp(0.30, 0.20, (s - 0.6) / 0.4), lerp(0.24, 0.86, (s - 0.6) / 0.4), lerp(0.92, 1.0, (s - 0.6) / 0.4))
        let disc = NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        NSColor(red: r, green: g, blue: b, alpha: 1).setFill(); disc.fill()
        // Rim light, brightest on the upper-left lip of each ring.
        ctx.saveGState()
        disc.addClip()
        let rim = CGGradient(colorsSpace: cs, colors: [
            NSColor(red: 0.55, green: 0.65, blue: 1, alpha: 0.50 - 0.30 * s).cgColor, NSColor(red: 0.55, green: 0.65, blue: 1, alpha: 0).cgColor,
        ] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(rim, start: CGPoint(x: center.x - radius, y: center.y + radius),
                               end: CGPoint(x: center.x + radius * 0.2, y: center.y - radius * 0.2), options: [])
        ctx.restoreGState()
        // Re-fill the inside of the next ring happens on the next iteration; keep a crisp edge.
        NSColor.white.withAlphaComponent(0.20).setStroke(); disc.lineWidth = 3; disc.stroke()
        if i == 0 { mouth = disc }
        lastCenter = center; lastRadius = radius
    }
    // Light at the end of the burrow.
    let glow = CGGradient(colorsSpace: cs, colors: [
        NSColor.white.cgColor, NSColor(red: 0.70, green: 0.97, blue: 1, alpha: 0.95).cgColor,
        NSColor(red: 0.30, green: 0.85, blue: 1, alpha: 0).cgColor,
    ] as CFArray, locations: [0, 0.3, 1])!
    ctx.saveGState()
    mouth.addClip()   // keep the light inside the burrow
    ctx.drawRadialGradient(glow, startCenter: lastCenter, startRadius: 0, endCenter: lastCenter,
                           endRadius: lastRadius * 4.2, options: [])
    ctx.restoreGState()

    // Top gloss.
    let gloss = CGGradient(colorsSpace: cs, colors: [
        NSColor.white.withAlphaComponent(0.22).cgColor, NSColor.white.withAlphaComponent(0).cgColor,
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gloss, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 600), options: [])
    ctx.restoreGState()

    // Hairline edge.
    NSColor.white.withAlphaComponent(0.18).setStroke()
    tilePath.lineWidth = 2; tilePath.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let fm = FileManager.default
let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : fm.currentDirectoryPath)
let iconset = root.appendingPathComponent("Resources/AppIcon.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let data = render(px).representation(using: .png, properties: [:])!
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try data.write(to: iconset.appendingPathComponent(name))
    }
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try p.run(); p.waitUntilExit()
try? fm.removeItem(at: iconset)
try render(1024).representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent("Resources/icon-preview.png"))
print("Wrote Resources/AppIcon.icns")
