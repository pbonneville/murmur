import QuartzCore
import SwiftUI
import AppKit

/// Step 3 visual: the particle flock. Murmurates when it's quiet, gathers
/// into a glowing orb while Claude talks.
struct FlockView: View {
    let meter: LevelMeter
    let settings: FlockSettings
    @State private var simulation = FlockSimulation()
    /// The setting a size-guide drag is changing (orbRadius or roamRadius).
    @State private var draggingKey: String?
    /// Opacity of the size guides, eased toward on or off each frame.
    @State private var guideFade = GuideFade()
    @State private var backdrop = Backdrop()
    @State private var breathClock = BreathClock()
    @State private var pointer = PointerLocator()
    /// Draw 60 times a second while Claude or the user talks, or the orb is
    /// up; 30 for the slow, quiet murmuration, which halves the work.
    @State private var lively = true

    /// A little under 1/60 and 1/30, so a frame that's a hair early isn't
    /// skipped. On a 120 Hz display this still means 60 and 30.
    private static let livelyInterval = 1.0 / 66, quietInterval = 1.0 / 33
    /// The liquid backdrop counts from here: small numbers keep it smooth.
    private static let opened = CACurrentMediaTime()

    var body: some View {
        TimelineView(.animation(minimumInterval: lively ? Self.livelyInterval : Self.quietInterval)) { _ in
            // Step the simulation once per frame and hand the result to the
            // Canvas as a value, so SwiftUI sees new input and redraws.
            let now = CACurrentMediaTime()
            let tuning = settings.tuning
            // What the flock looks like right now: the settings, plus the
            // temporary look for what Claude Code is doing.
            let shown = ClaudeActivity.shared.look(tuning, working: settings.stateLook(settings.workingLook),
                                                    waiting: settings.stateLook(settings.waitingLook), now: now)
            let guideAlpha = guideFade.step(now: now, visible: settings.guidesVisible)
            let steady = ClaudeActivity.shared.breathe(simulation.step(now: now, level: max(meter.level(at: now), TestSpeech.shared.meter.level(at: now)), tuning: shown,
                                           shape: settings.shapePoints,
                                           listen: MicListener.shared.meter.level(at: now),
                                           listenBeat: MicListener.shared.meter.beat(at: now),
                                           beat: max(meter.beat(at: now), TestSpeech.shared.meter.beat(at: now)),
                                           pointer: shown.mouseReaction > 0 ? pointer.position : nil))
            // The dots and the backdrop swell together, around the center.
            let breath = shown.breath(at: breathClock.step(now: now, perMinute: shown.breathingSpeed), gather: steady.gather)
            let snapshot = steady.scaled(by: breath)
            let backdropRadius = backdrop.radius(around: snapshot, tuning: shown, breath: CGFloat(breath), now: now)
            let wantsLively = snapshot.lively || settings.guidesVisible || guideAlpha > 0.001
            let blur = shown.backdropOpacity > 0.02 ? shown.backdropBlur : 0
            // macOS blurs behind anything drawn, however faint, so with the
            // blur on the orb's glow has to stop at the backdrop's edge.
            let edge = settings.murmurOnly && blur > 0 ? backdropRadius.map { CenteredDisc(radius: $0, shape: backdrop.shape) } : nil
            Canvas { context, size in
                Self.draw(snapshot, tuning: shown, glowEdge: edge?.path(in: CGRect(origin: .zero, size: size)), in: &context, size: size)
                if guideAlpha > 0.001 {
                    var c = context
                    c.opacity = guideAlpha
                    // Drawn normally (not added onto the dots' light) with a
                    // dark halo, so they stand out over the flock and the glass.
                    c.blendMode = .normal
                    c.addFilter(.shadow(color: .black.opacity(0.9), radius: 2))
                    Self.drawSizeGuides(tuning: tuning, in: &c, size: size)
                }
            }
            // Under the Canvas, not in it: the dots add up their light, which
            // would wash them out completely on a white backdrop.
            .background {
                if let backdropRadius {
                    if shown.backdropLiquid > 0.001, LiquidRenderer.shared != nil {
                        LiquidDisc(look: LiquidLook(
                            color: SIMD4(shown.backdropRed, shown.backdropGreen, shown.backdropBlue, shown.backdropOpacity),
                            radius: Float(backdropRadius), time: Float((now - Self.opened).truncatingRemainder(dividingBy: 36_000)),
                            shine: shown.backdropLiquid, level: snapshot.level * snapshot.gather,
                            thickness: shown.liquidThickness), shape: backdrop.shape)
                    } else {
                        CenteredDisc(radius: backdropRadius, shape: backdrop.shape).fill(Backdrop.color(shown)).allowsHitTesting(false)
                    }
                }
            }
            .onChange(of: wantsLively, initial: true) { _, wants in lively = wants }
            .onChange(of: blur, initial: true) { _, amount in settings.onBackdropBlurChange?(Double(amount)) }
        }
        .background { PointerAnchor(locator: pointer).allowsHitTesting(false) }
        // Dragging the flock moves the window. Only left-drags on the flock
        // itself land here: the rings and the buttons sit above and take
        // their own drags and clicks, so a ring drag never moves the window.
        .overlay {
            WindowDragArea(ringRadii: settings.guidesVisible
                ? [settings.tuning.orbRadius, settings.tuning.orbMaxRadius, settings.tuning.roamRadius]
                    .map { ScreenSize.diameter(radius: $0) / 2 }
                : [])
        }
        .overlay {
            // With the guides on, drag a ring (or its handle) to resize it.
            if settings.guidesVisible {
                GeometryReader { geo in
                    // Only the rings catch the mouse, so elsewhere a drag
                    // still moves the window.
                    Color.clear
                        .contentShape(GuideRings(diameters: [settings.tuning.orbRadius, settings.tuning.orbMaxRadius,
                                                             settings.tuning.roamRadius].map { ScreenSize.diameter(radius: $0) }))
                        .gesture(guideDrag(size: geo.size))
                }
            }
        }
    }

    private func guideDrag(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                func distance(_ p: CGPoint) -> CGFloat { hypot(p.x - center.x, p.y - center.y) }
                if draggingKey == nil {
                    // Pick the ring nearest where the drag started, if close.
                    let start = distance(drag.startLocation)
                    let rings = [("orbRadius", settings.tuning.orbRadius), ("orbMaxRadius", settings.tuning.orbMaxRadius),
                                 ("roamRadius", settings.tuning.roamRadius)]
                        .map { ($0.0, abs(ScreenSize.diameter(radius: $0.1) / 2 - start)) }
                        .sorted { $0.1 < $1.1 }
                    guard let nearest = rings.first, nearest.1 < 18 else { return }
                    draggingKey = nearest.0
                }
                guard let key = draggingKey else { return }
                let radius = ScreenSize.worldRadius(forDiameter: distance(drag.location) * 2)
                settings.set([key: Double(radius)])
            }
            .onEnded { _ in draggingKey = nil }
    }

    private static func draw(_ s: FlockSimulation.Snapshot, tuning t: FlockTuning, glowEdge: Path?, in context: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        // Sizes are relative to the screen, not the window, so the flock and
        // orb look the same in any window and in a full-screen overlay.
        // World radius 1 maps to 15.5% of the screen's height at depth 0
        // (this matched the old window-based size on Paul's display).
        let scale = ScreenSize.pointsPerUnit
        let cameraZ: Float = 3.2
        let color = Color(red: Double(t.colorRed), green: Double(t.colorGreen), blue: Double(t.colorBlue))
        let shades = Self.shades(of: t)
        let level = CGFloat(s.level)
        let gather = CGFloat(s.gather)

        context.blendMode = .plusLighter

        // Glow behind the orb while talking.
        let glowAmount = Double(t.glow) * Double(gather) * (0.35 + 0.65 * Double(level))
        if glowAmount > 0.01 {
            let r = scale * CGFloat(t.orbRadius) * 2.6
            var glow = context
            if let glowEdge { glow.clip(to: glowEdge) }
            glow.fill(
                Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                with: .radialGradient(
                    Gradient(colors: [color.opacity(glowAmount), color.opacity(glowAmount * 0.3), .clear]),
                    center: center, startRadius: 0, endRadius: r))
        }

        // Particles, batched into depth bands: one Path per band is far
        // cheaper than one fill per particle.
        // One Path per (depth band, shade, shimmer level): each dot keeps its
        // own shade, and the shimmer lifts it in a few steps.
        let bands = 8
        let shadeCount = shades.count
        let levels = s.glints.isEmpty ? 1 : 4
        var paths = Array(repeating: Path(), count: bands * shadeCount * levels)
        let baseSize = CGFloat(t.dotSize(gather: s.gather)) * (1 + CGFloat(t.loudSizeBoost) * level * gather)
        // Depth is measured across the flock's own front-to-back span this
        // frame, so the back of the flock is always the farthest band.
        var zMin = Float.greatestFiniteMagnitude, zMax = -Float.greatestFiniteMagnitude
        for p in s.positions { zMin = min(zMin, p.z); zMax = max(zMax, p.z) }
        let zSpan = max(zMax - zMin, 0.001)
        for (i, p) in s.positions.enumerated() {
            let depth = cameraZ - p.z
            guard depth > 0.1 else { continue }
            let perspective = CGFloat(cameraZ / depth)
            let x = center.x + CGFloat(p.x) * scale * perspective
            let y = center.y - CGFloat(p.y) * scale * perspective
            let r = baseSize * perspective * 0.5
            let nearness = min(max((p.z - zMin) / zSpan, 0), 0.999)
            let band = Int(nearness * Float(bands))
            let shade = shadeCount > 1 ? Int((UInt32(truncatingIfNeeded: i) &* 2_654_435_761) >> 16) % shadeCount : 0
            let lift = levels > 1 ? min(Int(s.glints[i] * Float(levels)), levels - 1) : 0
            paths[(band * shadeCount + shade) * levels + lift].addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        let brightness = Double(t.quietBrightness + (t.loudBrightness - t.quietBrightness) * s.level)
        let sparkle = NSColor(srgbRed: CGFloat(t.shimmerRed), green: CGFloat(t.shimmerGreen),
                              blue: CGFloat(t.shimmerBlue), alpha: 1)
        // White lifts a dot plenty at 40 percent; a real color needs a
        // stronger mix to show over the dot's own.
        let sparkleMix = 0.4 + 0.5 * sparkle.saturationComponent
        for band in 0..<bands {
            for shade in 0..<shadeCount {
                for lift in 0..<levels {
                    let k = Double(lift) / Double(max(levels - 1, 1)) * Double(t.shimmer)
                    let base = shades[shade]
                    let lit = k > 0 ? (base.blended(withFraction: min(sparkleMix * k, 1), of: sparkle) ?? base) : base
                    // Depth fade: the back of the flock is darkest and the
                    // dots brighten gradually toward the front, so several
                    // layers read as darker. At 1: about 4, 9, 19, 31, 45,
                    // 62, 80, 100 percent from back to front; 0 is flat.
                    let pos = Double(band) / Double(bands - 1)
                    let ramp = 0.04 + 0.96 * pow(pos, 1.5)
                    let depth = 1 - Double(t.depthFade) * (1 - ramp)
                    let alpha = min(brightness * depth * (1 + 0.6 * k), 1)
                    context.fill(paths[(band * shadeCount + shade) * levels + lift],
                                 with: .color(Color(nsColor: lit).opacity(alpha)))
                }
            }
        }
    }

    /// The picked color and a few nearby shades (hue, saturation, brightness
    /// nudged by Color variation). With no variation, just the picked color.
    private static func shades(of t: FlockTuning) -> [NSColor] {
        let base = NSColor(srgbRed: CGFloat(t.colorRed), green: CGFloat(t.colorGreen),
                           blue: CGFloat(t.colorBlue), alpha: 1)
        let amount = CGFloat(t.colorVariation)
        guard amount > 0.001 else { return [base] }
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        base.getHue(&h, saturation: &sat, brightness: &b, alpha: &a)
        // (hue shift, saturation shift, brightness shift) at full variation.
        let offsets: [(CGFloat, CGFloat, CGFloat)] = [
            (0, 0, 0), (0.05, -0.12, 0.10), (-0.05, 0.10, -0.12), (0.09, 0.05, -0.05),
            (-0.09, -0.08, 0.08), (0.02, 0.15, 0.12), (-0.03, -0.18, -0.08),
        ]
        return offsets.map { o in
            var hue = (h + o.0 * amount).truncatingRemainder(dividingBy: 1)
            if hue < 0 { hue += 1 }
            return NSColor(hue: hue, saturation: min(max(sat + o.1 * amount, 0), 1),
                           brightness: min(max(b + o.2 * amount, 0), 1), alpha: 1)
        }
    }
}

/// Where the breath is, 0...1. Counted up frame by frame, so changing the
/// speed never makes it jump.
final class BreathClock {
    private var phase = 0.0
    private var lastTime: Double?

    func step(now: Double, perMinute: Float) -> Double {
        let dt = min(max(now - (lastTime ?? now), 0), 0.25)
        lastTime = now
        phase = (phase + dt * Double(perMinute) / 60).truncatingRemainder(dividingBy: 1)
        return phase
    }
}

/// The see-through disc behind the dots, always at Murmur's center. While
/// it's a flock the disc keeps one fixed size that the flock moves around in;
/// as the dots gather into the orb it closes in and hugs the orb, growing and
/// shrinking with the voice.
final class Backdrop {
    private var fitted: Float?
    private var lastTime = 0.0
    private var flow = PuddleFlow()
    /// The outline for this frame, set by `radius`.
    private(set) var shape = PuddleShape.circle

    /// The flock's fixed radius in points: the flock guide plus its padding.
    /// A quiet flock stays inside the guide.
    @MainActor static func flockRadius(_ t: FlockTuning) -> CGFloat {
        ScreenSize.diameter(radius: t.roamRadius) / 2 + CGFloat(t.flockPadding)
    }

    static func color(_ t: FlockTuning) -> Color {
        Color(.sRGB, red: Double(t.backdropRed), green: Double(t.backdropGreen), blue: Double(t.backdropBlue),
              opacity: Double(t.backdropOpacity))
    }

    /// The disc's radius for this frame, or nil when hidden.
    @MainActor
    func radius(around s: FlockSimulation.Snapshot, tuning t: FlockTuning, breath: CGFloat, now: Double) -> CGFloat? {
        guard t.backdropOpacity > 0.001 else { return nil }
        let scale = Float(ScreenSize.pointsPerUnit), camera = Float(ScreenSize.cameraZ)
        let dt = Float(min(max(now - lastTime, 0), 0.25))
        lastTime = now
        shape = flow.step(gather: s.gather, randomness: t.puddleRandomness, motion: t.puddleMotion, dt: dt)

        // The farthest any dot lands from the center on screen, squared.
        var farthest: Float = 0
        for p in s.positions where camera - p.z > 0.1 {
            let k = scale * camera / (camera - p.z)
            farthest = max(farthest, (p.x * p.x + p.y * p.y) * k * k)
        }
        // The user's voice can swell the flock past its guide (1.22 times it,
        // measured), so with little padding the disc gives way to hold it.
        let flock = max(Self.flockRadius(t) * breath, CGFloat(farthest.squareRoot() + t.dotSize(gather: s.gather)))
        guard s.gather > 0.001 else { fitted = nil; return flock }
        // Eased so single dots don't make it twitch: quick to grow, a little
        // slower to shrink, but never so slow that a dot gets out.
        let wanted = farthest.squareRoot() + t.dotSize(gather: s.gather) + t.backdropPadding
        let old = fitted ?? wanted
        let eased = old + (wanted - old) * (1 - exp(-dt / (wanted > old ? 0.05 : 0.12)))
        let fit = max(eased, wanted - t.backdropPadding / 2)
        fitted = fit
        // From the flock's fixed size to the orb's, as the dots gather.
        let g = CGFloat(s.gather), blend = g * g * (3 - 2 * g)
        return flock + (CGFloat(fit) - flock) * blend
    }
}

/// A centered circle or puddle, no bigger than the view so the window never
/// cuts it off square.
private struct CenteredDisc: Shape {
    let radius: CGFloat
    let shape: PuddleShape

    func path(in rect: CGRect) -> Path {
        let fit = shape.fitted(radius: Float(radius), half: Float(min(rect.width, rect.height) / 2))
        return Path(fit.shape.path(center: CGPoint(x: rect.midX, y: rect.midY), radius: CGFloat(fit.radius)))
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

    /// Inverse of `diameter(radius:)`: the world radius whose silhouette is
    /// this many points across.
    @MainActor static func worldRadius(forDiameter d: CGFloat) -> CGFloat {
        let k = d / 2 / pointsPerUnit
        return k * cameraZ / (cameraZ * cameraZ + k * k).squareRoot()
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
            // Fixed colors, not the dot color, so the rings, handles and
            // labels stay readable whatever color the flock is.
            ("Flock (roam area)", t.roamRadius, .white.opacity(0.8)),
            ("Orb at rest", t.orbRadius, Color(red: 0.45, green: 0.85, blue: 1.0)),
            ("Orb max (loud)", max(t.orbMaxRadius, t.orbRadius), Color(red: 1.0, green: 0.82, blue: 0.35)),
        ]
        for (name, radius, color) in guides {
            let r = ScreenSize.diameter(radius: radius) / 2
            let circle = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            context.stroke(circle, with: .color(color), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            // Drag handle on the right of the ring.
            let handle = CGRect(x: center.x + r - 4, y: center.y - 4, width: 8, height: 8)
            context.fill(Path(ellipseIn: handle), with: .color(color))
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

/// Eases the size guides' opacity toward shown or hidden, so toggling them
/// (bottom bar, menu or MCP) fades them in and out instead of popping.
final class GuideFade {
    private var alpha: Double = 0
    private var lastTime: Double?
    private static let duration = 0.35

    func step(now: Double, visible: Bool) -> Double {
        let dt = min(max(now - (lastTime ?? now), 0), 0.1)
        lastTime = now
        let target: Double = visible ? 1 : 0
        let move = dt / Self.duration
        alpha = alpha < target ? min(alpha + move, target) : max(alpha - move, target)
        // Smooth in and out, not linear.
        return alpha * alpha * (3 - 2 * alpha)
    }
}

/// The areas near the size-guide rings that can be dragged.
private struct GuideRings: Shape {
    let diameters: [CGFloat]

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        for d in diameters {
            let circle = Path(ellipseIn: CGRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d))
            path.addPath(circle.strokedPath(StrokeStyle(lineWidth: 36)))
        }
        return path
    }
}

/// Moves the window when the flock is dragged. Takes left clicks only, so
/// a right-click still reaches the flock's context menu.
private struct WindowDragArea: NSViewRepresentable {
    /// The size-guide rings' radii while they show: clicks near a ring are
    /// left for the ring drag, as a second guard behind SwiftUI's own order.
    let ringRadii: [CGFloat]

    final class DragView: NSView {
        var ringRadii: [CGFloat] = []

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard NSApp.currentEvent?.type == .leftMouseDown,
                  let hit = super.hitTest(point) else { return nil }
            let local = convert(point, from: superview)
            let d = hypot(local.x - bounds.midX, local.y - bounds.midY)
            if ringRadii.contains(where: { abs($0 - d) < 18 }) { return nil }
            return hit
        }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override var mouseDownCanMoveWindow: Bool { false }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) { view.ringRadii = ringRadii }
}
