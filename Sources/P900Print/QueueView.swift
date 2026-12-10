import SwiftUI
import AppKit

/// The print queue in its own window: every job waiting for or running on the chosen printer,
/// with a bar that moves while the job is busy and fills up when the driver reports progress.
/// Opens when you press Print. Not modal, so you can keep working.
struct QueueView: View {
    @EnvironmentObject var s: AppState
    @ObservedObject var mon = PrinterMonitor.shared
    @ObservedObject var stats = PrintStats.shared
    @ViewState private var confirmAll = false

    /// Every job on its way to this printer: the chosen queue first, then the Mac's other queues for it.
    private var allJobs: [QueuedJob] { mon.jobs + mon.otherJobs }

    private var subtitle: String {
        var parts = [allJobs.count == 1 ? L("1 job") : L("\(allJobs.count) jobs")]
        switch mon.phase {
        case .offline: parts.append(mon.queuePaused ? L("queue paused") : L("printer offline"))
        case .printing: parts.append(L("printing"))
        default: break
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Printer.current.name).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if mon.queuePaused {
                    Button("Resume queue") { s.resumeQueue() }
                        .help("The print queue is paused. macOS does this after some printer errors.")
                }
                if allJobs.count > 1 {
                    Button("Cancel all", role: .destructive) { confirmAll = true }
                        .confirmationDialog("Cancel all \(allJobs.count) jobs?", isPresented: $confirmAll,
                                            titleVisibility: .visible) {
                            Button("Cancel all jobs", role: .destructive) {
                                for j in allJobs { s.cancelJob(j) }
                            }
                        } message: {
                            Text("They are also removed from the print history.")
                        }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider()

            if allJobs.isEmpty && s.sendState != .sending {
                VStack(spacing: 6) {
                    Image(systemName: "tray").font(.title2).foregroundStyle(.secondary)
                    Text("No jobs in the queue.").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        if s.sendState == .sending {
                            PreparingRow(title: s.imageURL?.displayName ?? L("Print"), thumb: s.preview)
                        }
                        ForEach(allJobs) { j in
                            QueueRow(job: j, record: stats.records.first { $0.jobID == j.id },
                                     otherQueue: j.queue != s.queue)
                        }
                    }
                    .padding(14)
                }
            }
        }
        .frame(minWidth: 520, idealWidth: 620, minHeight: 220, idealHeight: 320)
        .background(s.palette.bg)
        .fontDesign(.monospaced)
        .tint(s.palette.accent)
        .preferredColorScheme(.dark)
        .onAppear { mon.refresh(queue: s.queue) }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            mon.refresh(queue: s.queue)
        }
    }
}

/// The print that is still being converted and handed to macOS, before it has a place in the queue.
private struct PreparingRow: View {
    @EnvironmentObject var s: AppState
    let title: String
    let thumb: NSImage?

    var body: some View {
        HStack(spacing: 12) {
            QueueThumb(image: thumb)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).lineLimit(1)
                QueueBar(fraction: nil, moving: true, color: s.palette.accent, track: s.palette.line)
                Text("Preparing: converting colors and sending to the print queue")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(s.palette.tile))
    }
}

private struct QueueRow: View {
    @EnvironmentObject var s: AppState
    @ObservedObject var mon = PrinterMonitor.shared
    let job: QueuedJob
    let record: PrintRecord?
    /// The job sits in another of this Mac's queues for the same printer, so its queue is named.
    var otherQueue = false
    @ViewState private var thumb: NSImage?
    @ViewState private var confirmCancel = false
    @ViewState private var now = Date()

    private var title: String {
        if let r = record { return r.title }
        if !job.document.isEmpty { return job.document }
        return job.id
    }

    /// Stalled means the job is not moving: held, or the printer or queue is not taking it.
    private var stalled: Bool { job.isHeld || mon.phase == .offline }

    private var stateText: String {
        if job.isHeld { return L("Held") }
        if job.isProcessing {
            if let f = job.fraction { return L("Printing \(Int((f * 100).rounded()))%") }
            return job.state.contains("stopped") ? L("Stopped") : L("Printing")
        }
        return L("Waiting")
    }

    private var statusLine: String {
        var parts = [stateText]
        if let r = record {
            parts.append(r.paper)
            if r.copies > 1 { parts.append(L("\(r.copies) copies")) }
        }
        if let c = job.created {
            let t = max(0, Int(now.timeIntervalSince(c)))
            parts.append(String(format: "%d:%02d", t / 60, t % 60))
        }
        if otherQueue { parts.append(job.queue) }
        if !job.message.isEmpty { parts.append(job.message) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            QueueThumb(image: thumb)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).lineLimit(1).truncationMode(.middle)
                QueueBar(fraction: job.fraction,
                         moving: job.isProcessing && !stalled,
                         color: stalled ? Color.secondary : s.palette.accent,
                         track: s.palette.line)
                Text(statusLine)
                    .font(.caption)
                    .foregroundStyle(mon.phase == .offline && !job.message.isEmpty ? s.palette.accent : Color.secondary)
                    .lineLimit(1)
            }
            // Hold and release only make sense for a job that has not started: stopping one that is
            // already going to the printer leaves a half-printed sheet.
            Button { s.setHeld(job, !job.isHeld) } label: {
                Image(systemName: job.isHeld ? "play.circle.fill" : "pause.circle.fill").font(.title2)
            }
            .buttonStyle(.plain)
            .foregroundStyle(job.isProcessing ? Color.secondary.opacity(0.35) : Color.secondary)
            .disabled(job.isProcessing)
            .help(job.isProcessing ? "This job has already started. Cancel it to stop it."
                  : (job.isHeld ? "Release this job so it prints" : "Hold this job in the queue"))

            Button { confirmCancel = true } label: {
                Image(systemName: "xmark.circle.fill").font(.title2)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Cancel this job")
            .confirmationDialog("Cancel \"\(title)\"?", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("Cancel job", role: .destructive) { s.cancelJob(job) }
            } message: {
                Text(job.isProcessing && mon.phase != .offline
                     ? "This job is being sent to the printer. Cancelling from the Mac can leave a half-printed sheet or knock the printer offline; the printer's own cancel button is safer. It is also removed from the print history."
                     : "It is also removed from the print history.")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(s.palette.tile))
        .onAppear { loadThumb() }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { t in
            now = t
            if thumb == nil { loadThumb() }
        }
    }

    private func loadThumb() {
        guard thumb == nil, let f = record?.folder else { return }
        let url = URL(fileURLWithPath: f).appendingPathComponent("thumb.jpg")
        DispatchQueue.global(qos: .utility).async {
            let img = NSImage(contentsOf: url)
            DispatchQueue.main.async { if img != nil { thumb = img } }
        }
    }
}

private struct QueueThumb: View {
    let image: NSImage?
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.12))
            if let i = image {
                Image(nsImage: i).resizable().scaledToFit().padding(2)
            } else {
                Image(systemName: "doc").foregroundStyle(.secondary)
            }
        }
        .frame(width: 48, height: 48)
    }
}

/// A thin bar. With a fraction it fills from the left. Without one it shows a short segment that
/// sweeps across while `moving`, and sits still on the left when the job is stalled.
struct QueueBar: View {
    let fraction: Double?
    let moving: Bool
    let color: Color
    let track: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                if let f = fraction {
                    Capsule().fill(color).frame(width: max(6, w * f))
                        .animation(.easeInOut(duration: 0.6), value: f)
                } else if moving {
                    // Driven by the clock, so every bar sweeps in step and nothing needs to be stored.
                    TimelineView(.animation) { ctx in
                        let seg = max(40, w * 0.18)
                        let t = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                        Capsule().fill(color).frame(width: seg)
                            .offset(x: -seg + (w + seg) * t)
                    }
                } else {
                    Capsule().fill(color.opacity(0.6)).frame(width: max(40, w * 0.18))
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 6)
    }
}
