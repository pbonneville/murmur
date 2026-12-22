import AppKit

/// Murmur's mark: an orb with wavy bands across it. The menu bar icon, the
/// window's murmur-only button and the app icon (scripts/make-icon.sh) all
/// draw it, so they always match.
enum OrbMark {
    /// Draws the mark in the current graphics context and color. `size` is
    /// the side of the square it's designed to fill, 18 points in the menu bar.
    static func draw(center: NSPoint, size: CGFloat) {
        let radius = size * 7.4 / 18
        let line = size * 1.3 / 18
        let tilt = -38.0 * .pi / 180

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let outline = NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius,
                                                  width: radius * 2, height: radius * 2))
        outline.lineWidth = line
        outline.stroke()
        outline.addClip()
        for side in [-0.55, 0, 0.55] {
            let band = NSBezierPath()
            band.lineWidth = line
            band.lineJoinStyle = .round
            for step in 0...80 {
                // From one pole of the ball (-1) to the other (1), bowed
                // around it, with a wave that flattens out at the poles.
                let along = -1 + 2 * Double(step) / 80
                let latitude = along * .pi / 2
                let wave = 0.12 * sin(along * 2 * .pi + side * 0.8) * cos(side) * cos(latitude * 0.8)
                let x = sin(side) * cos(latitude) + wave
                let y = sin(latitude)
                let point = NSPoint(x: center.x + radius * (x * cos(tilt) - y * sin(tilt)),
                                    y: center.y + radius * (x * sin(tilt) + y * cos(tilt)))
                if step == 0 { band.move(to: point) } else { band.line(to: point) }
            }
            band.stroke()
        }
    }

    /// For the menu bar: a template image, so macOS colors it for light and dark.
    static var menuBarImage: NSImage { template(side: 18) }

    /// For the window's murmur-only button, as big as the symbols beside it.
    static let buttonImage = template(side: 19)

    private static func template(side: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setStroke()
            draw(center: NSPoint(x: rect.midX, y: rect.midY), size: side)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Murmur"
        return image
    }
}
