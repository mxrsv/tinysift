import Foundation
import TinyEngine

/// The missing-permission warnings' logic: R8's table of what each scan page shows for each
/// Full Disk Access reading (AC8), R1's and R3's statuses, the unread groups' names, and R7's question before the first scan with the
/// scan kept for the relaunch. Throwaway defaults suites and fake probes: nothing reads a protected folder or opens System Settings.
@MainActor enum PermissionWarningsTests {
    static func run() async throws {
        try visibilityFollowsTheEvidence()
        try smartCleanSaysWhichGroupsWereLeftUnread()
        try storageSaysSoUnlessTheDiskIsFull()
        try await theFirstScanAsksOnceAfterASkip()
        try await aKeptScanRunsOnceAndOnlySoon()
        try largeFilesHubOffersThePairWithoutAKey()
        print("PASS: 6 permission warning checks (R8 table, Smart Clean status, Storage status, first scan's question, kept scan, Large Files pair)")
    }

    nonisolated private static let blocked = PermissionObservation.blocked("refused")
    nonisolated private static let unverified = PermissionObservation.notVerified("nothing to test")
    nonisolated private static let observed = PermissionObservation.observed("read")

    /// AC8: probe state × surface. The button (R1, R2, R3 share `offersReview`) shows for Blocked and Not verified only; the sentence
    /// names Full Disk Access for Blocked only; a probe that has not answered blames nothing and offers nothing.
    private static func visibilityFollowsTheEvidence() throws {
        let table: [(PermissionObservation, review: Bool, blames: Bool)] = [
            (blocked, true, true), (unverified, true, false), (observed, false, false), (.checking, false, false)]
        for (observation, review, blames) in table {
            let access = UnreadAccess(observation)
            try check(access.offersReview == review, "\(observation.label): Review Permissions \(review ? "shows" : "hides")")
            try check(access.blamesAccess == blames, "\(observation.label): Full Disk Access \(blames ? "is" : "is not") named")
            let status = LookSmartCleanStatus.make(state: .results, waiting: false, rows: 3, byHand: 0, stopped: false, failed: false,
                                                   unread: ["Mail Attachments"], access: access)
            try check(status.text == "Some folders couldn’t be read" && status.mark == .warning, "\(observation.label): the pill stays whatever the probe")
            try check((status.help ?? "").contains("Full Disk Access may fix that.") == blames,
                      "\(observation.label): the tooltip names Full Disk Access only on evidence: \(status.help ?? "")")
        }
    }

    private static func smartCleanSaysWhichGroupsWereLeftUnread() throws {
        try check(PermissionCopy.unreadPart(["Mail Attachments"], blamesAccess: false) == "TinySift couldn’t read part of Mail Attachments.",
                  "one group is named")
        try check(PermissionCopy.unreadPart(["A", "B"], blamesAccess: false) == "TinySift couldn’t read part of A and B.", "two are named")
        try check(PermissionCopy.unreadPart(["A", "B", "C", "D", "E", "F"], blamesAccess: true)
                    == "TinySift couldn’t read part of A, B and 4 more. Full Disk Access may fix that.", "six name two and count the rest")
        let plain = LookSmartCleanStatus.make(state: .results, waiting: false, rows: 3, byHand: 2, stopped: false, failed: false)
        try check(plain.text == "2 items need you" && plain.help == nil, "without unread groups the status is today's")
        let both = LookSmartCleanStatus.make(state: .results, waiting: false, rows: 3, byHand: 2, stopped: false, failed: false,
                                             unread: ["App Caches"], access: .blocked)
        try check(both.text == "Some folders couldn’t be read", "unread groups win over items only you can remove (Inferred)")
        let done = LookSmartCleanStatus.make(state: .done, waiting: false, rows: 3, byHand: 0, stopped: false, failed: false, unread: ["A"])
        try check(done.text == LookSmartCleanStatus.complete, "only Results says it: Done keeps its line")

        // Names follow the table's order; each group once; a group with nothing listed comes before the listed ones.
        let cards = CleanCatalog.smartCards.map(\.card)
        guard let first = cards.first(where: { $0.categoryIDs.count == 1 }), let second = cards.last(where: { $0.categoryIDs.count == 1 && $0.id != first.id })
        else { throw PermissionWarningsFailure("the catalogue has single-category cards") }
        let categories = [category(first.categoryIDs[0], unread: true), category(second.categoryIDs[0], unread: true)]
        let name = { (card: CleanCatalog.Card) in CleanCatalog.cardNames[card.id] ?? card.title }
        try check(SmartCleanUnread.names(categories: categories, rowOrder: [second.id, first.id], cards: CleanCatalog.smartCards) == [name(second), name(first)],
                  "the table's order decides")
        try check(SmartCleanUnread.names(categories: categories, rowOrder: [first.id], cards: CleanCatalog.smartCards) == [name(second), name(first)],
                  "a group left out entirely, with no row to show it, is named first")
        try check(SmartCleanUnread.names(categories: [category(first.categoryIDs[0], unread: false)], rowOrder: [first.id], cards: CleanCatalog.smartCards).isEmpty,
                  "a group read in full is not named")
    }

    private static func storageSaysSoUnlessTheDiskIsFull() throws {
        let disk = { (available: UInt64) in
            LookCapacity(capacity: .available(FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: 494_000_000_000, availableBytes: available)),
                         report: nil, cells: [], sameVolume: true)
        }
        let normal = LookStorageStatus.of(disk(248_000_000_000), unread: 2)
        try check(normal?.text == "Some folders couldn’t be read" && normal?.mark == .warning && normal?.help?.contains("2 folders") == true,
                  "R3: the pill replaces Normal, the count in its tooltip: \(String(describing: normal))")
        try check(LookStorageStatus.of(disk(248_000_000_000))?.text == "Normal", "nothing unread keeps Normal")
        let full = LookStorageStatus.of(disk(5_000_000_000), unread: 2)
        try check(full?.mark == .critical && full?.text != "Some folders couldn’t be read", "a full disk keeps its own pill")
        let folder = LookStorageStatus.of(LookCapacity(capacity: .unknown, report: nil, cells: [], sameVolume: false), unread: 1)
        try check(folder?.text == "Some folders couldn’t be read", "a folder on another volume says it too")
    }

    /// R7 and AC7: the question stands after a skipped step while access is not observed; Scan Without It is remembered across a relaunch;
    /// Set Up Permissions and observed access never ask; nothing asks before the probe answers.
    private static func theFirstScanAsksOnceAfterASkip() async throws {
        let defaults = suite()
        let launch = state(defaults, fullDisk: blocked)
        launch.beginLaunch()
        try check(!launch.asksBeforeScan, "nothing asks while the Welcome step is up")
        launch.skipWelcomeStep()
        try check(launch.asksBeforeScan, "after Not Now the first scan asks")
        launch.allowAccess(thenScan: .smartClean)
        try check(launch.asksBeforeScan && launch.sheet == .guide(.fullDiskAccess) && launch.pendingScan == .smartClean,
                  "Allow Full Disk Access opens the guide and keeps the question until it is answered")
        launch.dismiss()
        launch.scanWithoutAccess()
        try check(!launch.asksBeforeScan, "Scan Without It answers it")
        let relaunch = state(defaults, fullDisk: blocked)
        relaunch.beginLaunch()
        try check(!relaunch.welcomeStep && !relaunch.asksBeforeScan, "and is remembered across a relaunch")

        let unknown = suite()
        unknown.set(true, forKey: PermissionsState.introKey)
        let waiting = state(unknown, fullDisk: unverified)
        try check(!waiting.asksBeforeScan, "a probe that has not answered asks nothing")
        await waiting.refresh([.fullDiskAccess]).value
        try check(waiting.asksBeforeScan, "Not verified asks: access is not observed")
        let grantedLater = state(unknown, fullDisk: observed)
        await grantedLater.refresh([.fullDiskAccess]).value
        try check(!grantedLater.asksBeforeScan, "access granted before any scan never asks")
    }

    /// FX4's resume: the kept scan runs at the next launch only with access observed and within its lifetime, then is forgotten.
    private static func aKeptScanRunsOnceAndOnlySoon() async throws {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let defaults = suite()
        defaults.set(true, forKey: PermissionsState.introKey)
        let asking = state(defaults, fullDisk: blocked)
        asking.allowAccess(thenScan: .storageHome, now: now)
        let reopened = state(defaults, fullDisk: observed)
        reopened.beginLaunch()
        try check(reopened.takePendingScan(now: now.addingTimeInterval(120)) == .storageHome, "Quit & Reopen with access runs the scan asked for")
        try check(reopened.takePendingScan(now: now.addingTimeInterval(121)) == nil, "once")
        try check(PendingScan.storageHome.screen == .storage && PendingScan.largeFilesHome.screen == .largeFiles, "on the page it was asked on")

        state(defaults, fullDisk: blocked).allowAccess(thenScan: .smartClean, now: now)
        let stillBlocked = state(defaults, fullDisk: blocked)
        stillBlocked.beginLaunch()
        try check(stillBlocked.takePendingScan(now: now.addingTimeInterval(60)) == nil, "no access, no scan")
        try check(state(defaults, fullDisk: observed).takePendingScan(now: now.addingTimeInterval(61)) == nil, "and it is forgotten")

        state(defaults, fullDisk: blocked).allowAccess(thenScan: .largeFilesHome, now: now)
        let late = state(defaults, fullDisk: observed)
        late.beginLaunch()
        try check(late.takePendingScan(now: now.addingTimeInterval(PermissionsState.pendingScanLifetime + 1)) == nil,
                  "a launch long after asks for nothing to run")
        // Build review finding 1: the kept scan goes as soon as it no longer stands.
        let answered = suite()
        answered.set(true, forKey: PermissionsState.introKey)
        let skip = state(answered, fullDisk: blocked)
        skip.allowAccess(thenScan: .smartClean, now: now)
        skip.scanWithoutAccess()
        try check(state(answered, fullDisk: observed).takePendingScan(now: now.addingTimeInterval(30)) == nil,
                  "Scan Without It after Allow drops the kept scan: it ran by hand")
        let other = state(answered, fullDisk: blocked)
        other.allowAccess(thenScan: .smartClean, now: now)
        other.showGuide(.fullDiskAccess)
        try check(other.pendingScan == nil && state(answered, fullDisk: observed).takePendingScan(now: now.addingTimeInterval(30)) == nil,
                  "the guide opened another way promises nothing, and keeps nothing")
        let fresh = suite()
        fresh.set(true, forKey: PermissionsState.introKey)
        state(fresh, fullDisk: blocked).allowAccess(thenScan: .largeFilesHome, now: now)
        let sameSession = state(fresh, fullDisk: observed)
        await sameSession.refresh([.fullDiskAccess]).value
        try check(!sameSession.asksBeforeScan && state(fresh, fullDisk: observed).takePendingScan(now: now.addingTimeInterval(30)) == nil,
                  "access taking effect in the session answers the question and starts nothing later (PM2)")
        let revoked = state(fresh, fullDisk: blocked)
        await revoked.refresh([.fullDiskAccess]).value
        try check(!revoked.asksBeforeScan, "once observed, a later refusal does not ask again: only the pages' warnings remain")

        // Build review finding 5: access granted while the Welcome step shows (⌘, then System Settings) takes the step away.
        let reading = Reading(blocked)
        let duringStep = PermissionsState(defaults: suite(), probes: PermissionProbes(fullDiskAccess: { reading.value },
                                                                                       finderAutomation: { .notVerified("not asked") }),
                                          open: { _ in true })
        duringStep.beginLaunch()
        try check(duringStep.welcomeStep, "the step shows while access is refused")
        reading.value = observed
        await duringStep.refreshOnActivation().value
        try check(!duringStep.welcomeStep && duringStep.introHandled && !duringStep.asksBeforeScan,
                  "back with access granted: the step goes and nothing asks before a scan")

        try check(PermissionCopy.steps(.fullDiskAccess, resumes: .smartClean).last?.contains("returns to Smart Clean") == true
                    && PermissionCopy.steps(.fullDiskAccess).last?.contains("never starts a scan") == true,
                  "the guide's last step says what a relaunch does, and only when a scan is kept")
    }

    private static func largeFilesHubOffersThePairWithoutAKey() throws {
        let pair: [LookLargeFilesHubModel.Action] = [.scanWithoutAccess, .allowAccess]
        let model = LookLargeFilesHubModel(phase: .idle, mark: "doc", value: nil, title: "t", sentence: nil, actions: pair, quiet: nil, showsFoot: true,
                                           scanBlocked: true)
        try check(model.commandR == nil, "neither button of the pair takes ⌘R")
        try check(!model.enabled(.scanWithoutAccess) && model.enabled(.allowAccess), "a held scan waits; the guide never does")
        try check(LookLargeFilesHubModel.Action.allowAccess.title == "Allow Full Disk Access"
                    && LookLargeFilesHubModel.Action.scanWithoutAccess.title == "Scan Without It", "the pair's words")
    }

    // MARK: Fixtures

    private static func suite() -> UserDefaults {
        UserDefaults(suiteName: "tinysift-permission-warnings-check-" + UUID().uuidString)!
    }

    private static func state(_ defaults: UserDefaults, fullDisk: PermissionObservation) -> PermissionsState {
        PermissionsState(defaults: defaults, probes: PermissionProbes(fullDiskAccess: { fullDisk }, finderAutomation: { .notVerified("not asked") }),
                         open: { _ in true })
    }

    private static func category(_ id: String, unread: Bool) -> FfiCleanCategory {
        FfiCleanCategory(id: id, label: id, inclusionReason: "fixture", family: "dev", risk: .safe, status: .found, desktopAction: .moveToTrash,
                         candidates: [], totalBytes: 0, unreadable: unread ? [FfiUnreadablePath(path: "/x", entries: 1, detail: "denied")] : [],
                         refused: [], comesBack: .appRecreates, section: .rebuilt, needsAdmin: false, prunes: false)
    }
}

/// A probe answer a check changes between reads, as System Settings would.
private final class Reading: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: PermissionObservation
    init(_ value: PermissionObservation) { stored = value }
    var value: PermissionObservation {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}

private struct PermissionWarningsFailure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}
