import SwiftUI

// The widget board's window (spec 2026-12-13-widget-board, build steps 1 and 2): the top bar and the five strips, the app's only main
// window. A tile whose sheet is not built yet says so with a toast (D68).
//
// Public API
//   BoardWindow(state:)      the board on the window's live state: what `ProcessesView` draws
//   BoardView(content:...)   the board itself, from plain values, so a scene draws what the window draws
//   BoardContent             the five strips and the chip

/// Everything the board shows, derived from plain values (`BoardSystem`, `BoardClean`, `BoardTools`, `BoardApps`, `BoardAgents`).
struct BoardContent: Equatable {
    var system: BoardSystem
    var clean: BoardClean
    var tools: BoardTools
    var apps: BoardApps
    var agents: BoardAgents
    /// The top bar's warning chip (D45); nil when no alert stands.
    var chip: String?
    /// A scene's open popover, drawn in place under its tile (an in-process render draws no popover window); nil in the window.
    var shown: BoardShownPopover? = nil
}

/// A popover a scene shows open: the tile it hangs from, what it shows, and a row drawn as under the pointer.
struct BoardShownPopover: Equatable {
    enum Content: Equatable {
        case cpu(BoardCPUPopover)
        case memory(BoardMemoryPopover)
        /// Smart Clean's first-scan Full Disk Access question (D32).
        case scanAsk
        /// A failed or unavailable tile's reason (D150, D151).
        case reason(BoardReason)
        /// An AGENTS session tile's popover (D127).
        case session(BoardSessionPopover)
    }

    let tile: String
    let content: Content
    var pointedRow: String?
}

/// The board on the window's state. Each strip lives in its own host view so 1–2 s `systemUsage` ticks redraw only SYSTEM and AGENTS,
/// never recomputing Smart Clean, Tools, Apps or the top bar; `TimelineView` clocks stay scoped to the strips that show scan ages.
struct BoardWindow: View {
    let state: AppState
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        BoardView(
            editor: state.boardEditor,
            // ⌘K waits while a sheet covers the board: Search would open over it.
            searchable: state.shows(.search) && state.boardSheet == nil,
            openSearch: { state.statsSearchOpen = true },
            topBar: { BoardTopBarHost(state: state, openChip: { open(.diskSheet) }, openSearch: { state.statsSearchOpen = true },
                                      openSettings: { openSettings() }) },
            system: { BoardSystemHost(state: state, open: open) },
            clean: { BoardCleanHost(state: state, open: open) },
            toolsAndApps: { BoardToolsAndAppsHost(state: state, open: open) },
            agents: { BoardAgentsHost(state: state, open: open) },
            tray: { BoardTrayHost(state: state) }
        )
        // A sheet covers the board, dimmed behind it (D31). It enters on its own (`BoardSheetFrame`) and fades out as it closes, or as
        // another sheet takes its place (D74). The sheets it was opened from stay drawn behind it, hidden and inert, so Back finds each
        // where it was: its level, its open group, its scroll (D154).
        .overlay {
            ZStack {
                ForEach(state.boardTrail + (state.boardSheet.map { [$0] } ?? []), id: \.kind) { sheet in
                    let shown = sheet.kind == state.boardSheet?.kind
                    sheetHost(sheet)
                        .opacity(shown ? 1 : 0)
                        .allowsHitTesting(shown)
                        .disabled(!shown)
                        .accessibilityHidden(!shown)
                        .transition(BoardSheetMotion.transition)
                }
            }
            .animation(BoardSheetMotion.exit, value: state.boardSheet?.kind)
        }
        // ⌘R scans Smart Clean again once it has results (D67, Kept); an open sheet's own ⌘R takes the key while it shows.
        .background(BoardRescanKey(state: state))
        // Login Items load on their own, as Applications does (spec, inferred): one read-only read, never repeated here.
        .onAppear { state.loginItems.readIfNeeded() }
        // Edit Board closes when the window goes elsewhere: another page, a sheet, the first-scan question or a popover asked from outside.
        .onDisappear { state.boardEditor.done() }
        .onChange(of: state.boardSheet != nil || state.boardScanAsking || state.boardPopoverAsked != nil) { _, away in
            if away { state.boardEditor.done() }
        }
        // A popover asked from outside (a notification) whose tiles are all hidden has nothing to hang from: a toast says where they are.
        .onChange(of: state.boardPopoverAsked, initial: true) { _, kind in
            guard let kind, kind.tileKeys.allSatisfy(state.boardEditor.arrangement.hidden.contains) else { return }
            state.boardPopoverAsked = nil
            state.actions.post(kind.hiddenNotice)
        }
    }

    @ViewBuilder private func sheetHost(_ sheet: BoardSheet) -> some View {
        switch sheet {
        case .disk: BoardDiskSheetHost(state: state)
        case .review(let focus): BoardReviewSheetHost(state: state, focus: focus)
        case .result: BoardResultSheetHost(state: state)
        case .largeFiles: BoardLargeFilesSheetHost(state: state)
        case .duplicates: BoardDuplicatesSheetHost(state: state)
        case .projects: BoardProjectsSheetHost(state: state)
        case .docker: BoardDockerSheetHost(state: state)
        case .browsers: BoardBrowsersSheetHost(state: state)
        case .applications: BoardApplicationsSheetHost(state: state)
        case .processes(let measure): BoardProcessesSheetHost(state: state, measure: measure)
        case .agents: AgentsSheetHost(state: state)
        case .loginItems: BoardLoginItemsSheetHost(state: state)
        }
    }

    private func open(_ target: BoardTarget) {
        switch target {
        case .screen(.largeFiles): state.openLargeFiles()
        case .screen(let screen): state.screen = screen
        case .smartClean: state.openReviewSheet(.top)
        // The scan runs on the board (D32, D34); CLEAN's strip asks the first-scan question itself, before this.
        case .smartCleanScan: state.boardScanSmartClean()
        case .smartCleanStop:
            state.boardStopSmartClean()
            // The tile stops being a button while the run ends, so the press is said, not only drawn.
            if state.clean.runStopping { AccessibilityNotification.Announcement(PageCleanRunNotice.stopping).post() }
        case .cleanGroup(let id): state.openReviewSheet(.group(id))
        case .cleanMore: state.openReviewSheet(.more)
        // AGENTS' strip opens a session's popover itself (`BoardTileContent.sessionPopover`); a session target opened any other way
        // lands on the Agents sheet at the session's repo.
        case .session(let id):
            state.open(.item(.agents, .session(id, directory: state.agentSessions.first { $0.id == id }?.directory)))
        case .diskSheet: state.openDiskSheet()
        // SYSTEM's strip opens its popovers itself, under their tiles, as every strip opens a tile's reason popover (D150).
        case .popover, .reason: break
        }
    }
}

/// ⌘R on the board, in its own view: only it redraws when Smart Clean's status changes, not the board's root.
private struct BoardRescanKey: View {
    let state: AppState

    var body: some View {
        MenuShortcut(key: "r", disabled: !state.boardRescans, action: { state.boardScanSmartClean() })
    }
}

private struct BoardTopBarHost: View {
    let state: AppState
    let openChip: () -> Void
    let openSearch: () -> Void
    let openSettings: () -> Void

    var body: some View {
        let capacity = state.storage.diskCapacity ?? state.machine?.disk
        let chip = BoardChip.diskFull(used: capacity.flatMap(StorageState.usedBytes), total: capacity?.totalBytes,
                                      alertOn: state.alertsOn && state.settings.alertsNotifying.contains(.diskFull),
                                      level: state.settings.alertLevels[.diskFull])
        // Search waits while a sheet covers the board, in the menu as on ⌘K: it would open over the sheet. So does Edit Board.
        BoardTopBar(chip: chip, searchable: state.shows(.search) && state.boardSheet == nil, openChip: openChip, openSearch: openSearch,
                    openSettings: openSettings, edit: state.boardSheet == nil ? { state.boardEditor.begin() } : nil)
    }
}

private struct BoardSystemHost: View {
    let state: AppState
    let open: (BoardTarget) -> Void

    var body: some View {
        BoardSystemStrip(tiles: state.boardSystemTiles, open: open, asked: Bindable(state).boardPopoverAsked) { kind, close in
            let actions = BoardPopoverActions(
                close: close,
                // The Processes sheet on this popover's measure, as a new trail (D99, D154).
                showAll: {
                    close()
                    state.openProcessesSheet(kind)
                },
                activityMonitor: {
                    close()
                    LookActivityMonitor.open()
                },
                quit: { row in
                    close()
                    Task { _ = await BoardPopoverQuit.quit(row.id, groups: state.groups, actions: state.actions) }
                })
            switch kind {
            case .cpu: BoardCPUPopoverHost(state: state, actions: actions)
            case .memory: BoardMemoryPopoverHost(state: state, actions: actions)
            }
        }
    }
}

/// The CPU popover on the window's live readings: it redraws with each sample while it is open, and builds nothing while it is shut.
private struct BoardCPUPopoverHost: View {
    let state: AppState
    let actions: BoardPopoverActions

    var body: some View {
        let sessions = state.readsAgents ? state.agentSessions : []
        let rows = state.rankedCache.overviewRows(groupsVersion: state.groupsVersion, sessionsVersion: state.sessionsVersion,
                                                  groups: state.groups, sessions: sessions, cores: state.logicalCores)
        let lane = state.machine?.cpuLane(range: .hour) ?? (line: LookLine.empty, span: 0)
        let model = BoardCPUPopover(usage: state.systemUsage, sampling: state.sampledAt == nil && state.listError == nil, line: lane.line,
                                    span: lane.span, rows: BoardPopoverRow.top(rows, sessions: Set(sessions.map(\.usage.id))),
                                    waiting: state.unsampledWords, thermal: state.statsFacts.thermal.level)
        BoardCPUPopoverView(model: model, actions: actions)
    }
}

/// The Memory popover on the window's live readings (D22: Pressure opens it too).
private struct BoardMemoryPopoverHost: View {
    let state: AppState
    let actions: BoardPopoverActions

    var body: some View {
        let sessions = state.readsAgents ? state.agentSessions : []
        let rows = state.rankedCache.memoryRows(groupsVersion: state.groupsVersion, sessionsVersion: state.sessionsVersion,
                                                groups: state.groups, sessions: sessions, totalBytes: state.memoryTotalBytes)
        let model = BoardMemoryPopover(usage: state.systemUsage, sampling: state.sampledAt == nil && state.listError == nil,
                                       rows: BoardPopoverRow.top(rows, sessions: Set(sessions.map(\.usage.id))), waiting: state.unsampledWords)
        BoardMemoryPopoverView(model: model, actions: actions)
    }
}

private struct BoardCleanHost: View {
    let state: AppState
    let open: (BoardTarget) -> Void

    var body: some View {
        // A running Clean's level is paced by the clock (the meter's 1.2 s fill), so the strip reads it four times a second while it runs.
        TimelineView(.periodic(from: .now, by: state.clean.phase == .executing ? 0.25 : 60)) { context in
            BoardCleanStrip(tiles: state.boardClean(now: context.date).tiles, asking: Bindable(state).boardScanAsking, open: open) { close in
                BoardScanAskView(ask: ScanAccessAsk.of(state.permissions, pending: .boardSmartClean) { state.boardScanSmartClean() },
                                 blockedReason: state.clean.scanBlockedReason, close: close)
            } reason: { tile, close in
                BoardReasonHost(state: state, tile: tile, close: close)
            }
        }
    }
}

private struct BoardToolsAndAppsHost: View {
    let state: AppState
    let open: (BoardTarget) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            BoardToolsAndAppsRow(tools: state.boardToolTiles(now: context.date), apps: state.boardAppTiles, open: open) { tile, close in
                BoardReasonHost(state: state, tile: tile, close: close)
            }
        }
    }
}

private struct BoardAgentsHost: View {
    let state: AppState
    let open: (BoardTarget) -> Void

    var body: some View {
        BoardArranged(strip: .agents, tiles: state.boardAgentTiles) { tiles in
            BoardTilesStrip(label: BoardAgents.label, tiles: tiles, open: open) { tile, close in
                if let limit = tile.limit {
                    AgentsLimitPopover(limit: limit, close: close, act: { state.changeBoardLimits($0) })
                } else if let id = tile.sessionPopover {
                    // A session tile opens its popover under itself (D127).
                    BoardSessionPopoverHost(state: state, id: id, close: close)
                }
            }
        }
    }
}

/// A tile's reason popover on the window's live state (D150, D151): it reads the failure as it stands, so a scan started meanwhile leaves
/// nothing to say. Scan Again and Try Again run the tile's own scan or read in place; Review Last Scan opens the Review sheet.
private struct BoardReasonHost: View {
    let state: AppState
    let tile: BoardTileContent
    let close: () -> Void

    var body: some View {
        if let reason = state.boardReason(for: tile) {
            BoardReasonPopoverView(reason: reason, actions: BoardReasonPopoverView.Actions(
                close: close,
                retry: { state.boardRetry($0) },
                reviewLastScan: { state.openReviewSheet(.top) }))
        }
    }
}

/// The HIDDEN tray on the window's live tiles; built only while Edit Board is open.
private struct BoardTrayHost: View {
    let state: AppState

    var body: some View {
        BoardTray(tiles: [.system: state.boardSystemTiles, .tools: state.boardToolTiles(now: Date()),
                          .apps: state.boardAppTiles, .agents: state.boardAgentTiles], editor: state.boardEditor)
    }
}

extension BoardPopoverKind {
    var hiddenNotice: ActionNotice {
        let tiles = self == .cpu ? "CPU is hidden on the board. Show it" : "Memory and Pressure are hidden on the board. Show them"
        return ActionNotice(tone: .info, text: "\(tiles) again in Edit Board.")
    }

    /// The saved keys of the tiles this popover hangs from (D22: Pressure opens Memory's).
    var tileKeys: [String] {
        switch self {
        case .cpu: ["cpu"]
        case .memory: ["memory", "pressure"]
        }
    }
}

/// Each strip's tiles as derived from the window's state, before the board's layout: what a strip draws and what the HIDDEN tray holds.
extension AppState {
    fileprivate var boardSystemTiles: [BoardTileContent] {
        BoardSystem(usage: systemUsage, capacity: storage.diskCapacity ?? machine?.disk, sampling: sampledAt == nil && listError == nil,
                    awaitsDisk: awaitsDiskReading, swap: machine?.swapLine() ?? .empty).tiles
    }

    fileprivate func boardToolTiles(now: Date) -> [BoardTileContent] {
        let listed = NavigationSections.listed
        let hasTools = BoardLayout.toolScreens.contains { screen in
            listed.contains(screen) && (screen != .docker || DockerPageSwitch.isOn)
        }
        guard hasTools else { return [] }
        return BoardTools(listed: listed, found: boardToolsFound, docker: boardDocker,
                          dockerApp: BoardDockerSheet.iconBundleID(BoardDockerSheet.runtime(of: docker.phase)),
                          largeFilesFloor: largeFiles.filter.floorShort, now: now).tiles
    }

    fileprivate var boardDocker: BoardTools.Docker? {
        guard DockerPageSwitch.isOn else { return nil }
        return BoardDockerSheet.tile(docker)
    }

    fileprivate var boardAppTiles: [BoardTileContent] {
        let installed: BoardApps.Count = switch uninstall.listing {
        case .loaded(let apps): .count(apps.count)
        case .failed: .failed
        case .idle, .loading, .waiting: .reading
        }
        let updates: Int? = if case .loaded(let items) = cask.outdated { items.count } else { nil }
        let on: BoardApps.Count = switch loginItems.phase {
        case .loaded: .count(loginItems.rows.filter(\.on).count)
        case .reading: loginItems.readAt == nil ? .reading : .count(loginItems.rows.filter(\.on).count)
        case .idle: .reading
        case .failed: .failed
        }
        return BoardApps(installed: installed, updates: updates, loginItemsOn: on).tiles
    }

    fileprivate var boardAgentTiles: [BoardTileContent] {
        // Reading the sample's time redraws AGENTS with each sample: a limit's figures follow the clock.
        let now = sampledAt.map { _ in Date() } ?? Date()
        return BoardAgents(limits: readsAgents ? boardLimits(now: now) : [], sessions: readsAgents ? boardSessions : []).tiles
    }
}

/// The board: the top bar over the strips, centred in the window. TOOLS and APPS share a row (D16) and wrap strip by strip when the
/// window is too narrow for both (D42). Both the live window (`BoardWindow`, with isolated per-strip hosts) and snapshot scenes
/// (`init(content:)`) draw through this one layout.
struct BoardView<TopBar: View, System: View, Clean: View, ToolsAndApps: View, Agents: View, Tray: View>: View {
    /// The board's layout and Edit Board; nil draws the tiles as derived.
    let editor: BoardEditor?
    let searchable: Bool
    let openSearch: () -> Void
    @ViewBuilder let topBar: () -> TopBar
    @ViewBuilder let system: () -> System
    @ViewBuilder let clean: () -> Clean
    @ViewBuilder let toolsAndApps: () -> ToolsAndApps
    @ViewBuilder let agents: () -> Agents
    @ViewBuilder let tray: () -> Tray
    /// A scene's open popover, drawn over the strips under the tile it hangs from (`BoardPopoverAnchor`); nil in the window, where macOS
    /// draws the popover in its own window.
    var inlinePopover: AnyView? = nil

    var body: some View {
        VStack(spacing: 0) {
            if let editor, editor.editing {
                BoardEditTopBar(editor: editor)
            } else {
                topBar()
            }
            // The strips scroll only when the window is shorter than them: at the minimum width APPS wraps below TOOLS and the board
            // takes five rows (D42, D52). The top bar stays.
            BoardScroll(inlinePopover: inlinePopover) { _, _ in
                VStack(spacing: BoardLayout.stripGap) {
                    ForEach(editor?.arrangement.rowOrder ?? BoardRowID.allCases, id: \.self) { row in
                        switch row {
                        case .system: system()
                        case .clean: clean()
                        case .toolsAndApps: toolsAndApps()
                        case .agents: agents()
                        }
                    }
                    if editor?.editing == true { tray() }
                }
                .frame(maxWidth: .infinity)
                .boardArrowKeys()
            }
            // The scroll's edge cut the top strip's shadow into a hard line under the top bar. Its top padding fades in instead, so the
            // shadow, and a strip scrolled under the bar, soften there; the strips' labels start below the fade.
            .mask {
                VStack(spacing: 0) {
                    // A mask reads only alpha: the window's own token, from none of it to all of it.
                    LinearGradient(colors: [Theme.Look.Board.window.opacity(0), Theme.Look.Board.window], startPoint: .top, endPoint: .bottom)
                        .frame(height: BoardLayout.stripGap)
                    Rectangle()
                }
            }
        }
        .background(Theme.Look.Board.window)
        // ⌘K opens Search from anywhere on the board (D23); the `…` menu shows the key.
        .background(MenuShortcut(key: "k", disabled: !searchable || editor?.editing == true, action: openSearch))
        .environment(\.boardEditor, editor)
    }
}

/// A vertical scroll with the scenes' popover layer (`BoardPopoverAnchor`): the board's strips, and the Agents sheet's limits and sessions.
/// `content` gets the width inside the padding and the scroll's proxy.
struct BoardScroll<Content: View>: View {
    var inlinePopover: AnyView? = nil
    var padding = BoardLayout.stripGap
    @ViewBuilder let content: (CGFloat, ScrollViewProxy) -> Content

    var body: some View {
        GeometryReader { window in
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    content(window.size.width - 2 * padding, proxy)
                        .overlayPreferenceValue(BoardPopoverAnchor.self, alignment: .topLeading) { anchor in
                            if let anchor, let inlinePopover {
                                GeometryReader { geometry in
                                    let tile = geometry[anchor]
                                    let shift = BoardInlinePopover<EmptyView>.shift(tileMidX: geometry.frame(in: .global).minX + tile.midX)
                                    BoardInlinePopover(arrowShift: -shift) { inlinePopover }
                                        .offset(x: tile.midX - BoardLayout.Popover.width / 2 + shift, y: tile.maxY + BoardLayout.Popover.below)
                                }
                            }
                        }
                        .padding(padding)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }
}

extension BoardView where TopBar == AnyView, System == AnyView, Clean == AnyView, ToolsAndApps == AnyView, Agents == AnyView,
                          Tray == AnyView {
    /// Snapshot and plain-value entry point: draws all five strips from one `BoardContent` value.
    init(content: BoardContent, editor: BoardEditor? = nil, searchable: Bool = true, open: @escaping (BoardTarget) -> Void = { _ in },
         openSearch: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.editor = editor
        self.searchable = searchable
        tray = {
            guard let editor else { return AnyView(EmptyView()) }
            return AnyView(BoardTray(tiles: [.system: content.system.tiles, .tools: content.tools.tiles, .apps: content.apps.tiles,
                                             .agents: content.agents.tiles], editor: editor))
        }
        self.openSearch = openSearch
        topBar = { AnyView(BoardTopBar(chip: content.chip, searchable: searchable, openChip: { open(.diskSheet) },
                                       openSearch: openSearch, openSettings: openSettings, edit: editor.map { editor in { editor.begin() } })) }
        system = {
            AnyView(BoardSystemStrip(tiles: content.system.tiles, open: open, inline: content.shown?.tile) { _, _ in EmptyView() })
        }
        inlinePopover = content.shown.map { shown in
            switch shown.content {
            case .cpu(let model): AnyView(BoardCPUPopoverView(model: model, pointedRow: shown.pointedRow))
            case .memory(let model): AnyView(BoardMemoryPopoverView(model: model, pointedRow: shown.pointedRow))
            case .scanAsk: AnyView(BoardScanAskView())
            case .reason(let reason): AnyView(BoardReasonPopoverView(reason: reason))
            case .session(let model): AnyView(BoardSessionPopoverView(model: model, pointedRow: shown.pointedRow))
            }
        }
        clean = {
            AnyView(BoardCleanStrip(tiles: content.clean.tiles, asking: .constant(false), open: open, inline: content.shown?.tile) { _ in
                EmptyView()
            } reason: { _, _ in EmptyView() })
        }
        let inline = content.shown?.tile
        toolsAndApps = {
            AnyView(BoardToolsAndAppsRow(tools: content.tools.tiles, apps: content.apps.tiles, open: open, inline: inline) { _, _ in
                EmptyView()
            })
        }
        agents = {
            AnyView(BoardArranged(strip: .agents, tiles: content.agents.tiles) { tiles in
                BoardTilesStrip(label: BoardAgents.label, tiles: tiles, open: open, inline: inline) { _, _ in EmptyView() }
            })
        }
    }
}

private struct BoardToolsAndAppsRow<Reason: View>: View {
    let tools: [BoardTileContent]
    let apps: [BoardTileContent]
    let open: (BoardTarget) -> Void
    /// A scene's open popover: the tile it hangs from.
    var inline: String? = nil
    @ViewBuilder let reason: (BoardTileContent, _ close: @escaping () -> Void) -> Reason
    @Environment(\.boardEditor) private var editor

    var body: some View {
        let editing = editor?.editing == true
        let shows: ([BoardTileContent], BoardStripID) -> Bool = { tiles, strip in
            !(editor?.arrangement.arranged(tiles, in: strip).shown ?? tiles).isEmpty
        }
        // With every tile of both strips hidden the row takes no room, not even a gap.
        if editing || shows(tools, .tools) || shows(apps, .apps) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: BoardLayout.stripGap) { strips }
                VStack(spacing: BoardLayout.stripGap) { strips }
            }
        }
    }

    @ViewBuilder private var strips: some View {
        if !tools.isEmpty {
            BoardArranged(strip: .tools, tiles: tools) { tiles in
                BoardTilesStrip(label: BoardTools.label, tiles: tiles, open: open, inline: inline, reason: reason)
            }
        }
        BoardArranged(strip: .apps, tiles: apps, arrows: tools.isEmpty) { tiles in
            BoardTilesStrip(label: BoardApps.label, tiles: tiles, open: open, inline: inline, reason: reason)
        }
    }
}

/// TOOLS, APPS and AGENTS: a tile opens what it holds through `open`, and a failed or unavailable tile its reason popover under it, the
/// board not dimmed, the tile showing the selected ring (D150; D27's recipe); so do a limit tile (D136) and a session tile (D127).
private struct BoardTilesStrip<Reason: View>: View {
    let label: String
    let tiles: [BoardTileContent]
    let open: (BoardTarget) -> Void
    /// A scene's open popover: the tile it hangs from.
    var inline: String? = nil
    @ViewBuilder let reason: (BoardTileContent, _ close: @escaping () -> Void) -> Reason
    @State private var shown: String?

    var body: some View {
        BoardStrip(label: label) {
            ForEach(tiles) { tile in
                if tile.opensPopover {
                    BoardTile(content: tile, open: { shown = shown == tile.id ? nil : tile.id }, selected: shown == tile.id || inline == tile.id)
                        .popover(isPresented: presented(tile), arrowEdge: .bottom) { reason(tile) { shown = nil } }
                        .anchorPreference(key: BoardPopoverAnchor.self, value: .bounds) { inline == tile.id ? $0 : nil }
                } else {
                    BoardTile(content: tile, open: tile.target.map { target in { open(target) } })
                        .anchorPreference(key: BoardPopoverAnchor.self, value: .bounds) { inline == tile.id ? $0 : nil }
                }
            }
        }
        // A tile that no longer fails forgets its open reason, so a later failure never reopens it by itself; a session that left the
        // strip (ended, or no longer among the busiest) forgets its popover.
        .onChange(of: tiles) { _, now in
            if let open = shown, !now.contains(where: { $0.id == open && $0.opensPopover }) {
                shown = nil
            }
        }
    }

    /// Open while its tile still fails: a scan or a read started elsewhere closes it, as the Develop menu turning the session popover off does.
    private func presented(_ tile: BoardTileContent) -> Binding<Bool> {
        Binding(get: { shown == tile.id && tile.opensPopover }, set: { if !$0, shown == tile.id { shown = nil } })
    }
}

/// CLEAN (D13, D32, D151): Smart Clean's tile carries one popover, under it with the board not dimmed (D27), the tile showing the selected
/// ring: the first-scan Full Disk Access question, which `AppState.boardScanSmartClean` opens from the tile's `Scan this Mac` or another way
/// in (the Review sheet's Scan Again, the reason's Scan Again), or a failed scan's reason, which its click opens. One popover, so the
/// reason's Scan Again turns into the question in place where it stands. Every other tile opens through `open`.
private struct BoardCleanStrip<Popover: View, Reason: View>: View {
    let tiles: [BoardTileContent]
    /// The question is open (`AppState.boardScanAsking`).
    @Binding var asking: Bool
    let open: (BoardTarget) -> Void
    /// A scene's open popover: the tile it hangs from.
    var inline: String? = nil
    @ViewBuilder let popover: (_ close: @escaping () -> Void) -> Popover
    @ViewBuilder let reason: (BoardTileContent, _ close: @escaping () -> Void) -> Reason
    /// The failed scan's reason is open.
    @State private var explaining = false

    var body: some View {
        BoardArranged(strip: .clean, tiles: tiles) { tiles in
            BoardStrip(label: BoardClean.label) {
                ForEach(tiles) { tile in
                    if tile.id == "smart-clean" {
                        let opens: (() -> Void)? = tile.target == .reason ? { explaining.toggle() } : tile.target.map { target in { open(target) } }
                        BoardTile(content: tile, open: opens, selected: asking || explaining || inline == tile.id)
                            .popover(isPresented: presented(tile), arrowEdge: .bottom) {
                                if asking {
                                    // The question replaced the reason (Scan Again asked it): closing it closes both, never the reason again.
                                    popover {
                                        asking = false
                                        explaining = false
                                    }
                                } else {
                                    reason(tile) { explaining = false }
                                }
                            }
                            .anchorPreference(key: BoardPopoverAnchor.self, value: .bounds) { inline == tile.id ? $0 : nil }
                    } else {
                        BoardTile(content: tile, open: tile.target.map { target in { open(target) } })
                    }
                }
            }
        }
        // A scan that no longer fails forgets its open reason, so a later failure never reopens it by itself.
        .onChange(of: tiles.first?.target) { _, now in
            if now != .reason { explaining = false }
        }
    }

    /// The question, or the reason while the tile still fails.
    private func presented(_ tile: BoardTileContent) -> Binding<Bool> {
        Binding(get: { asking || (explaining && tile.target == .reason) }, set: { if !$0 { asking = false; explaining = false } })
    }
}

/// SYSTEM (D13): CPU, Memory and Pressure open their popover under the tile they hang from, with an arrow, the board not dimmed; Esc, a
/// click outside or the close button shuts it, and a second click on its tile too (D22, D27). The tile shows the selected ring while its
/// popover is open. The startup disk opens its page. A popover asked from outside the board (`AppState.boardPopoverAsked`: a toast, a
/// notification, the menu bar popover's tile) opens under its tile as a click would.
private struct BoardSystemStrip<Popover: View>: View {
    let tiles: [BoardTileContent]
    let open: (BoardTarget) -> Void
    var asked: Binding<BoardPopoverKind?> = .constant(nil)
    /// A scene's open popover: the tile it hangs from, which shows the selected ring and hands its bounds to `BoardView`.
    var inline: String? = nil
    @ViewBuilder let popover: (BoardPopoverKind, _ close: @escaping () -> Void) -> Popover
    @State private var shown: String?

    var body: some View {
        BoardArranged(strip: .system, tiles: tiles) { tiles in
            BoardStrip(label: BoardSystem.label) {
                ForEach(tiles) { tile in
                    if case .popover(let kind)? = tile.target {
                        BoardTile(content: tile, open: { shown = shown == tile.id ? nil : tile.id }, selected: shown == tile.id || inline == tile.id)
                            .popover(isPresented: presented(tile.id), arrowEdge: .bottom) { popover(kind) { shown = nil } }
                            .anchorPreference(key: BoardPopoverAnchor.self, value: .bounds) { inline == tile.id ? $0 : nil }
                    } else {
                        BoardTile(content: tile, open: tile.target.map { target in { open(target) } })
                    }
                }
            }
            .onChange(of: asked.wrappedValue, initial: true) { openAsked(in: tiles) }
        }
    }

    /// Opens the asked popover under the first of its tiles that is shown; with all of them hidden `BoardWindow` opens the page.
    private func openAsked(in shownTiles: [BoardTileContent]) {
        guard let kind = asked.wrappedValue, let tile = shownTiles.first(where: { $0.target == .popover(kind) }) else { return }
        asked.wrappedValue = nil
        shown = tile.id
    }

    private func presented(_ id: String) -> Binding<Bool> {
        Binding(get: { shown == id }, set: { if !$0, shown == id { shown = nil } })
    }
}

/// Where a scene's popover hangs: the bounds of the tile it opened from.
struct BoardPopoverAnchor: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// A scene's popover: what macOS's popover window draws around the panel, the rim, the shadow and the arrow, centred under its tile as
/// macOS centres it and moved right where it would cross the window's left edge (macOS keeps a popover on screen); the arrow stays on
/// the tile's middle. The panel's top sits `Popover.below` under the tile; the arrow rises into that gap.
private struct BoardInlinePopover<Content: View>: View {
    var arrowShift: CGFloat = 0
    @ViewBuilder let content: () -> Content

    /// How far right a popover centred on `tileMidX` moves to keep the board's inset from the window's left edge.
    static func shift(tileMidX: CGFloat) -> CGFloat {
        max(0, BoardLayout.Popover.inset - (tileMidX - BoardLayout.Popover.width / 2))
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.popoverRadius, style: .continuous)
        // On the sheet's own fill, as macOS's popover material is under the panel's 96%: the board does not show through.
        content()
            .background(Theme.Look.Board.sheet)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Theme.Look.Board.popoverRim, lineWidth: 1) }
            // The arrow is the panel's own fill with only its two sides in the rim: its base covers the panel's rim, so the arrow and
            // the panel read as one surface, as macOS draws it.
            .overlay(alignment: .top) {
                let half = BoardLayout.Popover.arrow * 2.squareRoot() / 2
                ZStack {
                    BoardPopoverArrow().fill(Theme.Look.Board.sheet)
                    BoardPopoverArrow().stroke(Theme.Look.Board.popoverRim, lineWidth: 1)
                }
                .frame(width: 2 * half, height: half + 1)
                .offset(x: arrowShift, y: -half)
            }
            .shadow(color: Theme.Look.Board.popoverShadow, radius: Theme.Look.Board.popoverShadowRadius, y: Theme.Look.Board.popoverShadowY)
            .fixedSize()
    }
}

/// A scene popover's arrow: its two sides from the base's ends to the apex, left open so a stroke draws no base; a fill closes it.
private struct BoardPopoverArrow: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }
    }
}

/// The top bar (D2 as amended on 2026-12-18, D3, D23, D45): the TinySift wordmark after the window's buttons, then the disk chip and the
/// round `…` with Edit Board, Search and Settings…. Agents is a sheet, not a segment: the bar has no `Board · Agents` control.
private struct BoardTopBar: View {
    let chip: String?
    let searchable: Bool
    let openChip: () -> Void
    let openSearch: () -> Void
    let openSettings: () -> Void
    /// Opens Edit Board; nil on a board with no editor (a scene of something else).
    var edit: (() -> Void)? = nil

    var body: some View {
        ZStack {
            LookWindowDragArea()
            HStack(spacing: Theme.Space.s3) {
                Text(verbatim: "TinySift").font(.scaled(.label, .title)).foregroundStyle(Theme.Look.Board.value)
                    .padding(.leading, BoardLayout.windowButtons)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let chip { BoardChipView(words: chip, open: openChip) }
                LookMenuButton(items: menu, label: "More", boxed: true, height: LookToolbarLayout.control)
                    .help("More")
                    .padding(.trailing, Theme.Space.s4)
            }
        }
        .frame(height: BoardLayout.topBar)
    }

    private var menu: [LookMenuItem] {
        [LookMenuItem(title: "Edit Board", enabled: edit != nil, action: { edit?() }),
         LookMenuItem(title: "Search", enabled: searchable, key: "k", action: openSearch),
         LookMenuItem(title: "Settings…", key: ",", action: openSettings)]
    }
}

/// The disk chip (D45): an orange dot and the alert's words on the app's warning wash. A click opens what the Startup disk tile opens.
private struct BoardChipView: View {
    let words: String
    let open: () -> Void
    /// Keyboard focus lightens the chip's edge, never its face, so its orange words keep 4.5:1 (`Board.focusRim`).
    @State private var focusShown = false

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            Circle().fill(Theme.Look.Board.warning).frame(width: BoardLayout.captionDot, height: BoardLayout.captionDot)
            Text(words).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.warning).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, Theme.Space.s3)
        .frame(height: LookToolbarLayout.control)
        // The app's warning pill's wash (`PopoverWarningPill`), no rim.
        .background(Theme.Look.warningWash, in: Capsule())
        .fixedSize()
        .statsActivatable(cornerRadius: LookToolbarLayout.control / 2, focusTint: .clear, focusShown: { focusShown = $0 }) { open() }
        .overlay { if focusShown { Capsule().strokeBorder(Theme.Look.Board.focusRim, lineWidth: 1).allowsHitTesting(false) } }
        .handCursor()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
        .accessibilityAddTraits(.isButton)
    }
}
