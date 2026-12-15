import XCTest
@testable import P900Print

/// Where the photo lands on the page, in points (72 per inch). The sheet is US Letter, 612 × 792,
/// with the driver's 8.4 pt (3 mm) margin.
final class LayoutTests: XCTestCase {
    private let tall = CGSize(width: 4000, height: 6000)   // 2:3 portrait photo
    private let wide = CGSize(width: 6000, height: 4000)

    private func layout(_ mode: LayoutMode, pixels: CGSize, border: Double = 0, marks: Bool = false,
                        h: HAlign = .center, v: VAlign = .middle, orientation: PaperOrientation = .portrait,
                        bottomMargin: Double = 0, crop: CGPoint? = nil, printer: PrinterModel = .et8550) -> LayoutResult {
        withPrinter(printer) {
            let letter = Printer.sheets.first { $0.id == "letter" }!
            return LayoutEngine.compute(sheet: letter, mode: mode, orientation: orientation, pixels: pixels, dpi: 300,
                                        borderInches: border, customScale: 1, hAlign: h, vAlign: v, half: .top,
                                        cropMarks: marks, bottomMargin: bottomMargin, crop: crop)
        }
    }

    /// Distance from each paper edge to the printed photo: left, bottom, right, top.
    private func edges(_ l: LayoutResult) -> [Double] {
        let p = l.printed
        return [Double(p.minX), Double(p.minY), l.pageW - Double(p.maxX), l.pageH - Double(p.maxY)]
    }

    private func assertEdges(_ l: LayoutResult, _ want: [Double], file: StaticString = #filePath, line: UInt = #line) {
        for (got, w) in zip(edges(l), want) { XCTAssertEqual(got, w, accuracy: 0.05, file: file, line: line) }
    }

    func testFillBorderIsMeasuredFromThePaperEdge() {
        // 2.5 cm (0.984 in) white edge on every side.
        assertEdges(layout(.fill, pixels: tall, border: 0.984), [70.8, 70.8, 70.8, 70.8])
    }

    func testFitBorderIsTheNarrowestEdge() {
        // The tight sides get the border; the others get more, since the photo keeps its shape.
        let e = edges(layout(.fit, pixels: tall, border: 0.984))
        XCTAssertEqual(min(e[0], e[1]), 70.8, accuracy: 0.05)
        XCTAssertEqual(e[0], e[2], accuracy: 0.05)
    }

    func testBorderNeverGoesBelowThePrintersMargin() {
        assertEdges(layout(.fill, pixels: tall, border: 0.05), [8.4, 8.4, 8.4, 8.4])
        assertEdges(layout(.fill, pixels: tall, border: 0), [8.4, 8.4, 8.4, 8.4])
    }

    func testBorderStopsAtFiveCentimeters() {
        let e = edges(layout(.fill, pixels: tall, border: 3))
        XCTAssertEqual(e[0], 144, accuracy: 0.05)   // 2 in
    }

    func testCropMarksKeepTheBorderAroundThePhotoInsideTheMarks() {
        let l = layout(.fill, pixels: tall, border: 0.25, marks: true)
        assertEdges(l, [43.3, 43.3, 43.3, 43.3])   // margin + marks + border
        XCTAssertEqual(Double(l.trim.minX), 25.3, accuracy: 0.05)   // the cut, at the border's outer edge
        XCTAssertTrue(l.cropMarks)
    }

    func testFillCoversItsWindowAndCropsTheRest() {
        for pixels in [tall, wide] {
            let l = layout(.fill, pixels: pixels, border: 0.5)
            let window = l.clip!
            XCTAssertLessThanOrEqual(l.rect.minX, window.minX + 0.01)
            XCTAssertLessThanOrEqual(l.rect.minY, window.minY + 0.01)
            XCTAssertGreaterThanOrEqual(l.rect.maxX, window.maxX - 0.01)
            XCTAssertGreaterThanOrEqual(l.rect.maxY, window.maxY - 0.01)
        }
    }

    func testAlignmentPicksWhichPartFillKeeps() {
        let left = layout(.fill, pixels: wide, h: .left)
        XCTAssertEqual(left.rect.minX, left.clip!.minX, accuracy: 0.01)
        let right = layout(.fill, pixels: wide, h: .right)
        XCTAssertEqual(right.rect.maxX, right.clip!.maxX, accuracy: 0.01)
    }

    func testDraggedCropStaysInsideTheWindow() {
        // Top-left, then far past the edges: the photo still covers the window.
        let topLeft = layout(.fill, pixels: wide, crop: CGPoint(x: 0, y: 1))
        XCTAssertEqual(topLeft.rect.minX, topLeft.clip!.minX, accuracy: 0.01)
        XCTAssertEqual(topLeft.rect.maxY, topLeft.clip!.maxY, accuracy: 0.01)
        let past = layout(.fill, pixels: wide, crop: CGPoint(x: 5, y: -5))
        XCTAssertGreaterThanOrEqual(past.rect.maxX, past.clip!.maxX - 0.01)
        XCTAssertLessThanOrEqual(past.rect.minX, past.clip!.minX + 0.01)
    }

    func testBorderlessCoversTheWholePage() {
        let l = layout(.bleed, pixels: tall)
        XCTAssertTrue(l.bleed)
        XCTAssertLessThanOrEqual(l.rect.minX, 0.01)
        XCTAssertGreaterThanOrEqual(Double(l.rect.maxX), l.pageW - 0.01)
        XCTAssertGreaterThanOrEqual(Double(l.rect.maxY), l.pageH - 0.01)
    }

    func testBorderlessPageSizeDependsOnThePrinter() {
        // The P900's "Retain Size" pages are 14 pt larger on every side; the ET-8550 driver enlarges itself.
        XCTAssertEqual(layout(.bleed, pixels: tall, printer: .p900).canvasW, 612 + 28, accuracy: 0.01)
        XCTAssertEqual(layout(.bleed, pixels: tall, printer: .et8550).canvasW, 612, accuracy: 0.01)
    }

    func testRearSlotKeepsTwentyMillimetersAtTheBottom() {
        XCTAssertEqual(edges(layout(.fill, pixels: tall, bottomMargin: 56.6))[1], 56.6, accuracy: 0.05)
        // Landscape pages are turned, so the sheet's bottom is the page's left edge.
        let turned = layout(.fill, pixels: wide, orientation: .landscape, bottomMargin: 56.6)
        XCTAssertEqual(edges(turned)[0], 56.6, accuracy: 0.05)
    }
}
