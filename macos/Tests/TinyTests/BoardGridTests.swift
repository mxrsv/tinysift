import AppKit
import Foundation
import TinyEngine

/// The tabs' tiles in three sizes on one grid (spec 2026-12-13-widget-board, D350).
@MainActor enum BoardGridTests {
    static func run() throws {
        try theFirstOrderIsTheApprovedOne()
        try noSetOfTilesLeavesAHole()
        try aLoneSmallTileNeverStretches()
        try aThirdLimitKeepsFourRows()
        try theWindowHoldsFourRows()
        try aHiddenTileStaysHiddenAndTheOrderIsItsOwn()
        try everyTabIsAsWide()
        try aDragDropsBesideTheTileUnderIt()
        try aLargeTileSaysWhatStandsBehindItsFigure()
        try aLargeSmartCleanLeadsWithItsNumberAlone()
        try aLargeSmartCleanFromBeforeThisLaunch()
        try theRoundButtonStandsInTheFiguresRow()
        try aSmallNetworkTileKeepsItsRate()
        try aFigureStandsBesideWhatItCounts()
        try aFigureIsSaidOnce()
        try theArrowsCrossALargeTile()
        print("PASS: 16 board grid checks (the approved places, no hole for any set of tiles, no stretched small tile, four rows, the window, hiding and order, a drop and its line, a large tile's detail, Smart Clean's words and its round button, a small Network, a figure's icons, a figure said once, the arrow keys)")
    }

    private static func tile(_ id: String, _ width: BoardLayout.Width = .one) -> BoardTileContent {
        BoardTileContent(id: id, label: id, glyph: .symbol("doc"), width: width, state: .value("1 GB"))
    }

    private static func limit(_ tool: AgentTool, account: String? = nil, window: String? = "5-hour", left: Int = 50) -> BoardAgents.Limit {
        BoardAgents.Limit(tool: tool, account: account, window: window, percentLeft: left, share: Double(left) / 100)
    }

    private static func clean(docker: Bool = true) -> [BoardTileContent] {
        let listed = BoardLayout.toolScreens.filter { docker || $0 != .docker }
        let tools = BoardTools(listed: listed, found: [:], docker: docker ? .idle : nil, largeFilesFloor: "100 MB", now: Date()).tiles
        let smart = BoardClean(phase: .never, cards: [], lastScan: nil, pills: [:], now: Date()).smart
        return BoardGrid.clean(storage: [tile("disk", .three), tile("trash")], smart: smart, tools: tools)
    }

    private static func apps() -> [BoardTileContent] {
        BoardGrid.apps(BoardApps(installed: .count(60), updates: 10, loginItemsOn: .count(55), outdated: .count(10)),
                       icons: (0..<12).map { "/Applications/\($0).app" })
    }

    private static func monitor(battery: Bool = true, limits: [BoardAgents.Limit] = [limit(.claudeCode), limit(.codex)], windows: [BoardAgents.Limit] = [],
                                sessions: Bool = true) -> [BoardTileContent] {
        let system = [tile("cpu"), tile("memory")] + (battery ? [tile(BoardMonitor.batteryID)] : []) + [BoardMonitor.heat(.nominal)]
        let network = BoardMonitor.network(nil, unit: .bytes, line: .empty, sampling: true)
        return BoardGrid.monitor(system: system, limits: BoardAgents.limitTiles(limits, tab: false),
                                 activity: (sessions ? [BoardMonitor.sessions([])] : []) + [network, BoardMonitor.ports(.loading)], cpuLine: .empty, windows: windows)
    }

    /// `id@column,row widthxheight` for each tile.
    private static func places(_ tiles: [BoardTileContent]) -> [String] {
        BoardGrid.place(tiles).map { "\($0.id)@\($0.cell.column),\($0.cell.row) \($0.cell.width)x\($0.cell.height)" }
    }

    private static func theFirstOrderIsTheApprovedOne() throws {
        let screens = AppState.Screen.self
        let first = places(clean())
        try check(first == ["smart-clean@0,0 2x2", "disk@2,0 2x2", "\(screens.projects.rawValue)@0,2 2x1", "\(screens.largeFiles.rawValue)@2,2 2x1", "trash@0,3 1x1",
                            "\(screens.duplicates.rawValue)@1,3 1x1", "\(screens.browsers.rawValue)@2,3 1x1", "\(screens.docker.rawValue)@3,3 1x1"], "Clean: \(first)")
        let monitor = places(monitor())
        try check(monitor == ["cpu@0,0 2x2", "limit-claudeCode@2,0 2x2", "memory@0,2 1x1", "battery@1,2 1x1", "limit-codex@2,2 2x1", "network@0,3 1x1",
                              "heat@1,3 1x1", "sessions@2,3 1x1", "ports@3,3 1x1"], "Monitor: \(monitor)")
        let apps = places(apps())
        try check(apps == ["applications@0,0 2x2", "updates@2,0 2x1", "login-items@2,1 1x1", "leftovers@3,1 1x1"], "Apps: \(apps)")
        try check(places(clean(docker: false)).last == "\(screens.browsers.rawValue)@2,3 2x1", "without Docker the last tile takes its room")
        try check(places(Self.apps().filter { $0.id != "leftovers" }).last == "login-items@2,1 2x1", "and Login Items that of Leftovers")
    }

    /// Every way to hide tiles on every tab: each cell of the grid is covered once, and the rows are no more than four.
    private static func noSetOfTilesLeavesAHole() throws {
        for tiles in [clean(), clean(docker: false), apps(), monitor(), monitor(battery: false, limits: [limit(.codex)]), Array(monitor().reversed()), Array(apps().reversed())] {
            for hidden in 0..<(1 << tiles.count) - 1 {
                let shown = tiles.enumerated().filter { hidden & (1 << $0.offset) == 0 }.map(\.element)
                let cells = BoardGrid.place(shown).map(\.cell)
                let covered = cells.flatMap { cell in
                    (cell.row..<cell.row + cell.height).flatMap { row in (cell.column..<cell.column + cell.width).map { row * BoardGrid.columns + $0 } }
                }
                let rows = cells.map { $0.row + $0.height }.max() ?? 0
                try check(covered.sorted() == Array(0..<rows * BoardGrid.columns), "a hole or an overlap: \(places(shown))")
                try check(rows <= BoardGrid.rows, "more than four rows: \(places(shown))")
            }
        }
    }

    private static func aLoneSmallTileNeverStretches() throws {
        // No agents and no sessions: CPU gives up a row rather than leave Ports alone on a line four columns wide.
        let placed = BoardGrid.place(monitor(limits: [], sessions: false))
        try check(placed.first?.tile.tall == false && placed.allSatisfy { $0.cell.width <= 2 }, "\(places(monitor(limits: [], sessions: false)))")
    }

    private static func aThirdLimitKeepsFourRows() throws {
        let placed = BoardGrid.place(monitor(limits: [limit(.claudeCode), limit(.codex), limit(.codex, account: "work")]))
        try check(placed.map { $0.cell.row + $0.cell.height }.max() == 4, "four rows: \(placed.map(\.cell))")
        try check(placed[0].tile.tall && !placed[1].tile.tall, "the limit gives up a row before CPU does")
    }

    private static func theWindowHoldsFourRows() throws {
        let scale = BoardTileSize.large.scale
        let strip = (BoardGrid.frame(.init(column: 0, row: BoardGrid.rows - 1, width: 1, height: 1)).maxY + 2 * BoardLayout.stripPadding) * scale
        let room = BoardLayout.Tabs.height - BoardLayout.topBar - BoardLayout.Search.room(over: BoardLayout.Tabs.margin) - 2 * BoardLayout.Tabs.margin
        try check(strip <= room, "the grid fits the window with no scroll: \(strip) in \(room)")
        try check(BoardGrid.frame(.init(column: 0, row: 0, width: 4, height: 2)).size == CGSize(width: BoardLayout.Width.four.points(unit: BoardLayout.Tabs.unit), height: 210), "a cell is a tile and its gap")
    }

    private static func aHiddenTileStaysHiddenAndTheOrderIsItsOwn() throws {
        var layout = BoardArrangement()
        layout.hide("trash")
        let tiles = clean()
        try check(!layout.arranged(tiles, in: .cleanPage).shown.contains { $0.id == "trash" }, "a hidden tile is not on the grid")
        layout.move("disk", to: 5, in: .cleanPage, tiles: tiles)
        let shown = layout.arranged(tiles, in: .cleanPage).shown.map(\.id)
        try check(shown.first == "smart-clean" && shown.last != "smart-clean" && shown.firstIndex(of: "disk") == 6, "a tile moves past the others, Smart Clean stays: \(shown)")
        try check(Array(layout.order.keys) == [BoardStripID.cleanPage.rawValue], "and the other pages keep their order")
    }

    /// Every tab stands on the same cells, so changing tab never changes the strip's width (D373).
    private static func everyTabIsAsWide() throws {
        for (name, tiles) in [("Clean", clean()), ("Apps", apps())] {
            let placed = BoardGrid.place(tiles)
            try check(placed.allSatisfy { $0.tile.unit == BoardLayout.Tabs.unit }, "\(name) stands on a tab's cells")
            let width = placed.map(\.frame.maxX).max() ?? 0
            try check((width + 2 * BoardLayout.stripPadding) * BoardTileSize.large.scale == BoardLayout.Tabs.strip, "\(name) is as wide as the strip: \(width)")
        }
        try check(BoardLayout.Search.width == BoardLayout.Tabs.strip && BoardLayout.Tabs.strip == BoardLayout.sheetWidth, "the search field and a sheet are as wide")
    }

    private static func aDragDropsBesideTheTileUnderIt() throws {
        let placed = BoardGrid.place(apps())
        func drop(_ id: String, _ x: CGFloat, _ y: CGFloat) -> BoardGrid.Drop? { BoardGrid.drop(id, at: CGPoint(x: x, y: y), on: placed) }
        try check(drop("leftovers", 10, 100) == .init(index: 0, line: CGRect(x: -6, y: 0, width: 2, height: 210)), "before the large tile: \(String(describing: drop("leftovers", 10, 100)))")
        try check(drop("applications", 578, 200) == .init(index: 3, line: CGRect(x: 592, y: 110, width: 2, height: 100)), "after the last: \(String(describing: drop("applications", 578, 200)))")
        try check(drop("updates", 400, 50) == .init(index: 1), "on itself nothing moves")
        try check(drop("updates", 310, 160) == .init(index: 1), "nor before its own neighbour")
        try check(drop("updates", 700, 50) == nil, "off the grid it goes back")
        let onClean = BoardGrid.drop("trash", at: CGPoint(x: 200, y: 100), on: BoardGrid.place(clean()))
        try check(onClean?.index == 0, "over Smart Clean, which stays, it lands beside it: \(String(describing: onClean))")
    }

    private static func aLargeTileSaysWhatStandsBehindItsFigure() throws {
        let weekly = limit(.claudeCode, window: "Weekly", left: 81)
        let claude = BoardGrid.place(monitor(windows: [limit(.claudeCode), weekly, limit(.codex, window: "Weekly", left: 9)]))[1].tile
        try check(claude.detail == .limits([limit(.claudeCode), weekly]), "a tool's own windows: \(String(describing: claude.detail))")
        try check(claude.spoken.contains("81% of weekly limit left") && !claude.spoken.contains("9% of weekly"), "VoiceOver: \(claude.spoken)")
        let weeklyLow = BoardGrid.place(monitor(windows: [limit(.claudeCode, window: "Weekly", left: 3)]))[1].tile
        try check(weeklyLow.spoken.contains("warning, 3% of weekly limit left") && !weeklyLow.low, "a second window that runs low says so: \(weeklyLow.spoken)")
        var ending = weekly
        ending.runsOut = "Mon 13:50"
        let early = BoardGrid.place(monitor(windows: [limit(.claudeCode), ending]))[1].tile
        try check(early.spoken.contains("81% of weekly limit left · out ~Mon 13:50"), "a second window's run-out is said: \(early.spoken)")
        let unread = BoardGrid.place(monitor(limits: [limit(.claudeCode, window: nil)], windows: [weekly]))[1].tile
        try check(unread.detail == nil, "a limit that was not read has none")
        var timed = limit(.claudeCode)
        timed.resets = "15:30"
        let reset = BoardGrid.place(monitor(limits: [timed], windows: [timed, weekly]))[1].tile
        try check(reset.caption == timed.shortCaption && reset.spoken.contains("resets 15:30"), "the reset stands over its bar, and is still said: \(reset.spoken)")
        try check(BoardGrid.place(apps())[0].tile.detail == .apps((0..<8).map { "/Applications/\($0).app" }), "the first eight apps")
        let card = SmartCleanCard(id: "logs", name: "Logs", family: .cachesLogs, categoryIDs: [], available: CleanFigure(bytes: 5_000_000_000), availableBytes: 5_000_000_000,
                                  selected: CleanFigure(bytes: 0), selectedBytes: 0, mark: .off)
        var smart = BoardClean(phase: .results, cards: [card], lastScan: nil, pills: [:], now: Date()).smart
        guard case .rows(let rows)? = smart.detail else { throw CheckFailure(message: "Smart Clean lists its largest groups") }
        try check(rows == [.init(symbol: "doc.text", name: CleanCatalog.cardNames["logs"] ?? "logs", amount: "5.0 GB", spoken: "5.0 GB")], "\(rows)")
        try check(!smart.spoken.contains(rows[0].name), "a tile one row high does not say them")
        smart.tall = true
        try check(smart.spoken.contains(rows[0].name), "a large one does: \(smart.spoken)")
        let disk = BoardSystem.disk(FfiDiskCapacity(name: "", mountPoint: "/", totalBytes: 1000, availableBytes: 260), missing: .warming)
        try check(disk.detail == .dots(used: 74), "a dot for each percent: \(String(describing: disk.detail))")
        let medium = BoardGrid.place([disk, tile("trash"), tile("other")])[0].tile
        try check(!medium.tall && medium.graphic == .halfDots(used: 37) && !medium.lead, "a medium Disk draws the small dots: \(medium)")
        try aDiskWithItsBar()
    }

    /// D323 on the grid: the bar takes the dots' place at both sizes, and the week's change stands only where it has room.
    private static func aDiskWithItsBar() throws {
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        let capacity = FfiDiskCapacity(name: "", mountPoint: "/", totalBytes: 494_400_000_000, availableBytes: 41_200_000_000)
        let record = DiskRecord(normalizing: [DiskSample(at: now.addingTimeInterval(-6.9 * 86_400), free: 59_800_000_000, total: 494_400_000_000)])
        let bar = BoardDiskBar(capacity: capacity, report: DiskBreakdownTests.report(), record: record, now: now)
        let disk = BoardSystem(usage: nil, capacity: capacity, sampling: false, awaitsDisk: false, diskBar: bar).disk
        let large = BoardGrid.place([disk] + ["a", "b", "c", "d"].map { tile($0) })[0].tile, medium = BoardGrid.place([disk, tile("trash"), tile("other")])[0].tile
        try check(large.tall && large.graphic == nil && large.diskBar == bar && bar.change != nil, "a large Disk has the bar and the change: \(large)")
        try check(!medium.tall && medium.graphic == nil && medium.diskBar?.parts == bar.parts && medium.diskBar?.change == nil, "a medium one the bar alone: \(medium)")
        try check(bar.spokenChange.map(medium.spoken.contains) == true, "VoiceOver keeps the change: \(medium.spoken)")
    }

    /// The number stands alone; the caption carries the words around it, so nothing says the size is surer than it is.
    private static func aLargeSmartCleanLeadsWithItsNumberAlone() throws {
        let now = Date(), hour: TimeInterval = 3600
        func smart(_ mark: CleanSizeMark, cleanable: Bool = false) -> BoardTileContent {
            let card = SmartCleanCard(id: "logs", name: "Logs", family: .cachesLogs, categoryIDs: [], available: CleanFigure(bytes: 992_000_000, mark: mark),
                                      availableBytes: 992_000_000, selected: CleanFigure(bytes: 0), selectedBytes: 0, mark: .off)
            let last = CleanLastScan(bytes: 992_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-21 * hour))
            return BoardClean(phase: .results, cards: [card], lastScan: last, pills: [:], cleanable: cleanable, now: now).smart
        }
        let words: [(CleanSizeMark, String)] = [(.exact, "Review and clean"), (.atLeast, "found at least · review and clean"),
                                                (.upTo, "found at most · review and clean"), (.both, "found, estimated · review and clean")]
        for (mark, caption) in words {
            let large = BoardGrid.place([smart(mark, cleanable: true)] + ["a", "b", "c", "d"].map { tile($0) })[0].tile
            try check(large.tall && large.figure == "992 MB" && large.caption == caption, "\(mark): \(large.figure ?? "nil"), \(large.caption ?? "nil")")
            guard case .rows(let rows)? = large.detail else { throw CheckFailure(message: "its rows") }
            try check(rows[0].amount == "992 MB" && rows[0].spoken == CleanFigure(bytes: 992_000_000, mark: mark).spoken, "a row's mark is said: \(rows)")
        }
        let queued = BoardGrid.place([smart(.upTo).queued(after: "app updates", opens: nil)] + ["a", "b", "c", "d"].map { tile($0) })[0].tile
        try check(queued.tall && queued.figure == WaitingCopy.nextTile && queued.caption == "after app updates" && queued.detail == nil,
                  "a queued scan stands over the last result: \(queued)")
        let medium = BoardGrid.place([smart(.upTo)])[0].tile
        try check(!medium.tall && medium.figure == "up to 992 MB found", "a tile one row high keeps its words: \(medium.figure ?? "nil")")
    }

    /// D353 on the grid: the number alone in gray, when that scan ran under it, and the button that scans again.
    private static func aLargeSmartCleanFromBeforeThisLaunch() throws {
        let now = Date()
        func large(waiting: Bool = false) -> BoardTileContent {
            let card = SmartCleanCard(id: "logs", name: "Logs", family: .cachesLogs, categoryIDs: [], available: CleanFigure(bytes: 992_000_000, mark: .upTo),
                                      availableBytes: 992_000_000, selected: CleanFigure(bytes: 0), selectedBytes: 0, mark: .off)
            let last = CleanLastScan(bytes: 992_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-21 * 3600))
            let smart = BoardClean(phase: .results, cards: [card], lastScan: last, pills: [:], waiting: waiting, now: now).smart
            return BoardGrid.place([smart] + ["a", "b", "c", "d"].map { tile($0) })[0].tile
        }
        let old = large()
        try check(old.tall && old.dimmed && old.figure == "992 MB" && old.captionDates && old.caption == "21 hours ago" && old.detail != nil, "gray and dated: \(old)")
        try check(old.graphic == .rescan && old.hasRoundButton && old.target == .smartCleanScan && old.faceTarget == .smartClean, "its button scans: \(old)")
        try check(old.spoken.contains("up to 992 MB") && old.spoken.contains("Last scan 21 hours ago"), "VoiceOver keeps how sure the size is: \(old.spoken)")
        let waiting = large(waiting: true)
        try check(waiting.caption == BoardClean.waitingToScan && !waiting.captionDates, "a scan that waits says so: \(waiting)")
    }

    /// Stop takes clicks only on its own circle, so the area follows the button up to the figure's row.
    private static func theRoundButtonStandsInTheFiguresRow() throws {
        let tall = BoardGrid.frame(.init(column: 0, row: 0, width: 2, height: 2)).size
        let button = BoardLayout.buttonFrame(in: tall)
        let row = BoardLayout.tileInset + BoardLayout.tallHeader + BoardLayout.tallHeaderGap
        try check(button.midY == row + BoardLayout.tallFigure / 2 && button.maxX == tall.width - BoardLayout.tileInset, "beside the figure: \(button)")
        let low = BoardLayout.buttonFrame(in: CGSize(width: tall.width, height: BoardLayout.tileHeight))
        try check(low.maxY == BoardLayout.tileHeight - BoardLayout.tileInset, "in the corner of a tile one row high: \(low)")
    }

    private static func aSmallNetworkTileKeepsItsRate() throws {
        var network = tile(BoardMonitor.networkID, .two)
        network.state = .value("2.4 MB/s down")
        let small = BoardGrid.place([tile("a"), tile("b"), tile("c"), network])[3].tile
        try check(small.figure == "2.4 MB/s" && small.spoken.contains("2.4 MB/s down"), "small: \(small)")
        try check(BoardGrid.place([tile("a"), tile("b"), network])[2].tile.figure == "2.4 MB/s down", "with two columns it keeps the word")
    }

    /// D366: a medium tile's figure stands beside the icons of what it counts, and no other tile's does.
    private static func aFigureStandsBesideWhatItCounts() throws {
        func app(_ name: String, _ bytes: UInt64) -> FfiInstalledApp {
            FfiInstalledApp(appId: name, name: name, bundleId: nil, path: "/Applications/\(name).app", sizeBytes: bytes, lastUsedDays: nil, blockedReason: nil)
        }
        let apps = [app("Small", 1), app("Big", 900), app("Mid", 40), app("Current", 5000), app("Huge", 1000)]
        let paths = apps.filter { $0.name != "Current" }.map(\.path)
        let updates = BoardTileMarks.updates(paths: paths, apps: apps, count: 18)
        try check(updates?.marks == ["Huge", "Big", "Mid"].map { .app("/Applications/\($0).app") } && updates?.more(after: 3) == "+15" && updates?.more(after: 1) == "+17",
                  "the largest three, then how many more: \(String(describing: updates))")
        try check(BoardTileMarks.updates(paths: ["/Applications/Small.app/"], apps: apps, count: 1)?.more(after: 1) == nil, "one update: one icon, no number")
        try check(BoardTileMarks.updates(paths: ["/opt/tool"], apps: apps, count: 1) == nil, "an update of something not listed draws nothing")

        func row(_ id: Int, _ bytes: UInt64, path: String? = nil, group: String? = nil) -> KeptList.Row {
            .init(id: id, name: "\(id)", path: path, bytes: bytes, group: group)
        }
        let kept = KeptList(rows: [row(0, 5, path: "/Users/me/a.zip"), row(1, 9, path: "/Users/me/b.DMG"), row(2, 1, path: "/Users/me/c.mov"),
                                   row(3, 7, path: "/Users/me/d"), row(4, 8, path: "/Users/me/e.dmg"), row(5, 6, path: "/Users/me/f.tinyblob")],
                            finishedAt: Date())
        let files = BoardTileMarks.largeFiles(kept, drawn: { $0 != "tinyblob" })
        try check(files?.marks == [.file("dmg"), .file("zip"), .file("mov")] && files?.more(after: 3) == nil,
                  "the kinds of the largest files, each once, never a blank sheet: \(String(describing: files))")
        try check(BoardTileMarks.largeFiles(kept, drawn: { _ in false }) == nil, "no kind with a picture, no icons")
        let browsers = BoardTileMarks.browsers(KeptList(rows: [row(0, 5, group: "Arc"), row(1, 4, group: "Chrome"), row(2, 4, group: "Chrome"), row(3, 100)],
                                                        finishedAt: Date()))
        try check(browsers?.marks == [.bundle("com.google.Chrome"), .bundle("company.thebrowser.Browser")] && browsers?.more(after: 2) == nil, "a browser once, its profiles added up: \(String(describing: browsers))")
        let kinds: [(FfiBrowserKind, String)] = [(.chrome, "Google Chrome"), (.arc, "Arc"), (.brave, "Brave"), (.edge, "Microsoft Edge"), (.vivaldi, "Vivaldi"),
                                                 (.opera, "Opera"), (.safari, "Safari"), (.firefox, "Firefox")]
        try check(Set(kinds.map { BrowsersCopy.shortName($0.0, name: $0.1) }) == Set(BoardTileMarks.browserIDs.keys), "every browser core reads has its icon")
        try check(BoardTileMarks.largeFiles(nil, drawn: { _ in true }) == nil && BoardTileMarks.browsers(nil) == nil, "no kept list, no icons")

        var wide = tile("updates", .two)
        wide.marks = updates
        try check(wide.shownMarks == updates, "beside a figure on a medium tile")
        func hidden(_ change: (inout BoardTileContent) -> Void) -> Bool {
            var tile = wide
            change(&tile)
            return tile.shownMarks == nil
        }
        try check(hidden { $0.width = .one } && hidden { $0.tall = true } && hidden { $0.graphic = .bar(0.5) } && hidden { $0.progress = 0.4 }
                  && hidden { $0.state = .neverScanned } && hidden { $0.state = .scanning }, "and nowhere else")
    }

    /// D366: Applications says how many updates wait only while the Updates tile beside it does not.
    private static func aFigureIsSaidOnce() throws {
        let apps = apps()
        try check(apps[0].caption == "10 updates", "the caption as the tile comes: \(apps[0].caption ?? "nil")")
        try check(BoardGrid.place(apps)[0].tile.caption == nil, "the Updates tile says it")
        try check(BoardGrid.place(apps.filter { $0.id != BoardApps.updatesID })[0].tile.caption == "10 updates", "hidden, its count is said here")
    }

    private static func theArrowsCrossALargeTile() throws {
        let frames = Dictionary(uniqueKeysWithValues: BoardGrid.place(apps()).map { ($0.id, $0.frame) })
        func move(_ from: String?, _ direction: BoardFocusMove.Direction) -> String? { BoardFocusMove.target(from: from, direction, frames: frames) }
        try check(move(nil, .down) == "applications", "the first tile")
        try check(move("applications", .right) == "updates" && move("updates", .left) == "applications", "across the upper line")
        try check(move("login-items", .left) == "applications" && move("login-items", .right) == "leftovers", "and the lower one")
        try check(move("updates", .down) == "login-items" || move("updates", .down) == "leftovers", "down beside the large tile")
        try check(move("applications", .down) == nil, "nothing under it")
    }
}
