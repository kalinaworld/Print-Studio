import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Preview

struct PreviewPane: View {
    @EnvironmentObject var s: AppState

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                ZStack {
                    if let l = s.layout, let img = s.displayPreview {
                        PagePreview(layout: l, image: (s.softProof && !s.blackAndWhite ? s.softProofImage : nil) ?? img,
                                    mask: s.showGamut && !s.blackAndWhite ? s.gamutMask : nil,
                                    monoTint: s.blackAndWhite ? s.bwToning.previewTint : nil,
                                    palette: s.palette,
                                    size: geo.size,
                                    // Keep ratio off: the frame is set by W and H, so no corner handles; the photo is dragged instead.
                                    resize: s.mode == .custom && s.customFrame == nil
                                        ? ResizeInfo(scale: s.customScale,
                                                     hCenter: s.hAlign == .center,
                                                     vCenter: s.vAlign == .middle,
                                                     onScale: { s.customScale = $0 })
                                        : (s.mode == .custom ? nil : halfResize(l)),
                                    pan: s.mode.choice == .fill || (s.mode == .custom && s.customFrame != nil)
                                        ? PanInfo(crop: s.crop ?? (s.mode == .custom ? CGPoint(x: 0.5, y: 0.5)
                                                                                     : CGPoint(x: s.hAlign.factor, y: s.vAlign.factor)),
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
                            Text("To import this PDF, turn on Multi-page PDF printing in Settings > Printer.")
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
                        EmptyDropZone()
                            .padding(40)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            // Lines under the preview wrap inside the pane instead of running past its edges.
            VStack(spacing: 4) {
                if s.layout != nil && s.displayPreview != nil {
                    Text(s.summary)
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                }
                if let note = s.sizeNote {
                    Label(note, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(s.palette.warning)
                }
                if let proofLegend = s.proofLegend {
                    Text(proofLegend)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let legend = s.gamutLegend {
                    Text(legend)
                        .font(.caption)
                        .foregroundStyle(s.palette.gamut)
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
    /// Black and white mode: the photo is shown in gray, tinted roughly like the chosen toning.
    var monoTint: Color? = nil
    let palette: Palette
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
                        .grayscale(monoTint == nil ? 0 : 1)
                        .colorMultiply(monoTint ?? .white)
                        .frame(width: r.width * scale, height: r.height * scale)
                        .offset(x: (r.minX - c.minX) * scale, y: (c.maxY - r.maxY) * scale)
                    if let m = mask {
                        GamutOverlay(mask: m, color: palette.gamut)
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
                    .grayscale(monoTint == nil ? 0 : 1)
                    .colorMultiply(monoTint ?? .white)
                    .frame(width: r.width * scale, height: r.height * scale)
                    .offset(x: r.minX * scale, y: (CGFloat(layout.pageH) - r.maxY) * scale)
                if let m = mask {
                    GamutOverlay(mask: m, color: palette.gamut)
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
                    .strokeBorder(palette.guide.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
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
                    CornerHandle(corner: c, info: info, color: palette.accent, rectSize: r.size,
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
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Page preview")
    }
}

extension PagePreview {
    /// Fill, and Custom with Keep ratio off: dragging moves the photo inside its window. The crop factor changes by the drag over the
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
            Text("Feeds in first")
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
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
    let color: Color
    let rectSize: CGSize        // photo size on the page, points
    let previewScale: CGFloat   // screen points per page point
    let maxScale: Double

    @ViewState private var startScale: Double?

    var body: some View {
        Rectangle()
            .fill(Color.white)
            .overlay(Rectangle().strokeBorder(color, lineWidth: 2))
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

/// The out-of-gamut mask, painted in the theme's gamut color. The mask's alpha says where; the color comes
/// from the palette, so Safelight doesn't light up magenta.
struct GamutOverlay: View {
    let mask: NSImage
    let color: Color

    var body: some View {
        Rectangle()
            .fill(color)
            .mask(Image(nsImage: mask).resizable())
    }
}

/// What the preview shows before a photo is loaded: a drop target and an Open button.
struct EmptyDropZone: View {
    @EnvironmentObject var s: AppState

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary)
            Text("Drop a photo or PDF here")
                .font(.title3)
            Button("Open…") { s.openPanel() }
                .help("Open an image or PDF (Cmd-O)")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12)
            .strokeBorder(s.palette.line, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
    }
}

extension BlackAndWhite.Toning {
    /// A rough on-screen idea of the toning. The driver's real toning depends on the paper and inks.
    var previewTint: Color {
        switch self {
        case .neutral: return .white
        case .cool: return Color(red: 0.93, green: 0.96, blue: 1.0)
        case .warm: return Color(red: 1.0, green: 0.97, blue: 0.91)
        case .sepia: return Color(red: 1.0, green: 0.91, blue: 0.76)
        }
    }
}
