import Foundation
import AppKit
import CoreGraphics

enum PrintQuality: String, CaseIterable {
    case high, max
    var label: String { self == .max ? L("Max Quality") : L("High Quality") }
    /// EPIJ_Qual for this quality on the given media. Most media take SuperPhoto 5760 (52) and Photo 1440 (36);
    /// Watercolor and Presentation Paper Matte only take one resolution, so both settings send the same code.
    func qual(forMedia code: String) -> String {
        let m = Printer.media(code)
        return self == .max ? (m?.qualMax ?? "52") : (m?.qualHigh ?? "36")
    }
    /// What this quality means on the given media, for the line under the quality buttons.
    func note(forMedia code: String) -> String {
        switch qual(forMedia: code) {
        case "48": return self == .max ? L("Photo RPM · best for final prints")
                                       : L("Photo RPM · the only quality this media type takes")
        case "49": return self == .max ? L("Best Photo · the only quality this media type takes")
                                       : L("Best Photo · faster, still photo quality")
        case "38": return L("2880 dpi · best for final prints")
        case "35" where Printer.current.id == "p800":
            return L("1440 dpi · fast, still photo quality")
        case "33": return L("720 dpi · the only resolution this media type takes")
        case "52": return L("5760 dpi · best for final prints")
        case "36": return self == .max ? L("1440 dpi · the only resolution this media type takes")
                                       : L("1440 dpi · fast, still photo quality")
        default: return L("1440 dpi SuperFine · the only resolution this media type takes")
        }
    }
}

/// Per-paper finish options that only some drivers have (the P900's).
struct FinishExtras {
    var overcoat = false       // Black Enhance Overcoat
    var glossSmooth = false    // Gloss Smoothing
    var bottomEdge = false     // Bottom Edge Print Quality Priority
}

struct PrintJob {
    let imageURL: URL
    let pixels: CGSize
    let layout: LayoutResult
    let sheet: SheetSize
    let paper: PaperPreset
    let intent: Intent
    let blackPoint: Bool
    let tagWithPaperProfile: Bool
    let queue: String
    let copies: Int
    let highSpeed: Bool
    let extras: FinishExtras
    let quality: PrintQuality
    let tone: Tone
    var raw = RawSettings()

    /// Runs the whole job. Returns a status message for the log.
    func run(dryRun: Bool) throws -> String {
        var lines: [String] = []

        let aspect = Double(pixels.width / max(pixels.height, 1))
        let wantW = Int((layout.rect.width / 72 * Printer.targetPPI).rounded())
        let tw = max(16, min(Int(pixels.width), wantW))
        let th = max(16, Int((Double(tw) / aspect).rounded()))
        if tw < wantW {
            lines.append(L("Source is smaller than \(Int(Printer.targetPPI)) ppi at this size, left at native resolution."))
        } else {
            lines.append(L("Resampled to \(tw) x \(th) px (\(Int(Printer.targetPPI)) ppi)."))
        }

        let converted = try ColorPipeline.convert(url: imageURL,
                                                  targetW: tw, targetH: th,
                                                  paperProfile: paper.url,
                                                  intent: intent,
                                                  blackPoint: blackPoint,
                                                  tagWithPaperProfile: tagWithPaperProfile,
                                                  tone: tone, raw: raw)
        lines.append(contentsOf: converted.notes)
        var toneNotes: [String] = []
        if RawDeveloper.isRaw(imageURL) {
            if raw.exposure != 0 { toneNotes.append(String(format: LF("exposure %+.1f EV"), raw.exposure)) }
            if raw.warmth != 0 { toneNotes.append(String(format: LF("warmth %+d"), Int(raw.warmth.rounded()))) }
            if raw.tint != 0 { toneNotes.append(String(format: LF("tint %+d"), Int(raw.tint.rounded()))) }
            if raw.highlights != 0 { toneNotes.append(String(format: LF("highlights %+d"), Int(raw.highlights.rounded()))) }
            if raw.shadows != 0 { toneNotes.append(String(format: LF("shadows %+d"), Int(raw.shadows.rounded()))) }
        }
        if tone.brightness != 0 { toneNotes.append(String(format: LF("brightness %+d"), Int(tone.brightness.rounded()))) }
        if tone.contrast != 0 { toneNotes.append(String(format: LF("contrast %+d"), Int(tone.contrast.rounded()))) }
        if tone.saturation != 0 { toneNotes.append(String(format: LF("saturation %+d"), Int(tone.saturation.rounded()))) }
        if !toneNotes.isEmpty { lines.append("Adjusted: " + toneNotes.joined(separator: ", ") + ".") }
        lines.append(L("Converted to \(paper.name), \(intent.label)") + (blackPoint ? L(", black point compensation") : "") + ".")

        let pdf = try PDFWriter.write(image: converted.image, layout: layout, title: imageURL.displayName)

        if dryRun {
            DispatchQueue.main.async { NSWorkspace.shared.open(pdf) }
            lines.append(L("PDF opened in Preview (nothing was sent to the printer)."))
            return lines.joined(separator: "\n")
        }

        let result = try Spooler.submit(pdf: pdf, queue: queue, sheet: sheet, bleed: layout.bleed,
                                        mediaCode: paper.mediaCode, copies: copies,
                                        highSpeed: highSpeed, extras: extras,
                                        quality: quality, title: imageURL.displayName)
        // CUPS has its own copy of the file now.
        try? FileManager.default.removeItem(at: pdf)
        lines.append(result)
        return lines.joined(separator: "\n")
    }
}

enum PDFWriter {
    static func write(image: CGImage, layout: LayoutResult, title: String) throws -> URL {
        let dir = AppIdentity.tempURL
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = Int(Date().timeIntervalSince1970)
        let safe = title.replacingOccurrences(of: "/", with: "-")
        let url = dir.appendingPathComponent("\(safe)-\(stamp).pdf")

        var box = CGRect(x: 0, y: 0, width: layout.canvasW, height: layout.canvasH)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else {
            throw PipelineError.failed(L("Could not create the PDF."))
        }
        ctx.beginPDFPage(nil)
        PDFWriter.drawPage(ctx: ctx, image: image, layout: layout)
        ctx.endPDFPage()
        ctx.closePDF()
        return url
    }

    /// Draws a converted image into an already-open PDF page context, applying the landscape rotation
    /// and crop marks. Called by both single-image and multi-page PDF paths.
    static func drawPage(ctx: CGContext, image: CGImage, layout: LayoutResult) {
        if layout.landscape {
            // The sheet is always fed portrait, so a landscape page is the portrait page turned 90 degrees.
            ctx.translateBy(x: CGFloat(layout.canvasW), y: 0)
            ctx.rotate(by: .pi / 2)
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: layout.rect)

        if layout.cropMarks && !layout.bleed {
            // Stroke in the same color space as the image so the marks take the same path to the printer.
            if let cs = image.colorSpace, cs.model == .rgb {
                ctx.setStrokeColorSpace(cs)
                ctx.setStrokeColor([0, 0, 0, 1])
            } else {
                ctx.setStrokeColor(gray: 0, alpha: 1)
            }
            ctx.setLineWidth(0.5)
            for (a, b) in CropMarks.segments(for: layout.trim, scale: layout.markScale) {
                ctx.move(to: a)
                ctx.addLine(to: b)
            }
            ctx.strokePath()
        }
    }
}

enum Spooler {
    enum Preflight { case ok, offline(String), queued(Int) }

    /// Looks at the print queue (local only, never touches the USB link) before anything is sent.
    static func preflight(queue: String) -> Preflight {
        let status = (InkReader.shell("/usr/bin/lpstat", ["-p", queue]) ?? "").lowercased()
        if status.contains("offline") || status.contains("disabled") || status.contains("paused") {
            return .offline(L("The printer looks offline or paused, so nothing was sent. Check that it is on and connected to the network (or USB), then try again."))
        }
        let jobs = (InkReader.shell("/usr/bin/lpstat", ["-o", queue]) ?? "")
            .split(separator: "\n").filter { !$0.isEmpty }.count
        return jobs > 0 ? .queued(jobs) : .ok
    }

    /// Finds the CUPS queue to print to. If the saved name no longer exists (for example after the
    /// printer was re-added over the network), falls back to the first queue whose name looks like the chosen printer.
    static func resolveQueue(_ preferred: String) -> String? {
        let out = InkReader.shell("/usr/bin/lpstat", ["-p"]) ?? ""
        var names: [String] = []
        for line in out.split(separator: "\n") {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            if parts.count >= 2, parts[0] == "printer" { names.append(String(parts[1])) }
        }
        if names.contains(preferred) { return preferred }
        return names.first { n in Printer.queueHints.contains(where: { n.lowercased().contains($0) }) }
    }

    /// The driver options for a job: (PPD keyword, value) pairs in the order they are sent.
    /// Throws when the paper and sheet cannot go together on this printer.
    static func options(sheet: SheetSize, bleed: Bool, mediaCode: String,
                        highSpeed: Bool, quality: PrintQuality,
                        extras: FinishExtras = FinishExtras()) throws -> [(String, String)] {
        switch Printer.current.id {
        case "p900": return optionsP900(sheet: sheet, bleed: bleed, mediaCode: mediaCode,
                                        highSpeed: highSpeed, quality: quality, extras: extras)
        case "p800": return try optionsP800(sheet: sheet, bleed: bleed, mediaCode: mediaCode,
                                            highSpeed: highSpeed, quality: quality)
        default: return try optionsR3000(sheet: sheet, bleed: bleed, mediaCode: mediaCode,
                                         highSpeed: highSpeed, quality: quality)
        }
    }

    /// SC-P900, unchanged from the original app (always the rear sheet feeder).
    private static func optionsP900(sheet: SheetSize, bleed: Bool, mediaCode: String, highSpeed: Bool,
                                    quality: PrintQuality, extras: FinishExtras) -> [(String, String)] {
        var options: [(String, String)] = [
            ("PageSize", bleed ? sheet.ppdName + ".4SideNMgnRet" : sheet.ppdName),
            ("EPIJ_Size", sheet.epijSize),
            ("EPIJ_PSrc", bleed ? "40" : "2"),   // 40 = Sheet, Borderless Retain Size; 2 = Sheet
            ("EPIJ_Medi", mediaCode),
            ("EPIJ_Ink_", "1"),                  // EPSON PrecisionDot
            ("EPIJ_Mode", "3"),                  // Advanced
            ("EPIJ_CMat", "3"),                  // Off (No Color Management)
            ("EPIJ_PrntMode", quality == .max ? "4" : "3"),   // Max Quality = 4, High Quality = 3
            ("EPIJ_Qual", quality.qual(forMedia: mediaCode)), // SuperPhoto 5760 dpi = 52, Photo 1440 dpi = 36
            ("EPIJ_Bi_D", highSpeed ? "1" : "0"), // High Speed (bidirectional)
            ("EPIJ_FDet", "1"),                  // Finest Detail on
            ("print-scaling", "none"),
        ]
        if extras.overcoat { options.append(("EPIJ_OvCt", "1")) }       // Black Enhance Overcoat
        if extras.glossSmooth { options.append(("EPIJ_AnGl", "1")) }    // Gloss Smoothing
        if extras.bottomEdge { options.append(("EPIJ_BEQP", "1")) }     // Bottom Edge Print Quality Priority
        return options
    }

    /// SureColor P800. The feed path is its own option here (EPIJ_FdSo): fine art media is refused on the
    /// sheet feeder and goes through the front fine art feed, with the same page sizes. The black ink
    /// is named outright (EPIJ_SelBKInk), and canvas cannot print borderless.
    private static func optionsP800(sheet: SheetSize, bleed: Bool, mediaCode: String,
                                    highSpeed: Bool, quality: PrintQuality) throws -> [(String, String)] {
        let media = Printer.media(mediaCode)
        let what = media?.name ?? L("This paper")
        let front = media?.frontOnly ?? false
        if front && !sheet.frontFeed {
            let feed = LF(Printer.current.fineArtFeed)
            throw PipelineError.failed(L("\(what) has to go through the \(feed), and the P800 only takes 8 × 10 and larger sheets there. Pick a larger sheet, or pair this paper with another media type (Edit… next to the paper menu)."))
        }
        if bleed && (media?.noBorderless ?? false) {
            throw PipelineError.failed(L("\(what) cannot print borderless on the P800. Choose Fit or Custom instead of Full bleed, or pair this paper with another media type (Edit… next to the paper menu)."))
        }
        return [
            ("PageSize", bleed ? sheet.ppdName + ".4SideNMgnRet" : sheet.ppdName),
            ("EPIJ_Size", sheet.epijSize),
            ("EPIJ_PSrc", bleed ? "40" : "2"),   // 40 = Borderless, Retain Size; 2 = Sheet
            ("EPIJ_FdSo", front ? "15" : "0"),   // 15 = Front Fine Art; 0 = Sheet Feeder
            ("EPIJ_Medi", mediaCode),
            ("EPIJ_SelBKInk", (media?.matteBlack ?? false) ? "2" : "1"),   // 2 = Matte Black, 1 = Photo Black
            ("EPIJ_Ink_", "1"),                  // EPSON PrecisionDot (color)
            ("EPIJ_Mode", "3"),                  // Advanced
            ("EPIJ_CMat", "3"),                  // Off (No Color Management)
            ("EPIJ_Qual", quality.qual(forMedia: mediaCode)), // SuperPhoto 2880 dpi = 38, SuperFine 1440 dpi = 35
            ("EPIJ_Bi_D", highSpeed ? "1" : "0"), // High Speed (bidirectional)
            ("EPIJ_FDet", "1"),                  // Finest Detail on
            ("print-scaling", "none"),
        ]
    }

    /// Stylus Photo R3000 and R2000 (one driver family; the model says which extra options exist).
    private static func optionsR3000(sheet: SheetSize, bleed: Bool, mediaCode: String,
                                     highSpeed: Bool, quality: PrintQuality) throws -> [(String, String)] {
        let media = Printer.media(mediaCode)
        // Fine art media is refused on the rear sheet feeder, so the media type picks the feed path.
        let front = media?.frontOnly ?? false
        if front && !sheet.frontFeed {
            let what = media?.name ?? L("This paper")
            let feed = LF(Printer.current.fineArtFeed)
            let printer = Printer.current.shortName
            throw PipelineError.failed(L("\(what) has to go through the \(feed), and the \(printer) only takes 8.5 × 11 and larger sheets there. Pick a larger sheet, or pair this paper with another media type (Edit… next to the paper menu)."))
        }
        let pageSize: String
        let source: String
        if front {
            pageSize = sheet.ppdName + (bleed ? ".SheetNMgnRet" : ".SheetMax")
            // 31 and 41 are the fine art feed and its Borderless (Retain Size) version: "Front - FineArt"
            // on the R3000, "Manual - Rear" on the R2000.
            source = bleed ? "41" : "31"
        } else {
            pageSize = bleed ? sheet.ppdName + ".4SideNMgnRet" : sheet.ppdName
            source = bleed ? "40" : "2"    // 40 = Sheet Feeder, Borderless (Retain Size); 2 = Sheet Feeder
        }
        let model = Printer.current
        let matte = media?.matteBlack ?? false
        var options: [(String, String)] = [
            ("PageSize", pageSize),
            ("EPIJ_Size", sheet.epijSize),
            ("EPIJ_PSrc", source),
        ]
        if model.swapsBlackInk {
            options.append(("EPIJ_MdGropID", mediaCode))   // the print dialog sends the media type under both keys
        }
        options.append(("EPIJ_Medi", mediaCode))
        if model.swapsBlackInk {
            options.append(("EPIJ_MeInSeNm", matte ? "2" : "1"))   // black ink: 2 = Matte Black, 1 = Photo Black
        }
        options += [
            ("EPIJ_Ink_", "1"),                  // Color
            ("EPIJ_Mode", "3"),                  // Advanced
            ("EPIJ_CMat", "3"),                  // Off (No Color Management)
            ("EPIJ_Qual", quality.qual(forMedia: mediaCode)),
            ("EPIJ_Bi_D", highSpeed ? "1" : "0"), // High Speed (bidirectional)
        ]
        if model.hasGlossOptimizer {
            options.append(("EPIJ_CInk", matte ? "0" : "3"))   // Gloss Optimizer: 3 = On for photo papers, 0 = Off
        }
        options.append(("print-scaling", "none"))
        return options
    }

    /// Sends the PDF to CUPS with the printer's driver options baked in.
    static func submit(pdf: URL, queue: String, sheet: SheetSize, bleed: Bool,
                       mediaCode: String, copies: Int, highSpeed: Bool,
                       extras: FinishExtras = FinishExtras(),
                       quality: PrintQuality = .max, title: String) throws -> String {
        let options = try Spooler.options(sheet: sheet, bleed: bleed, mediaCode: mediaCode,
                                          highSpeed: highSpeed, quality: quality, extras: extras)

        var args = ["-d", queue, "-n", String(max(1, copies)), "-t", title]
        for (k, v) in options {
            args.append("-o")
            args.append("\(k)=\(v)")
        }
        args.append(pdf.path)

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/lp")
        p.arguments = args
        p.environment = InkReader.plainEnvironment
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        try p.run()
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let cmd = "lp " + args.map { $0.contains(" ") ? "\"\($0)\"" : $0 }.joined(separator: " ")
        if p.terminationStatus != 0 {
            throw PipelineError.failed(L("lp failed: \(text)\n\(cmd)"))
        }
        return L("Sent to \(queue): \(text)\n\(cmd)")
    }
}
