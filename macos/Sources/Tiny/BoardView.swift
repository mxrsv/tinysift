import SwiftUI

// The widget board's window (spec 2026-12-13-widget-board, build steps 1 and 2): the top bar and the six strips, the app's only main
// window. A tile whose sheet is not built yet says so with a toast (D68).
//
// Public API
//   BoardWindow(state:)      the board on the window's live state: what `ProcessesView` draws
//   BoardView(content:...)   the board itself, from plain values, so a scene draws what the window draws
//   BoardContent             the six strips and the chip

/// Everything the board shows, derived from plain values (`BoardSystem`, `BoardClean`, `BoardTools`, `BoardApps`, `BoardAgents`).
struct BoardContent: Equatable {
    var system: BoardSystem
    var clean: BoardClean
    var tools: BoardTools
    var apps: BoardApps
    var agents: BoardAgents
    /// CLEAN's strip (`BoardClean.strip`).
    var cleanTiles: [BoardTileContent] { BoardClean.strip(projects: tools.projects, smart: clean.smart) }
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
    }

    let tile: String
    let content: Content
    var pointedRow: String?
}

/// The board on the window's state. Each strip lives in its own host view so 1–2 s `systemUsage` ticks redraw only STORAGE, SYSTEM and AGENTS,
/// never recomputing Smart Clean, Tools, Apps or the top bar; `TimelineView` clocks stay scoped to the strips that show scan ages.
struct BoardWindow: View {
    let state: AppState
    /// Settings, for the top bar's second tab (`SettingsTabSwitch`).
    var settingsPage: (() -> AnyView)? = nil
    @Environment(\.openSettings) private var openSettings
    /// Notes a scan started from Smart Clean's tile, for its Stop.
    @State private var stopGuard = StopClickGuard()

    var body: some View {
        let onSettings = state.settingsShowing
        BoardView(
            editor: state.boardEditor,
            // ⌘K waits while a sheet covers the board: Search would open over it.
            searchable: state.shows(.search) && state.boardSheet == nil && state.guidedCard == nil && !onSettings,
            openSearch: { state.statsSearchOpen = true },
            topBar: { BoardTopBarHost(state: state, openChip: { state.showBoard(); open(.diskSheet) },
                                      openSearch: { state.statsSearchOpen = true }, openSettings: { state.showSettings { openSettings() } }) },
            storage: { BoardStorageHost(state: state, open: open) },
            clean: { BoardCleanHost(state: state, open: open) },
            tools: { BoardToolsHost(state: state, open: open) },
            apps: { BoardAppsHost(state: state, open: open) },
            system: { BoardSystemHost(state: state, open: open) },
            agents: { BoardAgentsHost(state: state, open: open) },
            tray: { BoardTrayHost(state: state) },
            page: onSettings ? (settingsPage?() ?? AnyView(EmptyView())) : nil
        )
        // The open sheet's tile shows the ring an open popover's does.
        .environment(\.boardOpenTiles, state.boardSheet?.tiles ?? [])
        // A sheet covers the board, dimmed behind it (D31). It enters on its own (`BoardSheetFrame`) and fades out as it closes, or as
        // another sheet takes its place (D74). The sheets it was opened from stay drawn behind it, hidden and inert, so Back finds each
        // where it was: its level, its open group, its scroll (D154).
        .overlay {
            ZStack {
                ForEach(state.boardTrail + (state.boardSheet.map { [$0] } ?? []), id: \.kind) { sheet in
                    // On the Settings tab the open sheet waits like one of the trail: hidden and inert, its level and scroll kept (D282).
                    let shown = sheet.kind == state.boardSheet?.kind && !onSettings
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
        // An onboarding card covers the board: neither Tab nor VoiceOver reaches what is dimmed behind it.
        .disabled(state.guidedCard != nil && !onSettings)
        .accessibilityHidden(state.guidedCard != nil && !onSettings)
        .overlay { if GuidedCleanSwitch.isOn, !onSettings { GuidedCleanHost(state: state) } }
        // Login Items load on their own, as Applications does (spec, inferred): one read-only read, never repeated here.
        .onAppear { state.loginItems.readIfNeeded() }
        // The Trash is read as the board comes up, when the app comes back (Finder may have emptied it) and once access is given; never on a
        // timer (D274).
        .onAppear { state.trash.read() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in state.trash.read() }
        .onChange(of: UnreadAccess(state.permissions.observation(.fullDiskAccess)) == .observed) { _, observed in
            if observed { state.trash.read() }
        }
        .environment(\.boardFlight, state.boardFlight)
        .environment(\.boardGlow, state.boardGlow)
        // Edit Board closes when the window goes elsewhere: Settings, another page, a sheet, the first-scan question or a popover asked from outside.
        .onDisappear { state.boardEditor.done() }
        .onChange(of: state.boardSheet != nil || state.boardScanAsking || state.boardPopoverAsked != nil || onSettings) { _, away in
            if away { state.boardEditor.done() }
        }
        // A popover asked from outside (a notification) whose tiles are all hidden has nothing to hang from: a toast says where they are.
        .onChange(of: state.boardPopoverAsked, initial: true) { _, kind in
            guard let kind, state.boardEditor.arrangement.hidden.contains(kind.tileKey) else { return }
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
        case .cleanHistory: BoardCleanHistorySheetHost(state: state)
        }
    }

    private func open(_ target: BoardTarget) {
        switch target {
        case .screen(.largeFiles): state.openLargeFiles()
        case .screen(let screen): state.screen = screen
        case .smartClean:
            // The second click of a double-click on `Scan this Mac` opens nothing over the scan it started (D266, D280).
            guard !SmartCleanScanListSwitch.isOn || stopGuard.takesStop(interval: NSEvent.doubleClickInterval) else { return }
            state.openReviewSheet(.top)
        // The scan runs on the board (D32, D34); CLEAN's strip asks the first-scan question itself, before this.
        case .smartCleanScan:
            if state.boardScanSmartClean() != nil { stopGuard.started() }
        case .smartCleanStop:
            // Stop takes the arrow's place the moment the scan starts: a double-click on the arrow must not stop it.
            guard stopGuard.takesStop(interval: NSEvent.doubleClickInterval) else { return }
            state.boardStopSmartClean()
            // The tile stops being a button while the run ends, so the press is said, not only drawn.
            if state.clean.runStopping { AccessibilityNotification.Announcement(PageCleanRunNotice.stopping).post() }
        // No board tile holds one session (D261); the menu bar popover's do. It lands on the Agents sheet at the session's repo.
        case .session(let id):
            state.open(.item(.agents, .session(id, directory: state.agentSessions.first { $0.id == id }?.directory)))
        case .diskSheet: state.openDiskSheet()
        case .emptyTrash: state.boardEmptyTrashTile()
        case .trashAccess: state.permissions.showGuide(.fullDiskAccess)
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
                    openSettings: openSettings, tab: SettingsTabSwitch.isOn ? state.mainTab : nil,
                    // A Kept rule being written says a refusal in its panel, which goes with Settings.
                    boardWaits: state.settingsShowing && state.clean.protection.isWriting,
                    pickTab: { if $0 == .settings { openSettings() } else { state.showBoard() } },
                    edit: state.boardSheet == nil ? { state.boardEditor.begin() } : nil,
                    welcome: GuidedCleanSwitch.isOn ? BoardWelcome(enabled: state.canShowWelcome, start: { state.guided.go(to: .welcome) }) : nil)
    }
}

private struct BoardStorageHost: View {
    let state: AppState
    let open: (BoardTarget) -> Void

    var body: some View {
        BoardStorageStrip(tiles: state.boardSystem.storage, open: open)
    }
}

private struct BoardSystemHost: View {
    let state: AppState
    let open: (BoardTarget) -> Void

    var body: some View {
        BoardSystemStrip(tiles: state.boardSystem.tiles, open: open, asked: Bindable(state).boardPopoverAsked) { kind, close in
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

/// The Memory popover on the window's live readings.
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
            BoardCleanStrip(tiles: state.boardCleanTiles(now: context.date), asking: Bindable(state).boardScanAsking, open: open) { close in
                BoardScanAskView(ask: ScanAccessAsk.of(state.permissions, pending: .boardSmartClean) { state.boardScanAnswered() },
                                 blockedReason: state.scanJob(for: .clean) == nil ? state.clean.scanBlockedReason : nil, close: close)
            } reason: { tile, close in
                BoardReasonHost(state: state, tile: tile, close: close)
            }
        }
    }
}

private struct BoardToolsHost: View {
    let state: AppState
    let open: (BoardTarget) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            BoardTilesStrip(strip: .tools, tiles: state.marked(state.boardTools(now: context.date).tiles), open: open) { tile, close in
                BoardReasonHost(state: state, tile: tile, close: close)
            }
        }
    }
}

private struct BoardAppsHost: View {
    let state: AppState
    let open: (BoardTarget) -> Void

    var body: some View {
        BoardTilesStrip(strip: .apps, tiles: state.boardAppTiles, arrows: BoardLayout.toolTiles(listed: NavigationSections.listed).isEmpty, open: open) { tile, close in
            BoardReasonHost(state: state, tile: tile, close: close)
        }
    }
}

private struct BoardAgentsHost: View {
    let state: AppState
    let open: (BoardTarget) -> Void

    var body: some View {
        BoardTilesStrip(strip: .agents, tiles: state.boardAgentTiles, arrows: false, open: open) { tile, close in
            if let limit = tile.limit {
                AgentsLimitPopover(limit: limit, close: close, act: { state.changeBoardLimits($0) },
                                   settings: { state.showSettings(.agents, window: $0) })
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
        let now = Date(), system = state.boardSystem
        BoardTray(tiles: [.storage: system.storage, .clean: state.boardCleanTiles(now: now), .tools: state.marked(state.boardTools(now: now).tiles),
                          .apps: state.boardAppTiles, .system: system.tiles, .agents: state.boardAgentTiles], editor: state.boardEditor)
    }
}

extension BoardPopoverKind {
    var hiddenNotice: ActionNotice {
        let tile = self == .cpu ? "CPU" : "Memory"
        return ActionNotice(tone: .info, text: "\(tile) is hidden on the board. Show it again in Edit Board.")
    }

    /// The saved key of the tile this popover hangs from.
    var tileKey: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memory"
        }
    }
}

/// Each strip's tiles as derived from the window's state, before the board's layout: what a strip draws and what the HIDDEN tray holds.
extension AppState {
    fileprivate var boardSystem: BoardSystem {
        BoardSystem(usage: systemUsage, capacity: storage.diskCapacity ?? machine?.disk, sampling: sampledAt == nil && listError == nil,
                    awaitsDisk: awaitsDiskReading, trash: TrashTileSwitch.isOn ? BoardTrash.tile(trash.phase, press: trash.press) : nil,
                    measuring: boardMeasuring)
    }

    fileprivate func boardTools(now: Date) -> BoardTools {
        BoardTools(listed: NavigationSections.listed, found: boardToolsFound, docker: boardDocker,
                   dockerApp: BoardDockerSheet.iconBundleID(BoardDockerSheet.runtime(of: docker.phase)),
                   largeFilesFloor: largeFiles.floorShort, runs: boardRuns, now: now)
    }

    /// CLEAN's strip (`BoardClean.strip`).
    fileprivate func boardCleanTiles(now: Date) -> [BoardTileContent] {
        BoardClean.strip(projects: boardTools(now: now).projects.map { marked([$0])[0] }, smart: marked(boardClean(now: now).smart, for: .clean))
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
        return BoardApps(installed: installed, updates: updates, loginItemsOn: on, run: boardAppsRun).tiles
    }

    fileprivate var boardAgentTiles: [BoardTileContent] {
        // Reading the sample's time redraws AGENTS with each sample: a limit's figures follow the clock.
        let now = sampledAt.map { _ in Date() } ?? Date()
        return BoardAgents(limits: readsAgents ? boardLimits(now: now) : [], sessions: readsAgents ? boardSessions : []).tiles
    }
}

/// The board: the top bar over three rows of two strips (D258), centred in the window. A row wraps strip by strip when the window is too
/// narrow for both (D42). Both the live window (`BoardWindow`, with isolated per-strip hosts) and snapshot scenes
/// (`init(content:)`) draw through this one layout.
struct BoardView<TopBar: View, Storage: View, Clean: View, Tools: View, Apps: View, System: View, Agents: View, Tray: View>: View {
    /// The board's layout and Edit Board; nil draws the tiles as derived.
    let editor: BoardEditor?
    let searchable: Bool
    let openSearch: () -> Void
    @ViewBuilder let topBar: () -> TopBar
    @ViewBuilder let storage: () -> Storage
    @ViewBuilder let clean: () -> Clean
    @ViewBuilder let tools: () -> Tools
    @ViewBuilder let apps: () -> Apps
    @ViewBuilder let system: () -> System
    @ViewBuilder let agents: () -> Agents
    @ViewBuilder let tray: () -> Tray
    /// A scene's open popover, drawn over the strips under the tile it hangs from (`BoardPopoverAnchor`); nil in the window, where macOS
    /// draws the popover in its own window.
    var inlinePopover: AnyView? = nil
    /// What stands under the top bar in place of the strips: Settings (`MainWindowTab`). The strips stay, hidden and inert, so the board is
    /// where it was on the way back.
    var page: AnyView? = nil

    var body: some View {
        VStack(spacing: 0) {
            if let editor, editor.editing {
                BoardEditTopBar(editor: editor)
            } else {
                topBar()
            }
            // The strips scroll only when the window is shorter than them: a row too wide for the window wraps, and Edit Board adds the
            // HIDDEN tray (D42, D52). The top bar stays.
            // A window taller than the board stands it in the middle (D258); a scene's popover needs the room below, so there it stays at the top.
            GeometryReader { area in
                BoardScroll(inlinePopover: inlinePopover) { _, _ in
                    BoardRowsLayout(room: inlinePopover == nil ? area.size.height - 2 * BoardLayout.stripGap : nil) {
                        ForEach(editor?.arrangement.rowOrder ?? BoardRowID.allCases, id: \.self) { row in
                            switch row {
                            case .storageAndClean: BoardRowLayout { storage(); clean() }
                            case .toolsAndApps: BoardRowLayout { tools(); apps() }
                            case .systemAndAgents: BoardRowLayout { system(); agents() }
                            }
                        }
                        if editor?.editing == true { tray().layoutValue(key: BoardUnderRows.self, value: true) }
                    }
                    .frame(maxWidth: .infinity)
                    .boardArrowKeys(takesBack: true)
                }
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
            .opacity(page == nil ? 1 : 0)
            .allowsHitTesting(page == nil)
            .disabled(page != nil)
            .accessibilityHidden(page != nil)
            .overlay { if let page { page } }
        }
        .background(Theme.Look.Board.window)
        // A clean's dots fly over the strips, from tile to tile (D277).
        .overlayPreferenceValue(BoardTileAnchors.self) { anchors in if page == nil { BoardFlightLayer(anchors: anchors) } }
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

/// A row's two strips: side by side, or the second under the first when the window is too narrow for both (D42). One layout, not a choice
/// between two, so each strip is built once and keeps its open popover as the row wraps. A strip with nothing to show takes no room.
struct BoardRowLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        BoardLayout.rowFrames(subviews.map { $0.sizeThatFits(.unspecified) }, width: proposal.width).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        // The width this row was given, not its own: they differ by a rounding error at most, which must not wrap it.
        let frames = BoardLayout.rowFrames(subviews.map { $0.sizeThatFits(.unspecified) }, width: proposal.width).frames
        for (subview, frame) in zip(subviews, frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .unspecified)
        }
    }
}

/// The HIDDEN tray: it stands under the rows and takes no part in where they stand.
private struct BoardUnderRows: LayoutValueKey {
    static let defaultValue = false
}

/// The board's rows and the HIDDEN tray, one under the other and centred across; a row whose tiles are all hidden takes no room, not even
/// a gap. In a `room` taller than the rows they stand in its middle.
private struct BoardRowsLayout: Layout {
    let room: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = sizes(proposal, subviews)
        return CGSize(width: max(sizes.map(\.width).max() ?? 0, proposal.replacingUnspecifiedDimensions(by: .zero).width),
                      height: max(top(subviews, sizes) + Self.height(sizes), room ?? 0))
    }

    /// The rows' start, by the rows alone.
    private func top(_ subviews: Subviews, _ sizes: [CGSize]) -> CGFloat {
        BoardLayout.boardTop(rows: Self.height(zip(subviews, sizes).filter { !$0.0[BoardUnderRows.self] }.map(\.1)), room: room)
    }

    private static func height(_ sizes: [CGSize]) -> CGFloat {
        let shown = sizes.map(\.height).filter { $0 > 0 }
        return shown.reduce(0, +) + CGFloat(max(shown.count - 1, 0)) * BoardLayout.stripGap
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = sizes(proposal, subviews)
        var y = bounds.minY + top(subviews, sizes)
        for (subview, size) in zip(subviews, sizes) {
            subview.place(at: CGPoint(x: bounds.midX, y: y), anchor: .top, proposal: ProposedViewSize(width: proposal.width, height: nil))
            if size.height > 0 { y += size.height + BoardLayout.stripGap }
        }
    }

    private func sizes(_ proposal: ProposedViewSize, _ subviews: Subviews) -> [CGSize] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }
    }
}

extension BoardView where TopBar == AnyView, Storage == AnyView, Clean == AnyView, Tools == AnyView, Apps == AnyView, System == AnyView,
                          Agents == AnyView, Tray == AnyView {
    /// Snapshot and plain-value entry point: draws all six strips from one `BoardContent` value.
    init(content: BoardContent, editor: BoardEditor? = nil, searchable: Bool = true, open: @escaping (BoardTarget) -> Void = { _ in },
         openSearch: @escaping () -> Void, openSettings: @escaping () -> Void, tab: MainWindowTab? = nil, page: AnyView? = nil) {
        self.editor = editor
        self.page = page
        self.searchable = searchable
        tray = {
            guard let editor else { return AnyView(EmptyView()) }
            return AnyView(BoardTray(tiles: [.storage: content.system.storage, .clean: content.cleanTiles, .tools: content.tools.tiles,
                                             .apps: content.apps.tiles, .system: content.system.tiles, .agents: content.agents.tiles],
                                     editor: editor))
        }
        self.openSearch = openSearch
        topBar = { AnyView(BoardTopBar(chip: content.chip, searchable: searchable, openChip: { open(.diskSheet) },
                                       openSearch: openSearch, openSettings: openSettings, tab: tab, edit: editor.map { editor in { editor.begin() } })) }
        storage = { AnyView(BoardStorageStrip(tiles: content.system.storage, open: open)) }
        system = {
            AnyView(BoardSystemStrip(tiles: content.system.tiles, open: open, inline: content.shown?.tile) { _, _ in EmptyView() })
        }
        inlinePopover = content.shown.map { shown in
            switch shown.content {
            case .cpu(let model): AnyView(BoardCPUPopoverView(model: model, pointedRow: shown.pointedRow))
            case .memory(let model): AnyView(BoardMemoryPopoverView(model: model, pointedRow: shown.pointedRow))
            case .scanAsk: AnyView(BoardScanAskView())
            case .reason(let reason): AnyView(BoardReasonPopoverView(reason: reason))
            }
        }
        clean = {
            AnyView(BoardCleanStrip(tiles: content.cleanTiles, asking: .constant(false), open: open, inline: content.shown?.tile) { _ in
                EmptyView()
            } reason: { _, _ in EmptyView() })
        }
        let inline = content.shown?.tile
        tools = { AnyView(BoardTilesStrip(strip: .tools, tiles: content.tools.tiles, open: open, inline: inline) { _, _ in EmptyView() }) }
        apps = {
            AnyView(BoardTilesStrip(strip: .apps, tiles: content.apps.tiles, arrows: content.tools.tiles.isEmpty, open: open, inline: inline) { _, _ in
                EmptyView()
            })
        }
        agents = {
            AnyView(BoardTilesStrip(strip: .agents, tiles: content.agents.tiles, arrows: false, open: open, inline: inline) { _, _ in EmptyView() })
        }
    }
}

/// TOOLS, APPS and AGENTS: a tile opens what it holds through `open`, and a failed or unavailable tile its reason popover under it, the
/// board not dimmed, the tile showing the selected ring (D150; D27's recipe); so does a limit tile (D136).
private struct BoardTilesStrip<Reason: View>: View {
    let strip: BoardStripID
    let tiles: [BoardTileContent]
    /// Whether this strip carries its row's arrows in Edit Board: the row's first strip does.
    var arrows = true
    let open: (BoardTarget) -> Void
    /// A scene's open popover: the tile it hangs from.
    var inline: String? = nil
    @ViewBuilder let reason: (BoardTileContent, _ close: @escaping () -> Void) -> Reason
    /// Off while Settings or an onboarding card stands over the board: a popover is a window of its own and would stay above it.
    @Environment(\.isEnabled) private var enabled
    @State private var shown: String?

    var body: some View {
        // A page's strip with none of its tiles listed is no strip, in Edit Board either.
        if !tiles.isEmpty {
            BoardArranged(strip: strip, tiles: tiles, arrows: arrows) { tiles in
                BoardStrip(label: strip.label) {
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
            }
            // A tile that no longer fails, or that left the strip, forgets its open popover, so a later failure never reopens it by itself.
            .onChange(of: tiles) { _, now in
                if let open = shown, !now.contains(where: { $0.id == open && $0.opensPopover }) { shown = nil }
            }
            .onChange(of: enabled) { _, on in if !on { shown = nil } }
        }
    }

    /// Open while its tile still fails: a scan or a read started elsewhere closes it.
    private func presented(_ tile: BoardTileContent) -> Binding<Bool> {
        Binding(get: { shown == tile.id && tile.opensPopover }, set: { if !$0, shown == tile.id { shown = nil } })
    }
}

/// CLEAN (D32, D151, D258): Projects, then Smart Clean. A Projects tile whose scan failed opens its reason under it (D150), as in TOOLS.
/// Smart Clean's tile carries one popover, under it with the board not dimmed (D27), the tile showing the selected
/// ring: the first-scan Full Disk Access question, which `AppState.boardScanSmartClean` opens from the tile's `Scan this Mac` or another way
/// in (the Review sheet's Scan Again, the reason's Scan Again), or a failed scan's reason, which its click opens. One popover, so the
/// reason's Scan Again turns into the question in place where it stands.
private struct BoardCleanStrip<Popover: View, Reason: View>: View {
    let tiles: [BoardTileContent]
    /// The question is open (`AppState.boardScanAsking`).
    @Binding var asking: Bool
    let open: (BoardTarget) -> Void
    /// A scene's open popover: the tile it hangs from.
    var inline: String? = nil
    @ViewBuilder let popover: (_ close: @escaping () -> Void) -> Popover
    @ViewBuilder let reason: (BoardTileContent, _ close: @escaping () -> Void) -> Reason
    /// Off while Settings or an onboarding card stands over the board: a popover is a window of its own and would stay above it.
    @Environment(\.isEnabled) private var enabled
    /// The tile whose failed scan's reason is open.
    @State private var explaining: String?

    var body: some View {
        BoardArranged(strip: .clean, tiles: tiles, arrows: false) { tiles in
            BoardStrip(label: BoardClean.label) {
                ForEach(tiles) { tile in
                    let opens: (() -> Void)? = tile.target == .reason ? { explaining = explaining == tile.id ? nil : tile.id }
                        : tile.target.map { target in { open(target) } }
                    BoardTile(content: tile, open: opens, openFace: tile.faceTarget.map { target in { open(target) } }, selected: asks(tile) || explaining == tile.id || inline == tile.id)
                        .popover(isPresented: presented(tile), arrowEdge: .bottom) {
                            if asks(tile) {
                                // The question replaced the reason (Scan Again asked it): closing it closes both, never the reason again.
                                popover {
                                    asking = false
                                    explaining = nil
                                }
                            } else {
                                reason(tile) { explaining = nil }
                            }
                        }
                        .anchorPreference(key: BoardPopoverAnchor.self, value: .bounds) { inline == tile.id ? $0 : nil }
                }
            }
        }
        // A scan that no longer fails forgets its open reason, so a later failure never reopens it by itself.
        .onChange(of: tiles) { _, now in
            if let open = explaining, !now.contains(where: { $0.id == open && $0.target == .reason }) { explaining = nil }
        }
        .onChange(of: enabled) { _, on in if !on { explaining = nil } }
    }

    /// The first-scan question hangs from Smart Clean's tile alone.
    private func asks(_ tile: BoardTileContent) -> Bool { asking && tile.id == BoardClean.smartCleanID }

    /// The question, or the reason while the tile still fails.
    private func presented(_ tile: BoardTileContent) -> Binding<Bool> {
        Binding(get: { asks(tile) || (explaining == tile.id && tile.target == .reason) }, set: { shown in
            guard !shown else { return }
            if asks(tile) { asking = false }
            if explaining == tile.id { explaining = nil }
        })
    }
}

/// STORAGE (D258): the startup disk, whose click opens its sheet, and the Trash beside it (D273).
private struct BoardStorageStrip: View {
    let tiles: [BoardTileContent]
    let open: (BoardTarget) -> Void

    var body: some View {
        BoardArranged(strip: .storage, tiles: tiles) { tiles in
            BoardStrip(label: BoardSystem.storageLabel) {
                ForEach(tiles) { tile in BoardTile(content: tile, open: tile.target.map { target in { open(target) } }) }
            }
        }
    }
}

/// SYSTEM (D13): CPU and Memory open their popover under the tile they hang from, with an arrow, the board not dimmed; Esc, a
/// click outside or the close button shuts it, and a second click on its tile too (D27). The tile shows the selected ring while its
/// popover is open. A popover asked from outside the board (`AppState.boardPopoverAsked`: a toast, a
/// notification, the menu bar popover's tile) opens under its tile as a click would.
private struct BoardSystemStrip<Popover: View>: View {
    let tiles: [BoardTileContent]
    let open: (BoardTarget) -> Void
    var asked: Binding<BoardPopoverKind?> = .constant(nil)
    /// A scene's open popover: the tile it hangs from, which shows the selected ring and hands its bounds to `BoardView`.
    var inline: String? = nil
    @ViewBuilder let popover: (BoardPopoverKind, _ close: @escaping () -> Void) -> Popover
    /// Off while Settings or an onboarding card stands over the board: a popover is a window of its own and would stay above it.
    @Environment(\.isEnabled) private var enabled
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
        .onChange(of: enabled) { _, on in if !on { shown = nil } }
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

/// The app's logo and name after the window's buttons (D3, D263), the same while Edit Board is open.
struct BoardWordmark: View {
    var body: some View {
        HStack(spacing: BoardLayout.glyphGap) {
            LogoMark().frame(width: Theme.LookSize.logo, height: Theme.LookSize.logo)
            Text(verbatim: "TinySift").font(.scaled(.label, .title)).foregroundStyle(Theme.Look.Board.value)
        }
        .padding(.leading, BoardLayout.windowButtons)
        .accessibilityElement(children: .combine)
    }
}

/// The top bar (D2 as amended on 2026-12-18, D3, D23, D45): the logo and the TinySift wordmark after the window's buttons, then the disk chip and the
/// round `…` with Edit Board, Search and Settings…. Agents is a sheet, not a segment. With `SettingsTabSwitch` on, `Board | Settings` stands in the
/// middle and Settings… leaves the menu (D282).
private struct BoardTopBar: View {
    let chip: String?
    let searchable: Bool
    let openChip: () -> Void
    let openSearch: () -> Void
    let openSettings: () -> Void
    /// The picked tab (D282); nil draws no tabs, as with `SettingsTabSwitch` off.
    var tab: MainWindowTab? = nil
    /// Nothing here leaves Settings now: neither `Board` nor the chip.
    var boardWaits = false
    var pickTab: (MainWindowTab) -> Void = { _ in }
    /// Opens Edit Board; nil on a board with no editor (a scene of something else).
    var edit: (() -> Void)? = nil
    /// `Show Welcome`; nil leaves it out of the menu.
    var welcome: BoardWelcome? = nil

    var body: some View {
        ZStack {
            LookWindowDragArea()
            HStack(spacing: Theme.Space.s3) {
                BoardWordmark().accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let chip { BoardChipView(words: chip, open: openChip).disabled(boardWaits) }
                LookMenuButton(items: menu, label: "More", boxed: true, height: LookToolbarLayout.control)
                    .help("More")
                    .padding(.trailing, Theme.Space.s4)
                    // Edit Board and Search belong to the board. It keeps its room, so the chip stands still between the tabs.
                    .opacity(tab == .settings ? 0 : 1)
                    .disabled(tab == .settings)
                    .accessibilityHidden(tab == .settings)
            }
            if let tab {
                LookSegmented(items: MainWindowTab.allCases.map {
                    LookSegmented<MainWindowTab>.Item(id: $0, title: $0.rawValue, enabled: $0 != .board || !boardWaits)
                }, picked: tab, label: "Page", minWidth: BoardLayout.tabStep, compact: true, pick: pickTab)
                    .fixedSize()
            }
        }
        .frame(height: BoardLayout.topBar)
    }

    private var menu: [LookMenuItem] {
        [LookMenuItem(title: "Edit Board", enabled: edit != nil, action: { edit?() }),
         LookMenuItem(title: "Search", enabled: searchable, key: "k", action: openSearch)]
            // With the tabs, Settings is one of them.
            + (tab == nil ? [LookMenuItem(title: "Settings…", key: ",", action: openSettings)] : [])
            + (welcome.map { [LookMenuItem(title: "Show Welcome", enabled: $0.enabled, action: $0.start)] } ?? [])
    }
}

/// The `…` menu's way back to the onboarding cards.
private struct BoardWelcome {
    let enabled: Bool
    let start: () -> Void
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
