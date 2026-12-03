import Foundation
import TinyEngine

/// The run-out alert (UG-A2, UG-A3, UG-A8; AC-A2, AC-A3, AC-A7) on a fake clock and a fake
/// notifier: its own rule, stricter than the window's forecast; one notice per window per episode; an episode kept across a relaunch;
/// a click opening Agents with the window closed; and the window's forecast showing only when running out before reset.
@MainActor enum RunOutAlertTests {
    static func run() async throws {
        try theRuleNeedsTwentyMinutesAndFifteenMinutesOfLead()
        try aOnePointStepAfterThreeMinutesPostsNothing()
        try aWeeklyWindowWithIdleNightsPostsAtMostOnce()
        try aFlipBackUnderTenMinutesIsTheSameEpisode()
        try theNextPeriodIsANewEpisode()
        try await aRelaunchDoesNotRepostTheSameEpisode()
        try await withTheWindowClosedAndAgentsOffOneNoticeOpensAgents()
        try theWindowsForecastShowsOnlyBeforeReset()
        print("PASS: 8 run-out alert checks (20 minutes of readings and 15 minutes of lead, a 1-point step after 3 minutes posts nothing, a weekly window with idle nights posts at most once, a flip back under 10 minutes is the same episode, the next period is a new one, a relaunch keeps the episode, with the window closed and Agents off one notice opens Agents, the window's forecast shows only before reset)")
    }

    private static let base = Date(timeIntervalSince1970: 1_800_000_000)
    private static let tick = MachineRecord.sampleInterval
    private static let minute: TimeInterval = 60
    private static let hour: TimeInterval = 3_600
    private static let day: TimeInterval = 24 * hour

    private static func reading(_ tool: AgentTool = .codex, minutes: Int = 300, used: Double, at: Date, resets: Date) -> AgentLimitReading {
        AgentLimitReading(tool: tool, windows: [.init(minutes: minutes, usedPercent: used, resetsAt: resets)], readAt: at)
    }

    private static func points(_ pairs: [(TimeInterval, Double)]) -> [LimitPoint] {
        pairs.map { LimitPoint(at: base + $0.0, used: $0.1) }
    }

    /// The record's ticks from `start` to `end`: each tick first takes the readings the tools wrote by then, then the alerts look.
    private static func drive(from start: Date, to end: Date, readings: (Date) -> [AgentLimitReading],
                              history: inout LimitHistory, episodes: inout AlertEpisodes) -> [(Date, AlertNotice)] {
        var posted: [(Date, AlertNotice)] = []
        var now = start
        while now <= end {
            history.record(readings(now))
            let limits = history.alertLimits(tools: AgentTool.all, at: now)
            posted += episodes.evaluate(AlertReadings(limits: limits), on: [.limitRunOut], levels: [:], at: now).map { (now, $0) }
            now += tick
        }
        return posted
    }

    /// UG-A3: under 20 minutes of readings nothing is known; a run-out less than 15 minutes before the reset is not one; flat use and a
    /// window past its reset will not run out; a spent limit is the low-limit alert's.
    private static func theRuleNeedsTwentyMinutesAndFifteenMinutesOfLead() throws {
        let resets = base + 5 * hour
        try check(RunOutRule.forecast(points([(0, 10), (19 * minute, 40)]), resetsAt: resets, at: base + 19 * minute) == .unknown,
                  "19 minutes of readings is not enough")
        guard case .runsOut(let early) = RunOutRule.forecast(points([(0, 10), (20 * minute, 40)]), resetsAt: resets, at: base + 20 * minute) else {
            throw CheckFailure(message: "20 minutes of readings at 90% an hour projects a run-out")
        }
        try check(abs(early.runsOutAt.timeIntervalSince(base + 60 * minute)) < 1 && early.resetsAt == resets, "40% at 90%/h is out 40 minutes later")
        let lead = RunOutRule.minimumLead
        try check(RunOutRule.forecast(points([(0, 10), (20 * minute, 40)]), resetsAt: base + 60 * minute + lead - 1, at: base + 20 * minute) == .wontRunOut,
                  "a run-out under 15 minutes before the reset is not one")
        try check(RunOutRule.forecast(points([(0, 10), (20 * minute, 40)]), resetsAt: base + 60 * minute + lead, at: base + 20 * minute) != .wontRunOut,
                  "15 minutes before the reset is one")
        try check(RunOutRule.forecast(points([(0, 40), (30 * minute, 40)]), resetsAt: resets, at: base + 30 * minute) == .wontRunOut, "flat use will not run out")
        try check(RunOutRule.forecast(points([(0, 10), (30 * minute, 40)]), resetsAt: resets, at: resets) == .wontRunOut, "a window at its reset will not")
        try check(RunOutRule.forecast(points([(0, 10), (30 * minute, 100)]), resetsAt: resets, at: base + 30 * minute) == .unknown, "a spent limit is not projected")
        // Time without a reading is time without use: an hour later with nothing new, 90%/h has slowed to 30%/h, out after the reset.
        try check(RunOutRule.forecast(points([(0, 10), (20 * minute, 40)]), resetsAt: base + 2 * hour, at: base + 80 * minute) == .wontRunOut,
                  "an hour without a reading slows the pace")
    }

    /// AC-A3: a 1-point step 3 minutes into a window, which the window's 60-second forecast projects, posts nothing; nor does the same
    /// use held flat for the next hour.
    private static func aOnePointStepAfterThreeMinutesPostsNothing() throws {
        let resets = base + 4 * hour
        var history = LimitHistory()
        var episodes = AlertEpisodes()
        let posted = drive(from: base, to: base + hour, readings: { now in
            let elapsed = now.timeIntervalSince(base)
            guard elapsed.truncatingRemainder(dividingBy: 3 * minute) == 0 else { return [] }
            return [reading(used: elapsed == 0 ? 40 : 41, at: now, resets: resets)]
        }, history: &history, episodes: &episodes)
        var screen = LimitHistory()
        screen.record([reading(used: 40, at: base, resets: resets), reading(used: 41, at: base + 3 * minute, resets: resets)])
        try check(screen.runOut(LimitWindowID(tool: .codex, minutes: 300), at: base + 3 * minute) != nil,
                  "the window's forecast does project the step (UG-A8 keeps it)")
        try check(posted.isEmpty, "the alert posts nothing, got \(posted.map(\.1.body))")
    }

    /// AC-A3: a weekly window used 9 hours a day with idle nights. Using 20% a day it runs out on the fifth day: one notice the first
    /// morning, kept through every night. Using 10% a day it never runs out: the first morning's pace may notice once, never again.
    private static func aWeeklyWindowWithIdleNightsPostsAtMostOnce() throws {
        let resets = base + 7 * day
        for (perDay, expected) in [(20.0, 1...1), (10.0, 0...1)] {
            var history = LimitHistory()
            var episodes = AlertEpisodes()
            let posted = drive(from: base, to: base + 4 * day, readings: { now in
                let elapsed = now.timeIntervalSince(base)
                let dayIndex = (elapsed / day).rounded(.down)
                let intoDay = elapsed - dayIndex * day
                guard intoDay.truncatingRemainder(dividingBy: 3 * minute) == 0, intoDay <= 9 * hour else { return [] }
                return [reading(minutes: 10_080, used: perDay * (dayIndex + intoDay / (9 * hour)), at: now, resets: resets)]
            }, history: &history, episodes: &episodes)
            try check(expected.contains(posted.count), "\(Int(perDay))% a day: \(expected) notices, got \(posted.map { ($0.0.timeIntervalSince(base) / hour, $0.1.body) })")
            if perDay == 20 {
                try check(posted.first.map { $0.0 < base + hour } == true, "the first notice comes the first morning")
                try check(episodes.runOutsFired.map(\.minutes) == [10_080], "the episode is still on after three idle nights")
            }
        }
    }

    private static func limitReadings(_ forecast: RunOutForecast, resets: Date) -> AlertReadings {
        AlertReadings(limits: [.init(tool: .claudeCode, minutes: 300, usedPercent: 50, resetsAt: resets, forecast: forecast)])
    }

    /// AC-A3, UG-A3: once a window has fired, "won't run out" for under 10 minutes and back is the same episode; 10 minutes of it end the
    /// episode, and the next projection notifies again. An unknown forecast changes nothing. The notice says when (UG-A2).
    private static func aFlipBackUnderTenMinutesIsTheSameEpisode() throws {
        let resets = base + 3 * hour
        let runOut = RunOutForecast.runsOut(LimitRunOut(runsOutAt: base + 2 * hour, resetsAt: resets))
        var episodes = AlertEpisodes()
        var now = base
        func step(_ forecast: RunOutForecast, for seconds: TimeInterval) -> [AlertNotice] {
            var notices: [AlertNotice] = []
            let end = now + seconds
            while now < end {
                notices += episodes.evaluate(limitReadings(forecast, resets: resets), on: [.limitRunOut], levels: [:], at: now)
                now += tick
            }
            return notices
        }
        let first = step(runOut, for: minute)
        try check(first.map(\.id) == ["limitRunOut.claudeCode.300"], "a projection notifies once, got \(first.map(\.id))")
        let clock = { OverviewLimit.clock($0, now: base) }
        try check(first.first?.title == "Agent limit runs out before reset"
                  && first.first?.body == "Claude Code 5-hour runs out ~\(clock(base + 2 * hour)), resets \(clock(resets))",
                  "title and body per UG-A2, got \(String(describing: first.first))")
        try check(step(.wontRunOut, for: 9 * minute + 50).isEmpty && step(.unknown, for: 5 * minute).isEmpty && step(runOut, for: minute).isEmpty,
                  "under 10 minutes of won't run out, and unknown, keep the episode")
        try check(episodes.runOutsFired.count == 1, "the episode is still fired")
        try check(step(.wontRunOut, for: 10 * minute + tick).isEmpty && episodes.runOutsFired.isEmpty, "10 minutes of won't run out end it")
        try check(step(runOut, for: minute).count == 1, "the next projection is a new episode")
        try check(episodes.evaluate(limitReadings(runOut, resets: resets), on: [], levels: [:], at: now).isEmpty && episodes.runOutsFired.isEmpty,
                  "switched off: nothing, and the episode is forgotten")
    }

    /// UG-A3: a fired window's next period starts over, so its own projection notifies without waiting 10 minutes.
    private static func theNextPeriodIsANewEpisode() throws {
        let resets = base + hour
        var episodes = AlertEpisodes()
        let firstPeriod = RunOutForecast.runsOut(LimitRunOut(runsOutAt: base + 30 * minute, resetsAt: resets))
        try check(episodes.evaluate(limitReadings(firstPeriod, resets: resets), on: [.limitRunOut], levels: [:], at: base).count == 1, "the first period fires")
        let next = resets + 5 * hour
        let secondPeriod = RunOutForecast.runsOut(LimitRunOut(runsOutAt: resets + 2 * hour, resetsAt: next))
        let notices = episodes.evaluate(limitReadings(secondPeriod, resets: next), on: [.limitRunOut], levels: [:], at: resets + 30 * minute)
        try check(notices.count == 1 && episodes.runOutsFired.map(\.resetsAt) == [next], "the next period fires on its own")
    }

    /// AC-A3: a fired episode survives a relaunch, also through the first ticks before the limits are read and the 20 minutes before
    /// the rebuilt history projects again, so the same episode never posts twice. An episode whose window reset meanwhile is gone.
    /// Kept in the defaults until its window resets, because the history itself is in memory only.
    private static func aRelaunchDoesNotRepostTheSameEpisode() async throws {
        let name = "tinysift-run-out-check-" + UUID().uuidString
        let defaults = try require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        let store = RunOutEpisodeStore(defaults: defaults)
        let resets = base + 3 * hour
        let runOut = limitReadings(.runsOut(LimitRunOut(runsOutAt: base + 2 * hour, resetsAt: resets)), resets: resets)

        let before = FakeNotifier(status: .allowed)
        let first = AlertMonitor(settings: settings, notifier: before, runOutStore: store)
        await first.evaluate(runOut, at: base)
        try check(before.posted.map(\.kind) == [.limitRunOut] && store.load(at: base).count == 1, "the episode posts once and is kept")

        let after = FakeNotifier(status: .allowed)
        let relaunched = AlertMonitor(settings: settings, notifier: after, runOutStore: store)
        var now = base + 2 * minute
        await relaunched.evaluate(AlertReadings(), at: now)
        try check(relaunched.runOutsFired.count == 1, "before the first limits read the episode is still fired")
        for _ in 0..<120 {
            now += tick
            await relaunched.evaluate(limitReadings(.unknown, resets: resets), at: now)
        }
        for _ in 0..<30 {
            now += tick
            await relaunched.evaluate(runOut, at: now)
        }
        try check(after.posted.isEmpty && relaunched.runOutsFired.count == 1, "the same episode is not posted again, got \(after.posted.map(\.body))")

        let later = AlertMonitor(settings: settings, notifier: FakeNotifier(status: .allowed), runOutStore: store)
        await later.evaluate(AlertReadings(), at: resets + minute)
        try check(later.runOutsFired.isEmpty && store.load(at: resets + minute).isEmpty, "after its window reset the episode is gone")
    }

    /// AC-A2, UG-A4, UG-A7, FU71: the window closed, the Agents region off and only the run-out alert on, the limits are still read; a
    /// projected run-out posts one notification; the Agents dot's warning holds while the episode does; a click opens Agents.
    private static func withTheWindowClosedAndAgentsOffOneNoticeOpensAgents() async throws {
        let name = "tinysift-run-out-state-" + UUID().uuidString
        let defaults = try require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        let state = AppState(processEngine: ScriptedProcessEngine(), cleanDefaults: defaults, settings: settings)
        defer { state.stop() }
        state.visible = false
        state.statsRegions = []
        state.alertsOn = true
        settings.alertsNotifying = [.limitRunOut]
        try check(state.readsLimitsInBackground, "the run-out alert reads the limits with Agents off")

        let notifier = FakeNotifier(status: .allowed)
        let alerts = AlertMonitor(settings: settings, notifier: notifier)
        alerts.onOpen = { state.openAlertPage($0.page) }
        state.alerts = alerts
        let resets = base + 5 * hour
        state.statsFacts.limits.observe(stride(from: 0.0, through: 30, by: 3).map {
            reading(used: 10 + $0 * 2 / 3, at: base + $0 * minute, resets: resets)
        })
        var now = base + 30 * minute
        for _ in 0..<90 {
            await alerts.evaluate(state.alertReadings(usage: nil, disk: nil, at: now), at: now)
            now += tick
        }
        try check(notifier.posted.count == 1 && notifier.posted.first?.kind == .limitRunOut
                  && notifier.posted.first?.body.hasPrefix("Codex 5-hour runs out ~") == true,
                  "one notification, got \(notifier.posted.map(\.body))")
        try check(state.firedRunOuts == [AttentionRunOut(tool: .codex, window: "5-hour")], "the fired episode reaches the alert count")
        let warnings = state.activeWarnings(now: now, locked: false)
        try check(warnings.all.contains { $0.condition == .runOut(.codex, window: "5-hour") && $0.page == .agents && $0.severity == .warning },
                  "the Agents page carries an amber warning while the episode holds (FU71)")
        settings.agentToolsOn = [.claudeCode]
        try check(state.firedRunOuts.isEmpty, "a tool switched off has no run-out warning")
        settings.agentToolsOn = AgentTool.all
        guard let notice = notifier.posted.first else { return }
        state.screen = .overview
        notifier.click(notice)
        try check(state.screen == .agents && state.agentsOpening == .limits, "a click opens Agents on its limits, got \(state.screen)")
    }

    /// AC-A7, UG-A8, FU74: the window's card draws `Out ~… · resets …` only when the window
    /// is projected to run out before it resets, and `Resets …` otherwise.
    private static func theWindowsForecastShowsOnlyBeforeReset() throws {
        let now = base
        func card(resetsIn: TimeInterval) -> AgentsLimitCardModel? {
            let resets = now + resetsIn
            var history = LimitHistory()
            history.record([reading(.claudeCode, used: 40.5, at: now - hour, resets: resets), reading(.claudeCode, used: 93, at: now, resets: resets)])
            var window = AgentLimitWindow(label: "5-hour", percentLeft: 7, resetsIn: "28m")
            window.resetsAt = resets
            var inputs = AgentsBoardInputs(sessions: [], now: now, locale: Locale(identifier: "en_GB"))
            inputs.limits = [AgentLimitTile(tool: .claudeCode, windows: [window])]
            inputs.history = history
            return AgentsBoardModel(inputs).limits.first?.card
        }
        // 52.5% an hour with 7% left is out in 8 minutes.
        let before = card(resetsIn: 28 * minute)
        try check(before?.say.hasPrefix("Out ~") == true && before?.say.contains(" · resets ") == true,
                  "out before the reset shows the forecast, got \(String(describing: before?.say))")
        let after = card(resetsIn: 5 * minute)
        try check(after?.runOut == nil && after?.say.hasPrefix("Resets ") == true,
                  "a reset before the run-out shows the reset only, got \(String(describing: after?.say))")
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw CheckFailure(message: "a run-out fixture has no value") }
        return value
    }
}
