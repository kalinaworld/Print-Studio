import XCTest
@testable import P900Print

final class MonoCheckTests: XCTestCase {
    /// A 64 × 64 sRGB image whose pixel at (x, y) is color(x, y).
    private func image(_ color: (Int, Int) -> (UInt8, UInt8, UInt8)) -> CGImage {
        let w = 64, h = 64
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let (r, g, b) = color(x, y)
            let i = (y * w + x) * 4
            bytes[i] = r; bytes[i + 1] = g; bytes[i + 2] = b
        } }
        let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        return ctx.makeImage()!
    }

    func testGrayFileIsBlackAndWhite() {
        let ctx = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 8,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        XCTAssertTrue(MonoCheck.isMonochrome(ctx.makeImage()!))
    }

    func testNeutralRGBWithNoiseIsBlackAndWhite() {
        XCTAssertTrue(MonoCheck.isMonochrome(image { x, y in
            let v = UInt8((x * 4) % 250)
            let n = UInt8((x + y) % 3)   // a level or two of JPEG-like noise
            return (v + n, v, v)
        }))
    }

    func testColorPhotoIsNot() {
        XCTAssertFalse(MonoCheck.isMonochrome(image { x, _ in x < 32 ? (200, 40, 40) : (40, 40, 200) }))
        XCTAssertFalse(MonoCheck.isMonochrome(try! XCTUnwrap(
            CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(
                repoRoot.appendingPathComponent("selftest/chart.tif") as CFURL, nil)!, 0, nil))))
    }

    func testSepiaToneCountsAsColor() {
        XCTAssertFalse(MonoCheck.isMonochrome(image { x, _ in
            let v = Double(x) / 63 * 200 + 30
            return (UInt8(v), UInt8(v * 0.85), UInt8(v * 0.65))
        }))
    }
}
