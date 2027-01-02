import SwiftUI
import TinyEngine

/// The Agents sheet (track C item 4; D124 to D139, drawn as a sheet since the owner chose one on 2026-12-18): the tool sheets' header, then
/// the limit windows and the sessions by repo. The AGENTS strip's Sessions tile, Search and the menu bar open it as a new
/// trail; a session's landing opens its repo. A session line opens the session's popover under itself (D127, D133, item 5).
struct AgentsSheetHost: View {
    let state: AppState
    @State private var held = AgentsHeldOrder()
    @State private var collapsed = Set<String>()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            BoardSheetFrame(close: close) {
                let inputs = state.agentsBoardInputs(held: held, locked: false, now: context.date)
                let model = AgentsSheetModel(inputs)
                let ids = model.sessions.repos.map(\.id)
                VStack(spacing: 0) {
                    AgentsSheetHeader(caption: model.caption, close: close, settings: settings,
                                      trail: state.boardCrumb(now: context.date), trailBack: { state.boardBack(steps: $0) })
                    BoardScroll(padding: BoardLayout.sheetInset) { width, proxy in
                        AgentsSheetView(model: model, width: width, collapsed: $collapsed, actions: .live(state),
                                        sessionPopover: { session, label, close in
                                            AnyView(BoardSessionPopoverHost(state: state, id: session.id, label: label, close: close))
                                        })
                            .onChange(of: ids, initial: true) { _, ids in
                                held = held.extended(with: ids)
                                if inputs.sessions != nil { collapsed.formIntersection(ids) }
                                land(inputs, proxy: proxy)
                            }
                            .onChange(of: state.statsOpenRequest, initial: true) { land(inputs, proxy: proxy) }
                            .onChange(of: state.agentsOpening, initial: true) { land(inputs, proxy: proxy) }
                            .onChange(of: inputs.sessions == nil) { land(inputs, proxy: proxy) }
                    }
                }
            }
        }
        .onDisappear {
            state.takeStatsOpenRequest(for: .agents)
            state.agentsOpening = nil
        }
    }

    private func close() { state.boardSheet = nil }

    private func settings() { state.showSettings(.agents) }

    private func land(_ inputs: AgentsBoardInputs, proxy: ScrollViewProxy) {
        if case .limits? = state.agentsOpening {
            proxy.scrollTo(AgentsSheetView.top, anchor: .top)
            state.agentsOpening = nil
        }
        guard let live = inputs.sessions else { return }
        let board = AgentsBoardModel(inputs)
        if let request = state.takeStatsOpenRequest(for: .agents), case .repo(let id) = board.landing(for: request.item) {
            reveal(id, proxy: proxy)
        }
        if let opening = state.agentsOpening {
            if case .open(.repo(let id)) = board.step(for: opening, sessions: live) { reveal(id, proxy: proxy) }
            state.agentsOpening = nil
        }
    }

    private func reveal(_ id: String, proxy: ScrollViewProxy) {
        collapsed.remove(id)
        proxy.scrollTo(id, anchor: .top)
    }
}

/// The tool sheets' header (D90): `Agents` over its sessions' count, the `⋯` with Agents Settings…, and Close with Esc. Nothing scans,
/// so there is no Scan Again; the crumb names the sheets it was opened from (D158).
struct AgentsSheetHeader: View {
    let caption: String
    let close: () -> Void
    var settings: () -> Void = {}
    var trail: [BoardCrumbStep] = []
    var trailBack: (Int) -> Void = { _ in }

    var body: some View {
        BoardToolHeader(title: AgentsSheetCopy.title, caption: caption, offersScan: false, scanAgain: Self.noScan, stop: Self.noScan, close: close,
                        trail: trail, trailBack: trailBack) {
            LookMenuButton(items: [LookMenuItem(title: AgentsSheetCopy.settings, action: settings)], label: "More", boxed: true,
                           height: BoardLayout.sheetButton).help("More")
        }
    }

    /// The sheet reads what the window samples and scans nothing: the header's scan controls are never drawn.
    private static func noScan() {}
}

struct AgentsSheetActions {
    var end: ([String], AgentsEndScope) -> Void = { _, _ in }
    var session: (PopoverAction, AgentSession) -> Void = { _, _ in }
    var repo: (PopoverAction, [String]) -> Void = { _, _ in }
    var limits: (AgentLimitTile.Action) -> Void = { _ in }
    /// Opens Settings › Agents.
    var settings: () -> Void = {}
    /// Quit… on what ended sessions left running.
    var quitLeft: ([ProcessIdentity]) -> Void = { _ in }
    var held: String?

    @MainActor static func live(_ state: AppState) -> Self {
        Self(end: { state.endOnAgentsSheet($0, scope: $1) },
             session: { state.actOnAgentsSheet($0, session: $1) },
             repo: { state.performAgents($0, repo: $1) },
             limits: { state.changeBoardLimits($0) }, settings: { state.showSettings(.agents) },
             quitLeft: { state.quitLeftBehind($0) }, held: state.actions.blocker?.text)
    }
}

struct AgentsSheetView: View {
    /// A session line's popover (D127): the session, the name its line shows, and how to close it. Nil in a scene that
    /// opens none.
    typealias SessionPopover = (AgentSession, String, _ close: @escaping () -> Void) -> AnyView

    static let top = "agents-sheet-strip"
    let model: AgentsSheetModel
    let width: CGFloat
    @Binding var collapsed: Set<String>
    var actions = AgentsSheetActions()
    /// A scene's open popover: the limit tile it hangs from.
    var inline: String?
    var sessionPopover: SessionPopover?
    /// A scene's open session popover: the session whose line it hangs from, which shows as under the pointer.
    var inlineSession: String?
    /// A scene's line of what was left running, drawn as under the pointer.
    var inlineLeft: ProcessIdentity?
    @State private var shown: String?
    /// Off while Settings stands over the board: a popover is a window of its own and would stay above it.
    @Environment(\.isEnabled) private var enabled
    /// The session whose popover is open; one at a time across the repos.
    @State private var shownSession: String?

    var body: some View {
        // The sheet's width: the LIMITS strip keeps the panel's leading edge however few tiles it holds (owner, 2026-12-18), and wraps
        // inside itself when its windows pass the sheet's width.
        let tiles = model.limitTiles
        VStack(alignment: .leading, spacing: BoardLayout.stripGap) {
            if let left = model.left {
                LeftBehindView(model: left, held: actions.held, quit: actions.quitLeft, pointed: inlineLeft)
            }
            if !tiles.isEmpty {
                BoardStrip(label: AgentsSheetCopy.limits) {
                    let columns = AgentsSheetModel.columns(width: width)
                    VStack(alignment: .leading, spacing: BoardLayout.gap) {
                        ForEach(Array(stride(from: 0, to: tiles.count, by: columns)), id: \.self) { start in
                            HStack(spacing: BoardLayout.gap) {
                                ForEach(tiles.dropFirst(start).prefix(columns)) { tile in
                                    if let limit = tile.limit {
                                        BoardTile(content: tile, open: { shown = tile.id }, selected: shown == tile.id || inline == tile.id)
                                            .popover(isPresented: presented(tile.id), arrowEdge: .bottom) {
                                                AgentsLimitPopover(limit: limit, close: { shown = nil }, act: actions.limits,
                                                                   settings: actions.settings)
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
                .onChange(of: tiles.map(\.id)) { _, ids in
                    if let shown, !ids.contains(shown) { self.shown = nil }
                }
            }
            VStack(alignment: .leading, spacing: BoardLayout.labelGap) {
                Text("SESSIONS").font(.scaled(.caption, .value))
                    .tracking(TypeScale.Step.caption.points * BoardLayout.labelTracking)
                    .padding(.leading, BoardLayout.stripPadding).accessibilityAddTraits(.isHeader)
                panel
            }
        }
        .frame(width: width, alignment: .leading)
        .font(.scaled(.label))
        .foregroundStyle(Theme.Look.Board.caption)
        .onChange(of: enabled) { _, on in
            guard !on else { return }
            shown = nil
            shownSession = nil
        }
    }

    private func presented(_ id: String) -> Binding<Bool> {
        Binding(get: { shown == id }, set: { if !$0, shown == id { shown = nil } })
    }

    private var panel: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.stripRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            if let empty = model.empty {
                HStack {
                    Text(empty)
                    if model.off {
                        BoardSheetButton(title: AgentsSheetCopy.settings, action: actions.settings)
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
                    AgentsRepoRow(row: row, expanded: !collapsed.contains(row.id), actions: actions, popover: sessionPopover,
                                  shownSession: $shownSession, inlineSession: inlineSession) {
                        if !collapsed.insert(row.id).inserted { collapsed.remove(row.id) }
                    }
                    .id(row.id)
                }
            }
            if !model.sessions.ended.isEmpty { ended }
        }
        .font(.scaled(.body))
        .padding(.horizontal, BoardLayout.stripPadding)
        .padding(.vertical, Theme.Space.s3)
        .lookSurface(.board(.inset), in: shape)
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
        .padding(.bottom, Theme.Space.s2)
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
            // Sized for the 760 pt sheet: `2 working, 12 idle`, `idle 2h 05m` and `1010 MB` fit, and a repo's name keeps about 160 pt.
            Text(status).frame(width: 140, alignment: .leading)
            Text(cpu).frame(width: 90, alignment: .trailing)
            Text(memory).frame(width: 70, alignment: .trailing)
        }
        .lineLimit(1)
        .foregroundStyle(heading || quiet ? Theme.Look.Board.caption : Theme.Look.Board.label)
    }
}

private struct AgentsRepoRow: View {
    let row: AgentsSessionRow
    let expanded: Bool
    let actions: AgentsSheetActions
    let popover: AgentsSheetView.SessionPopover?
    @Binding var shownSession: String?
    let inlineSession: String?
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius, style: .continuous)
        HStack(spacing: 0) {
            HStack(spacing: BoardLayout.gap) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.icon(.micro)).frame(width: BoardLayout.glyph)
                Image(systemName: "folder").font(.icon(.small))
                // The name over its warning, as a tool sheet's row puts a reason under its name: the sheet has no room for a pill beside it.
                VStack(alignment: .leading, spacing: BoardLayout.sheetRowLine) {
                    Text(row.name).font(.scaled(.body, .title)).lineLimit(1).truncationMode(.middle).mayCutOff()
                    if let pill = row.pillText {
                        HStack(spacing: Theme.Space.s1) {
                            AgentsSheetWarning()
                            Text(pill).font(.scaled(.caption, .value)).lineLimit(1)
                        }
                        .foregroundStyle(Theme.Look.Board.warning)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                AgentsColumns(status: row.sheetWords, cpu: row.dimmed ? row.cpuIdleText : AgentsSheetModel.cores(row.workingSessions),
                              memory: row.memory.sheetText, quiet: row.dimmed)
            }
            .foregroundStyle(Theme.Look.Board.value)
            .padding(.leading, BoardLayout.sheetRowInset)
            .padding(.trailing, AgentsColumns.controls + BoardLayout.gap - BoardLayout.rowButton)
            // A repo with a warning is as tall as its two lines.
            .padding(.vertical, Theme.Space.s1)
            .frame(minHeight: BoardLayout.sheetRow)
            .contentShape(Rectangle())
            .statsActivatable(cornerRadius: Theme.Look.Board.rowRadius, onDoubleClick: {}, action: toggle)
            .handCursor()
            .accessibilityElement(children: .combine)
            .accessibilityLabel(AgentsSheetModel.spoken(row))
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
        .padding(.top, Theme.Space.s1)
        if expanded {
            let labels = AgentsSheetModel.labels(row.sessions)
            ForEach(row.sessions) { session in
                sessionLine(session, label: labels[session.id] ?? session.label, working: row.workingSessions.contains { $0.id == session.id })
            }
        }
    }

    private var repoMenu: [LookMenuItem] {
        let ids = row.sessions.map(\.id)
        let idle = AgentsSheetModel.endable(row.idleSessions).map(\.id)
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
        return AgentsSessionLineView(session: session, label: label, popover: popover, shown: $shownSession, inline: inlineSession == session.id) {
            ToolLogo(tool: session.tool, size: BoardLayout.glyph)
                .accessibilityLabel(session.tool.displayName)
            Text(label).lineLimit(1).truncationMode(.middle).mayCutOff()
                .foregroundStyle(Theme.Look.Board.label).frame(maxWidth: .infinity, alignment: .leading)
            AgentsColumns(status: line.state, cpu: working ? AgentsSheetModel.cores([session]) : line.figure, memory: line.memory.sheetText, quiet: !working)
        } controls: {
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
    }
}

/// A session line (D133): no fill and no chevron, its End… or Quit… and `⋯` at its end. A click on the line (or Return and Space with
/// keyboard focus) opens the session's popover under it (D127), the line lit as a sheet row under the pointer while the popover is open,
/// as a tile shows its ring; the controls keep their own clicks.
private struct AgentsSessionLineView<Info: View, Controls: View>: View {
    let session: AgentSession
    let label: String
    let popover: AgentsSheetView.SessionPopover?
    @Binding var shown: String?
    /// A scene's open popover hangs from this line.
    let inline: Bool
    @ViewBuilder let info: () -> Info
    @ViewBuilder let controls: () -> Controls
    @State private var hovering = false

    var body: some View {
        let open = shown == session.id || inline
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius, style: .continuous)
        HStack(spacing: BoardLayout.gap) {
            clickable(HStack(spacing: BoardLayout.gap) { info() }
                .padding(.leading, BoardLayout.sheetRowInset)
                .frame(maxHeight: .infinity))
            controls()
        }
        .padding(.trailing, BoardLayout.sheetRowInset)
        .frame(height: BoardLayout.sheetItemRow)
        .background(popover != nil && (open || hovering) ? Theme.Look.Board.rowHover : Color.clear, in: shape)
        .onHover { hovering = $0 }
        .popover(isPresented: presented, arrowEdge: .bottom) { popover?(session, label) { shown = nil } }
        .anchorPreference(key: BoardPopoverAnchor.self, value: .bounds) { inline ? $0 : nil }
        .padding(.leading, BoardLayout.sheetNestedIndent)
    }

    @ViewBuilder private func clickable(_ content: some View) -> some View {
        if popover != nil {
            content
                .contentShape(Rectangle())
                .statsActivatable(cornerRadius: Theme.Look.Board.rowRadius) { shown = shown == session.id ? nil : session.id }
                .handCursor()
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Shows the session's details")
        } else {
            content
        }
    }

    private var presented: Binding<Bool> {
        Binding(get: { popover != nil && shown == session.id }, set: { if !$0, shown == session.id { shown = nil } })
    }
}

/// D137 is the board's single exception to the line triangle.
struct AgentsSheetWarning: View {
    @Environment(\.boardTileSize) private var size

    var body: some View {
        Image(systemName: "exclamationmark.triangle.fill").font(.icon(.micro, by: size.scale)).foregroundStyle(Theme.Look.Board.warning)
    }
}

struct AgentsLimitPopover: View {
    let limit: BoardAgents.Limit
    var close: () -> Void = {}
    var act: (AgentLimitTile.Action) -> Void = { _ in }
    /// As `AgentsSheetActions.settings`.
    var settings: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: BoardLayout.Popover.gap) {
            HStack(spacing: Theme.Space.s2) {
                ToolLogo(tool: limit.tool, size: TypeScale.Icon.medium.rawValue * TypeScale.factor).accessibilityHidden(true)
                Text(limit.tool.displayName).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.Board.value)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                BoardSheetButton(symbol: "xmark", label: "Close", size: BoardLayout.Popover.close, action: close)
            }
            Text(limit.offerHidesHints.map { AgentsSheetCopy.offer(hidesHints: $0) } ?? limit.explanation)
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
                        BoardPopoverButton(title: AgentsSheetCopy.settings, filled: false) {
                            close()
                            settings()
                        }
                        if limit.removable {
                            BoardPopoverButton(title: AgentsSheetCopy.turnOff, filled: false) { choose(.turnOff) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label)
        .padding(BoardLayout.Popover.inset)
        .frame(width: BoardLayout.Popover.width, alignment: .leading)
        .lookSurface(.board(.popover))
        .environment(\.colorScheme, .dark)
    }

    private func choose(_ action: AgentLimitTile.Action) {
        close()
        act(action)
    }
}
