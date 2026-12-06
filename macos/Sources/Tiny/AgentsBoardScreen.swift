import SwiftUI
import TinyEngine

/// What the page does when the user chooses something on it; the window binds these to `AppState`, a scene binds none.
struct AgentsBoardActions {
    /// A click on the warning card's name or a repo's row opens its detail panel (PO1); another one switches it.
    var open: (AgentsPopover) -> Void = { _ in }
    var close: () -> Void = {}
    /// The warning card's Quit and Force Quit, bound to the session root's PID plus start time.
    var performSession: (PopoverAction, ProcessIdentity) -> Void = { _, _ in }
    /// The Sessions header's `End idle sessions…`.
    var endIdle: () -> Void = {}
    /// A tool's limit tile buttons (consent), where a tile has any.
    var limitAction: ((AgentLimitTile.Action) -> Void)?
    /// Agent worktrees' row and group boxes and Move to Trash.
    var toggleWorktree: (String) -> Void = { _ in }
    var toggleWorktreeGroup: (String) -> Void = { _ in }
    var moveWorktrees: () -> Void = {}
}

/// The Agents panel's width: the repo panel is narrower than a session's, which keeps the stats panel's.
enum AgentsPanelWidth {
    @MainActor static func of(_ panel: AgentsDetailPanelModel?) -> CGFloat {
        panel?.repo == nil ? StatsDetailPanelLayout.width : LookAgentsLayout.panelWidth
    }
}

/// The page's layout: the limits keep their own height (the mock's 122 pt), the warning card takes its content and the Sessions panel its
/// rows. Layout only.
enum AgentsBoardGrid {
    static let gap = Theme.Space.gap
    static let limitsHeight: CGFloat = 122
    /// The warning card's fade and growth (SP52).
    static let cardAnimation = Animation.easeOut(duration: 0.2)
}

/// The window's Agents page: `LookAgentsPage` on live state (`AppState`), and the detail panel the warning card's name or a repo's
/// Review opens beside it, pushing the page aside.
struct AgentsBoardPage: View {
    let state: AppState
    /// The session or repo whose panel is open.
    @State private var open: AgentsPopover?
    @State private var held: AgentsHeldOrder?
    @State private var pinned: AgentSession?
    /// The token of this page's panel opening (`openDetailPanel`), for its close.
    @State private var owner: UUID?
    /// Counts the explicit opens: the panel refocuses on each (Esc).
    @State private var opens = 0
    @State private var keep = AgentsPanelKeep()
    /// The session or repo being dragged to `Drop to quit` (SP89).
    @State private var drag = QuitDragState()

    var body: some View {
        // Reading `sampledAt` redraws this on each sample, which keeps reset times and ages true between limit reads.
        let now = state.sampledAt.map { _ in Date() } ?? Date()
        let showsBoard = !state.settings.agentToolsOn.isEmpty
        let model = showsBoard ? AgentsBoardModel(state.agentsBoardInputs(held: held, pinned: pinned, locked: false, now: now)) : nil
        let waiting = model?.waiting ?? false
        let panel = keep.shown(fresh: model.flatMap { panelModel($0, now: now) }, waiting: waiting)
        let closes = AgentsPanelKeep.closes(open: open, shown: panel, waiting: waiting)
        // The page draws its own toolbar and margins, so it takes back the padding the window gives a page that does not (`ProcessesView`).
        LookAgentsPage(board: model, toolsOff: state.settings.agentToolsOn.isEmpty, open: open,
                       actions: actions, worktrees: state.agentWorktreesOn ? state.worktrees.model : nil)
            .padding(-Theme.Space.gap)
        // The panel pushes the page aside (decision 6 of the 2026-12-06 mock): the list loses two columns, never a row under the panel.
        .detailPanel(isOpen: panel != nil, width: AgentsPanelWidth.of(panel)) {
            if let panel {
                AgentsDetailPanelView(model: panel, perform: { AgentsDetailActions.perform($0, panel: panel, state: state) },
                                      performLine: { AgentsDetailActions.perform($0, line: $1, panel: panel, state: state) }, onClose: actions.close, refocus: opens,
                                      endSession: { state.endIdleSessions([$0], scope: .session) },
                                      quitSession: { id in
                                          if let root = state.agentSessions.first(where: { $0.id == id })?.root { state.performAgents(.quit, on: root) }
                                      })
            }
        }
        // Agents lists sessions and repos, no tiles: every drop here is a session, a repo or a session panel's line.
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
            // The open session's last live copy, so its panel can say it ended.
            if case .session(let id)? = open, let session = state.agentSessions.first(where: { $0.id == id }) { pinned = session }
            // A landing that arrived while the board was waiting opens now that the sample is current.
            consume(state.agentsOpening)
            land()
        }
        // A repo whose sessions are all gone has nothing left to show: its panel closes. A waiting board says nothing of the sort.
        .onChange(of: closes) { if closes { actions.close() } }
        .onChange(of: state.agentsOpening, initial: true) { _, opening in consume(opening) }
        .onChange(of: state.statsOpenRequest, initial: true) { land() }
    }

    /// What the open panel is about, from the same model the board draws: a session's panel follows its card (which a pinned session keeps
    /// where it is, idle or ended), a repo's its row. The session's figures are the panel's own PID reads where it has them (SP96).
    private func panelModel(_ board: AgentsBoardModel, now: Date) -> AgentsDetailPanelModel? {
        switch open {
        case .session(let id)?:
            return state.agentsSessionPanel(board, id: id, now: now)
        case .repo(let id)?:
            guard let row = board.sessions.repos.first(where: { $0.id == id }) else { return nil }
            // Every tool that runs in the repo, not the first alone: the limit nearest its end is the one that matters.
            return .repo(row, limit: row.tools.compactMap(board.limit(for:)).min { $0.percentLeft < $1.percentLeft })
        case nil:
            return nil
        }
    }

    private var actions: AgentsBoardActions {
        AgentsBoardActions(
            open: { target in
                switch target {
                case .session(let id):
                    pinned = state.agentSessions.first { $0.id == id }
                    owner = state.openDetailPanel(bound: pinned?.root)
                case .repo:
                    pinned = nil
                    owner = nil
                    state.closeDetailPanel()
                }
                keep.reset()
                opens += 1
                open = target
            },
            close: {
                let owned = owner
                open = nil; pinned = nil; owner = nil
                keep.reset()
                state.closeDetailPanel(owner: owned)
            },
            performSession: { state.performAgents($0, on: $1) }, endIdle: { state.endAllIdleSessions() },
            limitAction: { action in Task { await state.claudeLimits(action) } },
            toggleWorktree: { state.worktrees.toggle($0) }, toggleWorktreeGroup: { state.worktrees.toggleGroup($0) },
            moveWorktrees: { AgentWorktreesPageActions.requestMove(state.worktrees) })
    }

    /// The Sessions panel's order, set when the page opens and held until it closes (SP46): a repo that appears meanwhile joins at the end,
    /// and a state change never moves a row. Opening or closing a popover leaves it alone.
    private func holdOrder() {
        let current = AgentsBoardModel(state.agentsBoardInputs(held: nil, pinned: nil, locked: false, now: Date())).order
        held = held.map { $0.extended(with: current.repos) } ?? current
    }

    /// Something outside the page sent the user to a session (Overview's attention line, search): the warning card's session opens its
    /// panel, any other its repo's.
    /// A repo named by its id opens that repo's panel, never a session's; a repo no longer on the page opens nothing.
    private func consume(_ opening: AgentsOpening?) {
        guard let opening else { return }
        let model = AgentsBoardModel(state.agentsBoardInputs(held: nil, pinned: nil, locked: false, now: Date()))
        switch model.step(for: opening, sessions: state.agentSessions) {
        case .wait: return
        case .drop: state.agentsOpening = nil
        case .open(let target):
            state.agentsOpening = nil
            actions.open(target)
        }
    }

    /// Search's ↵ or an Overview row sent the user to a session (SR4): its panel opens as a click on its card or its repo's row opens
    /// it. One that is not on the page, because it ended, opens nothing and the request is taken; while the board waits on a current
    /// sample it stays.
    private func land() {
        guard let request = state.statsOpenRequest, request.screen == .agents else { return }
        let model = AgentsBoardModel(state.agentsBoardInputs(held: nil, pinned: nil, locked: false, now: Date()))
        let step = model.step(for: request.item)
        if step == .wait { return }
        state.takeStatsOpenRequest(for: .agents)
        if case .open(let target) = step { actions.open(target) }
    }
}
