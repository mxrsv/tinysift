import Foundation
import TinyEngine

/// What the detail panel is open on, on the Agents page: the warning card's session, or one repo's sessions (PO3, PO4).
enum AgentsPopover: Equatable {
    case session(String)
    case repo(String)
}

/// The order the Sessions panel held when the page opened: rows stay where they were until the page closes, so a change of state only
/// changes a row's words (SP45, SP46).
struct AgentsHeldOrder: Equatable, Sendable {
    var repos: [String] = []

    /// `items` in `order`, those the order does not know after them in their own order, those gone dropped.
    static func apply<Item>(_ items: [Item], order: [String]?, id: (Item) -> String) -> [Item] {
        guard let order else { return items }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return items.enumerated().sorted { a, b in
            switch (rank[id(a.element)], rank[id(b.element)]) {
            case let (x?, y?): x < y
            case (_?, nil): true
            case (nil, _?): false
            case (nil, nil): a.offset < b.offset
            }
        }.map(\.element)
    }

    /// This order with the repos it does not know yet added at the end, so a repo that appears during the visit takes its place once.
    func extended(with ids: [String]) -> AgentsHeldOrder {
        let known = Set(repos)
        return AgentsHeldOrder(repos: repos + ids.filter { !known.contains($0) })
    }
}

/// What the Agents page reads (AG1–AG7): the committed stores as plain values, so a scene and a check feed the same derivation the
/// window does.
struct AgentsBoardInputs {
    /// `nil` when the sample is not current: sessions are then neither counted nor guessed, and nothing is said to have ended.
    var sessions: [AgentSession]?
    var ended: [EndedSession] = []
    var limits: [AgentLimitTile] = []
    var history = LimitHistory()
    var streaks: [OverCoreStreak] = []
    /// Which session the warning card is for, held a minute after its streak breaks (SP51, SP52).
    var card = AgentWarningCardHold()
    var idle = AgentIdleTracker()
    var ports: [ProcessIdentity: [UInt16]] = [:]
    /// The tools that are on (AT1): the empty line names these only.
    var tools = AgentTool.all
    var heldOrder: AgentsHeldOrder?
    /// The session whose panel is open, as last seen live: its card stays where it is while the panel is open, idle or ended,
    /// so the panel can say so (PO1).
    var pinned: AgentSession?
    /// When true, omits session and limit content.
    var locked = false
    var now = Date()
    var locale = Locale.autoupdatingCurrent
}

/// The one warning card (AG4): a session that stayed above one core for 5 minutes or more. Its status, CPU now, the first rows of its
/// process tree and its ports; no Ran, no Cost.
struct AgentsWarningCardModel: Identifiable {
    /// A card is a session above one core; one whose panel is open keeps its place after it goes idle or ends.
    enum Phase: Equatable { case working, idle, ended }

    struct TreeRow: Equatable {
        let name: String
        let cpu: String
        let depth: Int
    }

    let session: AgentSession
    /// `112`: the number the card draws before its `%`.
    let cpu: String
    /// `atLeast` when a process of the session could not be read: the card draws a `+` after the `%`.
    let cpuMark: CleanSizeMark
    let phase: Phase
    /// `Above one core for 6 min` in the warning pill, `Was above one core for 6 min` while the card is held after its streak broke;
    /// `Idle now` and `Ended` for a card kept by its panel.
    let status: String
    /// The card is in its minute's hold (SP51): the session is under one core now, so the card says what was, and its CPU figure
    /// is not a warning any more.
    let cooled: Bool
    let tree: [TreeRow]
    let moreProcesses: Int
    let ports: [UInt16]

    static let treeRows = 3

    var id: String { session.id }
    /// The warning pill is for a session still held over the line; a kept card says what became of it in plain words.
    var warns: Bool { phase == .working }
    /// The warning mark and tone, on the status and the CPU figure, only while the session is over the line now: a held card says
    /// what was in plain words.
    var cpuWarns: Bool { warns && !cooled }

    init(_ session: AgentSession, streak: TimeInterval, ports: [UInt16], phase: Phase = .working, cooled: Bool = false) {
        self.session = session
        self.phase = phase
        self.cooled = cooled && phase == .working
        cpu = session.usage.cpuPercent.map(ProcessPopoverModel.cpuFigure) ?? PopoverReadings.unavailable
        cpuMark = session.usage.cpuPercent == nil ? .exact : .floor(session.usage.cpuIsPartial)
        switch phase {
        case .working: status = "\(cooled ? "Was above" : "Above") one core for \(AgentsFormat.span(streak))"
        case .idle: status = "Idle now"
        case .ended: status = "Ended"
        }
        let rows = SessionPopoverModel.processTree(session)
        tree = rows.prefix(Self.treeRows).map { process, depth in
            TreeRow(name: process.name, cpu: AgentsFormat.cpu(process).map { "\(ProcessPopoverModel.cpuFigure($0))%" } ?? PopoverReadings.unavailable,
                    depth: depth)
        }
        moreProcesses = max(0, rows.count - Self.treeRows)
        self.ports = ports
    }

    var spoken: String { "\(session.label), \(status), \([cpuMark.spokenLead, cpu].filter { !$0.isEmpty }.joined(separator: " ")) percent of one core" }
}

/// One repo of the Sessions panel (AG5): its working, above-one-core and idle sessions as one row.
struct AgentsSessionRow: Identifiable {
    /// The folder's whole path, so two repos with one folder name stay two rows; sessions with no readable folder share one row.
    let id: String
    let name: String
    let tools: [AgentTool]
    /// Working sessions first, the busiest first, then the idle ones.
    let sessions: [AgentSession]
    let working: Int
    /// Working sessions that stayed above one core for 5 minutes or more: the row says so in its warning pill.
    let aboveOneCore: Int
    let idle: Int
    /// CPU now of the working sessions (`61%`) when any is working, otherwise the longest idle time (`1h 10m`, `5 min`); `—` until known.
    let last: String
    /// A floor when a process or the window's start left the figure a lower bound: `last` then reads `61%+` or `5 min+` where written.
    var lastMark = CleanSizeMark.exact
    /// Each idle session's idle time in seconds where the window has watched it, and which of them are only a lower bound.
    var idleSeconds: [String: TimeInterval] = [:]
    var lowerBound: Set<String> = []

    /// A repo with only idle sessions steps back (SP47).
    var dimmed: Bool { working + aboveOneCore == 0 }
    /// `last` written with its mark, for a surface that draws one string.
    var lastText: String { lastMark.write(last) }
    /// `last` as VoiceOver says it: `at least 61%`.
    var lastSpoken: String { [lastMark.spokenLead, last].filter { !$0.isEmpty }.joined(separator: " ") }
    var workingSessions: [AgentSession] { Array(sessions.prefix(working + aboveOneCore)) }
    var idleSessions: [AgentSession] { Array(sessions.dropFirst(working + aboveOneCore)) }
    /// `1 above one core` for the pill; `nil` when none is.
    var pillText: String? { aboveOneCore > 0 ? "\(aboveOneCore) above one core" : nil }
    /// `1 working, 4 idle`, without the sessions the pill already counts.
    var words: String { [working > 0 ? "\(working) working" : nil, idle > 0 ? "\(idle) idle" : nil].compactMap { $0 }.joined(separator: ", ") }
    /// The `CPU · idle` column: the working sessions' CPU, or `idle 1h 10m` for a repo whose sessions are all idle; `—` until known.
    var cpuIdleText: String { dimmed && last != PopoverReadings.unavailable ? "idle \(lastText)" : lastText }
    /// One line per session, in the row's order (working first, the busiest first, then idle), as the expanded row and the panel list them.
    var lines: [AgentsSessionLine] {
        let busy = Set(workingSessions.map(\.id))
        return sessions.map { session in
            AgentsSessionLine(session, working: busy.contains(session.id), idleSeconds: idleSeconds[session.id], lowerBound: lowerBound.contains(session.id))
        }
    }
    /// Every session's memory, added once: the RAM column.
    var memory: AgentsMemory { AgentsMemory(sessions) }
    /// The idle sessions' memory: what ending them frees, the panel's `Frees if idle end`.
    var idleMemory: AgentsMemory { AgentsMemory(idleSessions) }
    var spoken: String {
        let parts = [pillText, words.isEmpty ? nil : words].compactMap { $0 }.joined(separator: ", ")
        return "\(name), \(parts), \(dimmed ? "idle \(lastSpoken)" : "\(lastSpoken) CPU")"
    }
}

/// Memory of some sessions, added once with the same partial rules as a session's own figure: the RAM column, `about X GB back` and the
/// panel's `Frees if idle end` all read this, so a total is always the sum of the lines it covers.
struct AgentsMemory: Equatable {
    /// The bytes that could be read.
    let bytes: UInt64
    /// No session's memory could be read: the figure is unavailable, never zero.
    let unread: Bool
    /// Some session or process could not be read: the figure is a floor.
    let partial: Bool

    init(_ sessions: [AgentSession]) {
        let read = sessions.compactMap(\.usage.memoryBytes)
        bytes = read.reduce(0, +)
        unread = !sessions.isEmpty && read.isEmpty
        partial = read.count < sessions.count || sessions.contains { $0.usage.memoryIsPartial }
    }

    var mark: CleanSizeMark { unread ? .exact : .floor(partial) }
    /// `710 MB`, `0.6 GB+`, `—`; zero sessions read as `0 MB`.
    var text: String { unread ? PopoverReadings.unavailable : mark.write(AgentsFormat.memory(bytes)) }
}

/// One session of a repo, as its expanded row and the repo's panel list it: the tool, the label, working or idle with its CPU or idle time,
/// and its memory. `canEnd` is the panel's `End…`: only an idle session whose root core does not refuse.
struct AgentsSessionLine: Identifiable, Equatable {
    let id: String
    let tool: AgentTool
    let label: String
    let working: Bool
    /// `12%` for a working session, `idle 2h 05m` for an idle one; `—` until known.
    let figure: String
    let memory: AgentsMemory
    let canEnd: Bool

    init(_ session: AgentSession, working: Bool, idleSeconds: TimeInterval?, lowerBound: Bool) {
        id = session.id
        tool = session.tool
        label = session.label
        self.working = working
        if working {
            figure = session.usage.cpuPercent.map { CleanSizeMark.floor(session.usage.cpuIsPartial).write("\(ProcessPopoverModel.cpuFigure($0))%") }
                ?? PopoverReadings.unavailable
        } else if let seconds = idleSeconds, !(lowerBound && seconds < 60) {
            figure = "idle " + (lowerBound ? CleanSizeMark.atLeast : .exact).write(AgentsFormat.span(seconds))
        } else {
            figure = PopoverReadings.unavailable
        }
        memory = AgentsMemory([session])
        canEnd = !working && !AgentsEnd.eligible([session]).isEmpty
    }

    var state: String { working ? "working" : "idle" }
    /// The panel's `End…` while it cannot act.
    static let endDisabledHelp = "Only idle sessions can end"
}

/// A session of this run that has ended, as the dimmed row that follows the repos (AG5).
struct AgentsEndedRow: Identifiable, Equatable {
    let id: String
    let name: String
    let tool: AgentTool
    /// `7 min ago`, `just now`.
    let when: String
}

/// One row of the Sessions panel: a repo, or an ended session after them.
enum AgentsSessionCell: Identifiable {
    case repo(AgentsSessionRow)
    case ended(AgentsEndedRow)

    var id: String {
        switch self {
        case .repo(let row): "repo-\(row.id)"
        case .ended(let row): "ended-\(row.id)"
        }
    }
}

/// The Sessions panel (AG5): `about X GB back`, `End idle sessions…`, one row per repo in the held order, then the ended sessions.
struct AgentsSessionsModel {
    let repos: [AgentsSessionRow]
    let ended: [AgentsEndedRow]
    /// Ended sessions past `endedShown` that the panel does not list.
    let moreEnded: Int
    /// `about 8.1 GB back`, `at least 8.1 GB back` when some memory could not be read; `nil` when none could.
    let back: String?
    /// Every idle session, for `End idle sessions…`.
    let idleSessions: [AgentSession]
    /// The idle sessions' memory that `back` writes: the sum of the idle lines' own figures.
    let idleMemory: AgentsMemory

    static let endedShown = 6

    var cells: [AgentsSessionCell] { repos.map(AgentsSessionCell.repo) + ended.map(AgentsSessionCell.ended) }
    var canEnd: Bool { !AgentsEnd.eligible(idleSessions).isEmpty }

    /// `working` says which of `live` are working; `hot` which of those stayed above one core for 5 minutes or more.
    init(live: [AgentSession], working isWorking: (AgentSession) -> Bool, hot: Set<String>, ended entries: [EndedSession],
         tracker: AgentIdleTracker, order: [String]?, now: Date, card cardSession: String? = nil) {
        // The warning card already says its session is above one core, so its row's pill does not count it again.
        let hot = cardSession.map { hot.subtracting([$0]) } ?? hot
        idleSessions = live.filter { !isWorking($0) }
        var groups: [String: [AgentSession]] = [:]
        for session in live { groups[session.directory ?? AgentSessions.unknownFolder, default: []].append(session) }
        let built = groups.map { key, sessions -> (row: AgentsSessionRow, recent: TimeInterval?) in
            let busy = sessions.filter(isWorking).sorted { ($0.usage.cpuPercent ?? 0) > ($1.usage.cpuPercent ?? 0) }
            let quiet = sessions.filter { !isWorking($0) }
            let spans = quiet.compactMap { tracker.span($0.id) }
            let longest = spans.max { $0.length(at: now) < $1.length(at: now) }
            let hotCount = busy.filter { hot.contains($0.id) }.count
            let cpu = busy.compactMap(\.usage.cpuPercent).reduce(0, +)
            // A total some processes or sessions could not add to says so, as a session's own figure does; none read at all is unavailable.
            let partial = busy.contains { $0.usage.cpuIsPartial || $0.usage.cpuPercent == nil }
            let unread = busy.allSatisfy { $0.usage.cpuPercent == nil }
            let figure = unread ? "—" : "\(ProcessPopoverModel.cpuFigure(cpu))%"
            let idleReading = AgentIdleTracker.reading(longest, at: now)
            let last = busy.isEmpty ? idleReading?.figure ?? "—" : figure
            let lastMark: CleanSizeMark = busy.isEmpty ? idleReading?.mark ?? .exact : unread ? .exact : .floor(partial)
            var row = AgentsSessionRow(
                id: key, name: sessions.compactMap(\.folder).first ?? AgentSessions.unknownFolder,
                tools: AgentTool.allCases.filter { tool in sessions.contains { $0.tool == tool } }, sessions: busy.filter { hot.contains($0.id) } + busy.filter { !hot.contains($0.id) } + quiet,
                working: busy.count - hotCount, aboveOneCore: hotCount, idle: quiet.count, last: last, lastMark: lastMark)
            for session in quiet {
                guard let span = tracker.span(session.id) else { continue }
                row.idleSeconds[session.id] = span.length(at: now)
                if !span.exact { row.lowerBound.insert(session.id) }
            }
            return (row, busy.isEmpty ? spans.map { $0.length(at: now) }.min() : 0)
        }
        // Repos with a working session first, then the most sessions, then the most recent activity; a repo whose idle time is unknown
        // comes after those known, never ahead on a guess.
        let ordered = built.sorted { a, b in
            if a.row.dimmed != b.row.dimmed { return !a.row.dimmed }
            let (x, y) = (a.row.sessions.count, b.row.sessions.count)
            if x != y { return x > y }
            if a.recent != b.recent { return (a.recent ?? .infinity) < (b.recent ?? .infinity) }
            return (a.row.name, a.row.id) < (b.row.name, b.row.id)
        }.map(\.row)
        repos = AgentsHeldOrder.apply(ordered, order: order, id: \.id)
        self.ended = entries.prefix(Self.endedShown).map { entry in
            let since = now.timeIntervalSince(entry.endedAt)
            return AgentsEndedRow(id: entry.id, name: entry.label, tool: entry.tool,
                                  when: since < 60 ? "just now" : "\(AgentsFormat.span(since)) ago")
        }
        moreEnded = max(0, entries.count - Self.endedShown)
        let idleMemory = AgentsMemory(idleSessions)
        self.idleMemory = idleMemory
        back = idleSessions.isEmpty || idleMemory.unread ? nil
            : (idleMemory.partial ? "at least " : "about ") + AgentsFormat.memory(idleMemory.bytes) + " back"
    }

    /// Why `End Idle Sessions…` cannot act, for its tooltip; `nil` while it can.
    var endHelp: String? {
        if idleSessions.isEmpty { return Self.noIdle }
        return canEnd ? nil : "None of the idle sessions can be ended"
    }

    static let noIdle = "No idle sessions"
}

/// The Agents page (AG1–AG7, mock `agents-d.html`), derived once from `AgentsBoardInputs`: a verdict, one card per limit, at most one
/// warning card and the Sessions panel. A state changes what the tiles hold, never which tiles there are (BL6); the warning card is the
/// one exception (SP45).
struct AgentsBoardModel {
    /// Sessions are waiting on a current sample: nothing is counted, and no "no sessions" is claimed.
    let waiting: Bool
    let locked: Bool
    let verdict: VerdictContent
    let limits: [AgentsLimitSource]
    /// The session above one core the longest, or `nil` when none has been for 5 minutes or the card's minute is over.
    let card: AgentsWarningCardModel?
    let sessions: AgentsSessionsModel
    let liveCount: Int

    init(_ inputs: AgentsBoardInputs) {
        locked = inputs.locked
        waiting = inputs.sessions == nil
        let live = inputs.locked ? [] : inputs.sessions ?? []
        let limits = inputs.locked ? [] : AgentsLimitSource.sources(inputs.limits, history: inputs.history, now: inputs.now, locale: inputs.locale)
        self.limits = limits
        let isWorking = inputs.idle.isWorking
        let working = live.filter(isWorking)
        let streaks = Dictionary(inputs.streaks.compactMap { streak -> (String, TimeInterval)? in
            if case .session(let id, _) = streak.subject { (id, streak.seconds) } else { nil }
        }, uniquingKeysWith: max)
        let hot = Set(working.map(\.id).filter { (streaks[$0] ?? 0) >= AgentWarningCardHold.streakNeeded })
        func card(_ session: AgentSession, _ phase: AgentsWarningCardModel.Phase, cooled: Bool = false) -> AgentsWarningCardModel {
            let streak = streaks[session.id] ?? (inputs.card.held?.sessionID == session.id ? inputs.card.held?.seconds : nil) ?? 0
            return AgentsWarningCardModel(session, streak: streak, ports: Self.ports(session, inputs.ports), phase: phase, cooled: cooled)
        }
        var shown: AgentsWarningCardModel?
        if !inputs.locked, !waiting, let pinned = inputs.pinned, inputs.tools.contains(pinned.tool) {
            // An open session panel keeps its card, idle or ended, so the panel can say so.
            if let now = live.first(where: { $0.id == pinned.id }) {
                shown = card(now, isWorking(now) ? .working : .idle)
            } else {
                shown = card(pinned, .ended)
            }
        } else if !inputs.locked, !waiting, let held = inputs.card.held, let session = live.first(where: { $0.id == held.sessionID }),
                  inputs.tools.contains(session.tool) {
            // No streak now: the card is only held (SP51), so it speaks of what was.
            shown = card(session, .working, cooled: streaks[session.id] == nil)
        }
        let ended = waiting ? [] : inputs.ended
        sessions = AgentsSessionsModel(live: live, working: isWorking, hot: hot, ended: ended, tracker: inputs.idle, order: inputs.heldOrder?.repos,
                                       now: inputs.now, card: shown?.phase == .working ? shown?.id : nil)
        self.card = shown
        liveCount = live.count
        verdict = Self.verdict(waiting: waiting, live: live.count, working: working.count, idle: live.count - working.count,
                               ended: ended.count, tools: inputs.tools,
                               sentence: AgentsRunwaySentence.make(limits, now: inputs.now, locale: inputs.locale))
    }

    /// The limit a session spends: its tool's window with the least left (PO3).
    func limit(for tool: AgentTool) -> PopoverLimit? {
        let cards = limits.compactMap(\.card).filter { $0.tool == tool }
        return cards.min { $0.percentLeft < $1.percentLeft }.map { PopoverLimit(name: "\(tool.displayName) \($0.label)", percentLeft: $0.percentLeft) }
    }

    /// Every port any process of the session listens on, once.
    private static func ports(_ session: AgentSession, _ byProcess: [ProcessIdentity: [UInt16]]) -> [UInt16] {
        Array(Set(session.members.flatMap { byProcess[$0.identity] ?? [] })).sorted()
    }

    private static func verdict(waiting: Bool, live: Int, working: Int, idle: Int, ended: Int, tools: Set<AgentTool>, sentence: VerdictLine?) -> VerdictContent {
        let unit = live == 1 ? "live session" : "live sessions"
        if waiting {
            return VerdictContent(total: PopoverReadings.unavailable, unit: unit, second: VerdictLine([.plain("Waiting for the next sample")]))
        }
        if live == 0 {
            return VerdictContent(total: "0", unit: unit, second: VerdictLine([.plain(AgentsPresentation.noSessions(on: tools))]), sentence: sentence)
        }
        return VerdictContent(total: String(live), unit: unit,
                              second: VerdictLine([.strong("\(working) working"), .plain(" · \(idle) idle · \(ended) ended")]), sentence: sentence)
    }

    /// The panel a request opens (SR4): the warning card's session opens its panel, any other session its repo's row; a repo named
    /// by its id opens that row. `nil` for what the page does not show, an ended session included.
    func landing(for item: StatsOpenRequest.Item) -> AgentsPopover? {
        switch item {
        case .session(let id, _):
            if card?.id == id, card?.phase == .working { return .session(id) }
            return sessions.repos.first { row in row.sessions.contains { $0.id == id } }.map { .repo($0.id) }
        case .group(let id, _):
            return sessions.repos.contains { $0.id == id } ? .repo(id) : nil
        }
    }

    /// What a landing does on this board: it waits while the board waits on a current sample (the request must outlive that), opens a
    /// panel, or is dropped because the page does not show what it names.
    func step(for opening: AgentsOpening, sessions live: [AgentSession]) -> AgentsLandingStep {
        switch opening {
        case .limits: return .drop
        case .session(let id):
            if waiting { return .wait }
            guard let session = live.first(where: { $0.id == id }) else { return .drop }
            return landing(for: .session(id, directory: session.directory)).map(AgentsLandingStep.open) ?? .drop
        case .repo(let id):
            if waiting { return .wait }
            return sessions.repos.contains { $0.id == id } ? .open(.repo(id)) : .drop
        }
    }

    func step(for item: StatsOpenRequest.Item) -> AgentsLandingStep {
        if waiting { return .wait }
        return landing(for: item).map(AgentsLandingStep.open) ?? .drop
    }

    /// The order the Sessions panel holds while the page is open.
    var order: AgentsHeldOrder { AgentsHeldOrder(repos: sessions.repos.map(\.id)) }
}

/// What a landing (the menu bar popover's, search's, Overview's) does once the board has looked at it.
enum AgentsLandingStep: Equatable {
    case wait
    case drop
    case open(AgentsPopover)
}

/// The open panel's model across a board that is waiting (a covered or minimized window, a failed list read): the last one is kept, and
/// nothing closes, because a waiting board knows nothing about the session or repo.
@MainActor final class AgentsPanelKeep {
    private var last: AgentsDetailPanelModel?

    func shown(fresh: AgentsDetailPanelModel?, waiting: Bool) -> AgentsDetailPanelModel? {
        if waiting { return last }
        last = fresh
        return fresh
    }

    /// Another panel was opened or this one closed: the kept model is not its successor's.
    func reset() { last = nil }

    /// A panel that is open and has nothing to show closes, unless the board is only waiting.
    static func closes(open: AgentsPopover?, shown: AgentsDetailPanelModel?, waiting: Bool) -> Bool {
        open != nil && shown == nil && !waiting
    }
}
