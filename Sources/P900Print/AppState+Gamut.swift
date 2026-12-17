import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Checking the photo against the paper: the gamut warning, intent suggestion and soft proof.
extension AppState {
    // MARK: Gamut check

    /// Waits for the controls to settle, then re-checks the photo against the paper.
    func scheduleGamutRefresh() {
        gamutWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.runGamutRefresh() }
        gamutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func runGamutRefresh() {
        gamutGen += 1
        let gen = gamutGen
        // Black and white: the driver converts the photo, so there is no paper gamut to check here.
        guard !blackAndWhite, let img = displayPreview, let paper = selectedPaper else {
            gamutReport = nil
            gamutMask = nil
            gamutOverlayFraction = nil
            softProofImage = nil
            return
        }
        let url = paper.url
        let name = paper.name
        let chosen = intent
        let bpc = blackPoint
        let wantMask = showGamut
        let wantProof = softProof
        let sim = simulatePaper
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var report: GamutReport?
            var mask: NSImage?
            var fraction: Double?
            var failure: String?
            var proof: NSImage?
            do {
                if wantProof {
                    proof = try SoftProof.render(image: img, paperURL: url, intent: chosen,
                                                 blackPoint: bpc, simulatePaper: sim, maxSide: 1600)
                }
                let r = try GamutCheck.scan(image: img, paperURL: url, intent: .relative,
                                            blackPoint: bpc, wantMask: false, maxSide: 900)
                report = GamutReport(paperName: name, stats: r.stats)
                if wantMask {
                    let m = try GamutCheck.scan(image: img, paperURL: url, intent: chosen,
                                                blackPoint: bpc, wantMask: true, maxSide: 1400)
                    mask = m.mask
                    fraction = Double(m.stats.outCount) / max(Double(m.stats.total), 1)
                }
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async {
                guard let self = self, gen == self.gamutGen else { return }
                self.gamutReport = report
                self.gamutMask = mask
                self.gamutOverlayFraction = fraction
                self.softProofImage = proof
                if let f = failure, wantMask || wantProof { self.logLine("Color preview: \(f)") }
            }
        }
    }

    /// Finds the gentlest Saturation setting that brings the photo (almost) inside what the paper can print,
    /// then sets the slider to it. Keeps your Brightness and Contrast as they are.
    func fitColorsToPaper() {
        guard let base = preview, let paper = selectedPaper, !fitting else { return }
        let url = paper.url
        let bpc = blackPoint
        let t0 = tone
        fitting = true
        fitNote = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            func fraction(_ sat: Double) -> Double? {
                var t = t0
                t.saturation = sat
                let img = Tone.adjusted(base, t)
                guard let r = try? GamutCheck.scan(image: img, paperURL: url, intent: .relative,
                                                   blackPoint: bpc, wantMask: false, maxSide: 500) else { return nil }
                return Double(r.stats.outCount) / max(Double(r.stats.total), 1)
            }
            let target = 0.05          // fine with up to 5% still outside
            let floorSat = -35.0       // never desaturate more than this
            var note: String
            var result = t0.saturation
            if let start = fraction(t0.saturation) {
                func pct(_ f: Double) -> String { f < 0.1 ? String(format: "%.1f%%", f * 100) : String(format: "%.0f%%", f * 100) }
                if start <= target {
                    note = "Already fits: only \(pct(start)) is outside what this paper can print."
                } else if let atFloor = fraction(floorSat), atFloor > target {
                    result = floorSat
                    note = "Saturation \(Int(floorSat)) only gets this down from \(pct(start)) to \(pct(atFloor)), so I stopped there to keep the color alive. This photo is just more colorful than this paper. Easing the greens or yellows in Photoshop will do better than a global change."
                } else {
                    var lo = floorSat            // known to fit
                    var hi = t0.saturation       // known not to fit
                    for _ in 0..<6 {
                        let mid = (lo + hi) / 2
                        if let f = fraction(mid), f <= target { lo = mid } else { hi = mid }
                    }
                    result = lo.rounded(.down)
                    let after = fraction(result) ?? target
                    note = "Saturation set to \(Int(result)): outside the paper's range went from \(pct(start)) to \(pct(after)). Check the soft proof and add a little contrast if it feels flat."
                }
            } else {
                note = "Could not check this photo against the paper."
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.fitting = false
                guard self.preview === base else { return }   // you moved on to another photo
                if result != self.saturation { self.saturation = result }
                self.fitNote = note
            }
        }
    }

    /// The suggestion shown under the intent picker, if the photo calls for one.
    var gamutTip: GamutAdvice.Tip? {
        guard let r = gamutReport else { return nil }
        return GamutAdvice.tip(report: r, current: intent)
    }

    /// The line under the page preview that says the picture is a soft proof.
    var proofLegend: String? {
        guard !blackAndWhite else {
            return imageURL == nil ? nil : "Black and white preview. \(bwToning.label) toning is shown roughly; the driver makes the real print."
        }
        guard softProof, imageURL != nil else { return nil }
        guard softProofImage != nil else { return "Rendering soft proof…" }
        let paper = selectedPaper?.name ?? "this paper"
        var t = "Soft proof: \(paper), \(intent.label)"
        if blackPoint { t += ", black point compensation" }
        if simulatePaper { t += ", paper white and black simulated" }
        return t
    }

    /// The line under the page preview that explains the overlay colors.
    var gamutLegend: String? {
        guard showGamut, !blackAndWhite, imageURL != nil else { return nil }
        let paper = selectedPaper?.name ?? "this paper"
        guard let f = gamutOverlayFraction, gamutMask != nil else { return "Checking gamut…" }
        if f <= 0 { return "Nothing in this photo falls outside what \(paper) can print (\(intent.label))." }
        let pct = f * 100
        let pctText = pct < 10 ? String(format: "%.1f%%", pct) : String(format: "%.0f%%", pct)
        return "Highlighted: outside what \(paper) can print with \(intent.label), \(pctText) of this photo."
    }
}
