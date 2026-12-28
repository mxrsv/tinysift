import SwiftUI
import TinyEngine

// Clean History (spec 2026-12-25-projects-worktree-safety): what the Projects sheet cleaned and moved, by day, opened from its header and
// from the line after a move. `CleanHistory` (logic) says every word. It reads one file and moves, restores and empties nothing.
//
// Public API
//   BoardCleanHistorySheetView(list:...)   the header and the runs; a run of worktrees opens on each folder
//   BoardCleanHistorySheetHost(state:)     the sheet on the window's live state

struct BoardCleanHistorySheetView: View {
    enum Content: Equatable {
        case reading, unreadable
        case runs([CleanHistory.Section])
    }

    let content: Content
    var trail: [BoardCrumbStep] = []
    var close: () -> Void = {}
    var trailBack: (Int) -> Void = { _ in }
    var retry: () -> Void = {}
    /// The run whose worktrees show; one at a time, as every board list.
    @State var opened: String?
    @FocusState private var focus: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BoardToolHeader(title: CleanHistory.title, caption: CleanHistory.caption, offersScan: false, scanAgain: {}, stop: {}, close: close,
                            trail: trail, trailBack: trailBack) { EmptyView() }
            switch content {
            case .reading: BoardSheetCentred { EmptyView() }
            case .unreadable:
                BoardSheetCentred { BoardToolMessage(title: CleanHistory.unreadable, text: CleanHistory.unreadableText) { BoardSheetButton(title: "Try Again", action: retry) } }
            case .runs(let sections) where sections.isEmpty:
                BoardSheetCentred { BoardToolMessage(title: CleanHistory.emptyTitle, text: CleanHistory.emptyText) { EmptyView() } }
            case .runs(let sections): list(sections)
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: opened)
    }

    private func list(_ sections: [CleanHistory.Section]) -> some View {
        let ids = sections.flatMap { $0.rows.map(\.id) }
        return BoardToolList(ids: ids, rows: ids.count, focus: $focus, path: { _ in nil }, openRow: .some(opened), content: {
            ForEach(sections) { section in
                Text(section.title).font(.scaled(.body, .title)).foregroundStyle(Theme.Look.Board.value)
                    .padding(.horizontal, BoardLayout.sheetRowInset).padding(.top, Theme.Space.s2).padding(.bottom, Theme.Space.s1)
                    .accessibilityAddTraits(.isHeader)
                BoardRows(section.rows) { row in runRow(row).id(row.id) }
            }
        })
    }

    private func runRow(_ row: CleanHistory.Row) -> some View {
        let open = opened == row.id
        return BoardToolRow(id: row.id, name: row.title, reason: row.detail, size: row.size, reservesTick: false, open: open,
                            columns: BoardToolRowColumns(state: row.time, sizeWidth: BoardLayout.sheetSizeColumn,
                                                         detailsLeading: BoardLayout.sheetRowInset + BoardLayout.sheetPicture + BoardLayout.sheetRowSpace),
                            focus: $focus, disclose: row.items.isEmpty ? nil : { opened = open ? nil : row.id },
                            picture: {
                                Image(systemName: row.items.isEmpty ? "hammer" : "arrow.triangle.branch").font(.icon(.small, .value))
                                    .foregroundStyle(Theme.Look.Board.value).frame(width: BoardLayout.sheetPicture)
                            },
                            hover: { EmptyView() },
                            details: {
                                VStack(alignment: .leading, spacing: Theme.Space.s3) { ForEach(row.items) { item in itemLine(item) } }
                            })
    }

    /// A moved worktree: its path, the branch and commit that bring its code back, what git ignored in it, and where it is now.
    private func itemLine(_ item: CleanHistory.Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: BoardLayout.sheetRowSpace) {
            VStack(alignment: .leading, spacing: BoardLayout.sheetRowLine) {
                Text(verbatim: item.path).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value)
                    .lineLimit(1).truncationMode(.middle).mayCutOff().help(item.path)
                Text(verbatim: item.detail).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                    .lineLimit(1).truncationMode(.middle).mayCutOff().help(item.detail).textSelection(.enabled)
                if let warning = item.warning {
                    Text(verbatim: warning).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: Theme.Space.s2)
            if let path = item.trashPath {
                BoardRowButton(title: CleanHistory.showInTrash) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
            }
            Text(item.state).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.label).lineLimit(1).fixedSize()
            Text(verbatim: item.size).font(.scaled(.body, .value)).numerals().foregroundStyle(Theme.Look.Board.value).lineLimit(1).fixedSize()
            // The row's chevron column, so the size ends where every size does.
            Color.clear.frame(width: BoardLayout.rowButton, height: 1)
        }
        .accessibilityElement(children: .contain)
    }
}

struct BoardCleanHistorySheetHost: View {
    let state: AppState
    @State private var content = BoardCleanHistorySheetView.Content.reading
    @State private var reads = 0

    var body: some View {
        BoardSheetFrame(close: close) {
            BoardCleanHistorySheetView(content: content, trail: state.boardCrumb(now: Date()), close: close,
                                       trailBack: { state.boardBack(steps: $0) }, retry: { reads += 1 })
        }
        // Again once a move ends: its worktrees are written one by one.
        .task(id: [reads, state.worktrees.isMoving ? 1 : 0]) {
            guard let runs = await state.worktrees.history() else {
                content = .unreadable
                return
            }
            // Off the main actor: each worktree is looked for in the Trash.
            content = .runs(await Task.detached { CleanHistory.sections(runs, now: Date()) }.value)
        }
    }

    private func close() { state.boardSheet = nil }
}
