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

    // MARK: Custom with Keep ratio off

    private func framed(_ frame: CGSize, pixels: CGSize, border: Double = 0, h: HAlign = .center, v: VAlign = .middle,
                        crop: CGPoint? = nil) -> LayoutResult {
        withPrinter(.et8550) {
            let letter = Printer.sheets.first { $0.id == "letter" }!
            return LayoutEngine.compute(sheet: letter, mode: .custom, orientation: .portrait, pixels: pixels, dpi: 300,
                                        borderInches: border, customScale: 1, hAlign: h, vAlign: v, half: .top,
                                        cropMarks: false, crop: crop, customFrame: frame)
        }
    }

    func testCustomFramePrintsTheTypedSizeAndCoversIt() {
        // A 2:3 photo in a 5 x 5 in frame: the frame is what prints, the photo covers it and spills top and bottom.
        let l = framed(CGSize(width: 5, height: 5), pixels: tall)
        XCTAssertEqual(l.printed.width, 360, accuracy: 0.01)
        XCTAssertEqual(l.printed.height, 360, accuracy: 0.01)
        XCTAssertEqual(l.rect.width, 360, accuracy: 0.01)
        XCTAssertEqual(l.rect.height, 540, accuracy: 0.01)
        // Centered on the sheet and, until dragged, centered in the frame.
        XCTAssertEqual(l.printed.midX, 306, accuracy: 0.01)
        XCTAssertEqual(l.printed.midY, 396, accuracy: 0.01)
        XCTAssertEqual(l.rect.midY, l.printed.midY, accuracy: 0.01)
    }

    func testCustomFrameDragAndAlignmentAreSeparate() {
        // The alignment moves the frame on the sheet; the drag picks what's kept inside it.
        let l = framed(CGSize(width: 5, height: 5), pixels: tall, h: .left, v: .top, crop: CGPoint(x: 0.5, y: 1))
        XCTAssertEqual(Double(l.printed.minX), 8.4, accuracy: 0.05)
        XCTAssertEqual(l.rect.maxY, l.printed.maxY, accuracy: 0.01)   // top of the photo kept
        XCTAssertEqual(l.rect.midX, l.printed.midX, accuracy: 0.01)
    }

    func testCustomFrameBorderSitsAroundTheFrame() {
        let l = framed(CGSize(width: 4, height: 6), pixels: wide, border: 0.5)
        XCTAssertEqual(l.printed.width, 288, accuracy: 0.01)
        XCTAssertEqual(l.trim.width, 288 + 72, accuracy: 0.01)
        XCTAssertEqual(l.trim.height, 432 + 72, accuracy: 0.01)
    }

    // MARK: Custom reaching the paper's edge

    private func onA4(_ frame: CGSize?, scale: Double = 1, printer: PrinterModel = .et8550,
                      bottomMargin: Double = 0) -> LayoutResult {
        withPrinter(printer) {
            let a4 = Printer.sheets.first { $0.id == "a4" }!
            return LayoutEngine.compute(sheet: a4, mode: .custom, orientation: .portrait, pixels: tall, dpi: 300,
                                        borderInches: 0, customScale: scale, hAlign: .center, vAlign: .middle,
                                        half: .top, cropMarks: true, bottomMargin: bottomMargin, customFrame: frame)
        }
    }

    func testCustomAsWideAsTheSheetPrintsBorderless() {
        // 21 x 26 cm on A4: wider than the 20.4 cm inside the driver's margins, so it goes borderless.
        let l = onA4(CGSize(width: 21 / 2.54, height: 26 / 2.54))
        XCTAssertTrue(l.bleed)
        XCTAssertTrue(l.autoBorderless)
        XCTAssertFalse(l.overflow)
        XCTAssertFalse(l.cropMarks)
        XCTAssertEqual(l.printed.width, 21 / 2.54 * 72, accuracy: 0.01)
        XCTAssertEqual(Double(l.printed.minX), 0, accuracy: 0.5)
    }

    func testCustomInsideTheMarginsStaysBordered() {
        let l = onA4(CGSize(width: 20 / 2.54, height: 26 / 2.54))
        XCTAssertFalse(l.bleed)
        XCTAssertFalse(l.autoBorderless)
        XCTAssertFalse(l.overflow)
    }

    func testCustomWithKeepRatioAlsoGoesBorderless() {
        // 4000 px at 300 ppi is 13.3 in wide: far past A4, so borderless too.
        XCTAssertTrue(onA4(nil, scale: 1).autoBorderless)
        XCTAssertFalse(onA4(nil, scale: 0.5).bleed)
    }

    func testCustomFromTheRearSlotCantGoBorderlessAndWarns() {
        let l = onA4(CGSize(width: 21 / 2.54, height: 26 / 2.54), bottomMargin: 56.6)
        XCTAssertFalse(l.bleed)
        XCTAssertTrue(l.overflow)
        XCTAssertNotNil(SizeCheck.note(ppi: nil, crop: nil, overflow: true))
        XCTAssertNotNil(SizeCheck.warning(ppi: nil, crop: nil, borderless: false, overflow: "Rear slot."))
    }

    func testP900BorderlessCustomKeepsItsPlaceOnTheBiggerCanvas() {
        // The P900's borderless page is 14 pt larger on every side: the print moves with it, so it lands
        // at the same place on the paper.
        let l = onA4(CGSize(width: 21 / 2.54, height: 26 / 2.54), printer: .p900)
        XCTAssertTrue(l.autoBorderless)
        XCTAssertEqual(Double(l.printed.minX), 14, accuracy: 0.5)
        XCTAssertEqual(l.pageW, 595.3 + 28, accuracy: 0.5)
    }
}
