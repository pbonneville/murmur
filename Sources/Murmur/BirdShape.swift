import CoreGraphics

/// Murmur's bird: an original silhouette of a starling in flight, facing
/// right, with one wing raised. Used for the app icon (rendered by
/// scripts/make-icon.swift) and the menu bar icon, so the two match.
enum BirdShape {
    /// The bird fitted in `rect` (y up), keeping its proportions.
    static func path(in rect: CGRect) -> CGPath {
        let s = min(rect.width, rect.height)
        let ox = rect.midX - s / 2, oy = rect.midY - s / 2
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }

        let path = CGMutablePath()
        // Body: beak, head, back, tail, belly.
        path.move(to: p(0.97, 0.47))                                   // beak tip
        path.addLine(to: p(0.84, 0.53))                                // top of beak
        path.addCurve(to: p(0.70, 0.52), control1: p(0.81, 0.60), control2: p(0.73, 0.60)) // crown
        path.addCurve(to: p(0.40, 0.44), control1: p(0.62, 0.47), control2: p(0.50, 0.46)) // back
        path.addLine(to: p(0.10, 0.50))                                // tail, upper tip
        path.addLine(to: p(0.22, 0.40))                                // tail notch
        path.addLine(to: p(0.08, 0.33))                                // tail, lower tip
        path.addCurve(to: p(0.56, 0.32), control1: p(0.28, 0.30), control2: p(0.42, 0.27)) // belly
        path.addCurve(to: p(0.84, 0.45), control1: p(0.70, 0.36), control2: p(0.78, 0.40)) // breast to chin
        path.closeSubpath()

        // Raised wing: sweeps up and back from the shoulder, swept tip.
        path.move(to: p(0.66, 0.47))
        path.addCurve(to: p(0.30, 0.90), control1: p(0.58, 0.66), control2: p(0.44, 0.82)) // leading edge
        path.addCurve(to: p(0.38, 0.62), control1: p(0.36, 0.80), control2: p(0.36, 0.70)) // tip back down
        path.addCurve(to: p(0.46, 0.44), control1: p(0.40, 0.54), control2: p(0.42, 0.48)) // trailing edge
        path.closeSubpath()
        return path
    }
}
