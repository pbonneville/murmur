import AppKit
import simd

/// Turns a shape into points the flock can loosely form: draws it into a
/// small bitmap and picks random spots inside the filled area.
enum ShapeSampler {
    /// Points inside an SF Symbol, centered, with its larger side spanning
    /// -1...1 (y up). Nil if there's no symbol with that name.
    static func points(symbol name: String, count: Int = 4000) -> [SIMD2<Float>]? {
        let config = NSImage.SymbolConfiguration(pointSize: 180, weight: .bold)
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        return points(in: image, count: count)
    }

    static func points(in image: NSImage, count: Int) -> [SIMD2<Float>]? {
        let side = 256
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: side * 4, bitsPerPixel: 32),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        // Fit the image in the square, keeping its proportions.
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let fit = CGFloat(side) * 0.94 / max(size.width, size.height)
        let w = size.width * fit, h = size.height * fit
        let rect = NSRect(x: (CGFloat(side) - w) / 2, y: (CGFloat(side) - h) / 2, width: w, height: h)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        image.draw(in: rect)
        NSGraphicsContext.restoreGraphicsState()

        guard let data = rep.bitmapData else { return nil }
        var filled: [SIMD2<Float>] = []
        for y in 0..<side {
            for x in 0..<side where data[(y * side + x) * 4 + 3] > 128 {
                // Bitmap rows run top to bottom; flip so y points up.
                filled.append(SIMD2(Float(x), Float(side - 1 - y)))
            }
        }
        guard !filled.isEmpty else { return nil }
        let half = Float(side) / 2
        return (0..<count).map { _ in
            let p = filled.randomElement()! + SIMD2(Float.random(in: 0..<1), Float.random(in: 0..<1))
            return (p - half) / half
        }
    }
}
