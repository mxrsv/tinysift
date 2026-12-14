import SwiftUI

/// The Agents page's detail panel (PO4, SP87): one repo's sessions. No state, so a snapshot scene can draw it. A session's panel is
/// `AgentSessionDetailPanel`, on the pages that open one.
struct AgentsDetailPanelView: View {
    let model: AgentsDetailPanelModel
    let perform: (StatsDetailAction) -> Void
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

/// The session panel (Overview, CPU, Memory): a session's row opens it in place, so the user stays on the page. `opened` is the session as it was at the click; its last live copy is kept, so a session that ends while
/// its panel is open says so. A board waiting on a current sample keeps the last panel; one with nothing to show closes it.
struct AgentSessionDetailPanel: View {
    let opened: AgentSession
    let state: AppState
    let onClose: () -> Void
    @State private var lastLive: AgentSession?
    @State private var keep = AgentsPanelKeep()

    var body: some View {
        let now = state.sampledAt.map { _ in Date() } ?? Date()
        let board = AgentsBoardModel(state.agentsBoardInputs(held: nil, locked: false, now: now))
        let panel = keep.shown(fresh: state.agentsSessionPanel(board, opened: lastLive ?? opened, now: now), waiting: board.waiting)
        let closes = AgentsPanelKeep.closes(open: .session(opened.id), shown: panel, waiting: board.waiting)
        Group {
            if let panel {
                // The four-cluster panel (PD-U07). The session is the one the panel was
                // built from, with the panel's own PID reads (SP96).
                let session = state.withDetailReads(state.agentSessions.first { $0.id == opened.id } ?? lastLive ?? opened)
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
