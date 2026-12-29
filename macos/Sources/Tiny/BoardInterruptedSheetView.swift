import SwiftUI

// The items of a run the app was closed in the middle of, opened from its notice at the next launch (`ActionNotice.offersItems`).
// `InterruptedRuns` (logic) says every word. It looks at the disk once when it opens and moves, restores and repeats nothing.
//
// Public API
//   BoardInterruptedSheetView(sections:...)   the header, the counts and the rows
//   BoardInterruptedSheetHost(state:)         the sheet on the window's live state

struct BoardInterruptedSheetView: View {
    /// Nil while the disk is being looked at.
    let sections: [InterruptedRuns.Section]?
    var trail: [BoardCrumbStep] = []
    var close: () -> Void = {}
    var trailBack: (Int) -> Void = { _ in }
    @FocusState private var focus: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BoardToolHeader(title: InterruptedRuns.title, caption: sections.map(InterruptedRuns.caption) ?? InterruptedRuns.checking, offersScan: false,
                            scanAgain: {}, stop: {}, close: close, trail: trail, trailBack: trailBack) { EmptyView() }
            if let sections { list(sections) } else { BoardSheetCentred { EmptyView() } }
        }
    }

    private func list(_ sections: [InterruptedRuns.Section]) -> some View {
        let rows = sections.flatMap(\.rows)
        let paths = Dictionary(rows.map { ($0.id, $0.path) }, uniquingKeysWith: { first, _ in first })
        return BoardToolList(ids: rows.map(\.id), rows: rows.count, lazy: true, focus: $focus, path: { paths[$0] }, content: {
            if rows.contains(where: { $0.place == .there }) {
                Text(InterruptedRuns.partly).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
                    .padding(.horizontal, BoardLayout.sheetRowInset).padding(.vertical, Theme.Space.s2)
            }
            ForEach(sections) { section in
                Text(section.title).font(.scaled(.body, .title)).foregroundStyle(Theme.Look.Board.value)
                    .padding(.horizontal, BoardLayout.sheetRowInset).padding(.top, Theme.Space.s2).padding(.bottom, Theme.Space.s1)
                    .accessibilityAddTraits(.isHeader)
                BoardRows(section.rows) { row in itemRow(row).id(row.id) }
            }
        })
    }

    private func itemRow(_ row: InterruptedRuns.Row) -> some View {
        BoardToolRow(id: row.id, name: row.name, reason: row.folder, size: row.size, sizeQuiet: row.place == .gone, reservesTick: false,
                     columns: BoardToolRowColumns(state: row.state, sizeWidth: BoardLayout.sheetSizeColumn), focus: $focus,
                     actions: !row.opens ? [] : [BoardToolRowAction(title: "Show in Finder") { Finder.reveal(row.path) }], disclose: nil,
                     picture: {
                         Image(systemName: row.place == .gone ? "checkmark" : row.place == .unknown ? "questionmark" : "folder").font(.icon(.small, .value))
                             .foregroundStyle(row.place == .gone ? Theme.Look.ok : Theme.Look.Board.value).frame(width: BoardLayout.sheetPicture)
                     },
                     hover: {
                         if row.opens {
                             BoardRowButton(title: "Show in Finder") {
                                 Finder.reveal(row.path)
                             }
                         }
                     },
                     details: { EmptyView() })
    }
}

struct BoardInterruptedSheetHost: View {
    let state: AppState
    @State private var sections: [InterruptedRuns.Section]?

    var body: some View {
        BoardSheetFrame(close: close) {
            BoardInterruptedSheetView(sections: sections, trail: state.boardCrumb(now: Date()), close: close, trailBack: { state.boardBack(steps: $0) })
        }
        .task {
            let runs = state.actions.interruptedRuns
            sections = await Task.detached { InterruptedRuns.sections(runs) }.value
        }
    }

    private func close() { state.boardSheet = nil }
}
