import Foundation

// MARK: - Supported printers
// Everything that differs from one printer to the next lives in a PrinterModel: the driver's media
// codes, sheet sizes, inks, where Epson installs its profiles, and which driver options exist.
// To add a printer, add a model here and a case in Spooler.options and PaperCatalog.guessMedia.

struct InkSpec {
    let name: String
    let rgb: (Double, Double, Double)
    /// A brighter swatch for the dark UI (blacks and violets vanish otherwise).
    let display: (Double, Double, Double)
}

struct PrinterModel: Identifiable {
    let id: String              // "p900", "r3000": used in saved settings and file names
    let name: String            // "Epson SC-P900"
    let shortName: String       // "P900"
    /// Lowercase text that appears in the model name of this printer's Epson driver (PPD ModelName/NickName).
    let driverHints: [String]
    /// Lowercase text that marks a print queue name as this printer, for when the saved queue is gone.
    let queueHints: [String]
    let defaultQueue: String
    let mediaTypes: [MediaType]
    let sheets: [SheetSize]
    /// The two blacks come first: the usage figures rely on ink 0 being Matte Black and ink 1 Photo Black.
    let inks: [InkSpec]
    /// Where Epson's driver installs its own paper profiles for this printer.
    let profileFolder: String
    /// The paper selected the first time, when it is installed.
    let defaultPaper: String
    /// Overcoat, Gloss Smoothing, Bottom Edge priority (per paper) exist in this driver.
    let hasFinishExtras: Bool
    /// Ink levels come from the printer's own IPP address, found on the network. When false they are
    /// read from the print queue, which Epson's driver keeps up to date.
    let readsInkOverNetwork: Bool
    /// Print history and ink records are kept per printer. The P900 keeps the original file names.
    var printsFile: String { id == "p900" ? "prints.json" : "prints-\(id).json" }
    var inkFile: String { id == "p900" ? "ink.json" : "ink-\(id).json" }
    var historyFolder: String { "\(shortName) Print History" }

    static let all: [PrinterModel] = [.p900, .r3000]

    static func find(_ id: String) -> PrinterModel? { all.first { $0.id == id } }

    /// The model a driver name belongs to, e.g. "EPSON SC-P900 Series" or "EPSON Epson Stylus Photo R3000".
    static func matching(driver: String) -> PrinterModel? {
        let d = driver.lowercased()
        return all.first { m in m.driverHints.contains(where: { d.contains($0) }) }
    }
}

// MARK: - Epson SC-P900
// Codes from the installed PPD (EPSON SC-P900 Series). Unchanged from the original app.

extension PrinterModel {
    static let p900: PrinterModel = {
        func sheet(_ id: String, _ label: String, _ ppd: String, _ size: String,
                   _ w: Double, _ h: Double, mark: Double = 1) -> SheetSize {
            // "Borderless, Retain Size" pages are 14 pt larger than the paper on every side.
            SheetSize(id: id, label: label, ppdName: ppd, epijSize: size, paperW: w, paperH: h,
                      bleedW: w + 28, bleedH: h + 28, frontFeed: true, margin: 8.4, markScale: mark)
        }
        func matte(_ code: String, _ name: String) -> MediaType { MediaType(code: code, name: name, matteBlack: true) }
        return PrinterModel(
            id: "p900", name: "Epson SC-P900", shortName: "P900",
            driverHints: ["sc-p900", "sc p900"],
            queueHints: ["p900"],
            defaultQueue: "EPSON_SC_P900_Series",
            mediaTypes: [
                matte("183", "Fine Art Matte"),
                MediaType(code: "27", name: "Ultra Premium Photo Paper Luster"),
                MediaType(code: "157", name: "Baryta"),
                MediaType(code: "13", name: "Premium Photo Paper Glossy"),
                MediaType(code: "15", name: "Premium Photo Paper Semigloss"),
                MediaType(code: "145", name: "Photo Paper Glossy"),
                matte("53", "Velvet Fine Art Paper"),
                matte("88", "UltraSmooth Fine Art Paper"),
                matte("17", "Watercolor Paper Radiant White"),
                matte("181", "Washi"),
                matte("14", "Ultra Premium Presentation Paper Matte"),
                matte("2", "Presentation Paper Matte"),
                MediaType(code: "153", name: "Canvas Satin"),
                matte("155", "Canvas Matte"),
                MediaType(code: "106", name: "Proofing Paper White Semimatte"),
            ],
            sheets: [
                sheet("4x6", "4 × 6", "EPKG", "74", 288, 432, mark: 0.5),
                sheet("letter", "8.5 × 11", "Letter", "4", 612, 792, mark: 0.75),
                sheet("13x19", "13 × 19", "EP13x19", "10", 932.6, 1369.2),
                sheet("17x22", "17 × 22", "EPUS_C", "37", 1224, 1584),
            ],
            inks: [
                InkSpec(name: "Matte Black", rgb: (0.20, 0.20, 0.20), display: (0.42, 0.44, 0.47)),
                InkSpec(name: "Photo Black", rgb: (0.0, 0.0, 0.0), display: (0.13, 0.13, 0.14)),
                InkSpec(name: "Gray", rgb: (0.60, 0.60, 0.60), display: (0.60, 0.60, 0.60)),
                InkSpec(name: "Light Gray", rgb: (0.75, 0.75, 0.75), display: (0.78, 0.78, 0.78)),
                InkSpec(name: "Cyan", rgb: (0.0, 0.68, 0.94), display: (0.0, 0.68, 0.94)),
                InkSpec(name: "Vivid Magenta", rgb: (0.93, 0.0, 0.55), display: (0.93, 0.0, 0.55)),
                InkSpec(name: "Light Cyan", rgb: (0.56, 0.85, 0.97), display: (0.56, 0.85, 0.97)),
                InkSpec(name: "Vivid Light Magenta", rgb: (0.97, 0.68, 0.80), display: (0.97, 0.68, 0.80)),
                InkSpec(name: "Yellow", rgb: (1.0, 0.95, 0.0), display: (1.0, 0.95, 0.0)),
                InkSpec(name: "Violet", rgb: (0.18, 0.19, 0.57), display: (0.32, 0.34, 0.85)),
            ],
            profileFolder: "/Library/Printers/EPSON/InkjetPrinter2/ICCProfiles/EP2010HK2.profiles/Contents/Resources",
            defaultPaper: "cifa_p900_ragphot310_m_bk.icc",
            hasFinishExtras: true,
            readsInkOverNetwork: true)
    }()
}

// MARK: - Epson Stylus Photo R3000
// Codes come from the installed PPD (EPSON SP R3000 Series, version 12.62). The rules about which
// media goes with which feed path, black ink and resolution come from the driver's own constraint
// table (InkjetPrinter2/Machine/EP10P0801A.data/Contents/Resources/PDEData.dat).

extension PrinterModel {
    static let r3000 = PrinterModel(
        id: "r3000", name: "Epson Stylus Photo R3000", shortName: "R3000",
        driverHints: ["r3000"],
        queueHints: ["r3000"],
        defaultQueue: "EPSON_Epson_Stylus_Photo_R3000",
        mediaTypes: [
            MediaType(code: "27", name: "Ultra Premium Photo Paper Luster"),
            MediaType(code: "13", name: "Premium Photo Paper Glossy"),
            MediaType(code: "15", name: "Premium Photo Paper Semi-Gloss"),
            MediaType(code: "97", name: "Photo Paper Glossy"),
            MediaType(code: "1900", name: "Exhibition Fiber Paper"),
            MediaType(code: "14", name: "Ultra Premium Presentation Matte", matteBlack: true),
            MediaType(code: "12", name: "Premium Presentation Paper Matte", matteBlack: true),
            MediaType(code: "2", name: "Presentation Paper Matte", matteBlack: true, qualMax: "35", qualHigh: "35"),
            MediaType(code: "46", name: "Double-Sided Matte Paper", matteBlack: true),
            MediaType(code: "53", name: "Velvet Fine Art Paper", matteBlack: true, frontOnly: true),
            MediaType(code: "88", name: "UltraSmooth Fine Art Paper", matteBlack: true, frontOnly: true),
            MediaType(code: "17", name: "Watercolor Paper - Radiant White", matteBlack: true, frontOnly: true,
                      qualMax: "36", qualHigh: "36"),
            MediaType(code: "1904", name: "Hot Press Bright", matteBlack: true, frontOnly: true),
            MediaType(code: "1905", name: "Hot Press Natural", matteBlack: true, frontOnly: true),
            MediaType(code: "1902", name: "Cold Press Bright", matteBlack: true, frontOnly: true),
            MediaType(code: "1903", name: "Cold Press Natural", matteBlack: true, frontOnly: true),
            MediaType(code: "1901", name: "Exhibition Canvas Gloss"),
            MediaType(code: "1907", name: "Exhibition Canvas Satin"),
            MediaType(code: "1906", name: "Exhibition Canvas Matte", matteBlack: true, frontOnly: true),
        ],
        // The driver margin is 9 pt. Borderless (Retain Size) pages come from the PPD: the overshoot is
        // different for every sheet. frontFeed marks sheets the PPD has a "Front - FineArt" page for.
        sheets: [
            SheetSize(id: "4x6", label: "4 × 6", ppdName: "EPKG", epijSize: "74",
                      paperW: 288, paperH: 432, bleedW: 302.4, bleedH: 443.0, markScale: 0.5),
            SheetSize(id: "5x7", label: "5 × 7", ppdName: "EPPhotoPaper2L", epijSize: "76",
                      paperW: 360, paperH: 504.4, bleedW: 374.4, bleedH: 524.2, markScale: 0.5),
            SheetSize(id: "8x10", label: "8 × 10", ppdName: "EP8x10in", epijSize: "29",
                      paperW: 576, paperH: 720, bleedW: 590.4, bleedH: 739.8, markScale: 0.75),
            SheetSize(id: "letter", label: "8.5 × 11", ppdName: "Letter", epijSize: "4",
                      paperW: 612, paperH: 792, bleedW: 626.4, bleedH: 811.8, frontFeed: true, markScale: 0.75),
            SheetSize(id: "a4", label: "A4", ppdName: "A4", epijSize: "1",
                      paperW: 595.2, paperH: 841.8, bleedW: 609.6, bleedH: 861.6, frontFeed: true, markScale: 0.75),
            SheetSize(id: "11x14", label: "11 × 14", ppdName: "EP11x14", epijSize: "77",
                      paperW: 792, paperH: 1008, bleedW: 811.6, bleedH: 1029.2, frontFeed: true),
            SheetSize(id: "a3", label: "A3", ppdName: "A3", epijSize: "0",
                      paperW: 841.8, paperH: 1190.4, bleedW: 861.4, bleedH: 1211.6, frontFeed: true),
            SheetSize(id: "13x19", label: "13 × 19", ppdName: "EP13x19", epijSize: "10",
                      paperW: 932.4, paperH: 1369.0, bleedW: 952.0, bleedH: 1390.2, frontFeed: true),
        ],
        inks: [
            InkSpec(name: "Matte Black", rgb: (0.20, 0.20, 0.20), display: (0.42, 0.44, 0.47)),
            InkSpec(name: "Photo Black", rgb: (0.0, 0.0, 0.0), display: (0.13, 0.13, 0.14)),
            InkSpec(name: "Light Black", rgb: (0.60, 0.60, 0.60), display: (0.60, 0.60, 0.60)),
            InkSpec(name: "Light Light Black", rgb: (0.75, 0.75, 0.75), display: (0.78, 0.78, 0.78)),
            InkSpec(name: "Cyan", rgb: (0.0, 0.68, 0.94), display: (0.0, 0.68, 0.94)),
            InkSpec(name: "Vivid Magenta", rgb: (0.93, 0.0, 0.55), display: (0.93, 0.0, 0.55)),
            InkSpec(name: "Light Cyan", rgb: (0.56, 0.85, 0.97), display: (0.56, 0.85, 0.97)),
            InkSpec(name: "Vivid Light Magenta", rgb: (0.97, 0.68, 0.80), display: (0.97, 0.68, 0.80)),
            InkSpec(name: "Yellow", rgb: (1.0, 0.95, 0.0), display: (1.0, 0.95, 0.0)),
        ],
        profileFolder: "/Library/Printers/EPSON/InkjetPrinter2/ICCProfiles/SPR3000_A.profiles/Contents/Resources",
        defaultPaper: "SPR3000 Premium Luster.icc",
        hasFinishExtras: false,
        readsInkOverNetwork: false)
}

// MARK: - Print queues on this Mac

struct InstalledQueue: Identifiable {
    let id: String              // the CUPS queue name
    let driver: String          // the driver's model name, from the queue's PPD
    let connection: String      // "USB", "Network" or ""
    let model: PrinterModel?    // nil when the app does not support this printer
}

enum PrinterSetup {
    /// Every print queue on this Mac, supported printers first.
    static func queues() -> [InstalledQueue] {
        let devices = InkReader.shell("/usr/bin/lpstat", ["-v"]) ?? ""
        var result: [InstalledQueue] = []
        for line in devices.split(separator: "\n") {
            // "device for <queue>: <uri>"
            guard line.hasPrefix("device for "), let colon = line.range(of: ": ") else { continue }
            let name = String(line[line.index(line.startIndex, offsetBy: 11)..<colon.lowerBound])
            let uri = String(line[colon.upperBound...])
            let driver = driverName(queue: name)
            let connection = uri.hasPrefix("usb:") ? "USB" : (uri.contains("://") ? "Network" : "")
            result.append(InstalledQueue(id: name, driver: driver, connection: connection,
                                         model: PrinterModel.matching(driver: driver)))
        }
        return result.sorted { a, b in
            if (a.model != nil) != (b.model != nil) { return a.model != nil }
            return a.id.localizedCaseInsensitiveCompare(b.id) == .orderedAscending
        }
    }

    /// The driver's model name from the queue's PPD, or "" for driverless (AirPrint) queues without one.
    static func driverName(queue: String) -> String {
        let path = "/etc/cups/ppd/\(queue).ppd"
        guard let fh = FileHandle(forReadingAtPath: path) else { return "" }
        defer { try? fh.close() }
        guard let data = try? fh.read(upToCount: 16384),
              let head = String(data: data, encoding: .isoLatin1) else { return "" }
        var nick = ""
        for line in head.components(separatedBy: "\n") {
            for key in ["*ModelName:", "*NickName:"] where line.hasPrefix(key) {
                let v = line.dropFirst(key.count).trimmingCharacters(in: CharacterSet(charactersIn: " \"\r"))
                if key == "*ModelName:" { return v }
                nick = v
            }
        }
        return nick
    }
}
