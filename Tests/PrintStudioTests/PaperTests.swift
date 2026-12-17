import XCTest
@testable import P900Print

/// First guesses for each profile's media type and name. These are real profile file names; the media
/// types follow the paper makers' published settings (Hahnemühle's ET-8550 charts, Canson, Moab, Red River).
final class PaperTests: XCTestCase {

    func testET8550MediaGuesses() {
        let expected: [String: String] = [
            // Hahnemühle's own profiles and the ET-8500/8550 pack: matte papers Velvet Fine Art, glossy Premium Semigloss
            "HFA_EpsonET-8550_MK_PhotoRag.icc": "53",
            "HFA_EpsonET-8550_MK_PhotoRagMattBaryta.icc": "53",
            "HFA_EpsonET-8550_MK_MuseumEtching.icc": "53",
            "HFA_EpsonET-8550_PK_BambooGlossBaryta.icc": "15",
            "ET85XX_HM_FA_Torchon.icm": "53",
            "ET85XX_HM_FA_Bamboo.icm": "53",
            "ET85XX_HM_FA_Bamboo-Gloss-Baryta.icm": "15",
            // Awagami washi
            "KOZO THIN:THICK WHITE ET-8550 PPM.icc": "53",
            "UNRYU THIN: PREMIO UNRYU ET-8550 PPM.icc": "53",
            // Epson's own, installed with the driver
            "EPSON ET-8550 L8180 Series Premium Glossy.icc": "13",
            "EPSON ET-8550 L8180 Series Ultra Glossy.icc": "92",
            "EPSON ET-8550 L8180 Series Photo Glossy.icc": "145",
            "EPSON ET-8550 L8180 Series Premium Luster.icc": "15",   // no luster setting on the ET-8550
            "EPSON ET-8550 L8180 Series Premium Semigloss.icc": "15",
            "EPSON ET-8550 L8180 Series Velvet Fine Art.icc": "53",
            "EPSON ET-8550 L8180 Series Matte.icc": "12",
            "EPSON ET-8550 L8180 Series Photo Quality Ink Jet.icc": "2",
            "EPSON ET-8550 L8180 Series Standard.icc": "0",
            // Unknown: Premium Semigloss, the safest photo setting
            "ET8550_R.icc": "15",
        ]
        withPrinter(.et8550) {
            for (file, code) in expected {
                XCTAssertEqual(PaperCatalog.guessMedia(for: file), code,
                               "\(file): \(Printer.mediaName(PaperCatalog.guessMedia(for: file)))")
            }
        }
    }

    func testP900MediaGuesses() {
        let expected: [String: String] = [
            "cifa_p900_ragphot310_m_bk.icc": "53",          // Canson Rag Photographique: Velvet Fine Art
            "cifa_p900_baryta2_310_p_bk.icc": "27",         // Canson Baryta II: Luster
            "HFA_PhotoRagBaryta315_P900_PK_v2.icc": "157",  // Hahnemühle glossy: Baryta
            "HFA_PhotoRag308_P900_MK_v2.icc": "53",         // Hahnemühle matte: Velvet Fine Art
            "MOAB Juniper Baryta Rag 305 P900 EPL.icc": "27",
            "RR PaloDuro Etching EpP900 MK.icc": "53",
            "RR UPGloss EpP900 PK.icc": "13",
        ]
        withPrinter(.p900) {
            for (file, code) in expected {
                XCTAssertEqual(PaperCatalog.guessMedia(for: file), code,
                               "\(file): \(Printer.mediaName(PaperCatalog.guessMedia(for: file)))")
            }
        }
    }

    func testProfilesForTheOtherPrinterStartHidden() {
        withPrinter(.et8550) {
            XCTAssertTrue(PaperCatalog.guessHidden(for: "cifa_p900_ragphot310_m_bk.icc"))
            XCTAssertTrue(PaperCatalog.guessHidden(for: "RR UPGloss EpP900 PK.icc"))
            XCTAssertTrue(PaperCatalog.guessHidden(for: "EPSON ET-8550 L8180 Series Standard.icc"))
            XCTAssertFalse(PaperCatalog.guessHidden(for: "HFA_EpsonET-8550_MK_PhotoRag.icc"))
        }
        withPrinter(.p900) {
            XCTAssertTrue(PaperCatalog.guessHidden(for: "HFA_EpsonET-8550_MK_PhotoRag.icc"))
            XCTAssertTrue(PaperCatalog.guessHidden(for: "KOZO THIN:THICK WHITE ET-8550 PPM.icc"))
            XCTAssertFalse(PaperCatalog.guessHidden(for: "cifa_p900_ragphot310_m_bk.icc"))
        }
    }

    func testReadableNames() {
        let expected: [String: String] = [
            "HFA_EpsonET-8550_MK_PhotoRagMattBaryta.icc": "Hahnemühle Photo Rag Matt Baryta",
            "HFA_EpsonET-8550_MK_Agave-Sisal.icc": "Hahnemühle Agave",
            "HFA_EpsonET-8550_MK_AlbrechtDuerer.icc": "Hahnemühle Albrecht Dürer",
            "ET85XX_HM_FA_Albrecht-Durer.icm": "Hahnemühle Albrecht Dürer",
            "ET85XX_HM_FA_Bamboo-Gloss-Baryta.icm": "Hahnemühle Bamboo Gloss Baryta",
            "KOZO THIN:THICK WHITE ET-8550 PPM.icc": "Awagami Kozo Thin / Thick White",
            "EPSON ET-8550 L8180 Series Premium Luster.icc": "Epson Premium Luster",
            "EPSON ET-8550 L8180 Series Standard.icc": "Plain paper (Epson)",
            "cifa_p900_ragphot310_m_bk.icc": "Canson Rag Photographique",
            "RR UPGloss EpP900 PK.icc": "Red River UPGloss PK",
        ]
        for (file, name) in expected {
            XCTAssertEqual(PaperCatalog.displayName(for: file), name, file)
        }
    }

    func testTwoProfilesForOnePaperSayWhereEachComesFrom() {
        let files = ["HFA_EpsonET-8550_MK_Bamboo.icc", "ET85XX_HM_FA_Bamboo.icm", "HFA_EpsonET-8550_MK_Torchon.icc"]
        let presets = files.map {
            PaperPreset(id: $0, name: PaperCatalog.displayName(for: $0), url: URL(fileURLWithPath: "/tmp/\($0)"),
                        mediaCode: "53", hidden: false)
        }
        let names = PaperCatalog.labelDuplicates(presets).map(\.name)
        XCTAssertEqual(names, [
            "Hahnemühle Bamboo (ET-8500/8550 pack)",
            "Hahnemühle Bamboo (Hahnemühle profile)",
            "Hahnemühle Torchon",   // only one profile: no label
        ])
    }
}
