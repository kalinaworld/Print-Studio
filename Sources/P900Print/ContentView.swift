import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var s: AppState
    @ObservedObject private var mon = PrinterMonitor.shared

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
        .onChange(of: mon.connectionProblem) { problem in
            if let p = problem { s.logLine(p) }
        }
        .alert("Check the printer", isPresented: Binding(
            get: { s.printWarning != nil },
            set: { if !$0 { s.printWarning = nil } })) {
            Button("Print anyway") { s.printAnyway() }
            if s.printWarningIsPaper {
                Button("Print, don't warn about paper again") { s.printAndStopPaperCheck() }
            }
            if s.printWarningIsSize {
                Button("Print, don't warn about size again") { s.printAndStopSizeCheck() }
            }
            Button("Cancel", role: .cancel) { s.printWarning = nil }
        } message: {
            Text(s.printWarning ?? "")
        }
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
                    Picker("Theme", selection: $s.themeChoice) {
                        ForEach(ThemeChoice.allCases, id: \.self) { t in
                            Text(t.label).tag(t)
                        }
                    }
                    .pickerStyle(.inline)
                    Divider()
                    Toggle("Show Date Photo Taken", isOn: $s.showDateTaken)
                    Toggle("Warn When Printer Paper Setting Differs", isOn: $s.checkPaperSize)
                    Toggle("Warn About Low Resolution or Heavy Crops", isOn: $s.checkPrintSize)
                    Button(s.tab == .log ? "Hide Log" : "Show Log") { s.toggleLog() }
                        .keyboardShortcut("l", modifiers: .command)
                } label: {
                    Image(systemName: s.palette.safelight ? "moon.fill" : "sun.max")
                }
                .help("Theme, display and log")
            }
            ToolbarItem(placement: .primaryAction) {
                if showStatus { StatusPill() }
            }
            ToolbarItem(placement: .principal) {
                Picker("", selection: $s.tab) {
                    Text("Print").tag(AppTab.print)
                    Text("Printer").tag(AppTab.printer)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 180)
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
            s.handleDrop(providers)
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
                                        : halfResize(l),
                                    pan: s.mode.choice == .fill
                                        ? PanInfo(crop: s.crop ?? CGPoint(x: s.hAlign.factor, y: s.vAlign.factor),
                                                  onCrop: { s.crop = $0 })
                                        : nil)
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
                            Text("Drop an image here, or press ⌘O")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            // Lines under the preview wrap inside the pane instead of running past its edges.
            VStack(spacing: 4) {
                Text(s.summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if let note = s.sizeNote {
                    Text(note)
                        .font(.callout)
                        .foregroundStyle(Color.orange)
                }
                if let proofLegend = s.proofLegend {
                    Text(proofLegend)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let legend = s.gamutLegend {
                    Text(legend)
                        .font(.caption)
                        .foregroundStyle(Color(hex: 0xFF4DFF))
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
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
    var pan: PanInfo? = nil

    @ViewState private var panStart: CGPoint?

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
            if let c = layout.clip {
                // Fill: the photo is drawn at full size inside a window that crops it, like the print.
                ZStack(alignment: .topLeading) {
                    Image(nsImage: image)
                        .resizable()
                        .frame(width: r.width * scale, height: r.height * scale)
                        .offset(x: (r.minX - c.minX) * scale, y: (c.maxY - r.maxY) * scale)
                    if let m = mask {
                        Image(nsImage: m)
                            .resizable()
                            .frame(width: r.width * scale, height: r.height * scale)
                            .offset(x: (r.minX - c.minX) * scale, y: (c.maxY - r.maxY) * scale)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: c.width * scale, height: c.height * scale, alignment: .topLeading)
                .clipped()
                .offset(x: c.minX * scale, y: (CGFloat(layout.pageH) - c.maxY) * scale)
            } else {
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
        .contentShape(Rectangle())
        .gesture(panGesture(scale: scale), including: pan == nil ? .subviews : .all)
        .onHover { inside in
            guard pan != nil else { return }
            if inside { NSCursor.openHand.push() } else { NSCursor.pop() }
        }
        .clipped()
        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        .overlay(alignment: layout.landscape ? .trailing : .top) {
            FeedArrow(landscape: layout.landscape)
        }
    }
}

extension PagePreview {
    /// Fill: dragging moves the photo inside its window. The crop factor changes by the drag over the
    /// part of the photo that is cut off (negative slack), so the photo follows the pointer.
    fileprivate func panGesture(scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { v in
                guard let pan = pan else { return }
                let start = panStart ?? pan.crop
                if panStart == nil { panStart = start }
                let window = layout.clip ?? CGRect(x: 0, y: 0, width: layout.pageW, height: layout.pageH)
                let slackX = Double(window.width - layout.rect.width)
                let slackY = Double(window.height - layout.rect.height)
                var x = Double(start.x), y = Double(start.y)
                if slackX < -0.5 { x += Double(v.translation.width / scale) / slackX }
                if slackY < -0.5 { y -= Double(v.translation.height / scale) / slackY }   // screen y runs down
                pan.onCrop(CGPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1)))
            }
            .onEnded { _ in panStart = nil }
    }
}

/// Fill: the photo's position in its window and what to call when it is dragged.
struct PanInfo {
    var crop: CGPoint
    var onCrop: (CGPoint) -> Void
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
    @ViewState private var showSheets = false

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
                        Button("Edit…") { showPapers = true }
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
                        Button("Sizes…") { showSheets = true }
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
                                                               set: { if let v = $0 { s.vAlign = v; s.crop = nil } })) {
                            ForEach(VAlign.allCases) { v in
                                Text(v.label).tag(Optional(v))
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        Picker("", selection: Binding<HAlign?>(get: { dragged ? nil : s.hAlign },
                                                               set: { if let h = $0 { s.hAlign = h; s.crop = nil } })) {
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

                DisclosureGroup("Advanced") {
                    VStack(alignment: .leading, spacing: 8) {
                        QueuePicker()
                        Toggle("Tag PDF with paper profile (tested: leave off)", isOn: $s.tagWithPaperProfile)
                        Toggle("Multi-page PDF printing", isOn: $s.pdfEnabled)
                        Button("Load test chart") { s.loadTestChart() }
                        Text("An 8.5 x 11 chart with color patches, gray steps, gradients and fine lines, for comparing settings on paper.")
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
        .sheet(isPresented: $showPapers) {
            PapersSheet().environmentObject(s)
        }
        .sheet(isPresented: $showSheets) {
            SheetsSheet().environmentObject(s)
        }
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

// MARK: - Print queue

/// The print queues on this Mac, with the driver each uses, so an AirPrint queue for the same printer
/// can't be picked by mistake. This printer's queues using Epson's driver come first.
struct QueuePicker: View {
    @EnvironmentObject var s: AppState
    @ViewState private var queues: [QueueChoice] = []

    struct QueueChoice: Identifiable, Hashable {
        let name: String
        let label: String
        var id: String { name }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Print queue")
                Picker("", selection: $s.queue) {
                    ForEach(queues) { q in
                        Text(q.label).tag(q.name)
                    }
                }
                .labelsHidden()
                Button { reload() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Look for print queues again")
            }
            if Printer.requiresEpsonDriver && !Printer.queueUsesEpsonDriver(s.queue) {
                Text("This queue doesn't use Epson's \(Printer.model) driver, so the app won't print to it. Pick one marked Epson driver.")
                    .font(.caption)
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { reload() }
    }

    private func reload() {
        let found = CUPS.printers()
        func isThisPrinter(_ name: String) -> Bool { name.lowercased().contains(Printer.queueMatch) }
        var list: [(rank: Int, choice: QueueChoice)] = found.map { p in
            let epson = Printer.queueUsesEpsonDriver(p.name)
            let shown = p.info.isEmpty ? p.name : p.info
            let kind = epson ? "Epson driver" : (p.makeAndModel.lowercased().contains("airprint") ? "AirPrint" : "other driver")
            let rank = isThisPrinter(p.name) ? (epson ? 0 : 1) : 2
            return (rank, QueueChoice(name: p.name, label: "\(shown) (\(kind))"))
        }
        // Keep the current choice in the list even if the queue is gone, so the menu shows what is set.
        if !list.contains(where: { $0.choice.name == s.queue }) {
            list.append((3, QueueChoice(name: s.queue, label: "\(s.queue) (not found)")))
        }
        queues = list.sorted { ($0.rank, $0.choice.label) < ($1.rank, $1.choice.label) }.map(\.choice)
    }
}

// MARK: - Sheet size list editor

struct SheetsSheet: View {
    @EnvironmentObject var s: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sheet sizes").font(.headline)
            Text("Sizes the \(Printer.model) driver can print. Untick the ones you never use to keep the Sheet picker short.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            List(SheetSize.all) { sh in
                HStack {
                    Toggle("", isOn: Binding(get: { !s.hiddenSheets.contains(sh.id) },
                                             set: { on in
                                                 if on { s.hiddenSheets.remove(sh.id) } else { s.hiddenSheets.insert(sh.id) }
                                             }))
                        .labelsHidden()
                        // The last size shown can't be hidden.
                        .disabled(!s.hiddenSheets.contains(sh.id) && s.visibleSheets.count == 1)
                    Text(sh.name)
                    Text(sh.dimensions)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !sh.borderless {
                        Text("no borderless")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 420, height: 440)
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
