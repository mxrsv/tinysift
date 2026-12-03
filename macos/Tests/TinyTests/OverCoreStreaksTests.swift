import Foundation
import TinyEngine

/// Time at or above one core and the sessions that ended (DA8, DA9, BL7, AG5, AC-S11):
/// streaks broken by a dip, a missing reading or a gap; counted from the window's samples only; ended sessions kept with the time of
/// the last sample that held them.
@MainActor enum OverCoreStreaksTests {
    private static let base = Date(timeIntervalSince1970: 3_000_000)
    private static func at(_ seconds: TimeInterval) -> Date { base.addingTimeInterval(seconds) }
    private static let step = ResourceSeries.sampleInterval

    static func run() async throws {
        try streaksCountOnlyUnbrokenTimeAtOrAboveOneCore()
        try aGapOrAHiddenWindowRestartsTheCount()
        try everySubjectCountsOnItsOwn()
        try streaksFeedTheAttentionRules()
        try endedSessionsKeepEverySessionWithTheirLastSampleTime()
        try await theWindowRecordsStreaksAndEndedSessionsPerRegion()
        try await aStreakSurvives25SecondReadsAndRestartsWhenTheWindowHides()
        print("PASS: 7 over-core streak and ended session checks (unbroken time, gap restart, 25 s reads and a hidden window, independent subjects, attention rules input, all ended sessions kept, per-region recording)")
    }

    private static func reading(_ id: String, _ cpu: Double?, session: Bool = false) -> OverCoreStreaks.Reading {
        OverCoreStreaks.Reading(subject: session ? .session(id, .claudeCode) : .group(id), name: id, cpu: cpu)
    }

    private static func streaksCountOnlyUnbrokenTimeAtOrAboveOneCore() throws {
        var streaks = OverCoreStreaks()
        for tick in 0...3 { streaks.observe([reading("Xcode", 100)], at: at(TimeInterval(tick) * step)) }
        try check(streaks.streaks.map(\.seconds) == [3 * step], "exactly 100% counts: three steps over four samples")
        streaks.observe([reading("Xcode", 99.9)], at: at(4 * step))
        try check(streaks.streaks.isEmpty, "a sample under one core ends the streak")
        streaks.observe([reading("Xcode", 150)], at: at(5 * step))
        try check(streaks.streaks.map(\.seconds) == [0], "the next time over starts from zero")
        streaks.observe([reading("Xcode", nil)], at: at(6 * step))
        try check(streaks.streaks.isEmpty, "no CPU reading is never counted as over")
        streaks.observe([reading("Xcode", 150)], at: at(7 * step))
        streaks.observe([], at: at(8 * step))
        try check(streaks.streaks.isEmpty, "a subject missing from the sample has ended")
        streaks.observe([reading("Xcode", 150)], at: at(9 * step))
        streaks.observe([reading("Xcode", 150)], at: at(9 * step))
        streaks.observe([reading("Xcode", 150)], at: at(8 * step))
        try check(streaks.streaks.map(\.seconds) == [0] && streaks.streaks.count == 1, "a repeated or older timestamp changes nothing")
    }

    private static func aGapOrAHiddenWindowRestartsTheCount() throws {
        var streaks = OverCoreStreaks()
        streaks.observe([reading("Xcode", 200)], at: at(0))
        streaks.observe([reading("Xcode", 200)], at: at(step))
        // The window was hidden for ten minutes; the first sample after shows the app still busy.
        streaks.observe([reading("Xcode", 200)], at: at(600))
        try check(streaks.streaks.map(\.seconds) == [0], "ten hidden minutes are not counted as time over one core")
        streaks.observe([reading("Xcode", 200)], at: at(600 + OverCoreStreaks.gap))
        try check(streaks.streaks.map(\.seconds) == [OverCoreStreaks.gap], "a gap of exactly the threshold still counts")
        streaks.observe([reading("Xcode", 200)], at: at(600 + OverCoreStreaks.gap * 2 + 1))
        try check(streaks.streaks.map(\.seconds) == [0], "one step past the threshold restarts it")
        streaks.observe([reading("Xcode", 200)], at: at(0))
        try check(streaks.streaks.map(\.seconds) == [0], "a clock stepped far back starts over")
    }

    private static func everySubjectCountsOnItsOwn() throws {
        var streaks = OverCoreStreaks()
        streaks.observe([reading("a", 120), reading("s", 130, session: true)], at: at(0))
        streaks.observe([reading("a", 120), reading("s", 50, session: true), reading("b", 300)], at: at(step))
        let found = streaks.streaks
        try check(found.map(\.name) == ["a", "b"] && found.map(\.seconds) == [step, 0], "the longest streak first; the session dipped and ended")
        try check(found[0].subject == .group("a"), "a group's subject is its id")
        streaks.observe([reading("a", 120), reading("s", 130, session: true)], at: at(2 * step))
        try check(streaks.streaks.first { $0.subject == .session("s", .claudeCode) }?.seconds == 0, "a session's subject carries its tool and counts from its own start")
    }

    private static func streaksFeedTheAttentionRules() throws {
        var streaks = OverCoreStreaks()
        for tick in 0...Int(AttentionRules.sustained / step) { streaks.observe([reading("tinysift (2)", 140, session: true)], at: at(TimeInterval(tick) * step)) }
        let lines = AttentionRules.lines(AttentionInputs(streaks: streaks.streaks))
        try check(lines.map(\.spoken) == ["tinysift (2) over one core for 5 min"], "five minutes of samples make the attention line")
        var shorter = OverCoreStreaks()
        shorter.observe([reading("x", 140)], at: at(0)); shorter.observe([reading("x", 140)], at: at(step))
        try check(AttentionRules.lines(AttentionInputs(streaks: shorter.streaks)).isEmpty, "a short streak says nothing")
    }

    private static func process(_ pid: UInt32, _ name: String, parent: UInt32 = 1, cpu: Float, app: Bool = false) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(pid), cpuPercent: cpu,
                       cpuMeasured: true, memoryBytes: 100,
                       executablePath: app ? "/Applications/\(name).app/Contents/MacOS/\(name)" : "/bin/\(name)", refusal: nil)
    }

    private static func session(_ pid: UInt32, folder: String) -> AgentSession {
        AgentSessions.make([process(pid, "claude", cpu: 10)], workingDirectories: [pid: "/dev/\(folder)"])[0]
    }

    private static func endedSessionsKeepEverySessionWithTheirLastSampleTime() throws {
        let a = session(20, folder: "alpha"), b = session(30, folder: "beta"), c = session(40, folder: "gamma")
        var ended = EndedSessions()
        ended.observe([a, b, c], at: at(0))
        ended.observe([a, b, c], at: at(2))
        try check(ended.entries.isEmpty, "running sessions are not ended")
        ended.observe([a, c], at: at(4))
        try check(ended.entries.map(\.label) == ["beta"], "a session missing from a current sample has ended")
        try check(ended.entries[0].endedAt == at(2) && ended.entries[0].ran == at(2).timeIntervalSince1970 - TimeInterval(b.root.startTime),
                  "it ended at the last sample that held it, after running from its start until then")
        ended.observe([c], at: at(6))
        try check(ended.entries.map(\.label) == ["alpha", "beta"], "every ended session stays, the newest first, not only the chosen one")
        try check(ended.entries.map(\.tool) == [.claudeCode, .claudeCode] && ended.entries.map(\.folder) == ["alpha", "beta"], "tool and repo are kept")
        ended.observe([a, c], at: at(8))
        try check(ended.entries.count == 2 && ended.entries.map(\.id).contains(a.id), "ended entries are never rewritten")
        var costed = EndedSessions()
        costed.observe([c], at: at(0), cost: { _ in 12.5 })
        costed.observe([], at: at(2))
        try check(costed.entries.first?.lastCostSeconds == 12.5, "the last cost it had is kept")
        var bounded = EndedSessions()
        for index in 0..<(EndedSessions.capacity + 20) {
            bounded.observe([session(UInt32(1_000 + index), folder: "s\(index)")], at: at(TimeInterval(index)))
        }
        bounded.observe([], at: at(TimeInterval(EndedSessions.capacity + 40)))
        try check(bounded.entries.count == EndedSessions.capacity, "a long run keeps a bounded list")
    }

    private static func theWindowRecordsStreaksAndEndedSessionsPerRegion() async throws {
        func run(regions: Set<StatsRegion>, hideAfterFirst: Bool = false) async -> AppState {
            let engine = ScriptedProcessEngine()
            await engine.setFolders([20: "/dev/tinysift"])
            let state = AppState(processEngine: engine)
            state.readsAgents = true
            state.statsRegions = regions
            for tick in 0..<3 {
                let rows = [process(10, "Browser", cpu: 120, app: true), process(20, "claude", cpu: 150),
                            process(30, "idle", cpu: 1, app: true)]
                await engine.next(.success(ResourceHistoryTests.snapshot(UInt64(1_000 + tick * 2), rows)))
                state.requestRefresh()
                await state.waitForRefresh()
            }
            // The session exits; the next current sample no longer holds it.
            await engine.next(.success(ResourceHistoryTests.snapshot(1_006, [process(10, "Browser", cpu: 120, app: true)])))
            state.requestRefresh()
            await state.waitForRefresh()
            state.stop()
            return state
        }
        let all = await run(regions: Set(StatsRegion.allCases))
        try check(all.statsFacts.overCore.streaks.map(\.name) == ["Browser"] && all.statsFacts.overCore.streaks.first?.seconds == 6,
                  "Overview records the app's six seconds over one core; the exited session's streak ended with it")
        try check(all.statsFacts.ended.entries.map(\.label) == ["tinysift"], "Agents keeps the session that ended")
        let cpu = await run(regions: [.cpu])
        try check(cpu.statsFacts.overCore.streaks.map(\.name) == ["Browser"] && cpu.statsFacts.ended.entries.isEmpty, "CPU records groups, not ended sessions")
        let agents = await run(regions: [.agents])
        try check(agents.statsFacts.overCore.streaks.isEmpty && agents.statsFacts.ended.entries.map(\.label) == ["tinysift"],
                  "Agents records ended sessions; its streaks are the sessions' and none was over at the end")
        let off = await run(regions: [])
        try check(off.statsFacts.overCore.streaks.isEmpty && off.statsFacts.ended.entries.isEmpty, "with every region off nothing is kept")
        let search = await run(regions: [.ram, .search])
        try check(search.statsFacts.overCore.streaks.isEmpty && search.statsFacts.ended.entries.isEmpty, "RAM and Search keep neither")
    }

    /// DA8 with SP96: reads 25 s apart are one unbroken streak, and hiding the window restarts it even when it shows again before the
    /// gap rule's 75 s would.
    private static func aStreakSurvives25SecondReadsAndRestartsWhenTheWindowHides() async throws {
        let state = AppState(processEngine: ScriptedProcessEngine())
        state.statsRegions = [.cpu]
        func read(_ seconds: UInt64) {
            state.apply(ResourceHistoryTests.snapshot(1_000 + seconds, [process(10, "Browser", cpu: 150, app: true)]))
            state.observeStatsFacts()
        }
        for seconds: UInt64 in [0, 25, 50] { read(seconds) }
        try check(state.statsFacts.overCore.streaks.map(\.seconds) == [50], "three reads 25 s apart are 50 s over one core")
        state.visible = false
        try check(state.statsFacts.overCore.streaks.isEmpty, "hiding the window restarts every streak")
        state.visible = true
        read(70)
        try check(state.statsFacts.overCore.streaks.map(\.seconds) == [0], "the first read back starts from zero, 20 s after the last")
        state.stop()
    }
}
