import Foundation
import TinyEngine

/// The board popover (spec 2026-12-14-menubar-board): each figure is its board tile's for the same reading (AC3), Top apps holds at
/// most five rows, busiest first (M7), the popover starts no scan (inferred), the AGENTS row fits four units with More never `+1`, a
/// reading in warning marks only its own tile (M14) while the footer reads `PopoverStatePill`'s words (M13), and the popover's size.
@MainActor enum MenuBarBoardTests {
    static func run() throws {
        try figuresAreTheBoardTiles()
        try topAppsAreFiveBusiestFirst()
        try smartCleanStartsNothing()
        try agentsFitOneRow()
        try aWarningMarksItsOwnTile()
        try theSizeFollowsTheList()
        try aTileOpensWhatItsBoardTileOpens()
        try theSlotBesideASessionGoesToTheLowestLimit()
        try bothLimitsFillTheRow()
        try smartCleanStandsOutAsOnTheBoard()
        try aTopAppsRowQuitsOnlyAnAppCoreAllows()
        print("PASS: 11 board popover checks (board figures, five apps, no scan, one AGENTS row, own-tile warnings, size, tile targets, the lowest limit beside a session, both limits, Smart Clean ready, Quit's rows)")
    }

    private static let gibibyte = Double(1 << 30)

    private static func usage(cpu: Float? = 36) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: cpu, cpuWarmingUp: cpu == nil, memoryUsedBytes: UInt64(14.8 * gibibyte), memoryTotalBytes: 24 << 30,
                       memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: "Apple M4 Pro",
                       logicalCores: 12, loadAverage: nil, swapUsedBytes: 0, swapTotalBytes: 0, memoryPressure: .normal, network: nil,
                       networkWarmingUp: true)
    }

    private static func disk(freeGB: Double) -> FfiDiskCapacity {
        FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: 494_384_795_648, availableBytes: UInt64(freeGB * 1_000_000_000))
    }

    private static func apps(_ count: Int) -> [PopoverSearchApp] {
        (0..<count).map { index in
            PopoverSearchApp(id: "app-\(index)", name: "App \(index)", icon: nil, processes: 1, cpuPercent: Double(count - index) * 10,
                             memoryBytes: 1 << 30, key: PopoverProcessKey(pid: UInt32(500 + index), startTime: 1))
        }
    }

    private static let now = Date(timeIntervalSince1970: 1_797_000_000)
    private static let codex = BoardAgents.Limit(tool: .codex, window: "5-hour", percentLeft: 72, share: 0.72)

    /// One slot beside a running session: the limit with a figure and the least left takes it, whichever tool is listed first.
    private static func theSlotBesideASessionGoesToTheLowestLimit() throws {
        let session = [BoardAgents.Session(id: "s", tool: .codex, label: "s", cpu: 10)]
        func first(_ limits: [BoardAgents.Limit]) -> String? {
            MenuBarBoard.agentTiles(limits: limits, sessions: session, warnings: ActiveWarnings(AttentionInputs())).first?.id
        }
        let roomy = BoardAgents.Limit(tool: .claudeCode, window: "5-hour", percentLeft: 90, share: 0.9)
        let waiting = BoardAgents.Limit(tool: .claudeCode, window: nil, percentLeft: 0, share: 0, waiting: true)
        let low = BoardAgents.Limit(tool: .codex, window: "5-hour", percentLeft: 6, share: 0.06)
        try check(first([roomy, low]) == "limit-codex", "Codex's low limit is not hidden behind Claude's")
        try check(first([waiting, codex]) == "limit-codex", "a figure comes before a tile with none")
        try check(first([roomy]) == "limit-claudeCode", "alone, Claude's takes it")
    }

    private static func session(_ id: String, cpu: Double?) -> BoardAgents.Session {
        BoardAgents.Session(id: id, tool: .claudeCode, label: id, cpu: cpu)
    }

    private static func board(cpu: Float? = 36, freeGB: Double = 158.2, clean: BoardClean? = nil, limits: [BoardAgents.Limit] = [codex],
                              sessions: [BoardAgents.Session] = [], list: [PopoverSearchApp]? = nil,
                              thermal: ThermalLevel = .nominal, warningLimits: [AttentionLimit] = []) -> MenuBarBoard {
        let usage = usage(cpu: cpu), disk = disk(freeGB: freeGB)
        var readings = PopoverReadings(usage: usage, groups: nil, sessions: nil, disk: disk, diskAlmostFull: false, lastScan: nil,
                                       thermal: thermal, warningLimits: warningLimits)
        readings.searchList = list
        let clean = clean ?? BoardClean(phase: .never, cards: [], lastScan: nil, pills: [:], now: now)
        return MenuBarBoard(usage: usage, disk: disk, sampling: true, awaitsDisk: true, clean: clean, limits: limits, sessions: sessions, readings: readings)
    }

    /// AC3, M10: CPU, Memory and the Disk read what the board's SYSTEM tiles read from the same sample, CPU and Memory at 1x where the
    /// board draws them at 2x (D253); the disk is 2x with one dot per 2% used.
    private static func figuresAreTheBoardTiles() throws {
        let system = BoardSystem(usage: usage(), capacity: disk(freeGB: 158.2), sampling: true, awaitsDisk: true)
        let model = board()
        try check(model.rows.count == 3 && model.rows.allSatisfy { BoardLayout.stripWidth($0.map(\.width)) <= BoardLayout.stripWidth([.four]) },
                  "three rows, each within a 4x tile: \(model.rows.map { $0.map(\.width) })")
        let row = model.rows[1]
        try check(row.map(\.id) == ["cpu", "memory", "disk"] && row.map(\.width) == [.one, .one, .two], "CPU 1x, Memory 1x, disk 2x")
        try check(row.map(\.label) == ["CPU", "Memory", "Disk"], "the board's names: \(row.map(\.label))")
        try check(row[0].figure == system.cpu.figure && row[0].caption == system.cpu.caption && row[0].glyph == system.cpu.glyph,
                  "CPU is the board's: \(row[0])")
        try check(row[1].figure == system.memory.figure && row[1].caption == system.memory.caption, "Memory is the board's: \(row[1])")
        try check(row[2].figure == system.disk.figure && row[2].figure?.hasSuffix(" GB free") == true && row[2].caption == system.disk.caption,
                  "the disk shows free only, the board's figure (M15): \(row[2])")
        // 336.2 of 494.4 GB used is 68%: 34 of 50 dots.
        try check(row[2].graphic == .halfDots(used: 34), "one dot per 2% used: \(String(describing: row[2].graphic))")
        let warming = board(cpu: nil)
        try check(warming.rows[1][0].state == .warming, "CPU before two samples collects, never a zero")
    }

    /// M7: the list holds the busiest five; before the popover's own sample there is no list, so the frame shows its measuring mark.
    private static func topAppsAreFiveBusiestFirst() throws {
        let rows = board(list: apps(9)).apps ?? []
        try check(rows.count == MenuBarBoard.appCount && rows.map(\.id) == (0..<5).map { "app-\($0)" }, "five rows, busiest first: \(rows.map(\.id))")
        try check(board(list: apps(3)).apps?.count == 3, "fewer apps, fewer rows")
        try check(board().apps == nil, "no list before the popover's own sample")
    }

    /// M17 and the inferred rule that the popover starts nothing: never scanned reads `No cleanup scan yet` with no caption, a running
    /// scan keeps the arrow, and every state opens Review.
    private static func smartCleanStartsNothing() throws {
        let never = board().rows[0][0]
        try check(never.width == .four && never.figure == MenuBarBoard.noScan && never.caption == nil, "never scanned: \(never)")
        try check(never.target == .smartClean && never.graphic == .go, "the arrow opens Review, it does not scan")
        let waiting = board(clean: BoardClean(phase: .never, cards: [], lastScan: nil, pills: [:], waiting: true, now: now)).rows[0][0]
        try check(waiting.figure == MenuBarBoard.noScan && waiting.caption == BoardClean.waitingToScan,
                  "a scan queued behind another operation says Waiting to scan, as the board does: \(waiting)")
        let scanning = board(clean: BoardClean(phase: .scanning, cards: [], lastScan: nil, pills: [:], now: now)).rows[0][0]
        try check(scanning.target == .smartClean && scanning.graphic == .go && scanning.progress != nil,
                  "a running scan keeps its progress and the arrow, never Stop: \(scanning)")
        let found = BoardClean(phase: .results, cards: [], lastScan: nil, pills: [:], now: now)
        try check(board(clean: found).rows[0][0].figure == found.smart.figure, "the found figure is the board's")
        let card = SmartCleanCard(id: "xc", name: "xc", family: .developer, categoryIDs: [], available: CleanFigure(bytes: 9_000_000_000),
                                  availableBytes: 9_000_000_000, selected: CleanFigure(bytes: 0), selectedBytes: 0, mark: .off)
        let kept = CleanLastScan(bytes: 9_000_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-2 * 86_400))
        let ready = BoardClean(phase: .results, cards: [card], lastScan: kept, pills: [:], cleanable: true, now: now)
        let freed = BoardClean(phase: .results, cards: [card], lastScan: kept, pills: [:], cleanable: true,
                               freed: BoardFreed(bytes: 13_700_000_000, mark: .exact), now: now)
        let after = board(clean: freed).rows[0][0]
        try check(after.figure == freed.smart.figure && after.caption == freed.smart.caption && after.emphasis == .none,
                  "after a Clean it says what is left, not the scan's age, with its own arrow (D272): \(after)")
        try check(board(clean: ready).rows[0][0].caption == "scanned 2 days ago", "a result keeps its age here (D260): \(board(clean: ready).rows[0][0])")
    }

    /// The AGENTS row within four units: a limit and two sessions; with three or more, one session and More `+N`, never `+1`.
    private static func agentsFitOneRow() throws {
        let ids = { (model: MenuBarBoard) in model.rows[2].map(\.id) }
        try check(ids(board(sessions: [session("a", cpu: 10), session("b", cpu: 90)])) == ["limit-codex", "session-b", "session-a"],
                  "a limit, then the sessions by CPU")
        let three = board(sessions: [session("a", cpu: 10), session("b", cpu: 90), session("c", cpu: 5)])
        try check(ids(three) == ["limit-codex", "session-b", "sessions-more"] && three.rows[2].last?.figure == "+2", "More +2, never +1")
        let five = board(limits: [], sessions: (0..<5).map { session("s\($0)", cpu: Double(10 - $0)) })
        try check(ids(five) == ["session-s0", "session-s1", "session-s2", "sessions-more"] && five.rows[2].last?.figure == "+2",
                  "no limit: three sessions and More: \(ids(five))")
        let quiet = board(sessions: [session("b", cpu: 3), session("a", cpu: 1)])
        try check(ids(quiet) == ["limit-codex", "session-a", "session-b"], "both read 0.0, so the id orders them: \(ids(quiet))")
        let idle = board(sessions: [session("c", cpu: 4), session("b", cpu: 3), session("a", cpu: 1)])
        try check(ids(idle) == ["limit-codex", "session-a", "sessions-more"], "the one slot does not move on a tiny change: \(ids(idle))")
        try check(ids(board(limits: [], sessions: [])) == ["agents-none"], "none: No agents running")
        try check(ids(board(limits: [codex, BoardAgents.Limit(tool: .openCode, window: "Weekly", percentLeft: 40, share: 0.4)])).count == 2,
                  "two limits fill the row while no session waits")
    }

    /// M13, M14, M21: CPU at 93% is critical on its own tile, the disk at 96% full is critical on its own, and the footer reads the
    /// lead warning; a hot Mac warns in the footer and marks no tile.
    private static func aWarningMarksItsOwnTile() throws {
        let busy = board(cpu: 93, freeGB: 19.8)
        try check(busy.rows[1].map(\.severity) == [.critical, .normal, .critical], "CPU and disk critical: \(busy.rows[1].map(\.severity))")
        try check(busy.pill.text == "CPU busy" && busy.pill.severity == .critical, "the footer leads with CPU: \(busy.pill)")
        let calm = board()
        try check(calm.rows.joined().allSatisfy { $0.severity == .normal } && calm.pill.text == "Normal", "a calm Mac: Normal")
        let hot = board(thermal: .serious)
        try check(hot.rows[1][0].severity == .normal && hot.pill.text == "Mac running hot", "thermal warns in the footer only")
        let low = board(limits: [BoardAgents.Limit(tool: .codex, window: "5-hour", percentLeft: 6, share: 0.06)],
                        warningLimits: [AttentionLimit(tool: .codex, window: "5-hour", percentLeft: 6)])
        try check(low.rows[2][0].severity == .warning && low.pill.text == "Codex limit low", "a low limit marks its tile: \(low.pill)")
        try check(!low.rows[2][0].low && !busy.rows[1][2].low, "with one mark, the popover's own, never the board's as well (D259)")
        let spent = board(warningLimits: [AttentionLimit(tool: .codex, window: "5-hour", percentLeft: 0)])
        try check(spent.rows[2][0].severity == .critical && spent.pill.severity == .critical, "a spent limit is critical")
        let weekly = board(warningLimits: [AttentionLimit(tool: .codex, window: "Weekly", percentLeft: 6)])
        try check(weekly.rows[2][0].severity == .normal && weekly.pill.text == "Codex limit low",
                  "a low weekly window leaves the 5-hour tile with room unmarked; the footer names it")
    }

    /// M32: two limits fill the row, each naming its own tool's sessions; one limit leaves the other half to the Sessions tile.
    private static func bothLimitsFillTheRow() throws {
        defer { PopoverRefreshSwitch.override = nil }
        PopoverRefreshSwitch.override = true
        var working = session("a", cpu: 90)
        working.working = true
        let claude = BoardAgents.Limit(tool: .claudeCode, window: "5-hour", percentLeft: 41, share: 0.41, resets: "18:10")
        let row = { (limits: [BoardAgents.Limit], sessions: [BoardAgents.Session]) in board(limits: limits, sessions: sessions).rows[2] }
        let both = row([codex, claude], [working, session("b", cpu: 1), BoardAgents.Session(id: "c", tool: .codex, label: "c", cpu: 1)])
        try check(both.map(\.id) == ["limit-codex", "limit-claudeCode"] && both.map(\.width) == [.two, .two], "both limits: \(both.map(\.id))")
        try check(both[1].sessions == .init(count: 1, working: true) && both[0].sessions == .init(count: 1, working: false),
                  "each names its own tool's sessions: \(both.map(\.sessions))")
        try check(both[1].captionText == "of 5-hour limit left" && both[1].resetMark == "18:10" && both[0].resetMark == nil,
                  "the reset stands apart from the caption: \(both[1])")
        try check(both[1].spoken.contains("resets 18:10") && both[1].spoken.contains("1 session working"), "VoiceOver says both: \(both[1].spoken)")
        var out = claude
        out.runsOut = "13:50"
        var stale = codex
        stale.age = "2h ago"
        let odd = row([stale, out], [working, BoardAgents.Session(id: "c", tool: .codex, label: "c", cpu: 1)])
        try check(odd[1].resetMark == nil && odd[1].captionText == out.caption, "a projected run-out keeps its words")
        try check(odd[0].sessions == nil, "a stale limit's age keeps the label's row")
        let twin = BoardAgents.Limit(tool: .claudeCode, account: "work", window: "5-hour", percentLeft: 80, share: 0.8)
        try check(row([claude, twin], [working]).filter { $0.sessions != nil }.count == 1, "two accounts name one tool's sessions once")
        let one = row([codex], [working, session("b", cpu: 1)])
        try check(one.map(\.id) == ["limit-codex", "sessions"] && one[1].width == .two && one[0].sessions == nil, "one limit, then Sessions: \(one.map(\.id))")
        try check(row([], [working]).map(\.width) == [.two] && row([], []).map(\.id) == ["agents-none"], "no limit: Sessions alone, or none")
        try check(row([codex], []).map(\.id) == ["limit-codex"], "a limit alone")
    }

    /// M33: the tile takes the board's blue and its words while the scan has something ticked, and nothing else.
    private static func smartCleanStandsOutAsOnTheBoard() throws {
        defer { PopoverRefreshSwitch.override = nil }
        PopoverRefreshSwitch.override = true
        let scan = CleanLastScan(bytes: 9_000_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-3_600))
        func clean(ticked: UInt64, cleanable: Bool) -> BoardClean {
            let card = SmartCleanCard(id: "xc", name: "xc", family: .developer, categoryIDs: [], available: CleanFigure(bytes: 9_000_000_000),
                                      availableBytes: 9_000_000_000, selected: CleanFigure(bytes: ticked), selectedBytes: ticked,
                                      mark: ticked > 0 ? .on : .off)
            return BoardClean(phase: .results, cards: [card], lastScan: scan, pills: [:], cleanable: cleanable, now: now)
        }
        let ready = clean(ticked: 9_000_000_000, cleanable: true)
        let blue = board(clean: ready).rows[0][0]
        try check(blue.emphasis == .ready && blue.caption == ready.smart.caption && blue.target == .smartClean, "ready is the board's: \(blue)")
        let untouched = board(clean: clean(ticked: 0, cleanable: true)).rows[0][0]
        try check(untouched.emphasis == .none && untouched.caption == "scanned 1 hour ago", "nothing ticked stays gray: \(untouched)")
        defer { LastScanSwitch.override = nil }
        LastScanSwitch.override = false
        let plain = board(clean: clean(ticked: 0, cleanable: false)).rows[0][0]
        try check(plain.emphasis == .none && plain.graphic == .go && plain.target == .smartClean, "a kept scan keeps the arrow: \(plain)")
        LastScanSwitch.override = true
        let old = board(clean: clean(ticked: 0, cleanable: false)).rows[0][0]
        try check(old.fromLastScan && old.graphic == .rescan && old.target == .smartCleanScan && old.faceTarget == .smartClean
                  && old.caption == LastScanLook.caption("1 hour ago"), "M35: gray, dated, and its button scans again: \(old)")
        let tile = board(clean: ready).rows[0][0]
        try check(tile.graphic == .go && tile.target == .smartClean && tile.faceTarget == nil, "this launch's scan keeps the arrow")
        PopoverRefreshSwitch.override = false
        try check(board(clean: clean(ticked: 0, cleanable: false)).rows[0][0].graphic == .go, "off, the popover scans nothing")
        PopoverRefreshSwitch.override = true
        PopoverRefreshSwitch.override = false
        try check(board(clean: ready).rows[0][0].emphasis == .none, "off, the tile is as it was")
    }

    /// M34: a Top apps row offers Quit for an app whose lead process core allows, never for a refused one or a lone process.
    private static func aTopAppsRowQuitsOnlyAnAppCoreAllows() throws {
        func group(_ name: String, bundle: Bool = true, refusal: FfiRefusal? = nil) -> AppGroup {
            let path = "/Applications/\(name).app"
            return AppGroup(id: "app:\(path)", name: name, bundlePath: bundle ? path : nil, members: [
                FfiProcessInfo(pid: 40, name: name, user: "alice", isCurrentUser: true, parentPid: nil, startTime: 10, cpuPercent: 20,
                               cpuMeasured: true, memoryBytes: 1024, executablePath: nil, refusal: refusal)
            ])
        }
        func key(_ group: AppGroup) -> PopoverProcessKey? {
            board(list: [PopoverSearchApp(group, key: group.popoverLead)]).apps?.first?.quitKey
        }
        try check(key(group("Editor")) == PopoverProcessKey(pid: 40, startTime: 10), "an app's row is held by its lead process")
        try check(key(group("Guard", refusal: .protected(name: "Guard"))) == nil, "a refused app has no Quit")
        try check(key(group("tool", bundle: false)) == nil, "a lone process has no Quit")
        // Held, the rows keep their places under the pointer while their figures move.
        let before = board(list: apps(3)).apps ?? [], after = Array((board(list: apps(4)).apps ?? []).reversed().prefix(2))
        let held = MenuBarBoardHold.rows(before, now: after)
        try check(held.map(\.id) == before.map(\.id) && held[2] == after.first { $0.id == "app-2" } && held[0] == before[0],
                  "held rows stay, with fresh figures where there are any: \(held.map(\.cpu))")
        try check(MenuBarBoardHold.rows(nil, now: after) == after, "nothing held, the list as it is")
    }

    /// The width puts the tiles' edges at 20 and 450; five rows make 640 pt, under the 660 cap; a short screen shows fewer whole rows.
    private static func theSizeFollowsTheList() throws {
        try check(MenuBarBoardSize.width == 470, "470 pt wide: \(MenuBarBoardSize.width)")
        try check(MenuBarBoardSize.height(visible: nil, rows: nil) == 640, "five rows: \(MenuBarBoardSize.height(visible: nil, rows: nil))")
        try check(MenuBarBoardSize.rows(visible: 556, rows: nil) < MenuBarBoard.appCount, "a short screen shows fewer rows")
        try check(MenuBarBoardSize.rows(visible: nil, rows: 2) == 2, "two apps, two rows")
    }

    /// Inferred: a tile opens the window on what its board tile opens, and nothing scans.
    private static func aTileOpensWhatItsBoardTileOpens() throws {
        let name = "tinysift-menubar-board-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        }
        let state = AppState(cleanEngine: FakeCleanEngine(), markerDirectory: directory, cleanDefaults: defaults)
        state.screen = .cpu
        state.openFromPopoverBoard(.smartClean)
        try check(state.screen == .overview && state.boardSheet == .review(.top) && state.clean.phase != .scanning,
                  "on the board, Smart Clean opens the Review sheet and scans nothing")
        state.boardSheet = nil
        state.openFromPopoverBoard(.smartCleanScan)
        try check(state.screen == .overview && state.boardSheet != nil, "Scan Again opens the sheet that shows the scan or its question")
        state.boardSheet = nil
        state.openFromPopoverBoard(.diskSheet)
        try check(state.boardSheet == .disk, "on the board, the disk opens its sheet")
        state.boardSheet = nil
        state.openFromPopoverBoard(.popover(.memory))
        try check(state.screen == .overview && state.boardPopoverAsked == .memory, "Memory opens its popover on the board")
    }
}
