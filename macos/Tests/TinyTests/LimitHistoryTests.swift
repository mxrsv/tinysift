import Foundation

/// The limit readings kept over time (DA4, AG2, AG3, SP42, AC-S11): distinct readings per
/// window until the reset, run-out only from two readings with use rising, every timestamped Codex line, and a background read that
/// is silent while the Agents region is off.
@MainActor enum LimitHistoryTests {
    private static let base = Date(timeIntervalSince1970: 1_794_000_000)
    private static func at(_ minutes: Double) -> Date { base.addingTimeInterval(minutes * 60) }
    private static let reset = at(200)
    private static let fiveHour = LimitWindowID(tool: .claudeCode, minutes: 300)

    static func run() async throws {
        try readingsJoinTheirWindowUntilItResets()
        try aResetDriftOfSecondsIsOneWindow()
        try runOutNeedsTwoReadingsWithUseRising()
        try runOutIsOnlyBeforeTheReset()
        try everyTimestampedCodexLineIsAReading()
        try attentionLimitsComeFromReadings()
        try await theBackgroundReadIsSilentWhenAgentsIsOff()
        try await theBackgroundReadKeepsTheHistory()
        print("PASS: 8 limit history checks (per-window readings, reset drift, two readings and rising, before the reset, every Codex line, attention input, off path silent, background read)")
    }

    private static func claude(_ minutes: Double, used: Double, resets: Date = reset, weekly: Double? = nil) -> AgentLimitReading {
        var windows = [AgentLimitReading.Window(minutes: 300, usedPercent: used, resetsAt: resets)]
        if let weekly { windows.append(.init(minutes: 10080, usedPercent: weekly, resetsAt: resets.addingTimeInterval(86_400))) }
        return AgentLimitReading(tool: .claudeCode, windows: windows, readAt: at(minutes))
    }

    private static func readingsJoinTheirWindowUntilItResets() throws {
        var history = LimitHistory()
        try check(history.points(fiveHour).isEmpty, "nothing is known before the first reading")
        history.record(claude(0, used: 10, weekly: 3))
        history.record(claude(5, used: 12))
        history.record(claude(5, used: 12))
        try check(history.points(fiveHour) == [LimitPoint(at: at(0), used: 10), LimitPoint(at: at(5), used: 12)], "a reading seen twice is one reading")
        try check(history.points(LimitWindowID(tool: .claudeCode, minutes: 10080)).count == 1, "each window keeps its own readings")
        history.record(claude(3, used: 11))
        try check(history.points(fiveHour).map(\.used) == [10, 11, 12], "a late reading lands in time order")
        history.record(claude(300, used: 2, resets: reset.addingTimeInterval(5 * 3600)))
        try check(history.points(fiveHour) == [LimitPoint(at: at(300), used: 2)], "the next period starts the window over")
        history.record(claude(10, used: 99))
        try check(history.points(fiveHour).count == 1, "a reading of the period that has reset is dropped")
        history.record(AgentLimitReading(tool: .codex, windows: [.init(minutes: 300, usedPercent: 50, resetsAt: reset)], readAt: at(0)))
        try check(history.points(LimitWindowID(tool: .codex, minutes: 300)).count == 1 && history.points(fiveHour).count == 1, "tools do not mix")
        var crowded = LimitHistory()
        for minute in 0..<(LimitHistory.maximumPoints + 50) { crowded.record(claude(Double(minute) / 100, used: Double(minute % 90))) }
        try check(crowded.points(fiveHour).count == LimitHistory.maximumPoints, "a window keeps a bounded number of readings")
    }

    private static func aResetDriftOfSecondsIsOneWindow() throws {
        // Codex logs restated the reset time by 1 to 5 seconds within one window (observed 1793793325, ...29, ...30).
        var history = LimitHistory()
        for (index, drift) in [0.0, 4, 5, 4].enumerated() {
            history.record(claude(Double(index), used: 10 + Double(index), resets: reset.addingTimeInterval(drift)))
        }
        try check(history.points(fiveHour).count == 4, "a few seconds of drift do not split the window")
        try check(history.runOut(fiveHour, at: at(4)) != nil, "so the projection survives it")
    }

    private static func runOutNeedsTwoReadingsWithUseRising() throws {
        var history = LimitHistory()
        history.record(claude(0, used: 40))
        try check(history.runOut(fiveHour, at: at(1)) == nil, "one reading projects nothing")
        history.record(claude(10, used: 40))
        try check(history.runOut(fiveHour, at: at(11)) == nil, "use that did not rise projects nothing")
        var falling = LimitHistory()
        falling.record(claude(0, used: 50)); falling.record(claude(10, used: 45))
        try check(falling.runOut(fiveHour, at: at(11)) == nil, "use that fell projects nothing")
        var close = LimitHistory()
        close.record(claude(0, used: 40)); close.record(claude(0.5, used: 41))
        try check(close.runOut(fiveHour, at: at(1)) == nil, "two readings seconds apart are not a pace")
        var rising = LimitHistory()
        rising.record(claude(0, used: 40)); rising.record(claude(10, used: 50))
        // 1 percent a minute, 50 percent left: out 50 minutes after the last reading, 140 minutes before the reset.
        let runOut = rising.runOut(fiveHour, at: at(11))
        try check(runOut?.runsOutAt == at(60) && runOut?.resetsAt == reset, "1% a minute from 50% runs out 50 minutes later")
        try check(runOut?.earlyBy == 140 * 60, "and says how long before the reset")
    }

    private static func runOutIsOnlyBeforeTheReset() throws {
        var slow = LimitHistory()
        slow.record(claude(0, used: 10)); slow.record(claude(60, used: 11))
        try check(slow.runOut(fiveHour, at: at(61)) == nil, "at a pace that lasts past the reset there is no marker")
        var rising = LimitHistory()
        rising.record(claude(0, used: 40)); rising.record(claude(10, used: 50))
        try check(rising.runOut(fiveHour, at: reset) == nil, "after the reset there is nothing to project")
        try check(rising.runOut(fiveHour, at: at(61)) == nil, "a projected moment that has passed without a reading showing it is not shown")
        var spent = LimitHistory()
        spent.record(claude(0, used: 90)); spent.record(claude(10, used: 100))
        try check(spent.runOut(fiveHour, at: at(11)) == nil, "a spent limit is a fact, not a projection")
    }

    /// 12:00 UTC on the day the lines below are stamped, five hours after the first of them.
    private static let codexReset = 1_794_034_800 + 5 * 3_600

    private static func codexLine(_ time: String?, used: Double?, resets: Int = codexReset) -> String {
        let stamp = time.map { "\"timestamp\":\"\($0)\"," } ?? ""
        let slot = used.map { "{\"used_percent\":\($0),\"window_minutes\":300,\"resets_at\":\(resets)}" } ?? "null"
        return "{\(stamp)\"payload\":{\"rate_limits\":{\"primary\":\(slot),\"secondary\":null}}}"
    }

    private static func everyTimestampedCodexLineIsAReading() throws {
        let tail = [codexLine("2026-11-07T07:00:00.000Z", used: 10), "{\"payload\":{\"text\":\"hello\"}}",
                    codexLine("2026-11-07T07:05:00.000Z", used: 14), codexLine(nil, used: 20),
                    codexLine("2026-11-07T07:10:00.000Z", used: 18, resets: codexReset + 3), "{\"payload\":{\"rate_l"].joined(separator: "\n")
        let readings = CodexLimits.parseAll(tail: Data(tail.utf8))
        try check(readings.map { $0.windows[0].usedPercent } == [10, 14, 18], "three timestamped lines, oldest first; a line with no time and a cut line are left out")
        try check(readings.allSatisfy { $0.tool == .codex }, "they are Codex readings")
        try check(CodexLimits.parse(tail: Data(tail.utf8), fallbackTime: base) == .reading(readings[2]), "the newest-reading parse is unchanged")
        var history = LimitHistory()
        history.record(readings)
        try check(history.points(LimitWindowID(tool: .codex, minutes: 300)).map(\.used) == [10, 14, 18], "all of them join one window")
        try check(history.runOut(LimitWindowID(tool: .codex, minutes: 300), at: readings[2].readAt) != nil, "and project a run-out")

        let home = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-limits-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let day = home.appendingPathComponent("2026/11/07", isDirectory: true)
        try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
        try Data(tail.utf8).write(to: day.appendingPathComponent("rollout.jsonl"))
        try check(CodexLimits.recentReadings(in: home).map { $0.windows[0].usedPercent } == [10, 14, 18], "the tail of the newest log is read from disk")
        try check(CodexLimits.recentReadings(in: home.appendingPathComponent("none")).isEmpty, "no sessions folder, no readings")
    }

    private static func attentionLimitsComeFromReadings() throws {
        let reading = claude(0, used: 93, weekly: 20)
        let limits = reading.attentionLimits(at: at(1))
        try check(limits.map(\.window) == ["5-hour", "Weekly"] && limits.map(\.percentLeft) == [7, 80], "windows named as the tiles name them, with the percent left")
        try check(AttentionRules.lines(AttentionInputs(limits: limits)).first?.subject == "Claude Code 5-hour limit", "the attention rules take them")
        try check(reading.attentionLimits(at: reset.addingTimeInterval(1)).map(\.window) == ["Weekly"], "a window past its reset is not an alert")
    }

    private final class Reads: @unchecked Sendable {
        private let lock = NSLock()
        private var reads = 0
        var count: Int { lock.withLock { reads } }
        func add() { lock.withLock { reads += 1 } }
    }

    private static func theBackgroundReadIsSilentWhenAgentsIsOff() async throws {
        let reads = Reads()
        // Alerts read limits whatever is on screen (UG-A4) and are on in every build since 0.10.0; off, the regions alone decide.
        let state = AppState()
        state.alertsOn = false
        state.statsRegions = []
        state.startStatsBackground()
        try check(state.statsFacts.limitsTask == nil, "with Alerts and the Agents region off no task starts, so no timer")
        state.observeLimits(AgentLimitReads(claudeCode: .reading(claude(0, used: 10))))
        try check(state.statsFacts.limits.history.points(fiveHour).isEmpty, "a release keeps no reading")
        let others = AppState()
        others.alertsOn = false
        others.statsRegions = [.overview, .cpu, .ram, .search]
        others.startStatsBackground()
        others.observeLimits(AgentLimitReads(claudeCode: .reading(claude(0, used: 10))))
        try check(others.statsFacts.limitsTask == nil && others.statsFacts.limits.history.points(fiveHour).isEmpty, "only the Agents region runs it")
        others.stopStatsBackground()
        // A recorder run directly honours `active`: no read while it says no, and the timer keeps going.
        let recorder = LimitHistoryRecorder(readFiles: { _ in reads.add(); return [] })
        let task = Task { await recorder.run(active: { false }) }
        for _ in 0..<50 { await Task.yield() }
        task.cancel()
        await task.value
        try check(reads.count == 0, "an inactive recorder reads nothing")
    }

    private static func theBackgroundReadKeepsTheHistory() async throws {
        let reads = Reads()
        let readings = [claude(0, used: 40), claude(10, used: 50)]
        let state = AppState()
        state.statsRegions = [.agents]
        let recorder = state.statsFacts.limits
        try check(recorder.history.points(fiveHour).isEmpty, "empty before the first read")
        state.startStatsBackground()
        try check(state.statsFacts.limitsTask != nil, "the Agents region starts the background read")
        state.stopStatsBackground()
        try check(state.statsFacts.limitsTask == nil, "and stopping ends it")
        let probe = LimitHistoryRecorder(readFiles: { _ in reads.add(); return readings })
        let task = Task { await probe.run(active: { true }) }
        while reads.count < 1 || probe.history.points(fiveHour).count < 2 { await Task.yield() }
        task.cancel()
        await task.value
        try check(probe.history.points(fiveHour).count == 2 && probe.history.runOut(fiveHour, at: at(11)) != nil, "the first read at once feeds the history and the projection")
        state.observeLimits(AgentLimitReads(claudeCode: .reading(readings[0]), codex: .noReading))
        try check(state.statsFacts.limits.history.points(fiveHour).count == 1, "a read the tiles made joins the history")
        try check(LimitHistoryRecorder.interval == .seconds(180), "the interval is a few minutes")
    }
}
