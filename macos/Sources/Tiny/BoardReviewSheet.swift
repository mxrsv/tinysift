import AppKit
import SwiftUI

// The board's Smart Clean Review sheet (spec 2026-12-13-widget-board, D29, D30, D54, D55; render "Sift — Review Sheet"), drawn over the
// dimmed board while `WidgetBoardSwitch` is on. `BoardReview` (logic) says what it shows; this file draws it and wires its one Clean.
//
// Public API
//   BoardReviewSheetView(review:focus:actions:)   the header, the held line, the groups with the board's divider, what TinySift
//                                                 cannot remove, and the footer's split and Clean
//   BoardReviewSheetHost(state:focus:)            the sheet on the window's live state: ticks are the selection, Clean confirms first

struct BoardReviewSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        var scanAgain: () -> Void = {}
        var stop: () -> Void = {}
        var tick: (String) -> Void = { _ in }
        var open: (SmartCleanRowIntent) -> Void = { _ in }
        var clean: () -> Void = {}
        var manual: (SmartCleanManualLine) -> Void = { _ in }
        /// Opens the Result sheet of Smart Clean's last run again (D84).
        var showResult: () -> Void = {}
    }

    let review: BoardReview
    var focus: BoardReviewFocus = .top
    /// `Last clean: 17.1 GB freed · 1.1 GB stayed` while the last run's report stands (D84); nil otherwise.
    var lastClean: String?
    var actions = Actions()
    @State private var target: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let lastClean { lastCleanLine(lastClean) }
            if let notice = review.notice { noticeLine(notice) }
            if let held = review.heldLine { heldLine(held) }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, BoardLayout.sheetInset)
                .padding(.bottom, Theme.Space.s4)
                .lookTableScroll(rows: review.rows.count + review.manual.count + review.empty.count, target: target, anchor: .top)
            footer
        }
        // The list lays out first, then scrolls to where the sheet was opened (More: the groups after the board's four, D29).
        .task { target = review.row(for: focus) }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: Theme.Space.s4) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(BoardReview.title).font(.scaled(.title, .title)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text(review.subtitle).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1)
            }
            Spacer(minLength: Theme.Space.s4)
            HStack(spacing: Theme.Space.s2) {
                if review.scanning {
                    BoardSheetButton(title: BoardReview.stop, action: actions.stop).help("Stop the scan")
                } else if review.body != .never && review.body != .kept {
                    // A kept scan's Scan Again is its footer's one button.
                    BoardSheetButton(title: BoardReview.scanAgain, action: actions.scanAgain)
                        .keyboardShortcut("r", modifiers: .command)
                        .disabled(review.locked != nil)
                        .help(review.locked ?? "Scan every place again")
                }
                BoardSheetButton(symbol: "xmark", label: "Close", action: actions.close)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.top, BoardLayout.sheetInset - BoardLayout.handleTop - BoardLayout.handleHeight)
        .padding(.bottom, Theme.Space.s4)
    }

    /// The held line stays (spec "Running and busy"): `Quit Slack to scan Chat & Streaming.`, its Quit when every app is one, Scan again.
    private func heldLine(_ text: String) -> some View {
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: "exclamationmark.triangle.fill").font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                .accessibilityHidden(true)
            Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s2)
            SmartCleanHeldQuitButton(processes: review.heldProcesses, names: review.heldApps, blockedReason: review.locked,
                                     rescan: actions.scanAgain)
            BoardSheetButton(title: SmartCleanManual.scanAgainTitle, action: actions.scanAgain).disabled(review.locked != nil)
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.bottom, Theme.Space.s3)
    }

    /// The last run's figures with the way back to its Result sheet, so a sheet closed by Esc loses none of Stayed's actions (D84).
    private func lastCleanLine(_ text: String) -> some View {
        HStack(spacing: Theme.Space.s2) {
            Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).numerals().fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s2)
            BoardSheetButton(title: BoardResult.showResult, action: actions.showResult)
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.bottom, Theme.Space.s3)
        .accessibilityElement(children: .contain)
    }

    /// Why the last scan, preview or Clean failed, in the app's words, as Smart Clean's page says it.
    private func noticeLine(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            Image(systemName: "exclamationmark.triangle.fill").font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                .accessibilityHidden(true)
            Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.bottom, Theme.Space.s3)
        .accessibilityElement(children: .combine)
    }

    // MARK: List

    @ViewBuilder private var content: some View {
        switch review.body {
        case .groups, .kept:
            groups
            leftovers
        case .scanning:
            message(BoardTileContent.scanning, spinning: true)
        case .nothing:
            message(BoardClean.nothing)
            leftovers
        case .never:
            message(review.subtitle)
        }
    }

    private var groups: some View {
        VStack(alignment: .leading, spacing: BoardLayout.sheetRowGap) {
            ForEach(Array(review.rows.enumerated()), id: \.element.id) { index, row in
                if index == review.onBoard, let divider = review.divider {
                    sectionLabel(divider)
                }
                BoardReviewRowView(row: row, locked: review.locked, tick: { actions.tick(row.id) }, open: actions.open)
                    .id(row.id)
            }
        }
    }

    /// What TinySift cannot remove (report-only, beside the groups), then the groups a scan found nothing to clean in.
    @ViewBuilder private var leftovers: some View {
        if !review.manual.isEmpty {
            VStack(alignment: .leading, spacing: BoardLayout.sheetRowGap) {
                sectionLabel(SmartCleanManual.title)
                ForEach(review.manual) { line in
                    BoardReviewManualRow(line: line, action: { actions.manual(line) })
                }
            }
        }
        if !review.empty.isEmpty {
            VStack(alignment: .leading, spacing: BoardLayout.sheetRowGap) {
                sectionLabel(BoardReview.nothingToClean)
                ForEach(review.empty) { row in
                    BoardReviewEmptyRow(row: row)
                }
            }
        }
    }

    /// A quiet divider: "Not on the board · 18 groups".
    private func sectionLabel(_ text: String) -> some View {
        Text(text).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
            .padding(.top, Theme.Space.s4).padding(.bottom, Theme.Space.s1).padding(.leading, BoardLayout.sheetRowInset)
            .accessibilityAddTraits(.isHeader)
    }

    private func message(_ text: String, spinning: Bool = false) -> some View {
        VStack(spacing: Theme.Space.s3) {
            if spinning { ProgressView().progressViewStyle(.circular).controlSize(.small) }
            Text(text).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Space.s6)
    }

    // MARK: Footer

    /// The selection's parts in the confirmation's words (D55), then Clean, which opens the confirmation and never cleans by itself.
    private var footer: some View {
        HStack(spacing: Theme.Space.s4) {
            Text(review.footer ?? BoardReview.nothingSelected).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).numerals()
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s4)
            switch review.body {
            case .groups:
                BoardActionButton(title: review.cleanTitle, action: actions.clean)
                    .disabled(!review.canClean || review.cleanHeld != nil)
                    .help(review.cleanHeld ?? (review.canClean ? "Review what Clean takes before anything moves" : "Tick a group to clean it"))
            case .kept:
                BoardActionButton(title: BoardReview.scanAgain, action: actions.scanAgain).disabled(review.locked != nil)
                    .keyboardShortcut("r", modifiers: .command)
            case .never:
                // A first scan that failed, or the sheet reached before any scan: the tile's own start, which asks for Full Disk Access
                // where it must.
                BoardActionButton(title: CleanStageCopy.idleTitle, action: actions.scanAgain).disabled(review.locked != nil)
            case .scanning, .nothing:
                EmptyView()
            }
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.vertical, Theme.Space.s4)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
    }
}

/// One group (render "Sift — Review Sheet"): its tick, symbol, name and safety pill, the figure its tick takes (`7.3 of 12.1 GB` when
/// partly ticked), and `›` to its items. A kept scan's row has no tick and no `›`.
private struct BoardReviewRowView: View {
    let row: BoardReview.Row
    let locked: String?
    let tick: () -> Void
    let open: (SmartCleanRowIntent) -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            if let check = row.check {
                SmartCleanRefreshTick(check: check, label: "Clean \(row.name)", locked: locked != nil, action: tick)
            }
            Image(systemName: row.symbol).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
                .frame(width: BoardLayout.glyph, height: BoardLayout.glyph).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Space.s2) {
                    Text(row.name).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).layoutPriority(1)
                    Text(row.pill).font(.scaled(.caption)).foregroundStyle(row.pillWarns ? Theme.Look.Board.danger : Theme.Look.Board.caption)
                        .lineLimit(1)
                }
                if let inUse = row.inUse {
                    Text(inUse).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.warning).lineLimit(1).mayCutOff()
                }
            }
            Spacer(minLength: Theme.Space.s3)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                Text(row.figure).font(.scaled(.label, .value))
                    .foregroundStyle(row.quiet ? Theme.Look.Board.caption : Theme.Look.Board.value)
                if let of = row.of { Text(of).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption) }
            }
            .numerals().lineLimit(1).fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([row.figureSpoken, row.of].compactMap { $0 }.joined(separator: " "))
            if let intent = row.opens {
                BoardSheetButton(symbol: "chevron.right", label: Self.openLabel(intent, name: row.name), size: BoardLayout.rowButton) { open(intent) }
                    .help(Self.openLabel(intent, name: row.name))
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetRow)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .accessibilityElement(children: .contain)
        .accessibilityLabel([row.name, row.pill].joined(separator: ", "))
    }

    /// The `›`'s words: `Open Browsers` for a group with a page of its own, else `Show items in Xcode`.
    static func openLabel(_ intent: SmartCleanRowIntent, name: String) -> String {
        if case .open(let page) = intent { return "Open \(page.rawValue)" }
        return "Show items in \(name)"
    }
}

/// What TinySift found and cannot remove: a size, no tick, its one action (`Get Xcode…`, `Copy command`).
private struct BoardReviewManualRow: View {
    let line: SmartCleanManualLine
    let action: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(line.lead).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value).numerals().lineLimit(1)
                Text(line.sentence).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Theme.Space.s3)
            BoardSheetButton(title: line.actionTitle, action: action)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, Theme.Space.s2)
        .frame(minHeight: BoardLayout.sheetRow)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(line.spoken)
    }
}

/// A group the scan found nothing to clean in: its name and why, dimmed.
private struct BoardReviewEmptyRow: View {
    let row: SmartCleanEmptyRow

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: SmartCleanGroupSymbol.of(row.id)).font(.icon(.small)).foregroundStyle(Theme.Look.Board.caption)
                .frame(width: BoardLayout.glyph, height: BoardLayout.glyph).accessibilityHidden(true)
            Text(row.name).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label).lineLimit(1)
            Spacer(minLength: Theme.Space.s3)
            Text(row.reason).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetRow)
        .accessibilityElement(children: .combine)
    }
}

/// The sheet on the window's state: the whole home's `CleanState` (a folder's never), its ticks the selection, Clean through the app's one
/// confirmation. A confirmed run closes the sheet and shows on Smart Clean's tile; its Result sheet opens by itself when it ends (D70). A
/// confirmed Clean that never started keeps the sheet open, which says why.
struct BoardReviewSheetHost: View {
    let state: AppState
    let focus: BoardReviewFocus

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let review = BoardReview.make(clean: state.clean, busy: state.actions.isRunning, now: context.date)
            BoardSheetFrame(close: close) {
                BoardReviewSheetView(review: review, focus: focus, lastClean: state.boardResult(now: context.date)?.lastClean, actions: actions)
            }
            // The held line's Quit asks about the apps running now, through the app's one confirmation (UR-M3).
            .environment(\.smartCleanHeldQuit, SmartCleanHeldQuit(groups: { state.groups }, actions: state.actions))
        }
    }

    private func close() { state.boardSheet = nil }

    private var actions: BoardReviewSheetView.Actions {
        let clean = state.clean
        return BoardReviewSheetView.Actions(
            close: close,
            scanAgain: {
                // The board's own scan in place (`boardScanSmartClean`: it leaves a folder's Smart Clean first and waits for one still
                // stopping). While the first scan's Full Disk Access question stands, the sheet closes and the popover under Smart
                // Clean's tile asks it (D32, D68).
                if state.boardScanAsks { close() }
                state.boardScanSmartClean()
            },
            stop: { SmartCleanRefreshPageRules.stop(clean) },
            tick: { SmartCleanRefreshResults.perform(.tick(cardID: $0), in: clean, openReview: { _ in }) },
            open: { intent in
                // A group's items open on its Review (or its own page) until the sheet shows them inside the row (D67).
                close()
                switch intent {
                case .open(let page): state.screen = page
                case .review(let id): state.openCleanReview(card: id)
                case .tick: break
                }
            },
            clean: {
                BoardReviewClean.request(clean: clean, busy: state.actions.isRunning, navigation: state.cleanNavigation,
                                         permissions: state.permissions, started: { state.boardCleanStarted($0) })
            },
            manual: { line in
                switch line.action {
                case .getXcode: NSWorkspace.shared.open(SmartCleanManual.xcodeStoreURL)
                case .copyCommand(let command): SmartCleanManual.copy(command, to: .general)
                }
            },
            showResult: { state.boardSheet = .result }
        )
    }
}
