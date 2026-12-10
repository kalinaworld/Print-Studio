import SwiftUI
import AppKit

/// The colors the app is drawn with. Four themes are built in; more can be made in Settings.
/// The app always uses light text, so themes should stay dark.
struct Theme: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var bg: UInt32       // window background
    var pane: UInt32     // the area behind the page preview and the Printer tab
    var panel: UInt32    // the controls column
    var tile: UInt32     // cards and selected tabs
    var line: UInt32     // borders and dividers
    var accent: UInt32   // buttons, sliders, highlights

    static let room = Theme(id: "room", name: "Control Room", bg: 0x0E1011, pane: 0x0A0C0D, panel: 0x121516,
                            tile: 0x1C2124, line: 0x2A2F33, accent: 0xE5483A)
    static let safelight = Theme(id: "safelight", name: "Safelight", bg: 0x150C0B, pane: 0x0E0807, panel: 0x1B0F0D,
                                 tile: 0x2A1613, line: 0x4A2822, accent: 0xFF5A45)
    /// Green LED readout: near-black with a green cast, classic 568 nm LED green for the accent.
    static let led = Theme(id: "led", name: "LED", bg: 0x070D08, pane: 0x040805, panel: 0x0A120B,
                           tile: 0x101D12, line: 0x1E3A22, accent: 0x39FF14)
    /// Amber LED / amber phosphor monitor.
    static let videodrome = Theme(id: "videodrome", name: "Videodrome", bg: 0x0F0B05, pane: 0x090603, panel: 0x151007,
                                  tile: 0x21190A, line: 0x40300F, accent: 0xFFB000)
    static let builtIn: [Theme] = [.room, .safelight, .led, .videodrome]
    /// Not a theme of its own: Control Room by day, Safelight from 6 pm to 6 am.
    static let autoID = "auto"
    static var autoName: String { L("Auto (Safelight at night)") }

    /// Built-in themes are shown in the app's language; your own keep the name you gave them.
    var displayName: String { isBuiltIn ? LF(name) : name }

    var isBuiltIn: Bool { Theme.builtIn.contains(where: { $0.id == id }) }

    var palette: Palette {
        Palette(bg: Color(hex: bg), pane: Color(hex: pane), panel: Color(hex: panel),
                tile: Color(hex: tile), line: Color(hex: line), accent: Color(hex: accent))
    }

    /// The editable colors, in the order Settings lists them.
    static var slots: [(label: String, note: String, key: WritableKeyPath<Theme, UInt32>)] { [
        (L("Accent"), L("buttons, sliders, highlights"), \.accent),
        (L("Window"), L("background"), \.bg),
        (L("Preview area"), L("behind the page and the Printer tab"), \.pane),
        (L("Controls"), L("the settings column"), \.panel),
        (L("Tiles"), L("cards and selected tabs"), \.tile),
        (L("Lines"), L("borders and dividers"), \.line),
    ] }
}

struct Palette {
    let bg: Color
    let pane: Color
    let panel: Color
    let tile: Color
    let line: Color
    let accent: Color
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }

    /// 0xRRGGBB in sRGB, for saving a color picked in Settings.
    var hex: UInt32 {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return 0 }
        func byte(_ v: CGFloat) -> UInt32 { UInt32((min(max(v, 0), 1) * 255).rounded()) }
        return byte(c.redComponent) << 16 | byte(c.greenComponent) << 8 | byte(c.blueComponent)
    }
}
