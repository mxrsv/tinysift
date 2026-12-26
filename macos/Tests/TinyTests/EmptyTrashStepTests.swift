import Foundation
import TinyEngine

/// The Empty Trash step after a clean (spec 2026-12-24-empty-trash-step, step 1). Every engine is `FakeCleanEngine`: no Trash is emptied.
@MainActor enum EmptyTrashStepTests {
    static func run() async throws {
        defer { EmptyTrashSwitch.override = nil }
        EmptyTrashSwitch.override = true
        try theConfirmationNamesWhatGoes()
        try whatWasThereBeforeIsNeverOverstated()
        try theTrashAmongOtherGroupsSaysSo()
        try await theStepShowsOnlyWhenSomethingMoved()
        try await anEmptiedTrashHasItsOwnResult()
        try await aTrashEmptiedElsewhereEndsTheStep()
        try await aFailedEmptyKeepsTheStep()
        EmptyTrashSwitch.override = false
        try await offDrawsWhatItDid()
        print("PASS: 8 Empty Trash step checks (the confirmation counts and names what goes, says what was there "
              + "before the clean and only as a floor when it cannot know, the row only after a move to the Trash, the emptied result, "
              + "a Trash found empty, a failed one that keeps the step, and the switch off)")
    }

    private typealias T = CleanTests
    static let start = Date(timeIntervalSince1970: 1_798_000_000.5)
    private static let reach = CleanCopy.emptyTrashReach

    static func trash(_ evidence: [FfiEvidence], size: UInt64 = 7_400_000_000) -> FfiCleanCategory {
        T.category("trash", risk: .destructive, desktop: .emptyTrash,
                   candidates: [T.candidate("tr-1", risk: .destructive, size: size, path: "/u/.Trash", evidence: evidence)], comesBack: .notRecoverable)
    }

    static func entry(_ name: String, _ bytes: UInt64, _ added: Int64?) -> FfiEvidence { .trashEntry(name: name, bytes: bytes, addedAt: added) }

    static func confirm(_ evidence: [FfiEvidence], cleanStartedAt: Date? = EmptyTrashStepTests.start, endsUndo: Bool = false) -> ConfirmationCopy {
        let scope = CleanControlScope(name: "the Trash", candidateIDs: ["tr-1"], categoryIDs: ["trash"],
                                      totals: CleanScopeTotals(count: 1, bytes: 7_400_000_000))
        let base = ConfirmationCopy(title: "Empty the Trash?", message: "base", confirmLabel: "Empty Trash", isDestructive: true)
        return EmptyTrashConfirmation.copy(base, scope: scope, categories: [trash(evidence)], cleanStartedAt: cleanStartedAt, endsUndo: endsUndo)
    }

    /// The owner lost 50 worktrees to a dialog that named none of them: the count is every item's, the names the five largest.
    private static func theConfirmationNamesWhatGoes() throws {
        let names = (0..<5).map { entry("tree-\($0)", UInt64(500 - $0), 1_798_000_010) }
        let copy = confirm(names + [.trashRest(count: 48, bytes: 90)])
        try check(copy.message.hasPrefix("53 items · ") && copy.message.contains("deleted for good") && copy.message.hasSuffix(reach),
                  "every item is counted, for good, and how far Finder reaches: \(copy.message)")
        try check(copy.paths == (0..<5).map { "/u/.Trash/tree-\($0)" } && copy.showsNames && copy.pathsMore == "and 48 more",
                  "the largest by name, then the rest: \(copy.paths) \(String(describing: copy.pathsMore))")
        try check(copy.isDestructive && copy.title == "Empty the Trash?" && copy.confirmLabel == "Empty Trash" && copy.cancelLabel == "Cancel",
                  "the red button and Cancel stay")
        let one = confirm([entry("a.mov", 10, 1_798_000_010)])
        try check(one.message.hasPrefix("1 item · ") && one.pathsMore == nil, "one item, nothing more: \(one.message)")
        try check(confirm([]).message == "base" && confirm([]).paths.isEmpty, "a Trash whose contents were not read keeps today's words")
    }

    private static func whatWasThereBeforeIsNeverOverstated() throws {
        let gb: UInt64 = 1_000_000_000
        let old = entry("old.mov", 2 * gb, 1_797_999_000), new = entry("new", 5 * gb, 1_798_000_001)
        let known = confirm([new, old]).message
        try check(known.contains(". 1 item was there before this clean."), "every item dated: the exact count: \(known)")
        try check(confirm([old, old]).message.contains("All of it was there before this clean."), "nothing of it is the clean's")
        for unsure in [[new, old, .trashRest(count: 1, bytes: 1)], [new, old, entry("undated", 1, nil)]] {
            let message = confirm(unsure).message
            try check(message.contains("At least 1 item was there before"), "an item it cannot date makes it a floor: \(message)")
        }
        // Core dates in whole seconds: an item moved in the second the clean began is the clean's.
        for evidence in [[new], [entry("same-second", gb, 1_798_000_000)]] {
            try check(!confirm(evidence).message.contains("before this clean"), "every item is the clean's: nothing is said: \(confirm(evidence).message)")
        }
        // The names are the clean's, the older items are among those core did not name: silence would hide them.
        for evidence in [[new, .trashRest(count: 48, bytes: 90)], [entry("undated", gb, nil)]] {
            try check(confirm(evidence).message.contains("Some of it may have been there before this clean."),
                      "an item it cannot date is never passed over: \(confirm(evidence).message)")
        }
        try check(!confirm([new, old], cleanStartedAt: nil).message.contains("before this clean"), "no clean to compare with: nothing is said")
    }

    private static func theTrashAmongOtherGroupsSaysSo() throws {
        let scope = CleanControlScope(name: "the selected groups", candidateIDs: ["tr-1", "uc-1"], categoryIDs: ["trash", "user-caches"],
                                      totals: CleanScopeTotals(count: 2, bytes: 100))
        var base = ConfirmationCopy(title: "Clean?", message: "base", confirmLabel: "Clean", isDestructive: true)
        base.note = "note"
        let copy = EmptyTrashConfirmation.copy(base, scope: scope, categories: [trash([entry("a", 1, nil), .trashRest(count: 2, bytes: 1)])])
        try check(copy.message == "base This also deletes the 3 items in the Trash." && copy.note == "note" && copy.paths.isEmpty,
                  "one sentence more, the rest as it was: \(copy.message)")
        let without = CleanControlScope(name: "x", candidateIDs: ["uc-1"], categoryIDs: ["user-caches"], totals: CleanScopeTotals(count: 1, bytes: 1))
        try check(EmptyTrashConfirmation.copy(base, scope: without, categories: [trash([entry("a", 1, nil)])]) == base, "a clean without the Trash is untouched")
    }

    // MARK: On the board

    static func make(storage: (any StorageEngine)? = nil) async -> (AppState, FakeCleanEngine, () -> Void) {
        let name = "tinysift-empty-trash-step-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        let permissions = PermissionsState(
            defaults: defaults,
            probes: PermissionProbes(fullDiskAccess: { .observed("allowed") }, finderAutomation: { .observed("allowed") }),
            open: { _ in true })
        permissions.beginLaunch()
        let engine = FakeCleanEngine()
        let state = AppState(cleanEngine: engine, storageEngine: storage, markerDirectory: directory, permissions: permissions, cleanDefaults: defaults)
        state.clean.runRecorder.readFreeSpace = { nil }
        state.clean.runRecorder.settleDelay = .zero
        await engine.useCategories(caches)
        await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (state, engine, {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        })
    }

    static let caches = [T.category("user-caches", candidates: [T.candidate("uc-1", size: 200, path: "/c/uc-1")])]

    static func report(_ id: String, _ category: String, _ outcome: FfiRemovalOutcome, _ extent: FfiRemovalExtent, moved: UInt64 = 0,
                               freed: UInt64 = 0) -> FfiRemovalReport {
        let result = FfiRemovalResult(candidateId: id, categoryId: category, path: "/x/\(id)", sizeBytes: moved + freed, outcome: outcome,
                                      extent: extent, bytesFreed: freed, bytesLeft: 0, cause: nil)
        return FfiRemovalReport(results: [result], bytesSelected: moved + freed, bytesFreed: freed, bytesFreedIsUpperBound: false,
                                bytesMovedToTrash: moved, deletedCount: outcome == .deleted ? 1 : 0, movedCount: moved > 0 ? 1 : 0, failedCount: 0,
                                skippedCount: 0, notAttemptedCount: 0, stopped: nil, bytesRequested: 0, authenticationCancelled: false)
    }

    static func until(_ condition: () async -> Bool) async throws {
        for _ in 0..<400 {
            if await condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        throw CheckFailure(message: "the flow never reached the state the check waits for")
    }

    /// Cleans App caches with the dialog answered Yes, and hands over the result `report` leaves.
    private static func clean(_ state: AppState, _ engine: FakeCleanEngine, _ report: FfiRemovalReport) async throws -> BoardResult {
        await engine.answerRemoval(with: report)
        state.clean.setTicks(in: Set(state.clean.categories.map(\.id)), to: [])
        state.clean.toggle(card: "user-caches")
        state.openReviewSheet()
        state.boardRequestClean(present: { _, _, _, decide in decide(true) })
        try await until { state.boardSheet == .result }
        guard let result = state.boardResult(now: Date()) else { throw CheckFailure(message: "the run has a result") }
        return result
    }

    private static let moved = report("uc-1", "user-caches", .movedToTrash, .movedToTrash, moved: 200)

    /// The owner does not want one more step after every clean: a run that freed everything shows none.
    private static func theStepShowsOnlyWhenSomethingMoved() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        let freed = try await clean(state, engine, report("uc-1", "user-caches", .deleted, .removed, freed: 200))
        try check(freed.trashStep == nil && !freed.emptiesTrash && freed.title == BoardResult.completeTitle, "everything freed: no step")
        let (other, otherEngine, otherCleanup) = await make()
        defer { otherCleanup() }
        let result = try await clean(other, otherEngine, moved)
        try check(result.trashStep == BoardResult.stepText(CleanCopy.bytes(200)) && result.emptiesTrash,
                  "something moved: the step says how much: \(String(describing: result.trashStep))")
    }

    /// Empty Trash asks with the names and what was there before; a Cancel runs nothing; a Yes ends in the emptied result.
    private static func anEmptiedTrashHasItsOwnResult() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        _ = try await clean(state, engine, moved)
        let now = Int64(Date().timeIntervalSince1970)
        await engine.useCategories(caches + [trash([entry("uc-1", 200, now + 5), entry("mine.mov", 100, now - 3_600)], size: 300)])
        let ran = await engine.executed.count
        var asked: [ConfirmationCopy] = []
        state.boardEmptyTrash(present: { _, copy, _, decide in asked.append(copy); decide(false) })
        try await until { asked.count == 1 }
        try check(asked[0].paths == ["/u/.Trash/uc-1", "/u/.Trash/mine.mov"] && asked[0].message.contains("was there before this clean"),
                  "the dialog names both and says one is older: \(asked[0].message)")
        try await Task.sleep(nanoseconds: 50_000_000)
        let afterCancel = await engine.executed.count
        try check(afterCancel == ran && state.boardResult(now: Date())?.trashStep != nil, "a Cancel runs nothing and the step stays")
        await engine.answerRemoval(with: report("tr-1", "trash", .trashEmptied, .removed, freed: 300))
        state.boardEmptyTrash(present: { _, copy, _, decide in asked.append(copy); decide(true) })
        try await until { state.boardResult(now: Date())?.title == BoardResult.emptiedTitle && state.boardSheet == .result }
        let emptied = state.boardResult(now: Date())
        try check(emptied?.figures.map(\.kind) == [.freed] && emptied?.leadIsCleanable == true && emptied?.trashStep == nil,
                  "freed leads in green, no step left: \(String(describing: emptied?.figures))")
    }

    /// Emptied in Finder since: the press says so and the step goes, so the sheet never asks for what is done.
    private static func aTrashEmptiedElsewhereEndsTheStep() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        _ = try await clean(state, engine, moved)
        // As core reports it: the Trash folder is still a row, with no item in it.
        await engine.useCategories(caches + [trash([], size: 0)])
        var asked = 0
        state.boardEmptyTrash(present: { _, _, _, decide in asked += 1; decide(true) })
        try await until { state.actions.notice?.text == CleanCopy.trashAlreadyEmpty }
        let result = state.boardResult(now: Date())
        try check(asked == 0 && result != nil && result?.trashStep == nil && result?.emptiesTrash == false, "nothing asks and the step goes")
        try check(result?.figures.map(\.kind) == [.moved], "what the run did is still said")
    }

    /// Finder refused or gave up: the sheet never says the Trash was emptied, and the step stays with what is still there.
    private static func aFailedEmptyKeepsTheStep() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        _ = try await clean(state, engine, moved)
        await engine.useCategories(caches + [trash([entry("uc-1", 300, 1)], size: 300)])
        let failed = FfiRemovalResult(candidateId: "tr-1", categoryId: "trash", path: "/u/.Trash", sizeBytes: 300,
                                      outcome: .failed(reason: .automationDenied, detail: "denied", sourceStillPresent: true),
                                      extent: .notRemoved, bytesFreed: 0, bytesLeft: 300, cause: .automationDenied)
        await engine.answerRemoval(with: FfiRemovalReport(
            results: [failed], bytesSelected: 300, bytesFreed: 0, bytesFreedIsUpperBound: false, bytesMovedToTrash: 0, deletedCount: 0, movedCount: 0,
            failedCount: 1, skippedCount: 0, notAttemptedCount: 0, stopped: nil, bytesRequested: 0, authenticationCancelled: false))
        state.boardEmptyTrash(present: { _, _, _, decide in decide(true) })
        try await until { state.boardSheet == .result && state.boardResult(now: Date())?.title == BoardResult.notEmptiedTitle }
        let result = state.boardResult(now: Date())
        try check(result?.trashStep == BoardResult.stepText(CleanCopy.bytes(300)) && result?.stayed.isEmpty == false,
                  "the step stays, with why: \(String(describing: result?.trashStep))")
        // Core measures nothing as left when it skipped the row (the Trash changed under the dialog) or never reached it.
        for (outcome, left) in [(FfiRemovalOutcome.skipped(reason: .changed, detail: nil), UInt64(300)), (.notAttempted, 300),
                                (.skipped(reason: .missing, detail: nil), 0), (.trashEmptied, 0)] {
            var run = report("tr-1", "trash", outcome, .notRemoved)
            run.results[0].sizeBytes = 300
            try check(BoardResult.trashLeft(run) == left, "what the Trash still holds after \(outcome): \(BoardResult.trashLeft(run))")
        }
        var asked: ConfirmationCopy?
        state.boardEmptyTrash(present: { _, copy, _, decide in asked = copy; decide(false) })
        try await until { asked != nil }
        try check(asked?.message.contains("before this clean") == false, "a failed Empty Trash is no clean to compare with")
    }

    /// AC1: a release draws the gray button, today's title and today's dialog.
    private static func offDrawsWhatItDid() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        let result = try await clean(state, engine, moved)
        try check(result.trashStep == nil && result.emptiesTrash, "the gray button, no row")
        await engine.useCategories(caches + [trash([entry("a.mov", 100, 1)], size: 100)])
        await engine.answerRemoval(with: report("tr-1", "trash", .trashEmptied, .removed, freed: 100))
        var asked: ConfirmationCopy?
        state.boardEmptyTrash(present: { _, copy, _, decide in asked = copy; decide(true) })
        try await until { state.boardSheet == .result && state.boardResult(now: Date())?.leadIsCleanable == true }
        try check(asked?.paths.isEmpty == true && state.boardResult(now: Date())?.title == BoardResult.completeTitle, "today's dialog and title")
    }
}
