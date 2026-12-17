import XCTest
@testable import P900Print

/// Black and white photo mode: the driver makes the black and white, so the app sends sRGB, not paper numbers.
final class BlackAndWhiteTests: XCTestCase {
    private let paper = PaperPreset(id: "none.icc", name: "No profile", url: URL(fileURLWithPath: "/nonexistent.icc"),
                                    mediaCode: "53", hidden: false)

    func testColorUsesThePaperProfileAndBlackAndWhiteUsesSRGB() throws {
        XCTAssertEqual(try ColorPipeline.target(paper: paper, driver: DriverSettings()), paper.url)
        let bw = try ColorPipeline.target(paper: paper, driver: DriverSettings(blackAndWhite: BlackAndWhite()))
        XCTAssertNotEqual(bw, paper.url)
        XCTAssertNotNil(CGColorSpace(iccData: try Data(contentsOf: bw) as CFData), "a profile macOS can read")
    }

    func testTheChartConvertsToSRGBForTheDriver() throws {
        let chart = repoRoot.appendingPathComponent("selftest/chart.tif")
        let target = try ColorPipeline.target(paper: paper, driver: DriverSettings(blackAndWhite: BlackAndWhite()))
        let out = try ColorPipeline.convert(url: chart, targetW: 90, targetH: 120, paperProfile: target,
                                            intent: .relative, blackPoint: true, tagWithPaperProfile: false)
        XCTAssertEqual(out.image.width, 90)
        XCTAssertEqual(out.image.height, 120)
    }

    func testSaturationIsLeftOutInBlackAndWhite() {
        let t = Tone(brightness: 10, contrast: -5, saturation: 30).withoutSaturation
        XCTAssertEqual(t, Tone(brightness: 10, contrast: -5, saturation: 0))
    }
}
