import Foundation
import TinyEngine

/// The Agents page in look v2 (task 12; LV-P1, LV-B4, LV-C4;
/// owner items 16, 17, 20, 36): the summary's counts are the Sessions rows' own, the
/// toolbar's status names the worst state in the app's own words, and the page `⋯` offers `Turn off` only where a tap is TinySift's.
@MainActor enum LookAgentsTests {
    static func run() throws {
        try theCountsAreTheRowsOwn()
        try theStatusNamesTheWorstState()
        try theMenuOffersTurnOffOnlyForATapOfOurs()
        try aFailedChangeIsNotedOnTheFirstCard()
        print("PASS: 4 look v2 Agents checks (summary counts from the rows, status by state, page menu, a failed change noted on the tool's first card)")
    }

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let mebibyte: UInt64 = 1 << 20

    private static func row(_ pid: UInt32, cpu: Float) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: "claude", user: "me", isCurrentUser: true, parentPid: 0, startTime: UInt64(pid), cpuPercent: cpu, cpuMeasured: true,
                       memoryBytes: 100 * mebibyte, executablePath: "/bin/claude", cpuTimeNs: nil, refusal: nil)
    }

    /// One session per (pid, folder, cpu), the folder under `/dev`.
    private static func sessions(_ specs: [(UInt32, String, Float)]) -> [AgentSession] {
        AgentSessions.make(specs.map { row($0.0, cpu: $0.2) }, workingDirectories: Dictionary(uniqueKeysWithValues: specs.map { ($0.0, "/dev/\($0.1)") }))
    }

    private static func board(_ sessions: [AgentSession]?, _ configure: (inout AgentsBoardInputs) -> Void = { _ in }) -> AgentsBoardModel {
        var inputs = AgentsBoardInputs(sessions: sessions, now: now, locale: Locale(identifier: "en_GB"))
        configure(&inputs)
        return AgentsBoardModel(inputs)
    }

    private static func ended(_ index: Int) -> EndedSession {
        EndedSession(id: "ended-\(index)", label: "gone-\(index)", tool: .claudeCode, folder: "gone-\(index)", startedAt: now.addingTimeInterval(-3_600),
                     endedAt: now.addingTimeInterval(-Double(index + 1) * 60), lastCostSeconds: 30)
    }

    /// `Turn off Claude limits` that failed leaves its message on the tile; a tool with figures draws cards, so the first card carries it
    /// and the others do not, and a card without one reads as before.
    private static func aFailedChangeIsNotedOnTheFirstCard() throws {
        var claude = AgentLimitTile(tool: .claudeCode, windows: [AgentLimitWindow(label: "5-hour", percentLeft: 62, resetsIn: "28m"),
                                                                   AgentLimitWindow(label: "Weekly", percentLeft: 40, resetsIn: "3d")])
        claude.note = "Could not change Claude Code's settings."
        let cards = AgentsLimitSource.sources([claude], history: LimitHistory(), now: now, locale: Locale(identifier: "en_GB")).compactMap(\.card)
        try check(cards.count == 2 && cards[0].note == claude.note && cards[1].note == nil, "the note sits on the first card only")
        try check(cards[0].spoken.hasSuffix(claude.note ?? "?"), "and VoiceOver reads it with the card")
        claude.note = nil
        let plain = AgentsLimitSource.sources([claude], history: LimitHistory(), now: now, locale: Locale(identifier: "en_GB")).compactMap(\.card)
        try check(plain.allSatisfy { $0.note == nil }, "no note: no change")
    }

    private static func tile(left: Double, removable: Bool = false) -> [AgentLimitTile] {
        var window = AgentLimitWindow(label: "5-hour", percentLeft: left, resetsIn: "28m")
        window.resetsAt = now.addingTimeInterval(28 * 60)
        var tile = AgentLimitTile(tool: .claudeCode, windows: [window])
        tile.removable = removable
        return [tile]
    }

    private static func streak(_ session: AgentSession, minutes: Double) -> OverCoreStreak {
        OverCoreStreak(subject: .session(session.id, session.tool), name: session.label, seconds: minutes * 60)
    }

    private static func theCountsAreTheRowsOwn() throws {
        // Two working (one of them above one core for 6 minutes, so the card has it and its row's pill does not), three idle in two repos,
        // and eight ended: the panel lists six of them and counts two more.
        let all = sessions([(10, "a", 120), (20, "b", 30), (30, "c", 1), (40, "c", 0), (50, "d", 0)])
        let long = streak(all[0], minutes: 6)
        var hold = AgentWarningCardHold()
        hold.observe([long], at: now)
        let page = board(all) { $0.ended = (0..<8).map(ended); $0.streaks = [long]; $0.card = hold }
        let counts = LookAgentsCounts(page)
        try check(counts == LookAgentsCounts(working: 2, idle: 3, ended: 8), "working \(counts.working), idle \(counts.idle), ended \(counts.ended)")
        try check(counts.live == page.liveCount, "the bar's live sessions are the page's live count")
        try check(page.sessions.moreEnded == 2 && counts.ended == page.sessions.ended.count + page.sessions.moreEnded,
                  "ended counts the rows and the `+N more ended` line")
        try check(counts.spoken == "2 working, 3 idle, 8 ended", "the spoken value reads the three parts")
        let waiting = board(nil)
        try check(LookAgentsCounts(waiting) == LookAgentsCounts(working: 0, idle: 0, ended: 0) && waiting.verdict.total == PopoverReadings.unavailable,
                  "a waiting board counts nothing and its figure is the dash")
    }

    private static func theStatusNamesTheWorstState() throws {
        let busy = sessions([(10, "a", 120), (20, "b", 0)])
        try check(LookAgentsStatus.make(nil, toolsOff: true) == LookPageStatus(.none, "Agents are switched off"), "every tool off says so, with no icon")
        try check(LookAgentsStatus.make(nil, toolsOff: false) == nil, "no board and no tool off (the locked page) has no status")
        try check(LookAgentsStatus.make(board(nil), toolsOff: false) == LookPageStatus(.none, "Waiting for the next sample"), "a waiting board waits, with no icon")
        try check(LookAgentsStatus.make(board([]), toolsOff: false) == LookPageStatus(.none, "No agents running"), "no session is `No agents running`")
        try check(LookAgentsStatus.make(board(busy), toolsOff: false) == LookPageStatus(.none, "2 live sessions"),
                  "sessions with no limit read are only counted: `All within limits` is a claim about limits")
        let fine = board(busy) { $0.limits = tile(left: 62) }
        try check(LookAgentsStatus.make(fine, toolsOff: false) == LookPageStatus(.ok, "All within limits"), "a window with room left says so with the ok mark")
        let long = streak(busy[0], minutes: 6)
        var hold = AgentWarningCardHold()
        hold.observe([long], at: now)
        let hot = board(busy) { $0.limits = tile(left: 62); $0.streaks = [long]; $0.card = hold }
        try check(LookAgentsStatus.make(hot, toolsOff: false) == LookPageStatus(.warning, "a above one core"),
                  "a session above one core for 5 minutes is named, as a warning")
        let low = board(busy) { $0.limits = tile(left: 7); $0.streaks = [long]; $0.card = hold }
        try check(LookAgentsStatus.make(low, toolsOff: false) == LookPageStatus(.critical, "Claude Code limit nearly used"),
                  "a window at 10% or less outranks a session above one core, and is critical (C7: red, as AttentionRules)")
        try check(LookAgentsStatus.make(board(busy) { $0.limits = tile(left: 10) }, toolsOff: false)?.mark == .critical
                  && LookAgentsStatus.make(board(busy) { $0.limits = tile(left: 11) }, toolsOff: false)?.mark == .ok,
                  "10% left is nearly used, 11% is not")
        var history = LimitHistory()
        for (age, used) in [(3_600.0, 40.5), (0.0, 93.0)] {
            history.record(AgentLimitReading(tool: .claudeCode, windows: [.init(minutes: 300, usedPercent: used, resetsAt: now.addingTimeInterval(28 * 60))],
                                             readAt: now.addingTimeInterval(-age)))
        }
        let runway = board(busy) { $0.limits = tile(left: 20); $0.history = history }
        let status = try require(LookAgentsStatus.make(runway, toolsOff: false))
        try check(status.mark == .warning && status.text.contains("limit runs out around"), "a projected run-out is a warning with its own sentence: \(status.text)")
    }

    private static func theMenuOffersTurnOffOnlyForATapOfOurs() throws {
        try check(LookAgentsMenu.offersTurnOff(nil) == false && LookAgentsMenu.offersTurnOff(board([])) == false, "no limit, no `Turn off`")
        try check(LookAgentsMenu.offersTurnOff(board([]) { $0.limits = tile(left: 50) }) == false, "a tap that is not TinySift's cannot be turned off")
        try check(LookAgentsMenu.offersTurnOff(board([]) { $0.limits = tile(left: 50, removable: true) }), "a tap TinySift wrote offers `Turn off`")
        let waiting = [AgentLimitTile(tool: .claudeCode, content: .waiting, removable: true)]
        try check(LookAgentsMenu.offersTurnOff(board([]) { $0.limits = waiting }), "so does a tap still waiting for its first reply")
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw CheckFailure(message: "a Look v2 Agents fixture has no value") }
        return value
    }
}
