import SwiftUI
import AppKit

@main
struct P900PrintApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var state = AppState.shared

    init() {
        AppIdentity.adoptEarlierData()
        // Command line self test, used by check_color_pipeline.py. Never opens a window.
        // --printer p900|r3000 picks the printer model for the command line checks below.
        if let i = CommandLine.arguments.firstIndex(of: "--printer"), CommandLine.arguments.count > i + 1,
           let m = PrinterModel.find(CommandLine.arguments[i + 1]) {
            Printer.current = m
        }
        if CommandLine.arguments.contains("--selftest") {
            exit(SelfTest.run(args: CommandLine.arguments))
        }
        // Prints the ink levels the app reads for a queue, e.g. --ink EPSON_Epson_Stylus_Photo_R3000. Never opens a window.
        if let i = CommandLine.arguments.firstIndex(of: "--ink") {
            let wanted = CommandLine.arguments.count > i + 1 ? CommandLine.arguments[i + 1] : Printer.defaultQueue
            guard let queue = Spooler.resolveQueue(wanted), let r = InkReader.read(queue: queue) else {
                print("No ink reading for \(wanted)."); exit(1)
            }
            print("queue: \(queue)  state: \(r.state)  reasons: \(r.reasons)")
            for (name, level) in zip(Ink.names, r.levels) { print("\(name): \(level < 0 ? "unknown" : "\(level)%")") }
            exit(0)
        }
    }

    var body: some Scene {
        Window(Text(verbatim: AppIdentity.name), id: "main") {
            ContentView()
                .environmentObject(state)
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About \(AppIdentity.name)") { Support.showAbout() }
            }
            CommandGroup(replacing: .appSettings) {
                SettingsMenuButton()
            }
            CommandGroup(after: .toolbar) {
                Button("Show Log") { state.tab = .log }
                    .keyboardShortcut("l", modifiers: .command)
                Button("Show Print Queue") { state.queueWindowRequest += 1 }
                    .keyboardShortcut("j", modifiers: .command)
            }
            CommandGroup(replacing: .help) {
                Button("Support Print Studio…") { NSWorkspace.shared.open(Support.shopURL) }
            }
            CommandGroup(replacing: .newItem) {
                Button("New Print") { state.newPrint() }
                    .keyboardShortcut("n", modifiers: .command)
                Button("Open Image…") { state.openPanel() }
                    .keyboardShortcut("o", modifiers: .command)
            }
            CommandGroup(replacing: .printItem) {
                Button("Print") { state.startPrint(dryRun: false) }
                    .keyboardShortcut("p", modifiers: .command)
            }
        }
        Window("All Prints", id: "all-prints") {
            AllPrintsView()
                .environmentObject(state)
        }
        .defaultSize(width: 780, height: 720)
        Window("Print Queue", id: "queue") {
            QueueView()
                .environmentObject(state)
        }
        .defaultSize(width: 620, height: 320)
        Window("Settings", id: "settings") {
            SettingsView()
                .environmentObject(state)
        }
        .windowResizability(.contentSize)
    }
}

/// Print Studio is free. A quiet pointer to the shop, only in the About box and the Help menu.
enum Support {
    static let shopURL = URL(string: "https://shop.noahkalina.com")!

    static func showAbout() {
        let text = NSMutableAttributedString(
            string: L("Print Studio is free. If you enjoy it, consider collecting a print from "),
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
        text.append(NSAttributedString(string: "shop.noahkalina.com",
                                       attributes: [.font: NSFont.systemFont(ofSize: 11), .link: shopURL]))
        text.append(NSAttributedString(string: ".",
                                       attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor]))
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        text.addAttribute(.paragraphStyle, value: center, range: NSRange(location: 0, length: text.length))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: text])
        NSApp.activate(ignoringOtherApps: true)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
        AppState.shared.startInbox()
        PrintStats.shared.refreshInk(queue: AppState.shared.queue)
        for arg in CommandLine.arguments.dropFirst() where FileManager.default.fileExists(atPath: arg) {
            AppState.shared.load(url: URL(fileURLWithPath: arg))
            break
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let u = urls.first { AppState.shared.load(url: u) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
