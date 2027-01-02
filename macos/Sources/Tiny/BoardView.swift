import AppKit
import SwiftUI
import TinyEngine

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
    /// The sessions, Network and Ports, on the Monitor tab (D312).
    var activity: [BoardTileContent] = []
    /// What the large tiles show beyond the strips' own values (D350): CPU's last hour, every limit window, the largest apps' bundles.
    var cpuLine = LookLine.empty
    var windows: [BoardAgents.Limit] = []
    var monitor = BoardMonitor.Facts()
    var appIcons: [String] = []
    /// The tabs a scene marks with a dot.
    var attention: Set<BoardPage> = []

    /// A strip's tiles as derived.
    func tiles(_ strip: BoardStripID) -> [BoardTileContent] {
        switch strip {
        case .cleanPage: BoardGrid.clean(storage: system.storage, smart: clean.smart, tools: tools.tiles)
        case .appsPage: BoardGrid.apps(apps, icons: appIcons)
        case .monitorPage:
            BoardMonitor.grained(BoardGrid.monitor(system: system.tiles, limits: agents.tiles, activity: activity, cpuLine: cpuLine, windows: windows),
                                 facts: monitor)
        }
    }
    /// The top bar's warning chip (D45); nil when no alert stands.
    var chip: String?
    /// A scene's open popover, drawn in place under its tile (an in-process render draws no popover window); nil in the window.
    var shown: BoardShownPopover? = nil
    /// The top bar's `New in …` label of a scene (D369).
    var whatsNew: WhatsNewRelease? = nil
    /// `Scan Everything` on the top bar of a scene, at rest when nil; the window reads its own state.
    var everything: BoardEverythingButton? = nil
}

/// A popover a scene shows open: the tile it hangs from, what it shows, and a row drawn as under the pointer.
struct BoardShownPopover: Equatable {
    enum Content: Equatable {
        case cpu(BoardCPUPopover)
        case memory(BoardMemoryPopover)
        /// A failed or unavailable tile's reason (D150, D151).
        case reason(BoardReason)
        case ports(BoardPortsDetail)
        case battery(BoardBatteryDetail)
        case network(BoardNetworkDetail)
        case heat(BoardHeatDetail)
        case claude(BoardClaudeWaitDetail)
    }

    let tile: String
    let content: Content
    var pointedRow: String?
}

/// The board on the window's state. Each strip lives in its own host view so 1–2 s `systemUsage` ticks redraw only STORAGE, SYSTEM and AGENTS,
/// never recomputing Smart Clean, its tools, Apps or the top bar; `TimelineView` clocks stay scoped to the strips that show scan ages.
struct BoardWindow: View {
    let state: AppState
    /// Settings, for the top bar's second tab (D282).
    var settingsPage: (() -> AnyView)? = nil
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
                                      openSearch: { state.statsSearchOpen = true }) },
            strip: { BoardGridHost(state: state, strip: $0, open: open) },
            tray: { BoardTrayHost(state: state, strip: $0) },
            shows: state.boardPage,
            field: state.shows(.search),
            search: state.searchIsShowing ? AnyView(SearchPanel(state: state)) : nil,
            page: onSettings ? (settingsPage?() ?? AnyView(EmptyView())) : nil
        )
        // Search stands on the board alone: a sheet, a card or Settings opened from outside closes it.
        .onChange(of: state.searchFits) { _, fits in if !fits { state.closeSearch() } }
        // The open sheet's tile shows the ring an open popover's does.
        .environment(\.boardOpenTiles, state.boardSheet?.tiles ?? [])
        // A sheet covers the board, dimmed behind it (D31). It enters on its own (`BoardSheetFrame`) and fades out as it closes, or as
        // another sheet takes its place (D74). The sheets it was opened from stay drawn behind it, hidden and inert, so Back finds each
        // where it was: its level, its open group, its scroll (D154).
        .overlay {
            ZStack {
                ForEach(state.boardTrail + (state.boardSheet.map { [$0] } ?? []), id: \.kind) { sheet in
                    // On the Settings tab the open sheet waits like one of the trail: hidden and inert, its level and scroll kept (D282).
                    // So does one a clean's dots fly under (D360).
                    let shown = sheet.kind == state.boardSheet?.kind && !onSettings && !state.boardSheetAside
                    sheetHost(sheet)
                        .environment(\.sheetIsAside, state.boardSheetAside)
                        .opacity(shown ? 1 : 0)
                        .allowsHitTesting(shown)
                        .disabled(!shown)
                        .accessibilityHidden(!shown)
                        .transition(BoardSheetMotion.transition)
                }
            }
            .animation(BoardSheetMotion.exit, value: state.boardSheet?.kind)
            .animation(BoardSheetMotion.exit, value: state.boardSheetAside)
        }
        // The board is only looked at meanwhile: a click or Esc brings the sheet back at once.
        .overlay {
            if state.boardSheetAside, !onSettings {
                Button { state.boardSheetReturns() } label: { Color.clear.contentShape(Rectangle()) }
                    .buttonStyle(.handPlain)
                    .focusEffectDisabled()
                    .keyboardShortcut(.cancelAction)
                    .overlay(alignment: .top) { LookWindowDragArea().frame(height: BoardLayout.topBar) }
                    .accessibilityHidden(true)
            }
        }
        // ⌘R scans Smart Clean again once it has results (D67, Kept); an open sheet's own ⌘R takes the key while it shows.
        .background(BoardRescanKey(state: state))
        // An onboarding card covers the board: neither Tab nor VoiceOver reaches what is dimmed behind it.
        .disabled(state.guidedCard != nil && !onSettings)
        .accessibilityHidden(state.guidedCard != nil && !onSettings)
        .overlay { if !onSettings { GuidedCleanHost(state: state) } }
        // Login Items load on their own, as Applications does (spec, inferred): one read-only read, never repeated here.
        .onAppear { state.loginItems.readIfNeeded() }
        // The Trash is read as the board comes up, when the app comes back (Finder may have emptied it) and once access is given; never on a
        // timer (D274).
        .onAppear { state.trash.read() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.trash.read()
            state.boardReturned()
        }
        .onChange(of: UnreadAccess(state.permissions.observation(.fullDiskAccess)) == .observed) { _, observed in
            if observed { state.trash.read() }
        }
        .environment(\.boardFlight, state.boardFlight)
        .environment(\.boardGlow, state.boardGlow)
        // Edit Board closes when the window goes elsewhere: Settings, another page, a sheet or a popover asked from outside.
        .onDisappear { state.boardEditor.done() }
        .onChange(of: state.boardSheet != nil || state.boardPopoverAsked != nil || onSettings) { _, away in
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
        case .interrupted: BoardInterruptedSheetHost(state: state)
        case .everything: BoardEverythingSheetHost(state: state)
        case .putBack(let run): BoardPutBackSheetHost(state: state, run: run)
        }
    }

    private func open(_ target: BoardTarget) {
        switch target {
        case .screen(.largeFiles): state.openLargeFiles()
        case .screen(let screen): state.screen = screen
        case .smartClean:
            // The second click of a double-click on `Scan this Mac` or on a Clean's Stop opens nothing (D266, D280, D315).
            guard stopGuard.takesStop(interval: NSEvent.doubleClickInterval) else { return }
            state.openReviewSheet(.top)
        // The Smart Clean sheet opens on the scan, or on the first-scan question.
        case .smartCleanScan:
            if state.boardScanSmartClean() != nil { stopGuard.started() }
        case .smartCleanStop:
            // Stop takes the arrow's place the moment the scan starts: a double-click on the arrow must not stop it.
            guard stopGuard.takesStop(interval: NSEvent.doubleClickInterval) else { return }
            state.boardStopSmartClean()
            // The tile's Stop is off while the run ends, so the press is said, not only drawn.
            if state.clean.runStopping {
                AccessibilityNotification.Announcement(PageCleanRunNotice.stopping).post()
                // The whole tile opens the sheet from here (D315): a double-click on Stop only stops.
                stopGuard.started()
            }
        case .diskSheet: state.openDiskSheet()
        case .leftovers: state.openApplicationsSheet(leftovers: true)
        case .emptyTrash: state.boardEmptyTrashTile()
        case .trashAccess: state.permissions.showGuide(.fullDiskAccess)
        // SYSTEM's strip opens its popovers itself, under their tiles, as every strip opens a tile's reason popover (D150).
        case .popover, .detail, .reason: break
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

    var body: some View {
        let capacity = state.storage.diskCapacity ?? state.machine?.disk
        let chip = BoardChip.diskFull(used: capacity.flatMap(StorageState.usedBytes), total: capacity?.totalBytes,
                                      alertOn: state.alertsOn && state.settings.alertsNotifying.contains(.diskFull),
                                      level: state.settings.alertLevels[.diskFull])
        // Search waits while a sheet covers the board, in the menu as on ⌘K: it would open over the sheet. So does Edit Board.
        BoardTopBar(chip: chip, searchable: state.shows(.search) && state.boardSheet == nil, openChip: openChip, openSearch: openSearch,
                    tab: state.boardTab, attention: state.boardAttention,
                    // A Kept rule being written says a refusal in its panel, which goes with Settings.
                    boardWaits: state.settingsShowing && state.clean.protection.isWriting,
                    pickTab: { state.pick($0) },
                    edit: state.boardSheet == nil ? { state.boardEditor.begin() } : nil,
                    welcome: BoardWelcome(enabled: state.canShowWelcome, start: { state.guided.go(to: .welcome) }),
                    whatsNew: state.whatsNew.labelled, whatsNewActions: state.whatsNewActions,
                    everything: BoardEverythingButton(phase: state.everything.phase, ended: state.everything.endedCount, open: { state.openEverything() }))
    }
}

/// CPU's or Memory's popover with what its rows and buttons do.
private struct BoardReadingPopover: View {
    let state: AppState
    let kind: BoardPopoverKind
    let close: () -> Void

    var body: some View {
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

/// The CPU popover on the window's live readings: it redraws with each sample while it is open, and builds nothing while it is shut.
private struct BoardCPUPopoverHost: View {
    let state: AppState
    let actions: BoardPopoverActions
    @State private var range = AppHistoryRange.hour
    /// The moment picked on the chart; nil is now.
    @State private var picked: Date?

    var body: some View {
        let sessions = state.readsAgents ? state.agentSessions : []
        let rows = state.rankedCache.overviewRows(groupsVersion: state.groupsVersion, sessionsVersion: state.sessionsVersion,
                                                  groups: state.groups, sessions: sessions, cores: state.logicalCores)
        let ranges = state.appHistoryRanges(range)
        let lane = state.appHistoryLane(ranges?.picked ?? .hour, of: .cpu)
        var model = BoardCPUPopover(usage: state.systemUsage, sampling: state.sampledAt == nil && state.listError == nil, line: lane.line,
                                    span: lane.span, rows: BoardPopoverRow.top(rows, sessions: Set(sessions.map(\.usage.id))),
                                    waiting: state.unsampledWords, thermal: state.statsFacts.thermal.level,
                                    quarterly: ranges?.picked == .week)
        model.ranges = ranges
        if let ranges, let history = state.appHistory, let picked, let point = lane.line.point(at: picked) {
            model.moment = AppHistoryMoment(point, on: lane.line, range: ranges.picked, record: history.record,
                                            current: state.systemUsage.flatMap { $0.cpuWarmingUp ? nil : $0.cpuPercent }.map(Double.init),
                                            running: Set(state.groups.map(\.id)), now: Date())
        }
        var actions = actions
        actions.pickMoment = { picked = $0 }
        actions.pickRange = { step in
            range = step
            picked = nil
        }
        return BoardCPUPopoverView(model: model, actions: actions)
    }
}

/// The Memory popover on the window's live readings.
private struct BoardMemoryPopoverHost: View {
    let state: AppState
    let actions: BoardPopoverActions
    @State private var range = AppHistoryRange.hour

    var body: some View {
        let sessions = state.readsAgents ? state.agentSessions : []
        let rows = state.rankedCache.memoryRows(groupsVersion: state.groupsVersion, sessionsVersion: state.sessionsVersion,
                                                groups: state.groups, sessions: sessions, totalBytes: state.memoryTotalBytes)
        var model = BoardMemoryPopover(usage: state.systemUsage, sampling: state.sampledAt == nil && state.listError == nil,
                                       rows: BoardPopoverRow.top(rows, sessions: Set(sessions.map(\.usage.id))), waiting: state.unsampledWords)
        if let history = state.appHistory, let ranges = state.appHistoryRanges(range) {
            let lane = state.appHistoryLane(ranges.picked, of: .memory)
            model.chart = BoardMemoryPopover.Chart(line: lane.line, axis: AppHistoryWords.axis(span: lane.span, empty: lane.line.isEmpty), ranges: ranges)
            model.growth = AppHistoryGrowth(history.record, range: ranges.picked, running: Set(state.groups.map(\.id)), now: Date())
        }
        var actions = actions
        actions.pickRange = { range = $0 }
        return BoardMemoryPopoverView(model: model, actions: actions)
    }
}

@MainActor private func limitPopover(_ state: AppState, _ limit: BoardAgents.Limit, _ close: @escaping () -> Void) -> some View {
    AgentsLimitPopover(limit: limit, close: close, act: { state.changeBoardLimits($0) }, settings: { state.showSettings(.agents) })
}

/// A tab's tiles (D350). Once the disk is read, Clean reads no live sample, so a tick redraws only Monitor.
private struct BoardGridHost: View {
    let state: AppState
    let strip: BoardStripID
    let open: (BoardTarget) -> Void
    @Environment(\.windowVisible) private var windowVisible

    var body: some View {
        if strip == .cleanPage {
            // A running Clean's level is paced by the clock (the meter's 1.2 s fill), so the grid reads it four times a second while it runs.
            TimelineView(.periodic(from: .now, by: WindowClock.step(state.clean.phase == .executing ? 0.25 : 60, visible: windowVisible))) { grid(now: $0.date) }
        } else {
            grid(now: Date())
                .task { if strip == .appsPage { state.readAppsTab() } }
        }
    }

    private func grid(now: Date) -> some View {
        BoardGridStrip(strip: strip, tiles: state.boardTiles(strip, now: now), open: open, asked: Bindable(state).boardPopoverAsked) { tile, close in
            if case .popover(let kind)? = tile.target {
                BoardReadingPopover(state: state, kind: kind, close: close)
            } else if case .detail(let detail)? = tile.target {
                BoardMonitorDetailHost(state: state, detail: detail, close: close)
            } else if let limit = tile.limit {
                if limit.awaitsReply {
                    BoardClaudeWaitHost(state: state, limit: limit, close: close)
                } else {
                    limitPopover(state, limit, close)
                }
            } else {
                BoardReasonHost(state: state, tile: tile, close: close)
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
    let strip: BoardStripID

    var body: some View {
        BoardTray(strip: strip, tiles: state.boardTiles(strip, now: Date()), editor: state.boardEditor)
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
        let capacity = storage.diskCapacity ?? machine?.disk
        return BoardSystem(usage: systemUsage, capacity: capacity, sampling: sampledAt == nil && listError == nil,
                    awaitsDisk: awaitsDiskReading, trash: BoardTrash.tile(trash.phase, press: trash.press),
                    extras: [BoardMonitor.battery(machine?.battery), BoardMonitor.heat(statsFacts.thermal.level)].compactMap { $0 },
                    measuring: boardMeasuring, diskBar: boardDiskBar(capacity))
    }

    /// The Disk's coloured bar (D323).
    private func boardDiskBar(_ capacity: FfiDiskCapacity?) -> BoardDiskBar? {
        guard let capacity else { return nil }
        return BoardDiskBar(capacity: capacity, report: breakdown.result?.report, measuredAt: breakdown.result?.at,
                            record: machine?.diskRecord ?? DiskRecord(), now: Date())
    }

    /// STORAGE's tiles with no live sample read, so the Clean tab does not redraw with each one.
    private var boardStorage: [BoardTileContent] {
        let capacity = storage.diskCapacity ?? machine?.disk
        var tiles = BoardSystem(usage: nil, capacity: capacity, sampling: false, awaitsDisk: awaitsDiskReading,
                                trash: BoardTrash.tile(trash.phase, press: trash.press), measuring: boardMeasuring, diskBar: boardDiskBar(capacity)).storage
        // As beside SYSTEM's extras: no value moves when a measurement's bar comes.
        for index in tiles.indices where tiles[index].id == "disk" { tiles[index].barLane = true }
        return tiles
    }

    /// The largest installed apps' bundles, once their sizes are read.
    private var boardAppIcons: [String] {
        guard case .loaded(let apps) = uninstall.listing else { return [] }
        return apps.sorted { ($1.sizeBytes, $0.path) < ($0.sizeBytes, $1.path) }.prefix(BoardGrid.detailApps).map(\.path)
    }

    /// Every window of each tool's limits, as the Agents sheet lists them.
    private var boardLimitWindows: [BoardAgents.Limit] {
        guard readsAgents else { return [] }
        let now = Date()
        return BoardAgents.Limit.readings(agentLimits.tiles(at: now, offerCollapsed: claudeOfferCollapsed, note: claudeLimitsError),
                                          history: statsFacts.limits.history, now: now, locale: .autoupdatingCurrent, tab: true)
    }

    /// A strip's tiles as derived.
    fileprivate func boardTiles(_ strip: BoardStripID, now: Date) -> [BoardTileContent] {
        switch strip {
        case .cleanPage:
            BoardGrid.clean(storage: boardStorage, smart: marked(boardClean(now: now).smart, for: .clean), tools: marked(boardTools(now: now).tiles))
        case .appsPage: BoardGrid.apps(boardApps, icons: boardAppIcons, sizing: uninstall.sizing?.isEmpty == false)
        case .monitorPage:
            BoardMonitor.grained(BoardGrid.monitor(system: boardSystem.tiles, limits: boardAgentTiles, activity: boardActivityTiles,
                                                   cpuLine: machine?.cpuLane(range: .hour).line ?? .empty, windows: boardLimitWindows),
                                 facts: boardMonitorFacts)
        }
    }

    private var boardMonitorFacts: BoardMonitor.Facts {
        BoardMonitor.Facts(memoryLine: memoryTotalBytes > 0 ? machine?.memoryLane(range: .hour, totalBytes: memoryTotalBytes).line ?? .empty : .empty,
                                  batteryLine: machine?.batteryLane().line ?? .empty, networkLine: machine?.networkLane() ?? .empty,
                                  thermal: statsFacts.thermal.level, ports: ports, sessions: readsAgents && sessionsRead ? boardSessions : [],
                                  plugged: machine?.battery.map(BoardMonitor.plugged) ?? false)
    }

    fileprivate var boardActivityTiles: [BoardTileContent] {
        let network = BoardMonitor.network(systemUsage, unit: settings.networkUnit, line: machine?.networkLane() ?? .empty,
                                           sampling: sampledAt == nil && listError == nil)
        let sessions = BoardMonitor.sessions(sessionsRead ? boardSessions : nil, sampling: listError == nil)
        return (readsAgents ? [sessions] : []) + [network, BoardMonitor.ports(ports)]
    }

    fileprivate func boardTools(now: Date) -> BoardTools {
        BoardTools(listed: NavigationSections.listed, found: boardToolsFound, docker: boardDocker,
                   dockerApp: BoardDockerSheet.iconBundleID(BoardDockerSheet.runtime(of: docker.phase)),
                   largeFilesFloor: largeFiles.floorShort, runs: boardRuns, marks: boardMarks(now: now), now: now)
    }

    /// What Large Files and Browsers found last, as icons (D366): their kept lists, which every finished scan replaces.
    private func boardMarks(now: Date) -> [Screen: BoardTileMarks] {
        var marks: [Screen: BoardTileMarks] = [:]
        marks[.largeFiles] = BoardTileMarks.largeFiles(keptList(.largeFiles, now: now), drawn: { BoardFileKind.hasIcon($0) })
        marks[.browsers] = BoardTileMarks.browsers(keptList(.browsers, now: now))
        return marks
    }

    fileprivate var boardDocker: BoardTools.Docker? {
        guard DockerPageSwitch.isOn else { return nil }
        return BoardDockerSheet.tile(docker)
    }

    fileprivate var boardApps: BoardApps {
        let installed: BoardApps.Count = switch uninstall.listing {
        case .loaded(let apps): .count(apps.count)
        case .failed: .failed
        case .idle, .loading, .waiting: LoadingShapes.counted(uninstall.sizing?.count)
        }
        // Newer versions from anywhere but Homebrew count once the Applications sheet has looked for them (D322).
        let others = releases?.found(in: uninstall.sizing ?? uninstall.apps, besides: cask.updates)
        // None found is only good news once the sources were asked and answered; one dead feed alone does not count (`incomplete`).
        let none: BoardApps.Updates = others == nil ? .unchecked : releases?.incomplete == true ? .failed : .count(0)
        func found(_ count: Int) -> BoardApps.Updates { count > 0 ? .count(count) : none }
        let listed: Int? = if case .loaded(let items) = cask.outdated { items.count } else { nil }
        let updates = listed.map { $0 + (others ?? 0) } ?? others
        let outdated: BoardApps.Updates = switch cask.outdated {
        case .loaded(let items): found(items.count + (others ?? 0))
        case .failed: others.map { $0 > 0 ? .count($0) : .failed } ?? .failed
        case .idle, .loading: cask.homebrew == .missing ? found(others ?? 0) : .reading
        }
        let on: BoardApps.Count = switch loginItems.phase {
        case .loaded: .count(loginItems.rows.filter(\.on).count)
        case .reading: loginItems.readAt == nil ? .reading : .count(loginItems.rows.filter(\.on).count)
        case .idle: .reading
        case .failed: .failed
        }
        // Access came since: nothing was read with it yet.
        let leftoversListed = leftoversListed == .needsAccess && readsEverything ? nil : leftoversListed
        return BoardApps(installed: installed, updates: updates, loginItemsOn: on, run: boardAppsRun, outdated: outdated, partly: updatesPartly,
                         updateMarks: boardUpdateMarks(updates ?? 0),
                         leftovers: BoardApps.Leftovers(kept: foundTotals[BoardApps.leftoversID], listed: leftoversListed, now: folderClock()))
    }

    /// The apps with an update, as the Updates tile's icons (D366).
    private func boardUpdateMarks(_ count: Int) -> BoardTileMarks? {
        guard count > 0 else { return nil }
        let apps = uninstall.sizing ?? uninstall.apps
        let paths = cask.updates.compactMap(\.appPath) + (releases?.offered(in: apps, besides: cask.updates).map(\.path) ?? [])
        return BoardTileMarks.updates(paths: paths, apps: apps, count: count)
    }

    fileprivate var boardAgentTiles: [BoardTileContent] {
        // Reading the sample's time redraws the limits with each sample: a limit's figures follow the clock.
        let now = sampledAt.map { _ in Date() } ?? Date()
        return BoardAgents(limits: readsAgents ? boardLimits(now: now) : []).tiles
    }
}

/// The board: the top bar over three rows, CLEAN's between two pairs of strips (D295), centred in the window. A pair wraps strip by
/// strip when the window is too narrow for both (D42). Both the live window (`BoardWindow`, with isolated per-strip hosts) and snapshot scenes
/// (`init(content:)`) draw through this one layout.
struct BoardView<TopBar: View, Strip: View, Tray: View>: View {
    /// The board's layout and Edit Board; nil draws the tiles as derived.
    let editor: BoardEditor?
    let searchable: Bool
    let openSearch: () -> Void
    @ViewBuilder let topBar: () -> TopBar
    @ViewBuilder let strip: (BoardStripID) -> Strip
    @ViewBuilder let tray: (BoardStripID) -> Tray
    /// The tab whose tiles are drawn (D310).
    var shows = BoardPage.clean
    /// The search field stands over the strips (D340).
    var field = false
    /// Search, open on that field, its results hanging over the strips.
    var search: AnyView? = nil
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
            GeometryReader { area in
                let size = BoardGrowthSwitch.isOn ? BoardGrowth.size(in: area.size) : BoardLayout.boardTileSize
                VStack(spacing: 0) {
                    if field {
                        // Open, Search draws the field itself, here.
                        SearchBoardField(waits: !searchable || editor?.editing == true, open: openSearch).opacity(search == nil ? 1 : 0)
                            .environment(\.boardTileSize, size)
                            .padding(.top, BoardLayout.Search.top)
                    }
                    // The strips scroll only when the window is shorter than them: a row too wide for the window wraps, and Edit Board adds the
                    // HIDDEN tray (D42, D52). The top bar stays.
                    // The tiles start at one height on every tab, whatever it holds.
                    BoardScroll(inlinePopover: inlinePopover, padding: BoardLayout.Tabs.margin, sides: BoardLayout.Tabs.sides, top: field ? BoardLayout.Search.gap * size.growth : nil) { _, _ in
                        VStack(spacing: BoardLayout.stripGap * size.scale) {
                            strip(shows.strip)
                            if editor?.editing == true { tray(shows.strip) }
                        }
                        .frame(maxWidth: .infinity)
                        .environment(\.boardTileSize, size)
                        .id(shows)
                        // Outside the id: a new tab's tiles must not take the focus as a board that opens does.
                        .boardArrowKeys(takesBack: true, page: shows)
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
                .opacity(page == nil ? 1 : 0)
                .allowsHitTesting(page == nil)
                .disabled(page != nil || search != nil)
                // The board is in sight beside the results: the wheel must not slide it under them.
                .scrollDisabled(search != nil)
                .accessibilityHidden(page != nil || search != nil)
                .overlay { if let page { page } else if let search { search.environment(\.boardTileSize, size) } }
            }
        }
        .background { Color.clear.lookSurface(.board(.window), in: Rectangle()).ignoresSafeArea() }
        // A clean's dots fly over the strips, from tile to tile (D277).
        .overlayPreferenceValue(BoardTileAnchors.self) { anchors in if page == nil { BoardFlightLayer(anchors: anchors) } }
        // ⌘K opens Search from anywhere on the board (D23); the `…` menu shows the key.
        .background(MenuShortcut(key: "k", disabled: !searchable || editor?.editing == true) {
            // Held down, the press that closed Search does not open it again.
            if let event = NSApp.currentEvent, event.type == .keyDown, event.isARepeat { return }
            openSearch()
        })
        .environment(\.boardEditor, editor)
    }
}

/// A vertical scroll with the scenes' popover layer (`BoardPopoverAnchor`): the board's strips, and the Agents sheet's limits and sessions.
/// `content` gets the width inside the padding and the scroll's proxy.
struct BoardScroll<Content: View>: View {
    var inlinePopover: AnyView? = nil
    var padding = BoardLayout.stripGap
    /// The clear room at both sides where it is not `padding`.
    var sides: CGFloat?
    /// The clear room above the content where it is not `padding`.
    var top: CGFloat?
    @ViewBuilder let content: (CGFloat, ScrollViewProxy) -> Content

    var body: some View {
        GeometryReader { window in
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    content(window.size.width - 2 * (sides ?? padding), proxy)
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
                        .padding(.horizontal, sides ?? padding)
                        .padding(.bottom, padding)
                        .padding(.top, top ?? padding)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }
}

extension BoardView where TopBar == AnyView, Strip == AnyView, Tray == AnyView {
    /// Snapshot and plain-value entry point: draws the strips of `shows` from one `BoardContent` value.
    init(content: BoardContent, editor: BoardEditor? = nil, searchable: Bool = true, open: @escaping (BoardTarget) -> Void = { _ in },
         openSearch: @escaping () -> Void, shows: BoardPage = .clean, search: AnyView? = nil, page: AnyView? = nil) {
        self.editor = editor
        self.search = search
        field = true
        self.shows = shows
        self.page = page
        self.searchable = searchable
        tray = { strip in editor.map { AnyView(BoardTray(strip: strip, tiles: content.tiles(strip), editor: $0)) } ?? AnyView(EmptyView()) }
        self.openSearch = openSearch
        let tab: BoardTab = page != nil ? .settings : .page(shows)
        topBar = { AnyView(BoardTopBar(chip: content.chip, searchable: searchable, openChip: { open(.diskSheet) },
                                       openSearch: openSearch, tab: tab, attention: content.attention, edit: editor.map { editor in { editor.begin() } },
                                       whatsNew: content.whatsNew,
                                       everything: content.everything ?? BoardEverythingButton(phase: .idle, ended: 0))) }
        inlinePopover = content.shown.map { shown in
            switch shown.content {
            case .cpu(let model): AnyView(BoardCPUPopoverView(model: model, pointedRow: shown.pointedRow))
            case .memory(let model): AnyView(BoardMemoryPopoverView(model: model, pointedRow: shown.pointedRow))
            case .reason(let reason): AnyView(BoardReasonPopoverView(reason: reason))
            case .ports(let detail): AnyView(BoardPortsPopoverView(detail: detail, pointedRow: shown.pointedRow))
            case .battery(let detail): AnyView(BoardBatteryPopoverView(detail: detail, pointedRow: shown.pointedRow))
            case .network(let detail): AnyView(BoardNetworkPopoverView(detail: detail))
            case .heat(let detail): AnyView(BoardHeatPopoverView(detail: detail, pointedRow: shown.pointedRow))
            case .claude(let detail): AnyView(BoardClaudeWaitPopoverView(detail: detail))
            }
        }
        let inline = content.shown?.tile
        strip = { strip in
            AnyView(BoardGridStrip(strip: strip, tiles: content.tiles(strip), open: open, inline: inline) { _, _ in EmptyView() })
        }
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
/// round `…` with Edit Board, Search and Show Welcome; the board's tabs and Settings in the middle (D310). Agents is a sheet, not a segment.
private struct BoardTopBar: View {
    let chip: String?
    let searchable: Bool
    let openChip: () -> Void
    let openSearch: () -> Void
    /// The picked tab (D282).
    var tab = BoardTab.page(.clean)
    /// The tabs with a tile that runs low: a dot on each but the picked one, which shows the tile itself.
    var attention: Set<BoardPage> = []
    /// Nothing here leaves Settings now: neither the board's tabs nor the chip.
    var boardWaits = false
    var pickTab: (BoardTab) -> Void = { _ in }
    /// Opens Edit Board; nil on a board with no editor (a scene of something else).
    var edit: (() -> Void)? = nil
    /// `Show Welcome`; nil leaves it out of the menu.
    var welcome: BoardWelcome? = nil
    /// The newest release's label, until its panel is closed once (D369).
    var whatsNew: WhatsNewRelease? = nil
    var whatsNewActions = WhatsNewActions()
    /// `Scan Everything` before the `…` button (D285).
    let everything: BoardEverythingButton
    @Environment(\.lookMaterial) private var material
    @State private var whatsNewFit = WhatsNewFit.symbol

    var body: some View {
        ZStack {
            LookWindowDragArea()
            HStack(spacing: Theme.Space.s3) {
                BoardWordmark().accessibilityAddTraits(.isHeader)
                if let whatsNew { WhatsNewLabel(release: whatsNew, fit: whatsNewFit, actions: whatsNewActions).disabled(boardWaits) }
                Spacer(minLength: 0)
                if let chip, tab.holdsChip { BoardChipView(words: chip, open: openChip).disabled(boardWaits) }
                HStack(spacing: Theme.Space.s3) {
                    if tab.holdsEverything { everything }
                    LookMenuButton(items: menu, label: "More", boxed: true, height: LookToolbarLayout.control)
                        .help("More")
                        .padding(.trailing, Theme.Space.s4)
                }
                // Scan Everything, Edit Board and Search belong to the board. They keep their room, so the chip stands still between the tabs.
                .opacity(tab == .settings ? 0 : 1)
                .disabled(tab == .settings)
                .accessibilityHidden(tab == .settings)
            }
            LookSegmented(items: BoardTab.shown.map { step in
                var item = LookSegmented<BoardTab>.Item(id: step, title: step.title, enabled: step == .settings || !boardWaits)
                if case .page(let page) = step, step != tab, attention.contains(page) {
                    item.attention = true
                    item.spoken = "\(step.title), needs attention"
                }
                return item
            }, picked: tab, label: "Page", minWidth: BoardLayout.tabStep, compact: true, pick: pickTab)
                .fixedSize()
        }
        .frame(height: BoardLayout.topBar)
        .onGeometryChange(for: WhatsNewFit.self, of: { WhatsNewFit(window: $0.size.width) }) { whatsNewFit = $0 }
        // The bar's tabs and `…` are the board's glass controls (D336); the tiles and a sheet's own buttons are content and stay solid.
        .environment(\.lookGlassControls, material == .glass)
    }

    private var menu: [LookMenuItem] {
        [LookMenuItem(title: "Edit Board", enabled: edit != nil, action: { edit?() }),
         LookMenuItem(title: "Search", enabled: searchable, key: "k", action: openSearch)]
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
        .accessibilityPress(open)
        .accessibilityLabel(words)
        .accessibilityAddTraits(.isButton)
    }
}
