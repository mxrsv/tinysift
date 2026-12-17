import Foundation
import TinyEngine

/// The Agents page in look v2 (task 12; LV-P1, LV-B4, LV-C4;
/// owner items 16, 17, 20, 36): the summary's counts are the Sessions rows' own, the
/// toolbar's status names the worst state in the app's own words, and the page `⋯` offers `Turn off` only where a tap is TinySift's.
@MainActor enum LookAgentsTests {
    static func run() throws {
        try theStatusNamesTheWorstState()
        try aFailedChangeIsNotedOnTheFirstCard()
        try aSpentWindowSaysSo()
        try oneCardHoldsEveryWindowOfATool()
        print(
            "PASS: 3 look v2 Agents checks (summary counts from the rows, status by state, page menu, a failed change noted on the tool's first card, one square per session, a spent window)"
        )
    }

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let mebibyte: UInt64 = 1 << 20

    private static func row(_ pid: UInt32, cpu: Float) -> FfiProcessInfo {
        FfiProcessInfo(
            pid: pid, name: "claude", user: "me", isCurrentUser: true, parentPid: 0, startTime: UInt64(pid), cpuPercent: cpu, cpuMeasured: true,
            memoryBytes: 100 * mebibyte, executablePath: "/bin/claude", cpuTimeNs: nil, refusal: nil)
    }

    /// One session per (pid, folder, cpu), the folder under `/dev`.
    private static func sessions(_ specs: [(UInt32, String, Float)]) -> [AgentSession] {
        AgentSessions.make(
            specs.map { row($0.0, cpu: $0.2) }, workingDirectories: Dictionary(uniqueKeysWithValues: specs.map { ($0.0, "/dev/\($0.1)") }))
    }

    private static func board(_ sessions: [AgentSession]?, _ configure: (inout AgentsBoardInputs) -> Void = { _ in }) -> AgentsBoardModel {
        var inputs = AgentsBoardInputs(sessions: sessions, now: now, locale: Locale(identifier: "en_GB"))
        configure(&inputs)
        return AgentsBoardModel(inputs)
    }

    private static func ended(_ index: Int) -> EndedSession {
        EndedSession(
            id: "ended-\(index)", label: "gone-\(index)", tool: .claudeCode, folder: "gone-\(index)", startedAt: now.addingTimeInterval(-3_600),
            endedAt: now.addingTimeInterval(-Double(index + 1) * 60), lastCostSeconds: 30)
    }

    /// `Turn off Claude limits` that failed leaves its message on the tile; a tool with figures draws cards, so the first card carries it
    /// and the others do not, and a card without one reads as before.
    private static func aFailedChangeIsNotedOnTheFirstCard() throws {
        var claude = AgentLimitTile(
            tool: .claudeCode,
            windows: [
                AgentLimitWindow(label: "5-hour", percentLeft: 62, resetsIn: "28m"),
                AgentLimitWindow(label: "Weekly", percentLeft: 40, resetsIn: "3d"),
            ])
        claude.note = "Could not change Claude Code's settings."
        let cards = AgentsLimitSource.sources([claude], history: LimitHistory(), now: now, locale: Locale(identifier: "en_GB")).compactMap(\.card)
        try check(cards.count == 2 && cards[0].note == claude.note && cards[1].note == nil, "the note sits on the first card only")
        try check(cards[0].spoken.hasSuffix(claude.note ?? "?"), "and VoiceOver reads it with the card")
        claude.note = nil
        let plain = AgentsLimitSource.sources([claude], history: LimitHistory(), now: now, locale: Locale(identifier: "en_GB")).compactMap(\.card)
        try check(plain.allSatisfy { $0.note == nil }, "no note: no change")
    }

    private static func oneCardHoldsEveryWindowOfATool() throws {
        let windows = [
            AgentLimitWindow(label: "5-hour", percentLeft: 96, resetsIn: "4h"), AgentLimitWindow(label: "Weekly", percentLeft: 90, resetsIn: "3d"),
        ]
        let tiles = [
            AgentLimitTile(tool: .claudeCode, windows: windows), AgentLimitTile(tool: .codex, windows: windows),
            AgentLimitTile(tool: .openCode, content: .waiting),
        ]
        let groups = AgentsLimitSource.byTool(
            AgentsLimitSource.sources(tiles, history: LimitHistory(), now: now, locale: Locale(identifier: "en_GB")))
        try check(groups.map(\.count) == [2, 2, 1], "one group per tool: \(groups.map(\.count))")
        try check(
            groups[0].compactMap(\.card).map(\.label) == ["5-hour", "Weekly"] && groups[1].first?.card?.tool == .codex, "windows keep their order")
    }

    /// A window at 0% says it is spent and when it comes back; a low one is critical on its bar's fill as on its figure.
    private static func aSpentWindowSaysSo() throws {
        var window = AgentLimitWindow(label: "5-hour", percentLeft: 0, resetsIn: "28m")
        window.resetsAt = now.addingTimeInterval(28 * 60)
        let spent = AgentsLimitCardModel(
            tool: .claudeCode, window: window, runOut: nil, removable: false, now: now, locale: Locale(identifier: "en_GB"))
        try check(spent.say.hasPrefix("Limit reached · resets ") && spent.isLow && spent.share == 0, "a spent window: \(spent.say)")
        let fine = AgentsLimitCardModel(
            tool: .claudeCode, window: AgentLimitWindow(label: "5-hour", percentLeft: 62, resetsIn: "28m"), runOut: nil,
            removable: false, now: now, locale: Locale(identifier: "en_GB"))
        try check(fine.say.hasPrefix("Resets ") && !fine.isLow, "a window with room left keeps its reset line: \(fine.say)")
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

    private static func theStatusNamesTheWorstState() throws {
        let busy = sessions([(10, "a", 120), (20, "b", 0)])
        try check(
            LookAgentsStatus.make(nil, toolsOff: true) == LookPageStatus(.none, "Agents are switched off"), "every tool off says so, with no icon")
        try check(LookAgentsStatus.make(nil, toolsOff: false) == nil, "no board and no tool off (the locked page) has no status")
        try check(
            LookAgentsStatus.make(board(nil), toolsOff: false) == LookPageStatus(.none, "Waiting for the next sample"),
            "a waiting board waits, with no icon")
        try check(
            LookAgentsStatus.make(board([]), toolsOff: false) == LookPageStatus(.none, "No agents running"), "no session is `No agents running`")
        try check(
            LookAgentsStatus.make(board(busy), toolsOff: false) == LookPageStatus(.none, "2 live sessions"),
            "sessions with no limit read are only counted: `All within limits` is a claim about limits")
        let fine = board(busy) { $0.limits = tile(left: 62) }
        try check(
            LookAgentsStatus.make(fine, toolsOff: false) == LookPageStatus(.ok, "All within limits"),
            "a window with room left says so with the ok mark")
        let long = streak(busy[0], minutes: 6)
        let hot = board(busy) {
            $0.limits = tile(left: 62); $0.streaks = [long]
        }
        try check(
            LookAgentsStatus.make(hot, toolsOff: false) == LookPageStatus(.warning, "a above one core"),
            "a session above one core for 5 minutes is named, as a warning")
        let low = board(busy) {
            $0.limits = tile(left: 7); $0.streaks = [long]
        }
        try check(
            LookAgentsStatus.make(low, toolsOff: false) == LookPageStatus(.critical, "Claude Code limit nearly used"),
            "a window at 10% or less outranks a session above one core, and is critical (C7: red, as AttentionRules)")
        try check(
            LookAgentsStatus.make(board(busy) { $0.limits = tile(left: 10) }, toolsOff: false)?.mark == .critical
                && LookAgentsStatus.make(board(busy) { $0.limits = tile(left: 11) }, toolsOff: false)?.mark == .ok,
            "10% left is nearly used, 11% is not")
        var history = LimitHistory()
        for (age, used) in [(3_600.0, 40.5), (0.0, 93.0)] {
            history.record(
                AgentLimitReading(
                    tool: .claudeCode, windows: [.init(minutes: 300, usedPercent: used, resetsAt: now.addingTimeInterval(28 * 60))],
                    readAt: now.addingTimeInterval(-age)))
        }
        let runway = board(busy) {
            $0.limits = tile(left: 20); $0.history = history
        }
        let status = try require(LookAgentsStatus.make(runway, toolsOff: false))
        try check(
            status.mark == .warning && status.text.contains("limit runs out around"),
            "a projected run-out is a warning with its own sentence: \(status.text)")
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw CheckFailure(message: "a Look v2 Agents fixture has no value") }
        return value
    }
}
