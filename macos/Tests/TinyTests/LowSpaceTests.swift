import Foundation
import TinyEngine

/// `When space runs low` (spec 2026-12-27-low-space-clean): when a dip is answered, that it is answered once, and what `Ask me` and
/// `Clean for me` do and say. A fake clock, a fake disk and the fake cleanup engine; no file is touched.
@MainActor enum LowSpaceTests {
    static func run() async throws {
        try aDipIsAnsweredOnceItHolds()
        try aDipIsAnsweredOnceThenRests()
        try theSettingsStartOffAndReset()
        try theConfirmationSaysWhatGoesForGood()
        try theWordsAreTheApprovedOnes()
        try everythingAScanFoundIsCounted()
        try await askMeScansAndNeverCleans()
        try await whatDidNotStartTickedIsNamed()
        try await cleanForMeDeletesForGoodOnce()
        try await aDiskStillLowIsNotCleanedAgain()
        try await aNewDipIsAnsweredAgain()
        try await spaceThatCameBackSaysNothing()
        try await aPersonBackIsAskedInstead()
        try await offStopsItsOwnRunAndNeverTheSchedules()
        try await offDuringTheScanEndsItQuietly()
        try await aFailedScanIsTriedADayLater()
        try await nothingCoreMayTakeIsAsked()
        try await aRefusedRunSaysSo()
        try await anUnreadableDiskAnswersNothing()
        try await withNoNotificationTheAppSaysIt()
        try await itsScanIsNotTheSchedules()
        try await timeAsleepIsNotTimeLow()
        try await aNewLevelLetsTheScanAnswer()
        try await aLevelMovedAndPutBackAsks()
        try await aLevelMovedWhileCoreAnswersAsks()
        try await foldersCoreDoesNotHaveYetAreAsked()
        try await aGroupTurnedOffWhileCoreAnswersIsAsked()
        try await scanEverythingComesFirst()
        try await aReleaseOnlyAsks()
        try await nothingStartsWhileSomeoneIsHere()
        try await aPausedAlertIsSaidInTheApp()
        try await aResultOffersItOnce()
        try await theOfferKeepsToWhatThePersonPicked()
        try await turningItOnAsksMacOS()
        try theLevelStopsAtHalfTheDisk()
        try await aKeptLevelOverHalfTheDiskIsHeldThere()
        try theTwoDiskNoticesNameEachOther()
        print("PASS: 35 low space checks")
    }

    typealias T = CleanTests
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)
    private static let minute: TimeInterval = 60
    private static let day: TimeInterval = 24 * 60 * 60
    private static let gigabyte: UInt64 = 1_000_000_000

    // MARK: The rule

    private static func verdict(_ action: LowSpaceAction = .clean, free: UInt64? = 18 * gigabyte, lowFor: TimeInterval? = 5 * minute,
                                memory: LowSpaceMemory = LowSpaceMemory(), first: Bool = false, quiet: Bool = true) -> LowSpaceRule.Verdict {
        LowSpaceRule.verdict(action: action, free: free, levelGB: 20, lowSince: lowFor.map { start.addingTimeInterval(-$0) }, memory: memory,
                             now: start, waitsForFirstScan: first, quiet: quiet)
    }

    private static func aDipIsAnsweredOnceItHolds() throws {
        try check(verdict(.off) == .off, "Off never starts")
        try check(verdict(free: nil) == .enough, "a disk nobody read is never low")
        try check(verdict(free: 20 * gigabyte) == .enough, "at the level is enough")
        try check(verdict(free: 20 * gigabyte - 1) == .start, "under it is low")
        try check(verdict(lowFor: nil) == .settling && verdict(lowFor: 5 * minute - 1) == .settling, "it has to stay low for five minutes")
        try check(verdict(lowFor: -minute) == .settling, "a clock set back starts nothing")
        try check(verdict(first: true) == .waitsForFirstScan, "the first scan is the person's")
        try check(verdict(quiet: false) == .busy, "someone is using the app")
    }

    private static func aDipIsAnsweredOnceThenRests() throws {
        func ago(_ time: TimeInterval) -> Date { start.addingTimeInterval(-time) }
        try check(verdict(memory: LowSpaceMemory(handledAt: ago(6.9 * day), triedAt: ago(6.9 * day))) == .answered, "answered within the week")
        try check(verdict(memory: LowSpaceMemory(handledAt: ago(7 * day), triedAt: ago(7 * day))) == .start, "still low a week on: again")
        try check(verdict(memory: LowSpaceMemory(triedAt: ago(day - 1))) == .answered, "a new dip waits a day after the last scan")
        try check(verdict(memory: LowSpaceMemory(triedAt: ago(day))) == .start, "and then starts")
        try check(verdict(memory: LowSpaceMemory(handledAt: ago(-day), triedAt: ago(-day))) == .start, "a time in the future counts as none")
    }

    // MARK: Settings and words

    private static func theSettingsStartOffAndReset() throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        LowSpaceCleanSwitch.override = true
        defer { LowSpaceCleanSwitch.override = nil }
        let settings = AppSettings(defaults: defaults)
        try check(settings.lowSpaceAction == .off && settings.lowSpaceLevelGB == 20, "off at 20 GB")
        settings.lowSpaceAction = .clean
        settings.lowSpaceLevelGB = 9_000
        try check(AppSettings(defaults: defaults).lowSpaceAction == .clean && settings.lowSpaceLevelGB == 500, "kept, within the range")
        defaults.set("something else", forKey: "settings.lowSpaceAction")
        try check(AppSettings(defaults: defaults).lowSpaceAction == .off, "a value nobody knows is Off")
        settings.lowSpaceAction = .clean
        settings.reset()
        try check(settings.lowSpaceAction == .off && settings.lowSpaceLevelGB == 20, "Reset turns it off")
    }

    private static func theLevelStopsAtHalfTheDisk() throws {
        try check(LowSpaceRule.level(diskBytes: nil) == LowSpaceRule.widest, "an unread disk bounds nothing")
        try check(LowSpaceRule.level(diskBytes: 494_384_795_648).range == 5...247, "half of 494 GB")
        try check(LowSpaceRule.level(diskBytes: 1_995 * gigabyte).range == 5...500, "a large disk keeps the widest range")
        let small = LowSpaceRule.level(diskBytes: 30 * gigabyte)
        try check(small.range == 5...15 && small.standard == 15, "the standard level stays inside a small disk's range")
        try check(LowSpaceRule.level(diskBytes: 4 * gigabyte).range == 5...5, "never an empty range")
        let spec = LowSpaceRule.level(diskBytes: 494_384_795_648)
        try check(LowSpaceCopy.levelNote(free: "61.2 GB", levelGB: 20, spec: spec) == "61.2 GB free now.", "below the top: the free space alone")
        try check(LowSpaceCopy.levelNote(free: "61.2 GB", levelGB: 247, spec: spec) == "61.2 GB free now. Up to half of this disk.", "at the top: why it stops")
        try check(LowSpaceCopy.levelNote(free: nil, levelGB: 247, spec: spec) == "Up to half of this disk.", "also before the disk was read")
        try check(LowSpaceCopy.levelNote(free: nil, levelGB: 500, spec: LowSpaceRule.widest) == nil, "500 GB is the app's own top, not the disk's")
    }

    /// A level kept from a build without the bound: the disk is not low for ever, and a level typed over it stands at the bound.
    private static func aKeptLevelOverHalfTheDiskIsHeldThere() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        AppSettings(defaults: defaults).lowSpaceLevelGB = 500
        let settings = AppSettings(defaults: defaults)
        settings.startupDiskBytes = 494_384_795_648
        try check(settings.lowSpaceLevelGB == 247, "held at half the disk")
        try check(!LowSpaceRule.isLow(free: 300 * gigabyte, levelGB: settings.lowSpaceLevelGB), "300 of 494 GB free is not low")
        settings.lowSpaceLevelGB = 400
        settings.startupDiskBytes = nil
        try check(settings.lowSpaceLevelGB == 247, "a level set over the bound is kept at it")
    }

    private static func theTwoDiskNoticesNameEachOther() throws {
        try check(LowSpaceCopy.inAlerts(.off, levelGB: 20) == "Off" && LowSpaceCopy.inAlerts(.ask, levelGB: 20) == "Ask me below 20 GB", "Alerts names Clean's")
        try check(LowSpaceCopy.diskAlert(tells: true, mute: AlertMute(), level: "95% used", free: "24.7 GB") == "Also tells you at 95% used, under 24.7 GB free", "Clean names the alert's")
        try check(LowSpaceCopy.diskAlert(tells: true, mute: AlertMute(), level: "95% used", free: nil) == "Also tells you at 95% used", "without the disk's size, the share alone")
        try check(LowSpaceCopy.diskAlert(tells: false, mute: AlertMute(), level: "95% used", free: "24.7 GB") == "Off", "an alert that neither notifies nor shows")
        try check(LowSpaceCopy.diskAlert(tells: true, mute: AlertMute(paused: true), level: "95% used", free: "24.7 GB") == "All alerts are paused in Settings › Alerts.", "a pause is said here too")
        let quiet = AlertMute(quiet: .init(from: 22, to: 7))
        try check(LowSpaceCopy.diskAlert(tells: true, mute: quiet, level: "95% used", free: nil)
                  == "Also tells you at 95% used. \(AlertTuningCopy.held(quiet) ?? "")", "quiet hours follow the level")
        try check(DiskAlertCopy.freeBytes(atPercentUsed: 95, diskBytes: 500 * gigabyte) == 25 * gigabyte, "95% of 500 GB leaves 25")
        try check(DiskAlertCopy.freeBytes(atPercentUsed: 95, diskBytes: nil) == nil && DiskAlertCopy.freeBytes(atPercentUsed: 95, diskBytes: 0) == nil, "no size, no figure")
    }

    private static func theConfirmationSaysWhatGoesForGood() throws {
        let copy = LowSpaceCopy.confirmation(levelGB: 35)
        try check(copy.title == "Clean by itself below 35 GB?" && copy.isDestructive && copy.message.contains("deleted for good")
                      && copy.message.contains("won’t ask again"), "it says it is for good and the only question")
        try check(copy.terms?.goes.count == 2 && copy.terms?.stays.count == 3, "both lists are shown")
    }

    private static func theWordsAreTheApprovedOnes() throws {
        let write: (UInt64) -> String = { "\(Double($0 / 100_000_000) / 10) GB" }
        let gb = LowSpaceAmounts(free: write, removed: write)
        let found = LowSpaceCopy.found(LowSpaceFound(bytes: 9_400_000_000), free: 18_600_000_000, amount: gb)
        try check(found.title == "18.6 GB free" && found.body == "Found 9.4 GB you can clean. Click to review." && found.place == .review, "got \(found)")
        let floor = LowSpaceCopy.found(LowSpaceFound(bytes: 9_400_000_000, isLowerBound: true), free: 1, amount: gb)
        try check(floor.body.hasPrefix("Found at least 9.4 GB"), "a floor says so")
        let ceiling = LowSpaceCopy.found(LowSpaceFound(bytes: 9_400_000_000, isUpperBound: true), free: 1, amount: gb)
        try check(!ceiling.body.contains("9.4"), "a ceiling proves no amount")
        try check(LowSpaceCopy.found(LowSpaceFound(bytes: 0), free: 1, amount: gb).place == .largeFiles, "nothing found: Large Files")
        let unticked = LowSpaceCopy.found(LowSpaceFound(bytes: 0, needsALook: true), free: 1, amount: gb)
        try check(unticked.place == .review && unticked.body == "Smart Clean found things to look at. Click to review.", "nothing ticked is not nothing found")
        // 2027-01-01, on a real Mac: 4 KB started ticked of 488 MB found, and the notice named the 4 KB alone.
        func part(_ bytes: UInt64, of found: CleanFound) -> String {
            LowSpaceCopy.found(LowSpaceFound(bytes: bytes, found: found, needsALook: found.bytes > 0), free: 1, amount: gb).fact
        }
        try check(part(400_000_000, of: CleanFound(bytes: 9_400_000_000)) == "Found 9.4 GB, 0.4 GB ready to clean.", "both figures, as the tile says them")
        try check(part(400_000_000, of: CleanFound(bytes: 9_400_000_000, mark: .atLeast)) == "Found at least 9.4 GB, 0.4 GB ready to clean.", "a floor says so")
        try check(part(0, of: CleanFound(bytes: 9_400_000_000)) == "Found 9.4 GB to look at.", "nothing ticked: what there is to look at")
        try check(part(9_400_000_000, of: CleanFound(bytes: 9_410_000_000)) == "Found 9.4 GB you can clean.", "one figure when both read the same")
        try check(part(400_000_000, of: CleanFound(bytes: 9_400_000_000, mark: .upTo)) == "Found 0.4 GB you can clean.", "a ceiling proves no amount found")
        try check(part(0, of: CleanFound(bytes: 9_400_000_000, mark: .upTo)) == "Smart Clean found things to look at.", "nor an amount to look at")
        let partial = LowSpaceCopy.found(LowSpaceFound(bytes: 0, isPartial: true), free: 1, amount: gb)
        try check(partial.body == "Smart Clean could not check everything. Click to review.", "an unread disk is not an empty one, got \(partial.body)")
        func cleaned(stayed: Int = 0, stopped: Bool = false, free: UInt64? = 26_400_000_000, isLow: Bool = false) -> LowSpaceNotice {
            LowSpaceCopy.cleaned(freed: 7_800_000_000, isUpperBound: false, stayed: stayed, stopped: stopped, free: free, isLow: isLow, amount: gb)
        }
        try check(cleaned().title == "Cleaned 7.8 GB" && cleaned().body == "26.4 GB free now. Click to see what went." && cleaned().place == .result, "got \(cleaned())")
        try check(cleaned().inApp == "Cleaned 7.8 GB. 26.4 GB free now.", "the app's own line names no click, got \(cleaned().inApp)")
        try check(cleaned(stayed: 1).body == "26.4 GB free now. 1 item stayed. Click to see what went.", "got \(cleaned(stayed: 1).body)")
        let low = cleaned(free: 14_100_000_000, isLow: true)
        try check(low.title == "Still low: 14.1 GB free" && low.body == "Cleaned 7.8 GB. Click to find large files." && low.place == .largeFiles, "got \(low)")
        try check(cleaned(stopped: true).body == "Cleaned 7.8 GB before it stopped. Click to see what went.", "stopped, got \(cleaned(stopped: true).body)")
        let notice = AlertCopy.lowSpaceNotice(low)
        try check(notice.id == AlertCopy.lowSpaceNotice(found).id && notice.title == low.title && notice.body == low.body, "each replaces the last")
        try check(!AlertKind.rows.contains(.lowSpace), "Settings › Alerts has no row for it")
    }

    // MARK: The app at work

    @MainActor private final class Clock { var now = LowSpaceTests.start }

    @MainActor final class Free { var value: UInt64?; init(_ value: UInt64?) { self.value = value } }

    /// 18 GB free of 500. `free` is the background reading; `readNow` and, once a clean ran, `afterClean` answer a fresh read instead.
    @MainActor private final class FakeDisk: StorageEngine {
        let free = Free(18 * gigabyte), readNow = Free(nil), afterClean = Free(nil), unreadable = Free(nil)
        private let engine: FakeCleanEngine
        init(engine: FakeCleanEngine) { self.engine = engine }

        func storageScan(_ root: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiStorageReport {
            throw FfiError.Unsupported(detail: "no scan here")
        }

        func diskCapacity() async -> FfiDiskCapacity? {
            guard unreadable.value == nil else { return nil }
            let cleaned = await !engine.executed.isEmpty
            let bytes = (cleaned ? afterClean.value : nil) ?? readNow.value ?? free.value
            return bytes.map { FfiDiskCapacity(name: "HD", mountPoint: "/", totalBytes: 500 * gigabyte, availableBytes: $0) }
        }
    }

    /// The app over a fake disk: `free` is what both the background reading and the read around a run give.
    @MainActor private final class Launch {
        let settings: AppSettings
        let state: AppState
        let engine = FakeCleanEngine()
        let disk: FakeDisk
        let watch: LowSpaceWatch
        let store: LowSpaceStore
        let clock: Clock
        var said: [LowSpaceNotice] = []
        /// macOS shows the notification.
        var notifies = true

        init(_ defaults: UserDefaults, clock: Clock, action: LowSpaceAction, taking ids: [String]?) async {
            self.clock = clock
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-low-space-\(UUID().uuidString)")
            settings = AppSettings(defaults: defaults)
            settings.lowSpaceAction = action
            disk = FakeDisk(engine: engine)
            state = AppState(processEngine: ScriptedProcessEngine(), cleanEngine: engine, storageEngine: disk, markerDirectory: directory, cleanDefaults: defaults,
                             now: { clock.now }, settings: settings)
            state.clean.runRecorder.store = CleanRunReportStore(directory: directory.appendingPathComponent("clean-runs"))
            state.clean.runRecorder.readFreeSpace = { nil }
            state.clean.runRecorder.settleDelay = .zero
            store = LowSpaceStore(defaults: defaults)
            watch = LowSpaceWatch(settings: settings, state: state, store: store, free: { [disk] in disk.free.value }, now: { clock.now })
            await engine.useCategories([T.category("user-caches", candidates: [T.candidate("a", size: 3 * gigabyte, path: "/u/a"),
                                                                              T.candidate("b", size: 2 * gigabyte, path: "/u/b")])])
            if let ids { await engine.allowUnattended(ids) }
            await engine.streamRemoval()
            watch.onFinished = { [weak self] found in
                guard let self else { return true }
                return await self.state.lowSpaceScanFinished(found) { self.said.append($0); return self.notifies }
            }
        }

        /// Looks now and again once the hold is over, as the minute timer does; true when a scan ran, after all that followed it.
        func look() async -> Bool {
            guard let task = lookOnce() else { return false }
            await task.value
            return true
        }

        func lookOnce() -> Task<Void, Never>? {
            if let task = watch.check() { return task }
            clock.now += LowSpaceRule.holds
            return watch.check()
        }

        func close() { state.stop() }
    }

    private static func suite() -> (UserDefaults, () -> Void) {
        let name = "tinysift-low-space-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        return (defaults, { defaults.removePersistentDomain(forName: name) })
    }

    private static func with(_ action: LowSpaceAction, taking ids: [String]? = ["a", "b"], _ body: (Launch) async throws -> Void) async throws {
        // `Ask me` is checked as a release has it.
        LowSpaceCleanSwitch.override = action == .clean
        defer { LowSpaceCleanSwitch.override = nil }
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let launch = await Launch(defaults, clock: Clock(), action: action, taking: ids)
        defer { launch.close() }
        try await body(launch)
    }

    private static func wait(_ what: String, until condition: () async -> Bool) async throws {
        for _ in 0..<200 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        try check(false, "timed out: \(what)")
    }

    private static func askMeScansAndNeverCleans() async throws {
        try await with(.ask) { launch in
            try check(launch.watch.check() == nil, "the first look only starts the hold")
            let ran = await launch.look()
            let asked = await launch.engine.unattendedModes, executed = await launch.engine.executed
            try check(ran && asked.isEmpty && executed.isEmpty, "it only scans")
            try check(launch.said.count == 1 && launch.said[0].place == .review && launch.state.actions.notice == nil, "and says so once, got \(launch.said)")
        }
    }

    private static func whatDidNotStartTickedIsNamed() async throws {
        try await with(.ask) { launch in
            await launch.engine.useCategories([
                T.category("user-caches", candidates: [T.candidate("a", size: gigabyte, path: "/u/a")]),
                T.category("downloads-old", risk: .review, candidates: [T.candidate("dl", risk: .review, size: 7 * gigabyte, path: "/u/Downloads/dl")],
                           comesBack: .trashOnly),
            ])
            _ = await launch.look()
            let fact = launch.said.first?.fact
            try check(fact == "Found \(CleanCopy.bytes(8 * gigabyte)), \(CleanCopy.bytes(gigabyte)) ready to clean.", "both figures, got \(String(describing: fact))")
        }
    }

    private static func everythingAScanFoundIsCounted() throws {
        func found(_ cards: [(UInt64, CleanSizeMark?)]?, held: UInt64? = nil) -> CleanFound {
            CleanLastScan(bytes: 4, isLowerBound: false, finishedAt: start,
                          cards: cards?.enumerated().map { CleanLastScan.Card(id: "\($0.offset)", found: $0.element.0, ticked: 0, foundMark: $0.element.1) },
                          held: held).found
        }
        try check(found([(300, nil), (100, nil)], held: 50) == CleanFound(bytes: 450), "every group and what open apps hold")
        try check(found(nil) == CleanFound(bytes: 4), "a result kept before groups were has its one figure")
        try check(found([(300, .atLeast), (100, nil)]) == CleanFound(bytes: 400, mark: .atLeast), "a floor stays one")
        try check(found([(300, nil), (9_000, .upTo)]) == CleanFound(bytes: 300, mark: .atLeast), "a ceiling hides no measured group")
        try check(found([(9_000, .upTo)]) == CleanFound(bytes: 9_000, mark: .upTo), "a ceiling alone stays one")
    }

    private static func cleanForMeDeletesForGoodOnce() async throws {
        try await with(.clean) { launch in
            launch.disk.afterClean.value = 23 * gigabyte
            let ran = await launch.look()
            let asked = await launch.engine.unattendedModes, executed = await launch.engine.executed
            try check(ran && asked == [.permanent] && executed.count == 1, "one run, deleting for good, got \(asked)")
            try check(launch.said.count == 1 && launch.said[0].title.hasPrefix("Cleaned ") && launch.said[0].place == .result, "it says what it freed, got \(launch.said)")
            try check(launch.state.actions.notice?.staysUntilDismissed == true, "the app says it too, until dismissed")
            launch.state.openLowSpaceNotice(.result, at: launch.clock.now)
            try check(launch.state.boardSheet == .result, "the click shows the run, got \(String(describing: launch.state.boardSheet))")
        }
    }

    private static func aDiskStillLowIsNotCleanedAgain() async throws {
        try await with(.clean) { launch in
            _ = await launch.look()
            try check(launch.said.first?.title.hasPrefix("Still low") == true && launch.said.first?.place == .largeFiles, "still low, got \(launch.said)")
            for _ in 0..<6 {
                launch.clock.now += day
                let again = await launch.look()
                try check(!again, "the same dip is not answered again")
            }
            launch.clock.now += day
            let later = await launch.look()
            try check(later, "a week later it is")
        }
    }

    private static func aNewDipIsAnsweredAgain() async throws {
        try await with(.ask) { launch in
            _ = await launch.look()
            launch.disk.free.value = 21 * gigabyte
            _ = launch.watch.check()
            try check(launch.store.memory.handledAt != nil, "just over the level is the same dip")
            launch.disk.free.value = 40 * gigabyte
            _ = launch.watch.check()
            try check(launch.store.memory.handledAt == nil, "well over the level ends the dip")
            launch.disk.free.value = 18 * gigabyte
            let soon = await launch.look()
            try check(!soon, "never twice within a day")
            launch.clock.now += day
            let next = await launch.look()
            try check(next && launch.said.count == 2, "a new dip is answered")
        }
    }

    private static func spaceThatCameBackSaysNothing() async throws {
        try await with(.clean) { launch in
            // Over the level, but not by enough to end the dip.
            launch.disk.readNow.value = 21 * gigabyte
            _ = await launch.look()
            let executed = await launch.engine.executed
            try check(executed.isEmpty && launch.said.isEmpty, "nothing is cleaned or said")
            launch.disk.readNow.value = nil
            launch.disk.free.value = 3 * gigabyte
            launch.clock.now += day
            _ = await launch.look()
            try check(launch.said.count == 1, "nothing was answered, so a later fall is")
        }
    }

    private static func aPersonBackIsAskedInstead() async throws {
        try await with(.clean) { launch in
            await launch.engine.holdPreviews()
            let task = launch.lookOnce()
            try await wait("core is asked") { await launch.engine.heldPreviewCount == 1 }
            launch.state.openReviewSheet()
            await launch.engine.releasePreviews()
            await task?.value
            let executed = await launch.engine.executed
            try check(executed.isEmpty && launch.said.map(\.place) == [.review], "they are asked, got \(launch.said)")
        }
    }

    /// Off, or back to `Ask me`, ends its run before the next item. The schedule's own switch has no say over it.
    private static func offStopsItsOwnRunAndNeverTheSchedules() async throws {
        for action in [LowSpaceAction.off, .ask] {
            try await with(.clean) { launch in
                launch.watch.start()
                defer { launch.watch.stop() }
                await launch.engine.streamRemoval(pausingAfter: 1)
                let task = launch.lookOnce()
                try await wait("the first item is next") { await launch.engine.streamPaused }
                launch.state.clean.stopUnattendedRun(of: .schedule)
                try check(!launch.state.clean.runStopping, "the schedule does not stop it")
                launch.settings.lowSpaceAction = action
                try await wait("the stop is asked") { launch.state.clean.runStopping }
                await launch.engine.resumeStream()
                await task?.value
                try check(launch.state.clean.report?.stopped == .cancelled && launch.said == [LowSpaceCopy.stoppedEarly], "and says so, got \(launch.said)")
            }
        }
    }

    private static func offDuringTheScanEndsItQuietly() async throws {
        try await with(.clean) { launch in
            launch.watch.start()
            defer { launch.watch.stop() }
            await launch.engine.holdDiscovery()
            let task = launch.lookOnce()
            launch.settings.lowSpaceAction = .off
            try await wait("the choice is seen") { launch.store.memory == LowSpaceMemory() }
            await launch.engine.releaseDiscovery()
            await task?.value
            let executed = await launch.engine.executed
            try check(task != nil && executed.isEmpty && launch.said.isEmpty, "nothing is cleaned or said")
        }
    }

    private static func aFailedScanIsTriedADayLater() async throws {
        try await with(.ask) { launch in
            await launch.engine.failDiscover(with: .Io(detail: "disk"))
            _ = await launch.look()
            try check(launch.said.isEmpty && launch.store.memory.handledAt == nil, "a failed scan answers nothing")
            await launch.engine.failDiscover(with: nil)
            let soon = await launch.look()
            launch.clock.now += day
            let next = await launch.look()
            try check(!soon && next && launch.said.count == 1, "it is tried again a day later")
        }
    }

    private static func nothingCoreMayTakeIsAsked() async throws {
        try await with(.clean, taking: nil) { launch in
            _ = await launch.look()
            try check(launch.said.map(\.place) == [.review] && launch.state.actions.notice == nil, "found, but only the person may clean it, got \(launch.said)")
        }
    }

    private static func aRefusedRunSaysSo() async throws {
        try await with(.clean) { launch in
            await launch.engine.failExecute(with: .Io(detail: "disk"))
            _ = await launch.look()
            try check(launch.said == [LowSpaceCopy.refused], "a run core refused is not an ordinary find, got \(launch.said)")
        }
    }

    private static func anUnreadableDiskAnswersNothing() async throws {
        try await with(.clean) { launch in
            launch.disk.unreadable.value = 1
            _ = await launch.look()
            let executed = await launch.engine.executed
            try check(executed.isEmpty && launch.said.isEmpty && launch.store.memory.handledAt == nil && launch.store.memory.triedAt != nil,
                      "nothing is cleaned, and it is tried again a day later")
        }
    }

    private static func withNoNotificationTheAppSaysIt() async throws {
        try await with(.ask) { launch in
            launch.notifies = false
            _ = await launch.look()
            try check(launch.state.actions.notice?.text == launch.said.first?.inApp && launch.said.count == 1, "the app says what macOS does not show")
        }
    }

    /// The schedule still counts from the scan before it, however many low-space scans came between.
    private static func itsScanIsNotTheSchedules() async throws {
        try await with(.ask) { launch in
            await launch.state.clean.scan()?.value
            let byHand = launch.state.clean.lastScan?.finishedAt
            for _ in 0..<2 {
                launch.clock.now += 8 * day
                _ = await launch.look()
            }
            let last = launch.state.clean.lastScan?.finishedAt
            let counted = ScheduledScan.lastFinished(lastScan: last, store: ScheduledScanStore(defaults: launch.store.defaults))
            try check(launch.said.count == 2 && last != byHand && abs((counted ?? .distantPast).timeIntervalSince(byHand ?? .distantFuture)) < 1,
                      "got \(String(describing: counted)), by hand \(String(describing: byHand))")
        }
    }

    private static func aNewLevelLetsTheScanAnswer() async throws {
        try await with(.clean) { launch in
            await launch.engine.holdDiscovery()
            let task = launch.lookOnce()
            launch.settings.lowSpaceLevelGB = 19
            launch.watch.changed()
            await launch.engine.releaseDiscovery()
            await task?.value
            let executed = await launch.engine.executed
            try check(executed.isEmpty && launch.said.map(\.place) == [.review], "it asks and never cleans at a level passed on the way, got \(launch.said)")
        }
    }

    private static func aLevelMovedAndPutBackAsks() async throws {
        try await with(.clean) { launch in
            await launch.engine.holdDiscovery()
            let task = launch.lookOnce()
            for level in [21, 20] {
                launch.settings.lowSpaceLevelGB = level
                launch.watch.changed()
            }
            await launch.engine.releaseDiscovery()
            await task?.value
            let executed = await launch.engine.executed
            try check(executed.isEmpty && launch.said.map(\.place) == [.review], "20, 21 and 20 again asks too, got \(launch.said)")
        }
    }

    private static func aLevelMovedWhileCoreAnswersAsks() async throws {
        try await with(.clean) { launch in
            await launch.engine.holdPreviews()
            let task = launch.lookOnce()
            try await wait("core is asked") { await launch.engine.heldPreviewCount == 1 }
            launch.settings.lowSpaceLevelGB = 19
            await launch.engine.releasePreviews()
            await task?.value
            let executed = await launch.engine.executed
            try check(executed.isEmpty && launch.said.map(\.place) == [.review], "it asks, got \(launch.said)")
        }
    }

    /// The scan may hold a folder the person asked to leave alone: nothing of it goes for good unseen.
    private static func foldersCoreDoesNotHaveYetAreAsked() async throws {
        try await with(.clean) { launch in
            launch.state.appliedLeftOutFolders = ["/u/another"]
            _ = await launch.look()
            let executed = await launch.engine.executed
            try check(executed.isEmpty && launch.said.map(\.place) == [.review], "it asks, got \(launch.said)")
        }
    }

    /// Core built its preview before the group was off, so the run would still take that group's items.
    private static func aGroupTurnedOffWhileCoreAnswersIsAsked() async throws {
        try await with(.clean) { launch in
            await launch.engine.holdPreviews()
            let task = launch.lookOnce()
            try await wait("core is asked") { await launch.engine.heldPreviewCount == 1 }
            let turnedOff = launch.state.setSmartCleanGroup("browser-caches", on: false)
            await launch.engine.releasePreviews()
            await task?.value
            let executed = await launch.engine.executed
            try check(turnedOff && executed.isEmpty && launch.said.map(\.place) == [.review], "it asks, got \(launch.said)")
        }
    }

    /// Scan Everything was pressed meanwhile: a run would refuse its next tools their scans. It gets the ticks a hand scan has.
    private static func scanEverythingComesFirst() async throws {
        try await with(.clean) { launch in
            await launch.engine.holdPreviews()
            let task = launch.lookOnce()
            try await wait("core is asked") { await launch.engine.heldPreviewCount == 1 }
            try check(launch.state.clean.selection.isEmpty, "a scan nobody asked for ticks nothing")
            var scans = true
            let everything = launch.state.everything.start([.smartClean: ScanEverythingState.Source(
                isScanning: { scans }, start: { nil }, cancel: {}, finished: { true })])
            await launch.engine.releasePreviews()
            await task?.value
            let executed = await launch.engine.executed
            try check(executed.isEmpty && launch.said.map(\.place) == [.review], "it asks, got \(launch.said)")
            try check(!launch.state.clean.selection.isEmpty, "and Scan Everything counts what a hand scan ticks")
            try check(!launch.state.isQuietForScheduledScan, "nothing starts by itself meanwhile")
            scans = false
            await everything?.value
        }
    }

    /// Paused or quiet, nothing notifies: the monitor says so, and the app then says it (`withNoNotificationTheAppSaysIt`).
    private static func aPausedAlertIsSaidInTheApp() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults), notifier = FakeNotifier(status: .allowed)
        let alerts = AlertMonitor(settings: settings, notifier: notifier, now: { start })
        let shown = await alerts.lowSpaceNoticed(LowSpaceCopy.stoppedEarly)
        try check(shown && notifier.posted.count == 1, "a notification goes out")
        settings.alertsPaused = true
        let paused = await alerts.lowSpaceNoticed(LowSpaceCopy.stoppedEarly)
        settings.alertsPaused = false
        settings.quietHoursOn = true
        let hour = Calendar.current.component(.hour, from: start)
        settings.quietHours = AlertMute.Hours(from: hour, to: (hour + 1) % 24)
        let quiet = await alerts.lowSpaceNoticed(LowSpaceCopy.stoppedEarly)
        try check(!paused && !quiet && notifier.posted.count == 1, "neither goes out, and neither counts as shown")
    }

    /// A release offers Off and Ask me. A `Clean for me` kept from a development build asks there: it scans, says so and cleans nothing.
    private static func aReleaseOnlyAsks() async throws {
        try await with(.clean) { launch in
            LowSpaceCleanSwitch.override = false
            try check(LowSpaceAction.offered == [.off, .ask] && launch.settings.lowSpaceAction == .ask, "what is kept reads as Ask me")
            let ran = await launch.look()
            let asked = await launch.engine.unattendedModes, executed = await launch.engine.executed
            try check(ran && asked.isEmpty && executed.isEmpty && launch.said.first?.place == .review, "it asks, got \(launch.said)")
            LowSpaceCleanSwitch.override = true
            try check(LowSpaceAction.offered == LowSpaceAction.allCases && launch.settings.lowSpaceAction == .clean, "the choice itself is kept")
        }
        try check(SearchWords.settings.contains { $0.title == LowSpaceCopy.title }, "search lists the group")
        try check(AppSettings.resetCopy(namesLook: false).message.contains("what happens when space runs low"), "Reset names it")
    }

    /// The board with no sheet open counts as in use too, and someone who comes back while it scans is asked.
    private static func nothingStartsWhileSomeoneIsHere() async throws {
        try await with(.clean) { launch in
            launch.state.visible = true
            launch.state.isFront = { true }
            try check(launch.lookOnce() == nil && launch.watch.verdict() == .busy, "not while the window is in front")
            launch.state.isFront = { false }
            launch.state.popoverOpen = true
            try check(launch.watch.check() == nil && launch.watch.verdict() == .busy, "nor while the popover is open")
            launch.state.popoverOpen = false
            let scan = launch.watch.check()
            launch.state.isFront = { true }
            await scan?.value
            let executed = await launch.engine.executed
            try check(scan != nil && executed.isEmpty && launch.said.first?.place == .review, "back during the scan: asked, got \(launch.said)")
        }
    }

    private static func timeAsleepIsNotTimeLow() async throws {
        try await with(.ask) { launch in
            _ = launch.watch.check()
            launch.clock.now += 8 * 60 * minute
            try check(launch.watch.check() == nil && launch.watch.verdict() == .settling, "a night asleep starts the hold again")
        }
    }

    // MARK: The Result sheet's offer

    private static func result(freed: UInt64 = gigabyte, stopped: Bool = false, stayed: Bool = false, trashRun: BoardResult.TrashRun? = nil, _ state: AppState) -> BoardResult {
        let failures = stayed ? [CleanFailureGroup(kind: .inUse, count: 1, bytes: 620, paths: ["/a"])] : []
        let done = SmartCleanRefreshDone(stopped: stopped, freedBytes: freed, freedMark: .exact, summary: CleanDoneModel(freedBytes: freed, failures: failures),
                                         table: SmartCleanRefreshResults.make(clean: state.clean))
        return BoardResult.make(done: done, freeSpace: nil, left: nil, finishedAt: nil, now: start, trashRun: trashRun)
    }

    /// L19, L20: offered after a run that freed something, until it is answered; its answer stays under that run and under no other.
    private static func aResultOffersItOnce() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        let state = AppState(processEngine: ScriptedProcessEngine(), cleanEngine: FakeCleanEngine(), cleanDefaults: defaults, settings: settings)
        defer { state.stop() }
        let run = UUID()
        func row(_ invite: LowSpaceInvite, _ shown: BoardResult, run: UUID, permission: NotificationPermission? = .allowed) -> LowSpaceInviteRow? {
            invite.row(for: shown, run: run, settings: settings, permission: permission)
        }
        let invite = LowSpaceInvite(defaults: defaults)
        try check(row(invite, result(state), run: run) == .ask(levelGB: 20), "offered, at the level it starts with")
        try check(row(invite, result(stayed: true, state), run: run) == .ask(levelGB: 20), "also when something stayed")
        try check(row(invite, result(freed: 0, state), run: run) == nil, "not after a run that freed nothing")
        try check(row(invite, result(stopped: true, state), run: run) == nil, "not after a stopped one")
        for trash in [BoardResult.TrashRun.emptied, .notEmptied] {
            try check(row(invite, result(trashRun: trash, state), run: run) == nil, "nor after one that only emptied the Trash")
        }
        try check(row(LowSpaceInvite(defaults: defaults), result(state), run: UUID()) == .ask(levelGB: 20), "left unanswered, the next result offers it again")
        invite.turnOn(run: run, settings: settings)
        try check(settings.lowSpaceAction == .ask, "Turn On picks Ask me")
        try check(row(invite, result(state), run: run) == .on(levelGB: 20), "and the row says so")
        settings.lowSpaceLevelGB = 35
        try check(row(invite, result(state), run: run) == .on(levelGB: 35), "at the level as it is now")
        try check(row(invite, result(state), run: run, permission: .turnedOff) == .turnedOff, "or that macOS shows none")
        try check(row(invite, result(state), run: UUID()) == nil, "the next result says nothing")
        try check(row(LowSpaceInvite(defaults: defaults), result(state), run: run) == nil, "nor does a later launch")
    }

    /// L20: dismissed, it is gone for good; a step picked in Settings, `Off` included, leaves nothing to offer.
    private static func theOfferKeepsToWhatThePersonPicked() async throws {
        for pick in [nil, LowSpaceAction.off, .ask] {
            let (defaults, cleanup) = suite()
            defer { cleanup() }
            let settings = AppSettings(defaults: defaults)
            let state = AppState(processEngine: ScriptedProcessEngine(), cleanEngine: FakeCleanEngine(), cleanDefaults: defaults, settings: settings)
            defer { state.stop() }
            let invite = LowSpaceInvite(defaults: defaults)
            if let pick { settings.lowSpaceAction = pick } else { invite.dismiss() }
            for invite in [invite, LowSpaceInvite(defaults: defaults)] {
                try check(invite.row(for: result(state), run: UUID(), settings: settings, permission: .allowed) == nil, "nothing offered after \(String(describing: pick))")
            }
            try check(settings.lowSpaceAction == pick ?? .off, "and nothing turned on")
        }
    }

    /// L21: the press is what asks macOS, once.
    private static func turningItOnAsksMacOS() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        let notifier = FakeNotifier(answer: .turnedOff)
        let alerts = AlertMonitor(settings: settings, notifier: notifier)
        LowSpaceInvite(defaults: defaults).turnOn(run: UUID(), settings: settings)
        try check(notifier.requests == 0, "nothing was asked before")
        await alerts.setLowSpaceAction(.ask)
        try check(notifier.requests == 1 && alerts.permission == .turnedOff && settings.lowSpaceAction == .ask, "asked once; the choice stands without it")
    }
}
