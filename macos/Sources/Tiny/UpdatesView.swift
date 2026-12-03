import AppKit
import SwiftUI

/// What an update run is doing or has just done. While it is `finished` the host keeps the run's apps in `updates`, so the
/// rows can show Updated until Done.
enum UpdatesActivity: Equatable {
    /// `queue` holds the cask tokens the run covers, in the order the core runs them, one at a time. `current` is the token the
    /// last progress named (`CaskState.currentToken`): only its row shows the stage, the rows after it wait, and the rows before
    /// it show only that Homebrew moved on. Before the first progress (`nil`) the run is on the first token.
    case working(queue: [String], stage: CaskStage, current: String? = nil)
    case finished(CaskRunReport)
}

/// The Updates tab: the apps Homebrew installed that have a newer version (A5 to A7).
/// Update… and Update All… only ask to review; nothing runs here. They are small secondary buttons: Apps has no screen-wide
/// forward button.
struct UpdatesView: View {
    let updates: [CaskUpdate]
    var activity: UpdatesActivity?
    /// Another action is running anywhere (the shared ActionState), or another feature's scan holds every write up.
    var busy = false
    /// The scan that holds Update up, for the buttons' tooltips.
    var waitReason: String?
    var icon: (@MainActor (String) -> NSImage?)?
    /// Stops the run after the app Homebrew is on (status-display SR5); nil hides Stop.
    var stop: (() -> Void)?
    /// Stop was pressed and the run is finishing the app it is on.
    var stopping = false
    let update: (CaskUpdate) -> Void
    let updateAll: () -> Void
    let dismiss: () -> Void

    private var isWorking: Bool {
        if case .working? = activity { true } else { false }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ResourceLayout.gap) {
            tile
            if !updates.isEmpty {
                CaskList {
                    Color.clear.frame(width: CaskColumns.icon, height: 1)
                    Text(CaskCopy.columnApp).frame(maxWidth: .infinity, alignment: .leading)
                    Text(CaskCopy.columnVersion).frame(width: CaskColumns.versions, alignment: .leading)
                    Color.clear.frame(width: CaskColumns.action, height: 1)
                } rows: {
                    ForEach(updates) { item in
                        UpdateRow(update: item, status: status(of: item), waits: busy || isWorking, waitReason: waitReason, icon: icon) { update(item) }
                    }
                }
            }
            Text(CaskCopy.updatesFootnote).font(Theme.caption).foregroundStyle(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func status(of item: CaskUpdate) -> CaskRowStatus {
        switch activity {
        case .working(let queue, let stage, let current)?: CaskRunRows.status(of: item.id, queue: queue, current: current, stage: stage)
        case .finished(let report)?: CaskRunRows.status(of: item.id, report: report)
        case nil: .idle
        }
    }

    private func names(_ tokens: [String]) -> [String] { tokens.compactMap { token in updates.first { $0.id == token }?.name } }

    // MARK: Tile

    @ViewBuilder private var tile: some View {
        switch activity {
        case .working(let queue, let stage, let current)?:
            workingTile(queue: queue, stage: stage, current: current)
        case .finished(let report)?:
            finishedTile(report)
        case nil:
            availableTile
        }
    }

    /// The figure is what Homebrew is doing and the unit the app it is on; the rows say which apps wait and which Homebrew passed.
    @ViewBuilder private func workingTile(queue: [String], stage: CaskStage, current: String?) -> some View {
        let reached = CaskRunRows.reached(in: queue, current: current)
        let name = reached.flatMap { names([queue[$0]]).first } ?? ""
        let word = CaskCopy.stageWord(stage, .update)
        let caption = stopping ? CaskStateCopy.stopping(name, stage: stage) : CaskCopy.updatesProgress(position: (reached ?? 0) + 1, of: queue.count)
        CaskTile(caption: caption, number: word, unit: name,
                 label: "\(word) \(name). \(CaskCopy.homebrewWorking)", announcement: "\(CaskCopy.stageLine(stage, .update)) \(name)") {
            if let stop { Button(CaskCopy.stop, action: stop).buttonStyle(PillButtonStyle(tone: .secondary)).disabled(stopping) }
        } trailing: {
            // A batch is a write with a count: the bar (status-display SR3); one app has no count to fill.
            if queue.count > 1 {
                ProgressView(value: Double(reached ?? 0), total: Double(queue.count)).progressViewStyle(.linear)
                    .frame(width: CaskColumns.versions).accessibilityLabel(caption)
            } else {
                CaskSpinner()
            }
        } note: {
            CaskTileNote(text: CaskCopy.actionsWait)
        }
    }

    @ViewBuilder private var availableTile: some View {
        let running = CaskCopy.runningNote(updates.filter(\.isRunning).map(\.name))
        CaskTile(caption: CaskCopy.updatesCaption, number: "\(updates.count)", unit: CaskCopy.updatesAvailable,
                 label: CaskCopy.updatesAvailableSpoken(updates.count)) {
            Pill(text: CaskCopy.homebrewPill)
        } trailing: {
            // One update has its own button; Update All… would only repeat it.
            if updates.count > 1 {
                Button(CaskCopy.updateAll, action: updateAll).buttonStyle(PillButtonStyle(tone: .secondary)).disabled(busy)
                    .help(waitReason ?? "Review every update before anything is replaced")
            }
        } note: {
            if let running { CaskTileNote(text: running) }
        }
    }

    @ViewBuilder private func finishedTile(_ report: CaskRunReport) -> some View {
        // A failure shows on its own row with the core's problem and recovery; the tile only counts them.
        let failed = Set(report.failed.map(\.token)), skipped = Set(report.skipped)
        let failures = updates.filter { failed.contains($0.id) }
        let left = updates.filter { !report.done.contains($0.id) && !failed.contains($0.id) }
        let old = CaskCopy.stillOld(left, skipped: skipped)
        CaskTile(caption: CaskCopy.updatesCaption, number: "\(report.done.count)",
                 unit: CaskCopy.appsUpdatedUnit(report.done.count),
                 severity: failures.isEmpty ? .normal : .warning,
                 label: [CaskCopy.updatedSpoken(report.done.count), old].compactMap { $0 }.joined(separator: ". "),
                 announcement: CaskCopy.updatedSpoken(report.done.count)) {
            if !failures.isEmpty { StatusPill(CaskCopy.failureCount(failures.count), symbol: Severity.warning.symbol, tone: Theme.warning) }
            Button(CaskCopy.done, action: dismiss).buttonStyle(PillButtonStyle(tone: .secondary))
        } trailing: {
            EmptyView()
        } note: {
            if let old { CaskTileNote(text: old) }
        }
    }
}

/// One update: icon, name with its Running pill, `from → to`, and what it can do. While a run goes on only the current row spins,
/// the rows after it wait and the rows before it only say Homebrew moved on; a finished app shows the version it is on, and a
/// failed one shows the core's problem and recovery under its name.
private struct UpdateRow: View {
    let update: CaskUpdate
    let status: CaskRowStatus
    /// An action is running, here or elsewhere: the button stays but dims.
    let waits: Bool
    var waitReason: String?
    var icon: (@MainActor (String) -> NSImage?)?
    let review: () -> Void

    private var isWorking: Bool {
        if case .working = status { true } else { false }
    }

    private var failure: CaskRunReport.Failure? {
        if case .failed(let failure) = status { failure } else { nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: CaskColumns.gap) {
                CaskIconView(token: update.id, name: update.name, icon: icon)
                HStack(spacing: CaskColumns.gap) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: Theme.Space.s2) {
                            Text(update.name).font(.scaled(.body, weight: .medium)).lineLimit(1).truncationMode(.middle)
                            if update.isRunning { RunningPill() }
                        }
                        Text(update.id).font(.scaled(.caption)).foregroundStyle(Theme.textMuted).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    versionLines.frame(width: CaskColumns.versions, alignment: .leading)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
                action.frame(width: CaskColumns.action, alignment: .trailing)
            }
            if let failure {
                CaskFailures(failures: [(name: update.name, failure: failure)], named: false)
                    .padding(.leading, CaskColumns.icon + CaskColumns.gap)
            }
        }
        .caskRow(active: isWorking)
        .accessibilityElement(children: .contain)
    }

    /// Both versions in full, the installed one above the new one: a long version wraps instead of ending in an ellipsis.
    private var versionLines: some View {
        VStack(alignment: .leading, spacing: 1) {
            if status == .updated {
                Text(update.to).foregroundStyle(Theme.textSecondary)
            } else {
                Text(update.from).foregroundStyle(Theme.textSecondary)
                Text("→ \(update.to)").foregroundStyle(Theme.text)
            }
        }
        .font(.scaled(.caption, design: .monospaced)).fixedSize(horizontal: false, vertical: true)
    }

    private var spoken: String {
        let version = status == .updated ? ", now on \(update.to)" : ", \(CaskCopy.versionsSpoken(update))"
        return update.name + (update.isRunning ? ", \(CaskCopy.running)" : "") + version + progress
    }

    /// What the row says beside its version, for VoiceOver: the same words the sighted row shows.
    private var progress: String {
        switch status {
        case .idle, .updated: ""
        case .waiting: ", \(CaskCopy.waiting)"
        case .working(let stage): ", \(CaskCopy.stageLine(stage, .update))"
        case .passed: ", \(CaskCopy.finished)"
        case .failed(let failure): ", \(CaskCopy.failedPill). \(failure.problem) \(failure.recovery)"
        }
    }

    @ViewBuilder private var action: some View {
        switch status {
        case .idle:
            Button(CaskCopy.update, action: review).buttonStyle(PillButtonStyle(tone: .secondary)).disabled(waits)
                .help(waitReason ?? CaskCopy.updateHelp(update)).accessibilityLabel("Update \(update.name)")
        case .waiting:
            RowStatusText(CaskCopy.waiting)
        case .working(let stage):
            CaskBusyLabel(text: CaskCopy.stageLine(stage, .update))
        case .passed:
            RowStatusText(CaskCopy.finished)
        case .updated:
            StatusPill(CaskCopy.updated, symbol: "checkmark.circle.fill", tone: nil)
        case .failed:
            // The failed row's recovery ("update it again") is one press away: the same review its `Update…` opens.
            VStack(alignment: .trailing, spacing: Theme.Space.s1) {
                StatusPill(CaskCopy.failedPill, symbol: Severity.warning.symbol, tone: Theme.warning)
                Button(CaskCopy.tryAgain, action: review).buttonStyle(PillButtonStyle(tone: .secondary)).disabled(waits)
                    .help(waitReason ?? CaskCopy.updateHelp(update)).accessibilityLabel("Try updating \(update.name) again")
            }
        }
    }
}

/// A run's word for a row that is neither spinning nor settled. The row's own label already speaks it.
private struct RowStatusText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).lineLimit(1).accessibilityHidden(true)
    }
}
