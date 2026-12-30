import Foundation
import TinyEngine

/// The missing-permission warnings' logic: R8's table of what each scan page shows for each
/// Full Disk Access reading (AC8), R1's and R3's statuses, the unread groups' names, and R7's question before the first scan with the
/// scan kept for the relaunch. Throwaway defaults suites and fake probes: nothing reads a protected folder or opens System Settings.
@MainActor enum PermissionWarningsTests {
    static func run() async throws {
        try largeFilesHubOffersThePairWithoutAKey()
        try theUnreadLineFollowsTheEvidence()
        try unreadGroupsAreNamedOnce()
        try await smartCleanSaysWhatItCouldNotRead()
        print("PASS: 4 permission warning checks (Large Files pair; Smart Clean's unread line for each Full Disk Access reading, its groups "
              + "named once, and the line on the Review and Result sheets after Scan Without It and after access was lost later)")
    }

    nonisolated private static let blocked = PermissionObservation.blocked("refused")
    nonisolated private static let unverified = PermissionObservation.notVerified("nothing to test")
    nonisolated private static let observed = PermissionObservation.observed("read")

    private static func largeFilesHubOffersThePairWithoutAKey() throws {
        let pair: [LookLargeFilesHubModel.Action] = [.scanWithoutAccess, .allowAccess]
        let model = LookLargeFilesHubModel(phase: .idle, mark: "doc", value: nil, title: "t", sentence: nil, actions: pair, quiet: nil, showsFoot: true,
                                           scanBlocked: true)
        try check(model.commandR == nil, "neither button of the pair takes ⌘R")
        try check(!model.enabled(.scanWithoutAccess) && model.enabled(.allowAccess), "a held scan waits; the guide never does")
        try check(LookLargeFilesHubModel.Action.allowAccess.title == "Allow Full Disk Access"
                    && LookLargeFilesHubModel.Action.scanWithoutAccess.title == "Scan Without It", "the pair's words")
    }

    /// The line stands on what the scan could not read, whatever the probe says; it names Full Disk Access only when macOS refuses it, and
    /// offers the guide only where the guide has something to do.
    private static func theUnreadLineFollowsTheEvidence() throws {
        let table: [(PermissionObservation, offers: Bool, blames: Bool)] = [
            (blocked, true, true), (unverified, true, false), (observed, false, false), (.checking, false, false)]
        for (observation, offers, blames) in table {
            let access = UnreadAccess(observation)
            let text = SmartCleanUnread.text(["Trash"], access: access) ?? ""
            try check(text.hasPrefix("Some folders couldn’t be read. TinySift couldn’t read part of Trash."), "\(observation.label): \(text)")
            try check(text.contains("Full Disk Access may fix that.") == blames, "\(observation.label): Full Disk Access named only on evidence")
            try check(access.offersReview == offers, "\(observation.label): the guide is \(offers ? "" : "not ")offered")
        }
        try check(SmartCleanUnread.text([], access: .blocked) == nil, "a scan that read everything says nothing, even with access refused")
        try check(PermissionCopy.unreadPart(["A", "B", "C", "D"], blamesAccess: false) == "TinySift couldn’t read part of A, B and 2 more.",
                  "two groups are named, the rest counted")
    }

    private static func unreadGroupsAreNamedOnce() throws {
        let cards = CleanCatalog.smartCards.map(\.card)
        guard let first = cards.first(where: { $0.categoryIDs.count == 1 }), let second = cards.last(where: { $0.categoryIDs.count == 1 && $0.id != first.id })
        else { throw PermissionWarningsFailure("the catalogue has single-category cards") }
        let name = { (card: CleanCatalog.Card) in CleanCatalog.cardNames[card.id] ?? card.title }
        let names = { (order: [String], unread: Bool) in
            SmartCleanUnread.names(categories: [category(first.categoryIDs[0], unread: unread), category(second.categoryIDs[0], unread: unread)],
                                   rowOrder: order, cards: CleanCatalog.smartCards)
        }
        try check(names([second.id, first.id], true) == [name(second), name(first)], "the list's order decides")
        try check(names([first.id], true) == [name(second), name(first)], "a group left out entirely, with no row to show it, comes first")
        try check(names([first.id], false).isEmpty, "a group read in full is not named")
    }

    /// Release 0.17 T3: both ways to scan without Full Disk Access end with the line on Review and on Result, and access granted since
    /// takes the button away. A scan that read everything has no line.
    private static func smartCleanSaysWhatItCouldNotRead() async throws {
        let skipped = suite()
        let reading = Reading(blocked)
        let without = AppFixture(skipped, reading)
        without.permissions.beginLaunch()
        try check(without.permissions.asksBeforeScan, "the first scan asks")
        _ = without.state.run(.scan(.largeFiles))
        try check(without.state.boardSheet == .largeFiles && !without.state.largeFiles.isScanning, "asked for in Search it asks too, in its sheet")
        without.state.boardSheet = nil
        await without.state.largeFiles.scan()?.value
        _ = without.state.run(.scan(.largeFiles))
        try check(without.state.largeFiles.isScanning, "a list already found has no question to show: it scans")
        await without.state.largeFiles.scanInCore?.value
        without.state.boardSheet = nil
        without.permissions.scanWithoutAccess()
        try await without.saysSo("after Scan Without It")
        without.cleanup()

        let lost = suite()
        reading.value = observed
        let after = AppFixture(lost, reading)
        after.permissions.beginLaunch()
        reading.value = blocked
        await after.permissions.refreshOnActivation().value
        try check(!after.permissions.asksBeforeScan, "access seen once answered the question, so losing it asks nothing")
        try await after.saysSo("after access was lost")

        reading.value = observed
        await after.permissions.refreshOnActivation().value
        try check(!UnreadAccess(after.permissions.observation(.fullDiskAccess)).offersReview, "access granted since: no button")
        await after.engine.useCategories([CleanTests.category("user-logs", candidates: [CleanTests.candidate("lg-1", size: 300, path: "/l/lg-1")])])
        await after.state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(after.review.gap == nil, "a scan that read everything has no row: \(String(describing: after.review.gap))")
        after.cleanup()
    }

    // MARK: Fixtures

    /// The window's state over the fake engine, on a Mac that refuses the Trash and Mail's folder as macOS does without Full Disk Access:
    /// the Trash's one item with nothing read inside it, Mail's category with no item and its folder unread. Nothing is cleaned.
    @MainActor private struct AppFixture {
        let state: AppState
        let engine = FakeCleanEngine()
        let permissions: PermissionsState
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-unread-" + UUID().uuidString)

        init(_ defaults: UserDefaults, _ reading: Reading) {
            permissions = PermissionsState(defaults: defaults, probes: PermissionProbes(fullDiskAccess: { reading.value },
                                                                                        finderAutomation: { .notVerified("not asked") }),
                                           open: { _ in true })
            state = AppState(cleanEngine: engine, largeFilesEngine: FakeLargeFilesEngine(), markerDirectory: directory, permissions: permissions, cleanDefaults: defaults)
            state.clean.runRecorder.readFreeSpace = { nil }
            state.clean.runRecorder.settleDelay = .zero
        }

        var review: BoardReview { BoardReview.make(clean: state.clean, busy: false, now: Date(), xcode: .absent) }

        func cleanup() { try? FileManager.default.removeItem(at: directory) }

        func saysSo(_ route: String) async throws {
            var trash = CleanTests.candidate("tr-1", risk: .destructive, size: 0, path: "/u/.Trash")
            trash.unreadableEntries = 1
            var mail = CleanTests.category("mail-attachments", risk: .review, comesBack: .trashOnly)
            mail.unreadable = [FfiUnreadablePath(path: "/u/Library/Mail", entries: 1, detail: "Operation not permitted")]
            await engine.useCategories([
                CleanTests.category("user-logs", candidates: [CleanTests.candidate("lg-1", size: 300, path: "/l/lg-1")]), mail,
                CleanTests.category("trash", risk: .destructive, desktop: .emptyTrash, candidates: [trash], comesBack: .notRecoverable)])
            await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
            let access = UnreadAccess(permissions.observation(.fullDiskAccess))
            let gap = review.gap
            try check(Set(gap?.groups.map(\.name) ?? []) == ["Trash", "Mail Attachments"], "\(route), Review names what was left out: \(String(describing: gap))")
            try check(gap?.accessHelps == true && access.offersReview,
                      "\(route), Review says why and offers the guide")

            let removed = FfiRemovalResult(candidateId: "lg-1", categoryId: "user-logs", path: "/l/lg-1", sizeBytes: 300, outcome: .deleted,
                                           extent: .removed, bytesFreed: 300, bytesLeft: 0, cause: nil)
            await engine.answerRemoval(with: FfiRemovalReport(
                results: [removed], bytesSelected: 300, bytesFreed: 300, bytesFreedIsUpperBound: false, bytesMovedToTrash: 0, deletedCount: 1,
                movedCount: 0, failedCount: 0, skippedCount: 0, notAttemptedCount: 0, stopped: nil, bytesRequested: 0, authenticationCancelled: false))
            state.clean.setTicks(in: Set(state.clean.categories.map(\.id)), to: [])
            state.clean.toggle(card: "logs")
            BoardReviewClean.request(clean: state.clean, busy: false, started: { state.boardCleanStarted($0) },
                                     present: { _, _, _, decide in decide(true) })
            for _ in 0..<400 where state.boardResult(now: Date()) == nil { try await Task.sleep(nanoseconds: 5_000_000) }
            guard let result = state.boardResult(now: Date()) else { throw PermissionWarningsFailure("\(route), the run has a result") }
            try check(Set(result.unread) == ["Trash", "Mail Attachments"], "\(route), Result names them too: \(result.unread)")
        }
    }

    private static func suite() -> UserDefaults {
        UserDefaults(suiteName: "tinysift-permission-warnings-check-" + UUID().uuidString)!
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
