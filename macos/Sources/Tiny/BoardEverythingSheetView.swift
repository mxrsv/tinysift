import SwiftUI

// `Scan Everything` on the board (spec 2026-12-13-widget-board, D285 to D288): the top bar's button and its sheet. `BoardEverythingSheet` says every
// word. The sheet cleans nothing: its one blue button opens Smart Clean's own review, and each row its tool's sheet.
//
// Public API
//   BoardEverythingButton           the top bar's button: Scan Everything, the running scan's count, or its results
//   BoardEverythingSheetView(...)   the five scans in turn, then one total split into what is ticked and what to check
//   BoardEverythingSheetHost        the sheet on the window's live state

struct BoardEverythingButton: View, Equatable {
    let phase: ScanEverythingState.Phase
    let ended: Int
    var open: () -> Void = {}

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.phase == rhs.phase && lhs.ended == rhs.ended }

    var body: some View {
        let title = BoardEverythingSheet.button(phase: phase, ended: ended)
        // Blue only for the press that scans: the running scan and its results are one quiet click away.
        if phase == .idle {
            BoardActionButton(title: title, action: open).help("Smart Clean, Projects, Large Files, Duplicates and Browsers, one after the other")
        } else {
            BoardSheetButton(title: title, action: open)
        }
    }
}

struct BoardEverythingSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        var scanAgain: () -> Void = {}
        var stop: () -> Void = {}
        var open: (ScanEverythingTool) -> Void = { _ in }
    }

    let sheet: BoardEverythingSheet
    var stopping = false
    /// The first scan's Full Disk Access question while it stands: nothing runs before it is answered.
    var ask: ScanAccessAsk?
    var actions = Actions()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BoardToolHeader(title: BoardEverythingSheet.title, caption: ask == nil ? sheet.caption : "", scanning: scanning && !stopping,
                            offersScan: ask == nil && !scanning, scanAgain: actions.scanAgain, stop: actions.stop, close: actions.close) { EmptyView() }
            if let ask {
                BoardSheetCentred {
                    BoardToolMessage(title: PermissionKind.fullDiskAccess.title, text: PermissionCopy.sheetScanAsk) {
                        BoardSheetButton(title: PermissionCopy.scanWithoutIt, action: ask.scanWithout).accessibilityHint(PermissionCopy.scanWithoutItHint)
                        BoardActionButton(title: PermissionCopy.allowFullDisk, action: ask.allow)
                    }
                }
            } else {
                switch sheet.content {
                case .scanning(let rows): scanList(rows)
                case .results(let results): resultBody(results)
                }
            }
        }
    }

    private var scanning: Bool {
        if case .scanning = sheet.content { return ask == nil }
        return false
    }

    // MARK: The scan

    private func scanList(_ rows: [BoardEverythingSheet.ScanRow]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: BoardLayout.sheetRowGap) {
                ForEach(rows) { BoardEverythingScanRow(row: $0) }
            }
            .padding(.horizontal, BoardLayout.sheetInset)
            Spacer(minLength: Theme.Space.s4)
            Text(BoardEverythingSheet.canClose).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, BoardLayout.sheetInset).padding(.vertical, Theme.Space.s4)
                .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
        }
    }

    // MARK: The results

    @ViewBuilder private func resultBody(_ results: BoardEverythingSheet.Results) -> some View {
        if results.total == nil, results.rows.isEmpty {
            BoardSheetCentred { BoardToolMessage(title: BoardEverythingSheet.nothingFound, text: results.notes.first) { EmptyView() } }
        } else {
            BoardScroll(padding: BoardLayout.sheetInset) { _, _ in
                VStack(alignment: .leading, spacing: Theme.Space.s4) {
                    figure(results)
                    HStack(alignment: .top, spacing: Theme.Space.s3) {
                        if let ticked = results.ticked { tickedCard(ticked, safe: results.safe).frame(width: BoardLayout.sheetScanBar) }
                        if results.toCheck != nil || !results.rows.isEmpty { checkCard(results) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    ForEach([results.footnote].compactMap { $0 } + results.notes, id: \.self) { line in
                        Text(line).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func figure(_ results: BoardEverythingSheet.Results) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                if let total = results.total {
                    Text(total).font(Theme.number(.hero)).foregroundStyle(Theme.Look.Board.value)
                    Text(BoardEverythingSheet.found).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption)
                } else {
                    Text(results.noTotal).font(.scaled(.heading, .title)).foregroundStyle(Theme.Look.Board.value)
                }
            }
            .lineLimit(1)
            Text(BoardEverythingSheet.nothingDeleted).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([results.total.map { "\(CleanSizeMark.spoken(written: $0)) \(BoardEverythingSheet.found)" } ?? results.noTotal,
                             BoardEverythingSheet.nothingDeleted].joined(separator: ", "))
    }

    private func tickedCard(_ amount: String, safe: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            cardHead(amount, tone: safe ? Theme.Look.Board.cleanable : Theme.Look.Board.value,
                     title: safe ? BoardEverythingSheet.safeTitle : BoardEverythingSheet.chosenTitle,
                     line: safe ? BoardEverythingSheet.safeLine : BoardEverythingSheet.chosenLine)
            // The approved picture's row: which tool the figure is from.
            HStack(spacing: Theme.Space.s2) {
                Text(ScanEverythingTool.smartClean.title).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                Spacer(minLength: Theme.Space.s3)
                Text(amount).font(.scaled(.label, .value)).numerals().foregroundStyle(Theme.Look.Board.value).lineLimit(1).fixedSize()
            }
            .frame(height: BoardLayout.sheetItemRow)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(ScanEverythingTool.smartClean.title), \(CleanSizeMark.spoken(written: amount))")
            Spacer(minLength: 0)
            BoardActionButton(title: BoardEverythingSheet.review) { actions.open(.smartClean) }
        }
        .padding(Theme.Space.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
    }

    private func checkCard(_ results: BoardEverythingSheet.Results) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            cardHead(results.toCheck, tone: Theme.Look.Board.value, title: BoardEverythingSheet.checkTitle, line: BoardEverythingSheet.checkLine)
            VStack(spacing: 0) {
                ForEach(results.rows) { row in BoardEverythingResultRow(row: row) { actions.open(row.tool) } }
            }
        }
        .padding(Theme.Space.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
    }

    private func cardHead(_ amount: String?, tone: Color, title: String, line: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let amount { Text(amount).font(Theme.number(.figure)).foregroundStyle(tone).lineLimit(1) }
            Text(title).font(.scaled(.label, .title)).foregroundStyle(Theme.Look.Board.value)
            Text(line).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, amount.map(CleanSizeMark.spoken(written:)), line].compactMap { $0 }.joined(separator: ", "))
    }
}

/// One tool while the scan runs. Nothing on it takes a click.
private struct BoardEverythingScanRow: View {
    let row: BoardEverythingSheet.ScanRow

    private var waits: Bool { row.step == .waiting }

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            mark.frame(width: LookTickBox.side, height: LookTickBox.side)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.tool.title).font(.scaled(.label, .value)).foregroundStyle(waits ? Theme.Look.Board.caption : Theme.Look.Board.value).lineLimit(1)
                Text(row.detail).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1).mayCutOff()
            }
            Spacer(minLength: Theme.Space.s3)
            if let figure = row.figure {
                Text(figure).font(.scaled(.label, .value)).numerals().foregroundStyle(Theme.Look.Board.value).lineLimit(1).fixedSize()
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(height: BoardLayout.sheetRow)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.spoken)
    }

    @ViewBuilder private var mark: some View {
        switch row.step {
        case .waiting: symbol("circle.dotted", Theme.Look.Board.caption)
        case .running: SmartCleanScanSpinner()
        case .done: symbol("checkmark", Theme.Look.Board.value)
        case .unfinished, .held: symbol("minus", Theme.Look.Board.caption)
        }
    }

    private func symbol(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.icon(.small, .value)).foregroundStyle(color)
    }
}

/// One way in on the results: the tool, its size or why it has none, and a chevron. A click opens the tool's sheet.
private struct BoardEverythingResultRow: View {
    let row: BoardEverythingSheet.ResultRow
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: Theme.Space.s2) {
                Text(row.name).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                Spacer(minLength: Theme.Space.s3)
                Text(row.words).font(.scaled(.label, .value)).numerals().foregroundStyle(Theme.Look.Board.value).lineLimit(1).fixedSize()
                Image(systemName: "chevron.right").font(.icon(.micro, .value)).foregroundStyle(Theme.Look.Board.caption)
            }
            .padding(.horizontal, Theme.Space.s2)
            .frame(height: BoardLayout.sheetItemRow)
            .background(hovering ? Theme.Look.Board.buttonHover : .clear, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.handPlain)
        // The hover wash reaches past the words, which stay on the card's own edge.
        .padding(.horizontal, -Theme.Space.s2)
        .onHover { hovering = $0 }
        .accessibilityLabel(row.spoken)
    }
}

struct BoardEverythingSheetHost: View {
    let state: AppState
    /// Stop stands where Scan Again was: a double-click on it must not stop what it started.
    @State private var stopGuard = StopClickGuard()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            BoardSheetFrame(close: close) {
                BoardEverythingSheetView(sheet: state.boardEverything(now: context.date), stopping: state.everything.stopping, ask: ask,
                                         actions: BoardEverythingSheetView.Actions(
                                             close: close,
                                             scanAgain: { if state.scanEverything() != nil { stopGuard.started() } },
                                             stop: {
                                                 guard stopGuard.takesStop(interval: NSEvent.doubleClickInterval) else { return }
                                                 state.everything.stop()
                                             },
                                             open: { state.openFromEverything($0) }))
            }
        }
    }

    private var ask: ScanAccessAsk? {
        guard state.boardScanAsks, state.everything.phase == .idle else { return nil }
        return ScanAccessAsk.of(state.permissions, pending: .everything, scan: { state.scanEverything() })
    }

    private func close() { state.boardSheet = nil }
}
