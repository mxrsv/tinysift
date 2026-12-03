import SwiftUI

// The Agents page: toolbar with its status, then two columns. Left, flexible: the live-sessions summary (count and stepped bar),
// the warning card while a session stays above one core, and the Sessions card. Right: one card per limit window, and under them
// the Agent worktrees card. `AgentsBoardPage` draws it and keeps the detail panel, the Drop to quit zone and the landings.
//
// Public API
//   LookAgentsPage(board:toolsOff:open:actions:worktrees:)   the page; `board` is nil while every tool is off

struct LookAgentsPage: View {
    let board: AgentsBoardModel?
    /// Every tool is switched off: the page keeps its frame and says so in the Sessions card.
    let toolsOff: Bool
    /// The session or repo whose panel is open: its card name or row stays selected.
    let open: AgentsPopover?
    var actions = AgentsBoardActions()
    /// Agent worktrees under the limits; nil keeps them out.
    var worktrees: AgentWorktreesModel?
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LookPageToolbar(title: AppState.Screen.agents.title, status: LookAgentsStatus.make(board, toolsOff: toolsOff), menu: menu) {}
                .padding(.horizontal, LookFrame.side)
            ScrollView(.vertical) {
                columns
                    .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
                    // Only the warning card's coming and going animates: a row's words change at once. Reduce Motion keeps neither.
                    .animation(reduceMotion ? nil : AgentsBoardGrid.cardAnimation, value: board?.card?.id)
            }
            .scrollIndicators(.automatic).scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .lookSurface(.panel)
    }

    private var columns: some View {
        HStack(alignment: .top, spacing: LookFrame.columns) {
            VStack(alignment: .leading, spacing: LookFrame.gap) {
                LookAgentsSummary(counts: counts, total: total, unit: unit, waiting: board?.waiting ?? false)
                if let card = board?.card {
                    LookAgentsWarningCard(card: card, isOpen: open == .session(card.id), open: { actions.open(.session(card.id)) },
                                          quit: { actions.performSession(.quit, card.session.root) },
                                          forceQuit: { actions.performSession(.forceQuit, card.session.root) })
                        .quitDraggable(.session(card.session.id))
                        .transition(.opacity)
                }
                LookAgentsSessionsCard(model: sessions, empty: empty, endIdle: actions.endIdle, isOpen: { open == .repo($0.id) },
                                       open: { actions.open(.repo($0.id)) }, settings: openAgentsSettings)
            }
            .frame(maxWidth: .infinity, alignment: .top)
            VStack(alignment: .leading, spacing: LookFrame.gap) {
                LookAgentsLimits(sources: board?.limits ?? [], act: actions.limitAction)
                if let worktrees {
                    AgentWorktreesCard(model: worktrees, toggle: actions.toggleWorktree, toggleGroup: actions.toggleWorktreeGroup,
                                       move: actions.moveWorktrees)
                }
            }
            .frame(width: worktrees == nil ? LookAgentsLayout.sideWidth : LookAgentsLayout.sideWidthWithWorktrees, alignment: .top)
        }
    }

    // MARK: What the page reads

    /// With every tool off there is no board: the summary and the list draw the same empty values a waiting one does.
    private var counts: LookAgentsCounts { board.map(LookAgentsCounts.init) ?? LookAgentsCounts(working: 0, idle: 0, ended: 0) }
    private var total: String { board?.verdict.total ?? PopoverReadings.unavailable }
    private var unit: String { board?.verdict.unit ?? "live sessions" }
    private var sessions: AgentsSessionsModel { board?.sessions ?? Self.noSessions }

    /// An empty list says why: a sample is awaited, every tool is off, or nothing runs of the tools that are on.
    private var empty: LookAgentsEmpty {
        if toolsOff { return .off }
        guard let board, !board.waiting else { return .waiting }
        return .none(board.verdict.second.spoken)
    }

    /// The Sessions model with nothing in it, for a page with no board.
    private static var noSessions: AgentsSessionsModel {
        AgentsSessionsModel(live: [], working: { _ in false }, hot: [], ended: [], tracker: AgentIdleTracker(), order: nil, now: Date())
    }

    // MARK: The page `⋯`

    /// `Turn off` for Claude Code's limits while the tap is TinySift's own, and the way to the Agents pane of Settings (owner item 17).
    private var menu: [LookMenuItem] {
        var items: [LookMenuItem] = []
        if LookAgentsMenu.offersTurnOff(board), let act = actions.limitAction {
            items.append(LookMenuItem(title: LookAgentsMenu.turnOff) { act(.turnOff) })
        }
        items.append(LookMenuItem(title: LookAgentsMenu.settings, action: openAgentsSettings))
        return items
    }

    private func openAgentsSettings() {
        // Set first: a Settings view that does not exist yet reads the request when it appears.
        SettingsRoute.shared.section = .agents
        openSettings()
    }
}
