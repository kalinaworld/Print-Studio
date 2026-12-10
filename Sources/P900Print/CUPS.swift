import Foundation
import CCups

/// Talks to the Mac's print system (CUPS) directly, inside the app, instead of running
/// lp, lpstat, cancel, ipptool and ippfind. Apps from the Mac App Store run in a sandbox and
/// can't count on running command-line tools, but they can use this library to print.
enum CUPS {

    struct Printer {
        var name: String            // the queue name, e.g. EPSON_SC_P900_Series
        var info: String            // the friendly name shown in System Settings
        var makeAndModel: String
        var deviceURI: String
        var state: Int              // 3 idle, 4 printing, 5 stopped
        var reasons: [String]       // printer-state-reasons, e.g. ["none"] or ["offline-report"]
        var isAccepting: Bool
        var isDefault: Bool

        var isPrinting: Bool { state == 4 }
        /// Stopped (paused or disabled), not accepting jobs, or the printer itself reports it is offline.
        var isOffline: Bool {
            state == 5 || !isAccepting || reasons.contains { $0.hasPrefix("offline") || $0 == "paused" }
        }
        var stateText: String {
            switch state {
            case 3: return "idle"
            case 4: return "printing"
            case 5: return "stopped"
            default: return "unknown"
            }
        }
        /// One plain line for the status area, used when the printer is offline or paused.
        var problemText: String {
            var parts: [String] = []
            if state == 5 { parts.append("Printer \(info.isEmpty ? name : info) is paused") }
            if !isAccepting { parts.append("not accepting jobs") }
            let alerts = reasons.filter { $0 != "none" }
            if !alerts.isEmpty { parts.append("alerts: " + alerts.joined(separator: ", ")) }
            return parts.joined(separator: "; ")
        }
    }

    struct Job {
        var id: Int32
        var queue: String
        var user: String
        var title: String
        var bytes: Int
        var created: Date?
        /// The same ID the old lp command printed ("request id is EPSON_SC_P900_Series-12"),
        /// so print history from before this change still matches.
        var fullID: String { "\(queue)-\(id)" }
    }

    // MARK: Printers

    static func printers() -> [Printer] {
        var dests: UnsafeMutablePointer<cups_dest_t>? = nil
        let n = cupsGetDests2(nil, &dests)
        guard n > 0, let list = dests else { return [] }
        defer { cupsFreeDests(n, list) }

        var out: [Printer] = []
        for i in 0..<Int(n) {
            let d = list[i]
            if d.instance != nil { continue }   // lpoptions instances are copies of a real queue
            func opt(_ key: String) -> String {
                guard let c = cupsGetOption(key, d.num_options, d.options) else { return "" }
                return String(cString: c)
            }
            let reasons = opt("printer-state-reasons")
                .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            out.append(Printer(name: String(cString: d.name),
                               info: opt("printer-info"),
                               makeAndModel: opt("printer-make-and-model"),
                               deviceURI: opt("device-uri"),
                               state: Int(opt("printer-state")) ?? 0,
                               reasons: reasons.isEmpty ? ["none"] : reasons,
                               isAccepting: opt("printer-is-accepting-jobs") != "false",
                               isDefault: d.is_default != 0))
        }
        return out
    }

    static func printer(_ name: String) -> Printer? {
        printers().first { $0.name == name }
    }

    // MARK: Jobs

    /// Jobs that are waiting or printing on this queue, oldest first.
    static func jobs(_ queue: String) -> [Job] {
        var jobs: UnsafeMutablePointer<cups_job_t>? = nil
        // myjobs 0 = everyone's jobs, whichjobs 0 = CUPS_WHICHJOBS_ACTIVE
        let n = cupsGetJobs2(nil, &jobs, queue, 0, 0)
        guard n > 0, let list = jobs else { return [] }
        defer { cupsFreeJobs(n, list) }

        var out: [Job] = []
        for i in 0..<Int(n) {
            let j = list[i]
            let created = j.creation_time > 0 ? Date(timeIntervalSince1970: TimeInterval(j.creation_time)) : nil
            out.append(Job(id: j.id,
                           queue: j.dest.map { String(cString: $0) } ?? queue,
                           user: j.user.map { String(cString: $0) } ?? "",
                           title: j.title.map { String(cString: $0) } ?? "",
                           bytes: Int(j.size) * 1024,   // CUPS reports kilobytes
                           created: created))
        }
        return out.sorted { $0.id < $1.id }
    }

    /// Cancels every job on the queue. Returns false if CUPS refused.
    @discardableResult
    static func cancelAll(_ queue: String) -> Bool {
        let status = cupsCancelJob2(nil, queue, -1, 0)   // -1 = CUPS_JOBID_ALL
        return Int(status.rawValue) >= 0 && Int(status.rawValue) < 0x0400
    }

    // MARK: Printing

    struct SubmitError: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    /// Sends a file to the queue with the given driver options. Returns the CUPS job number.
    static func submit(file: URL, queue: String, title: String, copies: Int,
                       options: [(String, String)]) throws -> Int32 {
        var num: Int32 = 0
        var opts: UnsafeMutablePointer<cups_option_t>? = nil
        num = cupsAddOption("copies", String(max(1, copies)), num, &opts)
        for (k, v) in options {
            num = cupsAddOption(k, v, num, &opts)
        }
        defer { cupsFreeOptions(num, opts) }

        let id = cupsPrintFile2(nil, queue, file.path, title, num, opts)
        if id == 0 {
            let why = cupsLastErrorString().map { String(cString: $0) } ?? "unknown error"
            throw SubmitError(message: why)
        }
        return id
    }

    // MARK: Asking a printer about itself (IPP)

    /// Asks a printer or a queue for some of its attributes. Every value comes back as text,
    /// numbers included, e.g. ["marker-levels": ["80", "75", ...], "printer-state": ["3"]].
    /// A URI on localhost goes through the Mac's print system; anything else goes to the printer.
    static func attributes(uri: String, names: [String], timeoutMs: Int32 = 8000) -> [String: [String]]? {
        request(uri: uri, names: names, timeoutMs: timeoutMs) { resp in
            var out: [String: [String]] = [:]
            var a: OpaquePointer? = ippFirstAttribute(resp)
            while let attr = a {
                if let cName = ippGetName(attr) {
                    out[String(cString: cName)] = values(attr)
                }
                a = ippNextAttribute(resp)
            }
            return out
        }
    }

    /// Paper the printer says is loaded, from the standard media-col-ready attribute.
    /// Sizes are in hundredths of a millimeter, as IPP reports them. A roll has no height.
    struct LoadedMedia {
        var width: Int?
        var height: Int?
        var type: String?
        var source: String?
    }

    /// What the printer itself reports, asked over the network with standard IPP attributes
    /// (so it works the same for Epson, Canon and other brands).
    struct PrinterReport {
        var state: Int
        var reasons: [String]
        var message: String
        var mediaReady: [String]      // e.g. ["na_c_17x22in"]
        var loaded: [LoadedMedia]
    }

    /// Asks the printer at this network address for its state and loaded paper.
    /// Returns nil when the printer does not answer within the timeout.
    static func report(uri: String, timeoutMs: Int32 = 3000) -> PrinterReport? {
        let names = ["printer-state", "printer-state-reasons", "printer-state-message",
                     "media-ready", "media-col-ready"]
        return request(uri: uri, names: names, timeoutMs: timeoutMs) { resp in
            func strings(_ name: String) -> [String] {
                guard let a = ippFindAttribute(resp, name, IPP_TAG_ZERO) else { return [] }
                return values(a)
            }
            var loaded: [LoadedMedia] = []
            if let col = ippFindAttribute(resp, "media-col-ready", IPP_TAG_BEGIN_COLLECTION) {
                for i in 0..<ippGetCount(col) {
                    guard let m = ippGetCollection(col, i) else { continue }
                    var item = LoadedMedia()
                    if let sizeAttr = ippFindAttribute(m, "media-size", IPP_TAG_BEGIN_COLLECTION),
                       let size = ippGetCollection(sizeAttr, 0) {
                        if let x = ippFindAttribute(size, "x-dimension", IPP_TAG_INTEGER) { item.width = Int(ippGetInteger(x, 0)) }
                        if let y = ippFindAttribute(size, "y-dimension", IPP_TAG_INTEGER) { item.height = Int(ippGetInteger(y, 0)) }
                    }
                    if let t = ippFindAttribute(m, "media-type", IPP_TAG_ZERO) { item.type = values(t).first }
                    if let src = ippFindAttribute(m, "media-source", IPP_TAG_ZERO) { item.source = values(src).first }
                    loaded.append(item)
                }
            }
            return PrinterReport(state: Int(strings("printer-state").first ?? "") ?? 0,
                                 reasons: strings("printer-state-reasons"),
                                 message: strings("printer-state-message").first ?? "",
                                 mediaReady: strings("media-ready"),
                                 loaded: loaded)
        }
    }

    /// Every value of one attribute as text. Collections are skipped.
    private static func values(_ attr: OpaquePointer) -> [String] {
        let tag = ippGetValueTag(attr)
        var out: [String] = []
        for i in 0..<ippGetCount(attr) {
            if tag == IPP_TAG_INTEGER || tag == IPP_TAG_ENUM {
                out.append(String(ippGetInteger(attr, i)))
            } else if tag == IPP_TAG_BOOLEAN {
                out.append(ippGetBoolean(attr, i) != 0 ? "true" : "false")
            } else if tag == IPP_TAG_BEGIN_COLLECTION {
                continue
            } else if let s = ippGetString(attr, i, nil) {
                out.append(String(cString: s))
            }
        }
        return out
    }

    /// Sends Get-Printer-Attributes and hands the response to `read`. Returns nil if the
    /// printer can't be reached or refuses the request.
    private static func request<T>(uri: String, names: [String], timeoutMs: Int32,
                                   _ read: (OpaquePointer) -> T) -> T? {
        var scheme = [CChar](repeating: 0, count: 32)
        var userpass = [CChar](repeating: 0, count: 256)
        var host = [CChar](repeating: 0, count: 256)
        var resource = [CChar](repeating: 0, count: 1024)
        var port: Int32 = 0
        let sep = httpSeparateURI(HTTP_URI_CODING_ALL, uri, &scheme, 32, &userpass, 256,
                                  &host, 256, &port, &resource, 1024)
        guard Int(sep.rawValue) >= 0 else { return nil }
        let hostName = String(cString: host)
        let isLocal = hostName == "localhost" || hostName == "127.0.0.1" || hostName == "::1"

        var http: OpaquePointer? = nil
        if !isLocal {
            let enc = String(cString: scheme) == "ipps" ? HTTP_ENCRYPTION_ALWAYS : HTTP_ENCRYPTION_IF_REQUESTED
            http = httpConnect2(hostName, port, nil, AF_UNSPEC, enc, 1, timeoutMs, nil)
            guard let h = http else { return nil }
            // Without this a printer that connects but never answers would hold the request for minutes.
            httpSetTimeout(h, Double(timeoutMs) / 1000, nil, nil)
        }
        defer { if let h = http { httpClose(h) } }

        guard let req = ippNewRequest(IPP_OP_GET_PRINTER_ATTRIBUTES) else { return nil }
        ippAddString(req, IPP_TAG_OPERATION, IPP_TAG_URI, "printer-uri", nil, uri)
        let cNames = names.map { strdup($0) }
        defer { cNames.forEach { free($0) } }
        let constNames: [UnsafePointer<CChar>?] = cNames.map { UnsafePointer($0) }
        constNames.withUnsafeBufferPointer { buf in
            _ = ippAddStrings(req, IPP_TAG_OPERATION, IPP_TAG_KEYWORD, "requested-attributes",
                              Int32(buf.count), nil, buf.baseAddress)
        }

        // cupsDoRequest frees the request.
        guard let resp = cupsDoRequest(http, req, String(cString: resource)) else { return nil }
        defer { ippDelete(resp) }
        let status = Int(ippGetStatusCode(resp).rawValue)
        guard status >= 0 && status < 0x0400 else { return nil }
        return read(resp)
    }

    // MARK: Finding the printer on the network

    /// Turns the queue's device address into one the printer itself answers on.
    /// ipp:// and ipps:// are used as they are. dnssd:// (a printer added with Bonjour) is looked up
    /// on the network. USB printers have no network address, so this returns nil for them.
    static func networkURI(forDeviceURI device: String) -> String? {
        let scheme: String
        if device.hasPrefix("dnssd://") { scheme = "dnssd://" }
        else if device.hasPrefix("ipp://") { scheme = "ipp://" }
        else if device.hasPrefix("ipps://") { scheme = "ipps://" }
        else { return nil }
        // dnssd://EPSON%20SC-P900%20Series._ipp._tcp.local./?uuid=...
        // macOS can also write a Bonjour name as an ipp:// address:
        // ipp://EPSON%20SC-P900%20Series._ipp._tcp.local./  Both have to be looked up.
        // A plain ipp:// address (a host name or IP) is used as it is.
        let rest = device.dropFirst(scheme.count)
        let hostPart = String(rest.prefix { $0 != "/" })
        let decoded = hostPart.removingPercentEncoding ?? hostPart
        for type in ["._ipps._tcp.", "._ipp._tcp."] {
            guard let r = decoded.range(of: type) else { continue }
            let name = String(decoded[..<r.lowerBound])
            let domain = String(decoded[r.upperBound...])
            let svc = String(type.dropFirst())
            return BonjourLookup().resolve(name: name, type: svc, domain: domain.isEmpty ? "local." : domain,
                                           secure: type.contains("ipps"))
        }
        return scheme == "dnssd://" ? nil : device
    }
}

/// Resolves one Bonjour printer name to an ipp:// address. Runs on a background thread.
private final class BonjourLookup: NSObject, NetServiceDelegate {
    private var finished = false

    func resolve(name: String, type: String, domain: String, secure: Bool, timeout: TimeInterval = 4) -> String? {
        let service = NetService(domain: domain, type: type, name: name)
        service.delegate = self
        service.schedule(in: .current, forMode: .default)
        service.resolve(withTimeout: timeout)
        let end = Date().addingTimeInterval(timeout + 0.5)
        while !finished && Date() < end {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
        }
        service.stop()
        service.remove(from: .current, forMode: .default)
        guard let host = service.hostName, service.port > 0 else { return nil }
        var path = "ipp/print"
        if let txt = service.txtRecordData(),
           let rp = NetService.dictionary(fromTXTRecord: txt)["rp"],
           let s = String(data: rp, encoding: .utf8), !s.isEmpty {
            path = s
        }
        let cleanHost = host.hasSuffix(".") ? String(host.dropLast()) : host
        return "\(secure ? "ipps" : "ipp")://\(cleanHost):\(service.port)/\(path)"
    }

    func netServiceDidResolveAddress(_ sender: NetService) { finished = true }
    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) { finished = true }
}
