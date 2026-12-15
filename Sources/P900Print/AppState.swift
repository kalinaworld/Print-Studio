import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers

enum AppTab: String { case print, printer, log }

/// Everything that makes up one print on the Print tab, so several can be open at once.
struct PrintSession: Identifiable {
    var id = UUID()
    var imageURL: URL?
    var preview: NSImage?
    var pixelSize: CGSize = .zero
    var sourceDPI: Double = 300
    var sourceProfileName = ""
    var dateTaken: Date?
    var mode: LayoutMode = .fit
    var orientation: PaperOrientation = .auto
    var border: Double = 0
    var customScale: Double = 1
    var halfSize: Double = 0
    var copies = 1
    var paperID = ""
    var sheetID = SheetSize.startID
    var hAlign: HAlign = .center
    var vAlign: VAlign = .middle
    var crop: CGPoint? = nil
    var halfPosition: HalfPosition = .top
    var cropMarks = false
    var brightness: Double = 0
    var contrast: Double = 0
    var saturation: Double = 0
    var logText = ""
    var pdfPageCount = 0
    var pdfPage = 1
    var pdfRange = ""
    var pdfFilter: PageFilter = .all
    var pdfReverse = false
    /// Settings to apply the next time this tab is shown (a reprint that finished opening while another tab was showing).
    var pendingApply: [String: String]?
}

final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var tab: AppTab = .print {
        didSet { if tab == .log, oldValue != .log { logReturnTab = oldValue } }
    }
    /// The tab the log was opened from, so Done goes back there.
    var logReturnTab: AppTab = .print

    /// Shows the log, or goes back to the tab it was opened from.
    func toggleLog() { tab = tab == .log ? logReturnTab : .log }
    @Published var themeChoice: ThemeChoice = .room {
        didSet { UserDefaults.standard.set(themeChoice.rawValue, forKey: "theme") }
    }
    /// Bumped by a timer so the Auto theme flips at dusk without a click.
    @Published var themeTick = 0

    var palette: Palette {
        switch themeChoice {
        case .room: return .room
        case .safelight: return .safelight
        case .auto:
            let h = Calendar.current.component(.hour, from: Date())
            return (h >= 18 || h < 6) ? .safelight : .room
        }
    }

    // Image
    @Published var imageURL: URL?
    @Published var preview: NSImage? = nil {
        didSet {
            // A different photo: drop anything computed from the old one so it never flashes on the new one.
            softProofImage = nil
            gamutMask = nil
            gamutOverlayFraction = nil
            fitNote = nil
            scheduleGamutRefresh()
        }
    }
    @Published var pixelSize: CGSize = .zero
    @Published var sourceDPI: Double = 300
    @Published var sourceProfileName: String = ""
    /// When the photo was taken, from the file's EXIF data. Nil if the file has none.
    @Published var dateTaken: Date? = nil

    // Papers
    @Published var papers: [PaperPreset] = []
    @Published var paperID: String = "" { didSet { save(); scheduleGamutRefresh() } }
    @Published var overrides: [String: PaperOverride] = [:] {
        didSet { saveOverrides(); rebuildPapers() }
    }

    // Layout
    @Published var sheetID: String = SheetSize.startID {
        didSet {
            // A size hidden in Sheet > Edit (or one this printer doesn't have) falls back to the first shown.
            if !visibleSheets.contains(where: { $0.id == sheetID }) { sheetID = visibleSheets[0].id }
            save()
        }
    }
    @Published var orientation: PaperOrientation = .auto
    @Published var mode: LayoutMode = .fit { didSet { save() } }
    @Published var border: Double = 0 {
        didSet {
            let c = min(max(border, 0), LayoutEngine.maxBorderInches)
            if c != border { border = c }
            save()
        }
    }
    @Published var customScale: Double = 1
    /// Half sheet: the photo's long edge in inches. 0 fills the half.
    @Published var halfSize: Double = 0
    /// Midtone brightness for this photo, -50...50. Starts at 0 for every new photo.
    @Published var brightness: Double = 0 { didSet { scheduleGamutRefresh() } }
    /// Contrast for this photo, -50...50. Positive adds an S-curve.
    @Published var contrast: Double = 0 { didSet { scheduleGamutRefresh() } }
    /// Color strength for this photo, -50...50. Positive makes colors stronger.
    @Published var saturation: Double = 0 { didSet { scheduleGamutRefresh() } }
    var tone: Tone { Tone(brightness: brightness, contrast: contrast, saturation: saturation) }
    private var previewCache: (id: ObjectIdentifier, v: Tone, img: NSImage)?
    /// The preview with the brightness applied, for the page preview only.
    var displayPreview: NSImage? {
        guard let p = preview else { return nil }
        let t = tone
        if t.isNeutral { return p }
        if let c = previewCache, c.id == ObjectIdentifier(p), c.v == t { return c.img }
        let out = Tone.adjusted(p, t)
        previewCache = (ObjectIdentifier(p), t, out)
        return out
    }
    @Published var hAlign: HAlign = .center { didSet { save() } }
    /// Fill: where the photo was dragged to inside its window (see LayoutEngine). nil follows the
    /// alignment buttons; pressing one of them clears it. Kept per print, not as a default.
    @Published var crop: CGPoint? = nil
    @Published var vAlign: VAlign = .middle { didSet { save() } }
    @Published var halfPosition: HalfPosition = .top { didSet { save() } }
    @Published var cropMarks: Bool = false { didSet { save() } }
    @Published var useCM: Bool = SheetSize.regionIsMetric { didSet { SheetSize.metric = useCM; save() } }
    /// Shows the capture date under the file details. Some cameras don't set it, so it can be turned off.
    @Published var showDateTaken: Bool = true { didSet { save() } }
    /// Compares the paper set on the printer with the selected sheet before printing. Many people
    /// never set it on the printer, so it can be turned off.
    @Published var checkPaperSize: Bool = true { didSet { save() } }
    /// Ask before printing a photo at low resolution or one Fill would crop heavily (View menu).
    @Published var checkPrintSize: Bool = true { didSet { save() } }
    /// The tab the Settings window shows.
    @Published var settingsTab: SettingsTab = .papers

    /// Opens the Settings window (Cmd-,) on one tab.
    func openSettings(_ tab: SettingsTab) {
        settingsTab = tab
        // SwiftUI's Settings scene answers this action; macOS 12 and older call it showPreferencesWindow:.
        if !NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil) {
            NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    // Color
    @Published var intent: Intent = .relative { didSet { save(); scheduleGamutRefresh() } }
    @Published var blackPoint: Bool = true { didSet { save(); scheduleGamutRefresh() } }
    @Published var tagWithPaperProfile: Bool = false { didSet { save() } }

    // Gamut check
    /// Paints the colors the paper cannot print on the page preview.
    @Published var showGamut = false {
        didSet {
            if !showGamut { gamutMask = nil; gamutOverlayFraction = nil }
            scheduleGamutRefresh()
        }
    }
    @Published var gamutMask: NSImage? = nil
    /// Shows the photo as the chosen paper and intent will actually render it.
    @Published var softProof = false {
        didSet {
            if !softProof { softProofImage = nil }
            scheduleGamutRefresh()
        }
    }
    /// Also show the paper's own white and black, so the proof looks as flat and warm as the paper.
    @Published var simulatePaper = false { didSet { scheduleGamutRefresh() } }
    @Published var softProofImage: NSImage? = nil
    /// True while "Fit colors to paper" is searching.
    @Published var fitting = false
    /// What the last "Fit colors to paper" did, shown under the color controls.
    @Published var fitNote: String? = nil
    /// Share of the photo outside the paper's gamut for the chosen intent, while the overlay is on.
    @Published var gamutOverlayFraction: Double? = nil
    /// Measured with Relative Colorimetric, used for the intent suggestion.
    @Published var gamutReport: GamutReport? = nil
    private var gamutWork: DispatchWorkItem?
    private var gamutGen = 0

    // PDF
    @Published var pdfEnabled: Bool = false {
        didSet { UserDefaults.standard.set(pdfEnabled, forKey: "pdfEnabled") }
    }
    @Published var pdfPageCount = 0
    @Published var pdfPage = 1
    @Published var pdfRange = ""
    @Published var pdfFilter: PageFilter = .all
    @Published var pdfReverse = false
    @Published var pdfProgress: String? = nil
    @Published var pdfBlockedURL: URL? = nil
    private let pdfStop = StopFlag()

    var isPDF: Bool { pdfPageCount > 0 }
    var pageSelection: (pages: [Int]?, error: String?) {
        PageSelection.pages(text: pdfRange, count: pdfPageCount, filter: pdfFilter, reverse: pdfReverse)
    }
    var selectedPages: [Int] { pageSelection.pages ?? [] }

    // Job
    @Published var copies: Int = 1
    @Published var printQuality: PrintQuality = .max { didSet { UserDefaults.standard.set(printQuality.rawValue, forKey: "printQuality") } }
    @Published var queue: String = Printer.defaultQueue { didSet { save() } }
    /// Sheet sizes left out of the Sheet picker (Sheet > Edit). Every size the driver has is shown by default.
    @Published var hiddenSheets: Set<String> = [] {
        didSet {
            UserDefaults.standard.set(Array(hiddenSheets).sorted(), forKey: "hiddenSheets")
            if !visibleSheets.contains(where: { $0.id == sheetID }) { sheetID = visibleSheets[0].id }
        }
    }
    @Published var isBusy = false
    /// What the Print button shows: normal, while the job is being prepared and sent, or briefly after it was sent.
    enum SendState { case idle, sending, sent }
    @Published var sendState: SendState = .idle
    @Published var logText = ""
    /// Every message from every print, with a time, for the Log tab. Survives New print and tab switching.
    @Published var activity: [String] = []

    // Open prints (tabs). The active one lives in the published properties above; the others are parked here.
    @Published var sessions: [PrintSession] = []
    @Published var activeID = UUID()

    private var allowQueueUntil = Date.distantPast
    /// Problems the printer reported just before a print, shown as a Print anyway / Cancel question.
    @Published var printWarning: String?
    /// True when one of the problems in printWarning is the paper size check, so it can be turned off there.
    @Published var printWarningIsPaper = false
    /// True when printWarning is the resolution or crop check, so it can be turned off there.
    @Published var printWarningIsSize = false
    private var allowCancelUntil = Date.distantPast

    private let inbox = InboxWatcher()
    private var pendingSettings: [String: String]?

    init() {
        let d = UserDefaults.standard
        if let v = d.string(forKey: "paperID") { paperID = v }
        // The sheet size always starts at 8.5 x 11, the most common one, instead of remembering the last used.
        if let v = d.string(forKey: "mode"), let m = LayoutMode(rawValue: v) { mode = m }
        if let v = d.string(forKey: "intent"), let i = Intent(rawValue: v) { intent = i }
        if let v = d.string(forKey: "hAlign"), let a = HAlign(rawValue: v) { hAlign = a }
        if let v = d.string(forKey: "vAlign"), let a = VAlign(rawValue: v) { vAlign = a }
        if let v = d.string(forKey: "half"), let a = HalfPosition(rawValue: v) { halfPosition = a }
        if d.object(forKey: "cropMarks") != nil { cropMarks = d.bool(forKey: "cropMarks") }
        if d.object(forKey: "border") != nil { border = d.double(forKey: "border") }
        if d.object(forKey: "useCM") != nil { useCM = d.bool(forKey: "useCM") }
        SheetSize.metric = useCM
        if d.object(forKey: "showDateTaken") != nil { showDateTaken = d.bool(forKey: "showDateTaken") }
        if d.object(forKey: "checkPaperSize") != nil { checkPaperSize = d.bool(forKey: "checkPaperSize") }
        if d.object(forKey: "checkPrintSize") != nil { checkPrintSize = d.bool(forKey: "checkPrintSize") }
        if let v = d.string(forKey: "theme"), let t = ThemeChoice(rawValue: v) { themeChoice = t }
        if d.object(forKey: "blackPoint") != nil { blackPoint = d.bool(forKey: "blackPoint") }
        if d.object(forKey: "tagV2") != nil { tagWithPaperProfile = d.bool(forKey: "tagV2") }
        if let v = d.string(forKey: "queue"), !v.isEmpty { queue = v }
        // A queue without Epson's driver (the AirPrint queue macOS adds by default) can't print here:
        // start on this printer's queue that has the driver, when there is one.
        if Printer.requiresEpsonDriver && !Printer.queueUsesEpsonDriver(queue),
           let q = Spooler.resolveQueue(queue), Printer.queueUsesEpsonDriver(q) {
            queue = q
        }
        if d.object(forKey: "pdfEnabled") != nil { pdfEnabled = d.bool(forKey: "pdfEnabled") }
        if let v = d.string(forKey: "printQuality"), let q = PrintQuality(rawValue: v) { printQuality = q }
        // Until the list is changed in Sheet > Edit, sizes marked shownByDefault are the ones shown.
        hiddenSheets = d.stringArray(forKey: "hiddenSheets").map(Set.init)
            ?? Set(SheetSize.all.filter { !$0.shownByDefault }.map(\.id))
        if !visibleSheets.contains(where: { $0.id == sheetID }) { sheetID = visibleSheets[0].id }
        if let data = d.data(forKey: "overrides"),
           let o = try? JSONDecoder().decode([String: PaperOverride].self, from: data) {
            overrides = o
        }
        rebuildPapers()
        sessions = [PrintSession(id: activeID)]
    }

    // MARK: Gamut check

    /// Waits for the controls to settle, then re-checks the photo against the paper.
    func scheduleGamutRefresh() {
        gamutWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.runGamutRefresh() }
        gamutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func runGamutRefresh() {
        gamutGen += 1
        let gen = gamutGen
        guard let img = displayPreview, let paper = selectedPaper else {
            gamutReport = nil
            gamutMask = nil
            gamutOverlayFraction = nil
            softProofImage = nil
            return
        }
        let url = paper.url
        let name = paper.name
        let chosen = intent
        let bpc = blackPoint
        let wantMask = showGamut
        let wantProof = softProof
        let sim = simulatePaper
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var report: GamutReport?
            var mask: NSImage?
            var fraction: Double?
            var failure: String?
            var proof: NSImage?
            do {
                if wantProof {
                    proof = try SoftProof.render(image: img, paperURL: url, intent: chosen,
                                                 blackPoint: bpc, simulatePaper: sim, maxSide: 1600)
                }
                let r = try GamutCheck.scan(image: img, paperURL: url, intent: .relative,
                                            blackPoint: bpc, wantMask: false, maxSide: 900)
                report = GamutReport(paperName: name, stats: r.stats)
                if wantMask {
                    let m = try GamutCheck.scan(image: img, paperURL: url, intent: chosen,
                                                blackPoint: bpc, wantMask: true, maxSide: 1400)
                    mask = m.mask
                    fraction = Double(m.stats.outCount) / max(Double(m.stats.total), 1)
                }
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async {
                guard let self = self, gen == self.gamutGen else { return }
                self.gamutReport = report
                self.gamutMask = mask
                self.gamutOverlayFraction = fraction
                self.softProofImage = proof
                if let f = failure, wantMask || wantProof { self.logLine("Color preview: \(f)") }
            }
        }
    }

    /// Finds the gentlest Saturation setting that brings the photo (almost) inside what the paper can print,
    /// then sets the slider to it. Keeps your Brightness and Contrast as they are.
    func fitColorsToPaper() {
        guard let base = preview, let paper = selectedPaper, !fitting else { return }
        let url = paper.url
        let bpc = blackPoint
        let t0 = tone
        fitting = true
        fitNote = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            func fraction(_ sat: Double) -> Double? {
                var t = t0
                t.saturation = sat
                let img = Tone.adjusted(base, t)
                guard let r = try? GamutCheck.scan(image: img, paperURL: url, intent: .relative,
                                                   blackPoint: bpc, wantMask: false, maxSide: 500) else { return nil }
                return Double(r.stats.outCount) / max(Double(r.stats.total), 1)
            }
            let target = 0.05          // fine with up to 5% still outside
            let floorSat = -35.0       // never desaturate more than this
            var note: String
            var result = t0.saturation
            if let start = fraction(t0.saturation) {
                func pct(_ f: Double) -> String { f < 0.1 ? String(format: "%.1f%%", f * 100) : String(format: "%.0f%%", f * 100) }
                if start <= target {
                    note = "Already fits: only \(pct(start)) is outside what this paper can print."
                } else if let atFloor = fraction(floorSat), atFloor > target {
                    result = floorSat
                    note = "Saturation \(Int(floorSat)) only gets this down from \(pct(start)) to \(pct(atFloor)), so I stopped there to keep the color alive. This photo is just more colorful than this paper. Easing the greens or yellows in Photoshop will do better than a global change."
                } else {
                    var lo = floorSat            // known to fit
                    var hi = t0.saturation       // known not to fit
                    for _ in 0..<6 {
                        let mid = (lo + hi) / 2
                        if let f = fraction(mid), f <= target { lo = mid } else { hi = mid }
                    }
                    result = lo.rounded(.down)
                    let after = fraction(result) ?? target
                    note = "Saturation set to \(Int(result)): outside the paper's range went from \(pct(start)) to \(pct(after)). Check the soft proof and add a little contrast if it feels flat."
                }
            } else {
                note = "Could not check this photo against the paper."
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.fitting = false
                guard self.preview === base else { return }   // you moved on to another photo
                if result != self.saturation { self.saturation = result }
                self.fitNote = note
            }
        }
    }

    /// The suggestion shown under the intent picker, if the photo calls for one.
    var gamutTip: GamutAdvice.Tip? {
        guard let r = gamutReport else { return nil }
        return GamutAdvice.tip(report: r, current: intent)
    }

    /// The line under the page preview that says the picture is a soft proof.
    var proofLegend: String? {
        guard softProof, imageURL != nil else { return nil }
        guard softProofImage != nil else { return "Rendering soft proof…" }
        let paper = selectedPaper?.name ?? "this paper"
        var t = "Soft proof: \(paper), \(intent.label)"
        if blackPoint { t += ", black point compensation" }
        if simulatePaper { t += ", paper white and black simulated" }
        return t
    }

    /// The line under the page preview that explains the overlay colors.
    var gamutLegend: String? {
        guard showGamut, imageURL != nil else { return nil }
        let paper = selectedPaper?.name ?? "this paper"
        guard let f = gamutOverlayFraction, gamutMask != nil else { return "Checking gamut…" }
        if f <= 0 { return "Nothing in this photo falls outside what \(paper) can print (\(intent.label))." }
        let pct = f * 100
        let pctText = pct < 10 ? String(format: "%.1f%%", pct) : String(format: "%.0f%%", pct)
        return "Magenta: outside what \(paper) can print with \(intent.label), \(pctText) of this photo."
    }

    // MARK: Persistence

    private func save() {
        let d = UserDefaults.standard
        d.set(paperID, forKey: "paperID")
        d.set(sheetID, forKey: "sheetID")
        d.set(mode.rawValue, forKey: "mode")
        d.set(intent.rawValue, forKey: "intent")
        d.set(blackPoint, forKey: "blackPoint")
        d.set(tagWithPaperProfile, forKey: "tagV2")
        d.set(queue, forKey: "queue")
        d.set(hAlign.rawValue, forKey: "hAlign")
        d.set(vAlign.rawValue, forKey: "vAlign")
        d.set(halfPosition.rawValue, forKey: "half")
        d.set(cropMarks, forKey: "cropMarks")
        d.set(border, forKey: "border")
        d.set(useCM, forKey: "useCM")
        d.set(showDateTaken, forKey: "showDateTaken")
        d.set(checkPaperSize, forKey: "checkPaperSize")
        d.set(checkPrintSize, forKey: "checkPrintSize")
    }

    private func saveOverrides() {
        if let data = try? JSONEncoder().encode(overrides) {
            UserDefaults.standard.set(data, forKey: "overrides")
        }
    }

    // MARK: Papers

    func rebuildPapers() {
        papers = PaperCatalog.build(overrides: overrides)
        let visible = papers.filter { !$0.hidden }
        if !visible.contains(where: { $0.id == paperID }) {
            let preferred = visible.first(where: { $0.id == Printer.defaultProfile })
            paperID = (preferred ?? visible.first)?.id ?? ""
        }
    }

    func setHidden(_ id: String, _ hidden: Bool) {
        var o = overrides[id] ?? PaperOverride()
        o.hidden = hidden
        overrides[id] = o
    }

    func setMedia(_ id: String, _ code: String) {
        var o = overrides[id] ?? PaperOverride()
        o.mediaCode = code
        overrides[id] = o
    }

    /// Per-paper switches (Extras, and the feed on the ET-8550), stored with the paper.
    func flag(_ key: KeyPath<PaperOverride, Bool?>, default d: Bool = false) -> Bool {
        overrides[paperID]?[keyPath: key] ?? d
    }

    func setFlag(_ key: WritableKeyPath<PaperOverride, Bool?>, _ value: Bool) {
        var o = overrides[paperID] ?? PaperOverride()
        o[keyPath: key] = value
        overrides[paperID] = o
    }

    var visiblePapers: [PaperPreset] { papers.filter { !$0.hidden } }
    var selectedPaper: PaperPreset? { papers.first(where: { $0.id == paperID }) }
    /// The sizes in the Sheet picker. Never empty: hiding every size shows them all again.
    var visibleSheets: [SheetSize] {
        let shown = SheetSize.all.filter { !hiddenSheets.contains($0.id) }
        return shown.isEmpty ? SheetSize.all : shown
    }
    var selectedSheet: SheetSize { SheetSize.all.first(where: { $0.id == sheetID }) ?? visibleSheets[0] }

    /// Where the selected paper is loaded (ET-8550). Remembered per paper, since fine art sheets
    /// usually go in the rear slot or feeder.
    var feed: PaperFeed {
        get {
            guard !Printer.feeds.isEmpty else { return .auto }
            return overrides[paperID]?.feed.flatMap(PaperFeed.init(rawValue:)) ?? .auto
        }
        set {
            var o = overrides[paperID] ?? PaperOverride()
            o.feed = newValue.rawValue
            overrides[paperID] = o
        }
    }

    var driverSettings: DriverSettings {
        DriverSettings(quality: printQuality,
                       highSpeed: flag(\.highSpeed, default: true),
                       overcoat: flag(\.overcoat), glossSmooth: flag(\.glossSmooth), bottomEdge: flag(\.bottomEdge),
                       feed: feed, thickPaper: flag(\.thickPaper))
    }

    /// Why the current sheet, feed and layout can't print together, or nil.
    var feedProblem: String? { driverSettings.problem(sheet: selectedSheet, borderless: mode == .bleed) }

    // MARK: Layout

    var layout: LayoutResult? {
        guard pixelSize.width > 0, pixelSize.height > 0 else { return nil }
        return LayoutEngine.compute(sheet: selectedSheet, mode: mode, orientation: orientation,
                                    pixels: pixelSize, dpi: sourceDPI,
                                    borderInches: border, customScale: customScale,
                                    hAlign: hAlign, vAlign: vAlign, half: halfPosition,
                                    cropMarks: cropMarks, halfLongInches: halfSize,
                                    bottomMargin: driverSettings.bottomMargin, crop: crop)
    }

    /// Units for lengths shown in the controls. Everything is stored in inches.
    var unitName: String { useCM ? "cm" : "in" }
    var unitFactor: Double { useCM ? 2.54 : 1 }

    var canPrint: Bool {
        guard selectedPaper != nil && !isBusy else { return false }
        if isPDF { return !selectedPages.isEmpty }
        return imageURL != nil
    }

    var summary: String {
        if isPDF {
            let total = pdfPageCount
            let sel = selectedPages
            if sel.isEmpty {
                return pageSelection.error ?? "No pages match that range."
            }
            let n = sel.count
            var s = "PDF, \(total) page\(total == 1 ? "" : "s")"
            if n < total { s += ", \(n) selected" }
            return s + "."
        }
        guard let l = layout else { return "Open or drop an image to begin." }
        let w = l.printed.width / 72
        let h = l.printed.height / 72
        // The photo's own drawn size sets its resolution, even where Fill crops part of it off.
        let ppi = Double(pixelSize.width) / max(Double(l.rect.width / 72), 0.01)
        var s = String(format: "Prints %.2f × %.2f %@", Double(w) * unitFactor, Double(h) * unitFactor, unitName)
        // Final size once trimmed at the outer edge of the white border.
        if l.trim.width > l.printed.width + 0.01 {
            s += String(format: ", %.2f × %.2f %@ with border",
                        Double(l.trim.width) / 72 * unitFactor, Double(l.trim.height) / 72 * unitFactor, unitName)
        }
        s += String(format: ", %.0f ppi", ppi)
        if let c = fillCrop, c.share > 0.005 {
            s += String(format: ", Fill crops %.0f%% of the %@", c.share * 100, c.wide ? "width" : "height")
        }
        if mode == .half {
            s += ", other half left free"
            if let most = l.halfMaxLong, halfSize * 72 > most + 0.5 {
                s += ", shrunk to fit the half"
            }
        }
        if mode == .custom {
            let printableW = (l.pageW - 2 * l.margin) / 72
            let printableH = (l.pageH - 2 * l.margin) / 72
            if Double(w) > printableW + 0.01 || Double(h) > printableH + 0.01 {
                s += ", larger than the printable area"
            }
        }
        return s
    }

    /// Resolution the photo prints at, pixels per inch of its drawn size (Fill's cropped part included).
    var printPPI: Double? {
        guard !isPDF, let l = layout, pixelSize.width > 0 else { return nil }
        return Double(pixelSize.width) / max(Double(l.rect.width / 72), 0.01)
    }

    /// Fill, bordered or borderless: how much of the photo's width or height falls outside its window.
    var fillCrop: (share: Double, wide: Bool)? {
        guard !isPDF, let l = layout, mode.choice == .fill else { return nil }
        let window = l.clip ?? CGRect(x: 0, y: 0, width: l.pageW, height: l.pageH)
        let cutW = max(1 - Double(window.width / max(l.rect.width, 1)), 0)
        let cutH = max(1 - Double(window.height / max(l.rect.height, 1)), 0)
        return cutW >= cutH ? (cutW, true) : (cutH, false)
    }

    /// Size problems shown in orange under the preview: low resolution, a heavy Fill crop.
    var sizeNote: String? {
        var notes: [String] = []
        if let ppi = printPPI, ppi < 180 {
            notes.append(ppi < 150 ? "Low resolution: may look soft or show pixels" : "A bit low on resolution for close viewing")
        }
        if let c = fillCrop, c.share > 0.25 {
            notes.append(String(format: "Fill cuts off %.0f%% of the photo's %@", c.share * 100, c.wide ? "width" : "height"))
        }
        return notes.isEmpty ? nil : notes.joined(separator: " · ")
    }

    /// What to ask about before printing, or nil: under 150 ppi, or Fill cutting more than a quarter.
    var sizeWarning: String? {
        var lines: [String] = []
        if let ppi = printPPI, ppi < 150 {
            lines.append(String(format: "This photo prints at %.0f ppi at this size, so it may look soft or show pixels. A smaller size or a larger file would look sharper.", ppi))
        }
        if let c = fillCrop, c.share > 0.25 {
            lines.append(String(format: "Fill cuts off %.0f%% of the photo's %@ to cover the %@. Fit keeps the whole photo.",
                                c.share * 100, c.wide ? "width" : "height", mode == .bleed ? "sheet" : "space inside the border"))
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n\n")
    }

    // MARK: Loading images

    func openPanel() {
        let p = NSOpenPanel()
        var types: [UTType] = [.tiff, .png, .jpeg]
        if pdfEnabled { types.append(.pdf) }
        p.allowedContentTypes = types
        p.canChooseDirectories = false
        p.allowsMultipleSelection = false
        if p.runModal() == .OK, let u = p.url { load(url: u) }
    }

    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            var url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else if let u = item as? URL {
                url = u
            }
            if let url = url {
                DispatchQueue.main.async { self.load(url: url) }
            }
        }
        return true
    }

    // MARK: Open prints (tabs)

    var currentIsBlank: Bool { imageURL == nil && logText.isEmpty }

    /// Photos still being read from disk, per tab, so a second photo is never loaded on top of one that is still opening.
    private var loading: Set<UUID> = []
    private var loadSeq: [UUID: Int] = [:]

    /// True when this tab already holds a photo or is still opening one.
    var currentInUse: Bool { imageURL != nil || loading.contains(activeID) }

    func sessionTitle(_ x: PrintSession) -> String {
        let url = (x.id == activeID) ? imageURL : x.imageURL
        return url?.displayName ?? "New print"
    }

    func sessionThumb(_ x: PrintSession) -> NSImage? {
        (x.id == activeID) ? preview : x.preview
    }

    /// Copies the live state into the active session's slot.
    private func snapshotActive() {
        guard let i = sessions.firstIndex(where: { $0.id == activeID }) else { return }
        var x = sessions[i]
        x.imageURL = imageURL; x.preview = preview; x.pixelSize = pixelSize
        x.sourceDPI = sourceDPI; x.sourceProfileName = sourceProfileName; x.dateTaken = dateTaken
        x.mode = mode; x.orientation = orientation; x.border = border
        x.customScale = customScale; x.halfSize = halfSize; x.copies = copies
        x.paperID = paperID; x.sheetID = sheetID
        x.hAlign = hAlign; x.vAlign = vAlign; x.halfPosition = halfPosition; x.crop = crop
        x.cropMarks = cropMarks; x.brightness = brightness; x.contrast = contrast; x.saturation = saturation; x.logText = logText
        x.pdfPageCount = pdfPageCount; x.pdfPage = pdfPage; x.pdfRange = pdfRange
        x.pdfFilter = pdfFilter; x.pdfReverse = pdfReverse
        sessions[i] = x
    }

    private func restore(_ x: PrintSession) {
        imageURL = x.imageURL; preview = x.preview; pixelSize = x.pixelSize
        sourceDPI = x.sourceDPI; sourceProfileName = x.sourceProfileName; dateTaken = x.dateTaken
        mode = x.mode; orientation = x.orientation; border = x.border
        customScale = x.customScale; halfSize = x.halfSize; copies = x.copies
        if !x.paperID.isEmpty { paperID = x.paperID }
        sheetID = x.sheetID
        hAlign = x.hAlign; vAlign = x.vAlign; halfPosition = x.halfPosition; crop = x.crop
        cropMarks = x.cropMarks; brightness = x.brightness; contrast = x.contrast; saturation = x.saturation; logText = x.logText
        pdfPageCount = x.pdfPageCount; pdfPage = x.pdfPage; pdfRange = x.pdfRange
        pdfFilter = x.pdfFilter; pdfReverse = x.pdfReverse
        pdfProgress = nil
        pendingSettings = nil
        if let p = x.pendingApply {
            apply(settings: p)
            if let i = sessions.firstIndex(where: { $0.id == x.id }) { sessions[i].pendingApply = nil }
        }
    }

    /// Blanks the live state. Paper, sheet size and color settings are kept, since those rarely
    /// change from one print to the next.
    private func clearLive() {
        imageURL = nil
        preview = nil
        pixelSize = .zero
        sourceDPI = 300
        sourceProfileName = ""
        dateTaken = nil
        pendingSettings = nil
        mode = .fit
        orientation = .auto
        customScale = 1
        halfSize = 0
        crop = nil
        brightness = 0
        contrast = 0
        saturation = 0
        copies = 1
        logText = ""
        pdfPageCount = 0
        pdfPage = 1
        pdfRange = ""
        pdfFilter = .all
        pdfReverse = false
        pdfProgress = nil
        pdfBlockedURL = nil
    }

    /// Parks the current print as a tab and starts a blank one.
    func newPrint() {
        guard !currentIsBlank else { return }
        snapshotActive()
        let fresh = PrintSession()
        sessions.append(fresh)
        activeID = fresh.id
        clearLive()
    }

    func switchTo(_ id: UUID) {
        guard id != activeID, let target = sessions.first(where: { $0.id == id }) else { return }
        snapshotActive()
        activeID = id
        restore(target)
    }

    func closeSession(_ id: UUID) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        if sessions.count == 1 {
            clearLive()
            return
        }
        if id == activeID {
            let next = sessions[i == 0 ? 1 : i - 1]
            sessions.remove(at: i)
            activeID = next.id
            restore(next)
        } else {
            sessions.remove(at: i)
        }
    }

    func load(url: URL) {
        if url.pathExtension.lowercased() == "pdf" {
            if !pdfEnabled {
                pdfBlockedURL = url
                return
            }
            pdfBlockedURL = nil
            loadPDF(url: url)
            return
        }
        pdfBlockedURL = nil
        // A load belongs to the tab that was showing when it started, even if you switch tabs before it finishes.
        let sid = activeID
        let seq = (loadSeq[sid] ?? 0) + 1
        loadSeq[sid] = seq
        loading.insert(sid)
        let settings = pendingSettings
        pendingSettings = nil
        logLine("Loading \(url.lastPathComponent)…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                DispatchQueue.main.async {
                    guard let self = self, self.loadSeq[sid] == seq else { return }
                    self.loading.remove(sid)
                    self.logLine("Could not open \(url.lastPathComponent).")
                }
                return
            }
            let props = (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any]) ?? [:]
            func num(_ key: CFString) -> Double {
                (props[key as String] as? NSNumber)?.doubleValue ?? 0
            }
            let w = num(kCGImagePropertyPixelWidth)
            let h = num(kCGImagePropertyPixelHeight)
            var dpi = num(kCGImagePropertyDPIWidth)
            if dpi < 1 { dpi = 300 }
            let profile = (props[kCGImagePropertyProfileName as String] as? String) ?? "no profile"
            let orientation = Int(num(kCGImagePropertyOrientation))
            let exif = (props[kCGImagePropertyExifDictionary as String] as? [String: Any]) ?? [:]
            let rawDate = (exif[kCGImagePropertyExifDateTimeOriginal as String] as? String)
                ?? (exif[kCGImagePropertyExifDateTimeDigitized as String] as? String)
            let taken = rawDate.flatMap { AppState.exifDate($0) }

            let opts: [String: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways as String: true,
                kCGImageSourceCreateThumbnailWithTransform as String: true,
                kCGImageSourceThumbnailMaxPixelSize as String: 1800,
                kCGImageSourceShouldCacheImmediately as String: true,
            ]
            let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)

            DispatchQueue.main.async {
                guard let self = self, self.loadSeq[sid] == seq else { return }
                self.loading.remove(sid)
                guard w > 0, h > 0 else {
                    self.logLine("Could not read the size of \(url.lastPathComponent).")
                    return
                }
                let image: NSImage? = thumb.map { NSImage(cgImage: $0, size: .zero) }
                var msg = "Loaded \(url.lastPathComponent): \(Int(w)) × \(Int(h)) px, \(Int(dpi)) ppi, \(profile)."
                if orientation > 1 {
                    msg += "\nNote: the file has an EXIF rotation flag, which is not applied when printing."
                }
                if sid == self.activeID {
                    self.imageURL = url
                    self.pixelSize = CGSize(width: w, height: h)
                    self.sourceDPI = dpi
                    self.sourceProfileName = profile
                    self.dateTaken = taken
                    self.customScale = 1
                    self.halfSize = 0
                    self.crop = nil
                    self.brightness = 0
                    self.contrast = 0
                    self.saturation = 0
                    if let p = settings { self.apply(settings: p) }
                    if let img = image { self.preview = img }
                    self.logLine(msg)
                } else if let i = self.sessions.firstIndex(where: { $0.id == sid }) {
                    // You switched tabs while this was opening: fill in the tab it was meant for.
                    var x = self.sessions[i]
                    x.imageURL = url
                    x.pixelSize = CGSize(width: w, height: h)
                    x.sourceDPI = dpi
                    x.sourceProfileName = profile
                    x.dateTaken = taken
                    x.customScale = 1
                    x.halfSize = 0
                    x.crop = nil
                    x.brightness = 0
                    x.contrast = 0
                    x.saturation = 0
                    x.preview = image
                    x.pendingApply = settings
                    x.logText = x.logText.isEmpty ? msg : x.logText + "\n" + msg
                    self.sessions[i] = x
                }
            }
        }
    }

    private func loadPDF(url: URL) {
        logLine("Loading \(url.lastPathComponent)…")
        clearLive()
        guard let doc = PDFPages.open(url) else {
            logLine("Could not open \(url.lastPathComponent) as a PDF. If it is password protected, save an unlocked copy first.")
            return
        }
        let n = doc.numberOfPages
        imageURL = url
        pdfPageCount = n
        pdfPage = 1
        pdfRange = ""
        pdfFilter = .all
        pdfReverse = false
        logLine("Loaded \(url.lastPathComponent): \(n) page\(n == 1 ? "" : "s").")
        if let page = doc.page(at: 1) {
            let size = PDFPages.pageSize(page)
            let px = CGSize(width: (Double(size.width) / 72 * Printer.targetPPI).rounded(),
                            height: (Double(size.height) / 72 * Printer.targetPPI).rounded())
            pixelSize = px
            sourceDPI = Printer.targetPPI
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let img = PDFPages.renderPreview(page, maxSide: 1800)
                DispatchQueue.main.async {
                    guard let self = self, self.imageURL == url else { return }
                    if let cg = img { self.preview = NSImage(cgImage: cg, size: .zero) }
                }
            }
        }
    }

    func goToPage(_ n: Int) {
        guard isPDF else { return }
        pdfPage = max(1, min(n, pdfPageCount))
        guard let url = imageURL, let doc = PDFPages.open(url), let page = doc.page(at: pdfPage) else { return }
        let size = PDFPages.pageSize(page)
        pixelSize = CGSize(width: (Double(size.width) / 72 * Printer.targetPPI).rounded(),
                           height: (Double(size.height) / 72 * Printer.targetPPI).rounded())
        let pg = pdfPage
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let img = PDFPages.renderPreview(page, maxSide: 1800)
            DispatchQueue.main.async {
                guard let self = self, self.pdfPage == pg, let cg = img else { return }
                self.preview = NSImage(cgImage: cg, size: .zero)
            }
        }
    }

    /// EXIF dates look like "2021:10:12 16:32:05". They carry no time zone, so they are read as local time.
    static func exifDate(_ text: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for fmt in ["yyyy:MM:dd HH:mm:ss", "yyyy:MM:dd"] {
            f.dateFormat = fmt
            if let d = f.date(from: t) { return d }
        }
        return nil
    }

    func startInbox() {
        inbox.start { [weak self] url in
            guard let self = self else { return }
            // A photo sent from Photoshop gets its own tab if the current one is already in use,
            // so it never replaces a print you are setting up.
            self.tab = .print
            if self.currentInUse { self.newPrint() }
            self.load(url: url)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: Settings snapshot and reprint

    func currentSettings() -> [String: String] {
        ["paperID": paperID, "sheetID": sheetID, "orientation": orientation.rawValue,
         "mode": mode.rawValue, "border": String(border), "customScale": String(customScale),
         "halfSize": String(halfSize),
         "brightness": String(brightness), "contrast": String(contrast), "saturation": String(saturation),
         "hAlign": hAlign.rawValue, "vAlign": vAlign.rawValue, "half": halfPosition.rawValue,
         "cropX": crop.map { String(Double($0.x)) } ?? "", "cropY": crop.map { String(Double($0.y)) } ?? "",
         "cropMarks": cropMarks ? "1" : "0", "intent": intent.rawValue,
         "blackPoint": blackPoint ? "1" : "0", "copies": String(copies),
         "overcoat": flag(\.overcoat) ? "1" : "0",
         "glossSmooth": flag(\.glossSmooth) ? "1" : "0", "bottomEdge": flag(\.bottomEdge) ? "1" : "0",
         "highSpeed": flag(\.highSpeed, default: true) ? "1" : "0",
         "feed": feed.rawValue, "thickPaper": flag(\.thickPaper) ? "1" : "0"]
    }

    func apply(settings d: [String: String]) {
        if let v = d["paperID"], papers.contains(where: { $0.id == v }) { paperID = v }
        if let v = d["sheetID"], SheetSize.all.contains(where: { $0.id == v }) { sheetID = v }
        if let v = d["orientation"], let o = PaperOrientation(rawValue: v) { orientation = o }
        if let v = d["mode"], let m = LayoutMode(rawValue: v) { mode = m }
        if let v = d["border"], let x = Double(v) { border = x }
        if let v = d["customScale"], let x = Double(v), x > 0 { customScale = x }
        halfSize = max(d["halfSize"].flatMap { Double($0) } ?? 0, 0)
        if let v = d["brightness"], let x = Double(v) { brightness = min(max(x, Tone.range.lowerBound), Tone.range.upperBound) }
        if let v = d["contrast"], let x = Double(v) { contrast = min(max(x, Tone.range.lowerBound), Tone.range.upperBound) }
        if let v = d["saturation"], let x = Double(v) { saturation = min(max(x, Tone.range.lowerBound), Tone.range.upperBound) }
        if let v = d["hAlign"], let a = HAlign(rawValue: v) { hAlign = a }
        if let x = d["cropX"].flatMap(Double.init), let y = d["cropY"].flatMap(Double.init) {
            crop = CGPoint(x: x, y: y)
        } else {
            crop = nil
        }
        if let v = d["vAlign"], let a = VAlign(rawValue: v) { vAlign = a }
        if let v = d["half"], let a = HalfPosition(rawValue: v) { halfPosition = a }
        if let v = d["cropMarks"] { cropMarks = (v == "1") }
        if let v = d["intent"], let i = Intent(rawValue: v) { intent = i }
        if let v = d["blackPoint"] { blackPoint = (v == "1") }
        if let v = d["copies"], let c = Int(v), c > 0 { copies = c }
        if let v = d["overcoat"] { setFlag(\.overcoat, v == "1") }
        if let v = d["glossSmooth"] { setFlag(\.glossSmooth, v == "1") }
        if let v = d["bottomEdge"] { setFlag(\.bottomEdge, v == "1") }
        if let v = d["highSpeed"] { setFlag(\.highSpeed, v == "1") }
        if !Printer.feeds.isEmpty, let v = d["feed"], let f = PaperFeed(rawValue: v) { feed = f }
        if let v = d["thickPaper"] { setFlag(\.thickPaper, v == "1") }
    }

    /// Loads a saved copy of a past print back in with the settings it was printed with.
    func reprint(_ r: PrintRecord) {
        guard let folder = r.folder, let name = r.sourceName else { return }
        tab = .print
        // Like a photo sent from Photoshop: if this print is already in use, park it as a tab first.
        if currentInUse { newPrint() }
        pendingSettings = r.settings
        load(url: URL(fileURLWithPath: folder).appendingPathComponent(name))
    }

    /// Builds the printable test chart and loads it like any other image.
    func loadTestChart() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let u = try TestChart.make()
                DispatchQueue.main.async {
                    self?.tab = .print
                    self?.load(url: u)
                }
            } catch {
                DispatchQueue.main.async { self?.logLine("Error: \(error.localizedDescription)") }
            }
        }
    }

    // MARK: Printing

    /// Sends the print the person was just warned about, without asking the printer again.
    func printAnyway() {
        printWarning = nil
        startPrint(dryRun: false, skipChecks: true)
    }

    /// Prints, and stops the resolution and crop check from now on (Settings > Printer or the View menu turns it back on).
    func printAndStopSizeCheck() {
        checkPrintSize = false
        logLine("Resolution and crop warning turned off. Turn it back on in Settings > Printer, or the View menu.")
        printAnyway()
    }

    /// Prints, and stops comparing the printer's paper setting from now on (Settings > Printer or the View menu turns it back on).
    func printAndStopPaperCheck() {
        checkPaperSize = false
        logLine("Paper setting warning turned off. Turn it back on in Settings > Printer, or the View menu.")
        printAnyway()
    }

    func startPrint(dryRun: Bool, skipChecks: Bool = false) {
        if isPDF { startPDFPrint(dryRun: dryRun, skipChecks: skipChecks); return }
        guard !isBusy, let url = imageURL, let paper = selectedPaper, let lay = layout else { return }
        if !dryRun && !skipChecks && checkPrintSize, let warning = sizeWarning {
            logLine("Not sent yet. " + warning)
            printWarningIsPaper = false
            printWarningIsSize = true
            printWarning = warning
            return
        }
        if !dryRun {
            guard let found = Spooler.resolveQueue(queue) else {
                logLine("No \(Printer.model) print queue found. Add the printer in System Settings > Printers & Scanners using the Epson driver, then try again.")
                return
            }
            if let problem = feedProblem {
                logLine(problem)
                return
            }
            if found != queue {
                logLine("Print queue \"\(queue)\" was not found, using \"\(found)\" instead.")
                queue = found
            }
        }
        let job = PrintJob(imageURL: url, pixels: pixelSize, layout: lay, sheet: selectedSheet,
                           paper: paper, intent: intent, blackPoint: blackPoint,
                           tagWithPaperProfile: tagWithPaperProfile, queue: queue, copies: copies,
                           driver: driverSettings, tone: tone)
        let settingsSnapshot = currentSettings()
        let allowedUntil = allowQueueUntil
        let q = queue
        let sheetSnapshot = selectedSheet
        let cmSnapshot = useCM
        let paperSnapshot = checkPaperSize
        let previewSnapshot = preview
        let modeSnapshot = mode.rawValue
        isBusy = true
        if !dryRun { sendState = .sending }
        logLine(dryRun ? "Rendering PDF…" : "Preparing print…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if !dryRun {
                switch Spooler.preflight(queue: q) {
                case .ok:
                    break
                case .offline(let msg):
                    DispatchQueue.main.async { self?.isBusy = false; self?.sendState = .idle; self?.logLine(msg) }
                    return
                case .queued(let n):
                    if Date() >= allowedUntil {
                        DispatchQueue.main.async {
                            self?.isBusy = false
                            self?.sendState = .idle
                            self?.allowQueueUntil = Date().addingTimeInterval(20)
                            self?.logLine("\(n) job\(n == 1 ? " is" : "s are") already in the print queue, so nothing new was sent. Press Print again within 20 seconds to send this one anyway, or use Cancel all jobs.")
                        }
                        return
                    }
                }
            }
            if !dryRun && !skipChecks {
                let found = PrinterCheck.warnings(queue: q, sheet: sheetSnapshot, useCM: cmSnapshot,
                                                  checkPaper: paperSnapshot)
                if !found.all.isEmpty {
                    DispatchQueue.main.async {
                        self?.isBusy = false
                        self?.sendState = .idle
                        self?.logLine("Not sent yet. " + found.all.joined(separator: " "))
                        self?.printWarningIsPaper = found.paper != nil
                        self?.printWarningIsSize = false
                        self?.printWarning = found.all.joined(separator: "\n\n")
                    }
                    return
                }
                if let note = found.note { DispatchQueue.main.async { self?.logLine(note) } }
            }
            do {
                let result = try job.run(dryRun: dryRun)
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.isBusy = false
                    self.logLine(result)
                    if !dryRun {
                        self.markSent()
                        PrintStats.shared.record(job: job, resultText: result,
                                                 coverage: Coverage.estimate(previewSnapshot),
                                                 mode: modeSnapshot,
                                                 thumbnail: previewSnapshot,
                                                 settings: settingsSnapshot)
                        PrintStats.shared.refreshAfterPrint(queue: self.queue)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isBusy = false
                    self?.sendState = .idle
                    self?.logLine("Error: \(error.localizedDescription)")
                }
            }
        }
    }

    private func startPDFPrint(dryRun: Bool, skipChecks: Bool) {
        guard !isBusy, let url = imageURL, let paper = selectedPaper else { return }
        let pages = selectedPages
        guard !pages.isEmpty else { logLine("No pages selected."); return }
        if !dryRun {
            guard let found = Spooler.resolveQueue(queue) else {
                logLine("No \(Printer.model) print queue found. Add the printer in System Settings > Printers & Scanners using the Epson driver, then try again.")
                return
            }
            if let problem = feedProblem {
                logLine(problem)
                return
            }
            if found != queue {
                logLine("Print queue \"\(queue)\" was not found, using \"\(found)\" instead.")
                queue = found
            }
        }
        let settings = LayoutSettings(mode: mode, orientation: orientation, border: border,
                                       customScale: customScale, hAlign: hAlign, vAlign: vAlign,
                                       half: halfPosition, cropMarks: cropMarks, halfSize: halfSize,
                                       bottomMargin: driverSettings.bottomMargin, crop: crop)
        let job = PDFPrintJob(url: url, pages: pages, settings: settings, sheet: selectedSheet,
                              paper: paper, intent: intent, blackPoint: blackPoint,
                              tagWithPaperProfile: tagWithPaperProfile, queue: queue, copies: copies,
                              driver: driverSettings, tone: tone)
        let settingsSnapshot = currentSettings()
        let previewSnapshot = preview
        let modeSnapshot = mode.rawValue
        let q = queue
        let sheetSnapshot = selectedSheet
        let cmSnapshot = useCM
        let paperSnapshot = checkPaperSize
        pdfStop.set(false)
        isBusy = true
        if !dryRun { sendState = .sending }
        logLine(dryRun ? "Rendering PDF preview…" : "Preparing PDF print (\(pages.count) page\(pages.count == 1 ? "" : "s"))…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if !dryRun {
                switch Spooler.preflight(queue: q) {
                case .ok: break
                case .offline(let msg):
                    DispatchQueue.main.async { self?.isBusy = false; self?.sendState = .idle; self?.logLine(msg) }
                    return
                case .queued(let n):
                    if Date() >= (self?.allowQueueUntil ?? .distantPast) {
                        DispatchQueue.main.async {
                            self?.isBusy = false
                            self?.sendState = .idle
                            self?.allowQueueUntil = Date().addingTimeInterval(20)
                            self?.logLine("\(n) job\(n == 1 ? " is" : "s are") already in the print queue, so nothing new was sent. Press Print again within 20 seconds to send anyway, or use Cancel all jobs.")
                        }
                        return
                    }
                }
            }
            if !dryRun && !skipChecks {
                let found = PrinterCheck.warnings(queue: q, sheet: sheetSnapshot, useCM: cmSnapshot,
                                                  checkPaper: paperSnapshot)
                if !found.all.isEmpty {
                    DispatchQueue.main.async {
                        self?.isBusy = false
                        self?.sendState = .idle
                        self?.logLine("Not sent yet. " + found.all.joined(separator: " "))
                        self?.printWarningIsPaper = found.paper != nil
                        self?.printWarning = found.all.joined(separator: "\n\n")
                    }
                    return
                }
                if let note = found.note { DispatchQueue.main.async { self?.logLine(note) } }
            }
            do {
                let stop = self?.pdfStop ?? StopFlag()
                let out = try job.run(dryRun: dryRun,
                                      progress: { msg in DispatchQueue.main.async { self?.pdfProgress = msg } },
                                      shouldStop: { stop.isSet })
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.isBusy = false
                    self.pdfProgress = nil
                    self.logLine(out.text)
                    if !dryRun {
                        self.markSent()
                        PrintStats.shared.recordPDF(url: url, paper: paper, sheet: self.selectedSheet,
                                                    layout: out.firstLayout, pagesSent: out.pagesSent,
                                                    jobIDs: out.jobIDs,
                                                    coverage: Coverage.estimate(previewSnapshot),
                                                    mode: modeSnapshot, thumbnail: previewSnapshot,
                                                    settings: settingsSnapshot)
                        PrintStats.shared.refreshAfterPrint(queue: self.queue)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isBusy = false
                    self?.sendState = .idle
                    self?.pdfProgress = nil
                    self?.logLine("Error: \(error.localizedDescription)")
                }
            }
        }
    }

    func stopPDFPrint() {
        pdfStop.set(true)
        logLine("Stopping after the current page…")
    }

    /// Shows "Sent to printer" on the Print button for a moment, then goes back to normal.
    private func markSent() {
        sendState = .sent
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.sendState == .sent { self?.sendState = .idle }
        }
    }

    /// Cancels every job waiting in or running through the printer's queue, and drops those jobs
    /// from the print history, since they never finished printing.
    /// Cancelling a job that is already being sent to the printer is the likeliest way to knock the
    /// printer offline, so that case asks for a second press first.
    func cancelAllJobs() {
        let q = queue
        let allowedUntil = allowCancelUntil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if CUPS.printer(q)?.isPrinting == true && Date() >= allowedUntil {
                DispatchQueue.main.async {
                    self?.isBusy = false
                    self?.allowCancelUntil = Date().addingTimeInterval(20)
                    self?.logLine("A job is being sent to the printer right now. Cancelling it from the Mac can knock the printer offline. It is safer to stop it with the printer's own cancel button. Press Cancel all jobs again within 20 seconds to cancel from the Mac anyway.")
                }
                return
            }
            // Job IDs look like "EPSON_SC_P900_Series-12", the same form the history stores.
            let queued = CUPS.jobs(q).map(\.fullID)
            CUPS.cancelAll(q)
            Thread.sleep(forTimeInterval: 4)
            let wentOffline = CUPS.printer(q)?.isOffline ?? false
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isBusy = false
                let stats = PrintStats.shared
                let doomed = stats.records.filter { !$0.jobID.isEmpty && queued.contains($0.jobID) }
                for r in doomed { stats.deleteRecord(r.id) }
                if queued.isEmpty {
                    self.logLine("Print queue was already empty.")
                } else {
                    let n = queued.count
                    self.logLine("Cancelled \(n) print job\(n == 1 ? "" : "s") and removed \(doomed.count) from history.")
                }
                if wentOffline {
                    self.logLine("The printer now shows as offline. Switch it off and on again, wait a minute, then print.")
                }
            }
        }
    }

    func logLine(_ s: String) {
        var lines = logText.isEmpty ? [] : logText.components(separatedBy: "\n")
        lines.append(contentsOf: s.components(separatedBy: "\n"))
        if lines.count > 40 { lines = Array(lines.suffix(40)) }
        logText = lines.joined(separator: "\n")

        let stamp = Self.logTimeFormat.string(from: Date())
        for part in s.components(separatedBy: "\n") where !part.isEmpty {
            activity.append("\(stamp)  \(part)")
        }
        if activity.count > 500 { activity = Array(activity.suffix(500)) }
    }

    private static let logTimeFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}
