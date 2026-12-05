import SwiftUI
import TinyEngine

/// What the popover can ask of the app. Each only asks: `Open` shows a window, `reviewCleanup` opens Clean without
/// scanning, and nothing here changes a file.
struct PopoverActions {
    var open: (PopoverPage) -> Void = { _ in }
    /// A top-app row: that page, with the app's row chosen.
    var openApp: (String, PopoverPage) -> Void = { _, _ in }
    /// A session (the Battery page's agent row): Agents, on that session.
    var openSession: (String) -> Void = { _ in }
    /// A repo row of the Agents page: Agents, with that repo's row open.
    var openRepo: (String) -> Void = { _ in }
    var reviewCleanup: () -> Void = {}
    /// A Clean rail item of the new popover: its page, nothing started (UG-PO9).
    var openClean: (PopoverCleanItem) -> Void = { _ in }
    /// A picked row's `Quit <app>` (UG-PO8): the window's confirmation first, nothing sent before it.
    var quitApp: (AppGroup) -> Void = { _ in }
    /// The new footer's Settings button (UR-P1): the popover has no scene environment, so the app opens Settings for it.
    var openSettings: () -> Void = {}
    var quit: () -> Void = {}
}

/// The popover behind the status item, drawn from the app's live state. It remembers its page while the app runs. With
/// The tabbed frame (feature upgrades §3.5).
struct MenuBarPopover: View {
    let state: AppState
    let recorder: MachineRecorder
    let actions: PopoverActions
    /// The screen the popover opens on: the tabbed frame caps its height to it (FU70).
    let placement: PopoverPlacement
    @State private var chosen: PopoverPage?
    /// The search field's text (QS-U03): every open starts without any.
    @State private var search = ""
    /// Clicks on a result's row, which take the keyboard focus: the frame gives it back to the field.
    @State private var searchFocus = 0

    var body: some View {
        Group {
            if state.popoverOpen {
                let readings = PopoverReadings(state: state, recorder: recorder, order: state.popoverRepoOrder?.repos)
                let shown = readings.shownTab(chosen)
                let page = Binding(get: { shown }, set: { chosen = $0 })
                PopoverTabbedFrame(readings: readings, page: page, search: $search, searchFocus: searchFocus, actions: actions,
                                   height: placement.height) {
                    PopoverPageContent(page: $0, readings: readings, record: recorder.record, actions: pageActions, picksRows: true) { page, pick in
                        PopoverLiveActions(page: page, pick: pick, state: state, actions: actions, pageActions: pageActions)
                    }
                    .overlay { resultLine }
                } results: {
                    // A result's row acts as a CPU row does: Details opens CPU on the app, Quit is the popover's own.
                    PopoverSearchPage(query: search, readings: readings, open: { actions.openApp($0.id, .cpu) }, clear: { search = "" },
                                      picked: { searchFocus &+= 1 }) {
                        PopoverLiveActions(page: .cpu, pick: $0, state: state, actions: actions, pageActions: pageActions)
                    }
                    .overlay { resultLine }
                }
                // The Disk page's app list reads what Apps lists; the first visit this session lists once (it never scans Home).
                .task(id: shown) { if shown == .disk { state.uninstall.listIfNeeded() } }
                .onChange(of: readings.agents?.repos.map(\.id), initial: true) { _, repos in holdOrder(repos) }
            }
        }
        // With the window open the sample stays current across a close, so a reopen can bring the same ids the closed view last
        // saw and the change above never fires: hold the order on the open itself, or the first state change moves a row.
        .onChange(of: state.popoverOpen) { _, open in
            guard open else { return }
            let readings = PopoverReadings(state: state, recorder: recorder, order: state.popoverRepoOrder?.repos)
            holdOrder(readings.agents?.repos.map(\.id))
            let pages = readings.pages.filter { readings.tabs.contains($0) }
            if let page = state.settings.popoverOpensOn.page(among: pages) { chosen = page }
            if !search.isEmpty { search = "" }
        }
        .lookMaterialRoot(state.settings)
    }

    /// The popover's own Quit's line (UG-PO8), over the foot of a page or of the search's results.
    private var resultLine: some View {
        PopoverResultLine(banner: state.popoverQuit?.banner(state.actions, visit: state.popoverVisit)) { state.actions.dismissNotice() }
    }

    /// The pages' asks: the frame's, the worktrees line's Review (the rail's Worktrees item) and `Turn on notifications` (FU73).
    private var pageActions: PopoverPageActions {
        PopoverPageActions(actions, openWorktrees: { actions.openClean(.worktrees) },
                           turnOnNotifications: { [state] in Task { await state.alerts?.turnOnNotifications() } })
    }

    /// The repos' order, set by the first current sample after the popover opens and held until it closes (PG3, as the window's SP46):
    /// a repo that appears meanwhile joins at the end, and a state change never moves a row. `repos` is already in the held order, so a
    /// repo it does not know is the only change.
    private func holdOrder(_ repos: [String]?) {
        guard state.popoverOpen, let repos else { return }
        let next = state.popoverRepoOrder.map { $0.extended(with: repos) } ?? AgentsHeldOrder(repos: repos)
        if next != state.popoverRepoOrder { state.popoverRepoOrder = next }
    }
}
