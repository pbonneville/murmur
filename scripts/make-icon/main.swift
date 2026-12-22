// Draws Murmur's app icon: its orb mark (Sources/Murmur/OrbMark.swift, also
// the menu bar icon) in white on a red gradient. Run by scripts/make-icon.sh.
import AppKit
import SwiftUI

func icon(pixels: Int) -> CGImage {
    let s = CGFloat(pixels)
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }
    // Apple's icon grid: an 824 point rounded square on a 1024 point canvas.
    let plate = CGRect(x: 0, y: 0, width: s, height: s).insetBy(dx: s * 100 / 1024, dy: s * 100 / 1024)
    let shape = RoundedRectangle(cornerRadius: plate.width * 0.225, style: .continuous).path(in: plate).cgPath
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.01), blur: s * 0.022, color: color(0, 0, 0, 0.35))
    ctx.addPath(shape)
    ctx.setFillColor(color(0.8, 0.05, 0.08))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(shape)
    ctx.clip()
    let red = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                         colors: [color(0.95, 0.13, 0.12), color(0.76, 0.02, 0.08), color(0.36, 0.0, 0.05)] as CFArray,
                         locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(red, start: CGPoint(x: s / 2, y: plate.maxY), end: CGPoint(x: s / 2, y: plate.minY), options: [])

    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSColor.white.setStroke()
    OrbMark.draw(center: NSPoint(x: s / 2, y: s / 2), size: plate.width * 0.86)
    return ctx.makeImage()!
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let png = NSBitmapImageRep(cgImage: icon(pixels: points * scale)).representation(using: .png, properties: [:])!
        try png.write(to: folder.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}
