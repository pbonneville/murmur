import AppKit
import Metal
import QuartzCore
import SwiftUI
import os

/// The backdrop as shiny liquid: the same centered disc in the same color,
/// flat in the middle with a rounded, glossy lip, drawn on the graphics chip.
struct LiquidDisc: NSViewRepresentable {
    let look: LiquidLook
    let shape: PuddleShape

    func makeNSView(context: Context) -> LiquidView { LiquidView() }
    func updateNSView(_ view: LiquidView, context: Context) { view.show(look, shape: shape) }
}

/// One frame's worth of the liquid. Matches `Look` in the shader below.
struct LiquidLook {
    var size = SIMD2<Float>(1, 1)
    var center = SIMD2<Float>(0, 0)
    /// Red, green, blue and opacity.
    var color: SIMD4<Float>
    /// Points when it's made, pixels when it's drawn.
    var radius: Float
    var time: Float
    /// How shiny, 0 (the flat color) to 1.
    var shine: Float
    /// Claude's loudness, which swells the lip a little.
    var level: Float
    /// The outline: see `PuddleShape`.
    var waves = SIMD4<Float>.zero
    var phases = SIMD4<Float>.zero
    var lift: Float = 0
    /// How thick the puddle looks, times normal: 0 is a thin film.
    var thickness: Float = 1
}

final class LiquidView: NSView {
    private let metal = CAMetalLayer()
    private lazy var painter = LiquidPainter(metal)

    override init(frame: NSRect) {
        super.init(frame: frame)
        metal.device = LiquidRenderer.shared?.device
        metal.pixelFormat = LiquidRenderer.pixelFormat
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.isOpaque = false
        layer = metal
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    // The mouse goes to the flock's own drag area.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ look: LiquidLook, shape: PuddleShape) {
        let scale = window?.backingScaleFactor ?? 2
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        guard LiquidRenderer.shared != nil, window != nil, size.width >= 1, size.height >= 1 else { return }
        metal.contentsScale = scale
        // No bigger than the view, so the window never cuts it off square.
        var pixels = look
        let fit = shape.fitted(radius: look.radius * Float(scale), half: Float(min(size.width, size.height)) / 2)
        pixels.radius = fit.radius
        (pixels.waves, pixels.phases, pixels.lift) = (fit.shape.waves, fit.shape.phases, fit.shape.lift)
        painter.paint(pixels, size: size)
    }
}

/// Paints the liquid away from the main thread: getting the next frame to
/// draw into can wait on the screen, which would hold up the whole app. If
/// frames come in faster than they're painted, only the newest is kept.
private final class LiquidPainter: @unchecked Sendable {
    private struct Work { var painting = false; var next: (look: LiquidLook, size: CGSize)? }
    private let metal: CAMetalLayer
    private let queue = DispatchQueue(label: "murmur.liquid", qos: .userInteractive)
    private let work = OSAllocatedUnfairLock(initialState: Work())

    init(_ metal: CAMetalLayer) { self.metal = metal }

    func paint(_ look: LiquidLook, size: CGSize) {
        let start = work.withLock { w in
            w.next = (look, size)
            defer { w.painting = true }
            return !w.painting
        }
        if start { queue.async { self.run() } }
    }

    private func run() {
        while let (look, size) = work.withLock({ w in
            defer { w.next = nil }
            if w.next == nil { w.painting = false }
            return w.next
        }) {
            autoreleasepool {
                if metal.drawableSize != size { metal.drawableSize = size }
                guard let drawable = metal.nextDrawable(),
                      let buffer = LiquidRenderer.shared?.draw(look, into: drawable.texture) else { return }
                buffer.present(drawable)
                buffer.commit()
            }
        }
    }
}

/// Draws the liquid. nil where there's no Metal; the backdrop then stays flat.
final class LiquidRenderer: @unchecked Sendable {
    static let shared = LiquidRenderer()
    static let pixelFormat = MTLPixelFormat.bgra8Unorm

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    private init?() {
        // Compiled as Murmur runs: a .metal file would need Xcode's separate
        // Metal toolchain download to build.
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.shader, options: nil) else { return nil }
        let setup = MTLRenderPipelineDescriptor()
        setup.vertexFunction = library.makeFunction(name: "corner")
        setup.fragmentFunction = library.makeFunction(name: "liquid")
        setup.colorAttachments[0].pixelFormat = Self.pixelFormat
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: setup) else { return nil }
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
    }

    /// One frame, ready to commit.
    func draw(_ look: LiquidLook, into texture: MTLTexture) -> MTLCommandBuffer? {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var look = look
        look.size = SIMD2(Float(texture.width), Float(texture.height))
        look.center = look.size / 2
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&look, length: MemoryLayout<LiquidLook>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        return buffer
    }

    private static let shader = """
        #include <metal_stdlib>
        using namespace metal;

        struct Look { float2 size, center; float4 color; float radius, time, shine, level; float4 waves, phases; float lift, thickness; };

        vertex float4 corner(uint i [[vertex_id]]) {
            return float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1);
        }

        static float random(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }

        static float noise(float2 p) {
            float2 i = floor(p), f = fract(p);
            f = f * f * f * (f * (f * 6 - 15) + 10);
            return mix(mix(random(i), random(i + float2(1, 0)), f.x),
                       mix(random(i + float2(0, 1)), random(i + float2(1, 1)), f.x), f.y);
        }

        // Broad swells with a little finer ripple on them.
        static float swell(float2 p) { return noise(p) * 0.72 + noise(p * 2.1 + 7.3) * 0.28; }

        // What the lip mirrors: a long window light above, a dimmer one low
        // on the other side, and a little of the room all around.
        static float room(float3 r) {
            float up = dot(r, normalize(float3(-0.42, 0.72, 0.55)));
            float down = dot(r, normalize(float3(0.50, -0.68, 0.54)));
            return smoothstep(0.62, 0.96, up) + smoothstep(0.74, 0.97, down) * 0.45;
        }

        fragment float4 liquid(float4 at [[position]], constant Look &look [[buffer(0)]]) {
            float2 d = (at.xy - look.center) * float2(1, -1) / look.radius;
            // The rim's distance in this direction (a circle, or a puddle with
            // soft bulges), and how it turns, for which way the lip faces.
            float far = length(d);
            const float4 count = float4(2, 3, 5, 6);
            float4 turn = count * atan2(d.y, d.x) + look.phases;
            float rim = 1 + look.lift + dot(look.waves, cos(turn));
            float bend = -dot(look.waves * count, sin(turn));
            float r = far / rim;
            float inside = saturate((1 - r) * rim * look.radius + 0.5);
            if (inside <= 0) return 0;

            // Like paint poured on a table: flat and still in the middle,
            // rounding over in a shiny lip at the very edge. The lip's width
            // wanders around the rim and creeps, barely moving.
            float t = look.time * 0.035;
            float2 out = d / max(far, 0.001);
            float uneven = swell(out * 1.5 + float2(t, 4 - t * 0.7)) - 0.5;
            float width = 0.15 + 0.11 * uneven + 0.04 * look.level * swell(out * 2.6 + 9 + t * 4);
            // A thin film has a narrow lip that rounds over less steeply, but
            // never so narrow that the shine breaks up.
            width = clamp(width * look.thickness, 4 / look.radius, 0.6);
            float lip = saturate((r - (1 - width)) / width);
            float tilt = lip * lip * (3 - 2 * lip) * mix(0.9, 1.25, saturate(look.thickness));
            // The middle isn't perfectly level, just enough to look wet.
            float2 p = d * 0.8 + 3 + t;
            float e = 0.02, h = swell(p);
            float2 level = -float2(swell(p + float2(e, 0)) - h, swell(p + float2(0, e)) - h) / e * 0.05;
            float2 face = normalize(out - float2(-out.y, out.x) * bend / rim);
            float3 n = normalize(float3(face * sin(tilt) + level, cos(tilt)));
            float3 mirror = float3(2 * n.z * n.xy, 2 * n.z * n.z - 1);

            float light = dot(n, normalize(float3(-0.4, 0.6, 0.7))) - 0.70;
            float3 body = look.color.rgb * (1 + 0.55 * light);
            float dark = 1 - max3(look.color.r, look.color.g, look.color.b);
            float3 tint = mix(float3(1), look.color.rgb, 0.15 * (1 - dark));
            // Only the lip shines, and a faint line all the way around it.
            float shine = room(mirror) * smoothstep(0.0, 0.35, lip) * 0.75 + pow(lip, 5.0) * 0.12;
            float3 wet = body + tint * shine;
            float3 color = mix(look.color.rgb, wet, look.shine);
            float alpha = look.color.a * inside;
            return float4(saturate(color) * alpha, alpha);
        }
        """
}
