import Foundation
import TinyEngine

// The menu bar popover as a small board (spec 2026-12-14-menubar-board, M2, M5 to M7, M10, M13 to M17, M21, M22): one strip of three
// rows of the board's tiles, a plain Top apps list and a footer. On for release (owner, 2026-12-14), ahead of the board window it
// borrows from. A logic type: `MenuBarBoardFrame` draws it.
//
// Public API
//   MenuBarBoard(usage:disk:sampling:awaitsDisk:clean:limits:sessions:readings:)   the rows, the apps and the footer from the board's derivations
//   MenuBarBoard.rows                     Smart Clean 4x; CPU, Memory, Disk 2x; the agents (M10)
//   MenuBarBoard.pill                     `Normal`, or the worst active warning in its words and tone (M13, M21, M22)
//   MenuBarBoard.agentTiles(limits:sessions:warnings:)   the AGENTS row within four units
//   MenuBarBoard.limitsRow(limits:sessions:warnings:)    the same row with both limits, behind `PopoverRefreshSwitch` (M32)
//   PopoverRefreshSwitch                  the board's Smart Clean, both limits and Quit on Top apps (M32 to M34)
//   MenuBarBoardSize                      the popover's 470 pt width and its height for the apps rows that fit

/// Whether the popover follows the board's Smart Clean colours, shows both limits and lets a Top apps row quit its app (M32 to M34): on in
/// development and canary builds, where the Develop menu turns it off and on; off in a release until the owner says it is on. Checks set
/// `override`.
enum PopoverRefreshSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.popoverRefresh) }
}

struct MenuBarBoard: Equatable {
    /// The strip's three rows, each at most one 4x tile wide.
    let rows: [[BoardTileContent]]
    /// The Top apps rows, busiest first, at most `appCount`; nil until the popover's own sample (the list's measuring mark).
    let apps: [PopoverProcessRow]?
    /// The footer's words: `Normal` with its green check (M22), or the worst warning in `PopoverStatePill`'s words (M13), in its tone (M21).
    let pill: PopoverStatePill

    /// The most apps the list shows (M7); a short screen shows the whole rows that fit.
    static let appCount = 5
    /// Units a row holds: one 4x tile.
    static let rowUnits = 4

    /// `usage` and `disk` are the readings `readings` was built from (the popover's own sample while it is current, else the background
    /// record), fed through the board's own `BoardSystem`, so each figure is its board tile's for the same reading (AC3) and each tile's
    /// warning agrees with the footer. `sampling` and `awaitsDisk` are the board's (`AppState.awaitsDiskReading`): a reading not in yet collects, one that failed
    /// says so. `clean` is the board's `BoardClean`; `limits` and `sessions` the board's AGENTS inputs.
    init(usage: FfiSystemUsage?, disk: FfiDiskCapacity?, sampling: Bool, awaitsDisk: Bool, clean: BoardClean, limits: [BoardAgents.Limit],
         sessions: [BoardAgents.Session], readings: PopoverReadings) {
        let warnings = Self.warnings(readings)
        let system = BoardSystem(usage: usage, capacity: disk, sampling: sampling, awaitsDisk: awaitsDisk)
        var cpu = system.cpu, memory = system.memory, startup = Self.disk(system.disk, capacity: disk)
        // Each tile marks its own reading only: thermal and the limits warn in the footer and on their own tiles, never on CPU.
        cpu.severity = warnings.severity { $0 == .cpu }
        memory.severity = warnings.severity { $0 == .memory }
        startup.severity = warnings.severity { $0 == .disk }
        let agents = PopoverRefreshSwitch.isOn ? Self.limitsRow(limits: limits, sessions: sessions, warnings: warnings)
            : Self.agentTiles(limits: limits, sessions: sessions, warnings: warnings)
        rows = [[Self.smartClean(clean)], [cpu, memory, startup], agents]
        apps = readings.processes.map { Array($0.prefix(Self.appCount)) }
        pill = PopoverStatePill(warnings)
    }

    /// The popover's active warnings with the disk at the app's two levels, so a disk over the critical level reads red (M14, M21); today's
    /// popover holds the disk at warning (`PopoverReadings.diskSeverity`).
    static func warnings(_ readings: PopoverReadings) -> ActiveWarnings {
        var inputs = readings.attentionInputs
        if let total = readings.diskTotal, readings.diskFree != nil {
            let level = Severity.disk(usedBytes: readings.diskUsed, totalBytes: total)
            inputs.disk = readings.diskAlmostFull ? max(level, .warning) : level
        }
        return ActiveWarnings(inputs, locked: false)
    }

    /// Smart Clean 4x (M10, M17): the board's tile with its arrow, and a click that opens Review in the window. The popover starts and stops
    /// nothing: before a scan it reads `No cleanup scan yet` with no caption, and while a scan runs it keeps its progress with the arrow.
    /// With `PopoverRefreshSwitch` it takes the board's blue (M33), and its Scan Again over a scan from before this launch (M35).
    static func smartClean(_ clean: BoardClean) -> BoardTileContent {
        let board = clean.smart
        var tile = BoardTileContent(id: board.id, label: board.label, glyph: board.glyph, width: .four, state: board.state, target: .smartClean)
        // A result keeps its scan's age here: the board's caption names its Review instead (D260).
        // After a Clean the board's caption says what is left, which holds here too (D272).
        let result = board.valueTone == .cleanable && board.emphasis != .done && !board.fromLastScan
        tile.caption = result ? clean.age : board.caption
        tile.shortCaption = result ? nil : board.shortCaption
        tile.valueTone = board.valueTone
        if PopoverRefreshSwitch.isOn {
            // M33: the tile is blue while this session's scan has something ticked, as the board's, and then says what its click is for.
            tile.emphasis = board.emphasis
            if board.emphasis == .ready {
                tile.caption = board.caption
                tile.shortCaption = board.shortCaption
            }
        }
        tile.progress = board.progress
        tile.soFar = board.soFar
        tile.fromLastScan = board.fromLastScan
        tile.captionDates = board.captionDates
        tile.barLane = true
        tile.graphic = .go
        if PopoverRefreshSwitch.isOn, board.graphic == .rescan {
            // M35: over a scan from before this launch the button scans again, in the window; a click beside it still opens Review.
            tile.graphic = .rescan
            tile.target = .smartCleanScan
            tile.faceTarget = .smartClean
        }
        if (board.target == .smartCleanScan && !board.fromLastScan) || board.state == .neverScanned {
            tile.state = .value(noScan)
            // A scan queued behind another operation says so here too, as on the board.
            tile.caption = board.caption == BoardClean.waitingToScan ? BoardClean.waitingToScan : nil
        }
        return tile
    }

    /// Today's popover line before a scan, which the popover cannot start.
    static let noScan = "No cleanup scan yet"

    /// The Disk at 2x: the board's figure and caption, its grid at one dot per 2% used, from the same capacity reading.
    static func disk(_ board: BoardTileContent, capacity: FfiDiskCapacity?) -> BoardTileContent {
        var tile = BoardTileContent(id: board.id, label: board.label, glyph: board.glyph, width: .two, state: board.state, target: board.target)
        tile.caption = board.caption
        if board.graphic != nil, let capacity, capacity.totalBytes > 0 {
            let free = min(capacity.availableBytes, capacity.totalBytes)
            tile.graphic = .halfDots(used: BoardLayout.usedDots(used: capacity.totalBytes - free, total: capacity.totalBytes))
        }
        return tile
    }

    /// The AGENTS row within four units: limits first (2x each; one while sessions wait for room), then sessions (1x, most CPU first). When
    /// the sessions do not all fit, the last slot is a More `+N` counting the rest, so it never reads `+1`. With neither, the board's 2x
    /// `0` over `No agents running`. A limit in warning carries its tone (M14). When there are more limits than slots, a limit with a
    /// figure comes before a waiting or unreadable one and the least left first, so Claude's tile never hides Codex's low limit.
    static func agentTiles(limits: [BoardAgents.Limit], sessions: [BoardAgents.Session], warnings: ActiveWarnings) -> [BoardTileContent] {
        let shown = limitTiles(limits, slots: sessions.isEmpty ? rowUnits / 2 : 1, warnings: warnings)
        let ranked = AgentSessions.tileOrder(sessions, cpu: \.cpu, id: \.id)
        let room = rowUnits - shown.count * 2
        var tiles = shown
        if ranked.count <= room {
            tiles += ranked.map(BoardAgents.sessionTile)
        } else if room > 0 {
            tiles += ranked.prefix(room - 1).map(BoardAgents.sessionTile)
            var more = BoardTileContent(id: "sessions-more", label: "More", glyph: .symbol("ellipsis"), width: .one,
                                        state: .value("+\(ranked.count - (room - 1))"), target: .screen(.agents))
            more.caption = "sessions"
            tiles.append(more)
        }
        return tiles.isEmpty ? [BoardAgents.none] : tiles
    }

    /// The AGENTS row with both limits (M32): two limits fill it, each naming its own tool's sessions beside its label; one limit leaves
    /// its second half to the board's Sessions tile, and with no limit that tile stands alone. With two limits, a third tool's sessions
    /// are on the Agents sheet only, which either tile opens.
    static func limitsRow(limits: [BoardAgents.Limit], sessions: [BoardAgents.Session], warnings: ActiveWarnings) -> [BoardTileContent] {
        var tiles = limitTiles(limits, slots: rowUnits / 2, warnings: warnings)
        for index in tiles.indices {
            guard let limit = tiles[index].limit, tiles[index].figure != nil, limit.runsOut == nil, let resets = limit.resets else { continue }
            tiles[index].caption = limit.shortCaption
            tiles[index].shortCaption = nil
            tiles[index].resetMark = resets
        }
        if tiles.count < rowUnits / 2 {
            if !sessions.isEmpty {
                var tile = BoardAgents.sessionsTile(sessions)
                tile.width = .two
                tiles.append(tile)
            }
            return tiles.isEmpty ? [BoardAgents.none] : tiles
        }
        var marked: Set<AgentTool> = []
        for index in tiles.indices {
            // Two accounts of one tool share its sessions, so only the first names them; a stale limit's age keeps the place.
            guard let limit = tiles[index].limit, limit.age == nil, marked.insert(limit.tool).inserted else { continue }
            let own = sessions.filter { $0.tool == limit.tool }
            guard !own.isEmpty else { continue }
            let working = own.filter(\.working).count
            tiles[index].sessions = .init(count: working > 0 ? working : own.count, working: working > 0)
        }
        return tiles
    }

    /// The first `slots` limits as the popover's tiles, each with its own window's warning.
    private static func limitTiles(_ limits: [BoardAgents.Limit], slots: Int, warnings: ActiveWarnings) -> [BoardTileContent] {
        var boardLimits = limits
        if limits.count > slots {
            boardLimits = limits.enumerated().sorted { a, b in
                let left = (a.element.window == nil ? 1 : 0, a.element.percentLeft, a.offset)
                return left < (b.element.window == nil ? 1 : 0, b.element.percentLeft, b.offset)
            }.map(\.element)
        }
        // The board's unreadable limit opens its reason popover (D150); the popover opens the Agents page for it, as it always did.
        // The popover marks a low limit with its own severity (M14), never the board's `low` as well.
        let limitTiles = BoardAgents.limitTiles(boardLimits, tab: false).map { tile in
            var tile = tile
            tile.low = false
            if tile.target == .reason { tile.target = .screen(.agents) }
            return tile
        }
        var shown = Array(limitTiles.prefix(slots))
        // A tile shows one window (its tool's first), so only that window's warning marks it: a weekly window running low leaves a
        // 5-hour tile with room unmarked; the footer still names it.
        for index in shown.indices where index < boardLimits.count {
            let limit = boardLimits[index]
            guard let shownWindow = limit.window else { continue }
            shown[index].severity = warnings.severity {
                switch $0 {
                case .lowLimit(let tool, let window), .runOut(let tool, let window): tool == limit.tool && window == shownWindow
                default: false
                }
            }
        }
        return shown
    }
}

extension ActiveWarnings {
    /// The worst severity among the warnings whose condition matches; normal when none does.
    func severity(where matches: (ActiveWarning.Condition) -> Bool) -> Severity {
        all.filter { matches($0.condition) }.map(\.severity).max() ?? .normal
    }
}

/// The Top apps while the pointer or the keyboard is on the list (M34): its rows stay in their places as samples change, so a click on
/// Quit never lands on the row that moved there. Figures stay live; a row that left the busiest five keeps its last ones.
enum MenuBarBoardHold {
    static func rows(_ held: [PopoverProcessRow]?, now: [PopoverProcessRow]) -> [PopoverProcessRow] {
        guard let held else { return now }
        let fresh = Dictionary(now.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return held.map { fresh[$0.id] ?? $0 }
    }
}

/// The board popover's grid (menu bar spec, inferred): 470 wide, the strip 10 pt in from each side so the tiles' edges sit at 20 and 450;
/// the header, the Top apps list and the footer share those edges. Every block is a fixed height except the list, which adds whole rows,
/// so the popover's height is known before it shows; the cap is today's (`PopoverFrameSize.cap`).
enum MenuBarBoardSize {
    static let width = BoardLayout.Width.four.points + 2 * BoardLayout.stripPadding + 2 * inset
    /// Around the strip; the header, list and footer add the strip's padding to reach the tiles' edges.
    static let inset = BoardLayout.gap
    static let edge = BoardLayout.stripPadding
    static let header: CGFloat = 32
    static let footer: CGFloat = 32
    static let gap = Theme.Space.s3
    /// The search field in the header (M10).
    static let search: CGFloat = 220
    static let strip = 3 * BoardLayout.tileHeight + 2 * BoardLayout.gap + 2 * BoardLayout.stripPadding
    /// The list: its title line, then rows of `row`, each after a `rowGap`.
    static let listTitle: CGFloat = 20
    static let row: CGFloat = 28
    static let rowGap = Theme.Space.s1
    /// The list's columns: icon 20, the name, CPU 56 and Memory 64 right-aligned.
    static let icon: CGFloat = 20
    static let cpuColumn: CGFloat = 56
    static let memoryColumn: CGFloat = 64
    /// The room a pointed row's Quit takes from the name's column (M34).
    static let quit: CGFloat = 44

    /// Everything but the list's rows.
    static var fixed: CGFloat { 2 * inset + header + strip + listTitle + footer + 3 * gap }

    static func list(rows: Int) -> CGFloat { listTitle + CGFloat(rows) * (row + rowGap) }

    /// The list's whole rows under the cap, at most `MenuBarBoard.appCount` and at most `rows` (nil before a sample: a full list's room).
    static func rows(visible: CGFloat?, rows: Int?) -> Int {
        let room = PopoverFrameSize.cap(visible: visible) - fixed
        let fitting = room >= row + rowGap ? Int((room / (row + rowGap)).rounded(.down)) : 0
        return min(MenuBarBoard.appCount, rows.map { min($0, fitting) } ?? fitting)
    }

    static func height(visible: CGFloat?, rows: Int?) -> CGFloat {
        min(PopoverFrameSize.cap(visible: visible), fixed + CGFloat(self.rows(visible: visible, rows: rows)) * (row + rowGap))
    }

    static func popoverContentSize(visible: CGFloat?, rows: Int?) -> CGSize {
        CGSize(width: width, height: height(visible: visible, rows: rows))
    }
}
