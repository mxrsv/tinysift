import Foundation
import TinyEngine

/// Settings › Alerts (AL1–AL8; UG-A1, UG-A4–UG-A7)
/// over a fake notifier: the store's defaults, one notification per episode, permission asked only when the user acts, a click opening
/// the alert's page, and the background reads following the switches instead of the pages on screen.
@MainActor enum AlertsTests {
    static func run() async throws {
        try theStoreKeepsSwitchesAndLevels()
        try oneNotificationPerEpisode()
        try cpuWaitsFiveMinutesAndAGapRestartsTheClock()
        try limitsAlertPerWindowAndOnlyForToolsOn()
        try await permissionIsAskedOnlyWhenTheUserActs()
        try await aNoticeWithoutPermissionWaitsForTurnOn()
        try await aClickOpensTheAlertsPage()
        try await backgroundReadsFollowTheSwitches()
        try await theReadingsTakeOnlyToolsThatAreOn()
        print("PASS: 9 alert checks (store defaults and ranges, one notice per episode with 10 minutes of normal, CPU after 5 minutes and a gap restarts it, a limit per window and only for tools on, permission asked only on a switch or Turn on, a notice without permission waits, a click opens its page, limits and heat are read for the alerts with every region off, readings skip tools that are off)")
    }

    private static let base = Date(timeIntervalSince1970: 1_800_000_000)

    private static func suite() -> (AppSettings, () -> Void) {
        let (settings, _, cleanup) = store()
        return (settings, cleanup)
    }

    /// A settings store and Clean's defaults in one throwaway suite, so a state made over them never touches the standard defaults.
    private static func store() -> (AppSettings, UserDefaults, () -> Void) {
        let name = "tinysift-alerts-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        return (AppSettings(defaults: defaults), defaults, { defaults.removePersistentDomain(forName: name) })
    }

    private static func makeState(_ settings: AppSettings, _ defaults: UserDefaults) -> AppState {
        AppState(processEngine: ScriptedProcessEngine(), cleanDefaults: defaults, settings: settings)
    }

    private static func disk(_ usedPercent: Double) -> AlertReadings {
        AlertReadings(diskUsed: UInt64(usedPercent * 10_000_000_000), diskTotal: 1_000_000_000_000)
    }

    /// AL1, SW3, SW4, UG-A2: disk, limit and run-out notify by default, the rest do not; levels start at 95, 10 and 90 and keep to their ranges; Reset
    /// returns both.
    private static func theStoreKeepsSwitchesAndLevels() throws {
        let (settings, cleanup) = suite()
        defer { cleanup() }
        try check(settings.alertsNotifying == [.diskFull, .limitLow, .limitRunOut, .scheduledScan], "disk, limit, run-out and the scheduled scan start on, got \(settings.alertsNotifying)")
        try check(settings.alertLevels == [.diskFull: 95, .limitLow: 10, .cpuMaxed: 90, .scheduledScan: 5], "the levels start at AL1's, got \(settings.alertLevels)")
        try check(AlertKind.allCases.map(\.title) == ["Startup disk almost full", "Agent limit running low", "CPU maxed out for 5 minutes",
                                                      "Memory pressure critical", "Mac is hot and slowing down", "Agent limit runs out before reset",
                                                      "Scheduled scan found space"],
                  "the rows are AL1's without the above-one-core row (FU30), the run-out row after them (UG-A2) and the scheduled scan last (CA2)")
        settings.alertsNotifying = [.cpuMaxed]
        settings.alertLevels = [.diskFull: 200, .limitLow: 0, .cpuMaxed: 80, .hot: 3, .scheduledScan: 500]
        try check(settings.alertsNotifying == [.cpuMaxed], "a switch change is kept")
        try check(settings.alertLevels == [.diskFull: 99, .limitLow: 1, .cpuMaxed: 80, .scheduledScan: 100], "a level outside its range keeps to it; an alert without a level has none")
        settings.reset()
        try check(settings.alertsNotifying == [.diskFull, .limitLow, .limitRunOut, .scheduledScan] && settings.alertLevels[.diskFull] == 95, "Reset returns the defaults")
    }

    /// AL3: at the level it fires once; it stays quiet while the reading stays; under the level for less than 10 minutes and back is the
    /// same episode; 10 minutes under ends it, and the next reach fires again. An unknown reading changes nothing; an alert switched off
    /// never fires and forgets its episode.
    private static func oneNotificationPerEpisode() throws {
        var episodes = AlertEpisodes()
        let on: Set<AlertKind> = [.diskFull]
        var time = base
        func tick(_ readings: AlertReadings, on: Set<AlertKind> = on) -> [AlertNotice] {
            time += MachineRecord.sampleInterval
            return episodes.evaluate(readings, on: on, levels: [:], at: time)
        }
        let first = tick(disk(96))
        try check(first.map(\.kind) == [.diskFull], "the disk at 96% notifies")
        try check(first.first?.body == "96% used, \(ResourceFormat.bytes(40_000_000_000)) free" && first.first?.title == "Startup disk almost full",
                  "the notice says the figure (AL4), got \(String(describing: first.first))")
        try check(tick(disk(97)).isEmpty, "still full: no second notice")
        for _ in 0..<54 { _ = tick(disk(90)) }   // 9 minutes under
        try check(tick(disk(96)).isEmpty, "back within 10 minutes: the same episode")
        try check(tick(AlertReadings()).isEmpty, "no reading changes nothing")
        for _ in 0..<61 { _ = tick(disk(90)) }   // over 10 minutes under
        try check(tick(disk(96)).map(\.kind) == [.diskFull], "after 10 minutes under the level the next reach notifies again")
        try check(tick(disk(96), on: []).isEmpty, "switched off: nothing")
        try check(tick(disk(96)).map(\.kind) == [.diskFull], "switched back on while full: one notice")
        var raised = AlertEpisodes()
        try check(raised.evaluate(disk(96), on: on, levels: [.diskFull: 97], at: base).isEmpty, "96% is under a level of 97%")
        try check(raised.evaluate(disk(98), on: on, levels: [.diskFull: 97], at: base + 10).count == 1, "98% reaches it")
    }

    /// AL3: CPU notifies after 5 minutes at or above its level; a dip restarts the 5 minutes, and so does a silence longer than the gap
    /// (the Mac slept).
    private static func cpuWaitsFiveMinutesAndAGapRestartsTheClock() throws {
        var episodes = AlertEpisodes()
        let on: Set<AlertKind> = [.cpuMaxed]
        let busy = AlertReadings(cpu: 95)
        try check(episodes.evaluate(busy, on: on, levels: [:], at: base).isEmpty, "the first busy reading starts the clock")
        try check(episodes.evaluate(busy, on: on, levels: [:], at: base + 290).isEmpty, "under 5 minutes: nothing")
        var dipped = AlertEpisodes()
        var afterDip: [AlertNotice] = []
        for second in stride(from: 0.0, through: 310, by: MachineRecord.sampleInterval) {
            afterDip += dipped.evaluate(second == 150 ? AlertReadings(cpu: 50) : busy, on: on, levels: [:], at: base + second)
        }
        try check(afterDip.isEmpty, "a dip restarts the 5 minutes")
        var slept = AlertEpisodes()
        _ = slept.evaluate(busy, on: on, levels: [:], at: base)
        try check(slept.evaluate(busy, on: on, levels: [:], at: base + 400).isEmpty, "a silence longer than the gap restarts the clock")
        var steady = AlertEpisodes()
        var notices: [AlertNotice] = []
        for second in stride(from: 0.0, through: 300, by: MachineRecord.sampleInterval) {
            notices += steady.evaluate(busy, on: on, levels: [:], at: base + second)
        }
        try check(notices.map(\.body) == ["95% of all cores for 5 minutes"], "5 minutes at 95% notifies once, got \(notices.map(\.body))")
    }

    /// AL1, AL8: each limit window is its own episode, at or under 10% left; a window past its reset is the next period; a tool that is
    /// off is not in the readings, so it never notifies.
    private static func limitsAlertPerWindowAndOnlyForToolsOn() throws {
        var episodes = AlertEpisodes()
        let resets = base + 3_600
        let low = AlertReadings(limits: [.init(tool: .claudeCode, minutes: 300, usedPercent: 92, resetsAt: resets),
                                         .init(tool: .codex, minutes: 10080, usedPercent: 50, resetsAt: resets)])
        let notices = episodes.evaluate(low, on: [.limitLow], levels: [:], at: base)
        try check(notices.map(\.id) == ["limitLow.claudeCode.300"], "only the window at 8% left notifies, got \(notices.map(\.id))")
        let time = resets.formatted(date: .omitted, time: .shortened)
        try check(notices.first?.body == "Claude Code 5-hour: 8% left, resets \(time)", "the body names tool, window, left and reset, got \(String(describing: notices.first?.body))")
        let both = AlertReadings(limits: low.limits + [.init(tool: .codex, minutes: 300, usedPercent: 99, resetsAt: resets)])
        try check(episodes.evaluate(both, on: [.limitLow], levels: [:], at: base + 10).map(\.id) == ["limitLow.codex.300"],
                  "a second window is its own episode")
        var expired = AlertEpisodes()
        try check(expired.evaluate(low, on: [.limitLow], levels: [:], at: resets + 1).isEmpty, "a window past its reset is not low")
    }

    /// AL5, AC13: nothing asks at launch; turning a switch on asks once, only while macOS has not been asked; turning it off never asks.
    private static func permissionIsAskedOnlyWhenTheUserActs() async throws {
        let (settings, cleanup) = suite()
        defer { cleanup() }
        let notifier = FakeNotifier(status: .notAsked, answer: .allowed)
        let alerts = AlertMonitor(settings: settings, notifier: notifier)
        await alerts.refreshPermission()
        try check(notifier.requests == 0 && alerts.permission == .notAsked, "making the alerts and reading the permission asks nothing")
        await alerts.setNotifies(.cpuMaxed, false)
        try check(notifier.requests == 0, "turning a switch off asks nothing")
        await alerts.setNotifies(.cpuMaxed, true)
        try check(notifier.requests == 1 && alerts.permission == .allowed && settings.alertsNotifying.contains(.cpuMaxed),
                  "turning a switch on asks macOS once and keeps the switch on")
        await alerts.setNotifies(.hot, true)
        try check(notifier.requests == 1, "once allowed, the next switch asks nothing")
        let refused = FakeNotifier(status: .turnedOff)
        let (other, cleanupOther) = suite()
        defer { cleanupOther() }
        let off = AlertMonitor(settings: other, notifier: refused)
        await off.setNotifies(.memoryCritical, true)
        try check(refused.requests == 0 && off.permission == .turnedOff && other.alertsNotifying.contains(.memoryCritical),
                  "with notifications turned off the switch keeps its state and nothing asks (AL5)")
        off.openSystemSettings()
        try check(refused.settingsOpened == 1, "Open System Settings goes through the notifier")
    }

    /// AL4, AL5: allowed, a notice is posted; not asked yet, nothing is posted and an alert that starts on asks for `Turn on
    /// notifications`, whose press asks macOS and clears it; the episode still counts, so granting later does not post it again.
    private static func aNoticeWithoutPermissionWaitsForTurnOn() async throws {
        let (settings, cleanup) = suite()
        defer { cleanup() }
        let notifier = FakeNotifier(status: .notAsked, answer: .allowed)
        let alerts = AlertMonitor(settings: settings, notifier: notifier)
        await alerts.evaluate(disk(96), at: base)
        try check(notifier.posted.isEmpty && alerts.firedUnasked == [.diskFull] && alerts.needsTurnOn,
                  "not asked: nothing posted, the disk warning offers Turn on notifications")
        await alerts.turnOnNotifications()
        try check(notifier.requests == 1 && !alerts.needsTurnOn && alerts.firedUnasked.isEmpty, "Turn on asks macOS and clears the offer")
        await alerts.evaluate(disk(96), at: base + 10)
        try check(notifier.posted.isEmpty, "the episode that fired unseen is not posted again")
        await alerts.evaluate(AlertReadings(limits: [.init(tool: .codex, minutes: 300, usedPercent: 95, resetsAt: base + 3_600)]), at: base + 20)
        try check(notifier.posted.map(\.kind) == [.limitLow], "allowed: the next episode is posted")
        let refused = FakeNotifier(status: .turnedOff)
        let blocked = AlertMonitor(settings: settings, notifier: refused)
        await blocked.evaluate(disk(96), at: base)
        try check(refused.posted.isEmpty && !blocked.needsTurnOn, "turned off: nothing posted and no Turn on offer")
    }

    /// UG-A7: a click names its alert, and the window opens on the page AL1 names, with no window open.
    private static func aClickOpensTheAlertsPage() async throws {
        let (settings, defaults, cleanup) = store()
        defer { cleanup() }
        let notifier = FakeNotifier(status: .allowed)
        let alerts = AlertMonitor(settings: settings, notifier: notifier)
        var opened: [AlertKind] = []
        alerts.onOpen = { opened.append($0) }
        await alerts.evaluate(disk(96), at: base)
        try check(notifier.posted.count == 1, "the disk notice is posted")
        guard let notice = notifier.posted.first else { return }
        notifier.click(notice)
        try check(opened == [.diskFull], "the click reaches the alerts with its alert")
        let state = makeState(settings, defaults)
        defer { state.stop() }
        state.visible = false
        let pages: [(AlertKind, AppState.Screen)] = [(.diskFull, .smartClean), (.limitLow, .agents), (.cpuMaxed, .cpu), (.memoryCritical, .memory), (.hot, .cpu)]
        for (kind, screen) in pages {
            state.screen = .overview
            state.openAlertPage(kind.page)
            try check(state.screen == screen, "\(kind.title) opens \(screen), got \(state.screen)")
        }
        try check(state.agentsOpening == .limits, "the limit alert opens Agents on its limits")
    }

    /// UG-A4, UG-A5: with every region off, the limit alert (on by default) starts the limits read and the heat alert starts thermal
    /// observing; switching them off stops what they started; with the switch off nothing starts, as in a release.
    private static func backgroundReadsFollowTheSwitches() async throws {
        let (settings, defaults, cleanup) = store()
        defer { cleanup() }
        let release = makeState(settings, defaults)
        release.statsRegions = []
        release.alertsOn = false
        release.startStatsBackground()
        try check(release.statsFacts.limitsTask == nil && !release.statsFacts.thermal.isObserving, "switch off: no read, no observer")
        release.stop()

        let state = makeState(settings, defaults)
        defer { state.stopStatsBackground(); state.stop() }
        state.statsRegions = []
        state.alertsOn = true
        let alerts = AlertMonitor(settings: settings, notifier: FakeNotifier(status: .allowed))
        alerts.onSwitchesChange = { state.syncStatsBackground() }
        // Asleep, so the task's timed reads skip and no check reads this Mac's limit files; the task itself is what is checked.
        state.asleep = true
        state.startStatsBackground()
        try check(state.statsFacts.limitsTask != nil && state.readsLimitsInBackground, "the limit alert reads the limits with Agents off")
        try check(!state.statsFacts.thermal.isObserving, "the heat alert is off by default: no observer")
        await alerts.setNotifies(.hot, true)
        await settle { state.statsFacts.thermal.isObserving }
        try check(state.statsFacts.thermal.isObserving, "turning the heat alert on starts the observer with Overview off")
        await alerts.setNotifies(.hot, false)
        await settle { !state.statsFacts.thermal.isObserving }
        try check(!state.statsFacts.thermal.isObserving, "turning it off stops the observer")
        await alerts.setNotifies(.limitLow, false)
        try check(state.readsLimitsInBackground, "the run-out alert alone still reads the limits (UG-A4)")
        await alerts.setNotifies(.limitRunOut, false)
        try check(!state.readsLimitsInBackground, "with both limit alerts off and Agents off, each timed read is skipped")
    }

    /// AL8: the readings the alerts take hold only the tools that are on.
    private static func theReadingsTakeOnlyToolsThatAreOn() async throws {
        let (settings, defaults, cleanup) = store()
        defer { cleanup() }
        let state = makeState(settings, defaults)
        defer { state.stop() }
        let resets = base + 3_600
        state.statsFacts.limits.observe([
            AgentLimitReading(tool: .claudeCode, windows: [.init(minutes: 300, usedPercent: 40, resetsAt: resets)], readAt: base),
            AgentLimitReading(tool: .codex, windows: [.init(minutes: 300, usedPercent: 95, resetsAt: resets)], readAt: base),
        ])
        try check(state.alertReadings(usage: nil, disk: nil).limits.map(\.tool) == [.claudeCode, .codex], "both tools on: both read")
        settings.agentToolsOn = [.claudeCode]
        let readings = state.alertReadings(usage: nil, disk: nil)
        try check(readings.limits.map(\.tool) == [.claudeCode] && readings.cpu == nil && readings.diskUsed == nil,
                  "Codex off: its window is not read; no sample means no figure")
    }

    private static func settle(_ done: () -> Bool) async {
        for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
    }
}
