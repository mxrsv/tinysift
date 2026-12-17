import Foundation
import TinyEngine

/// The alert toasts (spec 2026-12-16-menubar-toasts, AC2 and AC3): once per episode and once more on a step up to critical, kept across
/// a relaunch, on whatever each alert's Notify says and off with their switch, each in its alert's tone and words, both tools' limits in
/// the queue, and the toast's and the notification's click on the same place with the board on and off. The item never draws the drive
/// icon with the toasts on (menubar-board M28, AC7).
@MainActor enum MenuBarToastTests {
    static func run() async throws {
        let previous = MenuBarToastSwitch.override
        defer { MenuBarToastSwitch.override = previous }
        MenuBarToastSwitch.override = true
        try oncePerEpisodeAndOnceMoreAtCritical()
        try await aRelaunchKeepsTheEpisode()
        try await aRunOutAfterAResetIsToldAgain()
        try await aStepUpToastsButPostsNothing()
        try await everyKindToastsWhateverItsNotify()
        try await theSwitchAndTheSettingStopEveryToast()
        try await readingsAreTakenForTheToasts()
        try eachToastSaysItsAlertInItsTone()
        try theQueueKeepsOnePerSubject()
        try everyKindHasOnePlace()
        try theItemDrawsNoDriveIcon()
        print("PASS: 11 toast checks (once per episode and once more at critical, kept across a relaunch, a run-out after its window reset told again, a step up toasts and posts nothing, every kind toasts with Notify off, the switch and the setting stop them, limits and heat are read for them, tone and words per kind, one per subject in the queue, one place per kind with the board on and off, no drive icon)")
    }

    private static let base = Date(timeIntervalSince1970: 1_800_000_000)
    /// 14.32 GB found as a lower bound, as the Mac's locale writes it (`14.32 GB+`).
    private static var scanFigure: String { CleanCopy.amount(14_320_000_000, uncertainty: CleanSizeUncertainty(unreadable: true)) }

    private static func store() -> (AppSettings, UserDefaults, () -> Void) {
        let name = "tinysift-toasts-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        return (AppSettings(defaults: defaults), defaults, { defaults.removePersistentDomain(forName: name) })
    }

    private static func disk(_ usedPercent: Double) -> AlertReadings {
        AlertReadings(diskUsed: UInt64(usedPercent * 10_000_000_000), diskTotal: 1_000_000_000_000)
    }

    private static func limit(_ tool: AgentTool, minutes: Int = 300, used: Double, forecast: RunOutForecast = .unknown) -> AlertReadings.Limit {
        AlertReadings.Limit(tool: tool, minutes: minutes, usedPercent: used, resetsAt: base + 3_600, forecast: forecast)
    }

    /// T13 and AL3: a hot Mac toasts at Serious, stays quiet while Serious, toasts once more at Critical and never again for it; after
    /// 10 minutes cool the next heat starts a new episode. A limit that reaches 0% within its low episode steps up the same way.
    private static func oncePerEpisodeAndOnceMoreAtCritical() throws {
        var episodes = AlertEpisodes()
        var time = base
        func tick(_ thermal: ThermalLevel) -> [AlertNotice] {
            time += MachineRecord.sampleInterval
            return episodes.evaluate(AlertReadings(thermal: thermal), on: [.hot], levels: [:], at: time)
        }
        let first = tick(.serious)
        try check(first.map(\.stepUp) == [false] && first.first?.toast?.severity == .warning, "Serious starts the episode in orange")
        try check(tick(.serious).isEmpty, "still Serious: nothing")
        let up = tick(.critical)
        try check(up.map(\.stepUp) == [true] && up.first?.toast?.severity == .critical && up.first?.toast?.figure == "Critical",
                  "Critical toasts once more, in red: \(up.map(\.stepUp))")
        try check(tick(.critical).isEmpty && tick(.serious).isEmpty && tick(.critical).isEmpty, "the step up is told once per episode")
        for _ in 0..<61 { _ = tick(.nominal) }
        let again = tick(.critical)
        try check(again.map(\.stepUp) == [false] && again.first?.toast?.severity == .critical, "a new episode that starts at Critical is one toast, already red")
        try check(tick(.critical).isEmpty, "and no step up after it")

        var limits = AlertEpisodes()
        let low = limits.evaluate(AlertReadings(limits: [limit(.claudeCode, used: 94)]), on: [.limitLow], levels: [:], at: base)
        try check(low.first?.toast?.severity == .warning && low.first?.toast?.figure == "6%", "6% left toasts in orange")
        let spent = limits.evaluate(AlertReadings(limits: [limit(.claudeCode, used: 100)]), on: [.limitLow], levels: [:], at: base + 10)
        try check(spent.map(\.stepUp) == [true] && spent.first?.toast?.severity == .critical && spent.first?.toast?.figure == "0%",
                  "0% left steps up in red")
    }

    /// T6: an episode that fired before a relaunch stays fired: the same full disk is not toasted again, and it ends as any episode does.
    private static func aRelaunchKeepsTheEpisode() async throws {
        let (settings, defaults, cleanup) = store()
        defer { cleanup() }
        let firedStore = FiredEpisodeStore(defaults: defaults)
        let before = AlertMonitor(settings: settings, notifier: FakeNotifier(status: .allowed), firedStore: firedStore)
        var toasts: [MenuBarToast] = []
        before.onToast = { toasts.append($0) }
        await before.evaluate(disk(96), at: base)
        try check(toasts.map(\.kind) == [.diskFull], "the full disk toasts once")
        try check(firedStore.load().ids == ["diskFull"], "its episode is kept: \(firedStore.load())")

        let after = AlertMonitor(settings: settings, notifier: FakeNotifier(status: .allowed), firedStore: firedStore)
        after.onToast = { toasts.append($0) }
        await after.evaluate(disk(96), at: base + 60)
        try check(toasts.count == 1, "relaunched with the disk still full: no second toast")
        var time = base + 60
        for _ in 0..<62 {
            time += MachineRecord.sampleInterval
            await after.evaluate(disk(80), at: time)
        }
        try check(firedStore.load().ids.isEmpty, "10 minutes under the level ends the kept episode")
        await after.evaluate(disk(96), at: time + 10)
        try check(toasts.count == 2, "and the next full disk toasts again")
    }

    /// The seventh review's HIGH: a run-out told in one window, the app quit past that window's reset, and the next window running out
    /// is told again, by toast and by notification; the kept episodes never bring the old window back.
    private static func aRunOutAfterAResetIsToldAgain() async throws {
        let (settings, defaults, cleanup) = store()
        defer { cleanup() }
        let firedStore = FiredEpisodeStore(defaults: defaults)
        let runOutStore = RunOutEpisodeStore(defaults: defaults)
        func readings(resets: Date, at time: Date) -> AlertReadings {
            AlertReadings(limits: [AlertReadings.Limit(tool: .claudeCode, minutes: 300, usedPercent: 60, resetsAt: resets,
                                                       forecast: .runsOut(LimitRunOut(runsOutAt: time + 1_800, resetsAt: resets)))])
        }
        let firstReset = base + 3_600
        let before = AlertMonitor(settings: settings, notifier: FakeNotifier(status: .allowed), runOutStore: runOutStore, firedStore: firedStore)
        var toasts: [MenuBarToast] = []
        before.onToast = { toasts.append($0) }
        await before.evaluate(readings(resets: firstReset, at: base), at: base)
        try check(toasts.map(\.kind) == [.limitRunOut], "the first window's run-out toasts")
        try check(!firedStore.load().ids.contains { $0.hasPrefix("limitRunOut.") }, "the run-out is kept by its own store only: \(firedStore.load())")

        let later = firstReset + 1_800
        let notifier = FakeNotifier(status: .allowed)
        let after = AlertMonitor(settings: settings, notifier: notifier, runOutStore: runOutStore, firedStore: firedStore)
        after.onToast = { toasts.append($0) }
        await after.evaluate(readings(resets: later + 3_600, at: later), at: later)
        try check(toasts.count == 2 && notifier.posted.map(\.kind) == [.limitRunOut], "the next window's run-out is told again by both")
    }

    /// T13: a step up to critical toasts once more and posts no second notification.
    private static func aStepUpToastsButPostsNothing() async throws {
        let (settings, _, cleanup) = store()
        defer { cleanup() }
        settings.alertsNotifying = [.hot]
        let notifier = FakeNotifier(status: .allowed)
        let alerts = AlertMonitor(settings: settings, notifier: notifier)
        var toasts: [MenuBarToast] = []
        alerts.onToast = { toasts.append($0) }
        await alerts.evaluate(AlertReadings(thermal: .serious), at: base)
        await alerts.evaluate(AlertReadings(thermal: .critical), at: base + 10)
        try check(toasts.map(\.figure) == ["Serious", "Critical"], "Serious then Critical toast: \(toasts.map(\.figure))")
        try check(notifier.posted.count == 1, "one notification for the episode: \(notifier.posted.count)")
    }

    /// T3: every alert toasts while its Notify is off, and posts no notification for it; one that notifies does both.
    private static func everyKindToastsWhateverItsNotify() async throws {
        let (settings, _, cleanup) = store()
        defer { cleanup() }
        settings.alertsNotifying = [.diskFull]
        let notifier = FakeNotifier(status: .allowed)
        let alerts = AlertMonitor(settings: settings, notifier: notifier)
        var toasts: [MenuBarToast] = []
        alerts.onToast = { toasts.append($0) }
        var readings = disk(96)
        readings.memoryPressure = .critical
        readings.thermal = .serious
        readings.limits = [limit(.codex, used: 95)]
        await alerts.evaluate(readings, at: base)
        try check(Set(toasts.map(\.kind)) == [.diskFull, .memoryCritical, .hot, .limitLow], "each alert toasts: \(toasts.map(\.kind))")
        try check(notifier.posted.map(\.kind) == [.diskFull], "only the disk, whose Notify is on, posts: \(notifier.posted.map(\.kind))")
        await alerts.scheduledScanFinished(bytes: 14_320_000_000, isLowerBound: true)
        try check(toasts.last?.kind == .scheduledScan && toasts.last?.figure == scanFigure, "a scan with Notify off toasts: \(String(describing: toasts.last))")
    }

    /// T3, T17: Settings' switch off stops every toast and leaves the notifications; with the build's switch off nothing toasts.
    private static func theSwitchAndTheSettingStopEveryToast() async throws {
        let (settings, _, cleanup) = store()
        defer { cleanup() }
        let notifier = FakeNotifier(status: .allowed)
        let alerts = AlertMonitor(settings: settings, notifier: notifier)
        var toasts: [MenuBarToast] = []
        alerts.onToast = { toasts.append($0) }
        alerts.setToasts(false)
        try check(!settings.alertToasts && !alerts.toasts, "the setting is kept")
        await alerts.evaluate(disk(96), at: base)
        try check(toasts.isEmpty && notifier.posted.map(\.kind) == [.diskFull], "toasts off: the notification still posts")
        settings.reset()
        try check(settings.alertToasts, "Reset turns the toasts back on")

        MenuBarToastSwitch.override = false
        defer { MenuBarToastSwitch.override = true }
        let release = AlertMonitor(settings: settings, notifier: FakeNotifier(status: .allowed))
        release.onToast = { toasts.append($0) }
        await release.evaluate(AlertReadings(memoryPressure: .critical), at: base)
        try check(toasts.isEmpty && !release.toasts, "the switch off: no toast, as in a release")
    }

    /// T3 and the sixth review's S4: with every Notify off the toasts still need the limits and the heat, so both are read.
    private static func readingsAreTakenForTheToasts() async throws {
        let (settings, defaults, cleanup) = store()
        defer { cleanup() }
        settings.alertsNotifying = []
        let state = AppState(processEngine: ScriptedProcessEngine(), cleanDefaults: defaults, settings: settings)
        defer { state.stop() }
        state.alertsOn = true
        try check(state.alertsReadLimits && state.alertsWatchHeat, "toasts on: limits and heat are read with every Notify off")
        settings.alertToasts = false
        try check(!state.alertsReadLimits && !state.alertsWatchHeat, "toasts off and every Notify off: neither")
    }

    /// The spec's tone and figure lines: the disk orange (T15), CPU by its severity, memory red, a run-out orange (T10) with its time
    /// spoken as "about", a scan's figure green with its `+` spoken as "at least".
    private static func eachToastSaysItsAlertInItsTone() throws {
        func toast(_ kind: AlertKind, _ readings: AlertReadings, limit: AlertReadings.Limit? = nil) -> MenuBarToast {
            MenuBarToastCopy.toast((kind.rawValue, kind), readings: readings, limit: limit, at: base)
        }
        let full = toast(.diskFull, disk(97))
        try check(full.severity == .warning && full.icon == .symbol("internaldrive")
                  && full.line == "\(ResourceFormat.diskSize(30_000_000_000)) free of \(ResourceFormat.diskSize(1_000_000_000_000))"
                  && full.line == "\(BoardSystem.size(30_000_000_000)) free of \(BoardSystem.size(1_000_000_000_000))",
                  "the disk: orange, its free space of its size, as the Startup disk tile writes them (M30): \(full.line)")
        let cpu = toast(.cpuMaxed, AlertReadings(cpu: 97))
        try check(cpu.line == "97% of all cores" && cpu.severity == Severity.cpu(97), "CPU: \(cpu.line)")
        try check(toast(.cpuMaxed, AlertReadings(cpu: 75)).severity == .warning, "CPU under its critical level is orange")
        let memory = toast(.memoryCritical, AlertReadings(memoryPressure: .critical, memoryUsed: 23_000_000_000, memoryTotal: 25_769_803_776))
        try check(memory.severity == .critical && memory.line.hasSuffix(" of 24 GB used"), "memory: \(memory.line)")
        let resets = base.addingTimeInterval(2 * 86_400)
        let runOut = limit(.claudeCode, minutes: 10080, used: 70, forecast: .runsOut(LimitRunOut(runsOutAt: base + 86_400, resetsAt: resets)))
        let out = toast(.limitRunOut, AlertReadings(limits: [runOut]), limit: runOut)
        try check(out.severity == .warning && out.icon == .tool(.claudeCode) && out.before == "Claude Code weekly runs out "
                  && out.figure.hasPrefix("~") && out.spokenLine.contains("at about") && !out.spokenLine.contains("~"),
                  "a run-out: orange, its window in lower case, `~` spoken: \(out.line) / \(out.spokenLine)")
        let hot = toast(.hot, AlertReadings(thermal: .serious))
        try check(hot.line == "Thermal state Serious" && hot.severity == .warning, "a hot Mac: \(hot.line)")
        let scan = MenuBarToastCopy.scanToast(id: "scheduledScan", bytes: 14_320_000_000, isLowerBound: true)
        try check(scan.severity == nil && scan.figure == scanFigure && scan.spokenLine.hasPrefix("at least") && !scan.spokenLine.contains("·"),
                  "a scan: no warning tone, `+` spoken: \(scan.spokenLine)")
    }

    /// T5 and the fifth review's S3: a newer toast for the same subject replaces the waiting one in its place; two tools' limits both wait.
    private static func theQueueKeepsOnePerSubject() throws {
        func toast(_ id: String, _ figure: String) -> MenuBarToast {
            MenuBarToast(id: id, kind: .limitLow, icon: .tool(.codex), severity: .warning, title: "t", before: "", figure: figure, after: "",
                         spokenLine: figure)
        }
        var queue = MenuBarToastQueue()
        queue.add(toast("limitLow.claudeCode.300", "8%"))
        queue.add(toast("limitLow.codex.10080", "9%"))
        queue.add(toast("limitLow.claudeCode.300", "6%"))
        try check(queue.waiting.map(\.figure) == ["6%", "9%"], "Claude's newer toast takes its place; Codex's still waits: \(queue.waiting.map(\.figure))")
        try check(queue.next()?.figure == "6%" && queue.next()?.figure == "9%" && queue.next() == nil, "shown in turn")
    }

    /// T2, T16, AC3: one place per kind for the toast and the notification, with the board on and off, and the state lands there.
    private static func everyKindHasOnePlace() throws {
        let board: [AlertKind: AlertTarget] = [.diskFull: .diskSheet, .scheduledScan: .reviewSheet, .cpuMaxed: .boardPopover(.cpu),
                                               .hot: .boardPopover(.cpu), .memoryCritical: .boardPopover(.memory), .limitLow: .menuBarPopover,
                                               .limitRunOut: .menuBarPopover]
        let window: [AlertKind: AlertTarget] = [.diskFull: .storage, .scheduledScan: .smartCleanReview, .cpuMaxed: .page(.cpu), .hot: .page(.cpu),
                                                .memoryCritical: .page(.memory), .limitLow: .agentsLimits, .limitRunOut: .agentsLimits]
        for kind in AlertKind.allCases {
            try check(kind.target(board: true) == board[kind] && kind.target(board: false) == window[kind], "\(kind) has one place each way")
        }
        let (settings, defaults, cleanup) = store()
        defer { cleanup() }
        let previous = WidgetBoardSwitch.override
        defer { WidgetBoardSwitch.override = previous }
        WidgetBoardSwitch.override = true
        let state = AppState(processEngine: ScriptedProcessEngine(), cleanDefaults: defaults, settings: settings)
        defer { state.stop() }
        state.openAlertTarget(.diskSheet)
        try check(state.screen == .overview && state.boardSheet == .disk, "board on: the disk opens its sheet")
        state.openAlertTarget(.boardPopover(.memory))
        try check(state.boardSheet == nil && state.boardPopoverAsked == .memory && state.screen == .overview,
                  "board on: memory asks for its popover, no page bounces")
        state.boardPopoverAsked = nil
        state.openFromPopoverBoard(.popover(.cpu))
        try check(state.boardPopoverAsked == .cpu && state.screen == .overview, "the menu bar popover's CPU tile opens the board's popover")
        WidgetBoardSwitch.override = false
        state.openAlertTarget(.page(.memory))
        try check(state.screen == .memory, "board off: memory opens its page")
        state.openAlertTarget(.storage)
        try check(state.screen == .storage, "board off: the disk opens Storage")
    }

    /// menubar-board M28, AC7: with the toasts on the item never adds the drive icon, so it draws only the two readings chosen.
    private static func theItemDrawsNoDriveIcon() throws {
        let values = [MenuBarReadingValue(reading: .cpu, label: "CPU", value: "28%"),
                      MenuBarReadingValue(reading: .agentLimit, label: "5-HOUR", tool: .claudeCode, value: "43%")]
        let item = MenuBarItemState(style: .numbers, values: values, warning: true)
        try check(!item.showsDiskMark && item.values.count == 2, "toasts on: no drive icon beside the two readings")
        MenuBarToastSwitch.override = false
        defer { MenuBarToastSwitch.override = true }
        try check(item.showsDiskMark, "toasts off, as in a release: the drive icon stays until the cut-over")
    }
}
