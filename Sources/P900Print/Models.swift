import Foundation
import CoreGraphics

// MARK: - Epson Stylus Photo R3000 driver constants
// Codes come from the installed PPD (EPSON SP R3000 Series, version 12.62). The rules about which
// media goes with which feed path, black ink and resolution come from the driver's own constraint
// table (InkjetPrinter2/Machine/EP10P0801A.data/Contents/Resources/PDEData.dat).

struct MediaType: Identifiable, Hashable {
    let code: String
    let name: String
    /// The driver allows exactly one black ink per media type: Matte Black or Photo Black.
    var matteBlack: Bool = false
    /// Fine art media is refused on the rear sheet feeder and has to go through the front fine art path.
    var frontOnly: Bool = false
    /// EPIJ_Qual for the app's Max Quality and High Quality. Most media take SuperPhoto 5760 (52) and
    /// Photo 1440 (36); a few only take one resolution.
    var qualMax: String = "52"
    var qualHigh: String = "36"
    var id: String { code }
}

enum Printer {
    static let modelName = "Epson Stylus Photo R3000"
    static let defaultQueue = "EPSON_Epson_Stylus_Photo_R3000"
    /// A queue name containing any of these is taken to be the R3000.
    static let queueHints = ["r3000"]

    /// EPIJ_Medi codes from the R3000 PPD.
    static let mediaTypes: [MediaType] = [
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
    ]

    static func media(_ code: String) -> MediaType? {
        mediaTypes.first(where: { $0.code == code })
    }

    static func mediaName(_ code: String) -> String {
        media(code)?.name ?? "Media \(code)"
    }

    /// What the driver will do with this media type, for the line under the paper menu.
    static func mediaSummary(_ code: String) -> String {
        guard let m = media(code) else { return "Media \(code)" }
        return m.name + (m.matteBlack ? " · Matte Black" : " · Photo Black") + (m.frontOnly ? " · front fine art feed" : "")
    }

    /// Pixels per inch the image is resampled to before color conversion.
    static let targetPPI: Double = 360
}

// MARK: - Sheet sizes

struct SheetSize: Identifiable {
    let id: String
    let label: String
    let ppdName: String     // PageSize value in the PPD
    let epijSize: String    // EPIJ_Size value
    let paperW: Double      // points, portrait
    let paperH: Double
    /// The "Borderless (Retain Size)" page for this sheet, from the PPD. On the R3000 the overshoot
    /// is different for every sheet and not the same in both directions, so it is stored, not computed.
    let bleedW: Double
    let bleedH: Double
    /// True when the PPD has a "Front - FineArt" page for this sheet. Small sheets do not.
    var frontFeed: Bool = false
    var margin: Double = 9  // driver margin on every side, points (ImageableArea in the PPD)
    var markScale: Double = 1   // crop mark size relative to the standard marks; smaller sheets get smaller marks

    static let all: [SheetSize] = [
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
    ]
}

// MARK: - Simple enums

enum LayoutMode: String, CaseIterable, Identifiable {
    case fit, bleed, custom, half
    var id: String { rawValue }
    var label: String {
        switch self {
        case .fit: return "Fit"
        case .bleed: return "Full bleed"
        case .custom: return "Custom"
        case .half: return "Half sheet"
        }
    }
}

enum PaperOrientation: String, CaseIterable, Identifiable {
    case auto, portrait, landscape
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "Auto"
        case .portrait: return "Portrait"
        case .landscape: return "Landscape"
        }
    }
}

enum Intent: String, CaseIterable, Identifiable {
    case relative, perceptual, saturation, absolute
    var id: String { rawValue }
    var label: String {
        switch self {
        case .relative: return "Relative Colorimetric"
        case .perceptual: return "Perceptual"
        case .saturation: return "Saturation"
        case .absolute: return "Absolute Colorimetric"
        }
    }
    /// Little CMS intent codes.
    var cmsCode: Int {
        switch self {
        case .perceptual: return 0
        case .relative: return 1
        case .saturation: return 2
        case .absolute: return 3
        }
    }
}

enum HAlign: String, CaseIterable, Identifiable {
    case left, center, right
    var id: String { rawValue }
    var label: String {
        switch self {
        case .left: return "Left"
        case .center: return "Center"
        case .right: return "Right"
        }
    }
    var factor: Double {
        switch self {
        case .left: return 0
        case .center: return 0.5
        case .right: return 1
        }
    }
}

enum VAlign: String, CaseIterable, Identifiable {
    case top, middle, bottom
    var id: String { rawValue }
    var label: String {
        switch self {
        case .top: return "Top"
        case .middle: return "Middle"
        case .bottom: return "Bottom"
        }
    }
    /// Page coordinates have the origin at the bottom, so top is 1.
    var factor: Double {
        switch self {
        case .top: return 1
        case .middle: return 0.5
        case .bottom: return 0
        }
    }
}

enum HalfPosition: String, CaseIterable, Identifiable {
    case top, bottom, left, right
    var id: String { rawValue }
    var label: String {
        switch self {
        case .top: return "Top"
        case .bottom: return "Bottom"
        case .left: return "Left"
        case .right: return "Right"
        }
    }
}

// MARK: - Crop marks

enum CropMarks {
    static let baseOffset: Double = 4.5     // gap between the image corner and the mark, points
    static let baseLength: Double = 18      // length of each mark, points

    /// How far the marks reach out from the trim corner, points. `scale` comes from the sheet size.
    static func extent(scale: Double) -> Double { (baseOffset + baseLength) * scale }

    /// Eight short line segments, two at every corner of the image, outside the image.
    static func segments(for r: CGRect, scale: Double = 1) -> [(CGPoint, CGPoint)] {
        let o = CGFloat(baseOffset * scale)
        let l = CGFloat(baseLength * scale)
        var segs: [(CGPoint, CGPoint)] = []
        for (cx, dx) in [(r.minX, CGFloat(-1)), (r.maxX, CGFloat(1))] {
            for (cy, dy) in [(r.minY, CGFloat(-1)), (r.maxY, CGFloat(1))] {
                segs.append((CGPoint(x: cx + dx * o, y: cy), CGPoint(x: cx + dx * (o + l), y: cy)))
                segs.append((CGPoint(x: cx, y: cy + dy * o), CGPoint(x: cx, y: cy + dy * (o + l))))
            }
        }
        return segs
    }
}

// MARK: - Layout

struct LayoutResult {
    var canvasW: Double     // physical page sent to the printer (portrait), points
    var canvasH: Double
    var pageW: Double       // the page as you hold it (swapped when landscape)
    var pageH: Double
    var landscape: Bool
    var bleed: Bool
    var margin: Double
    var rect: CGRect        // where the image goes, in page coordinates, origin bottom-left
    var trim: CGRect        // the image plus its white border; crop marks sit at the corners of this
    var otherCell: CGRect?  // the free half in half-sheet mode
    var cropMarks: Bool
    var markScale: Double   // crop mark size for this sheet
    var halfMaxLong: Double? = nil  // half-sheet mode: longest photo edge that fits the half, points
}

enum LayoutEngine {
    /// Gap kept between the two prints in half-sheet mode, points.
    /// Largest white border around the photo, inches.
    static let maxBorderInches: Double = 0.5
    static let halfGap: Double = 36            // 0.5 in

    /// Gap between the two prints when crop marks are on: room for both prints' marks, never under 0.5 in.
    static func halfGapWithMarks(markScale: Double) -> Double {
        max(halfGap, 2 * CropMarks.extent(scale: markScale) + 12)
    }

    static func compute(sheet: SheetSize,
                        mode: LayoutMode,
                        orientation: PaperOrientation,
                        pixels: CGSize,
                        dpi: Double,
                        borderInches: Double,
                        customScale: Double,
                        hAlign: HAlign,
                        vAlign: VAlign,
                        half: HalfPosition,
                        cropMarks: Bool,
                        halfLongInches: Double = 0) -> LayoutResult {
        let pw = max(Double(pixels.width), 1)
        let ph = max(Double(pixels.height), 1)
        let aspect = pw / ph
        let useDPI = dpi > 1 ? dpi : 300

        let landscape: Bool
        switch orientation {
        case .auto: landscape = (mode == .half) ? false : (pw >= ph)
        case .portrait: landscape = false
        case .landscape: landscape = true
        }

        let bleed = (mode == .bleed)
        let marks = cropMarks && !bleed
        let markInset = marks ? CropMarks.extent(scale: sheet.markScale) : 0

        let canvasW = bleed ? sheet.bleedW : sheet.paperW
        let canvasH = bleed ? sheet.bleedH : sheet.paperH
        let pageW = landscape ? canvasH : canvasW
        let pageH = landscape ? canvasW : canvasH

        var rect: CGRect
        var other: CGRect? = nil
        var halfMaxLong: Double? = nil
        let b = bleed ? 0 : min(max(borderInches, 0), maxBorderInches) * 72   // white border around the photo, points

        switch mode {
        case .fit:
            let m = sheet.margin + markInset + b
            let avail = CGRect(x: m, y: m, width: max(pageW - 2 * m, 1), height: max(pageH - 2 * m, 1))
            var w = Double(avail.width)
            var h = w / aspect
            if h > Double(avail.height) {
                h = Double(avail.height)
                w = h * aspect
            }
            rect = place(w, h, in: avail, hAlign: hAlign, vAlign: vAlign)

        case .bleed:
            var w = pageW
            var h = w / aspect
            if h < pageH {
                h = pageH
                w = h * aspect
            }
            rect = CGRect(x: (pageW - w) / 2, y: (pageH - h) / 2, width: w, height: h)

        case .custom:
            let w = pw / useDPI * 72 * max(customScale, 0.01)
            let h = ph / useDPI * 72 * max(customScale, 0.01)
            let m = sheet.margin + markInset
            let avail = CGRect(x: m, y: m, width: pageW - 2 * m, height: pageH - 2 * m)
            let t = place(w + 2 * b, h + 2 * b, in: avail, hAlign: hAlign, vAlign: vAlign)
            rect = t.insetBy(dx: CGFloat(b), dy: CGFloat(b))

        case .half:
            let gap = marks ? halfGapWithMarks(markScale: sheet.markScale) : halfGap
            let m = sheet.margin + markInset
            let area = CGRect(x: m, y: m, width: max(pageW - 2 * m, 1), height: max(pageH - 2 * m, 1))
            let cellH = max((Double(area.height) - gap) / 2, 1)
            let cellW = max((Double(area.width) - gap) / 2, 1)
            let cell: CGRect
            var ha = HAlign.center
            var va = VAlign.middle
            switch half {
            case .top:
                cell = CGRect(x: area.minX, y: area.maxY - cellH, width: area.width, height: cellH)
                other = CGRect(x: area.minX, y: area.minY, width: area.width, height: cellH)
                va = .top
            case .bottom:
                cell = CGRect(x: area.minX, y: area.minY, width: area.width, height: cellH)
                other = CGRect(x: area.minX, y: area.maxY - cellH, width: area.width, height: cellH)
                va = .bottom
            case .left:
                cell = CGRect(x: area.minX, y: area.minY, width: cellW, height: area.height)
                other = CGRect(x: area.maxX - cellW, y: area.minY, width: cellW, height: area.height)
                ha = .left
            case .right:
                cell = CGRect(x: area.maxX - cellW, y: area.minY, width: cellW, height: area.height)
                other = CGRect(x: area.minX, y: area.minY, width: cellW, height: area.height)
                ha = .right
            }
            let inner = cell.insetBy(dx: CGFloat(b), dy: CGFloat(b))
            var w = Double(inner.width)
            var h = w / aspect
            if h > Double(inner.height) {
                h = Double(inner.height)
                w = h * aspect
            }
            // 0 fills the half. A chosen size sets the photo's long edge, never bigger than the half holds.
            halfMaxLong = max(w, h)
            if halfLongInches > 0 {
                let k = min(halfLongInches * 72 / max(w, h), 1)
                w *= k
                h *= k
            }
            rect = place(w, h, in: inner, hAlign: ha, vAlign: va)
        }

        return LayoutResult(canvasW: canvasW, canvasH: canvasH, pageW: pageW, pageH: pageH,
                            landscape: landscape, bleed: bleed, margin: sheet.margin,
                            rect: rect, trim: rect.insetBy(dx: CGFloat(-b), dy: CGFloat(-b)),
                            otherCell: other, cropMarks: marks, markScale: sheet.markScale,
                            halfMaxLong: halfMaxLong)
    }

    /// Puts a w x h box inside avail using the alignment. If the box is bigger than the space, it is centered.
    private static func place(_ w: Double, _ h: Double, in avail: CGRect,
                              hAlign: HAlign, vAlign: VAlign) -> CGRect {
        let slackX = Double(avail.width) - w
        let slackY = Double(avail.height) - h
        let x = slackX >= 0 ? Double(avail.minX) + slackX * hAlign.factor : Double(avail.minX) + slackX / 2
        let y = slackY >= 0 ? Double(avail.minY) + slackY * vAlign.factor : Double(avail.minY) + slackY / 2
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

// MARK: - Papers

struct PaperPreset: Identifiable, Hashable {
    let id: String          // profile file name
    var name: String
    var url: URL
    var mediaCode: String
    var hidden: Bool
}

struct PaperOverride: Codable {
    var mediaCode: String?
    var hidden: Bool?
    var highSpeed: Bool?     // bidirectional printing (driver default in this app: on)
}

enum PaperCatalog {
    static func displayName(for file: String) -> String {
        let base = (file as NSString).deletingPathExtension
        // Epson's own R3000 profiles: "SPR3000 Premium Luster" (installed with the driver) and
        // "Epson_SPR3000_Hot_Press_Bright_v1" (the Signature Worthy / Legacy downloads).
        for prefix in ["Epson_SPR3000_", "EPSON_SPR3000_", "SPR3000 Epson ", "SPR3000 "] where base.hasPrefix(prefix) {
            var rest = String(base.dropFirst(prefix.count)).replacingOccurrences(of: "_", with: " ")
            if rest.hasSuffix(" v1") { rest = String(rest.dropLast(3)) }
            return "Epson " + rest
        }
        return base.replacingOccurrences(of: "_", with: " ")
    }

    /// Print history stores the paper name, so records saved under an older, longer name
    /// are renamed on load. That keeps one paper from being counted as two.
    static func currentName(_ saved: String) -> String {
        saved
    }

    static func splitCamel(_ s: String) -> String {
        var out = ""
        for (i, ch) in s.enumerated() {
            if i > 0, ch.isUppercase, let last = out.last, last != " ", last != "-" {
                out.append(" ")
            }
            out.append(ch)
        }
        return out
    }

    /// First guess at the Epson media type for a profile. Editable in the app (Edit… next to the paper menu).
    /// Epson's own R3000 profiles are matched by name. Other makers go through makerMedia, then a guess
    /// by paper type. Worth checking, because on the R3000 the media type also decides the black ink
    /// and whether the sheet has to go through the front fine art feed.
    static func guessMedia(for file: String) -> String {
        let n = file.lowercased().filter { $0.isLetter || $0.isNumber }
        func has(_ k: String) -> Bool { n.contains(k) }

        // Epson's own papers.
        if has("hotpressbright") { return "1904" }
        if has("hotpressnatural") { return "1905" }
        if has("coldpressbright") { return "1902" }
        if has("coldpressnatural") { return "1903" }
        if has("exhibitionfiber") { return "1900" }
        if has("exhibitioncanvasmatte") || has("canvasmatte") { return "1906" }
        if has("exhibitioncanvasgloss") || has("canvasgloss") { return "1901" }
        if has("exhibitioncanvassatin") || has("canvassatin") { return "1907" }
        if has("velvet") { return "53" }
        if has("ultrasmooth") { return "88" }
        if has("watercolor") { return "17" }
        if has("doublesidedmatte") { return "46" }
        if has("ultrapremiumpresentation") || has("archivalmatte") || has("enhancedmatte") { return "14" }
        if has("mattepaperhw") || has("matteheavy") || has("premiumpresentation") { return "12" }
        if has("photoqltyijp") || has("photoqualityinkjet") || has("presentationpapermatte") { return "2" }
        if has("premiumluster") || has("luster") || has("lustre") { return "27" }
        if has("premiumsemigloss") || has("semigloss") { return "15" }
        if has("premiumglossy") || has("pppglossy") { return "13" }
        if has("photopaperglossy") { return "97" }

        if let m = makerMedia(for: file) { return m }

        // Everything else, by paper type. Baryta, platine and metallic papers are Photo Black papers
        // with no media type of their own on the R3000, so they go to the closest photo paper.
        if has("baryta") || has("platine") || (has("fibre") && has("pk")) { return "27" }
        if has("metallic") && has("gloss") { return "13" }
        if has("pearl") || has("satin") || has("silk") { return "15" }
        if has("gloss") { return "13" }
        if has("canvas") { return "1906" }
        if has("etching") || has("rag") || has("fibre") || has("cotton") { return "53" }
        if has("matteblk") || has("mk") || has("matte") { return "14" }
        return "27"
    }

    /// A media type for third-party papers, by maker, or nil when the file name is not recognised.
    /// NOT CHECKED FOR THE R3000: the pairings below are the ones the makers publish for the SC-P900/P700
    /// (Moab's media setting in the profile file name, Canson's ICC page, Hahnemühle's printer-settings
    /// sheets, Red River's profile page), mapped onto the nearest R3000 media type. Each maker's R3000
    /// instructions (usually a PDF that comes with the profile) are the authority; fix a wrong pairing
    /// with the Edit… button next to the paper menu.
    /// Table from codyo32's Windows port (codyo32/Print-Studio-Windows, Papers.cs MediaFor).
    static func makerMedia(for file: String) -> String? {
        // R3000 codes. The R3000 has no Baryta media type, so baryta papers use Luster here.
        let glossy = "13", semigloss = "15", luster = "27", velvet = "53", baryta = "27"
        let presMatte = "14", watercolor = "17", canvasMatte = "1906"
        let base = (file as NSString).deletingPathExtension

        func match(_ pattern: String, _ s: String) -> NSTextCheckingResult? {
            let re = try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
            return re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s))
        }
        func group(_ m: NSTextCheckingResult, _ name: String, _ s: String) -> String {
            guard let r = Range(m.range(withName: name), in: s) else { return "" }
            return String(s[r])
        }

        // Moab: "MOAB <Paper> <Printer> <SETTING>", the last word is Moab's media setting.
        if base.uppercased().hasPrefix("MOAB "), let m = match(#"\s(?<code>[A-Z]{2,4})$"#, base) {
            switch group(m, "code", base).uppercased() {
            case "WRW": return watercolor
            case "EM", "EEM", "UPPM": return presMatte
            case "PGP", "PPPG": return glossy
            case "EPL": return luster
            case "PPSG": return semigloss
            case "VFA": return velvet
            default: break
            }
        }

        // Canson Infinity: cifa_<printer>_<code><weight>_<p|m>_bk
        if let m = match(#"^cifa_[^_]+_(?<code>[a-z]+?)(?<v>2)?_?\d{3}"#, base) {
            switch group(m, "code", base).lowercased() + group(m, "v", base) {
            case "aqua", "edition", "ragphot", "ragphotd", "pmk", "velin": return velvet
            case "baryta2", "lustre", "satin", "platine": return luster
            case "gloss", "hgloss": return glossy
            case "phdcanvas": return canvasMatte
            default: break
            }
        }

        // Hahnemühle: matte (MK) papers as Velvet Fine Art, glossy (PK) papers as Luster.
        // Monet and Leonardo are not on Hahnemühle's sheet.
        if match("^HFA", base) != nil, match("Monet|Leonardo", base) == nil {
            if match("_PK_", base) != nil { return baryta }
            if match("_MK_", base) != nil { return velvet }
        }

        // Red River: "RR <Paper> Ep<printer> [MK|PK]", with abbreviations spelled out before matching.
        if base.uppercased().hasPrefix("RR ") {
            var p = String(base.dropFirst(3))
            let words: [(String, String)] = [
                ("Arc Pol", "Arctic Polar"), ("PaloDuro SG", "Palo Duro SoftGloss"), ("PaloDuroSat", "Palo Duro Satin"),
                ("PolPearlMetallic", "Polar Pearl Metallic"), ("Prem Matt", "Premium Matte"),
                ("UPGloss", "UltraPro Gloss"), ("UPSatin", "UltraPro Satin"),
            ]
            for (from, to) in words { p = p.replacingOccurrences(of: from, with: to) }
            let rr = String(p.lowercased().filter { $0.isLetter || $0.isNumber })
            func has(_ k: String) -> Bool { rr.contains(k) }
            if has("polarmatte") || has("premiummatte") || has("riverlinen") || has("papercanvas") { return presMatte }
            if has("aurora") { return velvet }
            if has("arcticpolarluster") || has("bigbend") || has("paloduro") || has("polarlustermetallic")
                || has("ultraprosatin40") { return luster }
            if has("pecosgloss") || has("ultraprogloss") { return glossy }
        }
        return nil
    }

    /// Profiles that are hidden until you tick them in the paper list: anything not made for the R3000
    /// (the ColorSync folders also hold profiles for other printers), plain paper and canvas.
    static func guessHidden(for file: String) -> Bool {
        let n = file.lowercased()
        if !n.contains("3000") { return true }
        return n.contains("canvas") || n.contains("standard") || n.contains("plain")
    }

    static func build(overrides: [String: PaperOverride]) -> [PaperPreset] {
        var presets: [PaperPreset] = []
        for url in ProfileScanner.printerProfiles() {
            let file = url.lastPathComponent
            let o = overrides[file]
            presets.append(PaperPreset(
                id: file,
                name: displayName(for: file),
                url: url,
                mediaCode: o?.mediaCode ?? guessMedia(for: file),
                hidden: o?.hidden ?? guessHidden(for: file)
            ))
        }
        presets.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return presets
    }
}

// MARK: - ICC profile discovery

enum ProfileScanner {
    static var folders: [URL] {
        [
            URL(fileURLWithPath: "/Library/ColorSync/Profiles"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/ColorSync/Profiles"),
            // Epson's own R3000 papers, installed with the driver.
            URL(fileURLWithPath: "/Library/Printers/EPSON/InkjetPrinter2/ICCProfiles/SPR3000_A.profiles/Contents/Resources"),
        ]
    }

    static func printerProfiles() -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        let fm = FileManager.default
        for folder in folders {
            guard let en = fm.enumerator(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                continue
            }
            for case let url as URL in en {
                let ext = url.pathExtension.lowercased()
                guard ext == "icc" || ext == "icm" else { continue }
                let file = url.lastPathComponent
                if seen.contains(file) { continue }
                if isPrinterRGB(url) {
                    seen.insert(file)
                    result.append(url)
                }
            }
        }
        return result
    }

    /// True for output-class (printer) profiles with an RGB color space.
    static func isPrinterRGB(_ url: URL) -> Bool {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? fh.close() }
        guard let data = try? fh.read(upToCount: 128), data.count == 128 else { return false }
        let cls = String(data: data.subdata(in: 12..<16), encoding: .ascii)
        let space = String(data: data.subdata(in: 16..<20), encoding: .ascii)
        return cls == "prtr" && space == "RGB "
    }
}
