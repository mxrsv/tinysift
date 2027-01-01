import Foundation

// The board as three tabs beside Settings (spec 2026-12-13-widget-board, D310): Clean, Apps and Monitor, each with its own tiles. A logic
// file: `BoardView` draws the picked page's tiles, and the top bar draws the tabs.
//
// Public API
//   BoardPage                     the board's pages, in the order of their tabs
//   BoardTab                      a step of the top bar's control: one of the board's pages, or Settings
//   AppState.boardTab             the step picked now
//   AppState.pick(_:)             a press on a step
//   AppState.show(_: BoardPage)   the board on that page
//   AppState.boardAttention       the pages with a tile that runs low, for the dot on their tabs

enum BoardPage: String, CaseIterable, Sendable {
    case clean = "Clean", apps = "Apps", monitor = "Monitor"

    /// Its tiles, as Edit Board saves their order.
    var strip: BoardStripID {
        switch self {
        case .clean: .cleanPage
        case .apps: .appsPage
        case .monitor: .monitorPage
        }
    }
}

enum BoardTab: Hashable {
    case page(BoardPage)
    case settings

    /// `Scan Everything` scans Clean's tools, so it stands on Clean alone, where the disk chip gives it its room: the four tabs
    /// leave none for both, and Clean's own Disk tile warns (D285).
    var holdsEverything: Bool { self == .page(.clean) }

    var holdsChip: Bool { self != .page(.clean) }

    static let shown = BoardPage.allCases.map(BoardTab.page) + [.settings]

    var title: String {
        switch self {
        case .page(let page): page.rawValue
        case .settings: MainWindowTab.settings.rawValue
        }
    }
}

extension AppState {
    var boardTab: BoardTab { settingsShowing ? .settings : .page(boardPage) }

    /// The top bar stays in reach over an open Search, which a press here closes.
    func pick(_ tab: BoardTab) {
        closeSearch()
        switch tab {
        case .settings: showSettings()
        case .page(let page): show(page)
        }
    }

    /// An open sheet stays: Search and the menu bar open one over any page.
    func show(_ page: BoardPage) {
        boardPage = page
        showBoard()
    }

    /// Whether what a Clean flies between, Smart Clean, its tools, the Disk and the Trash, is on the page shown.
    var boardShowsClean: Bool { boardPage == .clean }

    /// The pages with a shown tile that runs low (D259): the disk on Clean; the battery, the heat or an agent's limit on Monitor. A tile
    /// hidden in Edit Board asks for nothing.
    var boardAttention: Set<BoardPage> {
        let hidden = boardEditor.arrangement.hidden
        func low(_ tiles: [BoardTileContent]) -> Bool { tiles.contains { $0.low && !hidden.contains(BoardArrangement.key($0.id)) } }
        var pages: Set<BoardPage> = []
        if low([BoardSystem.disk(storage.diskCapacity ?? machine?.disk, missing: .warming)]) { pages.insert(.clean) }
        // Through the tab's own rules, so the dot never warns of what its tile does not.
        let limits = readsAgents ? BoardMonitor.grained(BoardAgents.limitTiles(boardLimits(now: Date()), tab: false), facts: BoardMonitor.Facts()) : []
        if low([BoardMonitor.battery(machine?.battery), BoardMonitor.heat(statsFacts.thermal.level)].compactMap { $0 } + limits) {
            pages.insert(.monitor)
        }
        return pages
    }
}
