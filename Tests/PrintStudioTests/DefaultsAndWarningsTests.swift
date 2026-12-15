import XCTest
@testable import P900Print

/// What a new install starts with (by region), sheet names in each unit, and the size warnings.
final class DefaultsAndWarningsTests: XCTestCase {

    private func shown() -> [String] { Printer.sheets.filter(\.shownByDefault).map(\.id) }

    func testET8550StartsWithTheSizesForTheRegion() {
        withPrinter(.et8550) {
            withRegion(metric: true) {
                XCTAssertEqual(shown(), ["4x6", "5x7", "a4", "a3", "13x19"])
                XCTAssertEqual(SheetSize.startID, "a4")
            }
            withRegion(metric: false) {
                XCTAssertEqual(shown(), ["4x6", "5x7", "8x10", "letter", "11x14", "12x18", "13x19"])
                XCTAssertEqual(SheetSize.startID, "letter")
            }
        }
    }

    func testP900KeepsItsFourSizesEverywhere() {
        withPrinter(.p900) {
            for metric in [true, false] {
                withRegion(metric: metric) {
                    XCTAssertEqual(shown(), ["4x6", "letter", "13x19", "17x22"])
                    XCTAssertEqual(SheetSize.startID, "letter")
                }
            }
        }
    }

    func testSheetNamesFollowTheUnits() {
        withPrinter(.et8550) {
            let sheet = { (id: String) in Printer.sheets.first { $0.id == id }! }
            withRegion(metric: true) {
                XCTAssertEqual(sheet("4x6").name, "10 × 15 cm")
                XCTAssertEqual(sheet("13x19").name, "A3+")
                XCTAssertEqual(sheet("a4").name, "A4")
                XCTAssertEqual(sheet("a4").dimensions, "210 × 297 mm")
            }
            withRegion(metric: false) {
                XCTAssertEqual(sheet("4x6").name, "4 × 6")
                XCTAssertEqual(sheet("13x19").name, "13 × 19")
                XCTAssertEqual(sheet("letter").dimensions, "8.5 × 11 in")
            }
        }
    }

    func testResolutionWarnings() {
        XCTAssertNil(SizeCheck.note(ppi: 240, crop: nil))
        XCTAssertEqual(SizeCheck.note(ppi: 170, crop: nil), "A bit low on resolution for close viewing")
        XCTAssertEqual(SizeCheck.note(ppi: 120, crop: nil), "Low resolution: may look soft or show pixels")
        XCTAssertNil(SizeCheck.warning(ppi: 150, crop: nil, borderless: false), "150 ppi itself is fine")
        XCTAssertNotNil(SizeCheck.warning(ppi: 149, crop: nil, borderless: false))
    }

    func testCropWarnings() {
        let light = SizeCheck.Crop(share: 0.25, wide: true)
        let heavy = SizeCheck.Crop(share: 0.30, wide: false)
        XCTAssertNil(SizeCheck.note(ppi: 300, crop: light), "a quarter itself is fine")
        XCTAssertNil(SizeCheck.warning(ppi: 300, crop: light, borderless: false))
        XCTAssertEqual(SizeCheck.note(ppi: 300, crop: heavy), "Fill cuts off 30% of the photo's height")
        XCTAssertTrue(SizeCheck.warning(ppi: 300, crop: heavy, borderless: true)!.contains("to cover the sheet"))
    }

    func testFillCropIsMeasuredFromTheLayout() {
        withPrinter(.et8550) {
            let letter = Printer.sheets.first { $0.id == "letter" }!
            // A 3:1 panorama filling a portrait Letter sheet loses most of its width.
            let l = LayoutEngine.compute(sheet: letter, mode: .fill, orientation: .portrait,
                                         pixels: CGSize(width: 9000, height: 3000), dpi: 300,
                                         borderInches: 0, customScale: 1, hAlign: .center, vAlign: .middle,
                                         half: .top, cropMarks: false)
            let crop = SizeCheck.fillCrop(l)
            XCTAssertTrue(crop.wide)
            XCTAssertEqual(crop.share, 1 - (595.2 / 3) / 775.2, accuracy: 0.01)   // window 595.2 × 775.2
        }
    }
}
