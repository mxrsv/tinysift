import AppKit
import SwiftUI

// The board's Smart Clean Result sheet (spec 2026-12-13-widget-board, track A; D39, D70 to D77, D83 to D85; renders "Sift — Result Sheet —
// Stayed" and "— All clean"), drawn over the dimmed board while `WidgetBoardSwitch` is on. `BoardResult` (logic) says what it shows; this
// file draws it and wires its actions. It hugs its content (D75) and has no ticks: what is left goes back to the Review sheet (D71).
//
// Public API
//   BoardResultSheetView(result:blocked:star:actions:)   the header, the run's figures, Free now and Done's facts, Stayed, the GitHub
//                                                        invite and Left to clean
//   BoardResultSheetHost(state:)                         the sheet on the window's live state

struct BoardResultSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        var emptyTrash: () -> Void = {}
        /// A Stayed row's action (`CleanFailureActionRunner`), Scan Again included.
        var perform: (CleanFailureGroup.Action) -> Void = { _ in }
        var scanAgain: () -> Void = {}
        var review: () -> Void = {}
    }

    let result: BoardResult
    /// Why Empty Trash and Scan Again wait (another scan or a write runs); nil when they can act.
    var blocked: String?
    /// The one-time GitHub invite's model; nil draws none (checks and scenes that do not show it).
    var star: GitHubStar?
    var actions = Actions()
    /// Causes whose command was copied: their action now reads Scan Again, as Done's does.
    @State private var copied: Set<CleanFailureGroup.Kind> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            // No scroll: a run leaves at most eight causes, one row each, so the sheet fits the window's least height but for the
            // rare run that leaves all eight, where it grows past its share of the height rather than cutting a row (D75).
            parts
            if let left = result.left { leftRow(left) }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: Theme.Space.s4) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(result.title).font(.scaled(.title, .title)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text(result.subtitle).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
            }
            Spacer(minLength: Theme.Space.s4)
            BoardSheetButton(symbol: "xmark", label: "Close", action: actions.close)
                .keyboardShortcut(.cancelAction)
                .help("Close")
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.top, BoardLayout.sheetInset - BoardLayout.handleTop - BoardLayout.handleHeight)
        .padding(.bottom, Theme.Space.s4)
    }

    // MARK: Parts

    private var parts: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            figures
            if result.freeLine != nil || !result.notes.isEmpty { facts }
            if !result.stayed.isEmpty { stayed }
            if result.asksStar, let star { BoardStarInvite(model: star) }
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.bottom, BoardLayout.sheetInset)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The run's figures on one baseline, the lead first and larger (D72, D76): green only when it is what was freed.
    private var figures: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s4) {
            ForEach(Array(result.figures.enumerated()), id: \.element.id) { index, figure in
                if index > 0 {
                    Rectangle().fill(Theme.Look.Board.sheetRim).frame(width: 1, height: BoardLayout.resultDivider)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
                        .accessibilityHidden(true)
                }
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Text(figure.text).font(.scaled(index == 0 ? .figure : .title, .title))
                        .foregroundStyle(index == 0 && result.leadIsCleanable ? Theme.Look.Board.cleanable : Theme.Look.Board.value)
                    Text(figure.word).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
                    if figure.kind == .moved, result.emptiesTrash {
                        BoardSheetButton(title: BoardResult.emptyTrash, action: actions.emptyTrash)
                            .disabled(blocked != nil).help(blocked ?? "Empty the Trash, after a confirmation")
                    }
                }
                .numerals().lineLimit(1).fixedSize()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(result.spokenFigures)
    }

    /// Free now, then Done's facts in its words: why core stopped the run, a removal a tool finishes later, macOS holding space.
    private var facts: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            if let free = result.freeLine {
                Text(free).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).numerals()
            }
            ForEach(result.notes, id: \.self) { note in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    if note.warns {
                        Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                            .accessibilityHidden(true)
                    }
                    Text(note.text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// One row per cause, always open (D73): the app's sentence, which wraps and is never cut (the administrator's "deletes it for good"
    /// must stay readable), and its one action.
    private var stayed: some View {
        VStack(alignment: .leading, spacing: BoardLayout.sheetRowGap) {
            Text(BoardResult.stayedTitle).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
                .padding(.leading, BoardLayout.sheetRowInset).padding(.bottom, Theme.Space.s1)
                .accessibilityAddTraits(.isHeader)
            ForEach(result.stayed) { row in
                HStack(spacing: Theme.Space.s3) {
                    Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                        .accessibilityHidden(true)
                    Text(row.sentence).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).numerals()
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Theme.Space.s3)
                    if let action = row.action {
                        let title = copied.contains(row.id) ? CleanFailureGroup.Action.scanAgain.title : action.title
                        let scans = copied.contains(row.id) || action == .scanAgain
                        BoardSheetButton(title: title) { act(row, action) }
                            .disabled(scans && blocked != nil).help(scans ? blocked ?? "" : "")
                    }
                }
                .padding(.horizontal, BoardLayout.sheetRowInset)
                .padding(.vertical, Theme.Space.s3)
                .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
                .accessibilityElement(children: .contain)
                .accessibilityLabel(row.sentence)
            }
        }
    }

    private func act(_ row: BoardResult.Stayed, _ action: CleanFailureGroup.Action) {
        if copied.contains(row.id) {
            copied.remove(row.id)
            return actions.scanAgain()
        }
        if case .copyCommand = action { copied.insert(row.id) }
        actions.perform(action)
    }

    // MARK: Left to clean

    /// One line with what the scan still lists and Review, which opens the Review sheet: ticks live there only (D71).
    private func leftRow(_ left: BoardResult.Left) -> some View {
        HStack(spacing: Theme.Space.s4) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(BoardResult.leftTitle).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value)
                Text(left.line).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).numerals()
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            Spacer(minLength: Theme.Space.s4)
            BoardActionButton(title: BoardResult.review, action: actions.review)
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.vertical, Theme.Space.s4)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
    }
}

/// The one-time invite to star the repository, in the board's look: Smart Clean's Done asks it under the same rule and words
/// (`GitHubStarInvite`); the star is white, as the board keeps colour for data.
struct BoardStarInvite: View {
    @ObservedObject var model: GitHubStar
    /// This sheet's own Star click keeps its line on screen for the thanks; the next result asks nothing.
    @State private var answeredHere = false

    var body: some View {
        if !model.asked || answeredHere {
            HStack(spacing: Theme.Space.s3) {
                Image(systemName: model.state == .starred ? "star.fill" : "star").font(.icon(.small)).foregroundStyle(Theme.Look.Board.value)
                    .accessibilityHidden(true)
                Text(model.state == .starred ? "Starred. Thank you." : GitHubStar.invite)
                    .font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                Spacer(minLength: Theme.Space.s3)
                if model.state != .starred {
                    BoardSheetButton(title: model.state == .starring ? "Starring…" : "Star") { answeredHere = true; model.star() }
                        .disabled(model.state == .starring)
                        .help(GitHubStar.starHelp(tool: model.tool != nil))
                    if model.state == .idle {
                        BoardSheetButton(symbol: "xmark", label: "Don’t ask again", size: BoardLayout.rowButton) { model.dismiss() }
                            .help("Don’t ask again")
                    }
                }
            }
            .padding(.horizontal, BoardLayout.sheetRowInset)
            .padding(.vertical, Theme.Space.s3)
            .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
            .accessibilityElement(children: .contain)
        }
    }
}

/// The sheet on the window's state: Smart Clean's last run while its report stands. When the next scan drops the report, the sheet closes.
struct BoardResultSheetHost: View {
    let state: AppState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if let result = state.boardResult(now: context.date) {
                BoardSheetFrame(close: close, hugsContent: true) {
                    BoardResultSheetView(result: result, blocked: SmartCleanRefreshScreen.scanBlockedReason(state.clean), star: .shared,
                                         actions: actions)
                }
            } else {
                Color.clear.onAppear(perform: close)
            }
        }
    }

    private func close() { state.boardSheet = nil }

    private var actions: BoardResultSheetView.Actions {
        let state = state
        let scanAgain: @MainActor @Sendable () -> Void = {
            // The board's own scan in place, as the Review sheet's Scan Again: the sheet closes, the tile shows the scan.
            state.boardSheet = nil
            state.boardScanSmartClean()
        }
        return BoardResultSheetView.Actions(
            close: close,
            emptyTrash: { state.boardEmptyTrash() },
            perform: { action in
                if action == .scanAgain { return scanAgain() }
                CleanFailureActionRunner(permissions: state.permissions, scanAgain: scanAgain)(action)
            },
            scanAgain: scanAgain,
            review: { state.openReviewSheet(.top) }
        )
    }
}
