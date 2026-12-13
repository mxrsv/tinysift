import Foundation
import TinyEngine

/// The widget board's step 2 (spec 2026-12-13-widget-board): CLEAN adds up (AC5, D15), stands alone before a fresh result (D32, D37) and
/// holds no Docker or Projects group; a rescan dims its groups (D35); the chip follows the `diskFull` alert (D45); rows wrap strip by
/// strip (D42); the window opens at the board's size (D49); AGENTS folds what does not fit into More (D48 leaves no Claude tile).
@MainActor enum BoardStripsTests {
    static func run() throws {
        try cleanShowsTheFourLargestAndMoreAddsUp()
        try cleanStandsAloneBeforeAFreshResult()
        try cleanNeverCountsDockerOrProjects()
        try aRescanDimsTheLastFigures()
        try theChipFollowsTheDiskFullAlert()
        try rowsWrapStripByStrip()
        try theWindowOpensAtTheBoardsSize()
        try agentsFoldSessionsIntoMore()
        try toolsJoinTheirAgeWhenItFits()
        print("PASS: 9 board strip checks (CLEAN adds up, alone before a fresh scan, no Docker or Projects, rescan dimmed, chip = diskFull, wrap, D49 size, AGENTS More, D47 age)")
    }

    private static let gigabyte: UInt64 = 1_000_000_000
    private static let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private static let offered = Set(CleanCatalog.smartCards(projectsOn: true).map(\.card.id))

    private static func group(_ id: String, _ tenths: UInt64) -> BoardClean.Group { BoardClean.Group(id: id, bytes: tenths * gigabyte / 10) }

    private static let groups = [group("pkg", 19), group("xc", 121), group("homebrew", 44), group("models", 87), group("user-caches", 53),
                                 group("logs", 4), group("trash", 4), group("ed", 14)]

    private static func kept(_ groups: [BoardClean.Group], daysAgo: Double) -> CleanLastScan {
        CleanLastScan(bytes: 0, isLowerBound: false, finishedAt: now.addingTimeInterval(-daysAgo * 24 * 3600),
                      cards: groups.map { CleanLastScan.Card(id: $0.id, found: $0.bytes, ticked: 0) })
    }

    /// AC5, D15: the children are the four largest groups, More sums the rest, and both add up to the found total for the same scan.
    private static func cleanShowsTheFourLargestAndMoreAddsUp() throws {
        let clean = BoardClean.make(BoardClean.Input(phase: .results, groups: groups, lastScan: kept(groups, daysAgo: 2), offered: offered, now: now))
        try check(clean.children.map(\.id) == ["clean.xc", "clean.models", "clean.user-caches", "clean.homebrew"],
                  "the four largest, largest first: \(clean.children.map(\.id))")
        let total = groups.reduce(UInt64(0)) { $0 + $1.bytes }
        let shown = [121, 87, 53, 44].reduce(UInt64(0)) { $0 + UInt64($1) * gigabyte / 10 }
        try check(clean.foundBytes == total, "the found total is every group's found figure: \(String(describing: clean.foundBytes))")
        try check(clean.more?.figure == BoardClean.figure(total - shown, mark: .exact) && clean.more?.caption == "+4 groups",
                  "More sums the other four: \(String(describing: clean.more))")
        try check(clean.smartClean.figure == BoardClean.figure(total, mark: .exact), "Smart Clean shows the found total")
        try check(clean.smartClean.caption == "found · scanned 2 days ago", "found, with the scan's age: \(clean.smartClean.caption ?? "nil")")
        try check(clean.tiles.filter(\.cleanable).map(\.id) == ["clean.smart"], "green only on the Smart Clean total (D8)")
        try check((clean.children + [clean.more].compactMap { $0 }).allSatisfy { $0.width == .one } && clean.smartClean.width == .three,
                  "Smart Clean 3x, children and More 1x")
        try check(clean.children.map(\.caption) == ["Review first", "Large downloads", "Rebuilds itself", "Downloads again"],
                  "a child's caption is its safety pill (D46): \(clean.children.map(\.caption))")
        try check(clean.children[0].glyph == .app(bundleID: XcodePresence.bundleIdentifier, symbol: SmartCleanGroupSymbol.of("xc"))
                  && clean.children[1].glyph == .symbol(SmartCleanGroupSymbol.of("models")), "Xcode's own icon, a symbol for the rest (D12)")
        try check(clean.smartClean.arrow == BoardClean.reviewName && clean.smartClean.destination == .smartClean
                  && clean.children[0].destination == .cleanGroup("xc"), "the arrow reviews, a child opens its group; nothing cleans")
        guard case .segments(let shares) = clean.smartClean.graphic else { throw Failure("Smart Clean draws its groups' bar") }
        try check(shares.count == 5 && abs(shares.reduce(0, +) - 1) < 1e-9, "one part per child and More, adding up to the whole: \(shares)")
        // A tie keeps the order the groups came in (the catalogue's).
        let tie = BoardClean.make(BoardClean.Input(phase: .results, groups: [group("a", 5), group("logs", 9), group("pkg", 9)],
                                                   offered: ["a", "logs", "pkg"], now: now))
        try check(tie.children.map(\.id) == ["clean.logs", "clean.pkg", "clean.a"] && tie.more == nil, "ties keep their order; no More with three")
    }

    /// D32, D37: Smart Clean alone before a scan and past `freshFor`; a scan that found nothing says so.
    private static func cleanStandsAloneBeforeAFreshResult() throws {
        let never = BoardClean.make(BoardClean.Input(phase: .idle, offered: offered, now: now))
        try check(never.tiles.count == 1 && never.smartClean.figure == BoardClean.scanName && never.smartClean.arrow == BoardClean.scanName
                  && never.smartClean.destination == .scanSmartClean && never.smartClean.caption == SmartCleanPlaces.idleLine,
                  "never scanned: Scan this Mac, alone: \(never.smartClean)")
        try check(!never.smartClean.cleanable, "no green before a result")
        let stale = BoardClean.make(BoardClean.Input(phase: .idle, lastScan: kept(groups, daysAgo: 8), offered: offered, now: now))
        try check(stale.tiles.count == 1 && stale.smartClean.figure == BoardClean.scanName, "a result older than seven days counts as never")
        let fresh = BoardClean.make(BoardClean.Input(phase: .idle, lastScan: kept(groups, daysAgo: 6), offered: offered, now: now))
        try check(fresh.children.count == 4 && fresh.more != nil, "a fresh kept result draws its groups after a relaunch")
        let empty = BoardClean.make(BoardClean.Input(phase: .results, groups: [], lastScan: kept([], daysAgo: 0), offered: offered, now: now))
        try check(empty.tiles.count == 1 && empty.smartClean.figure == BoardClean.nothingToClean && empty.smartClean.caption == "scanned just now"
                  && !empty.smartClean.cleanable, "nothing found: Nothing to clean, alone (D37): \(empty.smartClean)")
        let failed = BoardClean.make(BoardClean.Input(phase: .idle, lastScan: kept(groups, daysAgo: 1), offered: offered, failed: true, now: now))
        try check(failed.smartClean.dimmed && failed.smartClean.captionText == BoardTileContent.scanFailed && failed.children.allSatisfy(\.dimmed),
                  "a failed scan keeps the last figures, dimmed, with Scan failed (D38)")
    }

    /// Docker is never offered and the Projects page owns build output: neither is a child nor in the total, kept or fresh.
    private static func cleanNeverCountsDockerOrProjects() throws {
        let foreign = [group("docker", 900), group("out", 800), group("recent", 700)]
        let withForeign = groups + foreign
        let fresh = BoardClean.make(BoardClean.Input(phase: .results, groups: withForeign, offered: offered, now: now))
        let kept = BoardClean.make(BoardClean.Input(phase: .idle, lastScan: kept(withForeign, daysAgo: 1), offered: offered, now: now))
        let total = groups.reduce(UInt64(0)) { $0 + $1.bytes }
        for clean in [fresh, kept] {
            try check(!clean.children.contains { ["clean.docker", "clean.out", "clean.recent"].contains($0.id) }, "no Docker or Projects child")
            try check(clean.foundBytes == total, "and not in the total: \(String(describing: clean.foundBytes))")
        }
        try check(!offered.contains("docker") && !offered.contains("out") && !offered.contains("recent"), "Smart Clean offers neither")
    }

    /// D34, D35: a rescan keeps the last figures, dimmed, and the progress bar is white, never green.
    private static func aRescanDimsTheLastFigures() throws {
        let clean = BoardClean.make(BoardClean.Input(phase: .scanning(fraction: 0.4), lastScan: kept(groups, daysAgo: 2), offered: offered, now: now))
        try check(clean.children.count == 4 && clean.children.allSatisfy { if case .rescanning = $0.state { true } else { false } },
                  "children keep their last figures, dimmed")
        try check(clean.smartClean.graphic == .bar(share: 0.4) && !clean.smartClean.cleanable, "a white progress bar, no green")
        let first = BoardClean.make(BoardClean.Input(phase: .scanning(fraction: 0.1), offered: offered, now: now))
        try check(first.tiles.count == 1 && first.smartClean.state == .scanning, "a first scan has nothing to keep")
    }

    /// D45: the chip shows exactly when `diskFull` would notify, at its level, and never while the alert is off.
    private static func theChipFollowsTheDiskFullAlert() throws {
        let total: UInt64 = 1000 * gigabyte
        for (usedPercent, level, on) in [(96, nil, true), (95, nil, true), (94, nil, true), (90, 86, true), (90, 91, true), (99, nil, false), (85, 86, true)] as [(UInt64, Int?, Bool)] {
            let used = total / 100 * usedPercent
            let levels: [AlertKind: Int] = level.map { [.diskFull: $0] } ?? [:]
            let alerts: Set<AlertKind> = on ? [.diskFull] : []
            let chip = BoardChip.words(used: used, total: total, on: alerts, levels: levels)
            var episodes = AlertEpisodes()
            let notices = episodes.evaluate(AlertReadings(diskUsed: used, diskTotal: total), on: alerts, levels: levels, at: now)
            let fires = notices.contains { $0.kind == .diskFull }
            try check((chip != nil) == fires, "chip and alert agree at \(usedPercent)% used, level \(String(describing: level)), on \(on)")
            if fires { try check(chip == AlertKind.diskFull.title, "the alert's words") }
        }
        try check(BoardChip.words(used: 96 * gigabyte, total: 100 * gigabyte, on: [.diskFull], levels: [:]) == "Startup disk almost full",
                  "96% used at the default 95%")
        try check(BoardChip.words(used: 96 * gigabyte, total: 100 * gigabyte, on: [], levels: [:]) == nil, "the alert off: no chip")
        try check(BoardChip.words(used: 90 * gigabyte, total: 100 * gigabyte, on: [.diskFull], levels: [:]) == nil,
                  "the menu bar's 85% warning is not the chip")
        try check(BoardChip.words(used: nil, total: nil, on: [.diskFull], levels: [:]) == nil, "an unread disk: no chip")
    }

    /// D42: a row wraps strip by strip; at the window's minimum width APPS drops below TOOLS, at the default width they share a row.
    private static func rowsWrapStripByStrip() throws {
        // With Docker's tile (development builds): without it TOOLS and APPS are 920 pt and fit 1024 pt with their margins.
        defer { DockerPageSwitch.override = nil }
        DockerPageSwitch.override = true
        let content = reference()
        let row = content.rows[2].map(\.width)
        try check(content.rows[2].map(\.id) == ["tools", "apps"], "TOOLS and APPS share the third row (D16)")
        try check(BoardLayout.lines(row, width: WindowLayout.previous.minimumWidth) == [[0], [1]], "1024 pt: APPS below TOOLS")
        try check(BoardLayout.lines(row, width: BoardLayout.defaultWindowSize(dockerOn: true).width) == [[0, 1]], "the default width: one row")
        try check(BoardLayout.lines([900], width: 600) == [[0]], "a strip wider than the window keeps its line; it never splits")
        try check(content.rows.flatMap { $0 }.flatMap(\.tiles).allSatisfy { BoardLayout.Width.allCases.contains($0.width) }, "tiles keep their class")
    }

    /// D49: the widest row plus 40 pt a side, by the top bar and four rows with their gaps.
    private static func theWindowOpensAtTheBoardsSize() throws {
        try check(BoardLayout.widestRow(dockerOn: true) == 1030, "TOOLS with Docker beside APPS: \(BoardLayout.widestRow(dockerOn: true))")
        let size = BoardLayout.defaultWindowSize(dockerOn: true)
        try check(size.width == 1110, "1110 pt wide: \(size.width)")
        let height = BoardLayout.topBar + 5 * BoardLayout.stripGap + 4 * BoardLayout.rowHeight
        try check(size.height == height.rounded(.up) && (680...760).contains(size.height), "about 720 pt tall: \(size.height)")
        try check(BoardLayout.defaultWindowSize(dockerOn: false).width == 1000, "without Docker's tile, 1000 pt")
        let reference = reference()
        try check(BoardLayout.rowWidth(reference.rows[2].map(\.width)) == BoardLayout.widestRow(dockerOn: DockerPageSwitch.isOn),
                  "the reference rows are the board's own")
    }

    /// D48: the Codex limit first, then a tile per session, More when they exceed the widest row; no session says so; no Claude tile.
    private static func agentsFoldSessionsIntoMore() throws {
        let sessions = (1...12).map { BoardAgents.Session(id: "\($0)", tool: .claudeCode, label: "project-\($0)", cores: Double($0) / 10) }
        let limit = AgentLimitWindow(label: AgentLimitWindow.label(minutes: 300), percentLeft: 72, resetsIn: "2h")
        let tiles = BoardAgents.tiles(limit: limit, sessions: sessions, room: BoardLayout.sessionRoom(widest: 1030, fixed: [.two]))
        try check(tiles.first?.id == "agents.limit.codex" && tiles.first?.width == .two && tiles.first?.figure == "72%"
                  && tiles.first?.caption == "of 5-hour limit left", "the Codex limit 2x first: \(String(describing: tiles.first))")
        try check(tiles.count == 8 && tiles.last?.id == "agents.more" && tiles.last?.figure == "+6", "six sessions and More +6: \(tiles.map(\.id))")
        try check(BoardLayout.stripWidth(tiles.map(\.width)) <= 1030, "AGENTS never widens the board")
        try check(tiles[1].label == "project-12" && tiles[1].figure == ResourceFormat.decimal(1.2, digits: 1) && tiles[1].caption == "cores",
                  "the busiest first, its folder as the label and its cores")
        try check(!tiles.contains { $0.glyph == .tool(.claudeCode) && $0.width == .two }, "no Claude limit tile (D48)")
        let none = BoardAgents.tiles(limit: nil, sessions: [], room: 9)
        try check(none.count == 1 && none[0].captionText == OverviewAgentCard.emptyLine && none[0].figure == nil,
                  "no session: Overview's sentence, no figure")
        try check(BoardAgents.tiles(limit: nil, sessions: nil, room: 9).first?.state == .warming, "before a sample: collecting")
        let content = reference()
        try check(content.rows[3].map(\.id) == ["agents"] && content.rows.count == 4, "four rows, AGENTS last")
    }

    /// D47: a scan's age joins the caption when both fit, else the caption stays alone; never scanned offers Scan.
    private static func toolsJoinTheirAgeWhenItFits() throws {
        try check(BoardCaption.joined(BoardTools.sleeping(6), age: "2 days ago", width: .two) == "6 sleeping projects · 2 days ago", "2x holds both")
        try check(BoardCaption.joined("over 100 MB", age: "2 days ago", width: .one) == "over 100 MB", "1x keeps the caption alone")
        let tools = BoardTools.tiles(BoardTools.Input(largeFiles: .result(figure: "23", caption: "over 100 MB", age: "just now"),
                                                      docker: .absent("Docker isn't on this Mac")))
        try check(tools.map(\.width) == [.one, .one, .two, .one, .one], "Large files, Duplicates, Projects 2x, Docker, Browsers")
        try check(tools[1].state == .neverScanned && tools[1].figure == nil, "never scanned: the Scan pill")
        try check(tools[3].state == .notInstalled("Docker isn't on this Mac"), "a tool not on this Mac says so (D36)")
        try check(!tools.contains(where: \.cleanable) && !tools.contains(where: \.dot), "TOOLS are never green")
        try check(BoardTools.tiles(BoardTools.Input()).count == 4, "no Docker tile while its page is off")
        try check(BoardFigure.parts("12.1 GB")?.number == "12.1" && BoardFigure.parts("up to 3.2 GB")?.lead == "up to "
                  && BoardFigure.parts("36%") == nil && BoardFigure.parts("Normal") == nil, "a figure's number and its unit")
    }

    private static func reference() -> BoardContent {
        let clean = BoardClean.make(BoardClean.Input(phase: .results, groups: groups, offered: offered, now: now))
        let tools = BoardTools.Input(largeFiles: .result(figure: "23", caption: "over 100 MB", age: nil),
                                     docker: DockerPageSwitch.isOn ? .never : nil)
        return BoardContent.make(system: BoardSystem(usage: nil, capacity: nil, sampling: true, awaitsDisk: true), clean: clean, tools: tools,
                                 applications: BoardApps.applications(.read(142), updates: 3), loginItems: BoardApps.loginItems(.read(9)),
                                 codex: nil, sessions: [], chip: nil)
    }

    private struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }
}
