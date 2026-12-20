import QuartzCore
import SwiftUI
import AppKit

/// Step 3 visual: the particle flock. Murmurates when it's quiet, gathers
/// into a glowing orb while Claude talks.
struct FlockView: View {
    let meter: LevelMeter
    let settings: FlockSettings
    @State private var simulation = FlockSimulation()

    var body: some View {
        TimelineView(.animation) { _ in
            // Step the simulation once per frame and hand the result to the
            // Canvas as a value, so SwiftUI sees new input and redraws.
            let now = CACurrentMediaTime()
            let tuning = settings.tuning
            let guides = settings.showSizeGuides
            let snapshot = simulation.step(now: now, level: meter.level(at: now), tuning: tuning)
            Canvas { context, size in
                Self.draw(snapshot, tuning: tuning, in: &context, size: size)
                if guides { Self.drawSizeGuides(tuning: tuning, in: &context, size: size) }
            }
        }
    }

    private static func draw(_ s: FlockSimulation.Snapshot, tuning t: FlockTuning, in context: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        // Sizes are relative to the screen, not the window, so the flock and
        // orb look the same in any window and in a full-screen overlay.
        // World radius 1 maps to 15.5% of the screen's height at depth 0
        // (this matched the old window-based size on Paul's display).
        let scale = ScreenSize.pointsPerUnit
        let cameraZ: Float = 3.2
        let color = Color(red: Double(t.colorRed), green: Double(t.colorGreen), blue: Double(t.colorBlue))
        let level = CGFloat(s.level)
        let gather = CGFloat(s.gather)

        context.blendMode = .plusLighter

        // Glow behind the orb while talking.
        let glowAmount = Double(t.glow) * Double(gather) * (0.35 + 0.65 * Double(level))
        if glowAmount > 0.01 {
            let r = scale * CGFloat(t.orbRadius) * 2.6
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                with: .radialGradient(
                    Gradient(colors: [color.opacity(glowAmount), color.opacity(glowAmount * 0.3), .clear]),
                    center: center, startRadius: 0, endRadius: r))
        }

        // Particles, batched into depth bands: one Path per band is far
        // cheaper than one fill per particle.
        let bands = 4
        var paths = Array(repeating: Path(), count: bands)
        let baseSize = CGFloat(t.particleSize) * (1 + CGFloat(t.loudSizeBoost) * level * gather)
        for p in s.positions {
            let depth = cameraZ - p.z
            guard depth > 0.1 else { continue }
            let perspective = CGFloat(cameraZ / depth)
            let x = center.x + CGFloat(p.x) * scale * perspective
            let y = center.y - CGFloat(p.y) * scale * perspective
            let r = baseSize * perspective * 0.5
            let nearness = min(max((p.z + 1.2) / 2.4, 0), 0.999)
            let band = Int(nearness * Float(bands))
            paths[band].addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        let brightness = Double(t.quietBrightness + (t.loudBrightness - t.quietBrightness) * s.level)
        for band in 0..<bands {
            let near = (Double(band) + 0.5) / Double(bands)
            context.fill(paths[band], with: .color(color.opacity(brightness * (0.35 + 0.65 * near))))
        }
    }
}

/// Converts simulation sizes to on-screen sizes. One world unit is 15.5% of
/// the screen's height at depth 0 (sizes are relative to the screen, not the
/// window, so they match a full-screen overlay).
enum ScreenSize {
    static let cameraZ: CGFloat = 3.2
    @MainActor static var screenHeight: CGFloat { NSScreen.main?.frame.height ?? 1000 }
    @MainActor static var pointsPerUnit: CGFloat { screenHeight * 0.155 }

    /// On-screen diameter, in points, of a sphere of this world radius around
    /// the center, as seen through the perspective camera (its silhouette).
    @MainActor static func diameter(radius: Float) -> CGFloat {
        let r = min(CGFloat(radius), cameraZ * 0.95)
        return 2 * pointsPerUnit * r * cameraZ / (cameraZ * cameraZ - r * r).squareRoot()
    }

    @MainActor static func describe(radius: Float) -> String {
        let d = diameter(radius: radius)
        return "\(Int(d.rounded())) pt · \(Int((d / screenHeight * 100).rounded()))% of screen height"
    }
}

extension FlockView {
    /// Dashed outlines of the orb's size and the flock's roam area, labeled
    /// with their diameters on screen.
    @MainActor
    static func drawSizeGuides(tuning t: FlockTuning, in context: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let guides: [(String, Float, Color)] = [
            ("Flock (roam area)", t.roamRadius, .white.opacity(0.45)),
            ("Orb", t.orbRadius, Color(red: t.colorRed.cg, green: t.colorGreen.cg, blue: t.colorBlue.cg).opacity(0.9)),
        ]
        for (name, radius, color) in guides {
            let r = ScreenSize.diameter(radius: radius) / 2
            let circle = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            context.stroke(circle, with: .color(color), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            drawCurved("\(name): \(ScreenSize.describe(radius: radius))".uppercased(),
                       around: center, radius: r + 4, color: color, in: &context)
        }
    }
}

extension FlockView {
    /// Draws text glyph by glyph along the top of a circle, centered at the
    /// top and reading left to right, each glyph turned to follow the arc.
    @MainActor
    static func drawCurved(_ string: String, around center: CGPoint, radius: CGFloat,
                           color: Color, in context: inout GraphicsContext) {
        guard radius > 1 else { return }
        let glyphs = string.map { ch in
            context.resolve(Text(String(ch)).font(.system(size: 10, weight: .semibold)).foregroundStyle(color))
        }
        let widths = glyphs.map { $0.measure(in: CGSize(width: 100, height: 100)).width + 0.6 }
        let total = widths.reduce(0, +)
        // Arc angle per point of text at this radius; cap the text to most of
        // the circle so a small ring doesn't wrap onto itself.
        let span = min(total / radius, .pi * 1.8)
        let squeeze = span / max(total / radius, 0.0001)
        var angle = -CGFloat.pi / 2 - span / 2
        for (glyph, width) in zip(glyphs, widths) {
            let step = width / radius * squeeze
            let mid = angle + step / 2
            var c = context
            c.translateBy(x: center.x + radius * cos(mid), y: center.y + radius * sin(mid))
            c.rotate(by: .radians(Double(mid + .pi / 2)))
            c.draw(glyph, at: .zero, anchor: .bottom)
            angle += step
        }
    }
}

private extension Float {
    var cg: Double { Double(self) }
}
