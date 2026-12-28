import AppKit
import Foundation
import TinyEngine

/// The board's three tabs (spec 2026-12-13-widget-board, D310), the tiles a quarter larger (D311) and the Monitor tab's own (D312). The switch
/// is off in every other suite, so each check here runs with it on.
@MainActor enum BoardPagesTests {
    static func run() throws {
        BoardTabsSwitch.override = true
        defer { BoardTabsSwitch.override = nil }
        try theBarHasATabForEachPage()
        try everyStripIsOnOnePageAndTheFullOnesFillIt()
        try theWindowIsOneSize()
        try aRowMovesOnItsOwnPage()
        try theToolsKeepTheirOldOrder()
        try aStripWrapsAtFourUnits()
        try aDragCrossesLines()
        try theFigureSaysWhatItCounts()
        try theAppsTabHasItsTiles()
        try theMonitorTilesSayTheirReadings()
        try theTabsSwitchPages()
        try everyCaptionTryHasItsOwnID()
        print("PASS: 12 board tab checks (a tab for each page, every strip on one page and none wider than four units, one window size, rows move on their page, TOOLS keeps CLEAN's order, a strip wraps, a drag crosses lines, a unit beside its number, the Apps and Monitor tiles, a press on a tab, a caption's tries told apart)")
    }

    private static func tile(_ id: String, _ width: BoardLayout.Width = .one) -> BoardTileContent {
        BoardTileContent(id: id, label: id, glyph: .symbol("doc"), width: width, state: .value("1 GB"))
    }

    /// A layout as the defaults hold it.
    private static func saved(_ json: String) throws -> BoardArrangement { try JSONDecoder().decode(BoardArrangement.self, from: Data(json.utf8)) }

    private static func theBarHasATabForEachPage() throws {
        try check(BoardTab.shown.map(\.title) == ["Clean", "Apps", "Monitor", "Settings"], "the tabs: \(BoardTab.shown.map(\.title))")
        try check(BoardTab.shown.filter(\.holdsEverything) == [.page(.clean)], "Scan Everything stands on Clean")
        try check(BoardTab.shown.allSatisfy { $0.holdsEverything != $0.holdsChip }, "and the disk chip on every other tab: there is no room for both")
        BoardTabsSwitch.override = false
        defer { BoardTabsSwitch.override = true }
        try check(BoardTab.shown.allSatisfy { $0.holdsEverything && $0.holdsChip }, "off: the top bar keeps both")
        try check(BoardTab.shown == [.board, .settings], "off: the board and Settings")
        try check(BoardStripID.allCases == [.storage, .apps, .clean, .system, .agents] && BoardRowID.allCases.count == 3, "off: the one board's strips")
    }

    private static func everyStripIsOnOnePageAndTheFullOnesFillIt() throws {
        let strips = BoardPage.allCases.flatMap { page in BoardArrangement().rowOrder(on: page).flatMap(\.strips) }
        try check(strips == BoardStripID.allCases, "every strip is on one page, in its order: \(strips)")
        try check(BoardArrangement().rowOrder(on: .monitor) == [.system, .agents, .activity], "Monitor's rows")
        let four = BoardLayout.Width.four.points
        func width(_ tiles: [BoardTileContent]) -> CGFloat {
            BoardLayout.tileFrames(tiles.map(\.width.points), room: BoardLayout.stripRoom).reduce(CGRect.zero) { $0.union($1) }.width
        }
        for listed in [BoardLayout.toolScreens, BoardLayout.toolScreens.filter { $0 != .docker }] {
            let tools = BoardTools(listed: listed, found: [:], docker: listed.contains(.docker) ? .idle : nil, largeFilesFloor: "100 MB", now: Date()).tiles
            let smart = BoardClean(phase: .never, cards: [], lastScan: nil, pills: [:], now: Date()).smart
            let clean = BoardClean.strip(smart: smart, tools: tools)
            try check(clean.map(\.id) == [BoardClean.smartCleanID, AppState.Screen.projects.rawValue], "CLEAN: \(clean.map(\.id))")
            try check(width(clean) == four && width(BoardTools.strip(tools)) == four, "CLEAN and TOOLS fill their rows, Docker listed or not")
        }
        for battery in [true, false] {
            let extras = (battery ? [tile(BoardMonitor.batteryID)] : []) + [BoardMonitor.heat(.nominal)]
            let system = BoardSystem(usage: nil, capacity: nil, sampling: false, awaitsDisk: false, trash: tile("trash"), extras: extras)
            try check(system.storage.contains(where: \.barLane), "STORAGE keeps the lane a measurement's bar takes")
            try check(width(system.tiles) == four && width(system.storage) == four, "SYSTEM and STORAGE fill their rows, a battery or none")
        }
        try check(width(apps().tiles) == four, "APPS fills its row")
        let activity = [BoardMonitor.sessions([]), BoardMonitor.network(nil, unit: .bytes, line: .empty, sampling: true), BoardMonitor.ports(.loading)]
        try check(width(activity) == four, "ACTIVITY fills its row")
        // MANAGE and AGENTS hold what there is.
        try check(width(apps().manage) < four, "MANAGE hugs its one tile")
    }

    private static func theWindowIsOneSize() throws {
        let window = BoardLayout.defaultWindow(listed: BoardLayout.toolScreens)
        try check(window == CGSize(width: BoardLayout.Tabs.width, height: BoardLayout.Tabs.height), "the tabs' window")
        try check(window.width == BoardLayout.sheetWidth + 2 * BoardLayout.sheetInset, "a sheet keeps its whole width: \(window.width)")
        for page in BoardPage.allCases { try check(BoardArrangement().rowOrder(on: page).count <= BoardLayout.Tabs.rows, "\(page) fits the window") }
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)
        let resized = BoardLayout.Tabs.frame(from: CGRect(x: 100, y: 200, width: 1000, height: 700), in: screen)
        try check(resized.midX == 600 && resized.maxY == 900 && resized.size == window, "a kept window keeps its middle and its top: \(resized)")
        let corner = BoardLayout.Tabs.frame(from: CGRect(x: 1300, y: -300, width: 1000, height: 500), in: screen)
        try check(screen.contains(corner), "and stays whole on its screen: \(corner)")
    }

    private static func aRowMovesOnItsOwnPage() throws {
        var layout = try saved(#"{"order":{},"hidden":[],"rows":["systemAndAgents","clean","storageAndApps"]}"#)
        let last = layout.rowOrder(on: .clean)[2]
        try check(!layout.canMove(last, by: 1) && layout.canMove(last, by: -1), "the last row of a page goes only up")
        let first = layout.rowOrder(on: .monitor)
        try check(!layout.canMove(first[0], by: -1) && layout.canMove(first[0], by: 1), "the first row of a page goes only down")
        layout.move(first[0], by: 1)
        try check(layout.rowOrder(on: .monitor) == [first[1], first[0], first[2]], "it changes places with the next: \(layout.rowOrder(on: .monitor))")
        try check(layout.rowOrder(on: .apps) == [.apps, .manage], "the other pages stay")
        var unlimited = BoardArrangement()
        let drawn: Set<BoardStripID> = [.system, .activity, .apps]
        unlimited.move(.system, by: 1, drawn: drawn)
        try check(unlimited.rowOrder(on: .monitor).filter { $0 != .agents } == [.activity, .system], "a step passes a row that shows, not one with no strip")
        try check(!unlimited.canMove(.apps, by: 1, drawn: drawn), "and APPS with no MANAGE under it has nowhere down")
        BoardTabsSwitch.override = false
        defer { BoardTabsSwitch.override = true }
        try check(layout.rowOrder == [.systemAndAgents, .clean, .storageAndApps], "and so does the one board's order: \(layout.rowOrder)")
    }

    private static func theToolsKeepTheirOldOrder() throws {
        let tools = ["large-files", "duplicates", "browsers"].map { tile($0) }
        let old = #""clean":["browsers","projects","duplicates","large-files"]"#
        let first = try saved("{\"order\":{\(old)},\"hidden\":[],\"rows\":[]}")
        try check(first.arranged(tools, in: .tools).shown.map(\.id) == ["browsers", "duplicates", "large-files"], "TOOLS starts in CLEAN's saved order")
        let own = try saved("{\"order\":{\(old),\"cleanTools\":[\"duplicates\",\"browsers\",\"large-files\"]},\"hidden\":[],\"rows\":[]}")
        try check(own.arranged(tools, in: .tools).shown.map(\.id) == ["duplicates", "browsers", "large-files"], "then in its own")
    }

    private static func aStripWrapsAtFourUnits() throws {
        let frames = BoardLayout.tileFrames([210, 210, 210], room: BoardLayout.stripRoom)
        try check(frames.map(\.origin) == [.zero, CGPoint(x: 220, y: 0), CGPoint(x: 0, y: 110)], "a third limit stands under the first: \(frames)")
        try check(BoardLayout.tileFrames([210, 210, 210], room: nil).allSatisfy { $0.minY == 0 }, "with no room given it is one line")
        let large = BoardLayout.tileFrames([100, 100], room: nil, size: .large)
        try check(large == [CGRect(x: 0, y: 0, width: 125, height: 125), CGRect(x: 137.5, y: 0, width: 125, height: 125)], "a quarter larger both ways: \(large)")
    }

    private static func aDragCrossesLines() throws {
        let frames = BoardLayout.tileFrames([210, 210, 210], room: BoardLayout.stripRoom)
        try check(BoardDragMath.target(frames: frames, from: 2, translation: CGSize(width: -10, height: -110)) == 0, "the lower tile dragged up lands first")
        try check(BoardDragMath.target(frames: frames, from: 0, translation: CGSize(width: 20, height: 110)) == 2, "the first dragged down lands last")
        try check(BoardDragMath.target(frames: frames, from: 1, translation: .zero) == 1, "a tile not moved keeps its place")
        try check(BoardDragMath.line(frames: frames, from: 0, target: 2) == CGPoint(x: 215, y: 110), "the line stands on the lower line of tiles")
        try check(BoardDragMath.isInside(CGPoint(x: 50, y: 160), widths: [.two, .two, .two]), "the lower line is on the strip")
        try check(!BoardDragMath.isInside(CGPoint(x: 50, y: 160), widths: [.two, .two]), "and off a strip with one line")
    }

    private static func theFigureSaysWhatItCounts() throws {
        for (figure, number, unit) in [("60 apps", "60", " apps"), ("1 app", "1", " app"), ("10 ready", "10", " ready"), ("55 on", "55", " on"),
                                       ("6 open", "6", " open"), ("2.4 MB/s down", "2.4", " MB/s down"), ("19.2 Mbps down", "19.2", " Mbps down")] {
            let split = BoardFigure.split(figure)
            try check(split?.number == number && split?.unit == unit, "\(figure): \(String(describing: split))")
        }
        for whole in ["36%", "142", "Up to date", "Nominal"] { try check(BoardFigure.split(whole) == nil, "\(whole) is one figure") }
    }

    private static func apps(installed: BoardApps.Count = .count(60), updates: Int? = 10, outdated: BoardApps.Updates = .count(10),
                             leftovers: Bool = true) -> BoardApps {
        BoardApps(installed: installed, updates: updates, loginItemsOn: .count(55), outdated: outdated, leftovers: leftovers)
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
        try check(apps().manage.map(\.target) == [.leftovers] && apps(leftovers: false).manage.isEmpty, "MANAGE goes with the Leftovers list")
    }

    private static func theMonitorTilesSayTheirReadings() throws {
        try check(BoardMonitor.battery(.absent) == nil && BoardMonitor.battery(nil) == nil, "a Mac with no battery has no tile")
        try check(BoardMonitor.battery(.unreadable)?.state == .unavailable, "an unread battery says so")
        let battery = BoardMonitor.battery(.reading(BatteryReading(percent: 9, state: .low, minutes: 12)))
        try check(battery?.figure == "9%" && battery?.low == true && battery?.caption?.contains("12") == true, "low: \(String(describing: battery))")
        try check(!BoardMonitor.heat(.fair).low && BoardMonitor.heat(.serious).low, "heat asks for a look from serious")
        try check(BoardMonitor.network(nil, unit: .bytes, line: .empty, sampling: true).state == .warming, "the first sample is awaited")
        try check(BoardMonitor.network(nil, unit: .bytes, line: .empty, sampling: false).state == .unavailable, "and a missing one is said")
        try check(BoardMonitor.ports(.empty(caveat: "")).figure == "0 open" && BoardMonitor.ports(.failed("x")).state == .unavailable, "ports")
        let idle = BoardMonitor.sessions([BoardAgents.Session(id: "a", tool: .codex, label: "a", cpu: nil)])
        try check(idle.figure == "1 open" && idle.caption != nil && BoardMonitor.sessions([]).caption == nil, "sessions: \(idle)")
        try check(BoardAgents(limits: [], sessions: []).tiles.isEmpty, "AGENTS goes with no limit")
    }

    /// Two children of one `ViewThatFits` with the same id stop the app as it draws the board, at either size.
    private static func everyCaptionTryHasItsOwnID() throws {
        for size in [BoardTileSize.standard, .large] {
            let tries = BoardCaptionTry.all(["10 updates", nil, "10"], steps: size.captionSteps)
            try check(Set(tries.map(\.id)).count == tries.count && tries.count == 2 * size.captionSteps.count, "one id each: \(tries)")
            try check(tries.first == BoardCaptionTry(id: 0, words: "10 updates", step: size.captionSteps[0]) && tries.last?.words == "10", "the longest words first")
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
