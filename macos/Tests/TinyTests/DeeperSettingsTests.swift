import Foundation
import TinyEngine

/// The options behind `DeeperSettingsSwitch` (Settings spec S3, S6, S7, S18, S23): what they store, what they change and what the switch off
/// leaves as it was. Fakes only: nothing notifies macOS and nothing is scanned.
@MainActor enum DeeperSettingsTests {
    static func run() async throws {
        DeeperSettingsSwitch.override = true
        defer {
            DeeperSettingsSwitch.override = nil
            CriticalLevels.apply([:])
        }
        try theStoreKeepsOnlyWhatIsOffered()
        try aWarningStaysUnderItsAlert()
        try theLevelsReachTheColors()
        try cpuWaitsAsLongAsChosen()
        try normalLastsAsLongAsChosen()
        try memoryMayAlertAtWarning()
        try quietHoursCrossMidnight()
        try await pausedOrQuietSaysNothingAndKeepsTheEpisode()
        try theScheduleHasADayAndTwoWeeks()
        try offTheFeatureAppliesNothing()
        print("PASS: 10 deeper settings checks (values no picker offers read as the default, a warning level stays under its alert's and the alert's over it, "
              + "both reach the colors, CPU waits 1 or 15 minutes and its notice says so, an episode ends after the chosen normal time, memory alerts at "
              + "warning and steps up at critical, quiet hours cross midnight, paused or quiet drops the notice and the toast and never brings them later, "
              + "a daily and a 2-week schedule in calendar days, the switch off applies nothing)")
    }

    private static let base = Date(timeIntervalSince1970: 1_800_000_000)
    private static let tick = MachineRecord.sampleInterval

    private static func suite() -> (AppSettings, UserDefaults, () -> Void) {
        let name = "tinysift-deeper-settings-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        return (AppSettings(defaults: defaults), defaults, { defaults.removePersistentDomain(forName: name) })
    }

    private static func theStoreKeepsOnlyWhatIsOffered() throws {
        let (settings, defaults, cleanup) = suite()
        defer { cleanup() }
        try check(settings.alertTuning == .standard && settings.alertMute == AlertMute() && settings.appliedWarningLevels == .standard
                  && settings.openingProcessSort == .main, "a fresh store is today's behaviour")
        settings.alertCPUMinutes = 3
        settings.alertAgainMinutes = 0
        settings.quietHours = AlertMute.Hours(from: 5, to: 5)
        try check(settings.alertTuning == .standard && settings.quietHours == AlertMute.Hours(from: 22, to: 7), "a value no picker offers is refused")
        defaults.set(["from": 25, "to": 3], forKey: AppSettings.Key.quietHours)
        defaults.set(99, forKey: AppSettings.Key.alertCPUMinutes)
        try check(settings.quietHours == AlertMute.Hours(from: 22, to: 7) && settings.alertCPUMinutes == 5, "and reads as the default when stored")

        settings.alertCPUMinutes = 1
        settings.alertAgainMinutes = 60
        settings.alertMemoryAtWarning = true
        settings.alertsPaused = true
        settings.quietHoursOn = true
        settings.quietHours.to = 9
        settings.warningLevels = WarningLevels(cpu: 60, disk: 75)
        settings.processOrder = .name
        settings.scanSchedule = .biweekly
        let second = AppSettings(defaults: defaults)
        try check(second.alertTuning == AlertTuning(cpuMinutes: 1, againMinutes: 60, memoryAtWarning: true)
                  && second.alertMute == AlertMute(paused: true, quiet: AlertMute.Hours(from: 22, to: 9))
                  && second.appliedWarningLevels == WarningLevels(cpu: 60, disk: 75) && second.scanSchedule == .biweekly, "every choice is kept")
        try check(second.openingProcessSort == LookTableSort(key: .name, ascending: true), "the list opens A to Z")
        settings.reset()
        try check(settings.alertTuning == .standard && settings.alertMute == AlertMute() && settings.quietHours.to == 7 && settings.warningLevels == .standard
                  && settings.processOrder == .use && settings.scanSchedule == .off, "Reset returns them all")
    }

    private static func aWarningStaysUnderItsAlert() throws {
        let (settings, _, cleanup) = suite()
        defer { cleanup() }
        try check(WarningLevels.spec(for: .cpuMaxed, under: 90)?.range == 50...89 && WarningLevels.spec(for: .cpuMaxed, under: 80)?.range == 50...79,
                  "CPU's warning stops one below its alert")
        try check(WarningLevels.spec(for: .diskFull, under: 95)?.range == 70...94 && WarningLevels.spec(for: .hot, under: 90) == nil, "and the disk's")
        settings.warningLevels = WarningLevels(cpu: 85, disk: 90)
        let alerts = AlertMonitor(settings: settings, notifier: FakeNotifier(status: .allowed))
        try check(alerts.levelSpec(.cpuMaxed)?.range == 86...99 && alerts.levelSpec(.diskFull)?.range == 91...99, "an alert stops one above its warning")
        alerts.setLevel(.cpuMaxed, 71)
        try check(alerts.level(.cpuMaxed) == 86, "a typed level under the warning is held over it")
        try check(alerts.levelSpec(.limitLow) == AlertKind.limitLow.level, "an alert without a warning keeps its range")
        // A store that says otherwise (a hand edit): the warning gives way.
        settings.alertLevels = [.cpuMaxed: 75, .diskFull: 86]
        try check(settings.warningLevels == WarningLevels(cpu: 74, disk: 85), "a stored warning at its alert's level reads one below: \(settings.warningLevels)")
    }

    private static func theLevelsReachTheColors() throws {
        let (settings, defaults, cleanup) = suite()
        defer { cleanup() }
        settings.warningLevels = WarningLevels(cpu: 55, disk: 75)
        let app = AppState(cleanDefaults: defaults, settings: settings)
        defer { app.stop() }
        try check(Severity.cpu(56) == .warning && Severity.cpu(54) == .normal, "CPU turns at 55%")
        try check(Severity.disk(usedBytes: 760, totalBytes: 1_000) == .warning && Severity.disk(usedBytes: 740, totalBytes: 1_000) == .normal, "the disk at 75%")
        settings.warningLevels.cpu = 65
        app.settingsChanged()
        try check(Severity.cpu(56) == .normal && Severity.cpu(95) == .critical, "a change reaches them, and critical stays the alert's")
    }

    /// The notices of `seconds` of one reading, a reading every tick.
    private static func run(_ episodes: inout AlertEpisodes, _ readings: AlertReadings, on: Set<AlertKind>, from start: Date,
                            for seconds: TimeInterval) -> [AlertNotice] {
        stride(from: 0, through: seconds, by: tick).flatMap { episodes.evaluate(readings, on: on, levels: [:], at: start + $0) }
    }

    private static func cpuWaitsAsLongAsChosen() throws {
        let busy = AlertReadings(cpu: 95)
        for (minutes, words) in [(1, "1 minute"), (5, "5 minutes"), (15, "15 minutes")] {
            var episodes = AlertEpisodes()
            episodes.tuning.cpuMinutes = minutes
            let wait = TimeInterval(minutes * 60)
            try check(run(&episodes, busy, on: [.cpuMaxed], from: base, for: wait - tick).isEmpty, "under \(words): nothing")
            let notices = episodes.evaluate(busy, on: [.cpuMaxed], levels: [:], at: base + wait)
            try check(notices.map(\.title) == ["CPU maxed out for \(words)"] && notices.first?.body == "95% of all cores for \(words)"
                      && notices.first?.toast?.title == "CPU maxed out for \(words)", "after \(words), and it says so: \(notices)")
        }
    }

    private static func normalLastsAsLongAsChosen() throws {
        let full = AlertReadings(diskUsed: 96, diskTotal: 100), fine = AlertReadings(diskUsed: 50, diskTotal: 100)
        for (minutes, again) in [(10, true), (30, false)] {
            var episodes = AlertEpisodes()
            episodes.tuning.againMinutes = minutes
            try check(episodes.evaluate(full, on: [.diskFull], levels: [:], at: base).count == 1, "the first notice")
            _ = run(&episodes, fine, on: [.diskFull], from: base + tick, for: 15 * 60)
            let next = episodes.evaluate(full, on: [.diskFull], levels: [:], at: base + 2 * tick + 15 * 60)
            try check(next.isEmpty != again, "15 minutes of normal with a wait of \(minutes): \(next.count)")
        }
    }

    private static func memoryMayAlertAtWarning() throws {
        let warning = AlertReadings(memoryPressure: .warning, memoryUsed: 12, memoryTotal: 16)
        let critical = AlertReadings(memoryPressure: .critical, memoryUsed: 15, memoryTotal: 16)
        var standard = AlertEpisodes()
        try check(standard.evaluate(warning, on: [.memoryCritical], levels: [:], at: base).isEmpty, "today's alert waits for critical")
        try check(standard.evaluate(critical, on: [.memoryCritical], levels: [:], at: base + tick).map(\.title) == ["Memory pressure critical"], "and comes at it")
        var early = AlertEpisodes()
        early.tuning.memoryAtWarning = true
        let first = early.evaluate(warning, on: [.memoryCritical], levels: [:], at: base)
        try check(first.map(\.title) == ["Memory pressure high"] && first.first?.body.hasPrefix("Memory pressure is high, ") == true
                  && first.first?.toast?.severity == .warning, "at warning, in its own words: \(first)")
        let step = early.evaluate(critical, on: [.memoryCritical], levels: [:], at: base + tick)
        try check(step.map(\.stepUp) == [true] && step.first?.toast?.severity == .critical, "then once more at critical, as a toast")
        try check(step.first?.toast?.title == "Memory pressure critical", "that says critical")
        try check(early.evaluate(critical, on: [.memoryCritical], levels: [:], at: base + 2 * tick).isEmpty, "and no more")

        // The choice moves while an episode stands: critical is told once, whichever way it went.
        var later = AlertEpisodes()
        later.tuning.memoryAtWarning = true
        _ = later.evaluate(warning, on: [.memoryCritical], levels: [:], at: base)
        later.tuning.memoryAtWarning = false
        try check(later.evaluate(warning, on: [.memoryCritical], levels: [:], at: base + tick).isEmpty, "back at critical only: warning is quiet")
        try check(later.evaluate(critical, on: [.memoryCritical], levels: [:], at: base + 2 * tick).map(\.stepUp) == [false], "critical still notifies")
        later.tuning.memoryAtWarning = true
        try check(later.evaluate(critical, on: [.memoryCritical], levels: [:], at: base + 3 * tick).isEmpty, "and is not told twice")
    }

    private static func quietHoursCrossMidnight() throws {
        let night = AlertMute.Hours(from: 22, to: 7), noon = AlertMute.Hours(from: 12, to: 14)
        try check((0...23).filter(night.holds) == [0, 1, 2, 3, 4, 5, 6, 22, 23], "22:00 to 7:00")
        try check((0...23).filter(noon.holds) == [12, 13], "12:00 to 14:00")
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let midnight = utc.startOfDay(for: base), mute = AlertMute(quiet: night)
        try check(mute.mutes(at: midnight + 7 * 3_600 - 1, calendar: utc) && !mute.mutes(at: midnight + 7 * 3_600, calendar: utc), "they end on the hour")
        try check(AlertTuningCopy.held(mute) == "Not during quiet hours, 22:00 to 07:00." && AlertTuningCopy.held(AlertMute()) == nil, "the scan's Notify says so")
        try check(!AlertMute().mutes(at: midnight, calendar: utc) && AlertMute(paused: true).mutes(at: midnight + 43_200, calendar: utc), "paused is always")
    }

    private static func pausedOrQuietSaysNothingAndKeepsTheEpisode() async throws {
        let full = AlertReadings(diskUsed: 96, diskTotal: 100)
        let noon = Calendar.current.startOfDay(for: base) + 12 * 3_600
        for quiet in [false, true] {
            let (settings, _, cleanup) = suite()
            defer { cleanup() }
            if quiet {
                settings.quietHoursOn = true
                settings.quietHours = AlertMute.Hours(from: 11, to: 13)
            } else {
                settings.alertsPaused = true
            }
            let notifier = FakeNotifier(status: .allowed)
            let alerts = AlertMonitor(settings: settings, notifier: notifier, now: { noon })
            var toasts = 0
            alerts.onToast = { _ in toasts += 1 }
            await alerts.evaluate(full, at: noon)
            await alerts.scheduledScanFinished(bytes: 50_000_000_000, isLowerBound: false)
            await alerts.scheduledCleanFinished("words")
            try check(notifier.posted.isEmpty && toasts == 0, "nothing is said (quiet: \(quiet))")
            settings.alertsPaused = false
            settings.quietHoursOn = false
            await alerts.evaluate(full, at: noon + tick)
            await alerts.scheduledScanFinished(bytes: 50_000_000_000, isLowerBound: false)
            try check(notifier.posted.isEmpty && toasts == 0, "and it does not come afterwards (quiet: \(quiet))")
            await alerts.evaluate(AlertReadings(cpu: 10, thermal: .serious, limits: []), at: noon + 2 * tick)
            try check(toasts == 1, "a new alert does")
        }
    }

    private static func theScheduleHasADayAndTwoWeeks() throws {
        typealias Rule = ScheduledScanRule
        try check(ScanSchedule.offered == [.off, .daily, .weekly, .biweekly, .monthly], "five steps")
        let day: TimeInterval = 24 * 3_600
        try check(Rule.nextDue(schedule: .daily, lastFinished: base, now: base + 1) == base + day, "a day after the last scan")
        try check(Rule.nextDue(schedule: .biweekly, lastFinished: base, now: base + 1) == base + 14 * day, "two weeks after it")
        try check(Rule.verdict(schedule: .daily, lastFinished: base, now: base + day, onMains: true, quiet: true) == .start, "and it starts then")
        // The clocks go forward on 2027-03-14 in New York: the day is 23 hours long, and the hour stays the one chosen.
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        func at(_ day: Int, _ hour: Int) -> Date { newYork.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour))! }
        try check(Rule.dueMoment(schedule: .daily, lastFinished: at(13, 9), now: at(13, 10), hour: 9, calendar: newYork) == at(14, 9), "daily across the change")
        try check(Rule.dueMoment(schedule: .biweekly, lastFinished: at(6, 9), now: at(6, 10), hour: 9, calendar: newYork) == at(20, 9), "two weeks across it")
        // Tuesday's scan ran late, at 14:00: Wednesday's is still due at 9:00. One that failed waits a day.
        let late = at(9, 14), next = at(10, 9)
        try check(Rule.nextDue(schedule: .daily, lastFinished: late + 60, lastAttempt: late, now: late + 120, hour: 9, calendar: newYork)
                  == next, "a late scan keeps the hour")
        try check(Rule.retryMoment(lastAttempt: late, lastFinished: late + 60, now: next) == nil, "nothing holds it")
        try check(Rule.retryMoment(lastAttempt: late, lastFinished: late - day, now: next) == late + day, "a failed one waits a day")
        try check(Rule.retryMoment(lastAttempt: late, lastFinished: late + 30 * day, now: next) == late + day, "a finish in the future proves nothing")
        let menu = ScanScheduleCopy.menu(.daily, pick: { _ in }, settings: {})
        try check(menu.filter(\.checked).map(\.title) == ["Every day"], "Smart Clean's button checks the step in use")
        try check(ScanScheduleCopy.menu(.weekly, pick: { _ in }, settings: {}).map(\.title) == ["Off", "Every week", "Every month", ScanScheduleCopy.moreInSettings],
                  "and offers no more than before")
    }

    private static func offTheFeatureAppliesNothing() throws {
        let (settings, _, cleanup) = suite()
        defer { cleanup() }
        settings.alertsPaused = true
        settings.quietHoursOn = true
        settings.alertCPUMinutes = 1
        settings.warningLevels = WarningLevels(cpu: 50, disk: 70)
        settings.processOrder = .name
        settings.scanSchedule = .daily
        DeeperSettingsSwitch.override = false
        defer { DeeperSettingsSwitch.override = true }
        try check(settings.alertTuning == .standard && settings.alertMute == AlertMute() && settings.appliedWarningLevels == .standard, "alerts are as before")
        try check(settings.openingProcessSort == .main && settings.scanSchedule == .off, "so are the list and the schedule")
        try check(ScanSchedule.offered == [.off, .weekly, .monthly], "three steps")
        try check(!AppSettings.resetCopy(namesLook: false).message.contains("quiet hours"), "Reset names nothing the page does not show")
    }
}
