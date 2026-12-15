import Foundation

// MARK: - Build configuration

/// The printers this app knows how to drive. One is chosen when the app is built (build.sh --printer).
enum PrinterModel: String, CaseIterable {
    case p900, et8550
}

/// Settings baked into Info.plist by build.sh, so one source tree builds an app per printer.
/// Without them (an older Info.plist, or `swift run`) the app is the original P900 build.
enum AppConfig {
    private static let info = Bundle.main.infoDictionary ?? [:]
    private static func string(_ key: String) -> String? {
        (info[key] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// PRINT_STUDIO_PRINTER overrides the built-in choice, for trying the other printer without a rebuild.
    static let printer: PrinterModel = {
        let raw = ProcessInfo.processInfo.environment["PRINT_STUDIO_PRINTER"] ?? string("PrintStudioPrinter")
        return raw.flatMap { PrinterModel(rawValue: $0.lowercased()) } ?? .p900
    }()
    static let appName = string("CFBundleName") ?? "Kalina Print Studio"
    /// Folder name under Application Support (settings data, inbox) and the temporary folder.
    static let dataFolder = string("PrintStudioDataFolder") ?? "P900Print"
    /// Folder name under Pictures for the print history copies.
    static let historyFolder = string("PrintStudioHistoryFolder") ?? "P900 Print History"
}

// MARK: - Driver constants (taken from each printer's installed Epson PPD)

struct MediaType: Identifiable, Hashable {
    let code: String
    let name: String
    var id: String { code }
}

/// Everything that differs between printers. Each value switches on the printer the app was built for.
enum Printer {
    static var current: PrinterModel { AppConfig.printer }

    /// Short model name used in messages: "P900", "ET-8550".
    static var model: String {
        switch current {
        case .p900: return "P900"
        case .et8550: return "ET-8550"
        }
    }

    /// Full name for headings.
    static var fullName: String {
        switch current {
        case .p900: return "EPSON SC-P900"
        case .et8550: return "EPSON ET-8550"
        }
    }

    static var defaultQueue: String {
        switch current {
        case .p900: return "EPSON_SC_P900_Series"
        case .et8550: return "EPSON_ET_8550_Series"
        }
    }

    /// Text that identifies this printer's CUPS queue when the saved name is gone.
    static var queueMatch: String {
        switch current {
        case .p900: return "p900"
        case .et8550: return "8550"
        }
    }

    /// EPIJ_Medi codes from the printer's PPD.
    static var mediaTypes: [MediaType] {
        switch current {
        case .p900: return [
            MediaType(code: "183", name: "Fine Art Matte"),
            MediaType(code: "27", name: "Ultra Premium Photo Paper Luster"),
            MediaType(code: "157", name: "Baryta"),
            MediaType(code: "13", name: "Premium Photo Paper Glossy"),
            MediaType(code: "15", name: "Premium Photo Paper Semigloss"),
            MediaType(code: "145", name: "Photo Paper Glossy"),
            MediaType(code: "53", name: "Velvet Fine Art Paper"),
            MediaType(code: "88", name: "UltraSmooth Fine Art Paper"),
            MediaType(code: "17", name: "Watercolor Paper Radiant White"),
            MediaType(code: "181", name: "Washi"),
            MediaType(code: "14", name: "Ultra Premium Presentation Paper Matte"),
            MediaType(code: "2", name: "Presentation Paper Matte"),
            MediaType(code: "153", name: "Canvas Satin"),
            MediaType(code: "155", name: "Canvas Matte"),
            MediaType(code: "106", name: "Proofing Paper White Semimatte"),
        ]
        case .et8550: return [
            // Photo papers first. The ET-8550 driver has no luster or baryta setting.
            MediaType(code: "13", name: "Epson Premium Glossy"),
            MediaType(code: "15", name: "Epson Premium Semigloss"),
            MediaType(code: "92", name: "Epson Ultra Glossy"),
            MediaType(code: "145", name: "Photo Paper Glossy"),
            MediaType(code: "53", name: "Velvet Fine Art Paper"),
            MediaType(code: "12", name: "Epson Matte"),
            MediaType(code: "2", name: "Epson Photo Quality Ink Jet"),
            MediaType(code: "159", name: "Thick paper 1 (0.8 mm)"),
            MediaType(code: "160", name: "Thick paper 2 (1.3 mm)"),
            MediaType(code: "0", name: "Plain paper"),
        ]
        }
    }

    static func mediaName(_ code: String) -> String {
        mediaTypes.first(where: { $0.code == code })?.name ?? "Media \(code)"
    }

    /// The driver's smallest white edge outside borderless, for notes: ", at least 3 mm".
    static var marginNote: String { ", at least 3 mm (the printer's margin)" }

    /// Pixels per inch the image is resampled to before color conversion.
    static let targetPPI: Double = 360

    /// Sheet sizes the driver can print. Which of them show in the app is a setting (Sheet > Edit).
    static var sheets: [SheetSize] {
        switch current {
        case .p900: return [
            // The P900's original four sizes show in every region, and A4 and A3 start hidden, so its
            // Sheet picker is unchanged until they are turned on in Sheet > Edit.
            SheetSize(id: "4x6", label: "4 × 6", metricLabel: "10 × 15 cm", ppdName: "EPKG", epijSize: "74",
                      paperW: 288, paperH: 432, margin: 8.4, markScale: 0.5),
            SheetSize(id: "letter", label: "8.5 × 11", metricLabel: "Letter", ppdName: "Letter", epijSize: "4",
                      paperW: 612, paperH: 792, margin: 8.4, markScale: 0.75),
            SheetSize(id: "a4", label: "A4", ppdName: "A4", epijSize: "1",
                      paperW: 595.2, paperH: 841.8, margin: 8.4, markScale: 0.75, shownIn: .none),
            SheetSize(id: "a3", label: "A3", ppdName: "A3", epijSize: "0",
                      paperW: 841.8, paperH: 1190.6, margin: 8.4, shownIn: .none),
            SheetSize(id: "13x19", label: "13 × 19", metricLabel: "33 × 48 cm", ppdName: "EP13x19", epijSize: "10",
                      paperW: 932.6, paperH: 1369.2, margin: 8.4),
            SheetSize(id: "17x22", label: "17 × 22", metricLabel: "43 × 56 cm", ppdName: "EPUS_C", epijSize: "37",
                      paperW: 1224, paperH: 1584, margin: 8.4),
        ]
        case .et8550: return [
            // Metric names are the driver's own ("10 x 15 cm (4 x 6 in)"), or the size rounded to a centimeter.
            // Which sizes show at first depends on the Mac's region; Sheet > Edit changes it.
            SheetSize(id: "4x6", label: "4 × 6", metricLabel: "10 × 15 cm", ppdName: "EPKG", epijSize: "74",
                      paperW: 288, paperH: 432, margin: 8.4, markScale: 0.5, rearSlot: false),
            SheetSize(id: "5x7", label: "5 × 7", metricLabel: "13 × 18 cm", ppdName: "EPPhotoPaper2L", epijSize: "76",
                      paperW: 360, paperH: 504.4, margin: 8.4, markScale: 0.6, rearSlot: false),
            SheetSize(id: "8x10", label: "8 × 10", metricLabel: "20 × 25 cm", ppdName: "EP8x10in", epijSize: "29",
                      paperW: 576, paperH: 720, margin: 8.4, markScale: 0.75, shownIn: .imperial),
            SheetSize(id: "letter", label: "8.5 × 11", metricLabel: "Letter", ppdName: "Letter", epijSize: "4",
                      paperW: 612, paperH: 792, margin: 8.4, markScale: 0.75, shownIn: .imperial),
            SheetSize(id: "a4", label: "A4", ppdName: "A4", epijSize: "1",
                      paperW: 595.2, paperH: 841.8, margin: 8.4, markScale: 0.75, shownIn: .metric),
            // The driver only knows these as custom sizes: no borderless version.
            SheetSize(id: "11x14", label: "11 × 14", metricLabel: "28 × 36 cm", ppdName: nil, epijSize: nil,
                      paperW: 792, paperH: 1008, margin: 8.4, borderless: false, shownIn: .imperial),
            SheetSize(id: "a3", label: "A3", ppdName: "A3", epijSize: "0",
                      paperW: 841.8, paperH: 1190.6, margin: 8.4, shownIn: .metric),
            SheetSize(id: "12x18", label: "12 × 18", metricLabel: "30 × 46 cm", ppdName: nil, epijSize: nil,
                      paperW: 864, paperH: 1296, margin: 8.4, borderless: false, shownIn: .imperial),
            // The ET-8550 driver calls this size A3+.
            SheetSize(id: "13x19", label: "13 × 19", metricLabel: "A3+", ppdName: "EP13x19", epijSize: "10",
                      paperW: 932.6, paperH: 1369.2, margin: 8.4),
        ]
        }
    }

    /// How much bigger than the paper a borderless page is drawn, on every side, points.
    /// The P900's "Borderless, Retain Size" pages are 14 pt larger. The ET-8550 driver enlarges the
    /// page itself (its .NMgn sizes), so there the canvas is just the paper.
    static var borderlessExtra: Double {
        switch current {
        case .p900: return 14
        case .et8550: return 0
        }
    }

    /// Paper feeds to choose from. Empty when the printer has one sheet path and nothing to pick.
    static var feeds: [PaperFeed] {
        switch current {
        case .p900: return []
        case .et8550: return PaperFeed.allCases
        }
    }

    /// Per-paper switches shown under Extras.
    static var extras: [PaperExtra] {
        switch current {
        case .p900: return [.overcoat, .glossSmooth, .bottomEdge, .highSpeed]
        case .et8550: return [.thickPaper, .highSpeed]
        }
    }

    static var extrasNote: String {
        switch current {
        case .p900: return "These change how much ink goes down, so a custom profile may match a little less closely. Off by default."
        case .et8550: return "Turn on Thick paper if heavy sheets come out scuffed. Turning High speed off is slower but can look a little smoother."
        }
    }

    /// Where Epson's own profiles for this printer are installed with the driver.
    static var epsonProfileFolder: String {
        switch current {
        case .p900: return "/Library/Printers/EPSON/InkjetPrinter2/ICCProfiles/EP2010HK2.profiles/Contents/Resources"
        case .et8550: return "/Library/Printers/EPSON/InkjetPrinter2/ICCProfiles/EP2006PM1.profiles/Contents/Resources"
        }
    }

    /// The paper picked when nothing else has been chosen yet.
    static var defaultProfile: String {
        switch current {
        case .p900: return "cifa_p900_ragphot310_m_bk.icc"
        case .et8550: return "EPSON ET-8550 L8180 Series Premium Glossy.icc"
        }
    }

    /// Words in a profile file name that mark it as made for another printer, so it starts hidden.
    static var otherPrinterHints: [String] {
        switch current {
        case .p900: return ["8550", "et-8"]
        case .et8550: return ["p900", "p700", "p800", "p600", "p400", "sc-p"]
        }
    }

    /// Whether to refuse queues that don't use Epson's driver. An AirPrint queue for the same printer
    /// ignores the media, quality and color options. Only the ET-8550 build checks, to leave the P900 as it was.
    static var requiresEpsonDriver: Bool { current == .et8550 }

    /// Rear Paper Feed Slot pages keep a 20 mm margin at the bottom (the PPD's ManuFeedBM20mm sizes).
    static let rearSlotBottomMargin: Double = 56.6

    /// True when the queue uses Epson's own driver rather than AirPrint.
    static func queueUsesEpsonDriver(_ queue: String) -> Bool {
        let ppd = "/etc/cups/ppd/\(queue).ppd"
        guard let text = try? String(contentsOfFile: ppd, encoding: .isoLatin1) else { return false }
        return text.contains("*OpenUI *EPIJ_Medi")
    }

    // MARK: Driver options

    /// The lp options for a job: page size, paper path, media, quality, with the driver's color management off.
    static func driverOptions(sheet: SheetSize, bleed: Bool, mediaCode: String,
                              driver: DriverSettings) -> [(String, String)] {
        switch current {
        case .p900:
            // Front - Thick is the front feed path for thick fine art paper (Epson: paper over 0.5 mm).
            let name = sheet.ppdName ?? "Letter"
            let pageSize: String
            let source: String
            if driver.frontFeed {
                pageSize = name + (bleed ? ".SheetNMgnRet" : ".SheetMax")
                source = bleed ? "41" : "31"   // 41 = Front - Thick, Borderless Retain Size; 31 = Front - Thick
            } else {
                pageSize = bleed ? name + ".4SideNMgnRet" : name
                source = bleed ? "40" : "2"    // 40 = Sheet, Borderless Retain Size; 2 = Sheet
            }
            var options: [(String, String)] = [
                ("PageSize", pageSize),
                ("EPIJ_Size", sheet.epijSize ?? ""),
                ("EPIJ_PSrc", source),
                ("EPIJ_Medi", mediaCode),
                ("EPIJ_Ink_", "1"),                         // EPSON PrecisionDot
                ("EPIJ_Mode", "3"),                         // Advanced
                ("EPIJ_CMat", "3"),                         // Off (No Color Management)
                ("EPIJ_PrntMode", driver.quality.prtMode),  // Max Quality = 4, High Quality = 3
                ("EPIJ_Qual", driver.quality.qual),         // SuperPhoto 5760 dpi = 52, Photo 1440 dpi = 36
                ("EPIJ_Bi_D", driver.highSpeed ? "1" : "0"), // High Speed (bidirectional)
                ("EPIJ_FDet", "1"),                         // Finest Detail on
                ("print-scaling", "none"),
            ]
            if driver.overcoat { options.append(("EPIJ_OvCt", "1")) }      // Black Enhance Overcoat
            if driver.glossSmooth { options.append(("EPIJ_AnGl", "1")) }   // Gloss Smoothing
            if driver.bottomEdge { options.append(("EPIJ_BEQP", "1")) }    // Bottom Edge Print Quality Priority
            return options

        case .et8550:
            let rearSlot = driver.feed == .rearSlot
            let pageSize: String
            if let name = sheet.ppdName {
                pageSize = bleed ? name + ".NMgn" : (rearSlot ? name + ".ManuFeedBM20mm" : name)
            } else {
                pageSize = "Custom.\(Int(sheet.paperW.rounded()))x\(Int(sheet.paperH.rounded()))"
            }
            // Page Setup: 2 = Standard, 3 = Borderless, 76 = Rear Paper Feed Slot
            let pageSetup = rearSlot ? "76" : (bleed ? "3" : "2")
            var options: [(String, String)] = [
                ("PageSize", pageSize),
                ("EPIJ_PSrc", pageSetup),
                ("EPIJ_FdSo", driver.feed.feedSource),
                ("EPIJ_Medi", mediaCode),
                ("EPIJ_Ink_", "1"),                                // Color
                ("EPIJ_Mode", "3"),                                // Custom (not Automatic)
                ("EPIJ_CMat", "3"),                                // Off (No Color Adjustment)
                ("EPIJ_Qual", driver.quality.qual),                // Best Quality = 307, High Quality = 306
                ("Resolution", "720x720dpi"),                      // the PPD's 360 dpi default is too coarse for photos
                ("EPIJ_OPT_Bi_D", driver.highSpeed ? "1" : "0"),   // Bidirectional printing
                ("EPIJ_PGEx", driver.thickPaper ? "1" : "0"),      // Thick paper and envelopes
                ("print-scaling", "none"),
            ]
            if let size = sheet.epijSize { options.insert(("EPIJ_Size", size), at: 1) }
            return options
        }
    }
}

// MARK: - Sheet sizes

struct SheetSize: Identifiable {
    /// Which Macs show a size in the Sheet picker before the list is changed in Sheet > Edit.
    enum ShownIn { case all, metric, imperial, none }

    let id: String
    let label: String           // name in inches, or the ISO name (A4)
    var metricLabel: String? = nil   // name when Units is cm; nil when it's the same
    let ppdName: String?    // PageSize value in the PPD; nil for sizes the driver only knows as custom
    let epijSize: String?   // EPIJ_Size value; nil for custom sizes
    let paperW: Double      // points, portrait
    let paperH: Double
    let margin: Double      // driver margin on every side, points
    var markScale: Double = 1   // crop mark size relative to the standard marks; smaller sheets get smaller marks
    var borderless = true       // the driver has a borderless version of this size
    var rearSlot = true         // ET-8550: the driver allows the Rear Paper Feed Slot for this size
    var shownIn: ShownIn = .all

    /// Set from the Units switch (AppState.useCM), so names and sizes read in the units on screen.
    static var metric = false

    /// Whether this Mac's region uses metric, for the first list of sizes and the first Units choice.
    static var regionIsMetric: Bool { Locale.current.measurementSystem != .us }

    /// The size a new print starts on: A4 on a metric Mac when the printer has it, 8.5 × 11 otherwise.
    static var startID: String {
        regionIsMetric && all.contains(where: { $0.id == "a4" && $0.shownByDefault }) ? "a4" : "letter"
    }

    /// The name to show: "10 × 15 cm" or "4 × 6", following the Units switch.
    var name: String { SheetSize.metric ? (metricLabel ?? label) : label }

    var shownByDefault: Bool {
        switch shownIn {
        case .all: return true
        case .metric: return SheetSize.regionIsMetric
        case .imperial: return !SheetSize.regionIsMetric
        case .none: return false
        }
    }

    /// Paper size for lists, in the units on screen: "210 × 297 mm" or "8.3 × 11.7 in".
    var dimensions: String {
        let metric = SheetSize.metric
        func f(_ pt: Double) -> String {
            if metric { return String(Int((pt / 72 * 25.4).rounded())) }
            let v = (pt / 72 * 10).rounded() / 10
            return v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
        }
        return "\(f(paperW)) × \(f(paperH)) \(metric ? "mm" : "in")"
    }

    var bleedW: Double { paperW + 2 * Printer.borderlessExtra }
    var bleedH: Double { paperH + 2 * Printer.borderlessExtra }

    /// Every size this printer's driver can print, shown or not.
    static var all: [SheetSize] { Printer.sheets }
}

// MARK: - Paper feed

/// Where the sheet goes into the printer (ET-8550). Codes are EPIJ_FdSo values, except the rear slot,
/// which the driver selects through Page Setup (EPIJ_PSrc 76).
enum PaperFeed: String, CaseIterable, Identifiable {
    case auto, cassette1, cassette2, rearFeeder, rearSlot
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "Auto"
        case .cassette1: return "Cassette 1"
        case .cassette2: return "Cassette 2"
        case .rearFeeder: return "Rear feeder"
        case .rearSlot: return "Rear slot"
        }
    }
    var note: String {
        switch self {
        case .auto: return "The printer picks the tray loaded with this size."
        case .cassette1: return "Front photo cassette. Print side down."
        case .cassette2: return "Front main cassette. Print side down."
        case .rearFeeder: return "Rear paper feeder. Print side facing you."
        case .rearSlot: return "One thick sheet at a time (up to 1.3 mm). No borderless, 20 mm bottom margin."
        }
    }
    var feedSource: String {
        switch self {
        case .auto: return "11"
        case .cassette1: return "2"
        case .cassette2: return "3"
        case .rearFeeder, .rearSlot: return "0"
        }
    }
}

// MARK: - Per-paper switches

enum PaperExtra: String, Identifiable {
    case overcoat, glossSmooth, bottomEdge, thickPaper, highSpeed
    var id: String { rawValue }
    var label: String {
        switch self {
        case .overcoat: return "Black Enhance Overcoat"
        case .glossSmooth: return "Gloss Smoothing"
        case .bottomEdge: return "Bottom edge quality priority"
        case .thickPaper: return "Thick paper (raises the print head)"
        case .highSpeed: return "High speed (prints both directions)"
        }
    }
    var key: WritableKeyPath<PaperOverride, Bool?> {
        switch self {
        case .overcoat: return \.overcoat
        case .glossSmooth: return \.glossSmooth
        case .bottomEdge: return \.bottomEdge
        case .thickPaper: return \.thickPaper
        case .highSpeed: return \.highSpeed
        }
    }
    /// High speed is on unless turned off; everything else is off unless turned on.
    var defaultValue: Bool { self == .highSpeed }
}

// MARK: - Job settings for the driver

enum PrintQuality: String, CaseIterable {
    case high, max
    var label: String {
        switch Printer.current {
        case .p900: return self == .max ? "Max Quality" : "High Quality"
        case .et8550: return self == .max ? "Best Quality" : "High Quality"
        }
    }
    /// P900 only: EPIJ_PrntMode.
    var prtMode: String { self == .max ? "4" : "3" }
    /// EPIJ_Qual.
    var qual: String {
        switch Printer.current {
        case .p900: return self == .max ? "52" : "36"
        case .et8550: return self == .max ? "307" : "306"
        }
    }
    var note: String {
        switch Printer.current {
        case .p900: return self == .max ? "5760 dpi · best for final prints" : "1440 dpi · fast, still photo quality"
        case .et8550: return self == .max ? "Best · slowest, for final prints" : "High · faster, still photo quality"
        }
    }
}

/// Printer-side settings that travel with a job (everything the driver needs besides the page and media).
struct DriverSettings {
    var quality: PrintQuality = .max
    var highSpeed = true
    // P900
    var frontFeed = false
    var overcoat = false
    var glossSmooth = false
    var bottomEdge = false
    // ET-8550
    var feed: PaperFeed = .auto
    var thickPaper = false

    /// Bottom margin the layout must keep clear for this feed, points.
    var bottomMargin: Double { feed == .rearSlot ? Printer.rearSlotBottomMargin : 0 }

    /// Explains why this sheet, feed and layout can't print together, or nil when they can.
    func problem(sheet: SheetSize, borderless: Bool) -> String? {
        if feed == .rearSlot && !sheet.rearSlot {
            return "The rear slot can't take \(sheet.name) sheets. Pick another feed."
        }
        if borderless && feed == .rearSlot {
            return "Borderless isn't available from the rear slot. Pick another feed or layout."
        }
        if borderless && !sheet.borderless {
            return "The \(Printer.model) driver has no borderless \(sheet.name). Use Fit or Custom instead."
        }
        return nil
    }
}
