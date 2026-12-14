import SwiftUI
import TinyEngine

/// What the page does when the user chooses something on it; the window binds these to `AppState`, a scene binds none.
struct AgentsBoardActions {
    /// A repo's Review opens its detail panel (PO1); another one switches it.
    var open: (AgentsPopover) -> Void = { _ in }
    var close: () -> Void = {}
    /// The Sessions header's `End idle sessions…`.
    var endIdle: () -> Void = {}
    /// A tool's limit tile buttons (consent), where a tile has any.
    var limitAction: ((AgentLimitTile.Action) -> Void)?
    /// Agent worktrees' row and group boxes and Move to Trash.
    var toggleWorktree: (String) -> Void = { _ in }
    var toggleWorktreeGroup: (String) -> Void = { _ in }
    var moveWorktrees: () -> Void = {}
}

/// The page's layout: the limits keep their own height (the mock's 122 pt), the Sessions panel takes its
/// rows. Layout only.
enum AgentsBoardGrid {
    static let gap = Theme.Space.gap
    static let limitsHeight: CGFloat = 122
}

/// The window's Agents page: `LookAgentsPage` on live state (`AppState`), and the detail panel a repo's
/// Review opens beside it, pushing the page aside.
struct AgentsBoardPage: View {
    let state: AppState
    /// The repo whose panel is open.
    @State private var open: AgentsPopover?
    @State private var held: AgentsHeldOrder?
    /// Counts the explicit opens: the panel refocuses on each (Esc).
    @State private var opens = 0
    @State private var keep = AgentsPanelKeep()
    /// The session or repo being dragged to `Drop to quit` (SP89).
    @State private var drag = QuitDragState()

    var body: some View {
        // Reading `sampledAt` redraws this on each sample, which keeps reset times and ages true between limit reads.
        let now = state.sampledAt.map { _ in Date() } ?? Date()
        let showsBoard = !state.settings.agentToolsOn.isEmpty
        let model = showsBoard ? AgentsBoardModel(state.agentsBoardInputs(held: held, locked: false, now: now)) : nil
        let waiting = model?.waiting ?? false
        let panel = keep.shown(fresh: model.flatMap { panelModel($0) }, waiting: waiting)
        let closes = AgentsPanelKeep.closes(open: open, shown: panel, waiting: waiting)
        // The page draws its own toolbar and margins, so it takes back the padding the window gives a page that does not (`ProcessesView`).
        LookAgentsPage(board: model, toolsOff: state.settings.agentToolsOn.isEmpty, open: open,
                       actions: actions, worktrees: state.agentWorktreesOn ? state.worktrees.model : nil)
            .padding(-Theme.Space.gap)
        // The panel pushes the page aside (decision 6 of the 2026-12-06 mock): the list loses two columns, never a row under the panel.
        .detailPanel(isOpen: panel != nil, width: LookAgentsLayout.panelWidth) {
            if let panel {
                AgentsDetailPanelView(model: panel, perform: { AgentsDetailActions.perform($0, panel: panel, state: state) },
                                      onClose: actions.close, refocus: opens,
                                      endSession: { state.endIdleSessions([$0], scope: .session) },
                                      quitSession: { id in
                                          if let root = state.agentSessions.first(where: { $0.id == id })?.root { state.performAgents(.quit, on: root) }
                                      })
            }
        }
        // Agents lists sessions and repos, no tiles: every drop here is a session or a repo.
        .statsQuitDrop(.live(drag, state: state, groups: { [] }), panelOpen: panel != nil)
        .onAppear {
            holdOrder()
            // Agent worktrees are read once per opening, never per sample (UG-W12, AC-W8).
            if state.agentWorktreesOn, showsBoard { state.worktrees.open(sessions: state.agentSessions) }
        }
        // Leaving the page closes the panel, so nothing keeps reading its PIDs.
        .onDisappear {
            if state.agentWorktreesOn { state.worktrees.close() }
            held = nil
            actions.close()
            // A landing nobody consumed must not open a panel the next time the page appears.
            state.agentsOpening = nil
            state.takeStatsOpenRequest(for: .agents)
        }
        .onExitCommand { if open != nil { actions.close() } }
        .onChange(of: state.sampledAt) {
            holdOrder()
            // A landing that arrived while the board was waiting opens now that the sample is current.
            consume(state.agentsOpening)
            land()
        }
        // A repo whose sessions are all gone has nothing left to show: its panel closes. A waiting board says nothing of the sort.
        .onChange(of: closes) { if closes { actions.close() } }
        .onChange(of: state.agentsOpening, initial: true) { _, opening in consume(opening) }
        .onChange(of: state.statsOpenRequest, initial: true) { land() }
    }

    /// What the open panel is about, from the same model the board draws: its repo's row.
    private func panelModel(_ board: AgentsBoardModel) -> AgentsDetailPanelModel? {
        guard case .repo(let id)? = open, let row = board.sessions.repos.first(where: { $0.id == id }) else { return nil }
        // Every tool that runs in the repo, not the first alone: the limit nearest its end is the one that matters.
        return .repo(row, limit: row.tools.compactMap(board.limit(for:)).min { $0.percentLeft < $1.percentLeft })
    }

    private var actions: AgentsBoardActions {
        AgentsBoardActions(
            open: { target in
                state.closeDetailPanel()
                keep.reset()
                opens += 1
                open = target
            },
            close: {
                open = nil
                keep.reset()
                state.closeDetailPanel(owner: nil)
            },
            endIdle: { state.endAllIdleSessions() },
            limitAction: { action in Task { await state.claudeLimits(action) } },
            toggleWorktree: { state.worktrees.toggle($0) }, toggleWorktreeGroup: { state.worktrees.toggleGroup($0) },
            moveWorktrees: { AgentWorktreesPageActions.requestMove(state.worktrees) })
    }

    /// The Sessions panel's order, set when the page opens and held until it closes (SP46): a repo that appears meanwhile joins at the end,
    /// and a state change never moves a row. Opening or closing a popover leaves it alone.
    private func holdOrder() {
        let current = AgentsBoardModel(state.agentsBoardInputs(held: nil, locked: false, now: Date())).order
        held = held.map { $0.extended(with: current.repos) } ?? current
    }

    /// Something outside the page sent the user to a session (Overview's attention line, search): a session opens its repo's panel.
    /// A repo named by its id opens that repo's panel, never a session's; a repo no longer on the page opens nothing.
    private func consume(_ opening: AgentsOpening?) {
        guard let opening else { return }
        let model = AgentsBoardModel(state.agentsBoardInputs(held: nil, locked: false, now: Date()))
        switch model.step(for: opening, sessions: state.agentSessions) {
        case .wait: return
        case .drop: state.agentsOpening = nil
        case .open(let target):
            state.agentsOpening = nil
            actions.open(target)
        }
    }

    /// Search's ↵ or an Overview row sent the user to a session (SR4): its repo's panel opens as a click on Review opens
    /// it. One that is not on the page, because it ended, opens nothing and the request is taken; while the board waits on a current
    /// sample it stays.
    private func land() {
        guard let request = state.statsOpenRequest, request.screen == .agents else { return }
        let model = AgentsBoardModel(state.agentsBoardInputs(held: nil, locked: false, now: Date()))
        let step = model.step(for: request.item)
        if step == .wait { return }
        state.takeStatsOpenRequest(for: .agents)
        if case .open(let target) = step { actions.open(target) }
    }
}
