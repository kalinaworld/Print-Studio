import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers

/// Develops camera RAW files (NEF, CR3, ARW, RAF, DNG…) with the macOS RAW engine.
/// The sensor data is demosaiced straight into 16-bit ProPhoto RGB, so nothing is squeezed into a
/// screen-sized color space or 8 bits before the tone adjustments and the paper conversion see it.
/// The camera's rotation flag is applied, so a portrait RAW arrives upright.
/// Adjustments made inside the RAW engine, on the sensor data. All 0 means as shot.
struct RawSettings: Equatable {
    static let exposureRange: ClosedRange<Double> = -3...3        // stops
    static let balanceRange: ClosedRange<Double> = -50...50
    static let highlightsRange: ClosedRange<Double> = -50...0
    static let shadowsRange: ClosedRange<Double> = -50...50

    /// Exposure in stops, applied before the tone curve so highlight detail the sensor kept can come back.
    var exposure: Double = 0
    /// Warmer (+) or cooler (-) than the camera's white balance. ±50 doubles or halves the color temperature.
    var warmth: Double = 0
    /// Toward magenta (+) or green (-) from the camera's white balance.
    var tint: Double = 0
    /// Pulls bright areas down (negative only) to bring back detail.
    var highlights: Double = 0
    /// Opens (+) or deepens (-) the dark areas.
    var shadows: Double = 0

    var isNeutral: Bool { self == RawSettings() }

    func temperature(asShot: Double) -> Double { min(50000, max(2000, asShot * pow(2, warmth / 50))) }
    func tintValue(asShot: Double) -> Double { min(150, max(-150, asShot + tint)) }
}

enum RawDeveloper {
    static func isRaw(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .rawImage)
    }

    /// Wide enough to hold every color the sensor recorded and any paper can print.
    static let space = CGColorSpace(name: CGColorSpace.rommrgb)
    static let spaceName = "ProPhoto RGB"

    private static let context = CIContext(options: [.workingFormat: CIFormat.RGBAh,
                                                     .cacheIntermediates: false])

    /// Size in pixels after the camera's rotation flag, or nil if macOS cannot develop this file.
    static func size(of url: URL) -> CGSize? {
        guard let f = CIRAWFilter(imageURL: url), let out = f.outputImage else { return nil }
        let e = out.extent
        guard e.width >= 1, e.height >= 1, !e.isInfinite else { return nil }
        return CGSize(width: e.width.rounded(), height: e.height.rounded())
    }

    /// The camera's own white balance for this file: color temperature in kelvin, and tint.
    static func asShotBalance(of url: URL) -> (temperature: Double, tint: Double)? {
        guard let f = CIRAWFilter(imageURL: url) else { return nil }
        return (Double(f.neutralTemperature), Double(f.neutralTint))
    }

    /// The developed photo as 16-bit RGB. `maxSide` asks for a smaller version, for the on-screen preview.
    static func develop(_ url: URL, settings: RawSettings = RawSettings(), maxSide: Int? = nil) -> CGImage? {
        guard let cs = space, let f = CIRAWFilter(imageURL: url) else { return nil }
        if settings.exposure != 0 { f.exposure = Float(settings.exposure) }
        if settings.warmth != 0 || settings.tint != 0 {
            // Read both before writing either: setting one re-derives the other from the neutral point.
            let temp = settings.temperature(asShot: Double(f.neutralTemperature))
            let tint = settings.tintValue(asShot: Double(f.neutralTint))
            f.neutralTemperature = Float(temp)
            f.neutralTint = Float(tint)
        }
        if let m = maxSide {
            let long = max(f.nativeSize.width, f.nativeSize.height)
            if long > CGFloat(m) { f.scaleFactor = Float(CGFloat(m) / long) }
        }
        guard var out = f.outputImage, !out.extent.isInfinite, out.extent.width >= 1 else { return nil }
        let extent = out.extent
        if settings.highlights != 0 || settings.shadows != 0,
           let hs = CIFilter(name: "CIHighlightShadowAdjust") {
            hs.setValue(out, forKey: kCIInputImageKey)
            // 1 leaves highlights alone, 0.3 is the filter's strongest pull-down.
            hs.setValue(1 + settings.highlights / 50 * 0.7, forKey: "inputHighlightAmount")
            hs.setValue(settings.shadows / 50 * 0.5, forKey: "inputShadowAmount")
            // The radius follows the picture size so the small preview matches the full-size print.
            hs.setValue(max(1, Double(max(extent.width, extent.height)) / 400), forKey: "inputRadius")
            if let o = hs.outputImage { out = o.cropped(to: extent) }
        }
        return context.createCGImage(out, from: extent, format: .RGBA16, colorSpace: cs)
    }
}
