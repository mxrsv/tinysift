import AppKit
import Foundation
import TinyEngine

/// The widget board's step 2 (spec 2026-12-13-widget-board): Smart Clean's found total (AC5, D258), its states (D32, D35,
/// D37); the tools' ages (D47); the disk chip (D45); AGENTS' limits and their captions (D48, D136); the window's default size (D49).
@MainActor enum BoardStripsTests {
    static func run() throws {
        try smartCleanShowsTheFoundTotal()
        try cleanKeepsCatalogueOrderOnATie()
        try cleanStates()
        try toolsSayHowOldTheirFigureIs()
        try theChipFollowsTheDiskAlert()
        try agentsShowEveryLimit()
        try theWindowHugsTheBoard()
        try theLeadFigureFitsItsTile()
        try everySizeFitsAOneTile()
        try theBarFillsAsFarAsItIsTicked()
        try aCeilingFitsItsTile()
        try aToolWithNoFigureIsADoor()
        try aFirstScanSaysWhatToPress()
        try theLoginItemsTileCountsItemsOn()
        try aToolAtWorkSaysSo()
        try smartCleanIsBlueOnlyWithSomethingTicked()
        try aCleanLeadsWithWhatItFreed()
        try aToolIsBluerTheMoreItFound()
        print("PASS: 18 board strip checks (a tool at work says so on its tile, a tool's tile is bluer the more it found, Smart Clean's tile is blue only with something ticked and says what a Clean freed, the Login Items tile says items on, a first scan says Review and clean, Smart Clean's green bar follows its groups and fills its width, its total adds up, ties keep catalogue order, CLEAN states, TOOLS ages, disk chip, AGENTS' limits, window size, the Disk's lead figure fits, sizes fit a 1x tile, a ceiling fits its tile, a tool with no figure is a door that says where it stands)")
    }

    private static let now = Date(timeIntervalSince1970: 1_797_000_000)

    private static func unwrap(_ tile: BoardTileContent?) throws -> BoardTileContent {
        guard let tile else { throw CheckFailure(message: "the tile stands on the board") }
        return tile
    }

    /// D290: a tool that cleans, moves or puts back says it on its tile, with a bar only where the total is known; the Disk measuring
    /// keeps its live figure undimmed.
    private static func aToolAtWorkSaysSo() throws {
        let found = BoardTools.Found(page: .found(FoundTotal(bytes: 8_400_000_000, mark: .exact)), kept: nil)
        func tools(_ runs: [AppState.Screen: BoardRun]) -> BoardTools {
            BoardTools(listed: [.largeFiles, .duplicates, .projects], found: [.largeFiles: found, .duplicates: found, .projects: found], docker: nil,
                       largeFilesFloor: "100 MB", runs: runs, now: now)
        }
        let moving = BoardRun.counted(BoardRun.moving, separator: " ", done: 2, of: 3)
        let shown = tools([.projects: .counted(BoardRun.cleaning, done: 3, of: 12), .largeFiles: moving, .duplicates: .puttingBack])
        let projects = try unwrap(shown.tiles.first { $0.id == AppState.Screen.projects.rawValue })
        try check(projects.dimmed && projects.captionText == "Cleaning · 3 of 12" && projects.progress == 0.25 && projects.target == .screen(.projects),
                  "Projects counts its Clean over a bar and opens its sheet: \(projects)")
        try check(!projects.hasRoundButton, "with no Stop of its own, so the bar takes the tile's width")
        let large = try unwrap(shown.tiles.first { $0.id == AppState.Screen.largeFiles.rawValue })
        try check(large.captionText == "Moving 2 of 3" && large.shortCaption == "2 of 3", "Large Files counts its move: \(large)")
        let back = try unwrap(shown.tiles.first { $0.id == AppState.Screen.duplicates.rawValue })
        try check(back.captionText == "Putting back…" && back.progress == nil, "an Undo has no count, so no bar: \(back)")
        let idle = try unwrap(tools([:]).tiles.first { $0.id == AppState.Screen.projects.rawValue })
        try check(!idle.dimmed && idle.progress == nil, "and an idle tool reads as before")
        try check(BoardRun.counted(BoardRun.moving, done: 0, of: 0).share == nil && BoardRun.counted(BoardRun.moving, done: 9, of: 3).share == 1,
                  "no total draws no bar, and a count never passes its total")
        let capacity = FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: 494_400_000_000, availableBytes: 69_500_000_000)
        func disk(_ run: BoardRun?) -> BoardTileContent {
            BoardSystem(usage: nil, capacity: capacity, sampling: false, awaitsDisk: false, measuring: run).disk
        }
        let walk = FfiProgress(operation: "disk", completed: 1_300_000, total: 9_500_000, message: "", foundBytes: nil, category: nil, currentCategory: nil)
        let measuring = disk(.measuring(walk, share: 0.14))
        try check(measuring.figure == disk(nil).figure && !measuring.dimmed && measuring.progress == 0.14 && measuring.captionText?.hasPrefix("Measuring") == true,
                  "the Disk keeps its figure while it measures: \(measuring)")
        let beside = BoardSystem(usage: nil, capacity: capacity, sampling: false, awaitsDisk: false, trash: BoardTrash.tile(.reading),
                                 measuring: .measuring(walk, share: 0.14)).disk
        try check(beside.width == .three && beside.progress == 0.14 && beside.middleCaption == LookDiskRows.walked(walk) && beside.shortCaption == "Measuring",
                  "beside the Trash tile too, and a narrower tile falls back to the count: \(beside)")
    }

    /// AC5, D258: Smart Clean is one tile whose figure is every found group's sum; its groups are in its Review.
    private static func smartCleanShowsTheFoundTotal() throws {
        let list: [(String, UInt64)] = [("logs", 1_400_000_000), ("xc", 12_100_000_000), ("models", 8_700_000_000), ("user-caches", 5_300_000_000),
                                         ("homebrew", 4_400_000_000), ("pkg", 2_100_000_000), ("trash", 900_000_000)]
        let clean = BoardClean(phase: .results, cards: cards(list), lastScan: scan(list, daysAgo: 2), pills: pills, now: now)
        let total = list.reduce(UInt64(0)) { $0 + $1.1 }
        try check(clean.foundBytes == total, "the found total is every group's sum")
        try check(clean.smart.id == BoardClean.smartCleanID && clean.smart.width == .wide && clean.smart.target == .smartClean, "one tile that opens its Review")
        try check(clean.smart.figure == "\(CleanFigure.amount(total, mark: .exact)) found" && clean.smart.valueTone == .cleanable,
                  "Smart Clean's value is the found total, in green (D8), `found` after it (D250): \(clean.smart.figure ?? "nil")")
        try check(clean.smart.caption == "scanned 2 days ago", "the caption is the age alone (D250): \(clean.smart.caption ?? "nil")")
        try check(clean.foundAmount == CleanFigure.amount(total, mark: .exact), "a line that says `found` itself gets the figure alone: \(clean.foundAmount ?? "nil")")
        let empty = BoardClean(phase: .results, cards: [], lastScan: nil, pills: pills, now: now)
        try check(empty.foundAmount == nil, "no figure with nothing to clean")
    }

    /// D271: the tile is blue for this session's results with a tick, or with the ticks a scheduled scan holds; never otherwise.
    private static func smartCleanIsBlueOnlyWithSomethingTicked() throws {
        let list: [(String, UInt64)] = [("xc", 12_100_000_000), ("logs", 1_400_000_000)]
        let last = scan(list, daysAgo: 0)
        func tile(ticked: Set<String> = [], cleanable: Bool = true, held: Bool = false, locked: Bool = false, failed: Bool = false,
                  phase: OverviewCleanLists.Phase = .results) -> BoardTileContent {
            let cards = cards(list).map { ticked.contains($0.id) ? self.ticked($0) : $0 }
            return BoardClean(phase: phase, cards: cards, lastScan: last, pills: pills, failed: failed, cleanable: cleanable, heldTicks: held,
                              locked: locked, now: now).smart
        }
        let ready = tile(ticked: ["logs"])
        try check(ready.emphasis == .ready, "a ticked group turns it blue")
        try check(ready.figure == tile().figure && ready.caption == tile().caption && ready.target == .smartClean, "its words and its click stay: \(ready)")
        try check(tile(held: true).emphasis == .ready, "a scheduled scan's ticks, held until the Review opens, count")
        try check(tile(ticked: ["logs"], held: true, locked: true).emphasis == .none, "results that cannot be cleaned right now stay gray")
        try check(tile().emphasis == .none, "nothing ticked: as before")
        try check(tile(ticked: ["logs"], cleanable: false).emphasis == .none, "a scan kept from before a relaunch cannot be cleaned")
        try check(tile(ticked: ["logs"], failed: true).emphasis == .none && tile(ticked: ["logs"], phase: .scanning).emphasis == .none,
                  "nor while it scans or after a failed scan")
    }

    /// D272: after a Clean the figure is what it freed and the caption what is left; the disk sheet's `found` stays what is left.
    private static func aCleanLeadsWithWhatItFreed() throws {
        let left: [(String, UInt64)] = [("downloads-old", 420_000_000), ("chat", 167_000_000)]
        let freed = BoardFreed(bytes: 13_700_000_000, mark: .upTo)
        func clean(_ list: [(String, UInt64)]) -> BoardClean {
            BoardClean(phase: .results, cards: cards(list), lastScan: scan(list, daysAgo: 0), pills: pills, cleanable: true, freed: freed, now: now)
        }
        let some = clean(left), amount = CleanFigure.amount(587_000_000, mark: .exact)
        try check(some.smart.figure == "\(CleanFigure.amount(13_700_000_000, mark: .upTo)) freed" && some.smart.valueTone == .cleanable,
                  "what it freed, with its mark, in green: \(some.smart.figure ?? "nil")")
        try check(some.smart.caption == "\(amount) left to review" && some.smart.shortCaption == "\(amount) left", "then what is left: \(some.smart.caption ?? "nil")")
        try check(some.smart.emphasis == .done && some.smart.tickedShare == nil && some.smart.target == .smartClean, "a gray arrow to the Review, no bar")
        try check(some.foundAmount == amount && some.foundBytes == 587_000_000, "a line that says `found` gets what is left: \(some.foundAmount ?? "nil")")
        let none = clean([])
        try check(none.smart.figure == some.smart.figure && none.smart.caption == BoardClean.nothingLeft && none.foundAmount == nil,
                  "nothing left says so: \(none.smart.caption ?? "nil")")
        let room = BoardLayout.valueRoom(.wide) - BoardLayout.goButton - BoardLayout.gap
        let smallest = BoardFigure.steps.last ?? .subfigure
        try check(BoardLayout.valueWidth("up to 987.6 GB freed", step: smallest) <= room, "the longest figure fits beside the arrow")
    }

    /// D292: the largest find takes the deepest share, half of Smart Clean's blue, and a board of small finds stays pale; a tile with no
    /// current figure stays gray, as every tile does with the switch off.
    private static func aToolIsBluerTheMoreItFound() throws {
        defer { FoundFillSwitch.override = nil }
        FoundFillSwitch.override = true
        func found(_ bytes: UInt64) -> BoardTools.Found { BoardTools.Found(page: .found(FoundTotal(bytes: bytes, mark: .exact)), kept: nil) }
        func tools(_ pages: [AppState.Screen: BoardTools.Found], docker: BoardTools.Docker? = nil) -> [String: BoardTileContent] {
            let built = BoardTools(listed: [.projects, .largeFiles, .duplicates, .browsers, .docker], found: pages, docker: docker,
                                   largeFilesFloor: "100 MB", now: now)
            return Dictionary(uniqueKeysWithValues: built.tiles.map { ($0.id, $0) })
        }
        func fill(_ tiles: [String: BoardTileContent], _ screen: AppState.Screen) -> Double? { tiles[screen.rawValue]?.foundFill }

        let pages: [AppState.Screen: BoardTools.Found] = [
            .projects: found(10_000_000_000), .largeFiles: found(5_000_000_000), .browsers: BoardTools.Found(page: .found(nil), kept: nil),
        ]
        let board = tools(pages, docker: .found(2_500_000_000, runtime: "OrbStack"))
        try check(fill(board, .projects) == FoundFill.most, "the largest find takes the deepest share: \(String(describing: fill(board, .projects)))")
        guard let half = fill(board, .largeFiles), let quarter = fill(board, .docker) else { throw CheckFailure(message: "each find takes a share") }
        try check(FoundFill.least < quarter && quarter < half && half < FoundFill.most, "less found, less blue: \(quarter), \(half)")
        try check(fill(board, .browsers) == nil && fill(board, .duplicates) == nil, "nothing found and never scanned stay gray")

        let small = tools([.duplicates: found(50_000_000)])
        try check((fill(small, .duplicates) ?? 1) < 0.11, "a small find alone stays pale")
        let kept = CleanLastScan(bytes: 5_000_000_000, isLowerBound: false, finishedAt: now)
        let relaunched = tools([.largeFiles: BoardTools.Found(page: .notScanned, kept: kept), .duplicates: BoardTools.Found(page: .scanning, kept: kept),
                                .projects: BoardTools.Found(page: .lost, kept: kept)])
        try check(fill(relaunched, .largeFiles) == FoundFill.most, "a kept figure counts")
        try check(fill(relaunched, .duplicates) == nil && fill(relaunched, .projects) == nil, "a dimmed one does not")
        var wide = board[AppState.Screen.projects.rawValue]
        wide?.width = .two
        try check(wide?.foundFill != nil && wide?.queued(after: nil, opens: nil).foundFill == nil, "nor a 2x tile that says Scan is next")
        try check(board[AppState.Screen.largeFiles.rawValue]?.queued(after: nil, opens: nil).foundFill == half, "a 1x tile keeps its figure, and its blue")
        let working = BoardTools(listed: [.projects, .largeFiles], found: pages, docker: nil, largeFilesFloor: "100 MB", runs: [.projects: .puttingBack], now: now)
        try check(working.tiles.first?.foundFill == nil && working.tiles.last?.foundFill == half, "a tool at work stays gray, and its find still counts (D290)")
        try check(fill(tools([:], docker: .found(0, runtime: "OrbStack")), .docker) == nil, "Docker with nothing to clean stays gray")

        FoundFillSwitch.override = false
        try check(tools(pages).values.allSatisfy { $0.foundFill == nil }, "with the switch off every tile is as before")
    }

    private static func ticked(_ card: SmartCleanCard) -> SmartCleanCard {
        SmartCleanCard(id: card.id, name: card.name, family: card.family, categoryIDs: card.categoryIDs, available: card.available,
                       availableBytes: card.availableBytes, selected: card.available, selectedBytes: card.availableBytes, mark: .on)
    }

    /// The spec's "CLEAN adds up": ties keep the catalogue's order.
    private static func cleanKeepsCatalogueOrderOnATie() throws {
        let order = CleanCatalog.smartCards.map(\.card.id)
        guard order.count >= 2 else { throw CheckFailure(message: "the catalogue has at least two cards") }
        let tied = BoardClean.ordered([(id: order[1], bytes: 5, mark: .exact), (id: order[0], bytes: 5, mark: .exact), (id: "x", bytes: 0, mark: .exact)])
        try check(tied.map(\.id) == [order[0], order[1]], "a tie keeps the catalogue's order and empty groups drop: \(tied.map(\.id))")
    }

    /// D32, D35, D37: never scanned and an empty result show no number; a rescan keeps the last figure dimmed.
    private static func cleanStates() throws {
        let never = BoardClean(phase: .never, cards: [], lastScan: nil, pills: pills, now: now).smart
        try check(never.figure == BoardClean.scanThisMac, "never scanned: no number")
        try check(never.caption == "\(SmartCleanPlaces.placeCount) places · read-only", "it names what the scan reads")
        try check(never.target == .smartCleanScan, "and a press scans, as it says")
        let empty = BoardClean(phase: .results, cards: [], lastScan: scan([], daysAgo: 0), pills: pills, now: now).smart
        try check(empty.figure == BoardClean.nothing && empty.caption == "scanned just now", "nothing found: Nothing to clean: \(empty)")
        let list: [(String, UInt64)] = [("xc", 12_100_000_000), ("models", 8_700_000_000)]
        let again = BoardClean(phase: .scanning, cards: [], lastScan: scan(list, daysAgo: 1), pills: pills, now: now).smart
        try check(again.state == .rescanning(CleanFigure.amount(20_800_000_000, mark: .exact)) && again.dimmed, "a rescan keeps the last figure, dimmed")
        try check(again.captionText == BoardTileContent.scanning, "and says it scans")
        let first = BoardClean(phase: .scanning, cards: [], lastScan: nil, pills: pills, now: now).smart
        try check(first.state == .scanning, "a first scan has no figure to keep")
        // D38: a failed scan shows on Smart Clean's own tile, keeping the previous figure dimmed if any.
        let failedFirst = BoardClean(phase: .never, cards: [], lastScan: nil, pills: pills, failed: true, now: now).smart
        try check(failedFirst.state == .failed(nil) && failedFirst.captionText == BoardTileContent.scanFailed,
                  "a failed first scan says Scan failed with no figure: \(failedFirst)")
        let failedRescan = BoardClean(phase: .results, cards: cards(list), lastScan: scan(list, daysAgo: 1), pills: pills, failed: true, now: now).smart
        try check(failedRescan.state == .failed(CleanFigure.amount(20_800_000_000, mark: .exact)) && failedRescan.dimmed,
                  "a failed rescan keeps the previous figure dimmed with Scan failed: \(failedRescan)")
        // A rescan drops kept card ids no longer in the active catalogue (e.g. out/recent when Projects is on).
        let retired = BoardClean(phase: .scanning, cards: [], lastScan: scan([("xc", 5_000_000_000), ("retired-id", 9_000_000_000)], daysAgo: 1),
                                 pills: ["xc": "Safe to clean"], now: now)
        try check(retired.foundBytes == 5_000_000_000, "rescan ignores kept cards outside the active catalogue: \(String(describing: retired.foundBytes))")
        // Every state's words fit the tile beside the arrow, at worst at the smallest step (D258).
        let room = BoardLayout.valueRoom(.wide) - BoardLayout.goButton - BoardLayout.gap
        let smallest = BoardFigure.steps.last ?? .subfigure
        for words in [BoardClean.scanThisMac, BoardClean.nothing] {
            try check(BoardLayout.valueWidth(words, step: smallest) <= room, "\(words) fits beside the arrow: \(BoardLayout.valueWidth(words, step: smallest)) of \(room)")
        }
    }

    /// D47, D17: a tool's figure carries its age in the caption; a kept figure stands in after a relaunch while fresh, else Scan.
    private static func toolsSayHowOldTheirFigureIs() throws {
        let listed: [AppState.Screen] = [.largeFiles, .duplicates, .projects, .browsers]
        let kept = CleanLastScan(bytes: 48_300_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-2 * 24 * 3600))
        let found = BoardTools(listed: listed, found: [.largeFiles: BoardTools.Found(page: .found(FoundTotal(bytes: 48_300_000_000, mark: .exact)), kept: kept)],
                               docker: nil, largeFilesFloor: "100 MB", now: now)
        try check(found.tiles.map(\.id) == ["Projects", "Large Files", "Duplicates", "Browsers"], "listed pages only, in order: \(found.tiles.map(\.id))")
        try check(found.tiles[1].caption == "over 100 MB · 2 days ago", "the floor, then the age: \(found.tiles[1].caption ?? "nil")")
        try check(found.tiles[2].state == .neverScanned && found.tiles[2].figure == nil && found.tiles[2].captionText == BoardTools.notScannedYet,
                  "a page never scanned is a door: no figure, not scanned yet")
        try check(found.tiles.map(\.width) == [.two, .one, .one, .one], "Projects is 2x where Docker is not listed (D295): \(found.tiles.map(\.width))")
        let relaunch = BoardTools(listed: listed, found: [.largeFiles: BoardTools.Found(page: .notScanned, kept: kept)], docker: nil,
                                  largeFilesFloor: "100 MB", now: now)
        try check(relaunch.tiles[1].figure == kept.words, "after a relaunch the kept figure stands in")
        let stale = BoardTools(listed: listed, found: [.largeFiles: BoardTools.Found(page: .notScanned, kept: kept)], docker: nil,
                               largeFilesFloor: "100 MB", now: now.addingTimeInterval(8 * 24 * 3600))
        try check(stale.tiles[1].state == .neverScanned, "older than 7 days it is not offered")
        let docker = BoardTools(listed: listed + [.docker], found: [:], docker: .unavailable("Docker isn’t on this Mac"), largeFilesFloor: "100 MB", now: now)
        try check(docker.tiles.contains { $0.state == .notInstalled("Docker isn’t on this Mac") }, "a missing tool stays and says so (D36)")
        try check(docker.tiles.map(\.width) == [.one, .one, .one, .one, .one], "and Projects is 1x beside it (D295): \(docker.tiles.map(\.width))")
        let emptyDocker = BoardTools(listed: listed + [.docker], found: [:], docker: .found(0, runtime: "OrbStack"), largeFilesFloor: "100 MB", now: now)
        let emptyTile = emptyDocker.tiles.first { $0.id == AppState.Screen.docker.rawValue }
        try check(emptyTile?.state == .nothing && emptyTile?.caption?.hasPrefix(BoardClean.nothing) == true,
                  "Docker holding nothing says Nothing to clean, never 0 KB (D37): \(String(describing: emptyTile?.state))")
        // D38: a failed tool scan keeps its fresh last figure dimmed, and drops a stale one.
        let lostFresh = BoardTools(listed: listed, found: [.largeFiles: BoardTools.Found(page: .lost, kept: kept)], docker: nil,
                                   largeFilesFloor: "100 MB", now: now)
        try check(lostFresh.tiles[1].state == .failed(kept.words) && lostFresh.tiles[1].dimmed,
                  "a failed tool scan keeps a fresh figure dimmed: \(lostFresh.tiles[1])")
        let lostStale = BoardTools(listed: listed, found: [.largeFiles: BoardTools.Found(page: .lost, kept: kept)], docker: nil,
                                   largeFilesFloor: "100 MB", now: now.addingTimeInterval(8 * 24 * 3600))
        try check(lostStale.tiles[1].state == .failed(nil), "a failed tool scan drops a stale figure: \(lostStale.tiles[1])")
        try check(found.tiles.allSatisfy { !$0.labelMayCut }, "app-chosen tool labels are not marked mayCutOff")
        // A finished scan that found nothing says Smart Clean's words (D37), never `0 KB`, in every tools tile; a floor keeps its figure.
        let emptyKept = CleanLastScan(bytes: 0, isLowerBound: false, finishedAt: now.addingTimeInterval(-2 * 24 * 3600))
        let empty = BoardTools(listed: listed, found: [.largeFiles: BoardTools.Found(page: .found(nil), kept: emptyKept),
                                                       .duplicates: BoardTools.Found(page: .found(FoundTotal(bytes: 0, mark: .exact)), kept: nil),
                                                       .projects: BoardTools.Found(page: .found(FoundTotal(bytes: 0, mark: .upTo)), kept: nil),
                                                       .browsers: BoardTools.Found(page: .found(FoundTotal(bytes: 0, mark: .atLeast)), kept: nil)],
                               docker: nil, largeFilesFloor: "100 MB", now: now)
        try check(empty.tiles[1].state == .nothing && empty.tiles[1].figure == nil && empty.tiles[1].captionText == "Nothing to clean · 2 days ago"
                  && empty.tiles[1].shortCaption == BoardClean.nothing, "nothing found: Nothing to clean and its age: \(empty.tiles[1])")
        try check(empty.tiles[2].state == .nothing && empty.tiles[2].captionText == BoardClean.nothing
                  && empty.tiles[0].state == .nothing, "nothing found with no age, and a ceiling of nothing: \(empty.tiles[2]), \(empty.tiles[0])")
        try check(empty.tiles[3].figure == FoundTotal(bytes: 0, mark: .atLeast).mark.write(CleanFigure.sizeText(0)),
                  "a floor of nothing keeps its figure, since part could not be read: \(empty.tiles[3])")
        try check(empty.tiles.allSatisfy { $0.figure != "0 KB" }, "no tools tile reads 0 KB")
    }

    /// D45: the chip shows exactly when the `diskFull` alert would: at its level (95% by default), and never while it is off.
    private static func theChipFollowsTheDiskAlert() throws {
        let total: UInt64 = 1_000_000_000_000
        func chip(usedPercent: Double, on: Bool = true, level: Int? = nil) -> String? {
            let used = UInt64(Double(total) * (usedPercent / 100))
            return BoardChip.diskFull(used: used, total: total, alertOn: on, level: level)
        }
        try check(chip(usedPercent: 86) == nil, "86% used shows no chip by default")
        try check(chip(usedPercent: 95.5) == AlertKind.diskFull.title, "95% and up shows the alert's words")
        try check(chip(usedPercent: 99, on: false) == nil, "the alert turned off: no chip")
        try check(chip(usedPercent: 87, level: 86) == AlertKind.diskFull.title, "the user's level counts")
        try check(chip(usedPercent: 90, level: 120) == nil, "a level out of range is clamped to 99")
        try check(BoardChip.diskFull(used: nil, total: total, alertOn: true, level: nil) == nil, "no reading, no chip")
    }

    /// D48, D128: Claude's limit is a tile like Codex's (`AppState.boardLimits` leaves it out while the board is off); limits are
    /// 2x; D136: the caption names the window in lower case and the reset, or the run-out when one is projected, falling back to the
    /// window alone; the released popover keeps the window alone beside the value. Sessions are one tile.
    private static func agentsShowEveryLimit() throws {
        let limits = [
            BoardAgents.Limit(tool: .claudeCode, window: "5-hour", percentLeft: 50, share: 0.5, resets: "15:30"),
            BoardAgents.Limit(tool: .codex, window: "Weekly", percentLeft: 72, share: 0.72, resets: "Mon 09:00", runsOut: "Sun 13:50"),
        ]
        let sessions = (0..<6).map { BoardAgents.Session(id: "\($0)", tool: .claudeCode, label: "p\($0)", cpu: Double($0) * 10) }
        let agents = BoardAgents(limits: limits, sessions: sessions)
        try check(agents.tiles.prefix(2).map(\.id) == ["limit-claudeCode", "limit-codex"], "Claude's limit, then Codex's")
        try check(agents.tiles.prefix(2).allSatisfy { $0.width == .two } && agents.tiles.first?.graphic == .bar(0.5), "limits are 2x with their bar")
        try check(agents.tiles.first?.label == "Claude Code", "labelled by the tool alone")
        try check(agents.tiles.first?.caption == "of 5-hour limit left · resets 15:30", "the window and the reset: \(agents.tiles[0].caption ?? "nil")")
        try check(agents.tiles[1].caption == "of weekly limit left · out ~Sun 13:50" && agents.tiles[1].shortCaption == "of weekly limit left",
                  "a projected run-out replaces the reset, the window in lower case: \(agents.tiles[1].caption ?? "nil")")
        let room = BoardLayout.valueRoom(.two)
        let micro = NSFont.systemFont(ofSize: TypeScale.size(.micro))
        func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: micro]).width }
        try check(width("of 5-hour limit left · resets 15:30") < room && width("of 5-hour limit left · out ~13:50") < room,
                  "a 5-hour caption fits a 2x tile")
        try check(width("of weekly limit left") < room, "the short form always fits")
        // D261: every session is one tile: the count, then how many work, its mark the one tool's that runs them all.
        try check(agents.tiles.count == 3 && agents.tiles[2].id == "sessions" && agents.tiles[2].width == .one && agents.tiles[2].figure == "6"
                  && agents.tiles[2].caption == BoardAgents.allIdle && agents.tiles[2].glyph == .tool(.claudeCode)
                  && agents.tiles[2].target == .screen(.agents), "six idle Claude Code sessions: \(agents.tiles[2])")
        let mixed = BoardAgents(limits: [], sessions: [BoardAgents.Session(id: "a", tool: .claudeCode, label: "a", cpu: 90, working: true),
                                                       BoardAgents.Session(id: "b", tool: .codex, label: "b", cpu: nil)]).tiles
        try check(mixed.count == 1 && mixed[0].caption == "1 working" && mixed[0].glyph == .symbol(AppState.Screen.agents.icon),
                  "two tools take the Agents symbol: \(mixed)")
        try check(BoardAgents(limits: limits, sessions: []).tiles.map(\.id) == ["limit-claudeCode", "limit-codex"], "no session, no Sessions tile")
        // D259: a limit at 10% left or less runs low.
        let edge = BoardAgents(limits: [BoardAgents.Limit(tool: .codex, window: "30-day", percentLeft: 10, share: 0.1),
                                        BoardAgents.Limit(tool: .claudeCode, window: "5-hour", percentLeft: 11, share: 0.11)], sessions: []).tiles
        try check(edge[0].low && !edge[1].low && edge[0].caption == "of 30-day limit left", "10% is low, 11% is not: \(edge)")
        try check(BoardAgents(limits: [], sessions: []).tiles.first?.caption == LookAgentsStatus.noAgents, "no agents says so")
        // Multi-account limits get distinct ids, and a waiting limit shows warming rather than disappearing.
        let multi = BoardAgents(limits: [
            BoardAgents.Limit(tool: .codex, account: "work", window: "5-hour", percentLeft: 80, share: 0.8),
            BoardAgents.Limit(tool: .codex, account: "personal", window: nil, percentLeft: 0, share: 0, waiting: true),
        ], sessions: [])
        try check(Set(multi.tiles.map(\.id)).count == 2 && multi.tiles[1].state == .warming,
                  "multi-account limits keep unique ids and waiting shows warming: \(multi.tiles)")
    }

    /// D242: the tile's figure counts background items too, so it reads the sheet's `items on`.
    private static func theLoginItemsTileCountsItemsOn() throws {
        func tile(_ count: Int) -> BoardTileContent? {
            BoardApps(installed: .reading, updates: nil, loginItemsOn: .count(count)).tiles.first { $0.id == "login-items" }
        }
        try check(tile(9)?.caption == "items on" && tile(1)?.caption == "item on", "the sheet's words: \(tile(9)?.caption ?? "nil")")
        try check(tile(9)?.spoken == "Login Items, 9, items on", "VoiceOver says them: \(tile(9)?.spoken ?? "nil")")
    }

    /// D49, D258, D295: the three rows are one width, with Docker's page listed or not; the default size is that and 40 pt a side, never under the window's minimum width, by the
    /// four rows' height the sheets need.
    private static func theWindowHugsTheBoard() throws {
        let every: [AppState.Screen] = [.largeFiles, .duplicates, .projects, .docker, .browsers]
        let rows = [BoardLayout.rowWidth([BoardLayout.storageTiles, BoardLayout.appTiles]),
                    BoardLayout.rowWidth([BoardLayout.cleanTiles(listed: every)]),
                    BoardLayout.rowWidth([BoardLayout.cleanTiles(listed: every.filter { $0 != .docker })]),
                    BoardLayout.rowWidth([BoardLayout.systemTiles, BoardLayout.agentTiles])]
        try check(rows == [810, 810, 810, 810] && BoardLayout.widestRow(listed: every) == 810, "three rows, one width: \(rows)")
        try check(BoardLayout.widestRow(listed: every) <= WindowLayout.previous.minimumWidth - 2 * BoardLayout.stripGap, "which the minimum width holds")
        try check(BoardLayout.rowWidth([[], BoardLayout.appTiles]) == 340, "a strip with no tiles takes no room")
        let window = BoardLayout.defaultWindow(listed: every)
        try check(window.width == max(890, WindowLayout.minimumWidth), "40 pt a side, or the minimum width: \(window.width)")
        try check(window.height > 680 && window.height < 760 && window.height > BoardLayout.height(rows: 3), "about 720 pt, room for the sheets: \(window.height)")
    }

    /// A size in a 1x tile never runs past its inset: `987.6 GB` is too wide at the figure step, so the tile steps the value down, and
    /// every size the app writes, with a `+` floor, fits at the smallest step the tile tries.
    private static func everySizeFitsAOneTile() throws {
        let room = BoardLayout.valueRoom(.one)
        try check(room == 84, "a 1x value has 84 pt: \(room)")
        try check(BoardLayout.valueWidth("987.6 GB", step: BoardFigure.steps[0]) > room, "987.6 GB overflows a 1x tile at the figure step")
        try check(BoardFigure.steps == [.figure, .title, .subfigure], "the steps a value tries, largest first: \(BoardFigure.steps)")
        try check(BoardFigure.steps.allSatisfy { $0.unit == .caption }, "each step's unit is caption, as valueWidth measures it")
        let smallest = BoardFigure.steps.last ?? .figure
        var bytes: UInt64 = 1_000
        var wide: [String] = []
        while bytes < 10_000_000_000_000 {
            for scale in [1.0, 4.4, 8.88, 9.99] {
                let figure = CleanSizeMark.atLeast.write(CleanFigure.sizeText(UInt64(Double(bytes) * scale)))
                if BoardLayout.valueWidth(figure, step: smallest) > room { wide.append(figure) }
            }
            bytes *= 10
        }
        try check(wide.isEmpty, "every size fits a 1x tile at the smallest step: \(wide)")
    }

    /// D55, D250 (detail review 2026-12-21): a ceiling says so on a 1x tile after its unit (`2.1 MB max`), and no value runs past its tile.
    /// Before: `up to 13.6 MB` drew `up to` and `MB` at the figure's size.
    private static func aCeilingFitsItsTile() throws {
        let list: [(String, UInt64)] = [("xc", 12_100_000_000), ("models", 8_700_000_000), ("user-caches", 5_300_000_000),
                                         ("homebrew", 4_400_000_000), ("pkg", 2_100_000_000), ("trash", 900_000_000)]
        let ceilings: Set<String> = ["homebrew", "pkg"]
        let clean = BoardClean(phase: .results, cards: cards(list, ceilings: ceilings), lastScan: scan(list, daysAgo: 2), pills: pills, now: now)
        let total = list.reduce(UInt64(0)) { $0 + $1.1 }
        try check(clean.smart.figure == "up to \(CleanFigure.sizeText(total)) found" && clean.smart.caption?.contains("up to") == false,
                  "Smart Clean's tile says up to before its total, never in its caption: \(clean.smart)")
        // A 1x tool tile writes the mark after the unit, and VoiceOver says it in words.
        let ceiling = BoardTools.Found(page: .found(FoundTotal(bytes: 4_400_000_000, mark: .upTo)), kept: nil)
        let tool = BoardTools(listed: [.duplicates], found: [.duplicates: ceiling], docker: nil, largeFilesFloor: "100 MB", now: now).tiles.first
        let said = CleanFigure(bytes: 4_400_000_000, mark: .upTo).spoken
        try check(tool?.figure == "\(CleanFigure.sizeText(4_400_000_000)) max", "a 1x ceiling says max after its unit: \(String(describing: tool))")
        try check(said.hasPrefix("up to") && tool?.spoken.contains(said) == true, "VoiceOver says up to: \(tool?.spoken ?? "nil")")

        // The figure splits into small words, a large number and a small unit with what follows it.
        let size = CleanFigure.sizeText(13_600_000)
        let number = String(size.prefix { !$0.isWhitespace })
        let unit = String(size.dropFirst(number.count))
        for (figure, lead, after) in [("up to \(size) found", "up to ", "\(unit) found"), ("\(size) max", "", "\(unit) max"),
                                      ("~\(size)", "~", unit), ("about \(size)", "about ", unit), ("\(size)+", "", "\(unit)+")] {
            let split = BoardFigure.split(figure)
            try check(split?.lead == lead && split?.number == number && split?.unit == after, "\(figure) splits: \(String(describing: split))")
        }
        try check(BoardFigure.split("36%") == nil && BoardFigure.split("Normal") == nil, "a figure with no size unit does not split")

        let room = BoardLayout.valueRoom(.one)
        // Every size, with every mark, as a 1x tile writes it, fits at the smallest step the tile tries, or its short form does
        // (`987.6 GB max` needs 94 pt; `988 GB max`, rounded up so it stays a ceiling, fits).
        let smallest = BoardFigure.steps.last ?? .figure
        let big = BoardFigure.written(987_600_000_000, mark: .upTo, width: .one)
        try check(BoardLayout.valueWidth(big, step: smallest) > room, "\(big) overflows a 1x tile at the smallest step")
        try check(BoardFigure.compact(987_600_000_000, mark: .upTo, width: .one) == "\(ResourceFormat.decimal(988, digits: 0)) GB max",
                  "its short form is whole GB, rounded up")
        try check(BoardFigure.compact(987_600_000_000, mark: .upTo, width: .two) == nil && BoardFigure.compact(9, mark: .atLeast, width: .one) == nil,
                  "only a 1x ceiling has a short form")
        var bytes: UInt64 = 1_000
        var over: [String] = []
        while bytes < 10_000_000_000_000 {
            for scale in [1.0, 4.4, 8.88, 9.876, 9.99] {
                let size = UInt64(Double(bytes) * scale)
                for mark in [CleanSizeMark.upTo, .both, .atLeast] {
                    let figure = BoardFigure.written(size, mark: mark, width: .one)
                    let short = BoardFigure.compact(size, mark: mark, width: .one)
                    let fits = BoardLayout.valueWidth(figure, step: smallest) <= room
                        || short.map { BoardLayout.valueWidth($0, step: smallest) <= room } == true
                    if !fits { over.append(figure) }
                }
            }
            bytes *= 10
        }
        try check(over.isEmpty, "every marked size fits a 1x tile at the smallest step, or its short form does: \(over)")
    }

    /// D251 (mock review 2026-12-21): a tool's tile with no figure is a door, and its words are true in every case: never scanned, a scan
    /// kept past 7 days, a stopped scan; a scan that found nothing stays `Nothing to clean` after a relaunch. VoiceOver says the same words,
    /// never `Scan`, and Large Files' floor stays in its sheet.
    private static func aToolWithNoFigureIsADoor() throws {
        let listed: [AppState.Screen] = [.largeFiles, .duplicates, .projects, .browsers]
        let old = CleanLastScan(bytes: 48_300_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-9 * 24 * 3600))
        let empty = CleanLastScan(bytes: 0, isLowerBound: false, finishedAt: now.addingTimeInterval(-2 * 24 * 3600))
        let tools = BoardTools(listed: listed, found: [.largeFiles: BoardTools.Found(page: .notScanned, kept: nil),
                                                       .duplicates: BoardTools.Found(page: .notScanned, kept: old),
                                                       .projects: BoardTools.Found(page: .stopped, kept: nil),
                                                       .browsers: BoardTools.Found(page: .notScanned, kept: empty)],
                               docker: nil, largeFilesFloor: "100 MB", now: now)
        let tile = Dictionary(uniqueKeysWithValues: tools.tiles.map { ($0.id, $0) })
        let large = tile[AppState.Screen.largeFiles.rawValue], dup = tile[AppState.Screen.duplicates.rawValue]
        let projects = tile[AppState.Screen.projects.rawValue], browsers = tile[AppState.Screen.browsers.rawValue]
        try check(large?.state == .neverScanned && large?.captionText == BoardTools.notScannedYet,
                  "never scanned: a door that says so, the floor left to its sheet: \(String(describing: large))")
        try check(large?.spoken == "Large Files, not scanned yet", "VoiceOver says the door's words, never Scan: \(large?.spoken ?? "nil")")
        try check(dup?.state == .neverScanned && dup?.captionText == "scanned \(old.age(at: now))" && dup?.shortCaption == old.age(at: now),
                  "a scan kept past 7 days: a door that says when it ran: \(String(describing: dup))")
        try check(projects?.state == .neverScanned && projects?.captionText == BoardTools.scanStopped,
                  "a stopped scan: a door that says it stopped: \(String(describing: projects))")
        try check(browsers?.state == .nothing && browsers?.captionText == "\(BoardClean.nothing) · \(empty.age(at: now))",
                  "a scan that found nothing, after a relaunch: Nothing to clean, never not scanned yet: \(String(describing: browsers))")
        let refused = BoardTools(listed: [.browsers], found: [.browsers: .init(page: .needsAccess, kept: nil)], docker: nil,
                                 largeFilesFloor: "100 MB", now: now).tiles.first
        try check(refused?.state == .neverScanned && refused?.spoken == "Browsers, needs access",
                  "a scan macOS let read nothing: a door that says so, never Nothing to clean: \(String(describing: refused))")
        let dockerOnly = BoardTools(listed: [.docker], found: [:], docker: .idle, largeFilesFloor: "100 MB", now: now)
        try check(dockerOnly.tiles.first?.captionText == BoardTools.notScannedYet,
                  "Docker's door says what its sheet says: \(String(describing: dockerOnly.tiles.first))")
        // Every door's words fit a 1x tile, at worst in their short form.
        let room = BoardLayout.valueRoom(.one)
        let micro = NSFont.systemFont(ofSize: TypeScale.size(.micro))
        func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: micro]).width }
        try check(width(BoardTools.notScannedYet) <= room && width(BoardTools.scanStopped) <= room, "the door's words fit a 1x tile")
        for days in [8.0, 13, 20, 45, 300, 700] {
            let kept = CleanLastScan(bytes: 1, isLowerBound: false, finishedAt: now.addingTimeInterval(-days * 24 * 3600))
            let caption = "scanned \(kept.age(at: now))", short = kept.age(at: now)
            try check(width(caption) <= room || width(short) <= room, "a stale age fits a 1x door: \(caption)")
        }
    }

    private static var pills: [String: String] {
        Dictionary(CleanCatalog.smartCards.map { ($0.card.id, $0.card.pill) }, uniquingKeysWith: { first, _ in first })
    }

    /// D313: Smart Clean's bar is filled as far as what it found is ticked, and shows only where something is ticked in results that can be
    /// cleaned (a scan's white bar, a failure, a kept scan and the menu bar's tile, M17, have none). The Review sheet's parts fill its bar.
    private static func theBarFillsAsFarAsItIsTicked() throws {
        let list: [(String, UInt64)] = [("xc", 12_000_000_000), ("models", 8_000_000_000), ("user-caches", 5_000_000_000)]
        let last = scan(list, daysAgo: 0)
        func tile(_ ids: Set<String>, last: CleanLastScan? = nil, cleanable: Bool = true, held: Bool = false, failed: Bool = false) -> BoardClean {
            BoardClean(phase: .results, cards: cards(list).map { ids.contains($0.id) ? ticked($0) : $0 }, lastScan: last, pills: pills,
                       failed: failed, cleanable: cleanable, heldTicks: held, now: now)
        }
        let some = tile(["xc", "models"], last: last), all = tile(["xc", "models", "user-caches"], last: last)
        try check(abs((some.smart.tickedShare ?? 0) - 0.8) < 1e-9 && all.smart.tickedShare == 1, "the ticked part of the total: \(String(describing: some.smart.tickedShare))")
        try check(some.smart.spoken.hasSuffix("80 percent selected") && all.smart.spoken.hasSuffix("all selected"), "VoiceOver says it: \(some.smart.spoken)")
        var record = last
        record.cards = list.map { CleanLastScan.Card(id: $0.0, found: $0.1, ticked: $0.0 == "models" ? $0.1 : 0) }
        try check(abs((tile([], last: record, held: true).smart.tickedShare ?? 0) - 0.32) < 1e-9, "a scheduled scan's ticks, held until the Review opens, count")
        try check(tile([], last: record).smart.tickedShare == nil, "and only while they are held")
        // A tick on what the found figure leaves out (a private-looking item) fills no whole bar.
        let odd = SmartCleanCard(id: "xc", name: "xc", family: cards(list)[0].family, categoryIDs: [], available: CleanFigure(bytes: 300), availableBytes: 300,
                                 selected: CleanFigure(bytes: 5_000), selectedBytes: 5_000, mark: .mixed)
        try check(BoardClean.tickedShare([odd], held: nil, total: 300) == 0.99, "a card ticked in part never reads as all")
        let locked = BoardClean(phase: .results, cards: cards(list).map(ticked), lastScan: last, pills: pills, cleanable: true, locked: true, now: now)
        try check(locked.smart.tickedShare == nil && some.smart.queued(after: nil, opens: nil).tickedShare == nil, "nor while the tile is gray or a scan is next")
        let rescan = BoardClean(phase: .scanning, cards: [], lastScan: last, pills: pills, now: now)
        let none = [tile([], last: last), tile(["xc"], last: last, cleanable: false), tile(["xc"], last: last, failed: true), rescan]
        try check(none.allSatisfy { $0.smart.tickedShare == nil }, "no bar with nothing ticked, on a kept scan, a failure or a rescan")
        try check(MenuBarBoard.smartClean(some).tickedShare == nil, "the menu bar's Smart Clean tile has no bar (M17)")
        try check(BoardLayout.tickedWidth(0.5, width: 200) == 100 && BoardLayout.tickedWidth(1, width: 200) == 200, "the fill is its share")
        try check(BoardLayout.tickedWidth(0.001, width: 200) == BoardLayout.bar && BoardLayout.tickedWidth(0.999, width: 200) == 200 - BoardLayout.bar,
                  "a small part still shows on either side")
        let widths = BoardLayout.segmentWidths([12.0, 8, 5, 4, 1].map { $0 / 30 } + [0.0001], width: 200)
        let filled = widths.reduce(0, +) + BoardLayout.segmentGap * CGFloat(widths.count - 1)
        try check(abs(filled - 200) < 0.001, "the sheet's parts and gaps fill its bar: \(filled)")
        try check(widths.allSatisfy { $0 >= BoardLayout.bar - 0.001 }, "a small part still shows: \(widths)")
        try check(zip(widths.prefix(5), widths.prefix(5).dropFirst()).allSatisfy { $0 >= $1 }, "larger groups stay wider: \(widths)")
        try check(BoardLayout.segmentWidths([], width: 200).isEmpty && BoardLayout.segmentWidths([0, 0], width: 200).isEmpty, "nothing to draw")
    }

    /// B13 (owner's real-window walk, 2026-12-21), D260: after the first scan the owner looked for a Clean button on Smart Clean's tile. This
    /// session's results say `Review and clean` in the caption, beside the arrow, and VoiceOver says it; a scan kept from before a relaunch,
    /// which its Review cannot clean, says its age alone. The longest figure and the words fit beside the arrow.
    private static func aFirstScanSaysWhatToPress() throws {
        let list: [(String, UInt64)] = [("xc", 12_100_000_000), ("logs", 1_400_000_000)]
        let live = BoardClean(phase: .results, cards: cards(list), lastScan: scan(list, daysAgo: 0), pills: pills, cleanable: true, now: now)
        try check(live.smart.caption == "Review and clean · just now" && live.smart.shortCaption == BoardClean.reviewAndClean
                  && live.smart.graphic == .go && live.smart.target == .smartClean, "this session's results: \(live.smart)")
        try check(live.smart.spoken.contains("Review and clean"), "VoiceOver says what the tile does: \(live.smart.spoken)")
        try check(live.age == "scanned just now", "the menu bar's caption is still the age: \(live.age ?? "nil")")
        let kept = BoardClean(phase: .results, cards: cards(list), lastScan: scan(list, daysAgo: 2), pills: pills, now: now).smart
        try check(kept.caption == "scanned 2 days ago", "a kept scan's Review cannot clean: \(kept)")
        for state: OverviewCleanLists.Phase in [.never, .scanning] {
            let tile = BoardClean(phase: state, cards: [], lastScan: nil, pills: pills, cleanable: true, now: now).smart
            try check(!tile.spoken.contains(BoardClean.reviewAndClean), "no words before results (\(state))")
        }
        let nothing = BoardClean(phase: .results, cards: [], lastScan: nil, pills: pills, cleanable: true, now: now).smart
        try check(!nothing.spoken.contains(BoardClean.reviewAndClean), "nor with Nothing to clean")
        let room = BoardLayout.valueRoom(.wide) - BoardLayout.goButton - BoardLayout.gap
        for mark in [CleanSizeMark.exact, .upTo, .both] {
            let figure = "\(CleanFigure.amount(987_600_000_000, mark: mark)) \(BoardClean.found)"
            let width = BoardLayout.valueWidth(figure, step: BoardFigure.steps.last ?? .subfigure)
            try check(width <= room, "\(figure) fits beside the arrow: \(width) of \(room)")
        }
        let micro = NSFont.systemFont(ofSize: TypeScale.size(.micro))
        let words = (BoardClean.reviewAndClean as NSString).size(withAttributes: [.font: micro]).width
        try check(words <= room, "the words fit beside the arrow: \(words) of \(room)")
    }

    /// D258, D259: the Disk's figure tries the `hero` step first and fits beside its dots at it, `987.6 GB free` at worst at a smaller one.
    private static func theLeadFigureFitsItsTile() throws {
        let dots = CGFloat(BoardLayout.dotColumns) * (BoardLayout.dot + BoardLayout.dotGap) - BoardLayout.dotGap
        let room = BoardLayout.valueRoom(.three) - dots - BoardLayout.gap
        try check(BoardLayout.valueWidth("26.2 GB free", step: BoardFigure.leadStep) <= room, "26.2 GB free leads at hero in \(room) pt")
        try check(BoardLayout.valueWidth("987.6 GB free", step: BoardFigure.steps[0]) <= room, "987.6 GB free fits at the figure step")
        let caption = NSFont.systemFont(ofSize: TypeScale.size(.micro))
        let tall = NSFont.systemFont(ofSize: TypeScale.size(.hero), weight: TypeScale.Weight.title.appKit)
        func line(_ font: NSFont) -> CGFloat { ceil(font.ascender - font.descender + font.leading) }
        let used = BoardLayout.labelLine + line(tall) + line(caption) + BoardLayout.barLane
        try check(used <= BoardLayout.tileHeight - 2 * BoardLayout.tileInset, "the label, the figure, the caption and the bar's lane fit 80 pt: \(used)")
    }

    private static func cards(_ list: [(String, UInt64)], ceilings: Set<String> = []) -> [SmartCleanCard] {
        let families = Dictionary(CleanCatalog.smartCards.map { ($0.card.id, $0.family) }, uniquingKeysWith: { first, _ in first })
        return list.compactMap { id, bytes in
            families[id].map {
                SmartCleanCard(id: id, name: id, family: $0, categoryIDs: [],
                               available: CleanFigure(bytes: bytes, mark: ceilings.contains(id) ? .upTo : .exact), availableBytes: bytes,
                               selected: CleanFigure(bytes: 0), selectedBytes: 0, mark: .off)
            }
        }
    }

    private static func scan(_ list: [(String, UInt64)], daysAgo: Double) -> CleanLastScan {
        CleanLastScan(bytes: list.reduce(0) { $0 + $1.1 }, isLowerBound: false, finishedAt: now.addingTimeInterval(-daysAgo * 24 * 3600),
                      cards: list.map { CleanLastScan.Card(id: $0.0, found: $0.1, ticked: 0) })
    }
}
