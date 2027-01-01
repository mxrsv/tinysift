import Foundation
import IOKit.ps
import TinyEngine

/// CA2 and the scan row of AL1 (AC14) over a fake clock, a fake power source and the fake
/// cleanup engine: a scan starts only when it is due, on mains power and with nothing running; a scan missed while the app was off runs
/// at the next start; Off never scans; the engine is never asked to preview or clean; the alert fires once per episode at its level.
@MainActor enum ScheduledScanTests {
    static func run() async throws {
        try await offNeverScans()
        try await aScanStartsOnlyWhenDueOnMainsAndQuiet()
        try await aMonthIsThirtyDaysAndAHandScanCounts()
        try await aScanMissedWhileTheAppWasOffRunsAtTheNextStart()
        try await aFailedScanIsTriedAgainLater()
        try await aScheduledScanSelectsNothingAndAHandScanStillPreselects()
        try await theSmartCleanScanIsTheOneByID()
        try await aScanOfSomeCategoriesKeepsTheHeldStart()
        try await theAlertFiresOncePerEpisodeAtItsLevel()
        try await aScanNeedsTheUserToBeAway()
        try await theFirstOpenAfterAScheduledScanTicksWhatAHandScanWould()
        try await aStoppedScanCountsAndAFailedOneWaitsADay()
        try await switchingOffStopsTheRunningScanQuietly()
        try await switchingOffKeepsTheScanTheUserQueued()
        try await handScansAndCleansEndTheEpisodeButNeverFireIt()
        try theDesktopMacIsOnMainsWhenItsPowerCannotBeRead()
        try theNextScanFallsDueWhenTheRuleSaysSo()
        try theHourAndThePowerSwitchMoveTheDueMoment()
        try await theCardsSettingsReachTheScheduler()
        try await aSheetOpenedDuringTheScanGetsItsTicks()
        try await theSheetThatComesBackKeepsItsTicks()
        try await aCleanThatEndedHoldsTheScheduleForADay()
        try await theSchedulesCleanKeepsTheFigureAndTheTicksLeft()
        try await aSheetOpenedDuringTheCleanGetsItsTicks()
        try await aPersonBackWhileCoreAnswersIsNotCleanedUnder()
        try await turningItOffStopsTheSchedulesCleanOnly()
        try await whatVanishedByItselfDidNotStay()
        try await theFirstScanIsThePersons()
        try await turningTheScheduleOnAsksForNotifications()
        try theSheetsMenuSetsTheSameSchedule()
        try theLineSaysWhenTheNextScanComes()
        print(
            "PASS: 30 scheduled scan checks (the schedule's own Clean keeps the figure and the ticks left, an open sheet gets them, a person back in the app or turning it off stops it, the hour and Only on power move the due moment and reach the scheduler, the line in Settings says when the next scan comes, the sheet's menu sets the same schedule, turning it on asks macOS for notifications, a sheet opened during the scan gets its ticks, Off never scans, due and mains and quiet, a month and a scan by hand, a missed scan at the next start, a failed scan retried later, a scheduled scan ticks nothing and a hand scan still preselects, a scan of some categories keeps the held start, Smart Clean's scan by ID, the alert once per episode at its level, the user's ticks, result, page, window and sleep keep it away, the first open after a scheduled scan ticks a hand scan's start once, a stopped scan counts and a failed one waits a day, Off stops the running scan with no alert and keeps the scan the user queued behind it, hand scans and cleans end the alert's episode and never fire it, a desktop Mac is on mains, Smart Clean's next-scan date agrees with the rule; the engine got no preview or clean request)"
        )
    }

    typealias T = CleanTests
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)
    private static let day: TimeInterval = 24 * 60 * 60
    private static let gigabyte: UInt64 = 1_000_000_000

    @MainActor final class FakePower: PowerSource {
        var isOnMains = true
    }

    /// A category Smart Clean's scan asks for (`SmartCleanPlaces.scanIDs`): a scheduled scan reads only those.
    private static let scannedID = "user-caches"

    /// `CleanLastScanTests.categories()` under a category the scheduled scan reads: 9 GB in four items, one nested in another.
    private static func categories() -> [FfiCleanCategory] {
        [T.category(scannedID, candidates: [T.candidate("a", size: 3 * gigabyte, path: "/u/a"),
                                            T.candidate("a-child", size: 1 * gigabyte, path: "/u/a/child"),
                                            T.candidate("b", size: 2 * gigabyte, path: "/u/b"),
                                            T.candidate("c", size: 4 * gigabyte, path: "/u/c")])]
    }

    /// One launch of the app: settings, state, the schedule and its store over defaults that outlive it, a fake clock and power.
    @MainActor private final class Launch {
        let settings: AppSettings
        let state: AppState
        let engine: FakeCleanEngine
        let power = FakePower()
        let scan: ScheduledScan
        let store: ScheduledScanStore
        /// Where a check's Clean writes its marker and run report: a temporary folder, never Application Support.
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-scheduled-scan-\(UUID().uuidString)")

        init(defaults: UserDefaults, permissions: PermissionsState? = nil, clock: @escaping () -> Date) {
            settings = AppSettings(defaults: defaults)
            engine = FakeCleanEngine()
            state = AppState(processEngine: ScriptedProcessEngine(), cleanEngine: engine, markerDirectory: directory, permissions: permissions, cleanDefaults: defaults, now: clock, settings: settings)
            state.clean.runRecorder.store = CleanRunReportStore(directory: directory.appendingPathComponent("clean-runs"))
            state.clean.runRecorder.readFreeSpace = { nil }
            state.clean.runRecorder.settleDelay = .zero
            store = ScheduledScanStore(defaults: defaults)
            scan = ScheduledScan(settings: settings, state: state, power: power, store: store, now: clock)
        }

        /// Runs a check and waits for the scan it started; true when one started.
        func check() async -> Bool {
            guard let task = scan.check() else { return false }
            await task.value
            return true
        }

        var discoveries: Int { get async { await engine.discoveryCount } }
    }

    private static func suite() -> (UserDefaults, () -> Void) {
        let name = "tinysift-scheduled-scan-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        return (defaults, { defaults.removePersistentDomain(forName: name) })
    }

    /// `check` for a condition that has to await.
    private static func expect(_ condition: @autoclosure () async -> Bool, _ message: String) async throws {
        let holds = await condition()
        try check(holds, message)
    }

    private static func theEngineWasOnlyAskedToScan(_ engine: FakeCleanEngine, _ what: String) async throws {
        let log = await engine.callLog
        let executed = await engine.executed
        let previews = await engine.previewRequests
        try check(executed.isEmpty && previews.isEmpty && Set(log).isSubset(of: ["discover", "protection"]),
                  "\(what): the engine got discover and protection reads only, never a preview or a clean, got \(log)")
    }

    private static func offNeverScans() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        var clock = start
        let launch = Launch(defaults: defaults, clock: { clock })
        try check(launch.settings.scanSchedule == .off, "Off by default (CA2)")
        for step in 0..<3 {
            clock = start.addingTimeInterval(Double(step) * 400 * day)
            try await expect(await !launch.check() && launch.scan.verdict() == .off, "Off never scans, \(step * 400) days on")
        }
        try await expect(await launch.discoveries == 0, "Off: the engine was never asked")
        try await theEngineWasOnlyAskedToScan(launch.engine, "Off")
    }

    /// Due, mains power and a quiet app are each needed; a scan that is running or a review the user holds in Clean keeps it away.
    private static func aScanStartsOnlyWhenDueOnMainsAndQuiet() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        var clock = start
        let launch = Launch(defaults: defaults, clock: { clock })
        await launch.engine.useCategories(categories())
        launch.settings.scanSchedule = .weekly
        launch.power.isOnMains = false
        try await expect(await !launch.check() && launch.scan.verdict() == .onBattery, "never scanned is due, but not on battery")
        launch.power.isOnMains = true
        // Something runs: a scan the user started.
        await launch.engine.holdDiscovery()
        let users = launch.state.clean.scan()
        try check(launch.scan.verdict() == .busy && launch.scan.check() == nil, "a scan running keeps it away")
        await launch.engine.releaseDiscovery()
        await users?.value
        // The user's scan finished: by hand counts, so it is not due now.
        try check(launch.scan.verdict() == .notDue, "a scan by hand is the last scan, nothing is due")
        clock = start.addingTimeInterval(8 * day)
        launch.state.clean.reviewing = true
        try check(launch.scan.verdict() == .busy, "a review open in Clean keeps it away")
        launch.state.clean.reviewing = false
        let before = await launch.discoveries
        try await expect(await launch.check(), "due, on mains, quiet: it starts")
        try await expect(await launch.discoveries == before + 1, "exactly one scan")
        let finished = launch.state.clean.lastScan
        try check(finished?.finishedAt == clock && launch.store.lastRunAt == clock, "its result is the last scan the app shows, and the time is recorded")
        try await expect(await !launch.check() && launch.scan.verdict() == .notDue, "then it is not due again")
        clock = start.addingTimeInterval(14 * day)
        try await expect(await !launch.check(), "six days later it is still not due")
        clock = start.addingTimeInterval(15 * day)
        try await expect(await launch.check(), "seven days after the scheduled scan it is due again")
        try await theEngineWasOnlyAskedToScan(launch.engine, "weekly")
    }

    private static func aMonthIsThirtyDaysAndAHandScanCounts() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        var clock = start
        let launch = Launch(defaults: defaults, clock: { clock })
        await launch.engine.useCategories(categories())
        launch.settings.scanSchedule = .monthly
        await launch.state.clean.scan()?.value
        launch.state.clean.toggle(category: scannedID)
        clock = start.addingTimeInterval(29 * day)
        try await expect(await !launch.check(), "29 days after a scan by hand a month is not up")
        clock = start.addingTimeInterval(30 * day)
        try await expect(await launch.check(), "30 days after it is due")
        launch.settings.scanSchedule = .weekly
        clock = start.addingTimeInterval(36 * day)
        try await expect(await !launch.check(), "a scheduled scan restarts the count for the week as well")
        try await theEngineWasOnlyAskedToScan(launch.engine, "monthly")
    }

    /// The app was off when the scan fell due: the next launch finds the last scan old and runs it at its first check.
    private static func aScanMissedWhileTheAppWasOffRunsAtTheNextStart() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        var clock = start
        let first = Launch(defaults: defaults, clock: { clock })
        await first.engine.useCategories(categories())
        first.settings.scanSchedule = .weekly
        try await expect(await first.check(), "the first scan runs")
        // The app quits; it is off for 10 days, with the clock past the due time.
        clock = start.addingTimeInterval(10 * day)
        let second = Launch(defaults: defaults, clock: { clock })
        await second.engine.useCategories(categories())
        second.power.isOnMains = false
        try check(second.settings.scanSchedule == .weekly && second.scan.lastFinished == start, "the next launch reads the schedule and the last scan")
        try await expect(await !second.check(), "at that start it is on battery: not yet")
        second.power.isOnMains = true
        try await expect(await second.check(), "the first check on mains power runs the scan that was missed")
        try check(second.store.lastRunAt == clock, "and records it")
    }

    private static func aFailedScanIsTriedAgainLater() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        var clock = start
        let launch = Launch(defaults: defaults, clock: { clock })
        await launch.engine.useCategories(categories())
        launch.settings.scanSchedule = .weekly
        await launch.engine.failDiscover(with: .Io(detail: "disk"))
        try await expect(await launch.check(), "it starts")
        try check(launch.store.lastRunAt == nil && launch.state.clean.lastScan == nil, "a scan that failed leaves no last scan")
        await launch.engine.failDiscover(with: nil)
        clock = start.addingTimeInterval(2 * 60 * 60)
        try await expect(await !launch.check(), "it does not try again within hours")
        let relaunch = Launch(defaults: defaults, clock: { clock })
        await relaunch.engine.useCategories(categories())
        try await expect(await !relaunch.check(), "nor after a restart within the day: the wait is kept across launches")
        try check(ScheduledScan.retryAfter == day, "a failed scan waits a day")
        clock = start.addingTimeInterval(ScheduledScan.retryAfter + 60)
        try await expect(await launch.check() && launch.store.lastRunAt == clock, "it tries again after a day and finishes")
    }

    /// CA2: a scheduled scan leaves the selection empty while its figure is still the last scan the app shows; a scan by hand shows the
    /// same figure. Neither sends a preview or a clean.
    private static func aScheduledScanSelectsNothingAndAHandScanStillPreselects() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        var clock = start
        let launch = Launch(defaults: defaults, clock: { clock })
        await launch.engine.useCategories(categories())
        launch.settings.scanSchedule = .weekly
        try await expect(await launch.check(), "scheduled scan runs")
        let clean = launch.state.clean
        try check(clean.selection.isEmpty && clean.discovery != nil, "after a scheduled scan nothing is ticked and the result is held")
        try check(clean.holdsUnshownStart, "and it says that it holds ticks nobody has seen, for Smart Clean's tile (D271)")
        let scheduledFigure = clean.lastScan?.bytes
        try check(scheduledFigure != nil, "its figure is the last scan the app shows, got \(String(describing: clean.lastScan))")
        try await theEngineWasOnlyAskedToScan(launch.engine, "scheduled")
        clock = start.addingTimeInterval(1 * day)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(clean.lastScan?.bytes == scheduledFigure, "a scan by hand shows the same figure")
        try check(!clean.holdsUnshownStart, "and holds nothing back")
        let (otherDefaults, otherCleanup) = suite()
        defer { otherCleanup() }
        let other = Launch(defaults: otherDefaults, clock: { start })
        await other.engine.useCategories(categories())
        other.settings.scanSchedule = .weekly
        try await expect(await other.check(), "scheduled scan runs")
        try check(other.state.clean.holdsUnshownStart, "held until someone looks")
        other.state.clean.removedElsewhere(paths: other.state.clean.categories.flatMap(\.candidates).map(\.path))
        try check(!other.state.clean.holdsUnshownStart, "but not once another page removed all of it")
    }

    /// CA2: a scan of some categories (the Browsers page's) after a scheduled scan nobody has looked at keeps that scan's held start, as
    /// a first open would have shown it: Smart Clean's ticks and Last scan stay what the scheduled scan found, never nothing.
    private static func aScanOfSomeCategoriesKeepsTheHeldStart() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let clock = start
        let launch = Launch(defaults: defaults, clock: { clock })
        let caches = T.category(BrowsersPageModel.cachesID, candidates: [T.candidate("bc", size: 1 * gigabyte, path: "/u/Caches/Browser")])
        await launch.engine.useCategories(categories() + [caches])
        launch.settings.scanSchedule = .weekly
        try await expect(await launch.check(), "scheduled scan runs")
        let clean = launch.state.clean
        let scheduledFigure = clean.lastScan?.bytes
        try check(clean.selection.isEmpty && (scheduledFigure ?? 0) > 0, "the scheduled scan ticks nothing and holds a figure, got \(String(describing: scheduledFigure))")
        await clean.scan(categoryIDs: BrowsersPageModel.categoryIDs)?.value
        try check(Set(["a", "b", "c"]).isSubset(of: clean.selection), "a scan of the Browsers page's categories keeps the held start, got \(clean.selection.sorted())")
        try check(clean.lastScan?.bytes == scheduledFigure, "Last scan keeps the scheduled scan's figure, got \(String(describing: clean.lastScan))")
    }

    /// The scan is the one `Find space to clean` starts: every category by ID, never an empty list.
    private static func theSmartCleanScanIsTheOneByID() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let clock = start
        let launch = Launch(defaults: defaults, clock: { clock })
        launch.settings.scanSchedule = .weekly
        try await expect(await launch.check(), "it starts")
        let requested = await launch.engine.requestedIDs
        try check(requested == [SmartCleanPlaces.scanIDs], "the request names every category of the card screens, got \(requested.map(\.count))")
        try await theEngineWasOnlyAskedToScan(launch.engine, "Smart Clean")
    }

    /// AL1, AL3: found at least the level (5 GB), the notice goes out once; the same episode stays quiet; a scan under the level ends it;
    /// the alert switched off says nothing; a click opens Smart Clean.
    private static func theAlertFiresOncePerEpisodeAtItsLevel() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        var clock = start
        let launch = Launch(defaults: defaults, clock: { clock })
        let notifier = FakeNotifier(status: .allowed)
        let alerts = AlertMonitor(settings: launch.settings, notifier: notifier, scanStore: launch.store)
        launch.scan.onFinished = { found in
            guard found.isUpperBound != true else { return }
            await alerts.scheduledScanFinished(bytes: found.bytes, isLowerBound: found.isLowerBound)
        }
        launch.settings.scanSchedule = .weekly
        func small(_ gigabytes: Double) -> [FfiCleanCategory] {
            [T.category(scannedID, candidates: [T.candidate("a", size: UInt64(gigabytes * Double(gigabyte)), path: "/u/a")])]
        }
        try check(launch.settings.alertLevels[.scheduledScan] == 5 && launch.settings.alertsNotifying.contains(.scheduledScan),
                  "the alert starts on at 5 GB (AL1)")
        await launch.engine.useCategories(small(4.9))
        try await expect(await launch.check(), "scan 1 runs")
        try check(notifier.posted.isEmpty, "4.9 GB is under the level: no notice")
        clock = start.addingTimeInterval(8 * day)
        await launch.engine.useCategories(small(5))
        try await expect(await launch.check(), "scan 2 runs")
        try check(notifier.posted.count == 1 && notifier.posted.first?.kind == .scheduledScan, "5 GB reaches the level: one notice")
        try check(notifier.posted.first?.title == "Scheduled scan found space" && notifier.posted.first?.body.contains("Nothing was removed") == true,
                  "it says what the scan found and that nothing was removed, got \(String(describing: notifier.posted.first))")
        clock = start.addingTimeInterval(16 * day)
        await launch.engine.useCategories(small(9))
        try await expect(await launch.check(), "scan 3 runs")
        try check(notifier.posted.count == 1, "still found: the same episode, no second notice")
        // What starts ticked reaches the level, and the words say everything the sheet lists too.
        let more = AlertCopy.scanNotice(bytes: 6 * gigabyte, isLowerBound: false, found: CleanFound(bytes: 14 * gigabyte))
        try check(more.body == "Found \(CleanCopy.bytes(14 * gigabyte)), \(CleanCopy.bytes(6 * gigabyte)) ready to clean. Nothing was removed.",
                  "both figures, as Smart Clean's tile says them, got \(more.body)")
        // A relaunch keeps the episode.
        let relaunch = Launch(defaults: defaults, clock: { clock })
        let relaunchAlerts = AlertMonitor(settings: relaunch.settings, notifier: notifier, scanStore: relaunch.store)
        await relaunchAlerts.scheduledScanFinished(bytes: 9 * gigabyte, isLowerBound: false)
        try check(notifier.posted.count == 1, "a relaunch does not start the episode again")
        clock = start.addingTimeInterval(24 * day)
        await launch.engine.useCategories(small(1))
        try await expect(await launch.check(), "scan 4 runs")
        try check(notifier.posted.count == 1, "under the level: no notice, and the episode ends")
        clock = start.addingTimeInterval(32 * day)
        await launch.engine.useCategories(small(7))
        try await expect(await launch.check(), "scan 5 runs")
        try check(notifier.posted.count == 2, "back at the level: a new episode, a new notice")
        // A click goes to Smart Clean.
        var opened: [AlertKind] = []
        alerts.onOpen = { opened.append($0) }
        notifier.onOpen = { [weak alerts] kind in alerts?.onOpen(kind) }
        if let notice = notifier.posted.last { notifier.click(notice) }
        try check(opened == [.scheduledScan] && AlertKind.scheduledScan.target == .reviewSheet, "a click opens Smart Clean’s review")
        // Switched off: nothing.
        await alerts.setNotifies(.scheduledScan, false)
        clock = start.addingTimeInterval(40 * day)
        await launch.engine.useCategories(small(8))
        try await expect(await launch.check(), "scan 6 runs")
        try check(notifier.posted.count == 2, "the alert off: no notice")
        try await theEngineWasOnlyAskedToScan(launch.engine, "the alert")
    }

    // MARK: Review fixes

    /// CA2 (build review): the user's ticks, a run result, and a Mac in dark
    /// wake each keep the scan away; it tries again at the next check.
    private static func aScanNeedsTheUserToBeAway() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        var clock = start
        let launch = Launch(defaults: defaults, clock: { clock })
        defer { launch.state.stop() }
        await launch.engine.useCategories(categories())
        launch.settings.scanSchedule = .weekly
        await launch.state.clean.scan()?.value
        clock = start.addingTimeInterval(8 * day)
        // B14: a scan by hand ticks its own start and TinySift stays open for weeks; that must not stop the schedule for good.
        try check(!launch.state.clean.selection.isEmpty && launch.scan.verdict() == .start, "ticks only the scan set do not keep it away")
        launch.state.openReviewSheet()
        try check(launch.scan.verdict() == .busy, "the Review sheet open on a visible window keeps it away")
        launch.state.visible = false
        try check(launch.scan.verdict() == .start, "the same sheet with no window on screen does not")
        launch.state.visible = true
        launch.state.boardSheet = nil
        launch.state.clean.toggle(candidate: "c")
        let own = launch.state.clean.selection
        try check(!own.isEmpty && launch.scan.verdict() == .busy, "ticks the person just changed keep it away")
        clock = clock.addingTimeInterval(day - 1)
        try check(launch.scan.verdict() == .busy, "for a day")
        clock = clock.addingTimeInterval(1)
        try await expect(await launch.check(), "then the scan runs")
        launch.state.openReviewSheet()
        try check(launch.state.clean.selection == own, "and the person's ticks are back as they left them, got \(launch.state.clean.selection.sorted())")
        launch.state.boardSheet = nil
        launch.state.clean.toggle(category: scannedID)
        clock = clock.addingTimeInterval(8 * day)
        try check(launch.state.clean.selection.isEmpty && launch.scan.verdict() == .start, "nothing ticked, nothing open: it may start")
        launch.state.asleep = true
        try check(launch.scan.verdict() == .busy, "a Mac asleep (a dark wake) keeps it away")
        launch.state.asleep = false
        try check(launch.scan.verdict() == .start, "and it tries again once the Mac is awake")
        try await theEngineWasOnlyAskedToScan(launch.engine, "the user's own state")
    }

    /// CA2: a scheduled scan ticks nothing while the user is away; the first open of a Clean surface ticks what a hand scan would have, once,
    /// and the figure shown is what the control takes.
    private static func theFirstOpenAfterAScheduledScanTicksWhatAHandScanWould() async throws {
        // The hand scan's start selection is the reference.
        let (handDefaults, handCleanup) = suite()
        defer { handCleanup() }
        let hand = Launch(defaults: handDefaults, clock: { start })
        await hand.engine.useCategories(categories())
        await hand.state.clean.scan()?.value
        let handStart = hand.state.clean.selection
        try check(!handStart.isEmpty, "a hand scan ticks a start selection")

        let (defaults, cleanup) = suite()
        defer { cleanup() }
        var clock = start
        let launch = Launch(defaults: defaults, clock: { clock })
        defer { launch.state.stop() }
        await launch.engine.useCategories(categories())
        launch.settings.scanSchedule = .weekly
        try await expect(await launch.check(), "scheduled scan runs")
        let clean = launch.state.clean
        let figure = clean.lastScan?.bytes
        try check(clean.selection.isEmpty && figure == 9 * gigabyte, "the scheduled scan ticks nothing and stores the hand scan's figure")
        launch.state.openReviewSheet()
        try check(clean.selection == handStart && clean.lastScan?.bytes == figure, "the first open ticks exactly the hand scan's start and the figure stays")
        clean.toggle(category: scannedID)
        launch.state.boardSheet = nil
        launch.state.openReviewSheet()
        try check(clean.selection.isEmpty, "once: opening again ticks nothing")
        try await theEngineWasOnlyAskedToScan(launch.engine, "the first open")

        // A hand scan in between takes its own start and the held one is gone: no double apply.
        let (betweenDefaults, betweenCleanup) = suite()
        defer { betweenCleanup() }
        let between = Launch(defaults: betweenDefaults, clock: { clock })
        defer { between.state.stop() }
        await between.engine.useCategories(categories())
        between.settings.scanSchedule = .weekly
        try await expect(await between.check(), "scheduled scan runs again")
        await between.state.clean.scan()?.value
        try check(between.state.clean.selection == handStart, "the hand scan made its own start")
        between.state.clean.toggle(category: scannedID)
        between.state.openReviewSheet()
        try check(between.state.clean.selection.isEmpty, "opening Review after a hand scan applies nothing more")

        // The board: after the first open the button's sum is the stored figure.
        let (cardDefaults, cardCleanup) = suite()
        defer { cardCleanup() }
        clock = start
        let cards = Launch(defaults: cardDefaults, clock: { clock })
        defer { cards.state.stop() }
        func item(_ id: String, _ size: UInt64, _ path: String) -> FfiCleanCandidate { T.candidate(id, risk: .safe, size: size, path: path) }
        await cards.engine.useCategories([T.category("user-caches", candidates: [item("uc-1", 2 * gigabyte, "/c/a/one")]),
                                          T.category("cargo", candidates: [item("cargo-1", 3 * gigabyte, "/d/cargo")])])
        cards.settings.scanSchedule = .weekly
        try await expect(await cards.check(), "scheduled Smart Clean scan runs")
        let cardClean = cards.state.clean
        func sum() -> UInt64 { SmartCleanCards.make(clean: cardClean, basis: cardClean.headroomBasis).sumBytes }
        try check(cardClean.selection.isEmpty && sum() == 0, "after the scan Smart Clean has nothing picked")
        let stored = cardClean.lastScan?.bytes
        cards.state.openReviewSheet()
        try check(!cardClean.selection.isEmpty && sum() > 0 && sum() == stored, "after the first open the button's sum \(sum()) is the stored figure \(String(describing: stored))")
        try await theEngineWasOnlyAskedToScan(cards.engine, "Smart Clean's first open")
    }

    /// CA2: Stop counts as this period's run; a failure waits a day.
    private static func aStoppedScanCountsAndAFailedOneWaitsADay() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        var clock = start
        let launch = Launch(defaults: defaults, clock: { clock })
        await launch.engine.useCategories(categories())
        launch.settings.scanSchedule = .weekly
        await launch.engine.failDiscover(with: .Cancelled)
        try await expect(await launch.check(), "it starts")
        try check(launch.state.clean.scanCancelled && launch.store.lastRunAt == clock, "a scan the user stopped counts as this period's run")
        await launch.engine.failDiscover(with: nil)
        clock = start.addingTimeInterval(day)
        try await expect(await !launch.check() && launch.scan.verdict() == .notDue, "no retry until the next is due")
        clock = start.addingTimeInterval(8 * day)
        try await expect(await launch.check(), "a week on it is due again")
    }

    /// CA2: switching `Scan automatically` Off while its scan runs stops that scan, counts nothing and posts nothing.
    private static func switchingOffStopsTheRunningScanQuietly() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let clock = start
        let launch = Launch(defaults: defaults, clock: { clock })
        await launch.engine.useCategories(categories())
        launch.settings.scanSchedule = .weekly
        var reported = 0
        launch.scan.onFinished = { _ in reported += 1 }
        launch.scan.start()
        defer { launch.scan.stop() }
        await launch.engine.holdDiscovery()
        await launch.engine.stopHeldDiscoveryWhenCancelled()
        let task = launch.scan.check()
        try check(task != nil && launch.state.clean.phase == .scanning, "the scan runs")
        launch.settings.scanSchedule = .off
        try await Task.sleep(for: .milliseconds(100))
        await launch.engine.releaseDiscovery()
        await task?.value
        try check(launch.state.clean.scanCancelled && launch.store.lastRunAt == nil && launch.state.clean.lastScan == nil && reported == 0,
                  "Off stopped the scan: nothing counted, nothing reported")
    }

    /// R7: the user pressed a scan while the scheduled one ran, so theirs waits in the queue;
    /// switching the schedule Off on Smart Clean's card stops the scheduled scan and the user's scan then runs.
    private static func switchingOffKeepsTheScanTheUserQueued() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let clock = start
        let launch = Launch(defaults: defaults, clock: { clock })
        launch.settings.scanSchedule = .weekly
        launch.scan.start()
        defer { launch.scan.stop() }
        await launch.engine.holdDiscovery()
        await launch.engine.stopHeldDiscoveryWhenCancelled()
        let task = launch.scan.check()
        try check(task != nil && launch.state.clean.phase == .scanning, "the scheduled scan runs")
        try check(launch.state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs) == nil && !launch.state.clean.queuedScanIDs.isEmpty,
                  "the user's scan waits behind it")
        launch.settings.scanSchedule = .off
        try await Task.sleep(for: .milliseconds(100))
        await launch.engine.releaseDiscovery()
        await task?.value
        for _ in 0..<50 where launch.state.clean.phase == .scanning { try await Task.sleep(for: .milliseconds(20)) }
        // The engine counts finished discoveries only: the stopped one asked and ended, the user's one finished.
        try await expect(await launch.engine.requestedIDs.count == 2, "the user's queued scan was asked for after Off stopped the scheduled one")
        try await expect(await launch.discoveries == 1 && launch.state.clean.discovery != nil, "and it finished with a result")
        try check(launch.state.clean.queuedScanIDs.isEmpty && launch.store.lastRunAt == nil, "nothing waits, and the stopped scan counted nothing")
    }

    /// AL1, AL3: scans and cleans by hand can only end the scan alert's episode; a scheduled scan alone fires it.
    private static func handScansAndCleansEndTheEpisodeButNeverFireIt() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        var clock = start
        let launch = Launch(defaults: defaults, clock: { clock })
        defer { launch.state.stop() }
        let notifier = FakeNotifier(status: .allowed)
        let alerts = AlertMonitor(settings: launch.settings, notifier: notifier, scanStore: launch.store)
        alerts.followCleanResults(of: launch.state.clean)
        func found(_ gigabytes: Double) -> [FfiCleanCategory] {
            [T.category(scannedID, candidates: [T.candidate("a", size: UInt64(gigabytes * Double(gigabyte)), path: "/u/a")])]
        }
        // A hand scan at the level fires nothing and starts no episode.
        await launch.engine.useCategories(found(9))
        await launch.state.clean.scan()?.value
        try await Task.sleep(for: .milliseconds(100))
        try check(notifier.posted.isEmpty, "a hand scan at the level says nothing")
        await alerts.scheduledScanFinished(bytes: 9 * gigabyte, isLowerBound: false)
        try check(notifier.posted.count == 1, "the first scheduled scan at the level still notifies: the hand scan began no episode")
        await alerts.scheduledScanFinished(bytes: 9 * gigabyte, isLowerBound: false)
        try check(notifier.posted.count == 1, "the same episode stays quiet")
        // A hand scan under the level ends it.
        clock = start.addingTimeInterval(day)
        await launch.engine.useCategories(found(1))
        await launch.state.clean.scan()?.value
        try await Task.sleep(for: .milliseconds(100))
        await alerts.scheduledScanFinished(bytes: 9 * gigabyte, isLowerBound: false)
        try check(notifier.posted.count == 2, "a hand scan found under the level ended the episode: the next scheduled scan notifies")
        // A clean that took the figure under the level ends it too (the figure the app shows is what the alert reads).
        alerts.scanFigureSeen(bytes: 2 * gigabyte, isLowerBound: false)
        await alerts.scheduledScanFinished(bytes: 9 * gigabyte, isLowerBound: false)
        try check(notifier.posted.count == 3, "a figure under the level after a clean ends the episode")
        alerts.scanFigureSeen(bytes: 9 * gigabyte, isLowerBound: false)
        try check(notifier.posted.count == 3, "a figure at the level seen by hand never notifies")
    }

    /// CA2: a Mac without a battery is on mains even when the system cannot say; one with a battery needs the AC answer.
    private static func theDesktopMacIsOnMainsWhenItsPowerCannotBeRead() throws {
        try check(SystemPowerSource.isOnMains(providing: nil, hasBattery: false), "a desktop Mac with no readable power source is on mains")
        try check(SystemPowerSource.isOnMains(providing: "Battery Power", hasBattery: false), "a desktop Mac is on mains whatever it says")
        try check(!SystemPowerSource.isOnMains(providing: nil, hasBattery: true), "a laptop with no readable source is not")
        try check(!SystemPowerSource.isOnMains(providing: "Battery Power", hasBattery: true), "a laptop on its battery is not")
        try check(SystemPowerSource.isOnMains(providing: kIOPSACPowerValue, hasBattery: true), "a laptop on AC power is")
    }

    /// R4: the date Smart Clean's card shows is the one `verdict` starts at, never earlier.
    private static func theNextScanFallsDueWhenTheRuleSaysSo() throws {
        let rule = ScheduledScanRule.self
        try check(rule.nextDue(schedule: .off, lastFinished: start, now: start) == nil, "Off has no next scan")
        try check(rule.nextDue(schedule: .weekly, lastFinished: nil, now: start) == start, "never scanned is due now")
        try check(rule.nextDue(schedule: .weekly, lastFinished: start, now: start + day) == start + 7 * day, "a week after the last scan")
        try check(rule.nextDue(schedule: .monthly, lastFinished: start, now: start + day) == start + 30 * day, "a month is thirty days")
        try check(rule.nextDue(schedule: .weekly, lastFinished: start, now: start + 9 * day) == start + 9 * day, "overdue is due now")
        try check(rule.nextDue(schedule: .weekly, lastFinished: start + day, now: start) == start, "a last scan in the future is due now")
        try check(rule.nextDue(schedule: .weekly, lastFinished: start - 9 * day, lastAttempt: start - 2 * 60 * 60, now: start)
                  == start - 2 * 60 * 60 + ScheduledScan.retryAfter, "a failed attempt waits a day, as check does")
        try check(rule.nextDue(schedule: .weekly, lastFinished: start, lastAttempt: start, now: start + day) == start + 7 * day,
                  "a successful attempt changes nothing")
        for offset in [0, 1, 6.9, 7, 8].map({ $0 * day }) {
            let now = start + offset
            let due = rule.nextDue(schedule: .weekly, lastFinished: start, now: now) ?? .distantFuture
            let starts = rule.verdict(schedule: .weekly, lastFinished: start, now: now, onMains: true, quiet: true) == .start
            try check(starts == (due <= now), "the card says due exactly when the rule starts a scan (\(offset / day) days)")
        }
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// R3, R4: with an hour the scan falls due at that hour of the due day, and stays due
    /// once it has passed (SA4); `Only on power` off lets a battery scan start. The card's date and the rule agree at every point.
    private static func theHourAndThePowerSwitchMoveTheDueMoment() throws {
        let rule = ScheduledScanRule.self
        let hour: TimeInterval = 60 * 60
        // `start` is 08:00 UTC; a week later at 08:00 is the base, and 12:00 that day the due moment.
        let base = start + 7 * day
        func verdict(_ now: Date, hour h: Int?, mains: Bool = true, needsPower: Bool = true) -> ScheduledScanRule.Verdict {
            rule.verdict(schedule: .weekly, lastFinished: start, now: now, onMains: mains, quiet: true, hour: h, needsPower: needsPower, calendar: utc)
        }
        try check(rule.dueMoment(schedule: .weekly, lastFinished: start, now: start, hour: 12, calendar: utc) == base + 4 * hour, "12:00 of the due day")
        try check(verdict(base + 3 * hour, hour: 12) == .notDue, "before the hour it waits")
        try check(verdict(base + 4 * hour, hour: 12) == .start, "at the hour it starts")
        try check(verdict(base + day + 9 * hour, hour: 12) == .start, "a missed hour stays due (A)")
        try check(verdict(base - hour, hour: 6) == .start, "an hour before the base's time falls due on the same day")
        try check(verdict(base, hour: nil) == .start, "Any time keeps the old rule")
        try check(verdict(base, hour: nil, mains: false) == .onBattery, "on battery with Only on power it waits")
        try check(verdict(base, hour: nil, mains: false, needsPower: false) == .start, "with Only on power off a battery scan starts")
        for offset in [0, 6, 7, 7.1, 7.16, 7.17, 7.5, 8].map({ $0 * day }) {
            let now = start + offset
            let due = rule.nextDue(schedule: .weekly, lastFinished: start, now: now, hour: 12, calendar: utc) ?? .distantFuture
            try check((verdict(now, hour: 12) == .start) == (due <= now), "the card's date and the rule agree with an hour (\(offset / day) days)")
        }
    }

    /// R3, R4 through `ScheduledScan` itself: the hour holds a due scan back and `Only on power` off lets it run on battery.
    private static func theCardsSettingsReachTheScheduler() async throws {
        let (defaults, done) = suite()
        defer { done() }
        // A clock before 23:00 on this Mac's calendar, so a later hour of the same day exists.
        let now = Calendar.current.component(.hour, from: start) >= 23 ? start - 2 * 60 * 60 : start
        var clock = now
        let launch = Launch(defaults: defaults, clock: { clock })
        launch.settings.scanSchedule = .weekly
        launch.store.lastRunAt = now - 7 * day
        launch.settings.scanHour = Calendar.current.component(.hour, from: now) + 1
        try await expect(await !launch.check(), "a due day before its hour does not scan")
        launch.settings.scanHour = nil
        launch.power.isOnMains = false
        try await expect(await !launch.check(), "on battery with Only on power it waits")
        launch.settings.scanNeedsPower = false
        try await expect(await launch.check(), "with Only on power off it scans on battery")
        clock = now + day
        launch.settings.reset()
        try check(launch.settings.scanHour == nil && launch.settings.scanNeedsPower, "Reset returns Any time and Only on power")
        launch.settings.scanHour = 24
        try check(launch.settings.scanHour == nil, "an hour outside the day is not stored")
    }

    /// B14: a sheet opened while the scheduled scan runs gets the ticks a hand scan would have set, when the scan ends.
    private static func aSheetOpenedDuringTheScanGetsItsTicks() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let launch = Launch(defaults: defaults, clock: { start })
        defer { launch.state.stop() }
        await launch.engine.useCategories(categories())
        launch.settings.scanSchedule = .weekly
        await launch.engine.holdDiscovery()
        let task = launch.scan.check()
        try check(task != nil, "the scan runs")
        launch.state.openReviewSheet()
        await launch.engine.releaseDiscovery()
        await task?.value
        try check(!launch.state.clean.selection.isEmpty, "the open sheet shows the scan's start ticks")
    }

    /// A launch whose schedule also cleans, wired as the app wires it; core lets it take `ids`. `said` collects what it told the person.
    private static func cleaningLaunch(_ defaults: UserDefaults, taking ids: [String], said: @escaping (String) -> Void) async -> Launch {
        let launch = Launch(defaults: defaults, clock: { start })
        await launch.engine.useCategories(categories())
        await launch.engine.allowUnattended(ids)
        await launch.engine.streamRemoval()
        launch.settings.scanSchedule = .weekly
        launch.settings.scanAlsoCleans = true
        launch.scan.onFinished = { [state = launch.state] _ in
            await state.scheduledScanFinished(sayFound: { said("found") }, say: { said($0) })
        }
        return launch
    }

    /// Polls until `condition` holds, so a check never waits for a run that did not start.
    private static func wait(_ what: String, until condition: () async -> Bool) async throws {
        for _ in 0..<200 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        try check(false, "timed out: \(what)")
    }

    /// The Clean took one item of three: Last scan says what is left, never 0, and the first open ticks only that.
    private static func theSchedulesCleanKeepsTheFigureAndTheTicksLeft() async throws {
        ScheduledCleanSwitch.override = true
        defer { ScheduledCleanSwitch.override = nil }
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        var said: [String] = []
        let launch = await cleaningLaunch(defaults, taking: ["c"]) { said.append($0) }
        defer { launch.state.stop() }
        let clean = launch.state.clean
        await launch.engine.holdRemoval()
        let task = launch.scan.check()
        try await wait("the Clean runs") { await launch.engine.removalHeld }
        let found = clean.lastScan?.bytes ?? 0
        await launch.engine.releaseRemoval()
        await task?.value
        try check(found > 4 * gigabyte && clean.lastScan?.bytes == found - 4 * gigabyte, "Last scan loses what moved, got \(found) then \(String(describing: clean.lastScan?.bytes))")
        try check(said.count == 1 && said[0].hasPrefix("Moved ") && launch.state.actions.notice?.text == said[0], "said once, and in the app too, got \(said)")
        try check(launch.state.actions.notice?.staysUntilDismissed == true, "the app's notice waits for the person")
        launch.state.openReviewSheet()
        try check(clean.selection == ["a", "a-child", "b"], "the first open ticks what is left, got \(clean.selection.sorted())")
    }

    /// Review opened while the schedule's Clean runs shows its ticks once the run ends.
    private static func aSheetOpenedDuringTheCleanGetsItsTicks() async throws {
        ScheduledCleanSwitch.override = true
        defer { ScheduledCleanSwitch.override = nil }
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let launch = await cleaningLaunch(defaults, taking: ["c"]) { _ in }
        defer { launch.state.stop() }
        await launch.engine.holdRemoval()
        let task = launch.scan.check()
        try await wait("the Clean runs") { await launch.engine.removalHeld }
        launch.state.openReviewSheet()
        await launch.engine.releaseRemoval()
        await task?.value
        try check(launch.state.clean.selection == ["a", "a-child", "b"], "the open sheet has its ticks, got \(launch.state.clean.selection.sorted())")
    }

    /// Core is still answering when the person opens Review, or turns the choice off: nothing runs and the scan's own notice goes out.
    private static func aPersonBackWhileCoreAnswersIsNotCleanedUnder() async throws {
        ScheduledCleanSwitch.override = true
        defer { ScheduledCleanSwitch.override = nil }
        let changes: [(String, (Launch) -> Void)] = [
            ("Review opened", { $0.state.openReviewSheet() }), ("turned off", { $0.settings.scanAlsoCleans = false }),
            ("schedule off", { $0.settings.scanSchedule = .off })]
        for (what, change) in changes {
            let (defaults, cleanup) = suite()
            defer { cleanup() }
            var said: [String] = []
            let launch = await cleaningLaunch(defaults, taking: ["c"]) { said.append($0) }
            defer { launch.state.stop() }
            await launch.engine.holdPreviews()
            let task = launch.scan.check()
            try await wait("core is asked") { await launch.engine.heldPreviewCount == 1 }
            change(launch)
            await launch.engine.releasePreviews()
            await task?.value
            try await expect(await launch.engine.executed.isEmpty && said == ["found"], "\(what): nothing is cleaned, got \(said)")
        }
    }

    /// Off, or `Also clean` off, ends the schedule's run before its next item. A run the person started goes on.
    private static func turningItOffStopsTheSchedulesCleanOnly() async throws {
        ScheduledCleanSwitch.override = true
        defer { ScheduledCleanSwitch.override = nil }
        let changes: [(AppSettings) -> Void] = [{ $0.scanSchedule = .off }, { $0.scanAlsoCleans = false }]
        for (moved, change) in changes.enumerated() {
            let (defaults, cleanup) = suite()
            defer { cleanup() }
            var said: [String] = []
            let launch = await cleaningLaunch(defaults, taking: ["b", "c"]) { said.append($0) }
            defer { launch.state.stop() }
            launch.scan.start()
            defer { launch.scan.stop() }
            await launch.engine.streamRemoval(pausingAfter: moved + 1)
            let task = launch.scan.check()
            try await wait("item \(moved + 1) is next") { await launch.engine.streamPaused }
            change(launch.settings)
            try await wait("the stop is asked") { launch.state.clean.runStopping }
            await launch.engine.resumeStream()
            await task?.value
            let report = launch.state.clean.report
            try check(report?.stopped == .cancelled && report?.movedCount == UInt64(moved), "\(moved) moved, the next did not, got \(String(describing: report?.movedCount))")
            try check(said.count == 1 && said[0].hasPrefix(moved == 0 ? "Stopped before" : "Moved "), "and it says so, got \(said)")
        }
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let launch = await cleaningLaunch(defaults, taking: []) { _ in }
        defer { launch.state.stop() }
        let clean = launch.state.clean
        await clean.scan()?.value
        await launch.engine.holdRemoval()
        var run: Task<Void, Never>?
        await clean.confirmPreview { _, previewID in run = clean.finishConfirmation(true, previewId: previewID) }?.value
        try await wait("the person's Clean runs") { await launch.engine.removalHeld }
        clean.stopUnattendedRun(of: .schedule)
        try check(!clean.runStopping, "the person's own run goes on")
        await launch.engine.releaseRemoval()
        await run?.value
    }

    /// An item gone before the run reached it is neither "stayed" nor ticked at the first open, and Last scan leaves it out.
    private static func whatVanishedByItselfDidNotStay() async throws {
        ScheduledCleanSwitch.override = true
        defer { ScheduledCleanSwitch.override = nil }
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        var said: [String] = []
        let launch = await cleaningLaunch(defaults, taking: ["b", "c"]) { said.append($0) }
        defer { launch.state.stop() }
        await launch.engine.streamRemoval(vanished: ["b"])
        await launch.scan.check()?.value
        try check(said.count == 1 && said[0].hasPrefix("Moved ") && !said[0].contains("stayed"), "only what moved is said, got \(said)")
        try check(launch.state.clean.lastScan?.bytes == 3 * gigabyte, "Last scan leaves both out, got \(String(describing: launch.state.clean.lastScan?.bytes))")
        launch.state.openReviewSheet()
        try check(launch.state.clean.selection == ["a", "a-child"], "nothing ticks what vanished, got \(launch.state.clean.selection.sorted())")
    }

    /// B14: the window is covered or closed with the Review sheet open, a scheduled scan runs, and the sheet that comes back has its ticks;
    /// so has a Review reached from another sheet.
    private static func theSheetThatComesBackKeepsItsTicks() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        var clock = start
        let launch = Launch(defaults: defaults, clock: { clock })
        defer { launch.state.stop() }
        await launch.engine.useCategories(categories())
        launch.settings.scanSchedule = .weekly
        let clean = launch.state.clean
        await clean.scan()?.value
        launch.state.openReviewSheet()
        clean.toggle(candidate: "c")
        let own = clean.selection
        launch.state.visible = false
        clock = start.addingTimeInterval(8 * day)
        try await expect(await launch.check(), "the scan runs behind the window")
        launch.state.visible = true
        try check(clean.selection == own, "the sheet shows the person's ticks again, got \(clean.selection.sorted())")
        launch.state.boardSheet = nil
        clock = clock.addingTimeInterval(8 * day)
        try await expect(await launch.check(), "the next scan runs")
        launch.state.boardSheet = .disk
        try check(clean.selection.isEmpty, "another sheet leaves the ticks held")
        launch.state.boardFollow(.review(.top))
        try check(clean.selection == own, "a Review reached from another sheet has them")
    }

    /// B14: a Clean that just ended, or failed, holds the schedule for a day, so its words are not gone before the person reads them.
    private static func aCleanThatEndedHoldsTheScheduleForADay() async throws {
        for fails in [false, true] {
            let (defaults, cleanup) = suite()
            defer { cleanup() }
            var clock = start
            let launch = Launch(defaults: defaults, clock: { clock })
            defer {
                launch.state.stop()
                try? FileManager.default.removeItem(at: launch.directory)
            }
            await launch.engine.useCategories(categories())
            launch.settings.scanSchedule = .weekly
            let clean = launch.state.clean
            await clean.scan()?.value
            clock = start.addingTimeInterval(8 * day)
            if fails { await launch.engine.failExecute(with: .Busy) }
            await clean.requestPreview()?.value
            guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
            await clean.finishConfirmation(true, previewId: preview.previewId)?.value
            try check((clean.report == nil) == fails && (clean.error?.needsRescan == true) == fails, "the run \(fails ? "failed" : "ended")")
            try check(launch.scan.verdict() == .busy, "its \(fails ? "error" : "result") keeps the scan away")
            clock = clock.addingTimeInterval(day)
            try check(launch.scan.verdict() == .start, "for a day only")
        }
    }

    /// Settings-redesign S17: on a Mac never scanned the first scan, and its Full Disk Access question, are the person's.
    private static func theFirstScanIsThePersons() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let probes = PermissionProbes(fullDiskAccess: { .blocked("blocked") }, finderAutomation: { .observed("allowed") })
        let permissions = PermissionsState(defaults: defaults, probes: probes, open: { _ in true })
        permissions.beginLaunch()
        let launch = Launch(defaults: defaults, permissions: permissions, clock: { start })
        defer { launch.state.stop() }
        await launch.engine.useCategories(categories())
        launch.settings.scanSchedule = .weekly
        try check(permissions.asksBeforeScan && launch.scan.verdict() == .waitsForFirstScan, "the schedule waits")
        try await expect(await !launch.check(), "and starts nothing")
        permissions.scanWithoutAccess()
        try check(launch.scan.verdict() == .start, "the question answered, it may start")
    }

    /// B14, AL5: the scan's Notify starts on, so turning the schedule on asks macOS once; Off and a Notify turned off never ask.
    private static func turningTheScheduleOnAsksForNotifications() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        let notifier = FakeNotifier(status: .notAsked)
        let alerts = AlertMonitor(settings: settings, notifier: notifier)
        await alerts.setScanSchedule(.off)
        try check(notifier.requests == 0, "Off asks nothing")
        await alerts.setScanSchedule(.weekly)
        try check(settings.scanSchedule == .weekly && notifier.requests == 1 && alerts.permission == .allowed, "on: it is set and macOS is asked")
        await alerts.setScanSchedule(.monthly)
        try check(settings.scanSchedule == .monthly && notifier.requests == 1, "asked once")
        let quiet = FakeNotifier(status: .notAsked)
        let silent = AlertMonitor(settings: settings, notifier: quiet)
        await silent.setNotifies(.scheduledScan, false)
        await silent.setScanSchedule(.weekly)
        try check(quiet.requests == 0, "with Notify off nothing is asked")
    }

    /// B14: the Smart Clean sheet's menu and Settings write one setting; the menu checks the step in use and ends with Settings.
    private static func theSheetsMenuSetsTheSameSchedule() throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        var opened = 0
        func items() -> [LookMenuItem] {
            ScanScheduleCopy.menu(settings.scanSchedule, pick: { settings.scanSchedule = $0 }, settings: { opened += 1 })
        }
        try check(items().map(\.title) == ["Off", "Every week", "Every month", "More in Settings…"], "the menu's lines")
        try check(items().filter(\.checked).map(\.title) == ["Off"] && ScanScheduleCopy.button(settings.scanSchedule) == "Auto: Off", "Off to start")
        items()[1].action()
        try check(settings.scanSchedule == .weekly && items().filter(\.checked).map(\.title) == ["Every week"], "a step sets the schedule Settings shows")
        try check(ScanScheduleCopy.button(settings.scanSchedule) == "Auto: Weekly", "and the button says it")
        items()[3].action()
        try check(opened == 1 && settings.scanSchedule == .weekly, "the last line opens Settings and changes nothing")
        items()[0].action()
        try check(settings.scanSchedule == .off, "Off turns it off, with no reset")
    }

    /// B14: the line under `How often` says when the next scan comes, or what it waits for.
    private static func theLineSaysWhenTheNextScanComes() throws {
        func next(_ now: Date, _ change: (inout ScanScheduleFacts) -> Void = { _ in }) -> String? {
            var facts = ScanScheduleFacts(schedule: .weekly, lastFinished: start)
            change(&facts)
            return facts.next(now: now, calendar: utc)
        }
        func day(_ date: Date) -> String { ScanScheduleFacts.day(date, timeZone: utc.timeZone) }
        try check(next(start) { $0.schedule = .off } == nil, "Off has no next scan")
        try check(ScanScheduleFacts(schedule: .off).note(now: start) == ScanScheduleCopy.note, "Off still says what a scan does")
        try check(next(start + Self.day) == "Next: \(day(start + 7 * Self.day)).", "ahead: the day")
        try check(next(start + 7 * Self.day) == "Due now, once TinySift isn’t in use.", "due and held back")
        try check(next(start + 7 * Self.day) { $0.onMains = false } == "Due now, once your Mac is plugged in.", "due on battery")
        try check(next(start + 7 * Self.day) { $0.onMains = false; $0.needsPower = false } == "Due now, once TinySift isn’t in use.", "power does not matter")
        try check(next(start + 7 * Self.day) { $0.scanning = true } == "Scanning now.", "running")
        let tried = start + 8 * Self.day
        try check(next(tried + 60) { $0.lastAttempt = tried } == "The last try failed. Next: \(day(tried + Self.day)).", "a failed try and its next day")
        try check(next(start) { $0.lastFinished = nil; $0.asksAccess = true } == "Starts after your first scan.", "never scanned, Full Disk Access unanswered")
        try check(next(start + Self.day) { $0.asksAccess = true } == "Next: \(day(start + 7 * Self.day)).", "a Mac scanned before keeps its schedule")
        try check(ScheduledScanRule.waitsForFirstScan(asksAccess: true, lastFinished: nil) && !ScheduledScanRule.waitsForFirstScan(asksAccess: false, lastFinished: nil),
                  "the rule the scheduler reads")
    }
}
