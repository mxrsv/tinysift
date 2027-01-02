import Foundation
import IOKit.ps
import Observation

/// `Scan automatically` (CA2): how often TinySift reads the Mac for space to clean.
enum ScanSchedule: String, CaseIterable, Sendable {
    case off, daily, weekly, biweekly, monthly

    /// The steps Smart Clean's own button offers (S24); Settings › Clean offers every one (S3).
    static let quick: [ScanSchedule] = [.off, .weekly, .monthly]

    var title: String {
        switch self {
        case .off: "Off"
        case .daily: "Every day"
        case .weekly: "Every week"
        case .biweekly: "Every 2 weeks"
        case .monthly: "Every month"
        }
    }

    /// The step's name on the Smart Clean sheet's button (`Auto: Weekly`).
    var shortTitle: String {
        switch self {
        case .off: "Off"
        case .daily: "Daily"
        case .weekly: "Weekly"
        case .biweekly: "2 weeks"
        case .monthly: "Monthly"
        }
    }

    /// How long after the last finished scan the next one is due; `nil` for Off.
    var interval: TimeInterval? { days.map { TimeInterval($0 * 24 * 60 * 60) } }

    /// The same in calendar days.
    var days: Int? {
        switch self {
        case .off: nil
        case .daily: 1
        case .weekly: 7
        case .biweekly: 14
        case .monthly: 30
        }
    }
}

/// Where the Mac gets its power from (CA2: a scheduled scan runs on mains power only), behind a protocol so checks fake it.
@MainActor protocol PowerSource {
    /// Mains power. A Mac without a battery always has it, whatever the system says; a Mac with one whose power cannot be read counts as
    /// not on mains.
    var isOnMains: Bool { get }
}

/// The system's own answer: the type of the power source now providing power.
struct SystemPowerSource: PowerSource {
    var hasBattery = NavigationSections.macHasBattery

    var isOnMains: Bool {
        let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        let providing = info.flatMap { IOPSGetProvidingPowerSourceType($0)?.takeUnretainedValue() as String? }
        return Self.isOnMains(providing: providing, hasBattery: hasBattery)
    }

    /// A desktop Mac is on mains even when its power source cannot be read; a Mac with a battery is when the source providing power says so.
    static func isOnMains(providing: String?, hasBattery: Bool) -> Bool {
        !hasBattery || providing == kIOPSACPowerValue
    }
}

/// What the schedule remembers across launches: when its own scan last finished and whether its alert's episode is still going. Facts
/// and not settings, so Reset leaves them.
struct ScheduledScanStore {
    static let lastRunKey = "scheduledScan.lastRunAt"
    static let alertFiredKey = "scheduledScan.alertFired"
    static let lastAttemptKey = "scheduledScan.lastAttemptAt"
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var lastRunAt: Date? {
        get { (defaults.object(forKey: Self.lastRunKey) as? Double).map(Date.init(timeIntervalSince1970:)) }
        nonmutating set {
            if let newValue { defaults.set(newValue.timeIntervalSince1970, forKey: Self.lastRunKey) } else { defaults.removeObject(forKey: Self.lastRunKey) }
        }
    }

    /// When the schedule last started a scan, kept across launches so a failed scan waits `retryAfter` even after a restart (CA2).
    var lastAttemptAt: Date? {
        get { (defaults.object(forKey: Self.lastAttemptKey) as? Double).map(Date.init(timeIntervalSince1970:)) }
        nonmutating set {
            if let newValue { defaults.set(newValue.timeIntervalSince1970, forKey: Self.lastAttemptKey) } else { defaults.removeObject(forKey: Self.lastAttemptKey) }
        }
    }

    var alertFired: Bool {
        get { defaults.bool(forKey: Self.alertFiredKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.alertFiredKey) }
    }
}

/// When a scheduled scan may start (CA2). Pure: the caller hands it the clock, the power and the quiet.
enum ScheduledScanRule {
    enum Verdict: Equatable { case off, waitsForFirstScan, notDue, onBattery, busy, start }

    /// A Mac never scanned, whose first scan still asks about Full Disk Access: the schedule leaves that scan, and its question, to the
    /// person (settings-redesign S17). A Mac scanned before keeps its schedule.
    static func waitsForFirstScan(asksAccess: Bool, lastFinished: Date?) -> Bool { asksAccess && lastFinished == nil }

    /// Due the schedule's days after the last finished scan, by hand or scheduled; never scanned is due. A last scan dated in the future (the
    /// clock was set back) cannot be trusted and counts as due. With an hour (`Time`, R3)
    /// it falls due at that hour of the due day; once that moment has passed it stays due (a missed hour runs at the first chance, SA4).
    /// Then it needs mains power, unless `Only on power` is off, and a quiet app.
    static func verdict(schedule: ScanSchedule, lastFinished: Date?, now: Date, onMains: Bool, quiet: Bool, hour: Int? = nil,
                        needsPower: Bool = true, calendar: Calendar = .current) -> Verdict {
        guard schedule.interval != nil else { return .off }
        if let due = dueMoment(schedule: schedule, lastFinished: lastFinished, now: now, hour: hour, calendar: calendar), now < due { return .notDue }
        guard onMains || !needsPower else { return .onBattery }
        return quiet ? .start : .busy
    }

    /// The moment the period's scan falls due: the last finished scan plus the schedule's days, moved to `hour` o'clock of that day when an hour
    /// is set. `nil` when it is due whatever the clock says: never scanned, or the last scan dated in the future. `nil` for Off as well.
    static func dueMoment(schedule: ScanSchedule, lastFinished: Date?, now: Date, hour: Int?, calendar: Calendar = .current) -> Date? {
        guard let interval = schedule.interval, let days = schedule.days, let lastFinished, lastFinished <= now else { return nil }
        guard let hour else { return lastFinished.addingTimeInterval(interval) }
        // Calendar days, so a daylight-saving change between the two scans keeps the due day the card names.
        let day = calendar.date(byAdding: .day, value: days, to: lastFinished) ?? lastFinished.addingTimeInterval(interval)
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
    }

    /// When the next scheduled scan falls due, for the line under Settings › Clean's schedule: `dueMoment`, or now when that has passed or there is none (the same cases `verdict` counts as due); a failed attempt pushes it
    /// to `retryAfter` after that attempt, as `ScheduledScan.check` waits. `nil` for Off.
    static func nextDue(schedule: ScanSchedule, lastFinished: Date?, lastAttempt: Date? = nil, now: Date, hour: Int? = nil,
                        calendar: Calendar = .current) -> Date? {
        guard schedule.interval != nil else { return nil }
        var due = max(now, dueMoment(schedule: schedule, lastFinished: lastFinished, now: now, hour: hour, calendar: calendar) ?? now)
        if let retry = retryMoment(lastAttempt: lastAttempt, lastFinished: lastFinished, now: now) { due = max(due, retry) }
        return due
    }

    /// Until when a scan that was started and did not finish holds the next one; nil when a scan finished since. An attempt or a finish dated
    /// in the future (the clock was set back) proves nothing.
    static func retryMoment(lastAttempt: Date?, lastFinished: Date?, now: Date) -> Date? {
        guard let lastAttempt, lastAttempt <= now else { return nil }
        if let lastFinished, lastFinished <= now, lastFinished >= lastAttempt { return nil }
        return lastAttempt.addingTimeInterval(ScheduledScan.retryAfter)
    }
}

/// CA2 at work: now and then it asks the rule whether a scan is due, and when it is starts the read-only Clean scan the user's own
/// button starts (`AppState.startScheduledCleanScan`). It holds no engine and sends no preview or clean request: the only thing it can
/// start is `CleanState`'s scan. A missed scan needs no rule of its own: the app was not running, so the last scan is still old and the
/// first check after the next start finds it due.
@MainActor final class ScheduledScan {
    /// How long a scan that failed waits before the next try. A scan the user stops is not retried: it counts as this period's run.
    nonisolated static let retryAfter: TimeInterval = 24 * 60 * 60
    /// The app is given a moment after launch before the first check, and then looks this often.
    static let firstCheck: Duration = .seconds(30)
    static let checkEvery: Duration = .seconds(10 * 60)

    private let settings: AppSettings
    private let state: AppState
    private let power: any PowerSource
    private let store: ScheduledScanStore
    private let now: () -> Date
    private var running: Task<Void, Never>?
    /// The running scan was stopped by the schedule itself (it was switched Off), not by the user: it counts for nothing and says nothing.
    private var stoppedBySchedule = false
    private var timer: Task<Void, Never>?
    /// What the app does with a finished scan's figure: the scan alert.
    var onFinished: @MainActor (_ found: CleanLastScan) async -> Void = { _ in }

    init(settings: AppSettings, state: AppState, power: any PowerSource, store: ScheduledScanStore,
         now: @escaping () -> Date = Date.init) {
        self.settings = settings
        self.state = state
        self.power = power
        self.store = store
        self.now = now
    }

    /// The last finished scan, by hand (Clean's kept result) or scheduled.
    var lastFinished: Date? { Self.lastFinished(lastScan: state.clean.lastScan?.finishedAt, store: store) }

    /// The later of Clean's kept result and the schedule's own last run; Settings › Clean reads it the same way.
    /// A scan a low disk started is not the schedule's: it would put off the schedule's own Clean every time the disk stays low.
    static func lastFinished(lastScan: Date?, store: ScheduledScanStore) -> Date? {
        [LowSpaceStore(defaults: store.defaults).byTheScheduleOrHand(lastScan), store.lastRunAt].compactMap { $0 }.max()
    }

    func verdict() -> ScheduledScanRule.Verdict {
        guard settings.scanSchedule != .off else { return .off }
        guard !ScheduledScanRule.waitsForFirstScan(asksAccess: state.permissions.asksBeforeScan, lastFinished: lastFinished) else { return .waitsForFirstScan }
        return ScheduledScanRule.verdict(schedule: settings.scanSchedule, lastFinished: lastFinished, now: now(),
                                         onMains: power.isOnMains, quiet: state.isQuietForScheduledScan,
                                         hour: settings.scanHour, needsPower: settings.scanNeedsPower)
    }

    /// Starts the scan when it is due on mains power with nothing running. The returned task ends when the scan and its record have.
    @discardableResult
    func check() -> Task<Void, Never>? {
        guard running == nil, verdict() == .start else { return nil }
        if let retry = ScheduledScanRule.retryMoment(lastAttempt: store.lastAttemptAt, lastFinished: lastFinished, now: now()), now() < retry { return nil }
        guard let scan = state.startScheduledCleanScan() else { return nil }
        let started = now()
        store.lastAttemptAt = started
        stoppedBySchedule = false
        let task = Task { [weak self] in
            await scan.value
            await self?.finish(startedAt: started)
        }
        running = task
        return task
    }

    /// A scan that finished is the last scan the app shows (`CleanState.lastScan`). One the user stopped counts as this period's run (no
    /// retry until the next is due) and reports nothing; one that failed leaves no new scan and is tried again after `retryAfter`. One
    /// stopped because the schedule went Off counts for nothing.
    private func finish(startedAt started: Date) async {
        running = nil
        // Also after a stop or a failure, which leave an earlier scheduled scan's ticks still held for a sheet opened meanwhile.
        state.showDeferredStartIfOpen()
        let byUser = !stoppedBySchedule
        stoppedBySchedule = false
        guard let found = state.clean.lastScan, found.finishedAt >= started else {
            if byUser, state.clean.scanCancelled { store.lastRunAt = now() }
            return
        }
        store.lastRunAt = found.finishedAt
        if byUser, settings.scanSchedule != .off { await onFinished(found) }
    }

    /// Switching the schedule Off while its scan runs stops that scan (never the user's own: a scan they queued behind it still runs).
    private func stopRunningScan() {
        guard running != nil else { return }
        stoppedBySchedule = true
        state.clean.cancelKeepingQueue()
    }

    /// Looks shortly after launch (a missed scan runs at this start), then regularly, and at once when the schedule is changed.
    func start() {
        syncTimer(initialDelay: Self.firstCheck)
        observeSchedule()
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    private func syncTimer(initialDelay: Duration) {
        timer?.cancel()
        guard settings.scanSchedule != .off else {
            timer = nil
            return
        }
        timer = Task { [weak self] in
            try? await Task.sleep(for: initialDelay, tolerance: .seconds(5))
            while !Task.isCancelled {
                self?.check()
                try? await Task.sleep(for: Self.checkEvery, tolerance: .seconds(60))
            }
        }
    }

    private func observeSchedule() {
        withObservationTracking {
            _ = settings.scanSchedule
            // A new hour or power rule can make the scan due now (R3, R4).
            _ = settings.scanHour
            _ = settings.scanNeedsPower
            _ = settings.scanAlsoCleans
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if self.settings.scanSchedule == .off || !self.settings.scanAlsoCleans { self.state.clean.stopUnattendedRun(of: .schedule) }
                // Off ends the period: a failure's wait does not carry into the schedule the user turns on next.
                if self.settings.scanSchedule == .off {
                    self.stopRunningScan()
                    self.store.lastAttemptAt = nil
                    self.stop()
                } else if self.timer == nil {
                    self.syncTimer(initialDelay: Self.checkEvery)
                }
                self.check()
                self.observeSchedule()
            }
        }
    }
}

extension AppState {
    /// CA2: nothing is running that a scan could disturb, and the user is not in the middle of anything. No scan of any page, no write (a
    /// clean, an uninstall, Homebrew, a worktree move, a Kept-paths edit) and no action; nothing the person holds in Smart Clean, Projects
    /// or Browsers (`CleanState.holdsUser`, each page's own state, IS1), nor a browser asked to quit for its Clean; no sheet or welcome card open on a
    /// visible window (the scan would replace Review's list or the card's, or hold up the Clean of another); and the Mac awake (a dark wake is not the
    /// user's time). Not quiet now means the next check tries again.
    var isQuietForScheduledScan: Bool {
        runningScans.isEmpty && runningWrite(besides: .storage) == nil && !actions.isRunning
            && !([clean] + pageCleanStates).contains(where: \.holdsUser) && !uninstall.isOpen && !browsers.isWorking
            && !(windowReads && (screen.isCleanSurface || screen == .largeFiles || boardSheet != nil || firstCleanStage != nil))
            && !asleep && !importsSettings && everything.phase != .running
    }

    /// Smart Clean is on a visible window: a scheduled scan's ticks wait for no other open, so tick now what a hand scan would have
    /// (`CleanState.applyDeferredStart`, which does nothing while a scan runs or once the ticks were shown).
    func showDeferredStartIfOpen() {
        // Scan Everything takes a scan it found running as its own, and the person pressed that one; its sheet counts it also after a Stop.
        let shows = screen.isCleanSurface || boardSheet?.kind == .review || boardSheet?.kind == .everything || firstCleanStage != nil
        if everything.phase == .running || (windowReads && shows) { clean.applyDeferredStart() }
    }

    /// What follows a finished scheduled scan: the schedule's own Clean when the person turned it on, then one notice. A Clean's words are
    /// also shown in the app until dismissed, since files moved and macOS may not be allowed to say so.
    func scheduledScanFinished(sayFound: @escaping () async -> Void, say: @escaping (String) async -> Void) async {
        let isOn = { ScheduledCleanSwitch.isOn && self.settings.scanAlsoCleans && self.settings.scanSchedule != .off }
        let isQuiet = { self.isQuietForScheduledScan }
        await ScheduledCleanFlow(
            isOn: isOn,
            isQuiet: isQuiet,
            clean: {
                let outcome = await self.clean.cleanUnattended(for: .schedule, stillWanted: { isOn() && isQuiet() && self.leftOutFoldersStand })
                // A sheet opened while it ran could not take the held ticks then.
                self.showDeferredStartIfOpen()
                return outcome
            },
            sayFound: sayFound,
            say: { words in
                // A run that broke off has its own notice already (`CleanState.execute`).
                if words != ScheduledCleanCopy.unknown { self.actions.post(ActionNotice(tone: .info, text: words, staysUntilDismissed: true)) }
                await say(words)
            },
            amount: CleanCopy.bytes
        ).scanFinished()
    }

    /// The scan the user's own button starts (Overview's `Find space to clean`) without opening a page: Smart Clean's one scan of every
    /// category by ID. Core reads it only; the scan is `CleanState`'s `cleanDiscover`,
    /// which finds and lists, and `nil` is returned where it did not start. CA2: it ticks nothing (`selecting: false`); its figure is still what a
    /// hand scan's start selection would free, so the last scan the app shows is the same.
    func startScheduledCleanScan() -> Task<Void, Never>? {
        firstCleanGivesWay()
        return clean.scan(categoryIDs: clean.smartScanIDs, selecting: false)
    }
}

/// The words of `Scan automatically`: Settings › Clean's rows and the Smart Clean sheet's button.
enum ScanScheduleCopy {
    static let title = "Scan automatically"
    static let howOften = "How often"
    static let notify = "Notify me when it finds at least"
    static let notBefore = "Don’t start before"
    static let noHour = "Not set"
    static let power = "Only while plugged in"
    /// The whole promise of a scheduled scan: it reads, and removes nothing.
    static let note = "Only looks for space; you choose what to clean."
    static let moreInSettings = "More in Settings…"
    static let buttonHelp = "How often TinySift looks for space by itself"
    static let notAsked = "macOS hasn’t been asked to allow TinySift’s notifications."
    static let allow = "Allow Notifications…"

    /// The Smart Clean sheet's button: `Auto: Off`, `Auto: Weekly`.
    static func button(_ schedule: ScanSchedule) -> String { "Auto: \(schedule.shortTitle)" }

    /// The button's menu: the steps, the one in use checked, then the rest of the schedule in Settings › Clean.
    static func menu(_ schedule: ScanSchedule, pick: @escaping (ScanSchedule) -> Void, settings: @escaping () -> Void) -> [LookMenuItem] {
        // A step only Settings offers is listed while it is the one in use, so the menu always checks one.
        ScanSchedule.allCases.filter { ScanSchedule.quick.contains($0) || $0 == schedule }.map { step in
            LookMenuItem(title: step.title, checked: step == schedule, section: title) { pick(step) }
        } + [LookMenuItem(title: moreInSettings, action: settings)]
    }

    /// `12:00`: the hour in 24-hour form, whatever the Mac's region, like the line's English dates.
    static func clock(_ hour: Int) -> String { String(format: "%02d:00", hour) }
}

/// The schedule's next step, said under `How often`, then what a scan does. Pure: the view hands it the facts.
struct ScanScheduleFacts {
    var schedule: ScanSchedule
    var hour: Int?
    var needsPower = true
    var hasBattery = true
    var onMains = true
    var lastFinished: Date?
    var lastAttempt: Date?
    var scanning = false
    /// The first scan still asks about Full Disk Access (`PermissionsState.asksBeforeScan`).
    var asksAccess = false
    /// The schedule also cleans, so its promise is no longer to only look.
    var alsoCleans = false

    func note(now: Date, calendar: Calendar = .current) -> String {
        [next(now: now, calendar: calendar), alsoCleans ? ScheduledCleanCopy.note : ScanScheduleCopy.note].compactMap { $0 }.joined(separator: " ")
    }

    /// Nil when Off. A date only while the clock is what the scan waits for; past it, what it waits for instead.
    func next(now: Date, calendar: Calendar = .current) -> String? {
        guard schedule != .off else { return nil }
        // A scan running now, the schedule's or one pressed by hand, is this period's scan.
        if scanning { return "Scanning now." }
        if ScheduledScanRule.waitsForFirstScan(asksAccess: asksAccess, lastFinished: lastFinished) { return "Starts after your first scan." }
        guard let due = ScheduledScanRule.nextDue(schedule: schedule, lastFinished: lastFinished, lastAttempt: lastAttempt, now: now, hour: hour,
                                                  calendar: calendar) else { return nil }
        if due > now {
            let failed = lastAttempt.map { $0 <= now && $0 > (lastFinished ?? .distantPast) } == true
            return "\(failed ? "The last try failed. " : "")Next: \(Self.day(due, timeZone: calendar.timeZone))."
        }
        if needsPower, hasBattery, !onMains { return "Due now, once your Mac is plugged in." }
        return "Due now, once TinySift isn’t in use."
    }

    /// `Mon, Dec 28`: English whatever the Mac's region, like Clean's other dates.
    static func day(_ date: Date, timeZone: TimeZone = .current) -> String {
        date.formatted(Date.FormatStyle(locale: Locale(identifier: "en_US_POSIX"), timeZone: timeZone).month(.abbreviated).day().weekday(.abbreviated))
    }
}
