import SwiftUI

enum PrinterPhase { case unknown, idle, waiting, printing, offline }

struct QueuedJob: Identifiable {
    let id: String          // e.g. EPSON_SC_P900_Series-2146
    let user: String
    let bytes: Int
    let created: Date?
    // From the job's own record in the print system (empty when it could not be read).
    var state = ""          // pending, pending-held, processing, processing-stopped
    var reasons = ""        // job-state-reasons, e.g. job-printing
    var progress = 0        // job-media-progress, 0...100; many drivers leave it at 0
    var message = ""        // what the driver last said, e.g. "The printer is offline."
    var document = ""       // the file name the job was sent with

    /// The number at the end of the id, which is what cancel and hold take.
    var number: String { String(id.split(separator: "-").last ?? "") }
    /// The print queue the job sits in: the id without the number.
    var queue: String {
        guard let dash = id.lastIndex(of: "-") else { return id }
        return String(id[..<dash])
    }
    var isHeld: Bool { state.contains("held") }
    var isProcessing: Bool { state.hasPrefix("processing") }
    /// A fraction when the driver reports how far the job is, nil when it does not.
    var fraction: Double? { (isProcessing && progress > 0) ? min(Double(progress) / 100, 1) : nil }
}

/// Reads and controls single jobs in the Mac's print queue (cupsd, local only).
enum JobControl {
    /// An ipptool request that asks for one job's attributes. Written to a temp file once.
    private static let requestFile: String? = {
        let text = """
        {
            NAME "job"
            OPERATION Get-Job-Attributes
            GROUP operation-attributes-tag
            ATTR charset attributes-charset utf-8
            ATTR language attributes-natural-language en
            ATTR uri job-uri $uri
            STATUS successful-ok
        }
        """
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("P900Print", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("get-job.test")
        do { try text.write(to: url, atomically: true, encoding: .utf8) } catch { return nil }
        return url.path
    }()

    /// Fills in state, progress and the driver's message for a job.
    static func details(_ job: QueuedJob) -> QueuedJob {
        var j = job
        guard let file = requestFile, !j.number.isEmpty,
              let out = InkReader.shell("/usr/bin/ipptool", ["-tv", "ipp://localhost/jobs/\(j.number)", file]) else { return j }
        for raw in out.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let r = line.range(of: " = ") else { continue }
            let value = String(line[r.upperBound...])
            if line.hasPrefix("job-state ") { j.state = value }
            else if line.hasPrefix("job-state-reasons ") { j.reasons = value }
            else if line.hasPrefix("job-media-progress ") { j.progress = Int(value) ?? 0 }
            else if line.hasPrefix("job-printer-state-message ") { j.message = value }
            else if line.hasPrefix("document-name-supplied ") { j.document = value }
        }
        return j
    }

    static func cancel(_ job: QueuedJob) { _ = InkReader.shell("/usr/bin/cancel", [job.id]) }
    static func hold(_ job: QueuedJob) { _ = InkReader.shell("/usr/bin/lp", ["-i", job.id, "-H", "hold"]) }
    static func release(_ job: QueuedJob) { _ = InkReader.shell("/usr/bin/lp", ["-i", job.id, "-H", "resume"]) }
    /// Starts a paused queue again. macOS pauses a queue by itself after some printer errors.
    static func resume(queue: String) { _ = InkReader.shell("/usr/sbin/cupsenable", [queue]) }
}

/// Watches the Mac's print queue (cupsd, local only). It never talks to the printer over USB.
final class PrinterMonitor: ObservableObject {
    static let shared = PrinterMonitor()

    @Published var phase: PrinterPhase = .unknown
    @Published var jobs: [QueuedJob] = []
    /// Jobs waiting in this Mac's other queues for the same printer model. A Mac often has more than
    /// one queue for one printer (USB and network, or the same printer added twice), and a job sent
    /// to another of them is still on its way to this printer. Shown in the queue window only.
    @Published var otherJobs: [QueuedJob] = []
    private var siblings: (queue: String, printer: String, names: [String], read: Date)?
    @Published var detail = ""
    /// True when the queue itself is paused (as opposed to the printer being switched off or unplugged).
    @Published var queuePaused = false
    private var busy = false

    private static let dateFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return f
    }()

    func refresh(queue: String) {
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let pOut = InkReader.shell("/usr/bin/lpstat", ["-p", queue, "-l"]) ?? ""
            let oOut = InkReader.shell("/usr/bin/lpstat", ["-o"]) ?? ""
            let low = pOut.lowercased()

            // The other queues for this printer model. Finding them reads each queue's driver file,
            // so the list is kept for half a minute.
            let printer = Printer.current.id
            var others: [String]
            if let s = self?.siblings, s.queue == queue, s.printer == printer, Date().timeIntervalSince(s.read) < 30 {
                others = s.names
            } else {
                others = PrinterSetup.queues().filter { $0.model?.id == printer && $0.id != queue }.map { $0.id }
                let found = others
                DispatchQueue.main.async { self?.siblings = (queue, printer, found, Date()) }
            }

            var jobs: [QueuedJob] = []
            var otherJobs: [QueuedJob] = []
            for raw in oOut.split(separator: "\n") {
                let parts = raw.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
                guard parts.count >= 3 else { continue }
                let dateText = parts.dropFirst(3).joined(separator: " ")
                let job = QueuedJob(id: parts[0], user: parts[1], bytes: Int(parts[2]) ?? 0,
                                    created: Self.dateFormat.date(from: dateText))
                if job.queue == queue { jobs.append(job) }
                else if others.contains(job.queue) { otherJobs.append(job) }
            }

            jobs = jobs.map { JobControl.details($0) }
            otherJobs = otherJobs.map { JobControl.details($0) }

            var phase: PrinterPhase
            var detail = ""
            if pOut.isEmpty {
                phase = .unknown
            } else if low.contains("offline") || low.contains("disabled") || low.contains("paused") {
                phase = .offline
                detail = pOut.split(separator: "\n")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .first { let l = $0.lowercased(); return l.contains("offline") || l.contains("paused") || l.contains("disabled") } ?? ""
            } else if low.contains("now printing") {
                phase = .printing
            } else if !jobs.isEmpty {
                phase = .waiting
            } else {
                phase = .idle
            }

            DispatchQueue.main.async {
                self?.phase = phase
                self?.jobs = jobs
                self?.otherJobs = otherJobs
                self?.detail = detail
                self?.queuePaused = low.contains("paused") || low.contains("disabled")
                self?.busy = false
            }
        }
    }
}

/// Compact printer status for the top right of the window. Shown while a job is printing, waiting, or the printer is offline.
struct StatusPill: View {
    @EnvironmentObject var s: AppState
    @ObservedObject var mon = PrinterMonitor.shared
    @ObservedObject var stats = PrintStats.shared
    @ViewState private var now = Date()

    private var color: Color {
        switch mon.phase {
        case .idle: return Color(hex: 0x4CAF6A)
        case .printing: return Color(hex: 0x4DA3FF)
        case .waiting, .unknown: return Color.secondary
        case .offline: return s.palette.accent
        }
    }

    private var label: String {
        switch mon.phase {
        case .unknown: return L("Printer status unknown")
        case .idle: return L("Printer idle")
        case .waiting: return mon.jobs.count == 1 ? L("1 job waiting") : L("\(mon.jobs.count) jobs waiting")
        case .printing: return L("Printing")
        case .offline: return L("Printer offline")
        }
    }

    private func title(_ j: QueuedJob) -> String {
        stats.records.first { $0.jobID == j.id }?.title ?? j.id
    }

    private func elapsed(_ j: QueuedJob) -> String {
        guard let c = j.created else { return "" }
        let t = max(0, Int(now.timeIntervalSince(c)))
        return String(format: "%d:%02d", t / 60, t % 60)
    }

    var body: some View {
        HStack(spacing: 8) {
            Button { s.queueWindowRequest += 1 } label: {
                Image(systemName: "list.bullet.rectangle")
            }
            .buttonStyle(.plain)
            .help("Show the print queue (Cmd-J)")
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).foregroundStyle(mon.phase == .offline ? s.palette.accent : Color.primary)
            if let j = mon.jobs.first {
                Text(title(j))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 140)
                Text(elapsed(j)).monospacedDigit().foregroundStyle(.secondary)
                if mon.jobs.count > 1 {
                    Text("+\(mon.jobs.count - 1)").foregroundStyle(.secondary)
                }
            }
            if !mon.jobs.isEmpty {
                Button("Cancel") { s.cancelAllJobs() }
                    .controlSize(.small)
            }
        }
        .font(.caption)
        .help(mon.phase == .offline ? "Check power and the network cable, or switch it off and on again." : "Printer status")
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { t in
            now = t
        }
    }
}
