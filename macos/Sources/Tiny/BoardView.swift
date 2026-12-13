import SwiftUI
import TinyEngine

// The widget board's window (spec 2026-12-13-widget-board, build steps 1 and 2): the top bar and the five strips on the app's own
// readings, drawn in place of the sidebar window while `WidgetBoardSwitch` is on (development builds only). A tile other than SYSTEM's
// opens its feature's page for now (`AppState.open`); popovers, sheets and Edit Board come in later steps.
//
// Public API
//   BoardWindow(state:)        the board on the window's live readings: what `ProcessesView` draws while `AppState.boardShows`
//   BoardView(content:...)     the board itself, from plain values, so a scene draws what the window draws
//   BoardReadings.content(...) the board's content from the app's state: each strip from the model its page already reads

/// The board on the window's readings. Reads only what the app's states already hold; `ProcessesView` keeps sampling, the disk's
/// capacity watch and the limits' reads going.
struct BoardWindow: View {
    @Bindable var state: AppState
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        BoardView(content: BoardReadings.content(state), searchable: state.shows(.search),
                  openSearch: { state.statsSearchOpen = true }, openSettings: { openSettings() }, open: { state.open($0) })
    }
}

/// Where each strip's figures come from (spec "Tiles and their data"). Read on every draw, as Overview reads its cards.
@MainActor enum BoardReadings {
    static func content(_ state: AppState) -> BoardContent {
        let capacity = state.storage.diskCapacity ?? state.machine?.disk
        let system = BoardSystem(usage: state.systemUsage, capacity: capacity,
                                 sampling: state.sampledAt == nil && state.listError == nil, awaitsDisk: state.awaitsDiskReading)
        let used = capacity.map { $0.totalBytes > $0.availableBytes ? $0.totalBytes - $0.availableBytes : 0 }
        let chip = BoardChip.words(used: used, total: capacity?.totalBytes, on: state.settings.alertsNotifying, levels: state.settings.alertLevels)
        let reads = state.agentLimits
        let codex = reads.tools.contains(.codex) ? BoardAgents.shortWindow(AgentLimitTile(tool: .codex, outcome: reads.codex, at: Date())) : nil
        return BoardContent.make(system: system, clean: BoardClean.make(clean(state.clean)), tools: tools(state),
                                 applications: BoardApps.applications(applications(state.uninstall), updates: updates(state.cask)),
                                 loginItems: BoardApps.loginItems(loginItems(state.loginItems)), codex: codex, sessions: sessions(state), chip: chip)
    }

    /// Smart Clean's mode, its cards and the kept result, as Overview's cleanup card reads them (`OverviewCleanCard.input`).
    static func clean(_ clean: CleanState) -> BoardClean.Input {
        let status = SmartCleanStatus.of(clean)
        var input = BoardClean.Input(lastScan: clean.lastScan, offered: Set(clean.smartCards.map(\.card.id)), failed: clean.scanFailed,
                                     now: clean.currentDate)
        switch status.mode {
        case .idle: input.phase = .idle
        case .scanning: input.phase = .scanning(fraction: clean.scanTracker.fraction)
        case .results:
            input.phase = .results
            input.groups = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).cards
                .map { BoardClean.Group(id: $0.id, bytes: $0.availableBytes, mark: $0.available.mark) }
        }
        return input
    }

    /// Each tool's own scan (`AppState.pageFound` reads the same phases); its age from the kept totals (`SidebarFoundStore`).
    static func tools(_ state: AppState) -> BoardTools.Input {
        var input = BoardTools.Input()
        let large = kept(state, .largeFiles)
        switch state.largeFiles.phase {
        case .idle, .cancelled: input.largeFiles = large.map(result) ?? .never
        case .scanning: input.largeFiles = .scanning(last: nil)
        case .failed: input.largeFiles = .failed(last: nil)
        case .found:
            input.largeFiles = .result(figure: state.largeFiles.summary.files.formatted(), caption: "over \(state.largeFiles.filter.floorShort)",
                                       age: age(state, .largeFiles))
        }
        let duplicates = kept(state, .duplicates)
        switch state.duplicates.phase {
        case .notScanned: input.duplicates = duplicates.map(result) ?? .never
        case .scanning: input.duplicates = .scanning(last: duplicates?.figure)
        case .failed: input.duplicates = .failed(last: duplicates?.figure)
        case .empty, .results, .confirming, .moving, .done:
            let found = state.duplicates.foundFigure
            input.duplicates = .result(figure: BoardClean.figure(found.bytes, mark: found.mark), caption: BoardTools.inExtraCopies,
                                       age: age(state, .duplicates))
        }
        let projects = kept(state, .projects)
        switch state.projects.phase {
        case .idle: input.projects = projects.map(result) ?? .never
        case .scanning: input.projects = .scanning(last: projects?.figure)
        case .failed: input.projects = .failed(last: projects?.figure)
        case .ready:
            let totals = state.projects.totals
            input.projects = .result(figure: BoardClean.figure(totals.pickedBytes.saturatingAdd(totals.staysBytes), mark: .exact),
                                     caption: BoardTools.sleeping(totals.sleepingProjects), age: age(state, .projects))
        }
        if DockerPageSwitch.isOn {
            switch state.docker.phase {
            case .idle: input.docker = .never
            case .scanning: input.docker = .scanning(last: nil)
            case .failed: input.docker = .failed(last: nil)
            case .unavailable(let scan): input.docker = .absent(DockerModel.unavailableTitle(scan))
            // Docker's state keeps no scan time, so its tile has no age (D47 gap).
            case .ready(let report):
                input.docker = .result(figure: BoardClean.figure(DockerModel.total(report), mark: .exact), caption: DockerModel.runtimeName(report.runtime),
                                       age: nil)
            }
        }
        let browsers = kept(state, .browsers)
        if state.browsers.ownScanRunning {
            input.browsers = .scanning(last: nil)
        } else {
            switch state.browsers.phase {
            case .idle: input.browsers = browsers.map(result) ?? .never
            case .scanning: input.browsers = .scanning(last: nil)
            case .failed: input.browsers = .failed(last: nil)
            case .ready:
                let count = state.browsers.report?.browsers.count ?? 0
                input.browsers = .result(figure: count.formatted(), caption: BoardTools.browsers(count), age: age(state, .browsers))
            }
        }
        return input
    }

    /// A page's total kept from an earlier scan (`AppState.foundTotals`, 7 days): its size and how old it is.
    private static func kept(_ state: AppState, _ screen: AppState.Screen) -> (figure: String, age: String)? {
        let now = state.folderClock()
        guard let kept = state.foundTotals[screen.rawValue], kept.bytes > 0, kept.standing(at: now) != .stale else { return nil }
        return (BoardClean.figure(kept.bytes, mark: kept.mark), kept.age(at: now))
    }

    /// A kept total shown after a relaunch: the size the page found, `found` and its age.
    private static func result(_ kept: (figure: String, age: String)) -> BoardScanStanding {
        .result(figure: kept.figure, caption: BoardTools.found, age: kept.age)
    }

    private static func age(_ state: AppState, _ screen: AppState.Screen) -> String? {
        state.foundTotals[screen.rawValue]?.age(at: state.folderClock())
    }

    static func applications(_ uninstall: UninstallState) -> BoardApps.Read {
        switch uninstall.listing {
        case .idle, .loading, .waiting: .reading
        case .loaded(let apps): .read(apps.count)
        case .failed: .failed
        }
    }

    /// Homebrew's updates once the check has read them; nil before, or without Homebrew.
    static func updates(_ cask: CaskState) -> Int? {
        if case .loaded(let updates) = cask.outdated { return updates.count }
        return nil
    }

    static func loginItems(_ items: LoginItemsState) -> BoardApps.Read {
        if items.readAt != nil { return .read(items.page.on) }
        if case .failed = items.phase { return .failed }
        return .reading
    }

    /// The sessions of the tools that are on, once a process sample has been read.
    static func sessions(_ state: AppState) -> [BoardAgents.Session]? {
        guard state.readsAgents, state.sampledAt != nil else { return nil }
        return state.agentSessions.map { session in
            BoardAgents.Session(id: session.id, tool: session.tool, label: session.label, cores: OverviewSessions([session]).cores)
        }
    }
}

/// The board: the top bar over the rows of strips, centred in the window. A row that does not fit the window wraps strip by strip
/// (D42); nothing scrolls yet (a scrolling board needs the owner's yes in scripts/scroll-view-sites.txt).
struct BoardView: View {
    let content: BoardContent
    var searchable = true
    let openSearch: () -> Void
    let openSettings: () -> Void
    /// A tile's click; nil draws the board without clicks.
    var open: ((BoardDestination) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            BoardTopBar(chip: content.chip, searchable: searchable, openSearch: openSearch, openSettings: openSettings,
                        openChip: open.map { open in { open(.storage) } })
            GeometryReader { geometry in
                VStack(spacing: BoardLayout.stripGap) {
                    ForEach(Array(content.rows.enumerated()), id: \.offset) { _, row in
                        ForEach(BoardLayout.lines(row.map(\.width), width: geometry.size.width), id: \.self) { line in
                            HStack(alignment: .top, spacing: BoardLayout.stripGap) {
                                ForEach(line, id: \.self) { index in strip(row[index]) }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, BoardLayout.stripGap)
            }
        }
        .background(Theme.Look.Board.window)
        // ⌘K opens Search from anywhere on the board (D23); the `…` menu shows the key.
        .background(MenuShortcut(key: "k", disabled: !searchable, action: openSearch))
    }

    private func strip(_ strip: BoardStripContent) -> some View {
        BoardStrip(label: strip.label) {
            ForEach(strip.tiles) { BoardTile(content: $0, open: open) }
        }
    }
}

/// The top bar (D2, D3, D23, D45): the TinySift wordmark after the window's buttons, `Board · Agents` in the middle, then the warning
/// chip while the `diskFull` alert would fire and the round `…` with Edit Board (off until step 5), Search and Settings…. The Agents tab is
/// not built yet, so its step is off.
private struct BoardTopBar: View {
    let chip: String?
    let searchable: Bool
    let openSearch: () -> Void
    let openSettings: () -> Void
    /// The chip's click: the Startup disk sheet later (D31), the Storage page for now.
    let openChip: (() -> Void)?

    enum Tab: Hashable { case board, agents }

    var body: some View {
        ZStack {
            LookWindowDragArea()
            HStack(spacing: Theme.Space.s3) {
                Text(verbatim: "TinySift").font(.scaled(.label, .title)).foregroundStyle(Theme.Look.Board.value)
                    .padding(.leading, BoardLayout.windowButtons)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let chip { BoardWarningChip(words: chip, open: openChip) }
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
        [LookMenuItem(title: "Edit Board", enabled: false, action: {}),
         LookMenuItem(title: "Search", enabled: searchable, key: "k", action: openSearch),
         LookMenuItem(title: "Settings…", key: ",", action: openSettings)]
    }
}

/// The top bar's warning chip (D45; DESIGN.md "Board › Colour roles"): the app's line triangle and the alert's words in one orange
/// capsule, a machine alert only, never a tile's error (D38). A button while it opens something.
private struct BoardWarningChip: View {
    let words: String
    let open: (() -> Void)?

    var body: some View {
        let face = HStack(spacing: Theme.Space.s1 + Theme.Space.s1 / 2) {
            Image(systemName: "exclamationmark.triangle").font(.icon(.small)).foregroundStyle(Theme.Look.Board.warning)
            Text(words).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, Theme.Space.s3)
        .frame(height: LookToolbarLayout.control)
        .background(Theme.Look.Board.warningWash, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
        if let open {
            face.statsActivatable(cornerRadius: LookToolbarLayout.control / 2, action: open).help(words)
        } else {
            face
        }
    }
}

/// Back to Board: the sidebar window's way home while the board is on, beside the sidebar button (step 2 opens a feature's page there).
struct BoardBackButton: View {
    let state: AppState

    static let title = "Back to Board"

    var body: some View {
        LookIconButton(symbol: AppState.Screen.overview.icon, label: Self.title, height: LookToolbarLayout.control) { state.backToBoard() }
            .help(Self.title)
    }
}
