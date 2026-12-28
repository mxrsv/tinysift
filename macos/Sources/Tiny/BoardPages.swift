import Foundation

// The board as three tabs beside Settings (spec 2026-12-13-widget-board, D310): Clean, Apps and Monitor, each with its own rows. A logic
// file: `BoardView` draws the picked page's rows, and the top bar draws the tabs.
//
// Public API
//   BoardTabsSwitch               whether the board has its three tabs; off, one board and Settings
//   BoardPage                     the board's pages, in the order of their tabs
//   BoardTab                      a step of the top bar's control: the board, one of its pages, or Settings
//   AppState.boardTab             the step picked now
//   AppState.pick(_:)             a press on a step
//   AppState.show(_: BoardPage)   the board on that page
//   AppState.boardAttention       the pages with a tile that runs low, for the dot on their tabs

/// Whether the board is split into Clean, Apps and Monitor, with its tiles a quarter larger (D311): on in development and canary builds,
/// where the Develop menu turns it off and on; off in a release until the owner says it is on. Checks set `override`.
enum BoardTabsSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.boardTabs) }
}

enum BoardPage: String, CaseIterable, Sendable {
    case clean = "Clean", apps = "Apps", monitor = "Monitor"
}

enum BoardTab: Hashable {
    /// The one board, while the switch is off.
    case board
    case page(BoardPage)
    case settings

    /// `Scan Everything` scans Clean's tools, so with the tabs it stands on Clean alone, where the disk chip gives it its room: the four tabs
    /// leave none for both, and Clean's own Disk tile warns. The one board keeps its room on Settings, so the chip stands still (D285).
    var holdsEverything: Bool {
        switch self {
        case .board: true
        case .page(let page): page == .clean
        case .settings: !BoardTabsSwitch.isOn
        }
    }

    var holdsChip: Bool { self != .page(.clean) }

    static var shown: [BoardTab] { (BoardTabsSwitch.isOn ? BoardPage.allCases.map(BoardTab.page) : [.board]) + [.settings] }

    var title: String {
        switch self {
        case .board: MainWindowTab.board.rawValue
        case .page(let page): page.rawValue
        case .settings: MainWindowTab.settings.rawValue
        }
    }
}

extension AppState {
    var boardTab: BoardTab {
        if settingsShowing { return .settings }
        return BoardTabsSwitch.isOn ? .page(boardPage) : .board
    }

    /// The top bar stays in reach over an open Search, which a press here closes.
    func pick(_ tab: BoardTab) {
        closeSearch()
        switch tab {
        case .settings: showSettings()
        case .board: showBoard()
        case .page(let page): show(page)
        }
    }

    /// An open sheet stays: Search and the menu bar open one over any page.
    func show(_ page: BoardPage) {
        boardPage = page
        showBoard()
    }

    /// Whether what a Clean flies between, Smart Clean, its tools, the Disk and the Trash, is on the page shown.
    var boardShowsClean: Bool { !BoardTabsSwitch.isOn || boardPage == .clean }

    /// The pages with a shown tile that runs low (D259): the disk on Clean; the battery, the heat or an agent's limit on Monitor. A tile
    /// hidden in Edit Board asks for nothing.
    var boardAttention: Set<BoardPage> {
        guard BoardTabsSwitch.isOn else { return [] }
        let hidden = boardEditor.arrangement.hidden
        func low(_ tiles: [BoardTileContent]) -> Bool { tiles.contains { $0.low && !hidden.contains(BoardArrangement.key($0.id)) } }
        var pages: Set<BoardPage> = []
        if low([BoardSystem.disk(storage.diskCapacity ?? machine?.disk, missing: .warming)]) { pages.insert(.clean) }
        let limits = readsAgents ? BoardAgents.limitTiles(boardLimits(now: Date()), tab: false) : []
        if low([BoardMonitor.battery(machine?.battery), BoardMonitor.heat(statsFacts.thermal.level)].compactMap { $0 } + limits) {
            pages.insert(.monitor)
        }
        return pages
    }
}
