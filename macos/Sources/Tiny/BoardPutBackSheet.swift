import AppKit
import SwiftUI
import TinyEngine

// The Moved to the Trash sheet (spec 2026-12-25-smart-clean-put-back), over the dimmed board: what one Smart Clean run left in the Trash,
// or every past clean, run by run; each item with its Put Back. `BoardPutBack` (logic) says every word. No ticks: every item is on screen before it moves.
//
// Public API
//   BoardPutBackSheetView(sheet:trail:blocked:actions:)   the header, the rows, and the foot with Put All Back
//   BoardPutBackSheetHost(state:run:)                     the sheet on the window's live state; no run is every past clean

struct BoardPutBackSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        /// A run and its items.
        var putBack: (String, [String]) -> Void = { _, _ in }
        var allowAccess: () -> Void = {}
        /// Back to the sheet `steps` back in the trail (D154).
        var trailBack: (Int) -> Void = { _ in }
    }

    let sheet: BoardPutBack
    var trail: [BoardCrumbStep] = []
    /// Why Put Back waits (a scan or another write runs); nil when it can act.
    var blocked: String?
    /// What macOS says of Full Disk Access now, for the refusal's line.
    var access = UnreadAccess.unknown
    var actions = Actions()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BoardSheetHeading(title: BoardPutBack.title) {
                Text(sheet.subtitle).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1)
            } buttons: {
                BoardSheetButton(symbol: "xmark", label: "Close", action: actions.close).keyboardShortcut(.cancelAction).help("Close")
            }
            if !trail.isEmpty {
                BoardSheetCrumb(steps: BoardSheetCrumb.trail(trail, back: actions.trailBack), back: { actions.trailBack(1) })
                    .padding(.horizontal, BoardLayout.sheetInset).padding(.bottom, Theme.Space.s3)
            }
            if sheet.needsAccess {
                BoardToolNotice(text: BoardPutBack.refused) {
                    if access.offersReview {
                        BoardSheetButton(title: PermissionCopy.allowFullDisk, action: actions.allowAccess).help(PermissionCopy.reviewHelp)
                    }
                }
            }
            // As tall as its rows, until they pass the sheet's share of the window; a list no window shows whole is laid out as it scrolls.
            if sheet.rows.count <= Self.fits {
                ViewThatFits(in: .vertical) {
                    rows
                    rows.lookTableScroll(rows: sheet.rows.count)
                }
            } else {
                inset(LazyVStack(alignment: .leading, spacing: 0) { sectionViews }).lookTableScroll(rows: sheet.rows.count)
            }
            if sheet.deleted != nil || !sheet.all.isEmpty { foot }
        }
        .accessibilityElement(children: .contain)
    }

    private static let fits = 20

    private var rows: some View { inset(VStack(alignment: .leading, spacing: 0) { sectionViews }) }

    private var sectionViews: some View {
        ForEach(sheet.sections) { section in
            if let title = section.title { sectionHeader(section, title: title) }
            BoardRows(section.rows) { row in rowView(row, in: section.id) }
        }
    }

    /// When the run was, over its rows, with its own Put All Back.
    private func sectionHeader(_ section: BoardPutBack.Section, title: String) -> some View {
        HStack(spacing: Theme.Space.s3) {
            Text(title).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Space.s2)
            if !section.all.isEmpty {
                allButton(section).accessibilityLabel("\(BoardPutBack.allButton), \(title)")
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.bottom, Theme.Space.s1)
        .padding(.top, section.id == sheet.sections.first?.id ? 0 : Theme.Space.s3)
        .accessibilityElement(children: .contain)
    }

    private func allButton(_ section: BoardPutBack.Section) -> some View {
        BoardSheetButton(title: BoardPutBack.allButton) { actions.putBack(section.id, section.all) }
            .disabled(blocked != nil).help(blocked ?? "Put every item back where it was")
    }

    private func inset(_ list: some View) -> some View {
        list.padding(.horizontal, BoardLayout.sheetInset).padding(.bottom, BoardLayout.sheetInset)
    }

    private func rowView(_ row: BoardPutBack.Row, in run: String) -> some View {
        HStack(spacing: Theme.Space.s3) {
            VStack(alignment: .leading, spacing: BoardLayout.sheetRowLine) {
                Text(verbatim: row.name).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.value)
                    .lineLimit(1).truncationMode(.middle).mayCutOff().help(row.name)
                caption(row)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(row.spoken)
            Spacer(minLength: Theme.Space.s2)
            Text(verbatim: row.size).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value).numerals().lineLimit(1).fixedSize()
                .accessibilityHidden(true)
            trailing(row, in: run)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, Theme.Space.s2)
        .frame(minHeight: BoardLayout.sheetRow)
        .boardRowFace()
        .accessibilityElement(children: .contain)
    }

    /// The row's button, or what came of it. Both hold their place on every row, so the sizes stand in one column.
    private func trailing(_ row: BoardPutBack.Row, in run: String) -> some View {
        ZStack(alignment: .trailing) {
            BoardSheetButton(title: BoardPutBack.button) {}.hidden()
            doneMark.hidden()
            if row.standing == .putBack {
                doneMark.accessibilityHidden(true)
            } else if row.offers {
                BoardSheetButton(title: BoardPutBack.button) { actions.putBack(run, [row.id]) }
                    .disabled(blocked != nil).help(blocked ?? "Put it back in \(row.folder)")
                    .accessibilityLabel("\(BoardPutBack.button) \(row.name)")
            }
        }
    }

    private var doneMark: some View {
        HStack(spacing: Theme.Space.s1) {
            Image(systemName: "checkmark").font(.icon(.micro, .value))
            Text(BoardPutBack.done).font(.scaled(.body)).lineLimit(1).fixedSize()
        }
        .foregroundStyle(Theme.Look.Board.caption)
    }

    @ViewBuilder private func caption(_ row: BoardPutBack.Row) -> some View {
        switch row.standing {
        case .kept(let reason, _):
            // A whole sentence, which wraps and is never cut.
            Text("\(Text(BoardPutBack.notDone).foregroundStyle(Theme.Look.Board.warning)) \(reason)")
                .font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
        case .gone:
            Text(BoardPutBack.gone).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
        case .inTrash, .putBack:
            Text(verbatim: row.folder).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                .lineLimit(1).truncationMode(.middle).mayCutOff().help(row.folder)
        }
    }

    private var foot: some View {
        HStack(spacing: Theme.Space.s4) {
            if let deleted = sheet.deleted {
                Text(deleted).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Theme.Space.s4)
            if !sheet.all.isEmpty, let section = sheet.sections.first { allButton(section) }
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.vertical, Theme.Space.s4)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
    }
}

struct BoardPutBackSheetHost: View {
    let state: AppState
    /// Nil: every past clean.
    let run: String?
    /// Another app was in front, Finder with its Trash window perhaps: the items are looked for again.
    @State private var returns = 0
    /// It was in front while a press ran, whose reads are dropped: looked for once the press ends.
    @State private var returnedMidPress = false
    /// The look right after such a press: what macOS refused in it stays said.
    @State private var followsPress = false

    private struct Reading: Equatable {
        let run: String?
        let returns: Int
    }

    var body: some View {
        BoardSheetFrame(close: close, hugsContent: true) {
            if let sheet = run.map(state.boardPutBack) ?? state.boardPastPutBack(now: Date()) {
                BoardPutBackSheetView(sheet: sheet, trail: state.boardCrumb(now: Date()),
                                      blocked: state.putBack.isWorking ? CleanCopy.waitForAction : state.emptyTrashHeld,
                                      access: UnreadAccess(state.permissions.observation(.fullDiskAccess)),
                                      actions: BoardPutBackSheetView.Actions(
                                          close: close, putBack: { state.putBack.putBack($1, of: $0) },
                                          allowAccess: { state.permissions.showGuide(.fullDiskAccess) },
                                          trailBack: { state.boardBack(steps: $0) }))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if state.putBack.isWorking { returnedMidPress = true; return }
            followsPress = false
            returns += 1
        }
        .onChange(of: state.putBack.isWorking) { _, working in
            guard !working, returnedMidPress else { return }
            returnedMidPress = false
            followsPress = true
            returns += 1
        }
        .task(id: Reading(run: run, returns: returns)) {
            let retries = !followsPress
            guard let run else {
                for run in state.putBack.shown { await state.putBack.read(run, retries: retries) }
                return
            }
            let known = await state.putBack.read(run, retries: retries)
            // Core keeps the last 250 runs, so this is a sheet with nothing to show.
            if !known, !Task.isCancelled { state.boardDrop(.putBack) }
        }
    }

    private func close() { state.boardSheet = nil }
}
