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

    /// A repo line's `End…`: that session, if it is still idle when it asks.
    var endSession: (String) -> Void = { _ in }
    /// A working repo line's `Quit…`, from the panel's `⋯`: it asks first, like End.
    var quitSession: (String) -> Void = { _ in }

    var body: some View {
        if let repo = model.repo {
            AgentsRepoPanelView(repo: repo, refocus: refocus, endSession: endSession, quitSession: quitSession,
                               openFolder: { perform(.openFolder) }, copyPath: { perform(.copyPath) },
                               endAll: { perform(.endAll(repo.idleCount)) }, onClose: onClose)
        } else {
            sessionPanel
        }
    }

    private var sessionPanel: some View {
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

/// The repo panel the Agents page's Review opens (mock 2026-12-06 agents-page-axis, decision 6): 360 pt beside the page, which it pushes
/// aside. The folder's mark, name and path; Sessions, Memory and what ending the idle ones frees; one line per session with `End…`
/// (disabled, with its reason, for a working one); `End all N idle…` at the foot, disabled at zero. Both ask through `AgentsEnd` and
/// `ConfirmDialog`.
struct AgentsRepoPanelView: View {
    let repo: AgentsRepoPanel
    var refocus = 0
    let endSession: (String) -> Void
    let quitSession: (String) -> Void
    let openFolder: () -> Void
    let copyPath: () -> Void
    let endAll: () -> Void
    let onClose: () -> Void

    var body: some View {
        StatsDetailPanelFrame(title: repo.name, kind: repo.path, refocusKey: AnyHashable(refocus), width: LookAgentsLayout.panelWidth, onClose: onClose) {
            LookCategoryTile(symbol: "folder", size: LookAgentsLayout.tile)
        } content: {
            facts
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(repo.lines) { line in lineRow(line) }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: .infinity, alignment: .top)
        } actions: {
            HStack {
                LookMenuButton(items: menuItems, label: "More actions for \(repo.name)")
                Spacer(minLength: 0)
                LookButton(title: repo.endAllTitle, action: endAll).disabled(repo.idleCount == 0)
                    .help(repo.idleCount == 0 ? AgentsSessionsModel.noIdle : "")
            }
        }
    }

    /// The `⋯`: the folder's two actions, then a `Quit…` for each working session (its `End…` stays disabled).
    private var menuItems: [LookMenuItem] {
        let working = repo.lines.filter { !$0.canEnd && $0.state.hasPrefix("working") }
        return [LookMenuItem(title: "Open Folder", enabled: repo.path != nil, action: openFolder),
                LookMenuItem(title: "Copy Path", enabled: repo.path != nil, action: copyPath)]
            + working.enumerated().map { index, line in
                LookMenuItem(title: "Quit \(line.label)…", section: index == 0 ? "Working sessions" : nil) { quitSession(line.id) }
            }
    }

    private var facts: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Theme.Space.s3, verticalSpacing: Theme.Space.s1) {
            fact("Sessions", repo.sessions)
            fact("Memory", repo.memory)
            if let frees = repo.frees { fact("Frees if idle end", frees) }
        }
        .font(.scaled(.caption))
    }

    private func fact(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(verbatim: label).foregroundStyle(Theme.Look.ink3).frame(width: Theme.LookSize.factLabel + Theme.Space.s4, alignment: .leading)
            Text(verbatim: value).numerals().foregroundStyle(Theme.Look.ink).lineLimit(1)
        }
    }

    private func lineRow(_ line: AgentsRepoPanel.Line) -> some View {
        HStack(spacing: Theme.Space.s2) {
            ToolLogo(tool: line.tool, size: Theme.LookSize.rowMark, brand: true).accessibilityHidden(true)
            Text(verbatim: line.label).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.middle)
                .help(line.label)
            Spacer(minLength: Theme.Space.s2)
            Text(verbatim: line.state).font(.scaled(.caption)).numerals().foregroundStyle(Theme.Look.ink3).lineLimit(1).fixedSize()
            LookButton(title: "End…", height: Theme.LookSize.smallControl, bare: true) { endSession(line.id) }
                .disabled(!line.canEnd).help(line.canEnd ? "" : AgentsSessionLine.endDisabledHelp)
                .accessibilityLabel("End \(line.label)")
        }
        .frame(height: LookAgentsLayout.rowHeight + Theme.Space.s2)
        .accessibilityElement(children: .contain)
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
