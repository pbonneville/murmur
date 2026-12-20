import CoreGraphics

/// Murmur's bird: an original line drawing of a small bird in flight,
/// facing right, with a raised rounded wing, a forked tail and an eye.
/// Used for the app icon (rendered by scripts/make-icon.sh) and the menu
/// bar icon, so the two match.
enum BirdShape {
    /// The bird's outline fitted in `rect` (y up): one closed shape (body
    /// and wing merged), ready to stroke.
    static func outline(in rect: CGRect) -> CGPath {
        body(in: rect).union(wing(in: rect))
    }

    /// The eye, a small dot to fill.
    static func eye(in rect: CGRect) -> CGPath {
        let f = frame(rect)
        let r = 0.028 * f.s
        let c = f.p(0.735, 0.60)
        return CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil)
    }

    /// Stroke width that suits the bird drawn in `rect`.
    static func lineWidth(in rect: CGRect) -> CGFloat { min(rect.width, rect.height) * 0.065 }

    private struct Frame {
        let ox: CGFloat, oy: CGFloat, s: CGFloat
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
    }

    private static func frame(_ rect: CGRect) -> Frame {
        let s = min(rect.width, rect.height)
        return Frame(ox: rect.midX - s / 2, oy: rect.midY - s / 2, s: s)
    }

    private static func body(in rect: CGRect) -> CGPath {
        let f = frame(rect)
        let path = CGMutablePath()
        path.move(to: f.p(0.95, 0.58))                                                  // beak tip
        path.addCurve(to: f.p(0.82, 0.65), control1: f.p(0.90, 0.61), control2: f.p(0.86, 0.64))
        path.addCurve(to: f.p(0.60, 0.63), control1: f.p(0.79, 0.79), control2: f.p(0.61, 0.79)) // round head
        path.addCurve(to: f.p(0.42, 0.46), control1: f.p(0.58, 0.54), control2: f.p(0.50, 0.48)) // back
        path.addLine(to: f.p(0.13, 0.39))                                               // upper tail tip
        path.addLine(to: f.p(0.26, 0.30))                                               // tail fork
        path.addLine(to: f.p(0.16, 0.17))                                               // lower tail tip
        path.addCurve(to: f.p(0.66, 0.36), control1: f.p(0.38, 0.13), control2: f.p(0.57, 0.20)) // belly
        path.addCurve(to: f.p(0.83, 0.54), control1: f.p(0.74, 0.44), control2: f.p(0.78, 0.51)) // breast, chin
        path.closeSubpath()
        return path
    }

    private static func wing(in rect: CGRect) -> CGPath {
        let f = frame(rect)
        let path = CGMutablePath()
        path.move(to: f.p(0.60, 0.52))                                                  // shoulder, inside the body
        path.addCurve(to: f.p(0.40, 0.90), control1: f.p(0.62, 0.72), control2: f.p(0.50, 0.86))
        path.addCurve(to: f.p(0.29, 0.82), control1: f.p(0.34, 0.93), control2: f.p(0.28, 0.88)) // rounded tip
        path.addCurve(to: f.p(0.44, 0.40), control1: f.p(0.31, 0.66), control2: f.p(0.37, 0.50))
        path.closeSubpath()
        return path
    }
}
