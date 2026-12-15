import AppKit

/// Installs the "Send to <app>" Photoshop script that build.sh puts in the app bundle, so it shows
/// under File > Scripts in Photoshop. Photoshop lists the scripts in its Presets/Scripts folder.
enum PhotoshopScript {
    /// The script made for this app (its inbox folder and name are filled in by build.sh).
    static var bundled: URL? {
        Bundle.main.url(forResource: "Send to \(AppConfig.appName)", withExtension: "jsx")
    }

    /// Presets/Scripts in every Photoshop install in /Applications.
    static func scriptFolders() -> [URL] {
        let apps = URL(fileURLWithPath: "/Applications")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: apps.path)) ?? []
        return names.filter { $0.hasPrefix("Adobe Photoshop") }
            .map { apps.appendingPathComponent($0).appendingPathComponent("Presets/Scripts", isDirectory: true) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .sorted { $0.path > $1.path }   // newest version first
    }

    static func install() {
        guard let script = bundled else {
            alert("No Photoshop script in this copy of the app",
                  "Build the app with build.sh, which makes the script for it.")
            return
        }
        let fm = FileManager.default
        var installed: [String] = []
        var failed: [String] = []
        for folder in scriptFolders() {
            let dest = folder.appendingPathComponent(script.lastPathComponent)
            do {
                if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
                try fm.copyItem(at: script, to: dest)
                installed.append(photoshopName(folder))
            } catch {
                failed.append(photoshopName(folder))
            }
        }
        let name = (script.lastPathComponent as NSString).deletingPathExtension
        if !installed.isEmpty {
            var text = "Restart Photoshop, then use File > Scripts > \(name)."
            if !failed.isEmpty { text += "\n\nCouldn't write to \(failed.joined(separator: ", ")), so it isn't there yet." }
            alert("Installed in \(installed.joined(separator: ", "))", text)
            return
        }
        // No Photoshop found, or its folder can't be written: show the script so it can be run by hand.
        NSWorkspace.shared.activateFileViewerSelecting([script])
        let why = failed.isEmpty ? "No Photoshop was found in Applications."
                                 : "Couldn't write to the Scripts folder of \(failed.joined(separator: ", "))."
        alert("Photoshop script shown in Finder",
              "\(why) In Photoshop, use File > Scripts > Browse… and pick \(script.lastPathComponent), or copy it into Photoshop's Presets/Scripts folder so it shows up under File > Scripts.")
    }

    /// "Adobe Photoshop 2025" from its Presets/Scripts folder.
    private static func photoshopName(_ folder: URL) -> String {
        folder.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
    }

    private static func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}
