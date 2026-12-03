import SwiftUI
import TinyEngine

/// The Agents screen on live data. `agentSessions` holds only while the window's sample is current; otherwise the page
/// waits, says nothing about what is running and concludes nothing about what ended.
struct AgentsScreen: View {
    let state: AppState
    @State private var tab = AgentsTab.limits
    @State private var model = AgentsPageModel()

    private var sessions: [AgentSession]? { state.snapshotIsCurrent ? state.agentSessions : nil }

    private var portsByProcess: [ProcessIdentity: [UInt16]] {
        guard case .rows(let rows, _) = state.ports else { return [:] }
        return Dictionary(grouping: rows.compactMap { row in row.process.map { ($0.identity, row.port) } }, by: \.0).mapValues { $0.map(\.1) }
    }

    var body: some View {
        live
            .onChange(of: state.agentsOpening, initial: true) { _, opening in
                guard let opening else { return }
                state.agentsOpening = nil
                switch opening {
                case .limits: tab = .limits
                case .session(let id):
                    tab = .sessions
                    model.open(session: id)
                case .repo: tab = .sessions
                }
            }
    }

    @ViewBuilder private var live: some View {
        // Every sample redraws this, which keeps reset times and ages true between limit reads.
        let now = Date()
        AgentsPage(tab: $tab, model: $model, sessions: sessions,
                   limits: state.agentLimits.tiles(at: now, offerCollapsed: state.claudeOfferCollapsed, note: state.claudeLimitsError),
                   act: { action in Task { await state.claudeLimits(action) } }, actions: state.actions, now: now,
                   ports: portsByProcess, parent: { pid in state.processes.first { $0.pid == pid } })
            .onChange(of: AgentsPageModel.sampleKey(sessions, sampledAt: state.sampledAt), initial: true) {
                model.observe(sessions, at: state.sampledAt ?? Date())
            }
    }
}

/// The page itself, on whatever it is handed, so a scene can draw every state.
struct AgentsPage: View {
    @Environment(\.appSettings) private var settings
    @Binding var tab: AgentsTab
    @Binding var model: AgentsPageModel
    /// `nil` is a sample that is not current.
    let sessions: [AgentSession]?
    /// Only the tools that reported: none is its own state, and no row is invented.
    let limits: [AgentLimitTile]
    /// What a limit tile's buttons do; a scene that only draws passes none.
    var act: ((AgentLimitTile.Action) -> Void)?
    let actions: ActionState
    let now: Date
    let ports: [ProcessIdentity: [UInt16]]
    let parent: (UInt32) -> FfiProcessInfo?

    var body: some View {
        StatsPageViewport { _ in
            VStack(alignment: .leading, spacing: Theme.Space.gap) {
                ScreenHeader(title: "Agents", subtitle: "") {
                    StatsChipGroup(label: "Show", options: AgentsTab.allCases.map { .init(value: $0, title: $0.rawValue) }, selection: $tab)
                }
                switch tab {
                case .limits:
                    if limits.isEmpty {
                        Text("No limits read yet").font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
                            .frame(maxWidth: .infinity).padding(.vertical, Theme.Space.s6).statsSurface()
                    } else {
                        LimitTileRow(limits: limits, act: act)
                    }
                    content { running(live: $0) }
                case .sessions:
                    content { sessionDetail(live: $0) }
                }
            }
        }
    }

    /// Waiting draws an empty tile; only a current sample can say that nothing is running. A chosen session that ended keeps
    /// its row, so it can leave a page that is otherwise empty.
    @ViewBuilder private func content<Page: View>(@ViewBuilder page: ([AgentSession]) -> Page) -> some View {
        if let sessions {
            if model.entries(sessions).isEmpty {
                Text(AgentsPresentation.noSessions(on: settings.agentToolsOn)).font(.scaled(.lead)).foregroundStyle(Theme.Look.ink2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).statsSurface()
            } else {
                page(sessions)
            }
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity).statsSurface()
        }
    }

    // MARK: Limits: running now, beside the chosen session

    private func running(live: [AgentSession]) -> some View {
        StatsListDetailSplit {
            StatsList(title: "Running now", rows: AgentsPresentation.sessionRows(model.entries(live), live: live),
                      columns: StatsColumnTitles(name: "Session", value: "CPU", other: "Memory"), selection: sessionSelection(live)) { row in
                let select = { model.select(session: row.id, in: live, at: now) }
                menu(for: live.first { $0.id == row.id }.flatMap(\.rootProcess), select: select)
            }
        } pane: {
            if let session = model.chosen(in: live) {
                pane(AgentsPresentation.detail(session, parent: parent, now: now), acting: session.rootProcess)
            } else if let ended = model.ended {
                pane(AgentsPresentation.ended(ended, at: now), acting: nil)
            }
        }
    }

    // MARK: Sessions: the strip, over the chosen session's processes

    private func sessionDetail(live: [AgentSession]) -> some View {
        VStack(spacing: Theme.Space.gap) {
            AgentSessionStrip(entries: model.entries(live), live: live, selection: model.selectedSession, now: now) { id in
                model.select(session: id, in: live, at: now)
            }
            if let session = model.chosen(in: live) {
                StatsListDetailSplit {
                    StatsList(title: session.label, rows: AgentsPresentation.processRows(session),
                              columns: StatsColumnTitles(name: "Process", value: "CPU", other: "Memory"), selection: processSelection(session)) { row in
                        menu(for: session.members.first { $0.identity == row.id }, select: { model.select(process: row.id, in: session) })
                    }
                } pane: {
                    processPane(session)
                }
            } else if let ended = model.ended {
                endedTile(ended)
            }
        }
    }

    @ViewBuilder private func processPane(_ session: AgentSession) -> some View {
        if let process = session.members.first(where: { $0.identity == model.selectedProcess }) {
            pane(AgentsPresentation.detail(process, session: session, parent: parent, ports: ports[process.identity] ?? []), acting: process)
        } else if let gone = model.lastProcess {
            pane(AgentsPresentation.exited(gone, tool: session.tool), acting: nil)
        }
    }

    private func endedTile(_ ended: EndedAgentSession) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(ended.label).font(.scaled(.lead, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
            Text(ended.line(at: now)).font(.scaled(.body)).monospacedDigit().foregroundStyle(Theme.textMuted)
                .frame(maxWidth: .infinity).padding(.vertical, 32)
        }
        .padding(Theme.Space.card)
        .statsSurface()
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // MARK: Actions, through the guards every process action uses

    /// The sample's own process, so the dialog copies its PID and start time. `nil` has nothing to act on.
    private func pane(_ detail: StatsDetail, acting process: FfiProcessInfo?) -> some View {
        let plan = process.map { ResourceActions(target: .process($0), running: actions.isRunning) }
        return StatsDetailPane(detail: detail, requestQuit: plan?.quit.map { quit in { quit(actions) } },
                               requestForceQuit: plan?.forceQuit.map { quit in { quit(actions) } }, unavailable: plan?.reason)
    }

    @ViewBuilder private func menu(for process: FfiProcessInfo?, select: @escaping () -> Void) -> some View {
        Button("Get Info", action: select)
        if let process {
            Divider()
            ActionItems.process(process, actions: actions)
        }
    }

    private func sessionSelection(_ live: [AgentSession]) -> Binding<String?> {
        Binding(get: { model.selectedSession }, set: { id in if let id { model.select(session: id, in: live, at: now) } })
    }

    private func processSelection(_ session: AgentSession) -> Binding<ProcessIdentity?> {
        Binding(get: { model.selectedProcess }, set: { identity in if let identity { model.select(process: identity, in: session) } })
    }
}

/// The sessions in one tile with thin bars; the thick bars are kept for limits.
private struct AgentSessionStrip: View {
    let entries: [AgentsPageEntry]
    let live: [AgentSession]
    let selection: String?
    let now: Date
    let select: (String) -> Void
    private static let rowHeight: CGFloat = 32
    private static let rowGap: CGFloat = 1
    private static let padding: CGFloat = 5
    /// Past this many rows the strip scrolls, so the process list below keeps its room.
    private static let visibleRows = 6

    var body: some View {
        let shown = CGFloat(min(entries.count, Self.visibleRows))
        ScrollView {
            VStack(spacing: Self.rowGap) {
                ForEach(entries) { entry in
                    AgentSessionStripRow(entry: entry, share: share(entry), selected: entry.id == selection, now: now) { select(entry.id) }
                }
            }
        }
        .scrollDisabled(entries.count <= Self.visibleRows)
        .frame(height: shown * Self.rowHeight + (shown - 1) * Self.rowGap)
        .padding(Self.padding)
        .statsSurface()
    }

    private func share(_ entry: AgentsPageEntry) -> Double? {
        guard case .live(let session) = entry else { return nil }
        return AgentsFormat.shares(of: live)(session)
    }
}

private struct AgentSessionStripRow: View {
    let entry: AgentsPageEntry
    let share: Double?
    let selected: Bool
    let now: Date
    let select: () -> Void
    @State private var hovering = false
    private static let radius: CGFloat = 8

    private var tool: AgentTool {
        switch entry {
        case .live(let session): session.tool
        case .ended(let session): session.tool
        }
    }

    private var name: String {
        switch entry {
        case .live(let session): session.label
        case .ended(let session): session.label
        }
    }

    private var usage: AppGroup? {
        guard case .live(let session) = entry else { return nil }
        return session.usage
    }

    private var isEnded: Bool { usage == nil }
    /// An ended session's text is muted, which misses 4.5:1 on the selected and hover washes.
    private var endedText: Color { selected || hovering ? Theme.Look.ink2 : Theme.textMuted }
    private var cpu: String { usage.flatMap { AgentsFormat.cpuText($0) } ?? "—" }
    private var memory: String { usage.flatMap { AgentsFormat.memoryText($0) } ?? "—" }
    private var lastColumn: String { isEnded ? ResourceTable.endedWord : AgentsFormat.ran(entry.root, at: now) }

    var body: some View {
        HStack(spacing: 9) {
            ToolLogo(tool: tool, size: 15).opacity(isEnded ? 0.5 : 1)
            Text(name).font(.scaled(.body, weight: .semibold)).foregroundStyle(isEnded ? endedText : Theme.text)
                .lineLimit(1).truncationMode(.middle).frame(width: 120, alignment: .leading)
            Text(tool.displayName).font(.scaled(.caption)).foregroundStyle(isEnded ? endedText : Theme.Look.ink2).lineLimit(1)
                .frame(width: 76, alignment: .leading)
            MeterBar(fraction: share, height: 5, fill: tool.tone.mark, track: Theme.Look.track).frame(maxWidth: .infinity)
            Text(cpu).font(.scaled(.body, weight: .semibold)).foregroundStyle(isEnded ? endedText : Theme.text)
                .frame(width: 54, alignment: .trailing)
            Group {
                Text(memory).frame(width: 58, alignment: .trailing)
                Text(lastColumn).frame(width: 54, alignment: .trailing)
            }
            .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2)
        }
        .monospacedDigit().lineLimit(1)
        .padding(.horizontal, Theme.Space.s2).frame(height: 32)
        .background(selected ? Theme.Selection.pickRow : hovering ? Theme.Soft.hover : .clear, in: RoundedRectangle(cornerRadius: Self.radius))
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isEnded ? "\(name), \(tool.displayName), ended" : "\(name), \(tool.displayName), \(cpu) of one core, \(memory), ran \(lastColumn)")
        .statsActivatable(cornerRadius: Self.radius, action: select)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
