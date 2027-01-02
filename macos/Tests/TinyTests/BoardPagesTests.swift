import AppKit
import Foundation
import TinyEngine

/// The board's three tabs (spec 2026-12-13-widget-board, D310), the tiles a quarter larger (D311) and the Monitor tab's own (D312).
@MainActor enum BoardPagesTests {
    static func run() throws {
        try theBarHasATabForEachPage()
        try theWindowIsOneSize()
        try theTilesGrowWithTheWindow()
        try theFigureSaysWhatItCounts()
        try theAppsTabHasItsTiles()
        try theMonitorTilesSayTheirReadings()
        try theTabsSwitchPages()
        try everyCaptionTryHasItsOwnID()
        print("PASS: 8 board tab checks (a tab for each page, one window size, tiles that grow with the window, a unit beside its number, the Apps and Monitor tiles, a press on a tab, a caption's tries told apart)")
    }

    private static func theBarHasATabForEachPage() throws {
        try check(BoardTab.shown.map(\.title) == ["Clean", "Apps", "Monitor", "Settings"], "the tabs: \(BoardTab.shown.map(\.title))")
        try check(BoardTab.shown.filter(\.holdsEverything) == [.page(.clean)], "Scan Everything stands on Clean")
        try check(BoardTab.shown.allSatisfy { $0.holdsEverything != $0.holdsChip }, "and the disk chip on every other tab: there is no room for both")
    }

    private static func theWindowIsOneSize() throws {
        BoardGrowthSwitch.override = false
        defer { BoardGrowthSwitch.override = nil }
        let window = BoardLayout.defaultWindow
        try check(window == CGSize(width: BoardLayout.Tabs.width, height: BoardLayout.Tabs.height), "the tabs' window")
        try check(window.width == BoardLayout.sheetWidth + 2 * BoardLayout.sheetInset, "a sheet keeps its whole width: \(window.width)")
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)
        let resized = BoardLayout.Tabs.frame(from: CGRect(x: 100, y: 200, width: 1000, height: 700), in: screen)
        try check(resized.midX == 600 && resized.maxY == 900 && resized.size == window, "a kept window keeps its middle and its top: \(resized)")
        let corner = BoardLayout.Tabs.frame(from: CGRect(x: 1300, y: -300, width: 1000, height: 500), in: screen)
        try check(screen.contains(corner), "and stays whole on its screen: \(corner)")
    }

    /// The tiles fill the room with no scroll, and never pass it (D378).
    private static func theTilesGrowWithTheWindow() throws {
        func room(_ width: CGFloat, _ height: CGFloat) -> CGSize { CGSize(width: width, height: height - BoardLayout.topBar) }
        let least = BoardLayout.defaultWindow
        try check(BoardGrowth.size(in: room(least.width, least.height)) == .large && BoardGrowth.strip(.large) == BoardLayout.Tabs.strip, "the least window keeps today's tiles")
        try check(BoardGrowth.size(in: room(least.width, 1400)) == .large, "a taller one is no wider")
        let low = BoardGrowth.size(in: room(1400, 600))
        try check(low.scale == BoardTileSize.large.scale && low.cell > BoardTileSize.large.cell, "a low window scrolls and its tiles only widen: \(low)")
        let opening = BoardGrowth.size(in: room(BoardGrowth.opening.width, BoardGrowth.opening.height))
        try check(opening.growth > 1.19 && opening.growth < 1.22, "a fifth larger as the window first opens: \(opening.growth)")
        try check(BoardGrowth.size(in: room(5000, 5000)).growth <= BoardGrowth.most + 0.001, "a wall of a screen stops at the most")
        // A drag point by point, across and then down: most of its points lay out nothing.
        var drag: [BoardTileSize] = []
        for point in stride(from: CGFloat(0), to: 200, by: 1) {
            drag.append(BoardGrowth.size(in: room(960 + point, 880)))
            drag.append(BoardGrowth.size(in: room(1512, 780 + point)))
        }
        let across = stride(from: 2, to: drag.count, by: 1).filter { drag[$0] != drag[$0 - 2] }.count
        try check(across < drag.count / 4, "a drag of \(drag.count) points lays the tiles out \(across) times")
        for width in stride(from: CGFloat(800), through: 2600, by: 37) {
            for height in stride(from: CGFloat(600), through: 1500, by: 41) {
                let area = room(width, height), size = BoardGrowth.size(in: area), strip = BoardGrowth.strip(size)
                try check(strip <= area.width - 2 * BoardLayout.Tabs.sides + 0.01, "the strip fits \(width) by \(height): \(strip)")
                try check(strip <= BoardLayout.Tabs.strip * size.growth * BoardGrowth.widest + 0.01 * BoardLayout.Tabs.strip * BoardGrowth.widest,
                          "and keeps its proportions: \(strip) at \(size.growth)")
                let grid = (BoardGrid.frame(.init(column: 0, row: BoardGrid.rows - 1, width: 1, height: 1), unit: size.cell).maxY + 2 * BoardLayout.stripPadding) * size.scale
                let used = BoardLayout.Search.top + (BoardLayout.Search.height + BoardLayout.Search.gap) * size.growth + grid + BoardLayout.Tabs.margin
                try check(size.growth == 1 || used <= area.height + 0.01, "four rows with no scroll in \(width) by \(height): \(used)")
                let results = BoardLayout.Search.results(in: area, over: size)
                try check(results.width == min(strip, area.width - 2 * BoardLayout.Search.margin) && results.height >= 0, "Search opens as wide as its field")
            }
        }
        BoardGrowthSwitch.override = true
        defer { BoardGrowthSwitch.override = nil }
        let fresh = BoardLayout.Tabs.frame(from: CGRect(x: 276, y: 32, width: 960, height: 880), in: CGRect(x: 0, y: 0, width: 1512, height: 944))
        try check(fresh == CGRect(x: 276, y: 32, width: 960, height: 880), "a new window keeps the opening size: \(fresh)")
        let screen = CGRect(x: 0, y: 60, width: 1280, height: 715)
        let small = BoardLayout.Tabs.frame(from: CGRect(x: 160, y: 0, width: 960, height: 880), in: screen)
        try check(screen.contains(small) && small.width == 960 && small.height == 715, "cut to a small screen: \(small)")
    }

    private static func theFigureSaysWhatItCounts() throws {
        for (figure, number, unit) in [("60 apps", "60", " apps"), ("1 app", "1", " app"), ("10 ready", "10", " ready"), ("55 on", "55", " on"),
                                       ("6 open", "6", " open"), ("1 session", "1", " session"), ("12 sessions", "12", " sessions"), ("2.4 MB/s down", "2.4", " MB/s down"), ("19.2 Mbps down", "19.2", " Mbps down")] {
            let split = BoardFigure.split(figure)
            try check(split?.number == number && split?.unit == unit, "\(figure): \(String(describing: split))")
        }
        for whole in ["36%", "142", "Up to date", "Nominal"] { try check(BoardFigure.split(whole) == nil, "\(whole) is one figure") }
    }

    private static func apps(installed: BoardApps.Count = .count(60), updates: Int? = 10, outdated: BoardApps.Updates = .count(10)) -> BoardApps {
        BoardApps(installed: installed, updates: updates, loginItemsOn: .count(55), outdated: outdated)
    }

    private static func theAppsTabHasItsTiles() throws {
        let tiles = apps().tiles
        try check(tiles.map(\.id) == ["applications", "updates", "login-items"], "APPS: \(tiles.map(\.id))")
        try check(tiles.map(\.figure) == ["60 apps", "10 ready", "55 on"], "each figure with what it counts: \(tiles.map(\.figure))")
        try check(tiles.map(\.caption) == ["10 updates", nil, nil], "a caption only where it adds something: \(tiles.map(\.caption))")
        try check(apps(installed: .count(1), updates: 0, outdated: .count(0)).tiles.prefix(2).map(\.figure) == ["1 app", BoardApps.upToDate], "one app, up to date")
        try check(apps(outdated: .unchecked).tiles[1].state == .neverScanned, "not asked yet is not up to date")
        let partly = BoardApps(installed: .count(60), updates: 8, loginItemsOn: .count(55), outdated: .count(8), partly: true).tiles
        try check(partly[1].figure == "8+ ready" && partly[0].caption == "8+ updates", "a source not asked yet: \(partly.map(\.figure))")
        try check(partly[1].spoken.contains("at least 8 ready") && !partly[1].spoken.contains("+"), "VoiceOver: \(partly[1].spoken)")
        try check(BoardFigure.split("8+ ready")?.number == "8+", "the mark stays with its number")
        try check(apps(outdated: .failed).tiles[1].state == .unavailable, "a failed check has no figure")
        try check(apps().manage.map(\.target) == [.leftovers], "MANAGE holds the Leftovers list")
    }

    private static func theMonitorTilesSayTheirReadings() throws {
        try check(BoardMonitor.battery(.absent) == nil && BoardMonitor.battery(nil) == nil, "a Mac with no battery has no tile")
        try check(BoardMonitor.battery(.unreadable)?.state == .unavailable, "an unread battery says so")
        let battery = BoardMonitor.battery(.reading(BatteryReading(percent: 9, state: .low, minutes: 12)))
        try check(battery?.figure == "9%" && battery?.low == true && battery?.caption?.contains("12") == true, "low: \(String(describing: battery))")
        try check(!BoardMonitor.heat(.fair).low && BoardMonitor.heat(.serious).low, "heat asks for a look from serious")
        try check(battery?.lowFigure == true && BoardMonitor.heat(.serious).lowFigure && !BoardMonitor.heat(.fair).lowFigure,
                  "each in an orange figure (D312)")
        try check(BoardMonitor.network(nil, unit: .bytes, line: .empty, sampling: true).state == .warming, "the first sample is awaited")
        try check(BoardMonitor.network(nil, unit: .bytes, line: .empty, sampling: false).state == .unavailable, "and a missing one is said")
        try check(BoardMonitor.ports(.empty(caveat: "")).figure == "0 open" && BoardMonitor.ports(.failed("x")).state == .unavailable, "ports")
        let idle = BoardMonitor.sessions([BoardAgents.Session(id: "a", tool: .codex, label: "a", cpu: nil)])
        try check(idle.label == "Agents" && idle.figure == "1 session" && idle.caption != nil && BoardMonitor.sessions([]).caption == nil, "sessions: \(idle)")
        let unread = BoardMonitor.sessions(nil, sampling: true)
        try check(unread.state == .warming && unread.caption == nil && BoardMonitor.sessions(nil).state == .unavailable,
                  "a list that is not read yet is never `0 open`: \(unread)")
        try check(BoardMonitor.sessions([]).figure == "0 sessions", "a read list with no session says so")
        try check(BoardAgents(limits: []).tiles.isEmpty, "AGENTS goes with no limit")
    }

    /// Two children of one `ViewThatFits` with the same id stop the app as it draws the board.
    private static func everyCaptionTryHasItsOwnID() throws {
        for steps in [[TypeScale.Step.micro], [.title, .subfigure, .body]] {
            let tries = BoardCaptionTry.all(["10 updates", nil, "10"], steps: steps)
            try check(Set(tries.map(\.id)).count == tries.count && tries.count == 2 * steps.count, "one id each: \(tries)")
            try check(tries.first == BoardCaptionTry(id: 0, words: "10 updates", step: steps[0]) && tries.last?.words == "10", "the longest words first")
        }
    }

    private static func theTabsSwitchPages() throws {
        let state = AppState()
        try check(state.boardTab == .page(.clean) && state.boardShowsClean, "the window opens on Clean")
        state.pick(.page(.monitor))
        try check(state.boardTab == .page(.monitor) && !state.boardShowsClean && !state.boardRescans, "Monitor; ⌘R rescans nothing out of sight")
        state.pick(.settings)
        try check(state.boardTab == .settings, "Settings")
        state.pick(.page(.apps))
        try check(state.boardTab == .page(.apps) && !state.settingsShowing, "back on Apps")
        state.mainWindowClosed()
        try check(state.boardPage == .clean, "a window opened again is on Clean")
        state.openApplicationsSheet(leftovers: true)
        try check(state.boardSheet == .applications && state.boardAppsOnLeftovers, "the Leftovers tile opens its list")
        state.openApplicationsSheet()
        try check(!state.boardAppsOnLeftovers, "Applications opens on the apps")
        try check(state.boardAttention.isEmpty, "nothing read, nothing to look at")
    }
}
