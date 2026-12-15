import XCTest
@testable import P900Print

/// Runs `body` as if the app were built for `printer`, then puts the build's printer back.
func withPrinter<T>(_ printer: PrinterModel, _ body: () throws -> T) rethrows -> T {
    let saved = Printer.override
    Printer.override = printer
    defer { Printer.override = saved }
    return try body()
}

/// Runs `body` as if the Mac's region were metric or US, with sheet names in those units.
func withRegion<T>(metric: Bool, _ body: () throws -> T) rethrows -> T {
    let savedRegion = SheetSize.regionOverride
    let savedUnits = SheetSize.metric
    SheetSize.regionOverride = metric
    SheetSize.metric = metric
    defer {
        SheetSize.regionOverride = savedRegion
        SheetSize.metric = savedUnits
    }
    return try body()
}

/// The repository's root folder, for the PPDs and fixtures.
let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")

/// Each printer's PPD, kept in the repository so the tests don't need the drivers installed.
func ppdURL(_ printer: PrinterModel) -> URL {
    switch printer {
    case .p900: return repoRoot.appendingPathComponent("EPSON_SC_P900_Series.ppd")
    case .et8550: return repoRoot.appendingPathComponent("EPSON_ET_8550_Series.ppd")
    }
}

/// The PickOne options in a PPD and the values each allows, plus whether custom page sizes are allowed.
struct PPD {
    var options: [String: Set<String>] = [:]
    var customPageSize = false

    init(_ url: URL) throws {
        let text = try String(contentsOf: url, encoding: .isoLatin1)
        var current: String?
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if line.hasPrefix("*CustomPageSize") { customPageSize = true }
            if line.hasPrefix("*OpenUI *") {
                // *OpenUI *EPIJ_Medi/Media Type: PickOne   or   *OpenUI *PageSize: PickOne
                let name = line.dropFirst("*OpenUI *".count).prefix { $0 != "/" && $0 != ":" }
                current = String(name)
                options[current!] = []
            } else if line.hasPrefix("*CloseUI") {
                current = nil
            } else if let key = current, line.hasPrefix("*\(key) ") {
                // *EPIJ_Medi 53/Velvet Fine Art Paper: "..."
                let value = line.dropFirst(key.count + 2).prefix { $0 != "/" && $0 != ":" }
                options[key, default: []].insert(String(value))
            }
        }
    }
}
