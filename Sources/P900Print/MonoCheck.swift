import CoreGraphics

/// Tells whether a photo is black and white, so the app can offer Epson's black and white mode.
/// Looks at a small copy: a gray file is black and white outright; an RGB file is when almost every
/// pixel is neutral (R, G and B within a few levels, which leaves room for JPEG noise).
/// Toned photos (sepia, split toning) count as color: the driver would print them neutral.
enum MonoCheck {
    /// Largest difference between channels, out of 255, that still counts as neutral.
    static let tolerance = 6
    /// Share of pixels allowed to be colored (stray noise, a colored dust speck).
    static let allowedColored = 0.002

    static func isMonochrome(_ image: CGImage) -> Bool {
        if image.colorSpace?.model == .monochrome { return true }
        let side = 256
        let scale = min(1, Double(side) / Double(max(image.width, image.height)))
        let w = max(1, Int(Double(image.width) * scale))
        let h = max(1, Int(Double(image.height) * scale))
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let data = ctx.data else { return false }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var colored = 0
        let limit = Int(Double(w * h) * allowedColored)
        for i in 0..<(w * h) {
            let r = Int(px[i * 4]), g = Int(px[i * 4 + 1]), b = Int(px[i * 4 + 2])
            if max(r, g, b) - min(r, g, b) > tolerance {
                colored += 1
                if colored > limit { return false }
            }
        }
        return true
    }
}
