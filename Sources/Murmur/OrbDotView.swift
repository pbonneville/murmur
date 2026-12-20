import QuartzCore
import SwiftUI

/// Step 2 visual: one glowing dot that grows and brightens with the voice.
/// Reads `LevelMeter.level()` every frame; step 3 replaces this with the
/// particle flock, which reads the same signal.
struct OrbDotView: View {
    struct Tuning {
        /// Core radius as a fraction of the view's shorter side.
        var quietRadius: CGFloat = 0.07
        var loudRadius: CGFloat = 0.30
        /// Glow extends this many core radii out.
        var glowReach: CGFloat = 2.8
        var quietGlow: Double = 0.25
        var loudGlow: Double = 0.85
        /// Gentle "breathing" so the dot looks alive when it's silent.
        var breathAmount: CGFloat = 0.06
        var breathPeriod: Double = 4.0
        /// Warm coral.
        var color = Color(red: 0.85, green: 0.47, blue: 0.34)
    }

    let meter: LevelMeter
    var tuning = Tuning()

    var body: some View {
        // Read the level per timeline tick and hand it to the Canvas as a
        // value. If the Canvas closure reads it itself, SwiftUI sees no
        // changed input and never redraws.
        TimelineView(.animation) { timeline in
            let now = CACurrentMediaTime()
            let level = CGFloat(meter.level(at: now))
            let frame = timeline.date
            Canvas { context, size in
                _ = frame
                draw(in: &context, size: size, level: level, time: now)
            }
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, level: CGFloat, time: Double) {
        let t = tuning
        let side = min(size.width, size.height)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let breath = 1 + t.breathAmount * CGFloat(sin(time * 2 * .pi / t.breathPeriod)) * (1 - level)
        let radius = side * (t.quietRadius + (t.loudRadius - t.quietRadius) * level) * breath
        let glow = t.quietGlow + (t.loudGlow - t.quietGlow) * Double(level)

        func circle(_ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        }

        // Outer glow: soft falloff well past the core.
        let reach = radius * t.glowReach
        context.fill(circle(reach), with: .radialGradient(
            Gradient(colors: [t.color.opacity(glow), t.color.opacity(glow * 0.35), .clear]),
            center: center, startRadius: radius * 0.5, endRadius: reach))

        // Core: hot white center fading into the color.
        context.fill(circle(radius), with: .radialGradient(
            Gradient(stops: [
                .init(color: .white.opacity(0.75 + 0.25 * Double(level)), location: 0),
                .init(color: t.color, location: 0.55),
                .init(color: t.color.opacity(0), location: 1),
            ]),
            center: center, startRadius: 0, endRadius: radius))
    }
}
