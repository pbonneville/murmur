import AppKit
import Metal
import QuartzCore
import SwiftUI

/// The backdrop as shiny liquid: the same centered disc in the same color,
/// with a slowly flowing, glossy surface drawn on the graphics chip.
struct LiquidDisc: NSViewRepresentable {
    let look: LiquidLook

    func makeNSView(context: Context) -> LiquidView { LiquidView() }
    func updateNSView(_ view: LiquidView, context: Context) { view.show(look) }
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
    /// Claude's loudness, which makes the surface choppier.
    var level: Float
}

final class LiquidView: NSView {
    private let metal = CAMetalLayer()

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

    func show(_ look: LiquidLook) {
        let scale = window?.backingScaleFactor ?? 2
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        guard let renderer = LiquidRenderer.shared, window != nil, size.width >= 1, size.height >= 1 else { return }
        metal.contentsScale = scale
        if metal.drawableSize != size { metal.drawableSize = size }
        guard let drawable = metal.nextDrawable() else { return }
        // No bigger than the view, so the window never cuts it off square.
        var pixels = look
        pixels.radius = min(look.radius * Float(scale), Float(min(size.width, size.height)) / 2)
        renderer.draw(pixels, into: drawable.texture)?.present(drawable)
        renderer.commit()
    }
}

/// Draws the liquid. nil where there's no Metal; the backdrop then stays flat.
@MainActor
final class LiquidRenderer {
    static let shared = LiquidRenderer()
    static let pixelFormat = MTLPixelFormat.bgra8Unorm

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private var pending: MTLCommandBuffer?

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

    /// Queues one frame; `commit` sends it off.
    @discardableResult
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
        pending = buffer
        return buffer
    }

    @discardableResult
    func commit() -> MTLCommandBuffer? {
        defer { pending = nil }
        pending?.commit()
        return pending
    }

    private static let shader = """
        #include <metal_stdlib>
        using namespace metal;

        struct Look { float2 size, center; float4 color; float radius, time, shine, level; };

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

        // The surface's height: swells folded into each other, so they flow
        // and curl like a thick liquid instead of just sliding by.
        static float height(float2 p, float t) {
            float2 fold = float2(swell(p + float2(0.11, 0.07) * t), swell(p + float2(5.2, 1.3) - float2(0.06, 0.10) * t));
            return swell(p * 0.9 + 2.4 * fold + 0.05 * t);
        }

        // What the surface mirrors: a dark room with a long, thin window
        // light above and a smaller one low on the other side. Thin lights
        // catch only the folds and edges, which is what makes it look wet.
        static float room(float3 r) {
            float up = dot(r, normalize(float3(-0.38, 0.80, 0.46)));
            float down = dot(r, normalize(float3(0.60, -0.62, 0.50)));
            float window = smoothstep(0.80, 0.90, up) * (1 - smoothstep(0.955, 0.99, up) * 0.75);
            return window + smoothstep(0.92, 0.98, down) * 0.5 + smoothstep(0.1, 1.0, r.y) * 0.07;
        }

        fragment float4 liquid(float4 at [[position]], constant Look &look [[buffer(0)]]) {
            float2 d = (at.xy - look.center) * float2(1, -1) / look.radius;
            float r = length(d);
            float inside = saturate((1 - r) * look.radius + 0.5);
            if (inside <= 0) return 0;

            float2 p = d * 0.95 + 3;
            float e = 0.015, t = look.time;
            float h = height(p, t);
            float2 slope = float2(height(p + float2(e, 0), t) - h, height(p + float2(0, e), t) - h) / e;
            // Rounded over toward the rim, like a drop.
            float2 lean = -slope * (0.42 + 0.45 * look.level) + d * pow(r, 6.0) * 1.9;
            float3 n = normalize(float3(lean, 1));
            float3 mirror = float3(2 * n.z * n.xy, 2 * n.z * n.z - 1);

            float light = saturate(dot(n, normalize(float3(-0.4, 0.6, 0.7))));
            float3 body = look.color.rgb * (0.50 + 0.60 * light);
            // The rim catches light all the way around, most toward the lamp.
            float edge = pow(r, 14.0) * (0.35 + 0.65 * saturate(dot(d, normalize(float2(-0.4, 0.8))) * 0.6 + 0.5));
            float dark = 1 - max3(look.color.r, look.color.g, look.color.b);
            // Dark liquids shimmer faintly with color, like oil.
            float3 film = 0.5 + 0.5 * cos(6.2832 * (float3(0.0, 0.33, 0.67) + h * 1.6 + n.z * 1.4 + t * 0.02));
            float3 tint = mix(mix(float3(1), look.color.rgb, 0.15 * (1 - dark)), film, 0.38 * dark);
            float3 wet = body + tint * (room(mirror) * 0.85 + edge * 0.55) * (0.65 + 0.35 * dark);
            float3 color = mix(look.color.rgb, wet, look.shine);
            float alpha = look.color.a * inside;
            return float4(saturate(color) * alpha, alpha);
        }
        """
}
