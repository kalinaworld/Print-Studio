import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Controls

struct ControlsPane: View {
    @EnvironmentObject var s: AppState

    private let numberFormat = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2))

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                imageInfo

                section("Paper") {
                    HStack {
                        Picker("", selection: $s.paperID) {
                            ForEach(s.visiblePapers) { p in
                                Text(p.name).tag(p.id)
                            }
                        }
                        .labelsHidden()
                        Button("Edit…") { s.openSettings(.papers) }
                    }
                    if let p = s.selectedPaper {
                        Text("Printer media: \(Printer.mediaName(p.mediaCode))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                section("Sheet") {
                    // Like the Paper row: the sizes, then Sizes… to choose which are listed. Buttons only while
                    // the names fit beside it; a long list or long names get a menu.
                    let names = s.visibleSheets.map(\.name)
                    let asButtons = names.count <= 4 && names.joined().count <= 20
                    HStack {
                        if asButtons {
                            Picker("", selection: $s.sheetID) {
                                ForEach(s.visibleSheets) { sh in
                                    Text(sh.name).tag(sh.id)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .fixedSize()
                            Spacer(minLength: 8)
                        } else {
                            Picker("", selection: $s.sheetID) {
                                ForEach(s.visibleSheets) { sh in
                                    Text(sh.name).tag(sh.id)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                        }
                        Button("Sizes…") { s.openSettings(.sheets) }
                            .help("Choose which sheet sizes are listed")
                    }
                    if !Printer.feeds.isEmpty {
                        Picker("Feed", selection: Binding(get: { s.feed }, set: { s.feed = $0 })) {
                            ForEach(Printer.feeds) { f in
                                Text(f.label).tag(f)
                            }
                        }
                        .pickerStyle(.menu)
                        Text(s.feed.note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let problem = s.feedProblem {
                        Text(problem)
                            .font(.caption)
                            .foregroundStyle(Color.orange)
                    } else if s.layout?.autoBorderless == true {
                        Text(Printer.borderlessExtra == 0
                             ? "Reaches the paper's edge, so it prints borderless. Epson enlarges the page slightly: a few millimeters are trimmed off the edges that touch the paper's edge."
                             : "Reaches the paper's edge, so it prints borderless.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if s.mode == .bleed && Printer.borderlessExtra == 0 {
                        Text("Borderless: Epson enlarges the page slightly, so a few millimeters are trimmed off each edge.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Picker("", selection: $s.orientation) {
                        ForEach(PaperOrientation.allCases) { o in
                            Text(o.label).tag(o)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Divider().opacity(0.6)
                section("Layout") {
                    Picker("", selection: Binding(get: { s.mode.choice },
                                                  set: { if $0 != s.mode.choice { s.mode = $0 } })) {
                        ForEach(LayoutMode.choices) { m in
                            Text(m.label).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    if s.mode.choice == .fill {
                        switchRow("Borderless", Binding(get: { s.mode == .bleed }, set: { s.mode = $0 ? .bleed : .fill }),
                                  help: "Prints to the paper's edge with the printer's borderless setting, with no white border")
                    }

                    if s.mode != .bleed {
                        HStack {
                            Text("Border")
                            Slider(value: borderBinding, in: 0...(LayoutEngine.maxBorderInches * s.unitFactor))
                            TextField("0", value: borderBinding, format: numberFormat)
                                .frame(width: 50)
                            Text(s.unitName)
                        }
                    }
                    if s.mode == .custom {
                        if s.customFrame == nil {
                            HStack {
                                Text("Scale")
                                TextField("100", value: scaleBinding, format: numberFormat)
                                    .frame(width: 70)
                                Text("%")
                            }
                        }
                        HStack {
                            Text("W")
                            TextField("", value: widthBinding, format: numberFormat)
                                .frame(width: 60)
                            Text("H")
                            TextField("", value: heightBinding, format: numberFormat)
                                .frame(width: 60)
                            Text(s.unitName)
                            Spacer(minLength: 0)
                            Toggle("Keep ratio", isOn: keepRatioBinding)
                        }
                        if s.customFrame != nil {
                            Text("The photo covers this size and the rest is cropped. Drag the photo to pick which part is kept.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if s.mode == .half {
                        Picker("", selection: $s.halfPosition) {
                            ForEach(HalfPosition.allCases) { h in
                                Text(h.label).tag(h)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        HStack {
                            Text("W")
                            TextField("", value: halfWidthBinding, format: numberFormat)
                                .frame(width: 60)
                            Text("H")
                            TextField("", value: halfHeightBinding, format: numberFormat)
                                .frame(width: 60)
                            Text(s.unitName)
                            Spacer(minLength: 0)
                            Button("Fill half") { s.halfSize = 0 }
                                .controlSize(.small)
                                .disabled(s.halfSize == 0)
                        }
                        Text("Leaves the other half free for a second print of the same size, at least \(halfGapText) away.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if s.mode.choice == .fill {
                        Text(s.mode == .bleed ? "Covers the whole sheet and crops the rest. Drag the photo, or use the buttons below, to pick which part is kept."
                                              : "Covers the space inside the border and crops the rest. Drag the photo, or use the buttons below, to pick which part is kept.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if s.mode == .fit || s.mode.choice == .fill || s.mode == .custom {
                        // After the photo was dragged (Fill), no button shows as chosen; pressing one snaps to it.
                        let dragged = s.crop != nil && s.mode.choice == .fill
                        Picker("", selection: Binding<VAlign?>(get: { dragged ? nil : s.vAlign },
                                                               set: { if let v = $0 { s.vAlign = v; if s.mode != .custom { s.crop = nil } } })) {
                            ForEach(VAlign.allCases) { v in
                                Text(v.label).tag(Optional(v))
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        Picker("", selection: Binding<HAlign?>(get: { dragged ? nil : s.hAlign },
                                                               set: { if let h = $0 { s.hAlign = h; if s.mode != .custom { s.crop = nil } } })) {
                            ForEach(HAlign.allCases) { h in
                                Text(h.label).tag(Optional(h))
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                    Toggle("Crop marks", isOn: $s.cropMarks)
                        .disabled(s.mode == .bleed)
                    if !s.cropMarks && (s.mode == .fit || s.mode == .fill) && s.border > 0 {
                        Text("Border is the white edge from the paper's edge to the photo\(Printer.marginNote).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if s.cropMarks && s.mode != .bleed {
                        Text(s.border > 0 ? "Marks sit at the outer edge of the border, so you trim there."
                                          : "Add a border above and the marks will sit at its outer edge.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Divider().opacity(0.6)
                section("Color") {
                    Picker("", selection: $s.intent) {
                        ForEach(Intent.allCases) { i in
                            Text(i.label).tag(i)
                        }
                    }
                    .labelsHidden()
                    GamutAdviceView()
                    switchRow("Black point compensation", $s.blackPoint,
                              help: "Maps the photo's darkest black to the paper's darkest black so shadows keep their detail")

                    subhead("Preview")
                    switchRow("Soft proof", $s.softProof,
                              help: "Shows the photo on screen as the chosen paper and intent will render it, using the same conversion as the print")
                    if s.softProof {
                        switchRow("Simulate paper white and black", $s.simulatePaper,
                                  help: "Keeps the paper's own white and black instead of mapping them to screen white and black. Matte papers look flatter and a little warmer, like the real print.",
                                  indent: true)
                    }
                    switchRow("Highlight colors it can't print", $s.showGamut,
                              help: "Paints the out-of-gamut colors magenta on the page preview, using the paper and intent chosen here")

                    HStack {
                        subhead("Adjust")
                        Spacer()
                        Button("Reset all") { s.brightness = 0; s.contrast = 0; s.saturation = 0 }
                            .controlSize(.small)
                            .disabled(s.tone.isNeutral)
                    }
                    ToneSlider(title: "Brightness", value: $s.brightness)
                    ToneSlider(title: "Contrast", value: $s.contrast)
                    ToneSlider(title: "Saturation", value: $s.saturation)
                    Text("Brightness and contrast keep pure black and white put. Everything here applies to the print, the preview and the soft proof.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if s.isPDF {
                    Divider().opacity(0.6)
                    section("Pages") {
                        HStack(spacing: 10) {
                            Button { s.goToPage(s.pdfPage - 1) } label: { Image(systemName: "chevron.left") }
                                .disabled(s.pdfPage <= 1)
                            Text("Page \(s.pdfPage) of \(s.pdfPageCount)")
                                .monospacedDigit()
                                .frame(minWidth: 110)
                            Button { s.goToPage(s.pdfPage + 1) } label: { Image(systemName: "chevron.right") }
                                .disabled(s.pdfPage >= s.pdfPageCount)
                            Spacer(minLength: 0)
                        }
                        HStack {
                            Text("Print pages")
                            TextField("All", text: $s.pdfRange)
                                .textFieldStyle(.roundedBorder)
                        }
                        Picker("", selection: $s.pdfFilter) {
                            ForEach(PageFilter.allCases) { f in Text(f.label).tag(f) }
                        }
                        .pickerStyle(.segmented).labelsHidden()
                        Toggle("Last page first", isOn: $s.pdfReverse)
                        Text(s.pageSelection.error == nil ? "Pages: \(s.selectedPages.isEmpty ? "none" : "\(s.selectedPages.count) selected")" : s.pageSelection.error!)
                            .font(.caption)
                            .foregroundStyle(s.pageSelection.error == nil ? Color.secondary : Color.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Divider().opacity(0.6)
                section("Print") {
                    if !s.isPDF {
                        Stepper("Copies: \(s.copies)", value: $s.copies, in: 1...20)
                            .padding(.bottom, 4)
                    }
                    Button { s.startPrint(dryRun: false) } label: {
                        HStack(spacing: 8) {
                            if s.sendState == .sending {
                                ProgressView().controlSize(.small)
                            } else if s.sendState == .sent {
                                Image(systemName: "checkmark")
                            }
                            Text(printButtonTitle)
                        }
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!s.canPrint)
                    if let progress = s.pdfProgress {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(progress)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Button(role: .destructive) { s.stopPDFPrint() } label: {
                            Text("Stop").frame(maxWidth: .infinity)
                        }
                        .controlSize(.large)
                    }
                    HStack(spacing: 10) {
                        Button { s.startPrint(dryRun: true) } label: {
                            Text(s.isPDF ? "Preview pages" : "Preview PDF").frame(maxWidth: .infinity)
                        }
                        .disabled(!s.canPrint)
                        Button(role: .destructive) { s.cancelAllJobs() } label: {
                            Text("Cancel all jobs").frame(maxWidth: .infinity)
                        }
                        .help("Clears every job from the \(Printer.model) print queue")
                    }
                    .controlSize(.large)
                    Picker("", selection: $s.printQuality) {
                        ForEach(PrintQuality.allCases, id: \.self) { q in
                            Text(q.label).tag(q)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text("\(s.printQuality.note) · driver color management off.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                DisclosureGroup("Extras (this paper)") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Printer.extras) { x in
                            Toggle(x.label, isOn: Binding(get: { s.flag(x.key, default: x.defaultValue) },
                                                          set: { s.setFlag(x.key, $0) }))
                        }
                        Text(Printer.extrasNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 6)
                }

                if let last = s.logText.components(separatedBy: "\n")
                    .last(where: { !$0.isEmpty && !$0.hasPrefix("lp ") }) {
                    // Just the latest plain-language message; the full detail lives on the Log tab.
                    Button { s.tab = .log } label: {
                        Text(last)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .help("Open the Log tab for the full details")
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 20)
        }
        .background(s.palette.panel)
    }

    // MARK: pieces

    private var imageInfo: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(s.imageURL.map { $0.displayName + "." + $0.pathExtension } ?? "No image")
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            if s.imageURL != nil {
                Text("\(Int(s.pixelSize.width)) × \(Int(s.pixelSize.height)) px · \(Int(s.sourceDPI)) ppi · \(s.sourceProfileName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if s.showDateTaken { dateTakenLine }
            }
        }
    }

    private var printButtonTitle: String {
        switch s.sendState {
        case .sending: return s.isPDF ? "Printing…" : "Sending…"
        case .sent: return "Sent to printer"
        case .idle:
            if s.isPDF {
                let n = s.selectedPages.count
                return n == 1 ? "Print 1 page" : "Print \(n) pages"
            }
            return s.copies > 1 ? "Print \(s.copies) copies" : "Print"
        }
    }

    /// The date the photo was taken, to write on the back of the print. Same style as the line above it.
    @ViewBuilder private var dateTakenLine: some View {
        if let d = s.dateTaken {
            Text("Date photo taken: \(d.formatted(date: .abbreviated, time: .omitted))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .help("Photo taken \(d.formatted(date: .long, time: .shortened))")
        } else if !s.isPDF {
            Text("Date photo taken: not in this file")
                .font(.caption)
                .foregroundStyle(.secondary)
                .help("This file has no capture date in its metadata")
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.caption.weight(.semibold))
                .tracking(1.2)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            content()
        }
    }

    /// A label on the left and a small switch on the right.
    private func switchRow(_ title: String, _ isOn: Binding<Bool>, help: String = "", indent: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.leading, indent ? 16 : 0)
        .help(help)
    }

    private func subhead(_ title: String) -> some View {
        Text(title)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.top, 2)
    }

    private var halfWidthBinding: Binding<Double> { halfSideBinding(width: true) }
    private var halfHeightBinding: Binding<Double> { halfSideBinding(width: false) }

    /// One side of the half-sheet photo. Typing either side sets the other from the photo's shape.
    private func halfSideBinding(width: Bool) -> Binding<Double> {
        Binding(get: {
                    guard let r = s.layout?.rect else { return 0 }
                    return Double(width ? r.width : r.height) / 72 * s.unitFactor
                },
                set: { v in
                    let side = Double(width ? s.pixelSize.width : s.pixelSize.height)
                    let long = Double(max(s.pixelSize.width, s.pixelSize.height))
                    guard v > 0, side > 0, let r = s.layout?.rect else { return }
                    // Leaving the field without a real change keeps "fill" as it is.
                    let shown = Double(width ? r.width : r.height) / 72 * s.unitFactor
                    if abs(v - shown) < 0.006 { return }
                    s.halfSize = v / s.unitFactor * long / side
                })
    }

    private var scaleBinding: Binding<Double> {
        Binding(get: { s.customScale * 100 },
                set: { v in if v > 0 { s.customScale = v / 100 } })
    }

    private var borderBinding: Binding<Double> {
        Binding(get: { s.border * s.unitFactor },
                set: { v in s.border = max(0, v) / s.unitFactor })
    }

    private var halfGapText: String {
        let inches = s.cropMarks ? LayoutEngine.halfGapWithMarks(markScale: s.selectedSheet.markScale) / 72 : LayoutEngine.halfGap / 72
        return s.useCM ? String(format: "%.1f cm", inches * 2.54) : String(format: "%.2g in", inches)
    }

    /// The photo's size at the current scale, inches.
    private var scaledSize: CGSize {
        CGSize(width: Double(s.pixelSize.width) / max(s.sourceDPI, 1) * s.customScale,
               height: Double(s.pixelSize.height) / max(s.sourceDPI, 1) * s.customScale)
    }

    /// Off: W and H are set apart and the photo is cropped to them, starting from its current size.
    /// Back on: the photo returns to its own ratio, as wide as the frame was.
    private var keepRatioBinding: Binding<Bool> {
        Binding(get: { s.customFrame == nil },
                set: { keep in
                    if keep {
                        if let f = s.customFrame, s.pixelSize.width > 0 {
                            s.customScale = Double(f.width) * s.sourceDPI / Double(s.pixelSize.width)
                        }
                        s.customFrame = nil
                    } else {
                        s.customFrame = scaledSize
                    }
                    s.crop = nil
                })
    }

    private var widthBinding: Binding<Double> {
        Binding(get: { Double(s.customFrame?.width ?? scaledSize.width) * s.unitFactor },
                set: { v in
                    if v > 0, let f = s.customFrame {
                        s.customFrame = CGSize(width: v / s.unitFactor, height: f.height)
                    } else if v > 0, s.pixelSize.width > 0 {
                        s.customScale = (v / s.unitFactor) * s.sourceDPI / Double(s.pixelSize.width)
                    }
                })
    }

    private var heightBinding: Binding<Double> {
        Binding(get: { Double(s.customFrame?.height ?? scaledSize.height) * s.unitFactor },
                set: { v in
                    if v > 0, let f = s.customFrame {
                        s.customFrame = CGSize(width: f.width, height: v / s.unitFactor)
                    } else if v > 0, s.pixelSize.height > 0 {
                        s.customScale = (v / s.unitFactor) * s.sourceDPI / Double(s.pixelSize.height)
                    }
                })
    }
}

// MARK: - Gamut suggestion

struct GamutAdviceView: View {
    @EnvironmentObject var s: AppState

    /// A calm note about colors this paper can't print. It only looks like a warning when those colors
    /// move a lot (an average shift of 10 or more, where the difference is obvious). There's no Auto-fit:
    /// lowering saturation for the whole photo dulled colors that printed fine.
    var body: some View {
        if let tip = s.gamutTip, let r = s.gamutReport {
            let strong = r.meanShift >= 10
            let pct = r.outFraction * 100
            let pctText = pct < 10 ? String(format: "%.1f%%", pct) : String(format: "%.0f%%", pct)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: strong ? "exclamationmark.triangle.fill" : "info.circle")
                        .foregroundStyle(strong ? s.palette.accent : Color.secondary)
                    Text("About \(pctText) of this photo is outside what this paper can print. Relative keeps everything else exact; Perceptual compresses all colors to fit." + (strong ? " Those colors move a lot here, so compare both with Preview PDF." : ""))
                        .font(.caption)
                        .foregroundStyle(strong ? Color.primary : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    if let target = tip.suggest {
                        Button("Use \(target.label)") { s.intent = target }
                    }
                    if !s.showGamut {
                        Button("Show where") { s.showGamut = true }
                    }
                }
                .controlSize(.small)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(s.palette.tile))
            .overlay(RoundedRectangle(cornerRadius: 6)
                .strokeBorder(strong ? s.palette.accent.opacity(0.6) : Color.clear, lineWidth: 1))
        }
    }
}

/// One -50...50 tone slider: name and value on top, the slider full width below.
struct ToneSlider: View {
    let title: String
    @Binding var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(title)
                Spacer()
                Text(String(format: "%+d", Int(value.rounded())))
                    .monospacedDigit()
                    .foregroundStyle(value == 0 ? .secondary : .primary)
                Button { value = 0 } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .disabled(value == 0)
                .help("Reset \(title.lowercased())")
            }
            Slider(value: $value, in: Tone.range, step: 1)
                .controlSize(.small)
        }
    }
}
