import SwiftUI
import AppKit

enum ThemeChoice: String, CaseIterable {
    case room, safelight, auto

    var label: String {
        switch self {
        case .room: return "Control Room"
        case .safelight: return "Safelight"
        case .auto: return "Auto (Safelight at night)"
        }
    }
}

/// Every color the app draws with, by role. Views never use a literal color: Safelight swaps all of them
/// for reds and ambers, so nothing green or blue lights up the room at night.
struct Palette {
    let bg: Color
    let pane: Color
    let panel: Color
    let tile: Color
    let line: Color
    /// The app's own color: the selected state, the Print button, handles. Not used for errors.
    let accent: Color
    /// Something to check before printing (low resolution, wrong queue). Not blocking.
    let warning: Color
    /// Something failed (printer unreachable, offline).
    let danger: Color
    /// Printer idle and ready.
    let ok: Color
    /// Printer busy printing.
    let busy: Color
    /// Colors the paper can't print, painted on the preview and named in its legend.
    let gamut: Color
    /// The free half of a half-sheet layout.
    let guide: Color
    let safelight: Bool

    static let room = Palette(bg: Color(hex: 0x0E1011), pane: Color(hex: 0x0A0C0D), panel: Color(hex: 0x121516),
                              tile: Color(hex: 0x1C2124), line: Color(hex: 0x2A2F33), accent: Color(hex: 0xE5483A),
                              warning: Color(hex: 0xF2A33A), danger: Color(hex: 0xFF6B5E), ok: Color(hex: 0x4CAF6A),
                              busy: Color(hex: 0x4DA3FF), gamut: Color(hex: 0xFF4DFF), guide: Color(hex: 0x4D8BFF),
                              safelight: false)
    static let safelight = Palette(bg: Color(hex: 0x150C0B), pane: Color(hex: 0x0E0807), panel: Color(hex: 0x1B0F0D),
                                   tile: Color(hex: 0x2A1613), line: Color(hex: 0x4A2822), accent: Color(hex: 0xFF5A45),
                                   warning: Color(hex: 0xFFA040), danger: Color(hex: 0xFF3B2E), ok: Color(hex: 0xC8743A),
                                   busy: Color(hex: 0xFF8A5C), gamut: Color(hex: 0xFFD23A), guide: Color(hex: 0xB0503E),
                                   safelight: true)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

// MARK: - Shared pieces

/// A small ⓘ that opens the explanation in a popover, so the controls aren't buried under paragraphs.
struct InfoButton: View {
    let text: String
    @ViewState private var shown = false

    var body: some View {
        Button { shown.toggle() } label: {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help(text)
        .accessibilityLabel("More information")
        .popover(isPresented: $shown, arrowEdge: .leading) {
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 260, alignment: .leading)
                .padding(12)
        }
    }
}

/// A label on the left and a small switch on the right. Every on/off choice in the app uses it.
struct SwitchRow: View {
    let title: String
    @Binding var isOn: Bool
    var help: String = ""
    var indent = false
    var info: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
            if let info { InfoButton(text: info) }
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.leading, indent ? 16 : 0)
        .help(help)
    }
}

/// Picks where the photo sits: nine squares on a little sheet, like Photoshop's anchor grid.
/// `selected` nil means the photo was dragged, so no square shows as chosen.
struct AnchorGrid: View {
    @EnvironmentObject var s: AppState
    let selected: (HAlign, VAlign)?
    let onPick: (HAlign, VAlign) -> Void

    private static let cell: CGFloat = 22

    var body: some View {
        VStack(spacing: 3) {
            ForEach(VAlign.allCases) { v in
                HStack(spacing: 3) {
                    ForEach(HAlign.allCases) { h in
                        let on = selected.map { $0.0 == h && $0.1 == v } ?? false
                        Button { onPick(h, v) } label: {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(on ? s.palette.accent : s.palette.tile)
                                .overlay(RoundedRectangle(cornerRadius: 3)
                                    .strokeBorder(on ? Color.clear : s.palette.line, lineWidth: 1))
                                .frame(width: Self.cell, height: Self.cell)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("\(v.label) \(h.label.lowercased())")
                        .accessibilityLabel("\(v.label) \(h.label)")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 6).fill(s.palette.bg))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(s.palette.line, lineWidth: 1))
    }
}

/// Opens the Settings window on one tab. macOS 14 and later ignore the old showSettingsWindow: action
/// sent from a button, so this uses SwiftUI's openSettings there and keeps the action for macOS 13.
struct SettingsButton: View {
    @EnvironmentObject var s: AppState
    let title: String
    let tab: SettingsTab

    var body: some View {
        if #available(macOS 14, *) {
            Modern(title: title, tab: tab)
        } else {
            Button(title) { s.openSettings(tab) }
        }
    }

    @available(macOS 14, *)
    private struct Modern: View {
        @EnvironmentObject var s: AppState
        @Environment(\.openSettings) private var openSettings
        let title: String
        let tab: SettingsTab

        var body: some View {
            Button(title) {
                s.settingsTab = tab
                openSettings()
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }
}
