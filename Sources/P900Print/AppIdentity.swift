import Foundation

/// The names this fork goes by on disk. They differ from the original Kalina Print Studio's, so both
/// apps can be installed on one Mac without sharing (or overwriting) each other's settings and records.
enum AppIdentity {
    static let name = "Print Studio Kalina (v.RG)"
    /// Folder in ~/Library/Application Support and in the temporary folder.
    static let supportFolder = "PrintStudioKalinaRG"

    static var supportURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(supportFolder, isDirectory: true)
    }
    static var tempURL: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(supportFolder, isDirectory: true)
    }

    /// Earlier builds of this fork used the original app's identifier and folder. The first time the
    /// renamed app opens it copies its settings and records from there. Copies only: the original
    /// app's own files are left as they are.
    static func adoptEarlierData() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "adoptedEarlierData") else { return }
        if d.object(forKey: "printerChosen") == nil,
           let old = UserDefaults.standard.persistentDomain(forName: "com.noahkalina.p900print") {
            for (k, v) in old where !k.hasPrefix("NS") && !k.hasPrefix("Apple") { d.set(v, forKey: k) }
        }
        let fm = FileManager.default
        let oldDir = supportURL.deletingLastPathComponent().appendingPathComponent("P900Print", isDirectory: true)
        try? fm.createDirectory(at: supportURL, withIntermediateDirectories: true)
        for file in (try? fm.contentsOfDirectory(atPath: oldDir.path)) ?? [] where file.hasSuffix(".json") {
            // The original app only knows the P900, whose records are prints.json and ink.json: those stay its own.
            guard file != "prints.json", file != "ink.json" else { continue }
            let to = supportURL.appendingPathComponent(file)
            if !fm.fileExists(atPath: to.path) { try? fm.copyItem(at: oldDir.appendingPathComponent(file), to: to) }
        }
        d.set(true, forKey: "adoptedEarlierData")
    }
}
