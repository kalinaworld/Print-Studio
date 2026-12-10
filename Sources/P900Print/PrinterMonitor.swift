import SwiftUI

enum PrinterPhase { case unknown, idle, waiting, printing, offline }

struct QueuedJob: Identifiable {
    let id: String          // e.g. EPSON_SC_P900_Series-2146
    let user: String
    let bytes: Int
    let created: Date?
}

/// Watches the Mac's print queue (cupsd, local only). It never talks to the printer over USB.
final class PrinterMonitor: ObservableObject {
    static let shared = PrinterMonitor()

    @Published var phase: PrinterPhase = .unknown
    @Published var jobs: [QueuedJob] = []
    @Published var detail = ""
    /// Set when a job has waited over a minute and the queue says it can't reach the printer.
    @Published var connectionProblem: String?
    private var busy = false

    func refresh(queue: String) {
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let printer = CUPS.printer(queue)
            let jobs = CUPS.jobs(queue).map {
                QueuedJob(id: $0.fullID, user: $0.user, bytes: $0.bytes, created: $0.created)
            }

            var phase: PrinterPhase
            var detail = ""
            if let p = printer {
                if p.isOffline {
                    phase = .offline
                    detail = p.problemText
                } else if p.isPrinting {
                    phase = .printing
                } else if !jobs.isEmpty {
                    phase = .waiting
                } else {
                    phase = .idle
                }
            } else {
                phase = .unknown
            }

            // A job that has waited over a minute: check whether CUPS is failing to reach the printer.
            var problem: String? = nil
            if let oldest = jobs.compactMap(\.created).min(), Date().timeIntervalSince(oldest) > 60 {
                problem = PrinterCheck.connectionProblem(queue: queue)
                if problem != nil { detail = "Can't reach the printer" }
            }

            DispatchQueue.main.async {
                self?.connectionProblem = problem
                self?.phase = phase
                self?.jobs = jobs
                self?.detail = detail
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

    private var warn: Bool { mon.phase == .offline || mon.connectionProblem != nil }

    private var label: String {
        if mon.connectionProblem != nil { return "Can't reach printer" }
        switch mon.phase {
        case .unknown: return "Printer status unknown"
        case .idle: return "Printer idle"
        case .waiting: return mon.jobs.count == 1 ? "1 job waiting" : "\(mon.jobs.count) jobs waiting"
        case .printing: return "Printing"
        case .offline: return "Printer offline"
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
            Circle().fill(warn ? s.palette.accent : color).frame(width: 8, height: 8)
            Text(label).foregroundStyle(warn ? s.palette.accent : Color.primary)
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
        .help(mon.connectionProblem
              ?? (mon.phase == .offline ? "Check power and the network cable, or switch it off and on again." : "Printer status"))
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { t in
            now = t
        }
    }
}
