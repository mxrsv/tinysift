import SwiftUI

// The widget board's window (spec 2026-12-13-widget-board, build steps 1 and 2): the top bar and the five strips, drawn in place of the
// sidebar window while `WidgetBoardSwitch` is on (development builds only). The board is the window's Overview: a tile opens the page that
// holds the same thing until its sheet is designed, and choosing Overview in that page's sidebar comes back here.
//
// Public API
//   BoardWindow(state:)      the board on the window's live state: what `ProcessesView` draws while the switch is on and Overview is shown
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
}

/// The board on the window's state. Each strip lives in its own host view so 1–2 s `systemUsage` ticks redraw only SYSTEM and AGENTS,
/// never recomputing Smart Clean, Tools, Apps or the top bar; `TimelineView` clocks stay scoped to the strips that show scan ages.
struct BoardWindow: View {
    let state: AppState
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        BoardView(
            searchable: state.shows(.search),
            openSearch: { state.statsSearchOpen = true },
            topBar: { BoardTopBarHost(state: state, openChip: { open(.screen(.storage)) }, openSearch: { state.statsSearchOpen = true },
                                      openSettings: { openSettings() }) },
            system: { BoardSystemHost(state: state, open: open) },
            clean: { BoardCleanHost(state: state, open: open) },
            toolsAndApps: { BoardToolsAndAppsHost(state: state, open: open) },
            agents: { BoardAgentsHost(state: state, open: open) }
        )
        // Login Items load on their own, as Applications does (spec, inferred): one read-only read, never repeated here.
        .onAppear { state.loginItems.readIfNeeded() }
    }

    private func open(_ target: BoardTarget) {
        switch target {
        case .screen(.largeFiles): state.openLargeFiles()
        case .screen(let screen): state.screen = screen
        case .smartClean: state.openCleanReview()
        case .smartCleanScan: state.findSpaceToClean()
        case .cleanGroup(let id): state.openCleanReview(card: id)
        case .session(let id):
            state.open(.item(.agents, .session(id, directory: state.agentSessions.first { $0.id == id }?.directory)))
        }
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
        BoardTopBar(chip: chip, searchable: state.shows(.search), openChip: openChip, openSearch: openSearch, openSettings: openSettings)
    }
}

private struct BoardSystemHost: View {
    let state: AppState
    let open: (BoardTarget) -> Void

    var body: some View {
        let capacity = state.storage.diskCapacity ?? state.machine?.disk
        let system = BoardSystem(usage: state.systemUsage, capacity: capacity, sampling: state.sampledAt == nil && state.listError == nil,
                                 awaitsDisk: state.awaitsDiskReading)
        BoardTilesStrip(label: BoardSystem.label, tiles: system.tiles, open: open)
    }
}

private struct BoardCleanHost: View {
    let state: AppState
    let open: (BoardTarget) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let clean = state.clean
            let source = OverviewCleanLists.source(clean: clean, now: context.date)
            let pills = Dictionary(clean.smartCards.map { ($0.card.id, $0.card.pill) }, uniquingKeysWith: { first, _ in first })
            let kept = clean.lastScan?.standing(at: context.date) == .stale ? nil : clean.lastScan
            let model = BoardClean(phase: source.phase, cards: source.cards, lastScan: kept, pills: pills, failed: clean.scanFailed,
                                   now: context.date)
            BoardTilesStrip(label: BoardClean.label, tiles: model.tiles, open: open)
        }
    }
}

private struct BoardToolsAndAppsHost: View {
    let state: AppState
    let open: (BoardTarget) -> Void

    var body: some View {
        let listed = NavigationSections.listed
        let hasTools = BoardLayout.toolScreens.contains { screen in
            listed.contains(screen) && (screen != .docker || DockerPageSwitch.isOn)
        }
        BoardToolsAndAppsRow {
            if hasTools {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let found = Dictionary(uniqueKeysWithValues: AppState.foundScreens.map {
                        ($0, BoardTools.Found(page: state.pageFound($0), kept: state.foundTotals[$0.rawValue]))
                    })
                    let model = BoardTools(listed: listed, found: found, docker: docker,
                                           largeFilesFloor: state.largeFiles.filter.floorShort, now: context.date)
                    BoardTilesStrip(label: BoardTools.label, tiles: model.tiles, open: open)
                }
            }
            BoardTilesStrip(label: BoardApps.label, tiles: appsModel.tiles, open: open)
        }
    }

    private var docker: BoardTools.Docker? {
        guard DockerPageSwitch.isOn else { return nil }
        switch state.docker.phase {
        case .idle: return .idle
        case .scanning: return .scanning
        case .failed: return .failed
        case .ready(let report): return .found(DockerModel.total(report), runtime: DockerModel.runtimeName(report.runtime))
        case .unavailable(let scan): return .unavailable(LookDockerPage.title(scan))
        }
    }

    private var appsModel: BoardApps {
        let installed: BoardApps.Count = switch state.uninstall.listing {
        case .loaded(let apps): .count(apps.count)
        case .failed: .failed
        case .idle, .loading, .waiting: .reading
        }
        let updates: Int? = if case .loaded(let items) = state.cask.outdated { items.count } else { nil }
        let login = state.loginItems
        let on: BoardApps.Count = switch login.phase {
        case .loaded: .count(login.rows.filter(\.on).count)
        case .reading: login.readAt == nil ? .reading : .count(login.rows.filter(\.on).count)
        case .idle: .reading
        case .failed: .failed
        }
        return BoardApps(installed: installed, updates: updates, loginItemsOn: on)
    }
}

private struct BoardAgentsHost: View {
    let state: AppState
    let open: (BoardTarget) -> Void

    var body: some View {
        let now = state.sampledAt.map { _ in Date() } ?? Date()
        let limits: [BoardAgents.Limit] = if state.readsAgents {
            state.agentLimits.tiles(at: now, offerCollapsed: state.claudeOfferCollapsed, note: state.claudeLimitsError).compactMap { tile in
                switch tile.content {
                case .windows(let windows):
                    guard let first = windows.first else { return nil }
                    let limit = OverviewLimit(tool: tile.tool, window: first, now: now)
                    return BoardAgents.Limit(tool: tile.tool, window: limit.window, percentLeft: limit.percentLeft, share: limit.share)
                case .unavailable:
                    return BoardAgents.Limit(tool: tile.tool, window: nil, percentLeft: 0, share: 0)
                case .waiting:
                    return BoardAgents.Limit(tool: tile.tool, window: nil, percentLeft: 0, share: 0, waiting: true)
                case .offer:
                    return nil
                }
            }
        } else { [] }
        let sessions = (state.readsAgents ? state.agentSessions : []).map {
            BoardAgents.Session(id: $0.id, tool: $0.tool, label: $0.label, cpu: $0.usage.cpuPercent)
        }
        BoardTilesStrip(label: BoardAgents.label, tiles: BoardAgents(limits: limits, sessions: sessions).tiles, open: open)
    }
}

/// The board: the top bar over the strips, centred in the window. TOOLS and APPS share a row (D16) and wrap strip by strip when the
/// window is too narrow for both (D42). Both the live window (`BoardWindow`, with isolated per-strip hosts) and snapshot scenes
/// (`init(content:)`) draw through this one layout.
struct BoardView<TopBar: View, System: View, Clean: View, ToolsAndApps: View, Agents: View>: View {
    let searchable: Bool
    let openSearch: () -> Void
    @ViewBuilder let topBar: () -> TopBar
    @ViewBuilder let system: () -> System
    @ViewBuilder let clean: () -> Clean
    @ViewBuilder let toolsAndApps: () -> ToolsAndApps
    @ViewBuilder let agents: () -> Agents

    var body: some View {
        VStack(spacing: 0) {
            topBar()
            // The strips scroll only when the window is shorter than them: at the minimum width APPS wraps below TOOLS and the board
            // takes five rows (D42, D52). The top bar stays.
            ScrollView(.vertical) {
                VStack(spacing: BoardLayout.stripGap) {
                    system()
                    clean()
                    toolsAndApps()
                    agents()
                }
                .frame(maxWidth: .infinity)
                .padding(BoardLayout.stripGap)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Theme.Look.Board.window)
        // ⌘K opens Search from anywhere on the board (D23); the `…` menu shows the key.
        .background(MenuShortcut(key: "k", disabled: !searchable, action: openSearch))
    }
}

extension BoardView where TopBar == AnyView, System == AnyView, Clean == AnyView, ToolsAndApps == AnyView, Agents == AnyView {
    /// Snapshot and plain-value entry point: draws all five strips from one `BoardContent` value.
    init(content: BoardContent, searchable: Bool = true, open: @escaping (BoardTarget) -> Void = { _ in },
         openSearch: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.searchable = searchable
        self.openSearch = openSearch
        topBar = { AnyView(BoardTopBar(chip: content.chip, searchable: searchable, openChip: { open(.screen(.storage)) },
                                       openSearch: openSearch, openSettings: openSettings)) }
        system = { AnyView(BoardTilesStrip(label: BoardSystem.label, tiles: content.system.tiles, open: open)) }
        clean = { AnyView(BoardTilesStrip(label: BoardClean.label, tiles: content.clean.tiles, open: open)) }
        toolsAndApps = {
            AnyView(BoardToolsAndAppsRow {
                if !content.tools.tiles.isEmpty { BoardTilesStrip(label: BoardTools.label, tiles: content.tools.tiles, open: open) }
                BoardTilesStrip(label: BoardApps.label, tiles: content.apps.tiles, open: open)
            })
        }
        agents = { AnyView(BoardTilesStrip(label: BoardAgents.label, tiles: content.agents.tiles, open: open)) }
    }
}

private struct BoardToolsAndAppsRow<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: BoardLayout.stripGap) { content() }
            VStack(spacing: BoardLayout.stripGap) { content() }
        }
    }
}

private struct BoardTilesStrip: View {
    let label: String
    let tiles: [BoardTileContent]
    let open: (BoardTarget) -> Void

    var body: some View {
        BoardStrip(label: label) {
            ForEach(tiles) { tile in
                BoardTile(content: tile, open: tile.target.map { target in { open(target) } })
            }
        }
    }
}

/// The top bar (D2, D3, D23, D45): the TinySift wordmark after the window's buttons, `Board · Agents` in the middle, then the disk chip
/// and the round `…` with Search and Settings…. The Agents tab is not built yet, so its step is off; Edit Board comes in step 5.
private struct BoardTopBar: View {
    let chip: String?
    let searchable: Bool
    let openChip: () -> Void
    let openSearch: () -> Void
    let openSettings: () -> Void

    enum Tab: Hashable { case board, agents }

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
                    .padding(.trailing, Theme.Space.s4)
            }
            LookSegmented(items: [LookSegmented<Tab>.Item(id: .board, title: "Board"),
                                  LookSegmented<Tab>.Item(id: .agents, title: "Agents", enabled: false, help: "Not built yet")],
                          picked: .board, label: "View", compact: true) { _ in }
                .fixedSize()
        }
        .frame(height: BoardLayout.topBar)
    }

    private var menu: [LookMenuItem] {
        [LookMenuItem(title: "Search", enabled: searchable, key: "k", action: openSearch),
         LookMenuItem(title: "Settings…", key: ",", action: openSettings)]
    }
}

/// The disk chip (D45): an orange dot and the alert's words on the app's warning wash. A click opens what the Startup disk tile opens.
private struct BoardChipView: View {
    let words: String
    let open: () -> Void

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
        .statsActivatable(cornerRadius: LookToolbarLayout.control / 2) { open() }
        .handCursor()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
        .accessibilityAddTraits(.isButton)
    }
}
