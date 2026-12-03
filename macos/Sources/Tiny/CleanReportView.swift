import SwiftUI
import TinyEngine

/// Per-item result of one Clean run (variant B): the hero leads with what was freed, or with what moved to the Trash when
/// nothing was removed for good, and folds every outcome in under it; then what went to the Trash with Empty Trash and what the
/// run left by cause (CV3: FG3, RM2), then why the run stopped, then one tab per outcome.
/// Freed and moved stay apart: moved bytes are not freed space.
struct CleanReportView: View {
    let report: FfiRemovalReport
    /// The confirmed preview removed something for good (`CleanState.reportFrees`).
    let frees: Bool
    /// Candidate ID → runtime name, for rows whose path is a placeholder.
    var names: [String: String] = [:]
    /// Candidate IDs deleted as administrator (`CleanState.adminItems`): a busy skip names Xcode or a simulator.
    var adminItems: Set<String> = []
    /// Candidate IDs of the Trash row, whose failure is about emptying.
    var trashRows: Set<String> = []
    /// Scan Again, the forward action after a run; it takes the place Clean… had.
    let scanAgain: () -> Void
    var scanDisabled = false
    /// Fixture scenes only: the tab to show first. The app opens on Failed, else the first outcome with items.
    var firstTab: CleanOutcome?
    /// FG3's Empty Trash; nil hides it.
    var emptyTrash: (() -> Void)?
    /// A cause's action (RM2).
    var perform: (CleanFailureGroup.Action) -> Void = { _ in }
    @State private var tab: CleanOutcome?
    @Environment(\.reviewHome) private var home

    var body: some View {
        let sections = CleanReportSections(report)
        let result = HeroFigures.CleanResult(report, frees: frees)
        VStack(spacing: ResourceLayout.gap) {
            hero(result)
            let failures = CleanFailureGroup.groups(report, trashRows: trashRows)
            if report.bytesMovedToTrash > 0 || !failures.isEmpty {
                CleanRunFindings(trashBytes: report.bytesMovedToTrash, failures: failures, emptyTrash: emptyTrash, perform: perform,
                                 alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Theme.Space.s1)
            }
            if let line = CleanCopy.resultStoppedLine(report) {
                StoppedLine(text: line, guidance: CleanCopy.resultStopped(report) ?? line,
                            automationDenied: report.stopped == .automationDenied && !report.authenticationCancelled)
            }
            list(sections, opening: result.openingTab)
        }
    }

    @ViewBuilder private func hero(_ result: HeroFigures.CleanResult) -> some View {
        if result.authenticationCancelled {
            // Nothing changed: the hero counts the items left as they were, never "0 bytes freed".
            ScreenHero(caption: CleanCopy.authenticationCancelledCaption, symbol: "lock", number: "\(result.itemCount)",
                       unit: result.itemCount == 1 ? "item" : "items", suffix: "unchanged",
                       parts: [(color: CleanOutcome.notAttempted.fill, value: 1)],
                       label: "Authentication cancelled. \(CleanCopy.items(result.itemCount)) unchanged") {
                EmptyView()
            } trailing: { scanAgainButton } legend: { EmptyView() }
        } else {
            doneHero(result)
        }
    }

    private func doneHero(_ result: HeroFigures.CleanResult) -> some View {
        let lead = CleanCopy.byteParts(result.leadBytes)
        // More than one kind of done (freed and moved), or anything not done: the bar alone cannot say which part is which.
        let doneKinds = result.outcomes.filter { $0.outcome.isDone && $0.count > 0 }.count
        return ScreenHero(caption: CleanCopy.doneCaption(result.doneCount, of: result.itemCount),
                          prefix: result.leadIsUpperBound ? "up to" : "", number: lead.number, unit: lead.unit,
                          suffix: result.leadsWithRequested ? CleanCopy.requestedSuffix : CleanCopy.resultSuffix(leadsWithFreed: result.leadsWithFreed),
                          suffixInfo: (title: result.leadsWithRequested ? "Requested" : result.leadsWithFreed ? "Freed" : "Moved to Trash",
                                       text: CleanCopy.resultRecovery(report)),
                          parts: result.outcomes.map { (color: $0.outcome.fill, value: Double($0.bytes)) },
                          label: CleanCopy.resultSummary(report)) {
            if result.notDoneCount > 0 {
                StatusPill(CleanCopy.notCleaned(result.notDoneCount), symbol: Severity.warning.symbol, tone: Theme.warning)
            }
        } trailing: { scanAgainButton } legend: {
            if result.notDoneCount > 0 || doneKinds > 1 {
                OutcomeColumns(outcomes: result.outcomes, freedIsUpperBound: report.bytesFreedIsUpperBound)
            }
        }
    }

    private var scanAgainButton: some View {
        Button("Scan Again", action: scanAgain)
            .buttonStyle(ForwardButtonStyle(symbol: "arrow.clockwise")).fixedSize()
            .keyboardShortcut("r", modifiers: .command).disabled(scanDisabled)
            .help("Scan cleanup categories again")
    }

    private func list(_ sections: CleanReportSections, opening: CleanOutcome?) -> some View {
        let shown = CleanOutcome.allCases.filter { !sections.rows($0).isEmpty }
        let current = (tab ?? firstTab).flatMap { shown.contains($0) ? $0 : nil } ?? opening
        let rows = current.map { sections.rows($0).sorted { $0.shownBytes > $1.shownBytes } } ?? []
        return Tile(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Theme.Space.s5) {
                    ForEach(shown, id: \.self) { outcome in
                        ListTab(title: outcome.title, count: sections.rows(outcome).count, selected: outcome == current) { tab = outcome }
                    }
                }.padding([.top, .horizontal], ResourceLayout.padding)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows, id: \.candidateId) {
                            ReportRow(result: $0, outcome: current ?? .moved, name: names[$0.candidateId], home: home,
                                      authenticationCancelled: report.authenticationCancelled,
                                      needsAdmin: adminItems.contains($0.candidateId), trashRows: trashRows)
                        }
                    }.padding(.horizontal, Theme.Space.s3).padding(.vertical, Theme.Space.s2)
                }
                HStack {
                    Text("Nothing is retried automatically. Tick what is left on the list to try again.")
                    Spacer(minLength: 8)
                    if !rows.isEmpty { Text("Largest first") }
                }
                .font(Theme.caption).foregroundStyle(Theme.textMuted)
                .padding([.bottom, .horizontal], ResourceLayout.padding).padding(.top, 6)
            }
        }
    }
}

/// The outcomes under the result hero's bar: symbol and word, then "count · size". An empty one stays, in muted text
/// (4.5:1, unlike a faded colour), except Requested, which only runtimes reach.
private struct OutcomeColumns: View {
    let outcomes: [HeroFigures.CleanResult.Outcome]
    /// Rust's freed total may count shared blocks: its column says "up to", as the hero does.
    let freedIsUpperBound: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s4) {
            ForEach(outcomes.filter { $0.outcome != .requested || $0.count > 0 }) { part in
                let empty = part.count == 0
                VStack(alignment: .leading, spacing: Theme.Space.s1) {
                    HStack(spacing: 7) {
                        Image(systemName: part.outcome.symbol).foregroundStyle(empty ? Theme.textMuted : part.outcome.fill)
                            .accessibilityHidden(true)
                        Text(part.outcome.title).tracking(0.5).textCase(.uppercase).foregroundStyle(empty ? Theme.textMuted : part.outcome.word)
                    }
                    .font(.scaled(.caption, .title, today: .bold, lookV2: false)).lineLimit(1)
                    Group {
                        if empty { Text("0") }
                        else {
                            Text("\(part.count)") + Text(" · ").foregroundStyle(Theme.textMuted)
                                + Text(bound(part) + CleanCopy.bytes(part.bytes))
                        }
                    }
                    .font(Theme.number(.lead)).foregroundStyle(empty ? Theme.textMuted : Theme.text).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(part.outcome.title): \(CleanCopy.items(part.count))\(part.count == 0 ? "" : ", \(bound(part))\(CleanCopy.bytes(part.bytes))")")
            }
        }
    }
}

extension OutcomeColumns {
    private func bound(_ part: HeroFigures.CleanResult.Outcome) -> String {
        part.outcome == .freed && freedIsUpperBound ? "up to " : ""
    }
}

/// Why a Clean run stopped, on one line, with Finder's recovery step beside it when Automation was denied; the full
/// guidance is its tooltip.
private struct StoppedLine: View {
    let text: String
    let guidance: String
    let automationDenied: Bool

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.s3) {
            Label(text, systemImage: automationDenied ? "lock.shield" : "stop.circle")
                .font(.scaled(.caption)).foregroundStyle(Theme.warning.text).fixedSize(horizontal: false, vertical: true)
                .help(guidance)
            Spacer(minLength: Theme.Space.s2)
            if automationDenied { FinderRecoveryAction().fixedSize() }
        }
        .padding(.horizontal, Theme.Space.s4).padding(.vertical, Theme.Space.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warning.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        .accessibilityElement(children: .contain)
    }
}

/// Why an Uninstall run stopped early, with Finder's recovery step when Automation was denied (Clean uses `StoppedLine`).
struct StoppedNotice: View {
    let text: String
    let automationDenied: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(text, systemImage: automationDenied ? "lock.shield" : "stop.circle")
                .font(.scaled(.caption)).foregroundStyle(Theme.warning.text).fixedSize(horizontal: false, vertical: true)
            if automationDenied { FinderRecoveryAction() }
        }
        .padding(Theme.Space.s3).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warning.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
    }
}

/// A Clean outcome's colours; its label and symbol live with `CleanOutcome`. Freed, moved and requested are data, so
/// system Blue, told apart by the bar's gaps and the columns; severity keeps orange and red.
extension CleanOutcome {
    var fill: Color {
        switch self {
        case .freed, .moved, .requested: Theme.data
        case .failed: ReportOutcome.failed.fill
        case .skipped: ReportOutcome.skipped.fill
        case .notAttempted: ReportOutcome.notAttempted.fill
        }
    }

    /// The outcome's word under the hero: primary when done, the tone's text otherwise.
    var word: Color {
        switch self {
        case .freed, .moved, .requested: Theme.text
        case .failed: ReportOutcome.failed.ink
        case .skipped: ReportOutcome.skipped.ink
        case .notAttempted: ReportOutcome.notAttempted.ink
        }
    }
}

/// An uninstall outcome's colours; its label and symbol live with `ReportOutcome` in `CleanCopy.swift`.
extension ReportOutcome {
    /// The tone's text colour, behind `word` for every outcome but moved.
    var ink: Color {
        switch self {
        case .moved: Theme.normal.text
        case .failed: Theme.critical.text
        case .skipped: Theme.warning.text
        case .notAttempted: Theme.textSecondary
        }
    }

    /// The bar segment and the outcome's symbol on Clean: moved is data, so system Blue; severity keeps orange and red.
    var fill: Color {
        switch self {
        case .moved: Theme.data
        case .failed: Theme.critical.lit
        case .skipped: Theme.warning.lit
        case .notAttempted: Theme.textMuted
        }
    }

    /// The outcome's word under the Clean hero and on the Apps result rows: primary for moved, the tone's text otherwise.
    var word: Color { self == .moved ? Theme.text : ink }
}

/// File name first, its folder muted below, and what happened unless the tab already says it. A runtime shows its name,
/// never its placeholder path.
private struct ReportRow: View {
    let result: FfiRemovalResult
    let outcome: CleanOutcome
    let name: String?
    let home: String
    let authenticationCancelled: Bool
    let needsAdmin: Bool
    let trashRows: Set<String>

    /// Moved and deleted say all in their tab, as does every item of a cancelled authentication with the line above; a
    /// prune names what it freed, a request when it ends; a failure or a skip says Partly removed and its cause in plain words
    /// (RM1, RM2), never core's error text.
    private var detail: String? {
        switch result.outcome {
        case .movedToTrash, .deleted, .trashEmptied: nil
        case .notAttempted where authenticationCancelled: nil
        case .failed, .skipped:
            CleanCopy.causeLine(result, trashRows: trashRows)
                ?? CleanCopy.outcome(result.outcome, needsAdmin: needsAdmin, emptiesTrash: trashRows.contains(result.candidateId))
        default: CleanCopy.outcome(result.outcome, needsAdmin: needsAdmin, emptiesTrash: trashRows.contains(result.candidateId))
        }
    }

    var body: some View {
        let path = result.path as NSString
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: outcome.symbol).font(.icon(.small, weight: .semibold)).foregroundStyle(outcome.fill)
                .frame(width: 28, height: 28).background(Theme.Soft.quiet, in: RoundedRectangle(cornerRadius: Theme.Radius.control)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name ?? path.lastPathComponent).font(.scaled(.body, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Text(name == nil ? CleanReviewPresentation.abbreviate(path.deletingLastPathComponent, home: home) : CleanCopy.placeholderKind(path: result.path))
                    .font(.scaled(.caption)).foregroundStyle(Theme.textMuted).lineLimit(1).truncationMode(.middle)
                if let detail {
                    Text(detail).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                }
            }.textSelection(.enabled)
            Spacer(minLength: 8)
            Text(CleanCopy.bytes(result.shownBytes)).font(.scaled(.body, weight: .medium)).monospacedDigit().foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 50) }
        .help(name ?? result.path)
        .accessibilityElement(children: .combine)
    }
}
