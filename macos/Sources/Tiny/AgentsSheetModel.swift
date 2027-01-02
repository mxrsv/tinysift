import Foundation

/// The two surfaces read the same windows. Only the tab lists the longer ones and the local Claude setup offer.
extension BoardAgents.Limit {
    static func readings(_ tiles: [AgentLimitTile], history: LimitHistory, now: Date, locale: Locale,
                         tab: Bool) -> [Self] {
        tiles.flatMap { tile -> [Self] in
            var empty = Self(tool: tile.tool, window: nil, percentLeft: 0, share: 0,
                             removable: tile.removable, note: tile.note)
            switch tile.content {
            case .offer(_, let hidesHints):
                empty.offerHidesHints = hidesHints
                return tab ? [empty] : []
            case .waiting:
                empty.waiting = true
                return [empty]
            case .unavailable:
                return [empty]
            case .windows(let windows):
                return windows.prefix(tab ? windows.count : 1).map { window in
                    let value = OverviewLimit(tool: tile.tool, window: window, now: now, locale: locale)
                    let projection = LimitWindowID(tool: tile.tool, label: window.label).flatMap { history.runOut($0, at: now) }
                    return Self(tool: tile.tool, window: value.window, percentLeft: value.percentLeft, share: value.share,
                                resets: window.resetsAt.map { OverviewLimit.clock($0, now: now, locale: locale) } ?? "in \(window.resetsIn)",
                                runsOut: projection.map { OverviewLimit.clock($0.runsOutAt, now: now, locale: locale) },
                                age: window.age, removable: tile.removable, note: tile.note)
                }
            }
        }
    }

    var explanation: String {
        guard let window else {
            if missingReading { return "TinySift hasn’t found a current limit reading from \(tool.displayName)." }
            return waiting ? "Waiting for \(tool.displayName)’s next reply." : BoardReason.unreadableLimit(tool)
        }
        var parts = ["\(percentLeft)% of \(window.lowercased()) limit left"]
        if let runsOut { parts.append("out ~\(runsOut)") }
        if let resets { parts.append("resets \(resets)") }
        parts.append(age.map { "read \($0)" } ?? "read less than 2 min ago")
        // Lower case after the dot, as the tile's caption (D136); each part breaks only at a dot, never inside `read 14m ago`.
        return parts.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: " · ")
    }
}

struct AgentsSheetModel {
    /// The Sessions tile, then one tile per limit window: the model's checks read the count where the board's strip shows it.
    let tiles: [BoardTileContent]
    let sessions: AgentsSessionsModel
    let empty: String?
    let off: Bool
    /// The header's caption under `Agents`: `8 sessions · 0 working · 8 idle`, the Sessions tile's words; empty while there is nothing to count.
    let caption: String
    /// What ended sessions left running, first on the sheet; nil when nothing was.
    let left: LeftBehindModel?

    /// What the sheet's LIMITS strip draws: the limit windows, not the Sessions tile, whose count the header already says.
    var limitTiles: [BoardTileContent] { tiles.filter { $0.id != Self.totalID } }
    static let totalID = "agents-total"

    init(_ inputs: AgentsBoardInputs) {
        let board = AgentsBoardModel(inputs)
        sessions = board.sessions
        off = inputs.tools.isEmpty
        if off || board.locked {
            tiles = []
            empty = off ? LookAgentsStatus.off : LookAgentsStatus.waiting
            caption = ""
            left = nil
            return
        }
        let counts = AgentsSheetCounts(board)
        empty = board.waiting ? LookAgentsStatus.waiting : counts.live == 0 ? AgentsPresentation.noSessions(on: inputs.tools) : nil
        left = board.waiting || inputs.left.rows.isEmpty ? nil : inputs.left
        caption = board.waiting ? "" : ["\(counts.live) \(counts.live == 1 ? "session" : "sessions") · \(counts.working) working · \(counts.idle) idle", left?.caption]
            .compactMap { $0 }.joined(separator: " · ")
        var total = BoardTileContent(id: Self.totalID, label: "Sessions", glyph: .symbol("terminal"), width: .two,
                                     state: board.waiting ? .warming : .value(String(counts.live)))
        total.caption = "\(counts.working) working · \(counts.idle) idle"
        var readings = BoardAgents.Limit.readings(inputs.limits, history: inputs.history, now: inputs.now, locale: inputs.locale, tab: true)
        // The shared reader omits missing and expired readings. A running tool with a source still gets a reason (D150).
        let live = Set((inputs.sessions ?? []).map(\.tool))
        for tool in [AgentTool.claudeCode, .codex] where live.contains(tool) && !readings.contains(where: { $0.tool == tool }) {
            readings.append(BoardAgents.Limit(tool: tool, window: nil, percentLeft: 0, share: 0, missingReading: true))
        }
        // A tool keeps its place whether it reads or not: Claude Code's tiles, then Codex's, each in the reader's order.
        readings = readings.enumerated().sorted { ($0.element.tool == .claudeCode ? 0 : 1, $0.offset) < ($1.element.tool == .claudeCode ? 0 : 1, $1.offset) }.map(\.element)
        tiles = [total] + BoardAgents.limitTiles(readings, tab: true)
    }

    static func columns(width: CGFloat) -> Int {
        let room = width - 2 * BoardLayout.stripPadding + BoardLayout.gap
        return max(1, Int(room / (BoardLayout.Width.two.points + BoardLayout.gap)))
    }

    /// Each session's name in its repo's list (owner, 2026-12-18). `AgentSessions.make` numbers a folder's sessions by age; the list
    /// numbers them again in the order it shows them, so the lines read down `tinysift`, `tinysift (2)`, `tinysift (3)`.
    static func labels(_ sessions: [AgentSession]) -> [String: String] {
        var seen: [String: Int] = [:]
        return Dictionary(uniqueKeysWithValues: sessions.map { session in
            let name = session.folder ?? AgentSessions.unknownFolder
            let count = seen[name, default: 0] + 1
            seen[name] = count
            return (session.id, count == 1 ? name : "\(name) (\(count))")
        })
    }

    /// Match End's live eligibility before promising any memory back. AppState checks again at the click.
    static func endable(_ sessions: [AgentSession]) -> [AgentSession] {
        AgentsEnd.eligible(sessions).filter { !AgentWork.isBusy($0) }
    }

    var endable: [AgentSession] { Self.endable(sessions.idleSessions) }

    var back: String? {
        let memory = AgentsMemory(endable)
        guard !endable.isEmpty, !memory.unread else { return nil }
        return (memory.partial ? "at least " : "about ") + memory.sheetSize + " back"
    }

    static func cores(_ sessions: [AgentSession]) -> String {
        let values = sessions.compactMap(\.usage.cpuPercent)
        guard !values.isEmpty else { return PopoverReadings.unavailable }
        let partial = values.count < sessions.count || sessions.contains { $0.usage.cpuIsPartial }
        let figure = ResourceFormat.decimal(values.reduce(0, +) / 100, digits: 1)
        return CleanSizeMark.floor(partial).write(figure) + " cores"
    }
}

extension AppState {
    /// A menu can outlive a sample. Resolve only the identities the menu showed, through the existing confirmations.
    func endOnAgentsSheet(_ ids: [String], scope: AgentsEndScope) {
        guard agentSampleReady else {
            actions.post(ActionNotice(tone: .info, text: LookAgentsStatus.waiting))
            return
        }
        endIdleSessions(ids, scope: scope)
    }

    func actOnAgentsSheet(_ action: PopoverAction, session: AgentSession) {
        guard agentSampleReady else {
            actions.post(ActionNotice(tone: .info, text: LookAgentsStatus.waiting))
            return
        }
        performAgents(action, on: session.root)
    }

    func changeBoardLimits(_ action: AgentLimitTile.Action) {
        Task {
            await claudeLimits(action)
            if action != .notNow, let error = claudeLimitsError {
                actions.post(ActionNotice(tone: .failure, text: error))
            }
        }
    }
}

extension AgentsMemory {
    var sheetSize: String {
        // No thousands separator: `1.010 MB` reads as one megabyte in a dot-grouping locale.
        Self.sheetSize(bytes)
    }

    static func sheetSize(_ bytes: UInt64, locale: Locale = .autoupdatingCurrent) -> String {
        bytes < 1 << 30
            ? (Double(bytes) / 1_048_576).formatted(.number.precision(.fractionLength(0)).grouping(.never).locale(locale)) + " " + ResourceFormat.mb
            : AgentsFormat.memory(bytes)
    }

    var sheetText: String { unread ? PopoverReadings.unavailable : mark.write(sheetSize) }
}

extension AgentsSheetModel {
    /// A repo row as VoiceOver says it: `tinysift, 1 above one core, 1 working, 1 idle, CPU 1,1 cores, RAM 1,1 GB`.
    static func spoken(_ row: AgentsSessionRow) -> String {
        let cpu = row.dimmed ? row.cpuIdleText : "CPU \(cores(row.workingSessions))"
        return [row.name, row.pillText, row.sheetWords, cpu, "RAM \(row.memory.sheetText)"]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

extension AgentsSessionRow {
    /// The tab's STATUS: every working session, the ones the pill counts too, so the column adds up to the Sessions tile
    /// (`1 working, 1 idle` beside `1 above one core`, as the render shows).
    var sheetWords: String {
        let busy = working + aboveOneCore
        return [busy > 0 ? "\(busy) working" : nil, idle > 0 ? "\(idle) idle" : nil].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Live sessions as the Sessions tile counts them, from the rows the panel lists so the two cannot disagree (BM7). Working
/// sessions include those above one core: the pill counts them again in the row, the tile does not.
struct AgentsSheetCounts: Equatable {
    let working: Int
    let idle: Int

    init(_ board: AgentsBoardModel) {
        working = board.sessions.repos.reduce(0) { $0 + $1.working + $1.aboveOneCore }
        idle = board.sessions.repos.reduce(0) { $0 + $1.idle }
    }

    var live: Int { working + idle }
}

/// The tab's words that the sidebar's Agents page used to hold.
enum AgentsSheetCopy {
    static let title = "Agents"
    static let limits = "Limits"
    static let turnOff = "Turn off Claude limits"
    static let settings = "Agents Settings…"

    /// The one question TinySift asks before it touches Claude Code's settings.
    static func offer(hidesHints: Bool) -> String {
        hidesHints
            ? "Show your 5-hour and weekly limits. TinySift adds a small status line to Claude Code and saves four numbers, never your chats. Claude Code then hides its footer hints, such as esc to interrupt, while a status line is set."
            : "Show your 5-hour and weekly limits. TinySift adds a small step to Claude Code's status line, keeps yours working, and saves four numbers, never your chats."
    }
}
