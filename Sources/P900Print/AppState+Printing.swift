import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Sending prints: the checks before printing, single images and PDFs, cancelling jobs.
extension AppState {
    // MARK: Printing

    /// Sends the print the person was just warned about, without asking the printer again.
    func printAnyway() {
        printWarning = nil
        startPrint(dryRun: false, skipChecks: true)
    }

    /// Prints, and stops the resolution and crop check from now on (Settings > Printer or the View menu turns it back on).
    func printAndStopSizeCheck() {
        checkPrintSize = false
        logLine("Resolution and crop warning turned off. Turn it back on in Settings > Printer, or the View menu.")
        printAnyway()
    }

    /// Prints, and stops comparing the printer's paper setting from now on (Settings > Printer or the View menu turns it back on).
    func printAndStopPaperCheck() {
        checkPaperSize = false
        logLine("Paper setting warning turned off. Turn it back on in Settings > Printer, or the View menu.")
        printAnyway()
    }

    func startPrint(dryRun: Bool, skipChecks: Bool = false) {
        if isPDF { startPDFPrint(dryRun: dryRun, skipChecks: skipChecks); return }
        guard !isBusy, let url = imageURL, let paper = selectedPaper, let lay = layout else { return }
        if !dryRun && !skipChecks && checkPrintSize, let warning = sizeWarning {
            logLine("Not sent yet. " + warning)
            printWarningIsPaper = false
            printWarningIsSize = true
            printWarning = warning
            return
        }
        if !dryRun {
            guard let found = Spooler.resolveQueue(queue) else {
                logLine("No \(Printer.model) print queue found. Add the printer in System Settings > Printers & Scanners using the Epson driver, then try again.")
                return
            }
            if let problem = feedProblem {
                logLine(problem)
                return
            }
            if found != queue {
                logLine("Print queue \"\(queue)\" was not found, using \"\(found)\" instead.")
                queue = found
            }
        }
        let job = PrintJob(imageURL: url, pixels: pixelSize, layout: lay, sheet: selectedSheet,
                           paper: paper, intent: intent, blackPoint: blackPoint,
                           tagWithPaperProfile: tagWithPaperProfile, queue: queue, copies: copies,
                           driver: driverSettings, tone: tone)
        let settingsSnapshot = currentSettings()
        let allowedUntil = allowQueueUntil
        let q = queue
        let sheetSnapshot = selectedSheet
        let cmSnapshot = useCM
        let paperSnapshot = checkPaperSize
        let previewSnapshot = preview
        let modeSnapshot = mode.rawValue
        isBusy = true
        if !dryRun { sendState = .sending }
        logLine(dryRun ? "Rendering PDF…" : "Preparing print…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if !dryRun {
                switch Spooler.preflight(queue: q) {
                case .ok:
                    break
                case .offline(let msg):
                    DispatchQueue.main.async { self?.isBusy = false; self?.sendState = .idle; self?.logLine(msg) }
                    return
                case .queued(let n):
                    if Date() >= allowedUntil {
                        DispatchQueue.main.async {
                            self?.isBusy = false
                            self?.sendState = .idle
                            self?.allowQueueUntil = Date().addingTimeInterval(20)
                            self?.logLine("\(n) job\(n == 1 ? " is" : "s are") already in the print queue, so nothing new was sent. Press Print again within 20 seconds to send this one anyway, or use Cancel all jobs.")
                        }
                        return
                    }
                }
            }
            if !dryRun && !skipChecks {
                let found = PrinterCheck.warnings(queue: q, sheet: sheetSnapshot, useCM: cmSnapshot,
                                                  checkPaper: paperSnapshot)
                if !found.all.isEmpty {
                    DispatchQueue.main.async {
                        self?.isBusy = false
                        self?.sendState = .idle
                        self?.logLine("Not sent yet. " + found.all.joined(separator: " "))
                        self?.printWarningIsPaper = found.paper != nil
                        self?.printWarningIsSize = false
                        self?.printWarning = found.all.joined(separator: "\n\n")
                    }
                    return
                }
                if let note = found.note { DispatchQueue.main.async { self?.logLine(note) } }
            }
            do {
                let result = try job.run(dryRun: dryRun)
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.isBusy = false
                    self.logLine(result)
                    if !dryRun {
                        self.markSent()
                        PrintStats.shared.record(job: job, resultText: result,
                                                 coverage: Coverage.estimate(previewSnapshot),
                                                 mode: modeSnapshot,
                                                 thumbnail: previewSnapshot,
                                                 settings: settingsSnapshot)
                        PrintStats.shared.refreshAfterPrint(queue: self.queue)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isBusy = false
                    self?.sendState = .idle
                    self?.logLine("Error: \(error.localizedDescription)")
                }
            }
        }
    }

    private func startPDFPrint(dryRun: Bool, skipChecks: Bool) {
        guard !isBusy, let url = imageURL, let paper = selectedPaper else { return }
        let pages = selectedPages
        guard !pages.isEmpty else { logLine("No pages selected."); return }
        if !dryRun {
            guard let found = Spooler.resolveQueue(queue) else {
                logLine("No \(Printer.model) print queue found. Add the printer in System Settings > Printers & Scanners using the Epson driver, then try again.")
                return
            }
            if let problem = feedProblem {
                logLine(problem)
                return
            }
            if found != queue {
                logLine("Print queue \"\(queue)\" was not found, using \"\(found)\" instead.")
                queue = found
            }
        }
        let settings = LayoutSettings(mode: mode, orientation: orientation, border: border,
                                       customScale: customScale, hAlign: hAlign, vAlign: vAlign,
                                       half: halfPosition, cropMarks: cropMarks, halfSize: halfSize,
                                       bottomMargin: driverSettings.bottomMargin, crop: crop,
                                       customFrame: customFrame)
        let job = PDFPrintJob(url: url, pages: pages, settings: settings, sheet: selectedSheet,
                              paper: paper, intent: intent, blackPoint: blackPoint,
                              tagWithPaperProfile: tagWithPaperProfile, queue: queue, copies: copies,
                              driver: driverSettings, tone: tone)
        let settingsSnapshot = currentSettings()
        let previewSnapshot = preview
        let modeSnapshot = mode.rawValue
        let q = queue
        let sheetSnapshot = selectedSheet
        let cmSnapshot = useCM
        let paperSnapshot = checkPaperSize
        pdfStop.set(false)
        isBusy = true
        if !dryRun { sendState = .sending }
        logLine(dryRun ? "Rendering PDF preview…" : "Preparing PDF print (\(pages.count) page\(pages.count == 1 ? "" : "s"))…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if !dryRun {
                switch Spooler.preflight(queue: q) {
                case .ok: break
                case .offline(let msg):
                    DispatchQueue.main.async { self?.isBusy = false; self?.sendState = .idle; self?.logLine(msg) }
                    return
                case .queued(let n):
                    if Date() >= (self?.allowQueueUntil ?? .distantPast) {
                        DispatchQueue.main.async {
                            self?.isBusy = false
                            self?.sendState = .idle
                            self?.allowQueueUntil = Date().addingTimeInterval(20)
                            self?.logLine("\(n) job\(n == 1 ? " is" : "s are") already in the print queue, so nothing new was sent. Press Print again within 20 seconds to send anyway, or use Cancel all jobs.")
                        }
                        return
                    }
                }
            }
            if !dryRun && !skipChecks {
                let found = PrinterCheck.warnings(queue: q, sheet: sheetSnapshot, useCM: cmSnapshot,
                                                  checkPaper: paperSnapshot)
                if !found.all.isEmpty {
                    DispatchQueue.main.async {
                        self?.isBusy = false
                        self?.sendState = .idle
                        self?.logLine("Not sent yet. " + found.all.joined(separator: " "))
                        self?.printWarningIsPaper = found.paper != nil
                        self?.printWarning = found.all.joined(separator: "\n\n")
                    }
                    return
                }
                if let note = found.note { DispatchQueue.main.async { self?.logLine(note) } }
            }
            do {
                let stop = self?.pdfStop ?? StopFlag()
                let out = try job.run(dryRun: dryRun,
                                      progress: { msg in DispatchQueue.main.async { self?.pdfProgress = msg } },
                                      shouldStop: { stop.isSet })
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.isBusy = false
                    self.pdfProgress = nil
                    self.logLine(out.text)
                    if !dryRun {
                        self.markSent()
                        PrintStats.shared.recordPDF(url: url, paper: paper, sheet: self.selectedSheet,
                                                    layout: out.firstLayout, pagesSent: out.pagesSent,
                                                    jobIDs: out.jobIDs,
                                                    coverage: Coverage.estimate(previewSnapshot),
                                                    mode: modeSnapshot, thumbnail: previewSnapshot,
                                                    settings: settingsSnapshot)
                        PrintStats.shared.refreshAfterPrint(queue: self.queue)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isBusy = false
                    self?.sendState = .idle
                    self?.pdfProgress = nil
                    self?.logLine("Error: \(error.localizedDescription)")
                }
            }
        }
    }

    func stopPDFPrint() {
        pdfStop.set(true)
        logLine("Stopping after the current page…")
    }

    /// Shows "Sent to printer" on the Print button for a moment, then goes back to normal.
    private func markSent() {
        sendState = .sent
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.sendState == .sent { self?.sendState = .idle }
        }
    }

    /// Cancels every job waiting in or running through the printer's queue, and drops those jobs
    /// from the print history, since they never finished printing.
    /// Cancelling a job that is already being sent to the printer is the likeliest way to knock the
    /// printer offline, so that case asks for a second press first.
    func cancelAllJobs() {
        let q = queue
        let allowedUntil = allowCancelUntil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if CUPS.printer(q)?.isPrinting == true && Date() >= allowedUntil {
                DispatchQueue.main.async {
                    self?.isBusy = false
                    self?.allowCancelUntil = Date().addingTimeInterval(20)
                    self?.logLine("A job is being sent to the printer right now. Cancelling it from the Mac can knock the printer offline. It is safer to stop it with the printer's own cancel button. Press Cancel all jobs again within 20 seconds to cancel from the Mac anyway.")
                }
                return
            }
            // Job IDs look like "EPSON_SC_P900_Series-12", the same form the history stores.
            let queued = CUPS.jobs(q).map(\.fullID)
            CUPS.cancelAll(q)
            Thread.sleep(forTimeInterval: 4)
            let wentOffline = CUPS.printer(q)?.isOffline ?? false
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isBusy = false
                let stats = PrintStats.shared
                let doomed = stats.records.filter { !$0.jobID.isEmpty && queued.contains($0.jobID) }
                for r in doomed { stats.deleteRecord(r.id) }
                if queued.isEmpty {
                    self.logLine("Print queue was already empty.")
                } else {
                    let n = queued.count
                    self.logLine("Cancelled \(n) print job\(n == 1 ? "" : "s") and removed \(doomed.count) from history.")
                }
                if wentOffline {
                    self.logLine("The printer now shows as offline. Switch it off and on again, wait a minute, then print.")
                }
            }
        }
    }

    func logLine(_ s: String) {
        var lines = logText.isEmpty ? [] : logText.components(separatedBy: "\n")
        lines.append(contentsOf: s.components(separatedBy: "\n"))
        if lines.count > 40 { lines = Array(lines.suffix(40)) }
        logText = lines.joined(separator: "\n")

        let stamp = Self.logTimeFormat.string(from: Date())
        for part in s.components(separatedBy: "\n") where !part.isEmpty {
            activity.append("\(stamp)  \(part)")
        }
        if activity.count > 500 { activity = Array(activity.suffix(500)) }
    }

    private static let logTimeFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}
