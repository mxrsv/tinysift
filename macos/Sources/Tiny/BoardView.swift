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

/// The board on the window's state. Reads only what the samples and the pages already hold; `ProcessesView` keeps sampling and the
/// disk's capacity watch going, and Overview's screen keeps the agent limits read.
struct BoardWindow: View {
    @Bindable var state: AppState
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        // Scan ages ("2 days ago") move on with the clock, once a minute.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            BoardView(content: content(now: context.date), searchable: state.shows(.search),
                      open: open, openSearch: { state.statsSearchOpen = true }, openSettings: { openSettings() })
        }
        // Login Items load on their own, as Applications does (spec, inferred): one read-only read, never repeated here.
        .onAppear { state.loginItems.readIfNeeded() }
    }

    private func content(now: Date) -> BoardContent {
        let capacity = state.storage.diskCapacity ?? state.machine?.disk
        return BoardContent(
            system: BoardSystem(usage: state.systemUsage, capacity: capacity, sampling: state.sampledAt == nil && state.listError == nil,
                                awaitsDisk: state.awaitsDiskReading),
            clean: clean(now: now), tools: tools(now: now), apps: apps, agents: agents(now: now),
            chip: BoardChip.diskFull(capacity: capacity.map { BoardDiskReading(total: $0.totalBytes, available: $0.availableBytes) },
                                     alertOn: state.alertsOn && state.settings.alertsNotifying.contains(.diskFull),
                                     level: state.settings.alertLevels[.diskFull]))
    }

    /// Smart Clean's cards as Overview reads them: this session's scan, or the last one kept for 7 days after a relaunch.
    private func clean(now: Date) -> BoardClean {
        let clean = state.clean
        let layout = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
        let entries = clean.smartCards
        let catalogue = entries.map {
            OverviewCleanLists.Entry(id: $0.card.id, name: CleanCatalog.cardNames[$0.card.id] ?? $0.card.title, family: $0.family)
        }
        let refused = Set(catalogue.filter { layout.refused.contains($0.name) }.map(\.id))
        let source = OverviewCleanLists.source(mode: SmartCleanStatus.of(clean).mode, layout: layout, refused: refused, lastScan: clean.lastScan,
                                               catalogue: catalogue, now: now)
        let pills = Dictionary(entries.map { ($0.card.id, $0.card.pill) }, uniquingKeysWith: { first, _ in first })
        return BoardClean(phase: source.phase, cards: source.cards, lastScan: clean.lastScan?.standing(at: now) == .stale ? nil : clean.lastScan,
                          pills: pills, now: now)
    }

    private func tools(now: Date) -> BoardTools {
        let found = Dictionary(uniqueKeysWithValues: AppState.foundScreens.map {
            ($0, BoardTools.Found(page: state.pageFound($0), kept: state.foundTotals[$0.rawValue]))
        })
        return BoardTools(listed: NavigationSections.listed, found: found, docker: docker, largeFilesFloor: state.largeFiles.filter.floorShort,
                          now: now)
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

    private var apps: BoardApps {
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

    private func agents(now: Date) -> BoardAgents {
        let limits = state.agentLimits.tiles(at: now, offerCollapsed: state.claudeOfferCollapsed, note: state.claudeLimitsError).compactMap { tile -> BoardAgents.Limit? in
            switch tile.content {
            case .windows(let windows):
                guard let first = windows.first else { return nil }
                let limit = OverviewLimit(tool: tile.tool, window: first, now: now)
                return BoardAgents.Limit(tool: tile.tool, window: limit.window, percentLeft: limit.percentLeft, share: limit.share)
            case .unavailable:
                return BoardAgents.Limit(tool: tile.tool, window: nil, percentLeft: 0, share: 0)
            case .offer, .waiting:
                return nil
            }
        }
        let sessions = (state.readsAgents ? state.agentSessions : []).map {
            BoardAgents.Session(id: $0.id, tool: $0.tool, label: $0.label, cpu: $0.usage.cpuPercent)
        }
        return BoardAgents(limits: state.readsAgents ? limits : [], sessions: sessions)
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

/// The board: the top bar over the strips, centred in the window. TOOLS and APPS share a row (D16) and wrap strip by strip when the
/// window is too narrow for both (D42).
struct BoardView: View {
    let content: BoardContent
    var searchable = true
    var open: (BoardTarget) -> Void = { _ in }
    let openSearch: () -> Void
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            BoardTopBar(chip: content.chip, searchable: searchable, openChip: { open(.screen(.storage)) }, openSearch: openSearch,
                        openSettings: openSettings)
            // The strips scroll only when the window is shorter than them: at the minimum width APPS wraps below TOOLS and the board
            // takes five rows (D42, D51). The top bar stays.
            ScrollView(.vertical) {
                VStack(spacing: BoardLayout.stripGap) {
                    strip(BoardSystem.label, content.system.tiles)
                    strip(BoardClean.label, content.clean.tiles)
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: BoardLayout.stripGap) { toolsAndApps }
                        VStack(spacing: BoardLayout.stripGap) { toolsAndApps }
                    }
                    strip(BoardAgents.label, content.agents.tiles)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, BoardLayout.stripGap)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Theme.Look.Board.window)
        // ⌘K opens Search from anywhere on the board (D23); the `…` menu shows the key.
        .background(MenuShortcut(key: "k", disabled: !searchable, action: openSearch))
    }

    @ViewBuilder private var toolsAndApps: some View {
        if !content.tools.tiles.isEmpty { strip(BoardTools.label, content.tools.tiles) }
        strip(BoardApps.label, content.apps.tiles)
    }

    private func strip(_ label: String, _ tiles: [BoardTileContent]) -> some View {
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
