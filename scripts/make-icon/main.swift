// Renders Murmur's app icon from BirdShape into Resources/AppIcon.icns.
// Run from the repo root: scripts/make-icon.sh
import AppKit
import CoreGraphics

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func render(size: Int) -> Data {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = CGFloat(size)
    // macOS icon grid: an 824/1024 rounded square, centered.
    let inset = s * 100 / 1024
    let tile = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: tile.width * 0.225, cornerHeight: tile.width * 0.225, transform: nil)

    // Night sky: deep blue-black, a touch lighter at the top.
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let sky = CGGradient(colorsSpace: cs, colors: [
        CGColor(srgbRed: 0.10, green: 0.11, blue: 0.20, alpha: 1),
        CGColor(srgbRed: 0.02, green: 0.02, blue: 0.05, alpha: 1)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sky, start: CGPoint(x: tile.midX, y: tile.maxY), end: CGPoint(x: tile.midX, y: tile.minY), options: [])

    // A loose trail of flock dots behind the bird.
    var seed: UInt64 = 7
    func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }
    for i in 0..<70 {
        let t = CGFloat(i) / 69
        // A gentle S-curve from the lower left up to the bird's tail.
        let x = tile.minX + tile.width * (0.10 + 0.26 * t) + (rnd() - 0.5) * tile.width * 0.07 * (1.2 - t)
        let y = tile.minY + tile.height * (0.20 + 0.24 * t + 0.05 * sin(t * 6.3)) + (rnd() - 0.5) * tile.height * 0.08 * (1.2 - t)
        let r = tile.width * (0.004 + 0.007 * rnd())
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0.42, blue: 0.36, alpha: 0.15 + 0.65 * t))
        ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }

    // The bird, soft white with a faint warm glow.
    let birdRect = CGRect(x: tile.minX + tile.width * 0.26, y: tile.minY + tile.height * 0.20,
                          width: tile.width * 0.62, height: tile.height * 0.62)
    ctx.setShadow(offset: .zero, blur: s * 0.04, color: CGColor(srgbRed: 1, green: 0.45, blue: 0.40, alpha: 0.55))
    // A line drawing, like the menu bar icon.
    let white = CGColor(srgbRed: 0.97, green: 0.95, blue: 0.93, alpha: 1)
    ctx.addPath(BirdShape.outline(in: birdRect))
    ctx.setStrokeColor(white)
    ctx.setLineWidth(BirdShape.lineWidth(in: birdRect) * 0.85)
    ctx.setLineJoin(.round)
    ctx.strokePath()
    ctx.addPath(BirdShape.eye(in: birdRect))
    ctx.setFillColor(white)
    ctx.fillPath()
    ctx.restoreGState()

    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! render(size: base * scale).write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
    }
}
