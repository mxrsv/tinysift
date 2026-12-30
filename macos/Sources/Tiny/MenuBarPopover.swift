import Observation
import SwiftUI
import TinyEngine

/// What the popover can ask of the app. Each only asks: `openTarget` opens what a tile's board tile opens, and nothing here changes
/// a file.
struct PopoverActions {
    /// A process row, or a search result's Details: the window on CPU, with the app's row chosen.
    var openApp: (String) -> Void = { _ in }
    /// `Open TinySift`: the window as it was left.
    var openWindow: () -> Void = {}
    /// A search result's `Quit <app>` (UG-PO8): the window's confirmation first, nothing sent before it.
    var quitApp: (AppGroup) -> Void = { _ in }
    /// A Top apps row's Quit (M34), asked the same way.
    var quitRow: (PopoverProcessRow) -> Void = { _ in }
    /// Why no row can quit now (`ActionState.blocker`): Quit dims and its tooltip says it.
    var quitHeld: String?
    /// The footer's Settings button (UR-P1): the popover has no scene environment, so the app opens Settings for it.
    var openSettings: () -> Void = {}
    /// A tile (menu bar spec M10): the window on what its board tile opens (`AppState.openFromPopoverBoard`).
    var openTarget: (BoardTarget) -> Void = { _ in }
}

/// The popover behind the status item, drawn from the app's live state as a small board (`MenuBarBoardFrame`; spec
/// 2026-12-14-menubar-board, layout B).
struct MenuBarPopover: View {
    let state: AppState
    let recorder: MachineRecorder
    let actions: PopoverActions
    /// The screen the popover opens on and the rows it had then: the frame's height (FU70).
    let placement: PopoverPlacement
    /// The search field's text (QS-U03): every open starts without any.
    @State private var search = ""
    /// Clicks on a result's row, which take the keyboard focus: the frame gives it back to the field.
    @State private var searchFocus = 0

    var body: some View {
        Group {
            if state.popoverOpen { board }
        }
        .onChange(of: state.popoverOpen) { _, open in
            if open, !search.isEmpty { search = "" }
        }
        .lookMaterialRoot(state.settings)
    }

    /// The popover's readings, through the board's own derivations.
    private var board: some View {
        let readings = PopoverReadings(state: state, recorder: recorder)
        let model = state.menuBarBoard(readings: readings, recorder: recorder)
        let searching = !PopoverSearch.text(search).isEmpty
        var actions = actions
        actions.quitRow = { [quit = actions.quitApp] row in
            // The click took the keyboard focus, as a result's does: the field has it back.
            searchFocus &+= 1
            // The app as it runs now: one that left, or started again, since the row was drawn is not asked about.
            guard let group = state.groups.first(where: { $0.id == row.id && $0.popoverLead == row.quitKey }) else {
                let gone = PopoverAppQuit.gone(row.name)
                state.actions.post(gone)
                state.popoverQuit = PopoverQuitAsk(visit: state.popoverVisit, line: gone)
                return
            }
            quit(group)
        }
        // While one quit runs or a question waits, a second would only cover the first one's outcome.
        actions.quitHeld = state.actions.blocker?.text
        return MenuBarBoardFrame(board: model, search: $search, searchFocus: searchFocus, pending: searching && readings.searchList == nil,
                                 visit: readings.visit, actions: actions, height: placement.height) {
            PopoverSearchPage(query: search, readings: readings, open: { actions.openApp($0.id) }, clear: { search = "" },
                              picked: { searchFocus &+= 1 }) {
                PopoverLiveActions(pick: $0, state: state, actions: actions)
            }
            .overlay {
                PopoverResultLine(banner: state.popoverQuit?.banner(state.actions, visit: state.popoverVisit)) { state.actions.dismissNotice() }
            }
        }
        // A Top apps row's Quit says how it went over the list's foot, as a result's does over the results'.
        .overlay {
            if !searching, PopoverRefreshSwitch.isOn {
                PopoverResultLine(banner: state.popoverQuit?.banner(state.actions, visit: state.popoverVisit)) { state.actions.dismissNotice() }
                    .padding(.horizontal, MenuBarBoardSize.inset)
                    .padding(.bottom, MenuBarBoardSize.inset + MenuBarBoardSize.footer + MenuBarBoardSize.gap)
            }
        }
    }
}

extension AppState {
    /// The board popover from the readings the popover draws: the same sample and disk, so each tile's figure and warning agree with the
    /// footer, and the board's own CLEAN and AGENTS inputs.
    func menuBarBoard(readings: PopoverReadings, recorder: MachineRecorder) -> MenuBarBoard {
        let now = Date()
        let usage = popoverFresh ? systemUsage : recorder.latest
        return MenuBarBoard(usage: usage, disk: recorder.disk, sampling: listError == nil, awaitsDisk: awaitsDiskReading, clean: boardClean(now: now),
                            limits: readsAgents ? boardLimits(now: now) : [], sessions: readsAgents && popoverFresh ? boardSessions : [],
                            readings: readings)
    }
}

/// The screen the status item sits on, told as the popover opens, so the frame caps its height to it (FU70), and the apps the last
/// sample had then, so the frame ends at the Top apps list's last whole row.
@MainActor @Observable
final class PopoverPlacement {
    var visibleHeight: CGFloat?
    var rows: Int?

    var height: CGFloat { MenuBarBoardSize.height(visible: visibleHeight, rows: rows) }

    /// The popover's `contentSize`, set before every show (`MenuBarBoardSize.popoverContentSize`).
    var contentSize: CGSize { MenuBarBoardSize.popoverContentSize(visible: visibleHeight, rows: rows) }
}
