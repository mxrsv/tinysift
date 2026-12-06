import Foundation
import TinyEngine

/// The Agents page (AG1-AG7, BL6, BL8, PO4, PO5, AC-S7, AC-S8, AC-S11): the working, idle and
/// ended split, the repo order, the run-out sentence only with a projection, cost and idle time said honestly, the End confirmation
/// bound to PID plus start time, and the off path where a release keeps 0.5.1's Agents page.
@MainActor enum AgentsBoardTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let mebibyte: UInt64 = 1 << 20

    static func run() async throws {
        try theSplitIsByCPUAtFivePercent()
        try workingIsTheAverageOfTheLastMinute()
        try oneCardGoesToTheLongestStreakAndLeavesAfterAMinute()
        try landingsOpenTheCardOrTheRow()
        try theRepoPopoverListsEverySession()
        try reposAreOrderedByCountThenByTheLeastIdleTime()
        try theRunwayNeedsAProjection()
        try costIsHonestAboutPartialAndMissingTime()
        try idleTimeIsOnlyWhatTheWindowSaw()
        try aHeldOrderKeepsTheAnchorStill()
        try everyStateKeepsTheFrame()
        try anOpenSessionStaysWhereItWas()
        try endNamesWhatItEndsAndSkipsWhatCoreRefuses()
        try await endAllSendsOnePerProcessAndOneMistakeStopsNobody()
        try await endAllAsksFirstAndHonoursBusy()
        try await actionsAreBoundToTheRootsPIDAndStartTime()
        try theSessionPanelIsBoundToTheRootAndSaysEnded()
        try await thePanelsActionsAskAndReachOneSessionOnly()
        try await aSessionPanelReadsThisListsProcesses()
        try await theOffPathKeepsTheOldAgentsPage()
        try await aCloseFromAPageThatLeftLeavesTheNextPagesPanel()
        try landingsWaitForACurrentSample()
        try aWaitingBoardKeepsItsPanelAndNeverClosesIt()
        try aSessionOfAToolSwitchedOffClosesItsPanel()
        try await anEndThatResolvesToNothingSaysSo()
        try theListsLinesAndFiguresAddUp()
        print("PASS: 26 Agents board checks (a repo's lines and their figures add up, a close that carries a stale token, landings that wait, a waiting board's panel, a tool switched off, End that sends nothing, a session panel's PIDs follow the list just read, split, minute average, one card and its minute, landings, repo popover, repo order, runway, cost, idle time, held order, states, open session, End copy, End all, End asks and busy, binding, session panel, panel actions, off path)")
    }

    // MARK: Fixtures

    private static func row(_ pid: UInt32, _ name: String = "claude", parent: UInt32 = 0, cpu: Float?, memory: UInt64? = 100,
                            time: UInt64? = nil, refusal: FfiRefusal? = nil, start: UInt64? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: start ?? UInt64(pid), cpuPercent: cpu,
                       cpuMeasured: cpu != nil, memoryBytes: memory.map { $0 * mebibyte }, executablePath: "/bin/\(name)", cpuTimeNs: time, refusal: refusal)
    }

    /// One session per (pid, folder, cpu), the folder under `/dev`.
    private static func sessions(_ specs: [(UInt32, String, Float?)], refusal: FfiRefusal? = nil) -> [AgentSession] {
        AgentSessions.make(specs.map { row($0.0, cpu: $0.2, refusal: refusal) },
                           workingDirectories: Dictionary(uniqueKeysWithValues: specs.map { ($0.0, "/dev/\($0.1)") }))
    }

    private static func model(_ sessions: [AgentSession]?, _ configure: (inout AgentsBoardInputs) -> Void = { _ in }) -> AgentsBoardModel {
        var inputs = AgentsBoardInputs(sessions: sessions, now: now, locale: Locale(identifier: "en_GB"))
        configure(&inputs)
        return AgentsBoardModel(inputs)
    }

    private static func ended(_ label: String, minutesAgo: Double) -> EndedSession {
        EndedSession(id: "ended-\(label)", label: label, tool: .claudeCode, folder: label, startedAt: now.addingTimeInterval(-3_600),
                     endedAt: now.addingTimeInterval(-minutesAgo * 60), lastCostSeconds: 30)
    }

    private static func tile(left: Double, resets: TimeInterval = 28 * 60) -> [AgentLimitTile] {
        var window = AgentLimitWindow(label: "5-hour", percentLeft: left, resetsIn: "28m")
        window.resetsAt = now.addingTimeInterval(resets)
        return [AgentLimitTile(tool: .claudeCode, windows: [window])]
    }

    private static func reading(used: Double, ageMinutes: Double, resets: TimeInterval = 28 * 60) -> AgentLimitReading {
        AgentLimitReading(tool: .claudeCode, windows: [.init(minutes: 300, usedPercent: used, resetsAt: now.addingTimeInterval(resets))],
                          readAt: now.addingTimeInterval(-ageMinutes * 60))
    }

    /// A figure with one decimal as the app writes it in this Mac's locale.
    private static func tenth(_ value: Double) -> String { ResourceFormat.decimal(value, digits: 1) }

    private static func require<T>(_ value: T?, _ message: String = "an Agents fixture has no value") throws -> T {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }

    // MARK: Checks

    /// A hold that has seen these session streaks (id, minutes) once, as the window would after one sample.
    private static func hold(_ streaks: [OverCoreStreak]) -> AgentWarningCardHold {
        var hold = AgentWarningCardHold()
        hold.observe(streaks, at: now)
        return hold
    }

    private static func streak(_ session: AgentSession, minutes: Double) -> OverCoreStreak {
        OverCoreStreak(subject: .session(session.id, session.tool), name: session.label, seconds: minutes * 60)
    }

    private static func theSplitIsByCPUAtFivePercent() throws {
        let all = sessions([(10, "a", 120), (20, "b", 5), (30, "c", 4.9), (40, "d", nil)])
        let page = model(all) { $0.ended = [ended("gone", minutesAgo: 7)] }
        try check(AgentWork.threshold == 5, "working is 5% of one core")
        try check(Set(page.sessions.repos.filter { !$0.dimmed }.map(\.name)) == ["a", "b"], "5% is working, 4.9% is not")
        try check(Set(page.sessions.idleSessions.map(\.label)) == ["c", "d"], "an unmeasured session is idle, never working")
        try check(page.verdict.total == "4" && page.verdict.unit == "live sessions" && page.verdict.second.spoken == "2 working · 2 idle · 1 ended",
                  "the verdict counts live sessions, then working, idle and ended")
        try check(model(sessions([(10, "a", 1)])).verdict.unit == "live session", "one session is singular")
        try check(page.card == nil && page.sessions.repos.allSatisfy { $0.aboveOneCore == 0 },
                  "at or above one core with no streak yet is no card and no pill: 5 minutes earn them")
        let long = streak(all[0], minutes: 6)
        let streaked = model(all) { $0.streaks = [long]; $0.card = hold([long]) }
        try check(streaked.card?.session.label == "a" && streaked.card?.status == "Above one core for 6 min" && streaked.card?.warns == true
                  && streaked.card?.cpuWarns == true,
                  "a session above one core for 6 minutes has the card, with the warning pill's words")
        let row = try require(streaked.sessions.repos.first { $0.name == "a" })
        try check(row.pillText == nil && row.words == "1 working" && row.last == ProcessPopoverModel.cpuFigure(120) + "%" && !row.dimmed,
                  "its row does not count the card's session again in a pill: the card above already says it; the row ends with CPU now")
        let second = streak(all[1], minutes: 5.5)
        let both = model(all) { $0.streaks = [long, second]; $0.card = hold([long, second]) }
        try check(both.card?.session.label == "a" && both.sessions.repos.first { $0.name == "a" }?.pillText == nil
                  && both.sessions.repos.first { $0.name == "b" }?.pillText == "1 above one core",
                  "a session above one core for 5 minutes that is not the card's keeps its row's pill")
        let short = streak(all[0], minutes: 4)
        try check(model(all) { $0.streaks = [short]; $0.card = hold([short]) }.card == nil, "4 minutes above one core earns no card")
    }

    /// `seconds` of samples every 2 s for `session` with the CPU of `cpu`, starting at `from`; the last sample's time.
    @discardableResult private static func feed(_ tracker: inout AgentIdleTracker, _ session: [AgentSession], from start: TimeInterval,
                                                seconds: TimeInterval, step: TimeInterval = 2) -> TimeInterval {
        var t = start
        while t <= start + seconds {
            tracker.observe(session, at: now.addingTimeInterval(t))
            t += step
        }
        return t - step
    }

    private static func workingIsTheAverageOfTheLastMinute() throws {
        let low = sessions([(1, "x", 3)]), high = sessions([(1, "x", 8)]), none = sessions([(1, "x", 0)]), busy = sessions([(1, "x", 90)])
        var flicker = AgentIdleTracker()
        var states: Set<Bool> = []
        for index in 0..<60 {
            flicker.observe(index.isMultiple(of: 2) ? low : high, at: now.addingTimeInterval(Double(index) * 2))
            // The first three samples average 3%, 5.5% and 4.7%; from the fifth on the mean stays between 5% and 6%.
            if index >= 4 { states.insert(flicker.isWorking(low[0])) }
        }
        try check(states == [true], "a session alternating 3% and 8% each sample keeps one state")
        var steady = AgentIdleTracker()
        feed(&steady, none, from: 0, seconds: 60)
        try check(!steady.isWorking(none[0]) && steady.span(none[0].id) != nil, "a session first seen at 0% is idle")
        feed(&steady, high, from: 62, seconds: 20)
        try check(!steady.isWorking(high[0]), "twenty seconds of 8% after a quiet minute do not make a session working")
        let end = feed(&steady, high, from: 84, seconds: 50)
        try check(steady.isWorking(high[0]) && steady.span(high[0].id) == nil, "a minute at 8% becomes working (ended at \(end) s)")
        var spike = AgentIdleTracker()
        feed(&spike, none, from: 0, seconds: 60)
        spike.observe(busy, at: now.addingTimeInterval(62))
        try check(!spike.isWorking(busy[0]), "one sample at 90% after a quiet minute does not move a session")
        let quietNow = sessions([(1, "x", 0)])
        try check(!spike.isWorking(quietNow[0]) && AgentWork.isBusy(busy[0]) && !AgentWork.isBusy(none[0]), "the line is 5% of one core now")
        var idler = AgentIdleTracker()
        feed(&idler, busy, from: 0, seconds: 30)
        let fell = feed(&idler, none, from: 32, seconds: 90)
        try check(!idler.isWorking(none[0]), "a minute at 0% becomes idle (ended at \(fell) s)")
        try check(idler.span(none[0].id)?.exact == true, "seen going from working to idle: exact")
        var gap = AgentIdleTracker()
        feed(&gap, busy, from: 0, seconds: 60)
        gap.observe(none, at: now.addingTimeInterval(60 + AgentIdleTracker.gap + 5))
        try check(!gap.isWorking(none[0]) && gap.span(none[0].id)?.exact == false, "after a gap the average starts over")
        try check(AgentIdleTracker().isWorking(busy[0]) && !AgentIdleTracker().isWorking(low[0]),
                  "a session the tracker has not seen is judged on its CPU now")
        let state = AppState()
        for index in 0..<60 { state.statsFacts.observeIdle(none, at: now.addingTimeInterval(Double(index) * 2)) }
        let hot = sessions([(1, "x", 30)])
        try check(!state.statsFacts.idle.isWorking(hot[0]), "a spike of 30% in one sample leaves the average idle")
        try check(!state.isEndable(hot[0]) && state.isEndable(none[0]),
                  "End idle takes only a session idle by the average and under 5% now: 30% now is skipped")
    }

    /// The 2026-12-06 list: a repo's lines are its sessions (working first), each with CPU or idle time and RAM; the RAM column, `about X GB
    /// back` and the panel's `Frees if idle end` are sums of those lines; End is offered only where it can act, and its reason otherwise.
    private static func theListsLinesAndFiguresAddUp() throws {
        let all = sessions([(1, "x", 40), (2, "x", 0), (3, "x", 0), (4, "y", 0)])
        let idle = AgentIdleTracker(idle: Dictionary(uniqueKeysWithValues: all.filter { $0.root.pid != 1 }.map { session in
            (session.id, AgentIdleTracker.Span(since: now.addingTimeInterval(-Double(session.root.pid) * 600), exact: true))
        }))
        let page = model(all) { $0.idle = idle }
        let row = try require(page.sessions.repos.first { $0.name == "x" }, "x is a row")
        try check(row.lines.map(\.working) == [true, false, false] && row.lines.count == row.sessions.count, "one line per session, the working one first")
        try check(row.lines[0].figure == ProcessPopoverModel.cpuFigure(40) + "%" && row.lines[1].figure.hasPrefix("idle ") && row.lines[2].figure == "idle 30 min",
                  "a working line shows its CPU, an idle one its idle time: \(row.lines.map(\.figure))")
        try check(row.cpuIdleText == ProcessPopoverModel.cpuFigure(40) + "%", "a repo with a working session shows CPU in the CPU · idle column")
        let quiet = try require(page.sessions.repos.first { $0.name == "y" }, "y is a row")
        try check(quiet.cpuIdleText == "idle 40 min", "an idle repo says idle before its time: \(quiet.cpuIdleText)")
        try check(row.memory.bytes == row.lines.reduce(0) { $0 + $1.memory.bytes } && row.memory.text == "\(tenth(0.3)) GB",
                  "the RAM column is the sum of the lines: \(row.memory.text)")
        let idleLines = page.sessions.repos.flatMap(\.lines).filter { !$0.working }
        try check(page.sessions.idleMemory.bytes == idleLines.reduce(0) { $0 + $1.memory.bytes } && idleLines.count == 3,
                  "about X GB back is the sum of the idle lines' RAM")
        try check(page.sessions.back == "about \(tenth(0.3)) GB back", "and writes that sum: \(page.sessions.back ?? "nil")")
        try check(row.lines.map(\.canEnd) == [false, true, true], "End reaches idle sessions only")
        try check(page.sessions.canEnd && page.sessions.endHelp == nil, "End Idle Sessions acts while one can end, with no reason shown")
        let busy = model(sessions([(1, "x", 40)]))
        try check(!busy.sessions.canEnd && busy.sessions.endHelp == "No idle sessions" && busy.sessions.back == nil,
                  "no idle session: the button stays, disabled with its reason, and no figure is claimed")
        let refused = model(sessions([(1, "x", 0)], refusal: .systemProcess))
        try check(!refused.sessions.canEnd && refused.sessions.endHelp == "None of the idle sessions can be ended", "idle sessions core refuses keep it disabled")
        let panel = try require(AgentsDetailPanelModel.repo(row, limit: nil).repo, "the repo panel has its content")
        try check(panel.sessions == "3 (1 working, 2 idle)" && panel.memory == row.memory.text && panel.frees == "\(tenth(0.2)) GB",
                  "the panel's facts: \(panel.sessions), \(panel.memory), \(panel.frees ?? "nil")")
        try check(panel.lines.map(\.canEnd) == [false, true, true] && panel.lines[0].state.hasPrefix("working ") && panel.endAllTitle == "End all 2 idle…",
                  "each line's End and End all N idle")
        let hot = try require(AgentsDetailPanelModel.repo(try require(busy.sessions.repos.first, "a busy row"), limit: nil).repo, "busy panel")
        try check(hot.frees == nil && hot.idleCount == 0 && hot.endAllTitle == "End all 0 idle…", "no idle session: no Frees figure, End all at zero")
        try check(panel.path == "/dev/x", "the path is the folder's own")
    }

    private static func reposAreOrderedByCountThenByTheLeastIdleTime() throws {
        let all = sessions([(1, "x", 0), (2, "x", 0), (3, "y", 0), (4, "y", 0), (5, "z", 0), (6, "w", 0)])
        func span(_ pid: UInt32, _ minutes: Double) -> (String, AgentIdleTracker.Span) {
            (all.first { $0.root.pid == pid }?.id ?? "", AgentIdleTracker.Span(since: now.addingTimeInterval(-minutes * 60), exact: true))
        }
        let tracker = AgentIdleTracker(idle: Dictionary(uniqueKeysWithValues: [span(1, 10), span(2, 30), span(3, 5), span(4, 50), span(5, 3)]))
        let page = model(all) { $0.idle = tracker }
        try check(page.sessions.repos.map(\.name) == ["y", "x", "z", "w"],
                  "most sessions first, then the least idle time, a repo with no known idle time after the known ones")
        try check(page.sessions.repos[0].last == "50 min" && page.sessions.repos[0].words == "2 idle" && page.sessions.repos[0].dimmed, "the row says the longest idle time")
        try check(page.sessions.repos[3].last == "—", "an idle time nobody saw is not shown")
        let apart = AgentSessions.make([row(1, cpu: 0), row(2, cpu: 0)], workingDirectories: [1: "/a/app", 2: "/b/app"])
        try check(model(apart).sessions.repos.count == 2, "two folders with one name stay two repos")
        let unknown = AgentSessions.make([row(1, cpu: 0), row(2, cpu: 0)], workingDirectories: [:])
        let lone = model(unknown).sessions.repos
        try check(lone.count == 1 && lone[0].name == AgentSessions.unknownFolder && lone[0].sessions.count == 2, "sessions with no readable folder share one row")
        let back = model(all).sessions.back
        try check(back == "about \(tenth(0.6)) GB back", "idle memory is summed: six sessions of 100 MB")
        let partial = model(sessions([(1, "x", 0)]) + AgentSessions.make([row(9, cpu: 0, memory: nil)], workingDirectories: [9: "/dev/p"]))
        try check(partial.sessions.back == "at least 100 MB back", "a session whose memory could not be read makes the sum a floor")
        try check(model(AgentSessions.make([row(9, cpu: 0, memory: nil)], workingDirectories: [:])).sessions.back == nil, "no memory read, no figure")
        let mixed = sessions([(1, "x", 40), (2, "x", 0), (3, "x", 0), (4, "x", 0), (5, "x", 0), (6, "y", 0), (7, "y", 0), (8, "z", 30), (9, "w", 0)])
        let order = model(mixed).sessions
        try check(order.repos.map(\.name) == ["x", "z", "y", "w"], "repos with a working session first, then the most sessions: x and z lead y and w")
        try check(order.repos[0].words == "1 working, 4 idle" && order.repos[0].last == ProcessPopoverModel.cpuFigure(40) + "%" && !order.repos[0].dimmed,
                  "a row says 1 working, 4 idle and ends with CPU now")
        try check(order.repos[2].dimmed && order.repos[3].dimmed && !order.repos[1].dimmed, "rows with only idle sessions step back")
        let many = model([]) { $0.ended = (0..<9).map { ended("e\($0)", minutesAgo: Double($0 + 1)) } }
        try check(many.sessions.ended.count == AgentsSessionsModel.endedShown && many.sessions.moreEnded == 3 && many.sessions.ended[0].when == "1 min ago",
                  "ended sessions follow, newest first, and the rest are counted")
    }

    private static func theRunwayNeedsAProjection() throws {
        try check(LimitWindowID(tool: .codex, label: "5-hour")?.minutes == 300 && LimitWindowID(tool: .codex, label: "Weekly")?.minutes == 10_080
                  && LimitWindowID(tool: .codex, label: "45 min")?.minutes == 45 && LimitWindowID(tool: .codex, label: "Daily") == nil,
                  "a window's label maps back to its history key, or to none")
        for minutes in [300, 10_080, 45] {
            try check(LimitWindowID(tool: .codex, label: AgentLimitWindow.label(minutes: minutes))?.minutes == minutes, "the label round-trips")
        }
        var history = LimitHistory()
        history.record([reading(used: 93, ageMinutes: 0)])
        let one = model(sessions([(1, "x", 0)])) { $0.limits = tile(left: 7); $0.history = history }
        try check(one.limits.first?.card?.runOut == nil && one.verdict.sentence == nil && one.limits.first?.card?.say.hasPrefix("Resets") == true,
                  "one reading is no pace: no marker, no sentence, `Resets`")
        history.record([reading(used: 40.5, ageMinutes: 60)])
        let two = model(sessions([(1, "x", 0)])) { $0.limits = tile(left: 7); $0.history = history }
        let card = two.limits.first?.card
        try check(card?.runOut != nil && card?.say.hasPrefix("Out ~") == true && card?.isLow == true, "two rising readings project a run-out, red at 7% left")
        try check(two.verdict.sentence?.spoken.contains("5\u{2011}hour limit runs out around") == true
                  && two.verdict.sentence?.spoken.hasSuffix("20 minutes before it resets.") == true, "the sentence names the time and how long before the reset")
        var flat = LimitHistory()
        flat.record([reading(used: 93, ageMinutes: 60), reading(used: 93, ageMinutes: 0)])
        try check(model([]) { $0.limits = tile(left: 7); $0.history = flat }.verdict.sentence == nil, "flat use projects nothing")
        try check(model([]) { $0.limits = tile(left: 62) }.limits.first?.card?.isLow == false, "62% left is not low")
        try check(AgentsRunwaySentence.early(30) == "1 minute" && AgentsRunwaySentence.early(90 * 60) == "1h 30m", "how long before the reset reads as a person would say it")
    }

    private static func costIsHonestAboutPartialAndMissingTime() throws {
        try check(AgentSession.costText(seconds: 38 * 60, partial: false) == "38 CPU-min" && AgentSession.costText(seconds: 24, partial: false) == "\(tenth(0.4)) CPU-min"
                  && AgentSession.costText(seconds: 9 * 60, partial: false) == "9 CPU-min", "whole minutes from ten, a tenth below")
        try check(AgentSession.costText(seconds: nil, partial: false) == PopoverReadings.unavailable, "no cost read is unavailable, never zero")
        try check(AgentSession.costText(seconds: 38 * 60, partial: true) == "38 CPU-min+", "a partial sum is a floor")
        let full = AgentSessions.make([row(1, cpu: 50, time: 60_000_000_000), row(2, "node", parent: 1, cpu: 1, time: 120_000_000_000)],
                                      workingDirectories: [1: "/dev/x"])
        try check(full[0].costText == "3 CPU-min", "the session's cost is its processes' summed time")
        let partial = AgentSessions.make([row(1, cpu: 50, time: 60_000_000_000), row(2, "node", parent: 1, cpu: 1, time: nil)], workingDirectories: [1: "/dev/x"])
        try check(partial[0].costText == "1 CPU-min+", "a session says when a process could not be read")
        try check(AgentSessions.make([row(1, cpu: 50)], workingDirectories: [1: "/dev/x"])[0].costText == PopoverReadings.unavailable,
                  "a session with no time read says so")
    }

    private static func idleTimeIsOnlyWhatTheWindowSaw() throws {
        func at(_ seconds: TimeInterval) -> Date { now.addingTimeInterval(seconds) }
        let busy = sessions([(1, "x", 90)]), quiet = sessions([(1, "x", 0)])
        var tracker = AgentIdleTracker()
        tracker.observe(busy, at: at(0))
        try check(tracker.span(busy[0].id) == nil, "a working session has no idle time")
        // The idle time starts at the sample where the minute's average falls under the line, not at the first quiet sample.
        var t = 2.0
        while tracker.isWorking(quiet[0]) && t < 200 {
            tracker.observe(quiet, at: at(t))
            t += 2
        }
        let wentIdle = at(t - 2)
        try check(t > 4 && tracker.span(quiet[0].id) == AgentIdleTracker.Span(since: wentIdle, exact: true),
                  "seen going idle: exact from the sample the average fell under the line")
        try check(AgentIdleTracker.reading(tracker.span(quiet[0].id), at: wentIdle.addingTimeInterval(60))?.figure == "1 min"
                  && AgentIdleTracker.reading(tracker.span(quiet[0].id), at: wentIdle.addingTimeInterval(60))?.mark == .exact, "an exact time reads as a duration")
        var first = AgentIdleTracker()
        first.observe(quiet, at: at(0))
        try check(first.span(quiet[0].id)?.exact == false, "first seen idle: a lower bound")
        try check(AgentIdleTracker.reading(first.span(quiet[0].id), at: at(30)) == nil
                  && AgentIdleTracker.reading(first.span(quiet[0].id), at: at(120))?.figure == "2 min"
                  && AgentIdleTracker.reading(first.span(quiet[0].id), at: at(120))?.mark == .atLeast,
                  "a lower bound shows nothing before a minute, then a trailing `+`")
        let afterGap = wentIdle.addingTimeInterval(AgentIdleTracker.gap + 10)
        tracker.observe(quiet, at: afterGap)
        try check(tracker.span(quiet[0].id) == AgentIdleTracker.Span(since: afterGap, exact: false), "after a gap the window knows only what it watched since")
        let before = tracker
        tracker.observe(busy, at: wentIdle)
        try check(tracker == before, "an older sample changes nothing")
        tracker.observe([], at: afterGap.addingTimeInterval(2))
        try check(tracker.span(quiet[0].id) == nil, "a session that left is forgotten")
        try check(AgentIdleTracker.reading(nil, at: now) == nil, "no span, no text")
        let page = model(quiet) { $0.idle = AgentIdleTracker(idle: [quiet[0].id: .init(since: at(-600), exact: false)]) }
        try check(page.sessions.repos[0].lastText == "10 min+" && page.sessions.repos[0].lastSpoken == "at least 10 min" && page.sessions.repos[0].lowerBound == [quiet[0].id], "the row and the popover both say `+`")
        let popover = RepoPopoverModel.make(repo: "x", sessions: quiet, idle: page.sessions.repos[0].idleSeconds, limit: nil, lowerBound: page.sessions.repos[0].lowerBound)
        try check(popover.stats.first?.value == "10 min+" && popover.sessions[0].value.hasPrefix("Idle 10 min+") && popover.sessions[0].sessionID == quiet[0].id,
                  "the repo popover carries the same lower bound and an End… for the line")
    }

    private static func aHeldOrderKeepsTheAnchorStill() throws {
        let items = ["a", "b", "c", "d"]
        try check(AgentsHeldOrder.apply(items, order: nil, id: { $0 }) == items, "no order held, none applied")
        try check(AgentsHeldOrder.apply(items, order: ["c", "a"], id: { $0 }) == ["c", "a", "b", "d"], "held ones first in their order, new ones after in theirs")
        try check(AgentsHeldOrder.apply(items, order: ["z", "d", "b"], id: { $0 }) == ["d", "b", "a", "c"], "an id that left is dropped")
        try check(AgentsHeldOrder(repos: ["a", "b"]).extended(with: ["c", "a", "d"]).repos == ["a", "b", "c", "d"], "a repo that appears meanwhile joins at the end, once")
        let all = sessions([(1, "x", 90), (2, "y", 50), (3, "z", 0)])
        let swapped = sessions([(1, "x", 20), (2, "y", 80), (3, "z", 0)])
        let ahead = sessions([(1, "x", 0), (2, "y", 0), (3, "z", 90)])
        let held = model(all).order
        try check(held.repos.count == 3 && model(all).sessions.repos.map(\.name).last == "z", "the idle repo comes last when the page opens")
        try check(model(ahead) { $0.heldOrder = held }.sessions.repos.map(\.name) == model(all).sessions.repos.map(\.name)
                  && model(ahead).sessions.repos.map(\.name).first == "z", "a repo that starts working keeps its row while the page is open; unheld, it would jump to the top")
        let moved = model(swapped) { $0.heldOrder = held }
        try check(moved.sessions.repos.map(\.name) == model(all).sessions.repos.map(\.name), "a new sample changes the words of a row, never its position")
        let arrival = sessions([(1, "x", 90), (2, "y", 50), (3, "z", 0), (4, "new", 95)])
        try check(model(arrival) { $0.heldOrder = held }.sessions.repos.map(\.name).last == "new", "a repo that appears during the visit joins at the end")
    }

    private static func everyStateKeepsTheFrame() throws {
        let waiting = model(nil) { $0.limits = tile(left: 62) }
        try check(waiting.waiting && waiting.verdict.total == PopoverReadings.unavailable && !waiting.verdict.second.spoken.contains("No Claude Code")
                  && waiting.limits.count == 1, "waiting claims no count and no empty page, and the limits stay")
        let none = model([]) { $0.limits = tile(left: 62) }
        try check(!none.waiting && none.verdict.total == "0" && none.verdict.second.spoken == AgentsPresentation.noSessions && none.limits.count == 1
                  && none.card == nil && none.sessions.cells.isEmpty, "no sessions keeps the verdict, the limits and the panel, with no card")
        let off = AgentLimitTile(tool: .claudeCode, content: .offer(collapsed: false, hidesHints: true))
        try check(model([]) { $0.limits = [off] }.limits.first.map { if case .tile = $0 { true } else { false } } == true,
                  "limits that are off keep their tile and its consent buttons")
        let removable = AgentLimitTile(tool: .claudeCode, content: tile(left: 50)[0].content, removable: true)
        try check(model([]) { $0.limits = [removable] }.limits.first?.card?.removable == true, "a tap TinySift made keeps its Turn off")
    }

    private static func anOpenSessionStaysWhereItWas() throws {
        let busy = sessions([(1, "x", 90), (2, "y", 50)])
        let pinned = busy[0]
        let long = streak(busy[0], minutes: 6)
        let quieter = sessions([(1, "x", 1), (2, "y", 50)])
        let idle = model(quieter) { $0.pinned = pinned }
        try check(idle.card?.phase == .idle && idle.card?.status == "Idle now" && idle.card?.warns == false && idle.sessions.repos.count == 2,
                  "a session that went idle keeps its card while its popover is open, and its row")
        let gone = model(quieter.filter { $0.root.pid == 2 }) { $0.pinned = pinned }
        try check(gone.card?.phase == .ended && gone.card?.status == "Ended" && gone.verdict.total == "1",
                  "one that ended keeps its card, says so, and is not counted live")
        try check(model(busy).card == nil, "with no popover open and no streak there is no card")
        let still = model(busy) { $0.pinned = pinned; $0.streaks = [long]; $0.card = hold([long]) }
        try check(still.card?.phase == .working && still.card?.warns == true, "a pinned session still above one core keeps its warning")
    }

    private static func oneCardGoesToTheLongestStreakAndLeavesAfterAMinute() throws {
        let all = sessions([(1, "x", 150), (2, "y", 140), (3, "z", 3)])
        let nine = streak(all[0], minutes: 9), five = streak(all[1], minutes: 5)
        var card = AgentWarningCardHold()
        card.observe([five, nine], at: now)
        try check(card.held?.sessionID == all[0].id, "two sessions above one core: the card is the longer streak")
        // Their CPU swaps from sample to sample; a streak only grows, so the card does not.
        let swapped = sessions([(1, "x", 130), (2, "y", 190), (3, "z", 3)])
        card.observe([streak(all[0], minutes: 9.03), streak(all[1], minutes: 5.03)], at: now.addingTimeInterval(2))
        let page = model(swapped) { $0.streaks = [streak(all[0], minutes: 9.03), streak(all[1], minutes: 5.03)]; $0.card = card }
        try check(page.card?.session.label == "x", "the card keeps the longest streak while CPU values swap")
        try check(page.sessions.repos.filter { $0.aboveOneCore == 1 }.map(\.name).sorted() == ["y"],
                  "the other session says so on its row; the card's session is not counted again in its own")
        try check(card.held?.sessionID == all[0].id, "held by the longest, not the busiest now")
        // x's streak breaks: the card stays for 60 s.
        card.observe([streak(all[1], minutes: 5.1)], at: now.addingTimeInterval(4))
        try check(card.held?.sessionID == all[1].id, "when the longest breaks and another has 5 minutes, the card moves to it")
        var lone = AgentWarningCardHold()
        lone.observe([nine], at: now)
        lone.observe([], at: now.addingTimeInterval(2))
        try check(lone.held?.sessionID == all[0].id && lone.held?.seconds == 9 * 60, "one sample under a core does not take the card away")
        lone.observe([], at: now.addingTimeInterval(60))
        try check(lone.held != nil, "the card is still there 60 s after its streak broke")
        lone.observe([], at: now.addingTimeInterval(63))
        try check(lone.held == nil, "and gone after the minute")
        var again = AgentWarningCardHold()
        again.observe([nine], at: now)
        again.observe([], at: now.addingTimeInterval(2))
        again.observe([streak(all[0], minutes: 0.5)], at: now.addingTimeInterval(30))
        again.observe([], at: now.addingTimeInterval(80))
        try check(again.held?.sessionID == all[0].id, "a new streak by the same session within the minute keeps the card")
        let kept = model(all) { $0.card = brokenHold(all[0]) }
        // Held, so under one core now: it says how long the streak was, in the past, and its CPU figure no longer warns (audit U6, 2026-11-24).
        try check(kept.card?.status == "Was above one core for 9 min" && kept.card?.warns == true && kept.card?.cpuWarns == false,
                  "a held card keeps saying how long the streak was: \(String(describing: kept.card?.status))")
        try check(model(all) { $0.card = lone }.card == nil, "with the hold over there is no card")
        try check(model([all[1], all[2]]) { $0.card = brokenHold(all[0]) }.card == nil, "a held session that ended leaves no card to draw")
    }

    /// A hold whose session had 9 minutes above one core and dropped under a core 2 s ago.
    private static func brokenHold(_ session: AgentSession) -> AgentWarningCardHold {
        var hold = AgentWarningCardHold()
        hold.observe([streak(session, minutes: 9)], at: now)
        hold.observe([], at: now.addingTimeInterval(2))
        return hold
    }

    private static func landingsOpenTheCardOrTheRow() throws {
        let all = sessions([(1, "x", 150), (2, "y", 20)])
        let long = streak(all[0], minutes: 7)
        let page = model(all) { $0.streaks = [long]; $0.card = hold([long]) }
        try check(page.landing(for: .session(all[0].id, directory: all[0].directory)) == .session(all[0].id), "the card's session opens its own popover")
        try check(page.landing(for: .session(all[1].id, directory: all[1].directory)) == .repo(all[1].directory ?? ""),
                  "a working session that has no card opens its repo's row")
    }

    private static func theRepoPopoverListsEverySession() throws {
        let all = sessions([(1, "x", 80), (2, "x", 1), (3, "x", 0)])
        let row = try require(model(all).sessions.repos.first)
        let working = Set(row.workingSessions.map(\.id))
        try check(working == [all[0].id] && row.idleSessions.count == 2, "the row splits its sessions into working and idle")
        let popover = RepoPopoverModel.make(repo: "x", sessions: row.sessions, idle: row.idleSeconds, limit: nil, lowerBound: row.lowerBound, working: working)
        try check(popover.sessions.first?.quitSessionID == all[0].id && popover.sessions.first?.sessionID == nil && popover.sessions.first?.value.hasPrefix("80% CPU") == true,
                  "a working session is listed first with its CPU now and Quit…")
        try check(popover.sessions.dropFirst().allSatisfy { $0.sessionID != nil && $0.quitSessionID == nil }, "idle sessions follow, each with End…")
        try check(popover.subtitle == "1 working · 2 idle" && popover.actions.primary == .endAll(2) && PopoverAction.endAll(2).title == "End all 2 idle…",
                  "the main button ends the idle ones only")
        let busyOnly = RepoPopoverModel.make(repo: "x", sessions: [all[0]], idle: [:], limit: nil, working: [all[0].id])
        try check(busyOnly.actions.primary == nil && busyOnly.actions.menu == [.openFolder, .copyPath], "with nothing idle there is no End button")
    }

    private static func endNamesWhatItEndsAndSkipsWhatCoreRefuses() throws {
        let all = sessions([(1, "app", 0), (2, "app", 0), (3, "app", 0), (4, "app", 0)])
        guard let request = AgentsEnd.request(all, scope: .repo("app")) else { throw CheckFailure(message: "four sessions can be ended") }
        try check(request.title == "End 4 idle sessions in “app”?" && request.confirmLabel == "End 4 sessions" && !request.isDestructive,
                  "the dialog names how many and where")
        try check(request.message.contains("app, app (2), app (3) and 1 more") && request.message.contains("Unsaved work in them may be lost"),
                  "it names the sessions and the consequence")
        guard case .processes(let roots) = request.target else { throw CheckFailure(message: "End all carries the processes") }
        try check(roots.map(\.identity) == all.map(\.root), "each is bound to its root's PID and start time")
        try check(request.summary.contains("PIDs 1, 2, 3, 4"), "the in-flight marker names the PIDs")
        let one = AgentsEnd.request([all[0]], scope: .session)
        try check(one?.title == "End “app”?" && one?.message.contains("PID 1") == true, "one session is named and its PID given")
        try check(AgentsEnd.request(all, scope: .idle)?.title == "End 4 idle sessions?", "the Idle header's scope has no repo")
        let mixed = AgentSessions.make([row(1, cpu: 0), row(2, cpu: 0, refusal: .protected(name: "Dock"))], workingDirectories: [1: "/dev/a", 2: "/dev/b"])
        let skipping = AgentsEnd.request(mixed, scope: .idle)
        try check(skipping?.title == "End “a”?" && skipping?.message.contains("1 more cannot be ended") == true, "a refused root is left out, and the dialog says so")
        let refused = sessions([(1, "a", 0)], refusal: .systemProcess)
        try check(AgentsEnd.request(refused, scope: .session) == nil && AgentsEnd.request([], scope: .idle) == nil, "nothing endable, no button")
        let quit = AgentsEnd.quitRequest(all[0], kind: .force)
        try check(quit?.isDestructive == true && quit?.title == "Force Quit “app”?" && AgentsEnd.quitRequest(refused[0], kind: .graceful) == nil,
                  "Quit and Force Quit on a session name it, and never reach a refused one")
        let notice = ActionCopy.endAllNotice([.outcome(.exited), .outcome(.exited), .outcome(.identityChanged), .outcome(.alreadyExited)])
        try check(notice.tone == .warning && notice.text.hasPrefix("Ended 2 of 4 sessions.") && notice.text.contains("1 now belongs to a different process"),
                  "the outcome counts what left and what did not")
        try check(ActionCopy.endAllNotice([.outcome(.exited)]).tone == .success && ActionCopy.endAllNotice([.unknown]).tone == .unknown, "success and unknown tones")
    }

    /// A fake `processTerminate`: records each target once, answers per PID. Like core up to `8e5f65e`, whose session gate
    /// is held through the settle, a call that overlaps another is refused with `Busy`.
    @MainActor private final class EndRecorder {
        var calls: [FfiTerminateTarget] = []
        var results: [UInt32: FfiTerminateOutcome] = [:]
        private var settling = false
        var terminate: ActionState.Terminate { { target, _ in try await self.record(target) } }
        private func record(_ target: FfiTerminateTarget) async throws -> FfiTerminateOutcome {
            guard !settling else { throw FfiError.Busy }
            settling = true
            defer { settling = false }
            calls.append(target)
            try await Task.sleep(for: .milliseconds(20))
            return results[target.pid] ?? .exited
        }
    }

    private static func makeActions(_ recorder: EndRecorder) -> (ActionState, InFlightMarker, () -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-agents-checks-\(UUID().uuidString)")
        let marker = InFlightMarker(directory: directory)
        return (ActionState(terminate: recorder.terminate, quitApp: { _ in .exited }, marker: marker), marker, { try? FileManager.default.removeItem(at: directory) })
    }

    private static func endAllSendsOnePerProcessAndOneMistakeStopsNobody() async throws {
        let recorder = EndRecorder()
        recorder.results = [2: .identityChanged]
        let (actions, marker, cleanup) = makeActions(recorder)
        defer { cleanup() }
        let all = sessions([(1, "a", 0), (2, "b", 0), (3, "c", 0)])
        guard let request = AgentsEnd.request(all, scope: .idle) else { throw CheckFailure(message: "three sessions can be ended") }
        actions.request(request)
        try check(actions.pending?.id == request.id && recorder.calls.isEmpty, "End all opens a confirmation and sends nothing")
        guard let task = actions.confirm(request) else { throw CheckFailure(message: "a confirmed End all starts") }
        await task.value
        try check(Set(recorder.calls.map(\.pid)) == [1, 2, 3] && recorder.calls.count == 3, "each process is sent exactly once")
        try check(Set(recorder.calls.map(\.startTime)) == Set(all.map(\.root.startTime)), "each carries the start time it was shown with")
        try check(actions.notice?.text.hasPrefix("Ended 2 of 3 sessions.") == true && actions.notice?.tone == .warning, "one that changed identity does not stop the others")
        try check(marker.pending.isEmpty && !actions.isRunning, "the marker clears and the guard is released")
    }

    private static func endAllAsksFirstAndHonoursBusy() async throws {
        let recorder = EndRecorder()
        let (actions, marker, cleanup) = makeActions(recorder)
        defer { cleanup() }
        let all = sessions([(1, "a", 0), (2, "b", 0)])
        guard let request = AgentsEnd.request(all, scope: .idle) else { throw CheckFailure(message: "two sessions can be ended") }
        actions.request(request)
        actions.cancel()
        try check(actions.pending == nil && recorder.calls.isEmpty && marker.pending.isEmpty, "cancel sends nothing")
        try check(actions.confirm(request) == nil && recorder.calls.isEmpty, "a cancelled request cannot be confirmed later")
        let busy = UUID()
        try check(actions.beginTracked(busy, summary: "Cleanup"), "another action holds the guard")
        actions.request(request)
        try check(actions.pending == nil && actions.notice == ActionCopy.busy && recorder.calls.isEmpty, "a busy guard rejects End all, nothing queued")
        actions.endTracked(busy)
    }

    private static func process(_ pid: UInt32, cpu: Float) -> FfiProcessInfo { row(pid, cpu: cpu) }

    private static func actionsAreBoundToTheRootsPIDAndStartTime() async throws {
        let engine = ScriptedProcessEngine()
        await engine.setFolders([20: "/dev/tinysift", 30: "/dev/other"])
        let state = AppState(processEngine: engine)
        state.readsAgents = true
        state.statsRegions = [.agents]
        await engine.next(.success(ResourceHistoryTests.snapshot(1_000, [process(20, cpu: 0), process(30, cpu: 0)])))
        state.requestRefresh()
        await state.waitForRefresh()
        state.stop()
        guard let session = state.agentSessions.first(where: { $0.root.pid == 20 }) else { throw CheckFailure(message: "the sample holds the session") }
        state.performAgents(.quit, on: ProcessIdentity(pid: 20, startTime: session.root.startTime + 1))
        try check(state.actions.pending == nil, "a renumbered root never receives Quit")
        state.performAgents(.quit, on: ProcessIdentity(pid: 999, startTime: 1))
        try check(state.actions.pending == nil, "an ended root never receives Quit")
        state.performAgents(.quit, on: session.root)
        guard case .process(let target, .graceful)? = state.actions.pending?.target else { throw CheckFailure(message: "Quit asks about the root") }
        try check(target.identity == session.root, "Quit is bound to the root's PID and start time")
        state.actions.cancel()
        state.endIdleSessions([session.id, "claudeCode:777:1"], scope: .session)
        guard case .processes(let roots)? = state.actions.pending?.target else { throw CheckFailure(message: "End asks about the sessions") }
        try check(roots.map(\.pid) == [20], "an id that is no longer live is dropped from End")
        state.actions.cancel()
        state.endAllIdleSessions()
        guard case .processes(let every)? = state.actions.pending?.target else { throw CheckFailure(message: "the Idle header asks about every idle session") }
        try check(Set(every.map(\.pid)) == [20, 30], "the Idle header reaches every idle session")
    }

    // MARK: The detail panel (PO1, PO3, PO4, SP87)

    /// One session (root 1, `claude`) with a shell it started and a node the shell started, in `/dev/x`.
    private static func treeSession(refusal: FfiRefusal? = nil) -> (session: AgentSession, rows: [FfiProcessInfo]) {
        let rows = [row(1, cpu: 80, refusal: refusal), row(2, "zsh", parent: 1, cpu: 1), row(3, "node", parent: 2, cpu: 40)]
        return (AgentSessions.make(rows, workingDirectories: [1: "/dev/x"])[0], rows)
    }

    private static func panel(_ session: AgentSession, rows: [FfiProcessInfo], ended: Bool = false) -> AgentsDetailPanelModel {
        .session(session, ports: [3001], ended: ended, branch: nil, now: now,
                 limit: PopoverLimit(name: "Claude Code 5-hour", percentLeft: 7), parent: "zsh (59584)", live: ended ? [] : rows)
    }

    private static func theSessionPanelIsBoundToTheRootAndSaysEnded() throws {
        let (session, rows) = treeSession()
        let page = model([session]) { $0.streaks = [streak(session, minutes: 7)]; $0.card = hold([streak(session, minutes: 7)]) }
        // A Search landing on the card's session opens the session's panel; any other session opens its repo's.
        let target = try require(page.landing(for: .session(session.id, directory: session.directory)), "the card's session is a landing")
        let shown = panel(session, rows: rows)
        try check(target == shown.subject && shown.subject == .session(session.id) && shown.sessionIDs == [session.id], "the landing and the panel name the same session")
        try check(shown.bound == session.root && shown.title == "x" && shown.kind == "Claude Code · x" && shown.unit == "% CPU" && shown.figure == "121",
                  "the panel is bound to the root's PID plus start time and carries PO3's lead")
        try check(shown.limit?.text == "Claude Code 5-hour · 7% left" && shown.facts.contains { $0.label == "Parent" }, "the limit line and the facts stay")
        try check(shown.lines.map(\.pid) == [1, 2, 3] && shown.lines.map(\.depth) == [0, 1, 2], "every process of the tree is a line, indented by depth")
        try check(shown.lines[0].note == "the session" && shown.lines[0].actions.isEmpty, "the root line has no ⋯: the bar's Quit is its action")
        try check(shown.lines[2].actions == [.quit, .forceQuit, .copyPID] && shown.lines[2].figure == "40% · 100 MB", "a child offers Quit, Force Quit and Copy PID")
        try check(shown.quiet == [.openFolder, .copyPath] && shown.strong == [.forceQuit, .quit] && !shown.ended, "the bar offers Open folder, Copy path, Force Quit and Quit")
        let ended = panel(session, rows: rows, ended: true)
        try check(ended.ended && ended.quiet.isEmpty && ended.strong.isEmpty && ended.lines.allSatisfy { $0.actions.isEmpty },
                  "a session that ended says so and offers nothing")
        let refused = treeSession(refusal: .systemProcess)
        try check(panel(refused.session, rows: refused.rows).strong.isEmpty, "a root core refuses has no Quit or Force Quit")
    }

    private static func thePanelsActionsAskAndReachOneSessionOnly() async throws {
        let engine = ScriptedProcessEngine()
        await engine.setFolders([20: "/dev/tinysift", 30: "/dev/tinysift", 40: "/dev/tinysift"])
        let state = AppState(processEngine: engine)
        state.readsAgents = true
        state.statsRegions = [.agents]
        await engine.next(.success(ResourceHistoryTests.snapshot(1_000, [row(20, cpu: 80), row(21, "node", parent: 20, cpu: 3), row(30, cpu: 0), row(40, cpu: 0)])))
        state.requestRefresh()
        await state.waitForRefresh()
        state.stop()
        let live = state.agentSessions
        let working = try require(live.first(where: { $0.root.pid == 20 }), "the working session is in the sample")
        let page = model(live) { $0.idle = AgentIdleTracker() }
        let shown = AgentsDetailPanelModel.session(working, ports: [], ended: false, branch: nil, now: now, limit: nil, parent: nil, live: state.processes)
        // Quit and Force Quit on the panel ask about this session's root alone, and send nothing.
        AgentsDetailActions.perform(.quit, panel: shown, state: state)
        guard case .process(let quit, .graceful)? = state.actions.pending?.target else { throw CheckFailure(message: "Quit asks about the root") }
        try check(quit.identity == working.root && state.actions.running == nil, "Quit is bound to the root's PID plus start time and only asks")
        state.actions.cancel()
        AgentsDetailActions.perform(.forceQuit, panel: shown, state: state)
        guard case .process(let force, .force)? = state.actions.pending?.target else { throw CheckFailure(message: "Force Quit asks about the root") }
        try check(force.identity == working.root, "Force Quit is bound to the same root")
        state.actions.cancel()
        // A line reaches its own PID: the node the session started.
        let child = try require(shown.lines.first(where: { $0.pid == 21 }), "the node is a line")
        AgentsDetailActions.perform(.quit, line: child, panel: shown, state: state)
        guard case .process(let node, .graceful)? = state.actions.pending?.target else { throw CheckFailure(message: "a line asks about its PID") }
        try check(node.pid == 21, "a line's Quit reaches that process only")
        state.actions.cancel()
        // A panel for a root that was renumbered (same PID, another start time) receives nothing.
        let stale = AgentSession(id: working.id, tool: working.tool, root: ProcessIdentity(pid: 20, startTime: working.root.startTime + 1), folder: working.folder,
                                 directory: working.directory, label: working.label, usage: working.usage)
        AgentsDetailActions.perform(.quit, panel: AgentsDetailPanelModel.session(stale, ports: [], ended: false, branch: nil, now: now, limit: nil, parent: nil, live: []),
                                    state: state)
        try check(state.actions.pending == nil, "a renumbered root never receives Quit through the panel")
        // The repo's panel: End all reaches the idle sessions, never the working one; a line's End reaches its session only.
        let row = try require(page.sessions.repos.first, "one repo holds the three sessions")
        let repo = AgentsDetailPanelModel.repo(row, limit: nil)
        try check(repo.subject == .repo(row.id) && repo.bound == nil && repo.linesNoun == "Sessions" && repo.lines.count == 3, "the repo's panel lists its sessions")
        try check(repo.strong == [.endAll(2)] && repo.quiet == [.openFolder, .copyPath], "End all N idle and the folder actions")
        AgentsDetailActions.perform(.endAll(2), panel: repo, state: state)
        guard case .processes(let roots)? = state.actions.pending?.target else { throw CheckFailure(message: "End all asks about the idle sessions") }
        try check(Set(roots.map(\.pid)) == [30, 40] && state.actions.running == nil, "End all asks once for the idle sessions and leaves the working one out")
        state.actions.cancel()
        let idleLine = try require(repo.lines.first(where: { $0.pid == 30 }), "an idle session has a line")
        try check(idleLine.actions == [.end] && repo.lines.first(where: { $0.pid == 20 })?.actions == [.quit], "idle lines offer End, the working one Quit")
        try check(Set(repo.lines.map(\.identity)) == Set(row.sessions.map(\.root)) && repo.lines.allSatisfy { $0.pid == $0.identity.pid },
                  "each line carries its own session's root, not one paired by position")
        AgentsDetailActions.perform(.end, line: idleLine, panel: repo, state: state)
        guard case .processes(let one)? = state.actions.pending?.target else { throw CheckFailure(message: "End on a line asks about its session") }
        try check(one.map(\.pid) == [30], "End on a line reaches that session only")
        state.actions.cancel()
        // Opening binds the panel's PID reads to the session's processes; closing (× or Esc) drops them.
        state.openDetailPanel(bound: working.root)
        try check(state.detailBound == working.root && Set(state.detailMembers.map(\.pid)) == [20, 21], "the panel reads the session's processes")
        state.closeDetailPanel()
        try check(state.detailBound == nil && state.detailMembers.isEmpty && state.detailReads.isEmpty, "closing clears the binding and the reads")
    }

    /// A child the session spawned since the last list read is among the panel's PIDs as soon as the next list is read, not one read later.
    private static func aSessionPanelReadsThisListsProcesses() async throws {
        let engine = ScriptedProcessEngine()
        await engine.setFolders([20: "/dev/tinysift"])
        let state = AppState(processEngine: engine)
        state.readsAgents = true
        state.statsRegions = [.agents]
        await engine.next(.success(ResourceHistoryTests.snapshot(1_000, [row(20, cpu: 80)])))
        state.requestRefresh()
        await state.waitForRefresh()
        let session = try require(state.agentSessions.first { $0.root.pid == 20 }, "the session is in the sample")
        state.openDetailPanel(bound: session.root)
        await state.waitForRefresh()
        try check(state.detailMembers.map(\.pid) == [20], "the panel starts on the session's one process")
        await engine.next(.success(ResourceHistoryTests.snapshot(1_025, [row(20, cpu: 80), row(21, "node", parent: 20, cpu: 3)])))
        state.requestRefresh()
        await state.waitForRefresh()
        try check(Set(state.detailMembers.map(\.pid)) == [20, 21], "a child spawned since the last list read is read after one list read")
        state.stop()
    }

    private static func theOffPathKeepsTheOldAgentsPage() async throws {
        let release = AppState()
        release.statsRegions = []
        try check(release.statsPage(for: .agents) == nil, "with every region off Agents routes to its 0.5.1 page")
        let others = AppState()
        others.statsRegions = [.overview, .cpu, .ram, .search]
        others.screen = .agents
        try check(others.newStatsPage == nil, "another region on does not turn the Agents board on")
        let on = AppState()
        on.statsRegions = [.agents]
        on.screen = .agents
        try check(on.newStatsPage == .agents && on.statsPage(for: .cpu) == nil, "only the Agents region routes the board, and only on Agents")
        // Alerts read limits whatever is on screen (UG-A4) and are on in every build since 0.10.0; off, the regions alone decide.
        release.alertsOn = false
        release.startStatsBackground()
        try check(release.statsFacts.limitsTask == nil, "with Alerts off and every region off no limits read starts")
        func run(regions: Set<StatsRegion>, popoverOnly: Bool = false) async -> AppState {
            let engine = ScriptedProcessEngine()
            await engine.setFolders([20: "/dev/tinysift"])
            let state = AppState(processEngine: engine)
            state.readsAgents = true
            state.statsRegions = regions
            if popoverOnly {
                state.visible = false
                state.popoverOpen = true
            }
            // Busy once at 20%, then quiet: the minute's average (20, 10.5, 7.3, 5.8, 4.8) falls under 5% at the fifth tick.
            for tick in 0..<6 {
                await engine.next(.success(ResourceHistoryTests.snapshot(UInt64(1_000 + tick * 2), [process(20, cpu: tick == 0 ? 20 : 1)])))
                state.requestRefresh()
                await state.waitForRefresh()
            }
            state.popoverOpen = false
            state.stop()
            return state
        }
        let agents = await run(regions: [.agents])
        let id = agents.agentSessions.first?.id ?? ""
        try check(agents.statsFacts.idle.span(id)?.exact == true, "with Agents on, a session seen going idle is timed")
        let off = await run(regions: [])
        try check(off.statsFacts.idle.span(off.agentSessions.first?.id ?? "") == nil && off.statsFacts.ended.entries.isEmpty, "with every region off nothing is kept")
        let overview = await run(regions: [.overview])
        try check(overview.statsFacts.idle.span(overview.agentSessions.first?.id ?? "") == nil, "Overview does not time idle sessions")
        let popover = await run(regions: [], popoverOnly: true)
        try check(popover.statsFacts.idle.span(popover.agentSessions.first?.id ?? "")?.exact == true && popover.statsFacts.overCore.streaks.isEmpty,
                  "the popover's own samples time idle sessions, since its Agents page shows them (PG3), and add no time above one core")
    }

    // MARK: Panel lifecycle and silent no-ops

    private static func sampledState(_ rows: [FfiProcessInfo]) async throws -> AppState {
        let engine = ScriptedProcessEngine()
        await engine.setFolders(Dictionary(uniqueKeysWithValues: rows.filter { $0.parentPid == 0 }.map { ($0.pid, "/dev/p\($0.pid)") }))
        let state = AppState(processEngine: engine)
        state.readsAgents = true
        state.statsRegions = [.agents]
        await engine.next(.success(ResourceHistoryTests.snapshot(1_000, rows)))
        state.requestRefresh()
        await state.waitForRefresh()
        state.stop()
        return state
    }

    /// Agents opens a session root; another page opens the same root; Agents' close (carrying its own, older token) leaves that panel.
    private static func aCloseFromAPageThatLeftLeavesTheNextPagesPanel() async throws {
        let state = try await sampledState([row(20, cpu: 80)])
        let session = try require(state.agentSessions.first, "the session is in the sample")
        let agents = state.openDetailPanel(bound: session.root)
        let other = state.openDetailPanel(bound: session.root)
        state.closeDetailPanel(owner: agents)
        try check(state.detailBound == session.root, "a close with a stale token leaves the other page's panel bound")
        state.closeDetailPanel(owner: nil)
        try check(state.detailBound == session.root, "a close with no token leaves it too")
        state.closeDetailPanel(owner: other)
        try check(state.detailBound == nil && state.detailOwner == nil, "the owner's own token closes it")
    }

    private static func landingsWaitForACurrentSample() throws {
        let live = sessions([(1, "x", 1)])
        let id = live[0].id
        let repo = try require(model(live).sessions.repos.first, "a repo row")
        let waiting = model(nil)
        try check(waiting.waiting && waiting.step(for: AgentsOpening.session(id), sessions: []) == .wait
                  && waiting.step(for: AgentsOpening.repo(repo.id), sessions: []) == .wait
                  && waiting.step(for: StatsOpenRequest.Item.session(id, directory: nil)) == .wait,
                  "a landing arriving while the board waits is kept, not decided")
        let current = model(live)
        try check(current.step(for: AgentsOpening.session(id), sessions: live) == .open(.repo(repo.id)), "after the next current sample a session landing opens its repo")
        try check(current.step(for: AgentsOpening.repo(repo.id), sessions: live) == .open(.repo(repo.id)), "a repo landing opens its row")
        try check(current.step(for: AgentsOpening.repo("nope"), sessions: live) == .drop && current.step(for: AgentsOpening.session("gone"), sessions: live) == .drop
                  && current.step(for: AgentsOpening.limits, sessions: live) == .drop, "what the page does not show is dropped, not kept")
        try check(current.step(for: StatsOpenRequest.Item.session(id, directory: nil)) == .open(.repo(repo.id)), "a search landing opens it too")
    }

    private static func aWaitingBoardKeepsItsPanelAndNeverClosesIt() throws {
        let live = sessions([(1, "x", 1)])
        let panel = AgentsDetailPanelModel.session(live[0], ports: [], ended: false, branch: nil, now: now, limit: nil, parent: nil, live: [])
        let keep = AgentsPanelKeep()
        try check(keep.shown(fresh: panel, waiting: false) == panel, "a current board shows the fresh panel")
        try check(keep.shown(fresh: nil, waiting: true) == panel, "a waiting board keeps the last panel, no flicker")
        try check(!AgentsPanelKeep.closes(open: .session(live[0].id), shown: nil, waiting: true), "a waiting board never closes the panel")
        try check(AgentsPanelKeep.closes(open: .session(live[0].id), shown: nil, waiting: false), "a current board with nothing to show does")
        try check(!AgentsPanelKeep.closes(open: nil, shown: nil, waiting: false), "nothing open, nothing to close")
        keep.reset()
        try check(keep.shown(fresh: nil, waiting: true) == nil, "another open or a close drops the kept panel")
    }

    private static func aSessionOfAToolSwitchedOffClosesItsPanel() throws {
        let live = sessions([(1, "x", 1)])
        let tool = live[0].tool
        let others = Set(AgentTool.allCases).subtracting([tool])
        try check(model(live) { $0.pinned = live[0]; $0.tools = Set(AgentTool.allCases) }.card?.id == live[0].id, "with its tool on the pinned session keeps its card")
        try check(model(live) { $0.pinned = live[0]; $0.tools = others }.card == nil, "with its tool switched off the pinned card is gone, so the panel closes")
        try check(model(nil) { $0.pinned = live[0] }.card == nil, "and a waiting board shows no card")
    }

    private static func anEndThatResolvesToNothingSaysSo() async throws {
        let state = try await sampledState([row(20, cpu: 0), row(30, cpu: 90)])
        let idle = try require(state.agentSessions.first { $0.root.pid == 20 }, "the idle session")
        let busy = try require(state.agentSessions.first { $0.root.pid == 30 }, "the busy session")
        state.endIdleSessions([busy.id], scope: .session)
        try check(state.actions.pending == nil && state.actions.notice?.text == "It is working again. Nothing was sent.", "End on a session busy again says so")
        state.endIdleSessions(["gone"], scope: .repo("x"))
        try check(state.actions.notice?.text == "That session is gone. Nothing was sent.", "End on a gone session says so")
        state.performAgents(.quit, on: ProcessIdentity(pid: 99, startTime: 99))
        try check(state.actions.notice?.text == "That session is gone. Nothing was sent.", "a Quit on a session that just ended says so")
        state.endIdleSessions([idle.id, busy.id, "gone"], scope: .repo("x"))
        guard let request = state.actions.pending else { throw CheckFailure(message: "the idle one is still asked about") }
        try check(request.message.contains("2 more are busy again or gone"), "the dialog says what was dropped")
        state.actions.cancel()
    }
}
