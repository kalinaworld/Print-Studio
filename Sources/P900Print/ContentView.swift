import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var s: AppState
    @ObservedObject private var mon = PrinterMonitor.shared
    @Environment(\.openWindow) private var openWindow

    /// The status pill only appears when there is something to report.
    private var showStatus: Bool {
        switch mon.phase {
        case .printing, .waiting, .offline: return true
        case .idle, .unknown: return false
        }
    }

    var body: some View {
        Group {
            if s.tab == .log {
                LogView()
            } else if s.tab == .print {
                VStack(spacing: 0) {
                    if s.sessions.count > 1 { SessionStrip() }
                    HStack(spacing: 0) {
                    PreviewPane()
                        .frame(minWidth: 440)
                    Divider()
                    ControlsPane()
                        .frame(width: 380)
                    }
                }
            } else {
                StatsView()
            }
        }
        .frame(minWidth: 820, minHeight: 600)
        .background(s.palette.bg)
        .fontDesign(.monospaced)
        .tint(s.palette.accent)
        .preferredColorScheme(.dark)
        .onReceive(Timer.publish(every: 300, on: .main, in: .common).autoconnect()) { _ in
            s.themeTick += 1
        }
        .onAppear { mon.refresh(queue: s.queue) }
        .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
            mon.refresh(queue: s.queue)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { s.newPrint() } label: {
                    Label("New print", systemImage: "square.and.pencil")
                }
                .help("New print: park this one as a tab and start fresh (Cmd-N)")
                .disabled(s.currentIsBlank || s.tab != .print)
            }
            ToolbarItem(placement: .navigation) {
                Menu {
                    Picker("Theme", selection: $s.themeID) {
                        ForEach(s.themes) { t in
                            Text(t.displayName).tag(t.id)
                        }
                        Text(Theme.autoName).tag(Theme.autoID)
                    }
                    .pickerStyle(.inline)
                    Divider()
                    Button("Settings…") { openWindow(id: "settings") }
                } label: {
                    Image(systemName: "paintpalette")
                }
                .help("Theme and settings")
            }
            ToolbarItem(placement: .primaryAction) {
                if showStatus { StatusPill() }
            }
            ToolbarItem(placement: .principal) {
                Picker("", selection: $s.tab) {
                    Text("Print").tag(AppTab.print)
                    Text("Printer").tag(AppTab.printer)
                    Text("Log").tag(AppTab.log)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
            s.handleDrop(providers)
        }
        .onChange(of: s.queueWindowRequest) { _ in openWindow(id: "queue") }
        .sheet(isPresented: $s.showPrinterChooser) {
            // First run has nothing to cancel back to.
            PrinterChooser(canCancel: UserDefaults.standard.bool(forKey: "printerChosen")) {
                s.showPrinterChooser = false
            }
            .environmentObject(s)
            .fontDesign(.monospaced)
            .tint(s.palette.accent)
            .preferredColorScheme(.dark)
            .interactiveDismissDisabled(!UserDefaults.standard.bool(forKey: "printerChosen"))
        }
    }
}

// MARK: - Open prints

struct SessionStrip: View {
    @EnvironmentObject var s: AppState

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(s.sessions) { x in
                    let active = x.id == s.activeID
                    HStack(spacing: 0) {
                        Button { s.switchTo(x.id) } label: {
                            HStack(spacing: 6) {
                                if let t = s.sessionThumb(x) {
                                    Image(nsImage: t).resizable().scaledToFill()
                                        .frame(width: 22, height: 22)
                                        .clipShape(RoundedRectangle(cornerRadius: 3))
                                }
                                Text(s.sessionTitle(x)).lineLimit(1).font(.callout)
                            }
                            .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Switch to this print")
                        Button { s.closeSession(x.id) } label: {
                            Image(systemName: "xmark").font(.caption2)
                                .padding(.leading, 2).padding(.trailing, 10).padding(.vertical, 5)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Close this print")
                    }
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(active ? s.palette.tile : Color.clear))
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(active ? s.palette.accent : s.palette.line, lineWidth: 1))
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .background(s.palette.panel)
        .overlay(alignment: .bottom) { Divider() }
    }
}

// MARK: - Preview

struct PreviewPane: View {
    @EnvironmentObject var s: AppState

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                ZStack {
                    if let l = s.layout, let img = s.displayPreview {
                        PagePreview(layout: l, image: (s.softProof ? s.softProofImage : nil) ?? img,
                                    mask: s.showGamut ? s.gamutMask : nil,
                                    size: geo.size,
                                    resize: s.mode == .custom
                                        ? ResizeInfo(scale: s.customScale,
                                                     hCenter: s.hAlign == .center,
                                                     vCenter: s.vAlign == .middle,
                                                     onScale: { s.customScale = $0 })
                                        : halfResize(l))
                    } else if let blocked = s.pdfBlockedURL {
                        VStack(spacing: 12) {
                            Image(systemName: "doc.fill")
                                .font(.system(size: 40))
                                .foregroundStyle(.secondary)
                            Text(blocked.lastPathComponent)
                                .font(.headline)
                                .foregroundStyle(.secondary)
                            Text("To import this PDF, turn on Multi-page PDF printing under Advanced.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 280)
                            Button("Enable & import") {
                                s.pdfEnabled = true
                                s.load(url: blocked)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 40))
                                .foregroundStyle(.secondary)
                            Text("Drop an image here, or click to choose one (⌘O)")
                                .foregroundStyle(.secondary)
                        }
                        // The whole empty area is the target, not just the icon and the words.
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture { s.openPanel() }
                        .help(L("Click to choose an image"))
                        .accessibilityAddTraits(.isButton)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            Text(s.summary)
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.bottom, (s.gamutLegend == nil && s.proofLegend == nil) ? 10 : 0)
            if let proofLegend = s.proofLegend {
                Text(proofLegend)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, s.gamutLegend == nil ? 10 : 0)
            }
            if let legend = s.gamutLegend {
                Text(legend)
                    .font(.caption)
                    .foregroundStyle(Color(hex: 0xFF4DFF))
                    .padding(.bottom, 10)
            }
        }
        .background(s.palette.pane)
    }
}

extension PreviewPane {
    /// Drag handles for half-sheet mode. The "scale" being dragged is the photo's long edge in inches.
    fileprivate func halfResize(_ l: LayoutResult) -> ResizeInfo? {
        guard s.mode == .half, let most = l.halfMaxLong else { return nil }
        let side = s.halfPosition
        return ResizeInfo(scale: Double(max(l.rect.width, l.rect.height)) / 72,
                          hCenter: side == .top || side == .bottom,
                          vCenter: side == .left || side == .right,
                          onScale: { s.halfSize = $0 },
                          limit: most / 72)
    }
}

struct PagePreview: View {
    let layout: LayoutResult
    let image: NSImage
    var mask: NSImage? = nil
    let size: CGSize
    var resize: ResizeInfo? = nil

    var body: some View {
        let pad: CGFloat = 28
        let scale = min((size.width - pad * 2) / CGFloat(layout.pageW),
                        (size.height - pad * 2) / CGFloat(layout.pageH))
        let pw = CGFloat(layout.pageW) * scale
        let ph = CGFloat(layout.pageH) * scale
        let r = layout.rect
        let m = CGFloat(layout.margin) * scale

        ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.white)
            Image(nsImage: image)
                .resizable()
                .frame(width: r.width * scale, height: r.height * scale)
                .offset(x: r.minX * scale, y: (CGFloat(layout.pageH) - r.maxY) * scale)
            if let m = mask {
                Image(nsImage: m)
                    .resizable()
                    .frame(width: r.width * scale, height: r.height * scale)
                    .offset(x: r.minX * scale, y: (CGFloat(layout.pageH) - r.maxY) * scale)
                    .allowsHitTesting(false)
            }
            if !layout.bleed {
                Rectangle()
                    .strokeBorder(Color.gray.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .padding(m)
            }
            if let oc = layout.otherCell {
                Rectangle()
                    .strokeBorder(Color.blue.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                    .frame(width: oc.width * scale, height: oc.height * scale)
                    .offset(x: oc.minX * scale, y: (CGFloat(layout.pageH) - oc.maxY) * scale)
            }
            if let info = resize, !layout.bleed {
                // Largest scale that still fits the whole photo on the page.
                let cur = max(info.scale, 0.0001)
                let baseW = Double(r.width) / cur
                let baseH = Double(r.height) / cur
                let maxScale = info.limit ?? min(layout.pageW / baseW, layout.pageH / baseH)
                let half = CornerHandle.size / 2
                ForEach(ResizeCorner.allCases) { c in
                    let px: CGFloat = (c.isRight ? r.maxX : r.minX) * scale
                    let pageY: CGFloat = c.isBottom ? r.minY : r.maxY
                    let py: CGFloat = (CGFloat(layout.pageH) - pageY) * scale
                    CornerHandle(corner: c, info: info, rectSize: r.size,
                                 previewScale: scale, maxScale: maxScale)
                        .offset(x: px - half, y: py - half)
                }
            }
            if layout.cropMarks {
                MarksShape(rect: layout.trim, pageH: CGFloat(layout.pageH), scale: scale, markScale: layout.markScale)
                    .stroke(Color.black, lineWidth: 0.8)
            }
        }
        .coordinateSpace(name: "page")
        .frame(width: pw, height: ph, alignment: .topLeading)
        .clipped()
        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        .overlay(alignment: layout.landscape ? .trailing : .top) {
            FeedArrow(landscape: layout.landscape)
        }
    }
}

/// Marks the edge of the sheet that goes into the top feeder first. The sheet is always fed portrait,
/// and PDFWriter turns a landscape page 90 degrees, which puts the preview's right edge at the top.
struct FeedArrow: View {
    @EnvironmentObject var s: AppState
    let landscape: Bool

    private static let width: CGFloat = 220
    private static let height: CGFloat = 16
    private static let gap: CGFloat = 14     // from the paper edge to the middle of the label

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.up")
            Text("TOP: INTO PRINTER FIRST")
            Image(systemName: "arrow.up")
        }
        .font(.system(size: 11, weight: .semibold, design: .monospaced))
        .foregroundStyle(s.palette.accent)
        .frame(width: Self.width, height: Self.height)
        // Turned a quarter turn for landscape, so the arrows point right, off the leading edge.
        .rotationEffect(.degrees(landscape ? 90 : 0))
        .offset(x: landscape ? Self.width / 2 + Self.gap : 0,
                y: landscape ? 0 : -(Self.height / 2 + Self.gap))
        .allowsHitTesting(false)
        .help("Load the sheet in the top feeder with this edge going in first, print side facing you")
    }
}

// MARK: - Drag to resize (Custom and Half sheet layouts)

struct ResizeInfo {
    var scale: Double           // current custom scale, 1 = 100%
    var hCenter: Bool           // photo grows from the middle sideways
    var vCenter: Bool           // photo grows from the middle up and down
    var onScale: (Double) -> Void
    var limit: Double? = nil    // largest scale allowed; nil means as big as the page
}

enum ResizeCorner: CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight
    var id: Self { self }
    var isRight: Bool { self == .topRight || self == .bottomRight }
    var isBottom: Bool { self == .bottomLeft || self == .bottomRight }
}

/// A small square on a corner of the photo. Dragging it away from the photo makes it bigger, toward it smaller.
/// The aspect ratio stays locked; the photo is placed by the same Left/Center/Right and Top/Middle/Bottom
/// buttons as before, so the edge it is aligned to stays put.
struct CornerHandle: View {
    static let size: CGFloat = 12

    let corner: ResizeCorner
    let info: ResizeInfo
    let rectSize: CGSize        // photo size on the page, points
    let previewScale: CGFloat   // screen points per page point
    let maxScale: Double

    @ViewState private var startScale: Double?

    var body: some View {
        Rectangle()
            .fill(Color.white)
            .overlay(Rectangle().strokeBorder(Color(red: 0.75, green: 0.27, blue: 0.2), lineWidth: 2))
            .frame(width: Self.size, height: Self.size)
            .contentShape(Rectangle().inset(by: -6))
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("page"))
                    .onChanged { v in
                        let start = startScale ?? info.scale
                        if startScale == nil { startScale = start }
                        let baseW = Double(rectSize.width) / max(info.scale, 0.0001)
                        let baseH = Double(rectSize.height) / max(info.scale, 0.0001)
                        let w0 = baseW * start
                        let h0 = baseH * start
                        // Page points moved outward from the photo.
                        let dx = Double(v.translation.width / previewScale) * (corner.isRight ? 1 : -1)
                        let dy = Double(v.translation.height / previewScale) * (corner.isBottom ? 1 : -1)
                        let fw = (w0 + dx * (info.hCenter ? 2 : 1)) / w0
                        let fh = (h0 + dy * (info.vCenter ? 2 : 1)) / h0
                        let next = start * (fw + fh) / 2
                        info.onScale(min(max(next, 0.02), max(maxScale, 0.02)))
                    }
                    .onEnded { _ in startScale = nil }
            )
            .help("Drag to resize")
    }
}

// MARK: - Controls

struct ControlsPane: View {
    @EnvironmentObject var s: AppState
    @ViewState private var showPapers = false

    private let numberFormat = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2))

    var body: some View {
      VStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 14) { printSection }
            .padding(.horizontal, 22)
            .padding(.top, 20)
            .padding(.bottom, 16)
        Divider().opacity(0.6)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                imageInfo

                section(L("Paper"), id: "Paper") {
                    HStack {
                        Picker("", selection: $s.paperID) {
                            ForEach(s.visiblePapers) { p in
                                Text(p.name).tag(p.id)
                            }
                        }
                        .labelsHidden()
                        Button("Edit…") { showPapers = true }
                    }
                    if let p = s.selectedPaper {
                        Text("Printer media: \(Printer.mediaSummary(p.mediaCode))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if Printer.media(p.mediaCode)?.frontOnly == true && !s.selectedSheet.frontFeed {
                            Text("This media type has to go through the \(LF(Printer.current.fineArtFeed)), which does not take this sheet size. Pick a larger sheet.")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }

                section(L("Sheet"), id: "Sheet") {
                    Picker("", selection: $s.sheetID) {
                        ForEach(SheetSize.all) { sh in
                            Text(sh.label).tag(sh.id)
                        }
                    }
                    .labelsHidden()
                    Picker("", selection: $s.orientation) {
                        ForEach(PaperOrientation.allCases) { o in
                            Text(o.label).tag(o)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Divider().opacity(0.6)
                section(L("Layout"), id: "Layout") {
                    Picker("", selection: $s.mode) {
                        ForEach(LayoutMode.allCases) { m in
                            Text(m.label).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    HStack {
                        Text("Units")
                        Picker("", selection: $s.useCM) {
                            Text("in").tag(false)
                            Text("cm").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 90)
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
                        HStack {
                            Text("Scale")
                            TextField("100", value: scaleBinding, format: numberFormat)
                                .frame(width: 70)
                            Text("%")
                        }
                        HStack {
                            Text("W")
                            TextField("", value: widthBinding, format: numberFormat)
                                .frame(width: 60)
                            Text("H")
                            TextField("", value: heightBinding, format: numberFormat)
                                .frame(width: 60)
                            Text(s.unitName)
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
                    if s.mode == .fit || s.mode == .custom {
                        Picker("", selection: $s.vAlign) {
                            ForEach(VAlign.allCases) { v in
                                Text(v.label).tag(v)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        Picker("", selection: $s.hAlign) {
                            ForEach(HAlign.allCases) { h in
                                Text(h.label).tag(h)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                    Toggle("Crop marks", isOn: $s.cropMarks)
                        .disabled(s.mode == .bleed)
                    if s.cropMarks && s.mode != .bleed {
                        Text(s.border > 0 ? "Marks sit at the outer edge of the border, so you trim there."
                                          : "Add a border above and the marks will sit at its outer edge.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Divider().opacity(0.6)
                section(L("Color"), id: "Color") {
                    Picker("", selection: $s.intent) {
                        ForEach(Intent.allCases) { i in
                            Text(i.label).tag(i)
                        }
                    }
                    .labelsHidden()
                    GamutAdviceView()
                    if let note = s.fitNote {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    switchRow(L("Black point compensation"), $s.blackPoint,
                              help: L("Maps the photo's darkest black to the paper's darkest black so shadows keep their detail"))

                    subhead(L("Preview"))
                    switchRow(L("Soft proof"), $s.softProof,
                              help: L("Shows the photo on screen as the chosen paper and intent will render it, using the same conversion as the print"))
                    if s.softProof {
                        switchRow(L("Simulate paper white and black"), $s.simulatePaper,
                                  help: L("Keeps the paper's own white and black instead of mapping them to screen white and black. Matte papers look flatter and a little warmer, like the real print."),
                                  indent: true)
                    }
                    switchRow(L("Highlight colors it can't print"), $s.showGamut,
                              help: L("Paints the out-of-gamut colors magenta on the page preview, using the paper and intent chosen here"))

                    HStack {
                        subhead(L("Adjust"))
                        Spacer()
                        Button("Reset all") { s.brightness = 0; s.contrast = 0; s.saturation = 0; s.raw = RawSettings() }
                            .controlSize(.small)
                            .disabled(s.tone.isNeutral && s.raw.isNeutral)
                    }
                    if s.isRaw { rawControls }
                    ToneSlider(title: L("Brightness"), value: $s.brightness)
                    ToneSlider(title: L("Contrast"), value: $s.contrast)
                    ToneSlider(title: L("Saturation"), value: $s.saturation)
                    Text(s.isRaw ? L("The first five work on the RAW sensor data. Brightness and contrast keep pure black and white put. Everything here applies to the print, the preview and the soft proof.") : L("Brightness and contrast keep pure black and white put. Everything here applies to the print, the preview and the soft proof."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if s.isPDF {
                    Divider().opacity(0.6)
                    section(L("Pages"), id: "Pages") {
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
                        Text(s.pageSelection.error ?? (s.selectedPages.isEmpty ? L("Pages: none") : L("Pages: \(s.selectedPages.count) selected")))
                            .font(.caption)
                            .foregroundStyle(s.pageSelection.error == nil ? Color.secondary : Color.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Divider().opacity(0.6)
                section(L("Extras (this paper)"), id: "Extras") {
                    VStack(alignment: .leading, spacing: 8) {
                        if Printer.current.hasFinishExtras {
                            Toggle("Black Enhance Overcoat", isOn: Binding(get: { s.flag(\.overcoat) },
                                                                          set: { s.setFlag(\.overcoat, $0) }))
                            Toggle("Gloss Smoothing", isOn: Binding(get: { s.flag(\.glossSmooth) },
                                                                   set: { s.setFlag(\.glossSmooth, $0) }))
                            Toggle("Bottom edge quality priority", isOn: Binding(get: { s.flag(\.bottomEdge) },
                                                                                set: { s.setFlag(\.bottomEdge, $0) }))
                        }
                        Toggle("High speed (prints both directions)", isOn: Binding(get: { s.flag(\.highSpeed, default: true) },
                                                                                   set: { s.setFlag(\.highSpeed, $0) }))
                        Text(Printer.current.hasFinishExtras
                             ? "These change how much ink goes down, so a custom profile may match a little less closely. High speed is on by default, the others off."
                             : "On by default. Off prints in one direction only, which is slower and can be a touch sharper.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Divider().opacity(0.6)
                section(L("Advanced"), id: "Advanced") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Print queue")
                            TextField("", text: $s.queue)
                        }
                        Toggle("Tag PDF with paper profile (tested: leave off)", isOn: $s.tagWithPaperProfile)
                        Toggle("Multi-page PDF printing", isOn: $s.pdfEnabled)
                        Button("Load test chart") { s.loadTestChart() }
                        Text("An 8.5 x 11 chart with color patches, gray steps, gradients and fine lines, for comparing settings on paper.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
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
      }
        .background(s.palette.panel)
        .sheet(isPresented: $showPapers) {
            PapersSheet().environmentObject(s)
        }
    }

    // MARK: pieces

    /// Pinned above the scrolling settings so Print is always in reach, however short the window is.
    private var printSection: some View {
        section(L("Print"), id: "Print") {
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
                .help("Clears every job from the print queue")
            }
            .controlSize(.large)
            Picker("", selection: $s.printQuality) {
                ForEach(PrintQuality.allCases, id: \.self) { q in
                    Text(q.label).tag(q)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text("\(s.printQuality.note(forMedia: s.selectedPaper?.mediaCode ?? "")) · driver color management off.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var imageInfo: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(s.imageURL.map { $0.displayName + "." + $0.pathExtension } ?? L("No image"))
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                if s.imageURL != nil {
                    dateTakenBadge
                }
            }
            if s.imageURL != nil {
                Text("\(Int(s.pixelSize.width)) × \(Int(s.pixelSize.height)) px · \(Int(s.sourceDPI)) ppi · \(s.sourceProfileName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var printButtonTitle: String {
        switch s.sendState {
        case .sending: return s.isPDF ? L("Printing…") : L("Sending…")
        case .sent: return L("Sent to printer")
        case .idle:
            if s.isPDF {
                let n = s.selectedPages.count
                return n == 1 ? L("Print 1 page") : L("Print \(n) pages")
            }
            return s.copies > 1 ? L("Print \(s.copies) copies") : L("Print")
        }
    }

    /// The date the photo was taken, to write on the back of the print.
    private var dateTakenBadge: some View {
        Group {
            if let d = s.dateTaken {
                Text(d.formatted(date: .abbreviated, time: .omitted))
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(s.palette.tile))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(s.palette.line, lineWidth: 1))
                    .textSelection(.enabled)
                    .help("Photo taken \(d.formatted(date: .long, time: .shortened))")
            } else {
                Text("No date")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("This file has no capture date in its metadata")
            }
        }
        .fixedSize()
    }

    /// A titled block of settings. Click the title to fold it away; the choice is remembered.
    @ViewBuilder
    private func section<Content: View>(_ title: String, id: String, @ViewBuilder content: () -> Content) -> some View {
        let collapsed = s.collapsedSections.contains(id)
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { s.toggleSection(id) }
            } label: {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .tracking(1.2)
                        .textCase(.uppercase)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(collapsed ? 0 : 90))
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .help(collapsed ? L("Show this section") : L("Hide this section"))
            .accessibilityValue(collapsed ? L("Collapsed") : L("Expanded"))
            if !collapsed { content() }
        }
    }

    /// The sliders that only a camera RAW file gets: they change how the sensor data is developed.
    @ViewBuilder
    private var rawControls: some View {
        ToneSlider(title: L("Exposure"), value: $s.raw.exposure, range: RawSettings.exposureRange, step: 0.1,
                   label: String(format: LF("%+.1f EV"), s.raw.exposure),
                   help: L("Lighter or darker in stops, from the sensor data, so bright detail the camera kept can come back"))
        ToneSlider(title: L("Warmth"), value: $s.raw.warmth, range: RawSettings.balanceRange,
                   label: String(format: "%d K", Int((s.raw.temperature(asShot: s.rawAsShot ?? 5500) / 10).rounded()) * 10),
                   help: L("White balance: right is warmer, left is cooler. It starts at the camera's own setting."))
        ToneSlider(title: L("Tint"), value: $s.raw.tint, range: RawSettings.balanceRange,
                   help: L("White balance: right is more magenta, left is more green"))
        ToneSlider(title: L("Highlights"), value: $s.raw.highlights, range: RawSettings.highlightsRange,
                   help: L("Pulls the bright areas down to bring back detail"))
        ToneSlider(title: L("Shadows"), value: $s.raw.shadows, range: RawSettings.shadowsRange,
                   help: L("Opens up the dark areas, or deepens them"))
        Divider().opacity(0.4)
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

    private var widthBinding: Binding<Double> {
        Binding(get: { Double(s.pixelSize.width) / max(s.sourceDPI, 1) * s.customScale * s.unitFactor },
                set: { v in
                    if v > 0, s.pixelSize.width > 0 {
                        s.customScale = (v / s.unitFactor) * s.sourceDPI / Double(s.pixelSize.width)
                    }
                })
    }

    private var heightBinding: Binding<Double> {
        Binding(get: { Double(s.pixelSize.height) / max(s.sourceDPI, 1) * s.customScale * s.unitFactor },
                set: { v in
                    if v > 0, s.pixelSize.height > 0 {
                        s.customScale = (v / s.unitFactor) * s.sourceDPI / Double(s.pixelSize.height)
                    }
                })
    }
}

// MARK: - Gamut suggestion

struct GamutAdviceView: View {
    @EnvironmentObject var s: AppState

    var body: some View {
        if let tip = s.gamutTip {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(s.palette.accent)
                    Text(tip.text)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    if let target = tip.suggest {
                        Button("Use \(target.label)") { s.intent = target }
                    }
                    if !s.showGamut {
                        Button("Show where") { s.showGamut = true }
                    }
                    if let r = s.gamutReport, r.outFraction >= 0.02 {
                        Button(s.fitting ? L("Fitting…") : L("Auto-fit")) { s.fitColorsToPaper() }
                            .disabled(s.fitting)
                            .help("Lowers Saturation just enough to bring the photo (nearly) inside what this paper can print")
                    }
                }
                .controlSize(.small)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(s.palette.tile))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(s.palette.accent.opacity(0.6), lineWidth: 1))
        }
    }
}

// MARK: - Paper list editor

struct PapersSheet: View {
    @EnvironmentObject var s: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Papers").font(.headline)
            Text("Printer profiles found in your ColorSync folders. Untick the ones you never use, and check that each one is paired with the right printer media type.")
                .font(.caption)
                .foregroundStyle(.secondary)
            List(s.papers) { p in
                HStack {
                    Toggle("", isOn: Binding(get: { !p.hidden }, set: { s.setHidden(p.id, !$0) }))
                        .labelsHidden()
                    Text(p.name)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Picker("", selection: Binding(get: { p.mediaCode }, set: { s.setMedia(p.id, $0) })) {
                        ForEach(Printer.mediaTypes) { m in
                            Text(m.name).tag(m.code)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 250)
                }
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 660, height: 540)
    }
}

struct MarksShape: Shape {
    let rect: CGRect
    let pageH: CGFloat
    let scale: CGFloat
    var markScale: Double = 1

    func path(in _: CGRect) -> Path {
        var p = Path()
        for (a, b) in CropMarks.segments(for: rect, scale: markScale) {
            p.move(to: CGPoint(x: a.x * scale, y: (pageH - a.y) * scale))
            p.addLine(to: CGPoint(x: b.x * scale, y: (pageH - b.y) * scale))
        }
        return p
    }
}


/// One -50...50 tone slider: name and value on top, the slider full width below.
struct ToneSlider: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = Tone.range
    var step: Double = 1
    /// What to show instead of the plain signed number.
    var label: String? = nil
    var help: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(title)
                Spacer()
                Text(label ?? String(format: "%+d", Int(value.rounded())))
                    .monospacedDigit()
                    .foregroundStyle(value == 0 ? .secondary : .primary)
                Button { value = 0 } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .disabled(value == 0)
                .help("Reset \(title.lowercased())")
            }
            Slider(value: $value, in: range, step: step)
                .controlSize(.small)
        }
        .help(help)
    }
}
