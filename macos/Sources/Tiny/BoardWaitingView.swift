import SwiftUI

// What a board sheet draws while a job elsewhere holds it up (spec 2026-12-24-waiting-states): the shared blocks of `BoardToolSheet.swift`
// read `BoardHold` from the environment, so a sheet's host hands it over once.
//
// Public API
//   View.boardHold(_:)          the hold of the sheet under it
//   BoardWaitingBody(hold:)     the body of a sheet with no list: the job, its card, the way to it, `Scan When Done`
//   BoardHeldLine(job:)         a footer's words: a spinner and the job with its count
//   BoardHeldButton(hold:)      `Show Updates`, or a scan's Stop, beside a footer's held button
//   BoardHeldScanButton(hold:)  `Scan When Done`, or `Cancel Scan` once queued
//   BoardScanAgainButton(...)   a header's Scan Again (⌘R), which queues while its scan is held

/// A plain key, not `@Entry`: the command-line toolchain has no SwiftUI macro plugin.
private struct BoardHoldKey: EnvironmentKey {
    static let defaultValue: BoardHold? = nil
}

extension EnvironmentValues {
    var boardHold: BoardHold? {
        get { self[BoardHoldKey.self] }
        set { self[BoardHoldKey.self] = newValue }
    }
}

extension View {
    func boardHold(_ hold: BoardHold?) -> some View { environment(\.boardHold, hold) }
}

/// The waiting body: what runs, one reason, and its card; once the scan is queued, that it is next, over the same card, so nothing jumps.
struct BoardWaitingBody: View {
    let hold: BoardHold

    var body: some View {
        VStack(spacing: Theme.Space.s3) {
            Text(hold.title).font(.scaled(.heading, .title)).foregroundStyle(Theme.Look.Board.value).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(hold.text).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let job = hold.job { card(job) }
            // The first scan's question comes before it queues: the two buttons under it answer these words.
            if hold.ask != nil, !hold.queued {
                VStack(spacing: Theme.Space.s1) {
                    Text(PermissionKind.fullDiskAccess.title).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value)
                    Text(PermissionCopy.sheetScanAsk).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, Theme.Space.s2)
            }
            HStack(spacing: Theme.Space.s2) {
                if let show = hold.show, let title = hold.job?.showTitle { BoardSheetButton(title: title, action: show) }
                if let ask = hold.ask, !hold.queued {
                    BoardSheetButton(title: PermissionCopy.scanWithoutIt, action: ask.scanWithout).help(PermissionCopy.scanWithoutItHint)
                    BoardActionButton(title: PermissionCopy.allowFullDisk, action: ask.allow)
                } else {
                    BoardHeldScanButton(hold: hold)
                }
            }
            .padding(.top, Theme.Space.s1)
        }
        .frame(maxWidth: LookMessageCard<EmptyView>.textWidth)
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Space.s6)
    }

    /// The step with its spinner, its count, and a bar where the code knows a total. A job with neither shows its title alone, above.
    @ViewBuilder private func card(_ job: RunningJob) -> some View {
        if job.step != nil || hold.queued {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                HStack(spacing: Theme.Space.s2) {
                    ProgressView().progressViewStyle(.circular).controlSize(.small)
                    // The app's name is Homebrew's.
                    Text(job.step ?? job.title).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).mayCutOff()
                    Spacer(minLength: Theme.Space.s3)
                    if let count = job.count {
                        Text(count).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1).fixedSize()
                    }
                }
                if let level = job.level { BoardBar(share: level) }
            }
            .padding(.horizontal, BoardLayout.sheetRowInset)
            .padding(.vertical, Theme.Space.s3)
            .frame(width: BoardLayout.sheetScanBar)
            .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([job.step ?? job.title, job.count].compactMap { $0 }.joined(separator: ", "))
        }
    }
}

/// A footer's words while a job holds its button: `Updating Slack · 3 of 11`.
struct BoardHeldLine: View {
    let job: RunningJob

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            ProgressView().progressViewStyle(.circular).controlSize(.small).accessibilityHidden(true)
            Text(job.line).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).numerals().fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The way to the job beside the held button: its sheet, or for a scan, which only reads, its Stop in place. Nothing for a job with neither.
struct BoardHeldButton: View {
    let hold: BoardHold

    var body: some View {
        if let show = hold.show, let title = hold.job?.showTitle {
            BoardSheetButton(title: title, action: show)
        } else if let stop = hold.stop, let title = hold.job?.stopTitle {
            BoardSheetButton(title: title, action: stop).help("Stop the scan. Nothing is lost")
        }
    }
}

/// `Scan When Done`, then `Cancel Scan`; nothing for a scan that starts with no press.
struct BoardHeldScanButton: View {
    let hold: BoardHold

    var body: some View {
        if hold.queued {
            if let cancel = hold.cancel { BoardSheetButton(title: WaitingCopy.cancel, action: cancel) }
        } else if let queue = hold.queue {
            BoardActionButton(title: WaitingCopy.queue, action: queue)
        }
    }
}

/// A header's Scan Again. While the scan is held a press queues it and the button cancels that.
struct BoardScanAgainButton: View {
    let title: String
    /// Why it cannot act now, for a reason that is not a job elsewhere; nil when it can.
    var held: String?
    var help = ""
    var shortcut = true
    /// It is the sheet's one next step (a kept list), so it takes the blue.
    var leads = false
    let scan: () -> Void
    @Environment(\.boardHold) private var hold

    private var key: KeyboardShortcut? { shortcut ? KeyboardShortcut("r", modifiers: .command) : nil }

    var body: some View {
        if let hold, hold.queued {
            if let cancel = hold.cancel { BoardSheetButton(title: WaitingCopy.cancel, action: cancel) }
        } else if let queue = hold?.queuesAgain {
            button(queue).keyboardShortcut(key).help("Starts when what runs now is done")
        } else {
            button(scan).keyboardShortcut(key).disabled(held != nil).help(held ?? help)
        }
    }

    @ViewBuilder private func button(_ action: @escaping () -> Void) -> some View {
        if leads { BoardActionButton(title: title, action: action) } else { BoardSheetButton(title: title, action: action) }
    }
}
