import SwiftUI

/// The lines that can stand over a Headroom screen: a run in progress, a failed scan or preview, a Finder that
/// could not show a path, and why macOS may ask about Finder before a clean (the old review sheet's consent note).
struct CleanCardsStatusBars: View {
    let clean: CleanState
    let revealNote: String?
    let scanAgain: () -> Void
    let stop: () -> Void

    var body: some View {
        let shown = status
        if shown || clean.previewUsesFinder {
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                if clean.phase == .executing { running }
                if let error = clean.error, clean.phase != .executing {
                    // A scan the person stopped says so plainly: it is not a problem to warn about.
                    CleanNoticeBar(tone: clean.stoppedScanSaid ? .info : .warning, text: error.message,
                                   button: error.needsRescan ? ("Scan again", scanAgain) : nil)
                }
                if let revealNote { CleanNoticeBar(tone: .info, text: revealNote) }
                if clean.previewUsesFinder, clean.phase == .ready, !clean.previewSelection.isEmpty {
                    FinderConsentNote(removesForGood: clean.removesForGood, emptiesTrash: clean.previewEmptiesTrash)
                        .padding(.horizontal, Theme.Space.s1)
                }
            }
        }
    }

    private var status: Bool { clean.phase == .executing || clean.error != nil || revealNote != nil }

    /// The run's own progress line, with Stop unless macOS is asking for a password (Stop cannot reach that dialog).
    private var running: some View {
        let progress = clean.progress
        let line = progress.map { update in update.total.map { "\(update.completed) of \($0) · \(update.message)" } ?? update.message }
        let text = clean.waitingForAuthentication ? "Waiting for authentication… macOS asks once. Cancel there and nothing changes."
            : (clean.reportFrees ? "Cleaning…" : "Moving items to the Trash…") + (line.map { " " + $0 } ?? "")
        return CleanNoticeBar(tone: .info, text: text, button: clean.waitingForAuthentication ? nil : ("Stop", stop))
    }
}

/// A line over the content that changes what to do or says what happened: the last Clean's result, a run in progress,
/// a failed scan, a Finder that could not show a path. At most one button, on the right.
struct CleanNoticeBar: View {
    enum Tone { case warning, result, info }

    let tone: Tone
    let text: String
    var button: (title: String, action: () -> Void)?

    private var symbol: String {
        switch tone {
        case .warning: "exclamationmark.triangle"
        case .result: "checkmark.circle"
        case .info: "info.circle"
        }
    }

    private var tint: Color {
        switch tone {
        case .warning: Theme.warning.text
        case .result: Theme.data
        case .info: Theme.textSecondary
        }
    }

    private var fill: Color { tone == .warning ? Theme.warning.fill : Theme.Soft.sunk }

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: symbol).font(.icon(.medium)).foregroundStyle(tint).accessibilityHidden(true)
            Text(text).font(.scaled(.body)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s2)
            if let button { Button(button.title, action: button.action).buttonStyle(PillButtonStyle(tone: .secondary)) }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(fill, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(text)
        // A result or a failure is spoken once; the running line changes every tick, so it stays quiet.
        .task(id: text) { if tone != .info { AccessibilityNotification.Announcement(text).post() } }
    }
}
