import QuartzCore
import SwiftUI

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
            let snapshot = simulation.step(now: now, level: meter.level(at: now), tuning: tuning)
            Canvas { context, size in
                Self.draw(snapshot, tuning: tuning, in: &context, size: size)
            }
        }
    }

    private static func draw(_ s: FlockSimulation.Snapshot, tuning t: FlockTuning, in context: inout GraphicsContext, size: CGSize) {
        let side = min(size.width, size.height)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        // World radius 1 maps to 42% of the shorter side at depth 0.
        let scale = CGFloat(side) * 0.42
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
        // cheaper than one fill per particle. Brightness steps between bands,
        // so use enough bands that a dot crossing from one to the next
        // changes by under 3% (with 4 bands the 16% jump read as a flash).
        let bands = 24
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
