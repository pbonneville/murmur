// Draws Murmur's app icon: the app's own orb, caught while Claude talks, in
// white on a red gradient. Run by scripts/make-icon.sh.
import AppKit
import SwiftUI
import simd

/// The app's default settings, with any from a JSON file (key: value) on top.
let tuning: FlockTuning = {
    guard CommandLine.arguments.count > 3 else { return FlockTuning() }
    let decode = { (data: Data) in try! JSONSerialization.jsonObject(with: data) as! [String: Any] }
    let own = decode(try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3])))
    let all = decode(try! JSONEncoder().encode(FlockTuning())).merging(own) { _, new in new }
    return try! JSONDecoder().decode(FlockTuning.self, from: JSONSerialization.data(withJSONObject: all))
}()

/// The orb partway through a sentence, from the app's own simulation.
func orb(count: Int, at end: Double) -> [SIMD3<Float>] {
    var t = tuning
    t.count = count
    let sim = FlockSimulation()
    var now = 0.0
    var snap = sim.step(now: now, level: 0, tuning: t)
    while now < end {
        now += 1.0 / 60
        // Syllables, about four a second, some louder than others.
        let syllable = pow(max(sin(now * 2 * .pi * 2.1), 0), 2) * (0.7 + 0.3 * sin(now * 3.7))
        snap = sim.step(now: now, level: Float(0.55 + 0.4 * syllable), tuning: t, beat: Float(syllable))
    }
    return snap.positions
}

func icon(pixels: Int, at time: Double) -> CGImage {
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

    // Like the app's drawing, but bolder, to read at Dock size: few, large
    // dots, only the front of the orb, and little fading.
    let count = 300, dot: CGFloat = 0.06
    let camera: Float = 3.2
    let dots = orb(count: count, at: time).sorted { $0.z < $1.z }
    let flat = dots.map { p in SIMD2(p.x, p.y) * (camera / (camera - p.z)) }
    let lo = flat.reduce(flat[0]) { simd_min($0, $1) }, hi = flat.reduce(flat[0]) { simd_max($0, $1) }
    let mid = (lo + hi) / 2, reach = simd_reduce_max(hi - lo) / 2
    let near = dots.last?.z ?? 1, far = dots.first?.z ?? 0
    let scale = plate.width * 0.40 / CGFloat(reach)
    func at(_ q: SIMD2<Float>) -> CGPoint { CGPoint(x: s / 2 + CGFloat(q.x - mid.x) * scale, y: s / 2 + CGFloat(q.y - mid.y) * scale) }
    for (p, q) in zip(dots, flat) {
        let depth = CGFloat((p.z - far) / max(near - far, 0.001))
        guard depth > 0.42 else { continue }
        let front = (depth - 0.42) / 0.58
        let r = plate.width * dot * (0.4 + 0.6 * front) * 0.5, c = at(q)
        ctx.setFillColor(color(1, 1, 1, min(0.75 + 0.6 * front, 1)))
        ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }
    return ctx.makeImage()!
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let time = CommandLine.arguments.count > 2 ? Double(CommandLine.arguments[2])! : 4.5
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let png = NSBitmapImageRep(cgImage: icon(pixels: points * scale, at: time)).representation(using: .png, properties: [:])!
        try png.write(to: folder.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}
