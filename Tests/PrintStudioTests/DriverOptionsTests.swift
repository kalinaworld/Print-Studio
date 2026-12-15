import XCTest
@testable import P900Print

/// What the app sends to the printer driver. A wrong option can waste a sheet of fine art paper, so every
/// combination of sheet, feed, borderless, quality and extras is checked against the printer's own PPD and
/// against a saved copy of what it sent before (Fixtures/driver-options-<printer>.txt).
///
/// After a deliberate change to the options, run `RECORD_FIXTURES=1 swift test` once and review the diff.
final class DriverOptionsTests: XCTestCase {

    /// Every job the app can send for this printer, one line each, plus the combinations it refuses.
    static func allJobs() -> [String] {
        var lines: [String] = []
        for sheet in Printer.sheets {
            for feed in (Printer.feeds.isEmpty ? [PaperFeed.auto] : Printer.feeds) {
                for bleed in [false, true] {
                    for quality in PrintQuality.allCases {
                        for extras in [false, true] {
                            let d = DriverSettings(quality: quality, highSpeed: !extras,
                                                   overcoat: extras, glossSmooth: extras, bottomEdge: extras,
                                                   feed: feed, thickPaper: extras)
                            let job = "\(sheet.id) \(feed.rawValue) \(bleed ? "borderless" : "bordered") \(quality.rawValue) extras-\(extras ? "on" : "off")"
                            if let problem = d.problem(sheet: sheet, borderless: bleed) {
                                lines.append("\(job): refused: \(problem)")
                                continue
                            }
                            let options = Printer.driverOptions(sheet: sheet, bleed: bleed, mediaCode: "53", driver: d)
                            lines.append("\(job): " + options.map { "\($0.0)=\($0.1)" }.joined(separator: " "))
                        }
                    }
                }
            }
        }
        return lines
    }

    func testOptionsMatchTheSavedCopy() throws {
        for printer in PrinterModel.allCases {
            let lines = withPrinter(printer) { Self.allJobs() }
            let text = lines.joined(separator: "\n") + "\n"
            let file = fixtures.appendingPathComponent("driver-options-\(printer.rawValue).txt")
            if ProcessInfo.processInfo.environment["RECORD_FIXTURES"] != nil {
                try text.write(to: file, atomically: true, encoding: .utf8)
                continue
            }
            let saved = try String(contentsOf: file, encoding: .utf8)
            if saved != text {
                let old = saved.split(separator: "\n").map(String.init)
                let changed = zip(old, lines).first { $0 != $1 }
                XCTFail("""
                    \(printer.rawValue): the driver options changed (\(old.count) jobs saved, \(lines.count) now).
                    First difference:
                      saved: \(changed?.0 ?? "-")
                      now:   \(changed?.1 ?? "-")
                    If this change is intended, run RECORD_FIXTURES=1 swift test and review the fixture diff.
                    """)
            }
        }
    }

    func testEveryOptionAndValueExistsInThePrintersPPD() throws {
        for printer in PrinterModel.allCases {
            let ppd = try PPD(ppdURL(printer))
            withPrinter(printer) {
                for sheet in Printer.sheets {
                    for feed in (Printer.feeds.isEmpty ? [PaperFeed.auto] : Printer.feeds) {
                        for bleed in [false, true] {
                            for quality in PrintQuality.allCases {
                                let d = DriverSettings(quality: quality, overcoat: true, glossSmooth: true,
                                                       bottomEdge: true, feed: feed, thickPaper: true)
                                guard d.problem(sheet: sheet, borderless: bleed) == nil else { continue }
                                for media in Printer.mediaTypes {
                                    for (key, value) in Printer.driverOptions(sheet: sheet, bleed: bleed,
                                                                              mediaCode: media.code, driver: d) {
                                        if key == "print-scaling" { continue }   // a CUPS option, not the driver's
                                        if key == "PageSize" && value.hasPrefix("Custom.") {
                                            XCTAssertTrue(ppd.customPageSize, "\(printer): \(value) needs custom sizes")
                                            continue
                                        }
                                        guard let allowed = ppd.options[key] else {
                                            XCTFail("\(printer): the PPD has no option \(key)")
                                            continue
                                        }
                                        XCTAssertTrue(allowed.contains(value),
                                                      "\(printer) \(sheet.id) \(feed): \(key)=\(value) is not in the PPD")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    func testDriverColorManagementIsAlwaysOff() {
        // The app converts colors itself; the driver must not convert them again.
        for printer in PrinterModel.allCases {
            withPrinter(printer) {
                for sheet in Printer.sheets {
                    let options = Dictionary(Printer.driverOptions(sheet: sheet, bleed: false, mediaCode: "53",
                                                                   driver: DriverSettings()),
                                             uniquingKeysWith: { a, _ in a })
                    XCTAssertEqual(options["EPIJ_CMat"], "3", "\(printer) \(sheet.id)")
                    XCTAssertEqual(options["print-scaling"], "none", "\(printer) \(sheet.id)")
                }
            }
        }
    }

    func testCombinationsTheET8550CantPrint() {
        withPrinter(.et8550) {
            let sheet = { (id: String) in Printer.sheets.first { $0.id == id }! }
            let rearSlot = DriverSettings(feed: .rearSlot)
            XCTAssertNotNil(rearSlot.problem(sheet: sheet("4x6"), borderless: false), "rear slot takes no 4 × 6")
            XCTAssertNotNil(rearSlot.problem(sheet: sheet("5x7"), borderless: false), "rear slot takes no 5 × 7")
            XCTAssertNotNil(rearSlot.problem(sheet: sheet("a4"), borderless: true), "no borderless from the rear slot")
            XCTAssertNil(rearSlot.problem(sheet: sheet("a3"), borderless: false))
            XCTAssertNotNil(DriverSettings().problem(sheet: sheet("11x14"), borderless: true), "custom sizes have no borderless")
            XCTAssertNotNil(DriverSettings().problem(sheet: sheet("12x18"), borderless: true))
            XCTAssertNil(DriverSettings().problem(sheet: sheet("a4"), borderless: true))
            XCTAssertNil(DriverSettings().problem(sheet: sheet("13x19"), borderless: true))
        }
    }

    func testRearSlotUsesItsOwnPageSizeAndMargin() {
        withPrinter(.et8550) {
            let a4 = Printer.sheets.first { $0.id == "a4" }!
            let d = DriverSettings(feed: .rearSlot)
            let options = Dictionary(Printer.driverOptions(sheet: a4, bleed: false, mediaCode: "53", driver: d),
                                     uniquingKeysWith: { a, _ in a })
            XCTAssertEqual(options["PageSize"], "A4.ManuFeedBM20mm")
            XCTAssertEqual(options["EPIJ_PSrc"], "76")
            XCTAssertEqual(d.bottomMargin, 56.6, accuracy: 0.01)   // 20 mm
        }
    }

    func testBlackAndWhiteModeUsesTheDriversOwnOptions() throws {
        for printer in PrinterModel.allCases {
            let ppd = try PPD(ppdURL(printer))
            withPrinter(printer) {
                for toning in BlackAndWhite.Toning.allCases {
                    for tone in BlackAndWhite.BWTone.allCases {
                        let d = DriverSettings(blackAndWhite: BlackAndWhite(toning: toning, tone: tone))
                        let list = Printer.driverOptions(sheet: Printer.sheets[0], bleed: false, mediaCode: "53", driver: d)
                        let options = Dictionary(list, uniquingKeysWith: { a, _ in a })
                        XCTAssertEqual(options["EPIJ_Ink_"], "3", "\(printer): black and white photo mode")
                        XCTAssertEqual(options["EPIJ_CMat"], "3", "\(printer): no driver color adjustment on top")
                        for key in ["EPIJ_Ink_", "EPIJ_ClTn", "EPIJ_MoGm"] {
                            guard let value = options[key] else { XCTFail("\(printer): \(key) missing"); continue }
                            XCTAssertTrue(ppd.options[key]?.contains(value) == true,
                                          "\(printer): \(key)=\(value) is not in the PPD")
                        }
                    }
                }
                // Color sends none of the black and white settings.
                let color = Dictionary(Printer.driverOptions(sheet: Printer.sheets[0], bleed: false, mediaCode: "53",
                                                             driver: DriverSettings()),
                                       uniquingKeysWith: { a, _ in a })
                XCTAssertEqual(color["EPIJ_Ink_"], "1")
                XCTAssertNil(color["EPIJ_ClTn"])
                XCTAssertNil(color["EPIJ_MoGm"])
            }
        }
    }
}
