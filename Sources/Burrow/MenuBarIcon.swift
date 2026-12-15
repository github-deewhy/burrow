import AppKit

/// Menu-bar glyph: a burrow seen in perspective — eccentric rings receding toward a light.
///   idle       open burrow: two rings, no light
///   connecting rings stream inward continuously (phase 0…1 loops seamlessly)
///   connected  rings plus a solid light at the end
///   error      outer ring with an exclamation mark
/// Drawn as template images, so macOS tints them for light/dark menu bars.
enum MenuBarIcon {
    enum Kind: Equatable {
        case idle
        case connected
        case error
        case flow(Double)
    }

    // Perspective: depth s in 0…1 moves the ring centre toward the lower-right and shrinks it.
    private static let origin = CGPoint(x: 8.2, y: 9.7)
    private static let vanish = CGPoint(x: 1.7, y: -1.9)
    private static let outerRadius: CGFloat = 7.1
    private static let shrink: CGFloat = 0.2

    private static func ring(_ s: CGFloat) -> (center: CGPoint, radius: CGFloat) {
        (CGPoint(x: origin.x + vanish.x * s, y: origin.y + vanish.y * s),
         outerRadius * pow(shrink, s))
    }

    private static func stroke(_ s: CGFloat, width: CGFloat, alpha: CGFloat = 1) {
        let r = ring(s)
        let p = NSBezierPath(ovalIn: NSRect(x: r.center.x - r.radius, y: r.center.y - r.radius,
                                            width: r.radius * 2, height: r.radius * 2))
        p.lineWidth = width
        NSColor.black.withAlphaComponent(alpha).setStroke()
        p.stroke()
    }

    private static func light(_ s: CGFloat, radius: CGFloat, alpha: CGFloat = 1) {
        let c = ring(s).center
        NSColor.black.withAlphaComponent(alpha).setFill()
        NSBezierPath(ovalIn: NSRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)).fill()
    }

    static func image(_ kind: Kind) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            switch kind {
            case .idle:
                stroke(0, width: 1.5)
                stroke(0.55, width: 1.3, alpha: 0.9)
            case .connected:
                stroke(0, width: 1.5)
                light(0.6, radius: 2.7)
            case .error:
                stroke(0, width: 1.5)
                let bar = NSBezierPath()
                bar.move(to: NSPoint(x: 8.2, y: 12.6)); bar.line(to: NSPoint(x: 8.2, y: 8.6))
                bar.lineWidth = 1.8; bar.lineCapStyle = .round
                NSColor.black.setStroke(); bar.stroke()
                NSColor.black.setFill()
                NSBezierPath(ovalIn: NSRect(x: 7.2, y: 5.2, width: 2, height: 2)).fill()
            case .flow(let phase):
                // Three rings in flight, each fading in at the mouth and out at the light.
                for k in 0..<3 {
                    var s = phase + CGFloat(k) / 3
                    s -= floor(s)
                    let fade = min(1, s * 4) * min(1, (1 - s) * 3)
                    stroke(s, width: 1.5 - 0.7 * s, alpha: fade)
                }
                light(0.98, radius: 1.3)
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}
