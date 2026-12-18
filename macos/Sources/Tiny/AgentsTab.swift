import SwiftUI

/// A single strip and a list on the widget board (D124–139). A session line has no destination until the Processes level (D220).
struct AgentsTabHost: View {
    let state: AppState
    let width: CGFloat
    let proxy: ScrollViewProxy
    @State private var held = AgentsHeldOrder()
    @State private var collapsed = Set<String>()

    var body: some View {
        let now = Date()
        let inputs = state.agentsBoardInputs(held: held, locked: false, now: now)
        let model = AgentsTabModel(inputs)
        let ids = model.sessions.repos.map(\.id)
        AgentsTabView(model: model, width: width, collapsed: $collapsed, actions: .live(state))
            .onChange(of: ids, initial: true) { _, ids in
                held = held.extended(with: ids)
                if inputs.sessions != nil { collapsed.formIntersection(ids) }
                land(inputs)
            }
            .onChange(of: state.statsOpenRequest, initial: true) { land(inputs) }
            .onChange(of: state.agentsOpening, initial: true) { land(inputs) }
            .onChange(of: inputs.sessions == nil) { land(inputs) }
            .onDisappear {
                state.takeStatsOpenRequest(for: .agents)
                state.agentsOpening = nil
            }
    }

    private func land(_ inputs: AgentsBoardInputs) {
        if case .limits? = state.agentsOpening {
            proxy.scrollTo(AgentsTabView.top, anchor: .top)
            state.agentsOpening = nil
        }
        guard let live = inputs.sessions else { return }
        let board = AgentsBoardModel(inputs)
        if let request = state.takeStatsOpenRequest(for: .agents), case .repo(let id) = board.landing(for: request.item) {
            reveal(id)
        }
        if let opening = state.agentsOpening {
            if case .open(.repo(let id)) = board.step(for: opening, sessions: live) { reveal(id) }
            state.agentsOpening = nil
        }
    }
    private func reveal(_ id: String) {
        collapsed.remove(id)
        proxy.scrollTo(id, anchor: .top)
    }
}

struct AgentsTabActions {
    var end: ([String], AgentsEndScope) -> Void = { _, _ in }
    var session: (PopoverAction, AgentSession) -> Void = { _, _ in }
    var repo: (PopoverAction, [String]) -> Void = { _, _ in }
    var limits: (AgentLimitTile.Action) -> Void = { _ in }
    var held: String?

    @MainActor static func live(_ state: AppState) -> Self {
        Self(end: { state.endOnAgentsTab($0, scope: $1) },
             session: { state.actOnAgentsTab($0, session: $1) },
             repo: { state.performAgents($0, repo: $1) },
             limits: { state.changeBoardLimits($0) }, held: state.actions.blocker?.text)
    }
}

struct AgentsTabView: View {
    static let top = "agents-tab-strip"
    let model: AgentsTabModel
    let width: CGFloat
    @Binding var collapsed: Set<String>
    var actions = AgentsTabActions()
    var inline: String?
    @State private var shown: String?
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        // One column as wide as five tiles, or as many as fit (1024 pt: four): the strip and the panel share its leading edge, and a
        // strip of fewer tiles stays on it (owner, 2026-12-18) instead of centring above a wider panel.
        let column = BoardLayout.stripWidth(Array(repeating: .two, count: min(5, AgentsTabModel.columns(width: width))))
        VStack(alignment: .leading, spacing: BoardLayout.stripGap) {
            if !model.tiles.isEmpty {
                BoardStrip(label: BoardAgents.label) {
                    let columns = AgentsTabModel.columns(width: width)
                    VStack(alignment: .leading, spacing: BoardLayout.gap) {
                        ForEach(Array(stride(from: 0, to: model.tiles.count, by: columns)), id: \.self) { start in
                            HStack(spacing: BoardLayout.gap) {
                                ForEach(model.tiles.dropFirst(start).prefix(columns)) { tile in
                                    if let limit = tile.limit {
                                        BoardTile(content: tile, open: { shown = tile.id }, selected: shown == tile.id || inline == tile.id)
                                            .popover(isPresented: presented(tile.id), arrowEdge: .bottom) {
                                                AgentsLimitPopover(limit: limit, close: { shown = nil }, act: actions.limits)
                                            }
                                            .anchorPreference(key: BoardPopoverAnchor.self, value: .bounds) { inline == tile.id ? $0 : nil }
                                    } else {
                                        BoardTile(content: tile)
                                    }
                                }
                            }
                        }
                    }
                }
                .boardArrowKeys()
                .id(Self.top)
                .onChange(of: model.tiles.map(\.id)) { _, ids in
                    if let shown, !ids.contains(shown) { self.shown = nil }
                }
            }
            VStack(alignment: .leading, spacing: BoardLayout.labelGap) {
                Text("SESSIONS").font(.scaled(.caption, .value))
                    .tracking(TypeScale.Step.caption.points * BoardLayout.labelTracking)
                    .padding(.leading, BoardLayout.stripPadding).accessibilityAddTraits(.isHeader)
                panel
            }
            .frame(maxWidth: column - 2 * BoardLayout.stripPadding)
            .padding(.horizontal, BoardLayout.stripPadding)
        }
        .frame(width: column, alignment: .leading)
        .frame(maxWidth: .infinity)
        .font(.scaled(.label))
        .foregroundStyle(Theme.Look.Board.caption)
    }

    private func presented(_ id: String) -> Binding<Bool> {
        Binding(get: { shown == id }, set: { if !$0, shown == id { shown = nil } })
    }

    private var panel: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.stripRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: BoardLayout.sheetRowGap) {
            if let empty = model.empty {
                HStack {
                    Text(empty)
                    if model.off {
                        BoardSheetButton(title: AgentsTabCopy.settings) {
                            SettingsRoute.shared.section = .agents
                            openSettings()
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: BoardLayout.sheetRow)
            } else {
                header
                HStack(spacing: BoardLayout.gap) {
                    Text("REPO").frame(maxWidth: .infinity, alignment: .leading)
                    AgentsColumns(status: "STATUS", cpu: "CPU · IDLE", memory: "RAM", heading: true)
                    Color.clear.frame(width: AgentsColumns.controls, height: 1)
                }
                .font(.scaled(.micro, .value))
                .padding(.horizontal, BoardLayout.sheetRowInset)
                ForEach(model.sessions.repos) { row in
                    AgentsRepoRow(row: row, expanded: !collapsed.contains(row.id), actions: actions) {
                        if !collapsed.insert(row.id).inserted { collapsed.remove(row.id) }
                    }
                    .id(row.id)
                }
            }
            if !model.sessions.ended.isEmpty { ended }
        }
        .padding(.horizontal, BoardLayout.stripPadding)
        .padding(.vertical, Theme.Space.s4)
        .background(Theme.Look.Board.sheet, in: shape)
        .overlay { shape.strokeBorder(Theme.Look.Board.sheetRim, lineWidth: 1) }
    }

    private var header: some View {
        let ids = model.endable.map(\.id)
        let reason = actions.held ?? (ids.isEmpty ? model.sessions.endHelp ?? "Idle sessions are busy again" : nil)
        return HStack {
            if let words = reason ?? model.back { Text(words) }
            Spacer()
            BoardSheetButton(title: "End Idle Sessions…") { actions.end(ids, .idle) }
                .disabled(reason != nil)
                .help(reason ?? "End Idle Sessions…")
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.bottom, BoardLayout.gap)
    }

    private var ended: some View {
        VStack(alignment: .leading, spacing: BoardLayout.gap) {
            Text("ENDED").font(.scaled(.micro, .value)).accessibilityAddTraits(.isHeader)
            ForEach(model.sessions.ended) { row in
                HStack(spacing: Theme.Space.s1) {
                    Text(row.name).lineLimit(1).truncationMode(.middle).mayCutOff()
                    Text("· Ended \(row.when)").fixedSize()
                }
                .frame(minHeight: BoardLayout.rowButton)
            }
            if model.sessions.moreEnded > 0 { Text("+\(model.sessions.moreEnded) more ended") }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.top, BoardLayout.gap)
    }
}

/// The same three trailing columns for headings, repositories and their sessions.
private struct AgentsColumns: View {
    static let controls: CGFloat = 110
    let status: String
    let cpu: String
    let memory: String
    var heading = false
    var quiet = false

    var body: some View {
        HStack(spacing: BoardLayout.gap) {
            Text(status).frame(width: 174, alignment: .leading)
            Text(cpu).frame(width: 110, alignment: .trailing)
            Text(memory).frame(width: 86, alignment: .trailing)
        }
        .lineLimit(1)
        .foregroundStyle(heading || quiet ? Theme.Look.Board.caption : Theme.Look.Board.label)
    }
}

private struct AgentsRepoRow: View {
    let row: AgentsSessionRow
    let expanded: Bool
    let actions: AgentsTabActions
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius, style: .continuous)
        HStack(spacing: 0) {
            HStack(spacing: BoardLayout.gap) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.icon(.micro)).frame(width: BoardLayout.glyph)
                Image(systemName: "folder").font(.icon(.small))
                Text(row.name).font(.scaled(.label, .title)).lineLimit(1).truncationMode(.middle).mayCutOff()
                if let pill = row.pillText {
                    HStack(spacing: Theme.Space.s1) {
                        AgentsTabWarning()
                        Text(pill).font(.scaled(.caption, .value))
                    }
                    .fixedSize().foregroundStyle(Theme.Look.Board.warning)
                    .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1)
                    .background(Theme.Look.warningWash, in: Capsule())
                }
                Spacer(minLength: 0)
                AgentsColumns(status: row.tabWords, cpu: row.dimmed ? row.cpuIdleText : AgentsTabModel.cores(row.workingSessions),
                              memory: row.memory.tabText, quiet: row.dimmed)
            }
            .foregroundStyle(Theme.Look.Board.value)
            .padding(.leading, BoardLayout.sheetRowInset)
            .padding(.trailing, AgentsColumns.controls + BoardLayout.gap - BoardLayout.rowButton)
            .frame(height: BoardLayout.sheetRow)
            .contentShape(Rectangle())
            .statsActivatable(cornerRadius: Theme.Look.Board.rowRadius, action: toggle)
            .handCursor()
            .accessibilityElement(children: .combine)
            .accessibilityLabel(AgentsTabModel.spoken(row))
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .accessibilityAddTraits(.isButton)
            LookMenuButton(items: repoMenu, label: "More for \(row.name)", boxed: true, height: BoardLayout.rowButton)
                .frame(width: BoardLayout.rowButton).help("More for \(row.name)")
                .padding(.trailing, BoardLayout.sheetRowInset)
        }
        // A repo row is drawn as a tile (#2A2A2C), lighter than any sheet row's hover, so it takes a tile's hover: its rim lights.
        .background(Theme.Look.Board.tile, in: shape)
        .overlay { shape.strokeBorder(Theme.Look.Board.tileRimHover, lineWidth: 1).opacity(hovering ? 1 : 0) }
        .onHover { hovering = $0 }
        if expanded {
            let labels = AgentsTabModel.labels(row.sessions)
            ForEach(row.sessions) { session in
                sessionLine(session, label: labels[session.id] ?? session.label, working: row.workingSessions.contains { $0.id == session.id })
            }
        }
    }

    private var repoMenu: [LookMenuItem] {
        let ids = row.sessions.map(\.id)
        let idle = AgentsTabModel.endable(row.idleSessions).map(\.id)
        let folder = row.sessions.first?.directory != nil
        return [
            LookMenuItem(title: "Open Folder", enabled: folder) { actions.repo(.openFolder, ids) },
            LookMenuItem(title: "Copy Path", enabled: folder) { actions.repo(.copyPath, ids) },
            LookMenuItem(title: "End all \(idle.count) idle…", enabled: !idle.isEmpty && actions.held == nil) {
                actions.end(idle, .repo(row.name))
            },
        ]
    }

    private func sessionLine(_ session: AgentSession, label: String, working: Bool) -> some View {
        let line = AgentsSessionLine(session, working: working, idleSeconds: row.idleSeconds[session.id], lowerBound: row.lowerBound.contains(session.id))
        let allowed = !AgentsEnd.eligible([session]).isEmpty && actions.held == nil
        let canAct = allowed && (working || !AgentWork.isBusy(session))
        let menu = [
            LookMenuItem(title: "Force Quit…", enabled: allowed) { actions.session(.forceQuit, session) },
            LookMenuItem(title: "Open Folder", enabled: session.directory != nil) { actions.session(.openFolder, session) },
            LookMenuItem(title: "Copy Path", enabled: session.directory != nil) { actions.session(.copyPath, session) },
        ]
        return HStack(spacing: BoardLayout.gap) {
            ToolLogo(tool: session.tool, size: BoardLayout.glyph)
                .accessibilityLabel(session.tool.displayName)
            Text(label).lineLimit(1).truncationMode(.middle).mayCutOff()
                .foregroundStyle(Theme.Look.Board.label).frame(maxWidth: .infinity, alignment: .leading)
            AgentsColumns(status: line.state, cpu: working ? AgentsTabModel.cores([session]) : line.figure, memory: line.memory.tabText, quiet: !working)
            HStack(spacing: BoardLayout.gap) {
                BoardRowButton(title: working ? "Quit…" : "End…") {
                    if working { actions.session(.quit, session) } else { actions.end([session.id], .session) }
                }
                .disabled(!canAct)
                .help(canAct ? (working ? "Quit…" : "End…") : actions.held ?? (allowed ? "Session is busy again" : "This session cannot be ended"))
                LookMenuButton(items: menu, label: "More for \(label)", boxed: true, height: BoardLayout.rowButton)
                    .help("More for \(label)")
            }
            .frame(width: AgentsColumns.controls, alignment: .trailing)
        }
        .padding(.leading, BoardLayout.sheetRowInset + 2 * (BoardLayout.glyph + BoardLayout.gap))
        .padding(.trailing, BoardLayout.sheetRowInset)
        .frame(height: BoardLayout.sheetItemRow)
    }
}

/// D137 is the board's single exception to the line triangle.
struct AgentsTabWarning: View {
    var body: some View {
        Image(systemName: "exclamationmark.triangle.fill").font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
    }
}

struct AgentsLimitPopover: View {
    let limit: BoardAgents.Limit
    var close: () -> Void = {}
    var act: (AgentLimitTile.Action) -> Void = { _ in }
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: BoardLayout.Popover.gap) {
            HStack(spacing: Theme.Space.s2) {
                ToolLogo(tool: limit.tool, size: TypeScale.Icon.medium.rawValue * TypeScale.factor).accessibilityHidden(true)
                Text(limit.tool.displayName).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.Board.value)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                BoardSheetButton(symbol: "xmark", label: "Close", size: BoardLayout.Popover.close, action: close)
            }
            Text(limit.offerHidesHints.map { AgentsTabCopy.offer(hidesHints: $0) } ?? limit.explanation)
                .fixedSize(horizontal: false, vertical: true)
            if let note = limit.note { Text(note).fixedSize(horizontal: false, vertical: true) }
            if limit.tool == .claudeCode {
                if limit.removable {
                    Text(ClaudeLimitsSwitch.note).font(.scaled(.caption)).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: Theme.Space.s2) {
                    if limit.offerHidesHints != nil {
                        BoardPopoverButton(title: "Not now", filled: false) { choose(.notNow) }
                        BoardPopoverButton(title: "Show Claude limits", filled: true) { choose(.turnOn) }
                    } else {
                        // A server reading can exist with no status-line step. Only Settings owns the network switch (S11).
                        BoardPopoverButton(title: AgentsTabCopy.settings, filled: false) {
                            close()
                            SettingsRoute.shared.section = .agents
                            openSettings()
                        }
                        if limit.removable {
                            BoardPopoverButton(title: AgentsTabCopy.turnOff, filled: false) { choose(.turnOff) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label)
        .padding(BoardLayout.Popover.inset)
        .frame(width: BoardLayout.Popover.width, alignment: .leading)
        .background(Theme.Look.Board.popover)
        .environment(\.colorScheme, .dark)
    }

    private func choose(_ action: AgentLimitTile.Action) {
        close()
        act(action)
    }
}
