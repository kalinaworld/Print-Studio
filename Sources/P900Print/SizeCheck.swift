import Foundation

/// The resolution and crop checks behind the orange note under the preview and the question before printing.
enum SizeCheck {
    /// How much of the photo Fill cuts off: the larger share, of its width or of its height.
    struct Crop: Equatable {
        var share: Double   // 0...1
        var wide: Bool      // true when it's the width that is cut
    }

    /// Below this the orange note says the resolution is a bit low.
    static let notePPI: Double = 180
    /// Below this the note says low resolution, and Print asks first.
    static let warnPPI: Double = 150
    /// Fill cutting off more than this share of the photo gets the note, and Print asks first.
    static let warnCrop: Double = 0.25

    static func fillCrop(_ l: LayoutResult) -> Crop {
        let window = l.clip ?? CGRect(x: 0, y: 0, width: l.pageW, height: l.pageH)
        let cutW = max(1 - Double(window.width / max(l.rect.width, 1)), 0)
        let cutH = max(1 - Double(window.height / max(l.rect.height, 1)), 0)
        return cutW >= cutH ? Crop(share: cutW, wide: true) : Crop(share: cutH, wide: false)
    }

    static func note(ppi: Double?, crop: Crop?, overflow: Bool = false) -> String? {
        var notes: [String] = []
        if overflow { notes.append("Larger than the printable area: the edges won't print") }
        if let ppi = ppi, ppi < notePPI {
            notes.append(ppi < warnPPI ? "Low resolution: may look soft or show pixels" : "A bit low on resolution for close viewing")
        }
        if let c = crop, c.share > warnCrop {
            notes.append(String(format: "Fill cuts off %.0f%% of the photo's %@", c.share * 100, c.wide ? "width" : "height"))
        }
        return notes.isEmpty ? nil : notes.joined(separator: " · ")
    }

    /// overflow: why the print can't go borderless to reach past the driver's margin, or nil when it fits.
    static func warning(ppi: Double?, crop: Crop?, borderless: Bool, overflow: String? = nil) -> String? {
        var lines: [String] = []
        if let why = overflow {
            lines.append("This print is larger than the printable area, so its edges won't print: the printer keeps a white margin there. \(why) Make it smaller to keep the whole photo.")
        }
        if let ppi = ppi, ppi < warnPPI {
            lines.append(String(format: "This photo prints at %.0f ppi at this size, so it may look soft or show pixels. A smaller size or a larger file would look sharper.", ppi))
        }
        if let c = crop, c.share > warnCrop {
            lines.append(String(format: "Fill cuts off %.0f%% of the photo's %@ to cover the %@. Fit keeps the whole photo.",
                                c.share * 100, c.wide ? "width" : "height", borderless ? "sheet" : "space inside the border"))
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n\n")
    }
}
