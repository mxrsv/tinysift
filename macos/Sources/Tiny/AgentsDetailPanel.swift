import SwiftUI

/// The detail panel on an agent session or a repo's sessions (PO1, PO3, PO4, SP87): the frame CPU and RAM use, with the session's or
/// repo's lead, the limit it spends, its facts, its processes or sessions with their `⋯`, and the action bar. No state, so a snapshot scene
/// can draw it; the page lays it over its right side with `statsDetailOverlay`.
struct AgentsDetailPanelView: View {
    let model: AgentsDetailPanelModel
    let perform: (StatsDetailAction) -> Void
    let performLine: (StatsDetailLineAction, StatsDetailLine) -> Void
    let onClose: () -> Void
    /// Changes on each explicit open, so a re-click on the open row takes focus back for Esc.
    var refocus = 0

    var body: some View {
        StatsDetailPanelFrame(title: model.title, kind: model.kind, refocusKey: AnyHashable(refocus), onClose: onClose) {
            mark
        } content: {
            PopoverLeadView(figure: model.figure, unit: model.unit, stats: model.stats)
            if let limit = model.limit {
                PopoverRuledLine(label: "Spends", value: limit.text, valueColor: limit.isLow ? Theme.Look.critical : Theme.text)
            }
            if !model.facts.isEmpty { PopoverFacts(items: model.facts) }
            StatsDetailProcessList(noun: model.linesNoun, measureHeader: model.measureHeader, lines: model.lines, perform: performLine)
            DropToQuitZone()
        } actions: {
            StatsDetailActionBar(title: model.title, ended: model.ended, quiet: model.quiet, strong: model.strong, perform: perform)
        }
    }

    /// A session's tool logo, or the logos of a repo's tools, on the same 32 pt tile an app's mark sits on.
    @ViewBuilder private var mark: some View {
        if model.tools.count == 1, let tool = model.tools.first {
            ToolLogo(tool: tool, size: 20).frame(width: 32, height: 32)
                .background(Theme.Soft.quiet, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.Hairline.border))
        } else {
            AgentLogoStack(tools: model.tools, size: 22, ring: Theme.Soft.quiet)
        }
    }
}

/// The session panel on a page other than Agents (Overview, CPU, Memory): a session's row opens the panel Agents opens on it, in place,
/// so the user stays on the page. `opened` is the session as it was at the click; its last live copy is kept, so a session that ends while
/// its panel is open says so. A board waiting on a current sample keeps the last panel; one with nothing to show closes it.
struct AgentSessionDetailPanel: View {
    let opened: AgentSession
    let state: AppState
    let onClose: () -> Void
    @State private var lastLive: AgentSession?
    @State private var keep = AgentsPanelKeep()

    var body: some View {
        let now = state.sampledAt.map { _ in Date() } ?? Date()
        let board = AgentsBoardModel(state.agentsBoardInputs(held: nil, pinned: lastLive ?? opened, locked: false, now: now))
        let panel = keep.shown(fresh: state.agentsSessionPanel(board, id: opened.id, now: now), waiting: board.waiting)
        let closes = AgentsPanelKeep.closes(open: .session(opened.id), shown: panel, waiting: board.waiting)
        Group {
            if let panel {
                // The four-cluster panel (PD-U07). The session is the one the panel was
                // built from, with the panel's own PID reads (SP96).
                let session = state.withDetailReads(board.card.flatMap { $0.id == opened.id ? $0.session : nil } ?? lastLive ?? opened)
                ProcessDetailClustersView(model: .session(panel, session: session, live: state.detailProcesses,
                                                          totalMemory: state.systemUsage?.memoryTotalBytes),
                                          cpuSeries: state.cpuSeries(of: session.usage),
                                          perform: { AgentsDetailActions.perform($0, panel: panel, state: state) },
                                          performLine: { AgentsDetailActions.perform($0, line: $1, panel: panel, state: state) }, onClose: onClose)
            }
        }
        .onChange(of: state.sampledAt) {
            if let live = state.agentSessions.first(where: { $0.id == opened.id }) { lastLive = live }
        }
        .onChange(of: opened.id) {
            lastLive = nil
            keep.reset()
        }
        .onChange(of: closes, initial: true) { if closes { onClose() } }
    }
}
