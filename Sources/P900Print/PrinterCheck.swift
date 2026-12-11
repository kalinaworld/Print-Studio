import Foundation

/// Asks the printer itself, just before a print is sent, whether it can take it: is it reachable
/// on the network, is something wrong with it (out of paper, jam, cover open, empty cartridge),
/// and is the paper it says is loaded the size being printed. Uses only standard IPP attributes,
/// so it works for Epson, Canon and other network printers. Missing information never stops a print.
enum PrinterCheck {

    static let networkFixes = "Try turning the printer off and on. If this Mac is on both Wi-Fi and Ethernet, turn one of them off. If it still can't connect, remove the printer in System Settings > Printers & Scanners and add it again using its IP address."

    struct Found {
        var problems: [String] = []
        /// Set when the paper the printer says is loaded doesn't match. Kept apart so it can be turned off.
        var paper: String?
        var all: [String] { problems + (paper.map { [$0] } ?? []) }
        /// A line for the log when the printer couldn't be asked. Never stops the print.
        var note: String?
    }

    /// Plain-language problems to show before sending; empty when all looks fine.
    /// Runs on a background thread; takes up to a few seconds when the printer doesn't answer.
    static func warnings(queue: String, sheet: SheetSize, useCM: Bool, checkPaper: Bool) -> Found {
        guard let device = CUPS.printer(queue)?.deviceURI else { return Found() }
        let isNetwork = ["ipp://", "ipps://", "dnssd://"].contains { device.hasPrefix($0) }
        // USB and other connections have no network address to ask.
        guard isNetwork else { return Found() }
        // A sleeping printer can take several seconds to wake up and answer, so ask twice, the
        // second time with more patience. If it still doesn't answer, send the print anyway: the
        // Mac's print system waits for the printer much longer than this check does, and a job
        // that really can't get through is caught by the stuck-job check in the status pill.
        guard let uri = CUPS.networkURI(forDeviceURI: device),
              let report = CUPS.report(uri: uri) ?? CUPS.report(uri: uri, timeoutMs: 10000) else {
            return Found(note: "The printer didn't answer the pre-print check (it may be asleep), so the print was sent without it.")
        }
        var out = Found(problems: problems(report.reasons))
        if checkPaper { out.paper = paperMismatch(report, sheet: sheet, useCM: useCM) }
        return out
    }

    /// Reads printer-state-reasons. A "-report" suffix is information only (the P900 says
    /// media-empty-report while printing fine), so only bare keywords, "-error" and "-warning" count.
    static func problems(_ reasons: [String]) -> [String] {
        var out: [String] = []
        for r in reasons where r != "none" && !r.hasPrefix("com.") && !r.hasSuffix("-report") {
            var base = r
            for suffix in ["-error", "-warning"] where base.hasSuffix(suffix) {
                base = String(base.dropLast(suffix.count))
            }
            let text: String?
            switch base {
            case "media-empty", "media-needed": text = "The printer says it is out of paper."
            case "media-jam": text = "The printer reports a paper jam."
            case "cover-open", "door-open", "interlock-open": text = "A cover or door on the printer is open."
            case "marker-supply-empty", "toner-empty": text = "The printer says an ink or toner cartridge is empty."
            case "offline": text = "The printer says it is offline."
            default: text = nil
            }
            if let t = text, !out.contains(t) { out.append(t) }
        }
        return out
    }

    /// Hundredths of a millimeter, the unit IPP uses for paper sizes.
    private static func hmm(_ points: Double) -> Int { Int((points / 72 * 2540).rounded()) }

    /// Compares the selected sheet with the paper the printer says is loaded.
    /// Returns nil when they match or when the printer doesn't say.
    static func paperMismatch(_ report: CUPS.PrinterReport, sheet: SheetSize, useCM: Bool) -> String? {
        var loaded: [(w: Int, h: Int, type: String?)] = report.loaded.compactMap { m in
            guard let w = m.width, let h = m.height, w > 0, h > 0 else { return nil }   // a roll has no height
            return (w, h, m.type)
        }
        if loaded.isEmpty {
            loaded = report.mediaReady.compactMap { k in parseKeyword(k).map { ($0.w, $0.h, nil) } }
        }
        guard !loaded.isEmpty else { return nil }

        let want = (w: hmm(sheet.paperW), h: hmm(sheet.paperH))
        let tolerance = 300   // 3 mm
        func fits(_ m: (w: Int, h: Int, type: String?)) -> Bool {
            (abs(m.w - want.w) <= tolerance && abs(m.h - want.h) <= tolerance) ||
            (abs(m.w - want.h) <= tolerance && abs(m.h - want.w) <= tolerance)
        }
        if loaded.contains(where: fits) { return nil }

        let first = loaded[0]
        var what = size(first.w, first.h, useCM: useCM)
        if let t = first.type.flatMap(typeName) { what += " " + t }
        return "The printer says \(what) paper is loaded. You're printing on \(size(want.w, want.h, useCM: useCM)). Change the paper setting on the printer, or print anyway. If you don't use that setting, you can turn this warning off."
    }

    /// "17 × 22 in" or "43.2 × 55.9 cm".
    static func size(_ w: Int, _ h: Int, useCM: Bool) -> String {
        func num(_ v: Double) -> String {
            let r = (v * 10).rounded() / 10
            return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", r)
        }
        let a = min(w, h), b = max(w, h)
        if useCM { return "\(num(Double(a) / 1000)) × \(num(Double(b) / 1000)) cm" }
        return "\(num(Double(a) / 2540)) × \(num(Double(b) / 2540)) in"
    }

    /// "com.epson-coated" -> "Coated", "photographic-glossy" -> "Photographic glossy".
    static func typeName(_ keyword: String) -> String? {
        var k = keyword
        if k.hasPrefix("com."), let dash = k.firstIndex(of: "-") { k = String(k[k.index(after: dash)...]) }
        k = k.replacingOccurrences(of: "-", with: " ")
        guard !k.isEmpty, k != "auto" else { return nil }
        return k.prefix(1).uppercased() + k.dropFirst()
    }

    /// Reads the size from a PWG media name such as "na_c_17x22in" or "iso_a4_210x297mm".
    static func parseKeyword(_ k: String) -> (w: Int, h: Int)? {
        guard let last = k.split(separator: "_").last else { return nil }
        let s = String(last)
        let unit: Double
        let body: Substring
        if s.hasSuffix("in") { unit = 2540; body = s.dropLast(2) }
        else if s.hasSuffix("mm") { unit = 100; body = s.dropLast(2) }
        else { return nil }
        let parts = body.split(separator: "x").compactMap { Double($0) }
        guard parts.count == 2 else { return nil }
        return (Int((parts[0] * unit).rounded()), Int((parts[1] * unit).rounded()))
    }

    // MARK: A job that can't reach the printer

    /// Looks at the queue on this Mac (local only) for signs that CUPS can't connect to the printer.
    static func connectionProblem(queue: String) -> String? {
        guard let a = CUPS.attributes(uri: "ipp://localhost/printers/\(queue)",
                                      names: ["printer-state-message", "printer-state-reasons"],
                                      timeoutMs: 2000) else { return nil }
        let message = (a["printer-state-message"]?.first ?? "").lowercased()
        let reasons = a["printer-state-reasons"] ?? []
        let signs = ["unable to locate", "unable to connect", "not responding", "connection refused",
                     "waiting for printer to become available"]
        let stuck = signs.contains { message.contains($0) } || reasons.contains("connecting-to-device")
        return stuck ? "The print is waiting because this Mac can't reach the printer. " + networkFixes : nil
    }
}
