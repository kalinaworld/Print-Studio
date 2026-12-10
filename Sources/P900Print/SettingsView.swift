import SwiftUI
import AppKit

// MARK: - Printer chooser

/// Lists the print queues on this Mac and lets you pick the one to print to. Shown on first run,
/// and from "Change printer…" on the Printer tab and in Settings.
struct PrinterChooser: View {
    @EnvironmentObject var s: AppState
    /// False on first run, when there is nothing to go back to.
    var canCancel: Bool
    var done: () -> Void

    @ViewState private var queues: [InstalledQueue] = []
    @ViewState private var loading = true

    private var supported: [InstalledQueue] { queues.filter { $0.model != nil } }
    private var unsupported: [InstalledQueue] { queues.filter { $0.model == nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Choose your printer").font(.title3.weight(.semibold))
            Text("Print Studio sends each printer its own driver settings, so it needs to know which one you print to. You can change this later on the Printer tab.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if loading {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 60)
            } else if supported.isEmpty {
                Text("No supported printer is set up on this Mac yet. Add yours in System Settings > Printers & Scanners with Epson's own driver (not AirPrint), then press Refresh. To look around first, pick a model:")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(PrinterModel.all) { m in
                    row(title: m.name, detail: L("No print queue yet. Preview PDF works, printing does not."),
                        selected: false) { choose(m, nil) }
                }
            } else {
                ForEach(supported) { q in
                    row(title: q.model!.name,
                        detail: [q.id, q.connection].filter { !$0.isEmpty }.joined(separator: " · "),
                        selected: q.id == s.queue && q.model!.id == s.printerID) { choose(q.model!, q.id) }
                }
            }

            if !loading && !unsupported.isEmpty {
                Text(L("Not supported: ") + unsupported.map { $0.id }.joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button("Refresh") { load() }
                Spacer()
                if canCancel {
                    Button("Cancel") { done() }.keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(18)
        .frame(width: 480)
        .onAppear { load() }
    }

    private func row(title: String, detail: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "printer")
                    .foregroundStyle(selected ? s.palette.accent : Color.secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7).fill(s.palette.tile))
            .overlay(RoundedRectangle(cornerRadius: 7)
                .strokeBorder(selected ? s.palette.accent : s.palette.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func choose(_ model: PrinterModel, _ queue: String?) {
        s.selectPrinter(model, queue: queue)
        done()
    }

    private func load() {
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let found = PrinterSetup.queues()
            DispatchQueue.main.async {
                queues = found
                loading = false
            }
        }
    }
}

// MARK: - Settings window

struct SettingsView: View {
    @EnvironmentObject var s: AppState
    @ViewState private var showChooser = false
    @ViewState private var language = AppLanguage.chosen

    /// The theme the editor shows: the selected one, or what Auto resolves to right now.
    private var shown: Theme { s.activeTheme }
    private var editable: Bool { s.themeID != Theme.autoID && !shown.isBuiltIn }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            group(L("Theme")) {
                HStack {
                    Picker("", selection: $s.themeID) {
                        ForEach(s.themes) { t in Text(t.displayName).tag(t.id) }
                        Divider()
                        Text(Theme.autoName).tag(Theme.autoID)
                    }
                    .labelsHidden()
                    .frame(width: 240)
                    Button("New theme") { s.addTheme() }
                        .help("Starts a new theme from a copy of this one")
                    Spacer()
                }
                Text("The theme picked here is the one the app opens with.")
                    .font(.caption).foregroundStyle(.secondary)

                if editable {
                    HStack {
                        Text("Name").frame(width: 110, alignment: .leading)
                        TextField("", text: Binding(get: { shown.name },
                                                    set: { var t = shown; t.name = $0; s.updateTheme(t) }))
                            .frame(width: 240)
                    }
                }
                ForEach(Array(Theme.slots.enumerated()), id: \.offset) { _, slot in
                    HStack {
                        Text(slot.label).frame(width: 110, alignment: .leading)
                        if editable {
                            ColorPicker("", selection: Binding(
                                get: { Color(hex: shown[keyPath: slot.key]) },
                                set: { var t = shown; t[keyPath: slot.key] = $0.hex; s.updateTheme(t) }),
                                        supportsOpacity: false)
                                .labelsHidden()
                        } else {
                            RoundedRectangle(cornerRadius: 4).fill(Color(hex: shown[keyPath: slot.key]))
                                .frame(width: 44, height: 22)
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                        }
                        Text(slot.note).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if editable {
                    HStack {
                        Text("Text stays light, so keep the backgrounds dark.")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Delete theme", role: .destructive) { s.deleteTheme(shown.id) }
                    }
                } else {
                    Text("Built-in themes can't be changed. Press New theme to start your own from this one.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            group(L("Language")) {
                HStack {
                    Picker("", selection: Binding(get: { language },
                                                  set: { language = $0; AppLanguage.chosen = $0 })) {
                        Text("Same as this Mac").tag("")
                        Divider()
                        ForEach(AppLanguage.all, id: \.code) { l in Text(verbatim: l.name).tag(l.code) }
                    }
                    .labelsHidden()
                    .frame(width: 240)
                    Spacer()
                }
                if language != AppLanguage.launched {
                    HStack {
                        Text("The new language shows after the app is reopened.")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Reopen now") { AppLanguage.relaunch() }
                    }
                }
            }
            group(L("Printer")) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Printer.current.name)
                        Text("Print queue: \(s.queue)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Change printer…") { showChooser = true }
                }
            }
        }
        .padding(22)
        .frame(width: 520)
        .background(s.palette.bg)
        .fontDesign(.monospaced)
        .tint(s.palette.accent)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showChooser) {
            PrinterChooser(canCancel: true) { showChooser = false }
                .environmentObject(s)
                .fontDesign(.monospaced)
                .tint(s.palette.accent)
                .preferredColorScheme(.dark)
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}

/// "Settings…" in the app menu (Cmd-,). A plain window, so it works the same on every macOS the app supports.
struct SettingsMenuButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Settings…") { openWindow(id: "settings") }
            .keyboardShortcut(",", modifiers: .command)
    }
}
