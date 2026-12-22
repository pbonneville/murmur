import CoreGraphics
import Foundation

/// The backdrop's outline while the flock is out: the circle with a few soft,
/// random bulges, like paint that has relaxed on a table. It only ever
/// spreads outward, so the dots never leave it.
struct PuddleShape {
    /// How strong 2, 3, 5 and 6 bulges around the rim are, and where they
    /// sit. 5 and 6 drift in and out of step, so some lobes are deep and some
    /// shallow. Any more bulges would make tight kinks, like melted wax.
    var waves = SIMD4<Float>.zero
    var phases = SIMD4<Float>.zero
    /// Added all around, so the lowest dip just touches the circle.
    var lift: Float = 0
    /// How far the biggest bulge reaches past the circle, as a part of its radius.
    var reach: Float = 0

    static let circle = PuddleShape()
    private static let counts = SIMD4<Float>(2, 3, 5, 6)

    /// Random strengths and places for the bulges, new every time.
    static func random() -> PuddleShape {
        var s = PuddleShape()
        s.waves = SIMD4(.random(in: 0.5...1), .random(in: 0.5...1), .random(in: 0.6...1), .random(in: 0.5...1))
        for i in 0..<4 { s.phases[i] = .random(in: 0...(2 * .pi)) }
        return s
    }

    /// The same puddle, a soft oval at low `randomness` and more irregular as
    /// it goes up, with its biggest bulge reaching 1 radius (to be scaled).
    func shaped(randomness k: Float) -> PuddleShape {
        var s = self
        s.waves *= SIMD4(1, 1.1 * k, 0.95 * k, 0.75 * k)
        var low = Float.infinity, high = -Float.infinity
        for step in 0..<180 {
            let bulge = s.bulge(at: Float(step) / 180 * 2 * .pi)
            low = min(low, bulge)
            high = max(high, bulge)
        }
        s.waves /= high - low
        s.lift = -low / (high - low)
        s.reach = 1
        return s
    }

    func scaled(by k: Float) -> PuddleShape {
        PuddleShape(waves: waves * k, phases: phases, lift: lift * k, reach: reach * k)
    }

    /// The radius and shape that fit in `half` the view, so the window never
    /// cuts the puddle off square.
    func fitted(radius: Float, half: Float) -> (radius: Float, shape: PuddleShape) {
        let r = min(radius, half)
        guard r > 0, reach > 0 else { return (r, .circle) }
        return (r, scaled(by: min(1, max(half / r - 1, 0) / reach)))
    }

    func path(center: CGPoint, radius: CGFloat) -> CGPath {
        guard reach > 0.0005 else {
            return CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2), transform: nil)
        }
        let path = CGMutablePath()
        path.addLines(between: (0..<180).map { step in
            let angle = Float(step) / 180 * 2 * .pi
            let r = radius * CGFloat(1 + lift + bulge(at: angle))
            // y up, like the liquid's shader.
            return CGPoint(x: center.x + r * CGFloat(cos(angle)), y: center.y - r * CGFloat(sin(angle)))
        })
        path.closeSubpath()
        return path
    }

    private func bulge(at angle: Float) -> Float {
        var sum: Float = 0
        for i in 0..<4 { sum += waves[i] * cos(Self.counts[i] * angle + phases[i]) }
        return sum
    }
}

/// Lets the backdrop flow out into a puddle once Claude has gone quiet, a
/// different one each time, and draws it back into a circle for the orb.
struct PuddleFlow {
    private var shape = PuddleShape.random()
    /// How fast each set of bulges drifts around the rim, in radians a second
    /// at full motion. Different speeds and ways, so the blob morphs and never
    /// just spins.
    private var drift = Self.randomDrift()
    /// Where the bulges are in swelling and shrinking.
    private var breath: Float = 0
    /// 0 to 1 over `duration` seconds since the orb let go.
    private var progress: Float = 0
    private static let duration: Float = 8
    /// How far the biggest bulge reaches past the circle: mostly the same, a
    /// bit more at high randomness so there's room for curves between lobes.
    private static func spread(_ randomness: Float) -> Float { 0.12 + 0.14 * randomness }

    mutating func step(gather: Float, randomness: Float, motion: Float, dt: Float) -> PuddleShape {
        if gather > 0.9 {
            if progress > 0 {
                shape = .random()
                drift = Self.randomDrift()
            }
            progress = 0
            return .circle
        }
        progress = min(progress + dt / Self.duration, 1)
        guard randomness > 0 else { return .circle }
        // Moved along step by step, so changing the motion never jumps.
        shape.phases += drift * motion * dt
        breath += motion * dt
        var now = shape
        for i in 0..<4 { now.waves[i] *= 1 + 0.45 * sin(breath * (0.31 + 0.11 * Float(i)) + Float(i) * 1.7) }
        // Like poured paint: it runs out, then slower and slower to a stop.
        let run = 1 - pow(1 - progress, 3)
        let free = 1 - gather
        // The lowest settings fade in, so there's no jump up from the circle.
        let reach = Self.spread(randomness) * min(randomness / 0.15, 1)
        return now.shaped(randomness: randomness).scaled(by: reach * run * free * free * (3 - 2 * free))
    }

    private static func randomDrift() -> SIMD4<Float> {
        var d = SIMD4<Float>.zero
        for i in 0..<4 { d[i] = .random(in: 0.3...0.6) * (Bool.random() ? 1 : -1) }
        return d
    }
}
