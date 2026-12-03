import SwiftUI
import TinyEngine

/// Show Details after an uninstall: the run's typed per-item outcomes, read only from the retained `UninstallPayoff`.
/// It has no way back into the review or the run. Moved bytes are not freed space; nothing is retried automatically.
struct UninstallReportView: View {
    let payoff: UninstallPayoff
    let report: FfiUninstallReport
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            UninstallSheetHeader(path: payoff.appPath, title: UninstallCopy.reportTitle(report, app: payoff.appName),
                                 text: UninstallCopy.payoffRecovery(report))
            if let stopped = UninstallCopy.stopped(report.stopped) {
                StoppedNotice(text: stopped, automationDenied: report.stopped == .automationDenied)
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(report.results, id: \.itemId) { UninstallOutcomeRow(result: $0) }
                    if payoff.unselectedCount > 0 {
                        Text(UninstallCopy.notSelected(payoff.unselectedCount)).font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, Theme.Space.s3)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            HStack {
                Text("Nothing is retried automatically.").font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
                Spacer()
                Button("Done", action: done).buttonStyle(ForwardButtonStyle(symbol: "checkmark")).keyboardShortcut(.defaultAction)
            }
            // Escape closes it too; Done keeps Return. Invisible, so the footer shows one action.
            .background { Button("Close", action: done).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        }
        .padding(Theme.Space.s6)
        .frame(minWidth: UninstallReviewSheet.minimumSize.width, idealWidth: UninstallReviewSheet.defaultSize.width, maxWidth: .infinity,
               minHeight: UninstallReviewSheet.minimumSize.height, idealHeight: UninstallReviewSheet.defaultSize.height,
               maxHeight: .infinity, alignment: .topLeading)
        .lookSurface(.floating(.sheet))
    }
}

/// One item's outcome: a symbol and a word, so colour never carries it alone, and the reason when it did not move.
private struct UninstallOutcomeRow: View {
    let result: FfiUninstallItemResult

    private var outcome: ReportOutcome {
        switch result.outcome {
        case .movedToTrash: .moved
        case .failed: .failed
        case .skipped: .skipped
        case .notAttempted: .notAttempted
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s3) {
            Image(systemName: outcome.symbol).font(.icon(.small, weight: .semibold)).foregroundStyle(outcome.fill)
                .frame(width: 26, height: 26).background(Theme.Soft.quiet, in: RoundedRectangle(cornerRadius: Theme.Radius.control)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text((result.path as NSString).lastPathComponent).font(.scaled(.body, weight: .medium))
                    .lineLimit(1).truncationMode(.middle)
                Text(CleanReviewPresentation.abbreviate(result.path)).font(.scaled(.caption, design: .monospaced))
                    .foregroundStyle(Theme.textMuted).lineLimit(1).truncationMode(.middle)
                if outcome != .moved {
                    Text(UninstallCopy.outcome(result.outcome)).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                }
            }
            .textSelection(.enabled)
            Spacer(minLength: 8)
            Text(outcome == .moved ? "Moved to Trash" : outcome.title).font(.scaled(.caption, weight: .semibold))
                .foregroundStyle(outcome.word).lineLimit(1)
            Text(CleanCopy.bytes(result.sizeBytes)).font(.scaled(.body)).monospacedDigit().foregroundStyle(Theme.textSecondary)
                .frame(minWidth: 64, alignment: .trailing)
        }
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 38) }
        .help(result.path)
        .accessibilityElement(children: .combine)
    }
}
