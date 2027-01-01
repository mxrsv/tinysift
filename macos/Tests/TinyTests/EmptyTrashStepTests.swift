import Foundation
import TinyEngine

/// The Empty Trash step after a clean (spec 2026-12-24-empty-trash-step, step 1). Every engine is `FakeCleanEngine`: no Trash is emptied.
@MainActor enum EmptyTrashStepTests {
    static func run() async throws {
        try theConfirmationNamesWhatGoes()
        try aTrashItCouldNotReadSaysSo()
        try whatWasThereBeforeIsNeverOverstated()
        try theTrashAmongOtherGroupsSaysSo()
        try sinceWhenIsSaidByDay()
        try await theStepShowsOnlyWhenSomethingMoved()
        try await theRowSaysWhatWasThereBefore()
        try await theRowReadsTheTrashAfterAMove()
        try await anEmptiedTrashHasItsOwnResult()
        try await aTrashEmptiedElsewhereEndsTheStep()
        try await aFailedEmptyKeepsTheStep()
        print("PASS: 11 Empty Trash step checks (the confirmation counts and names what goes, says when it could not read it, puts what was "
              + "there before the clean apart and only as a floor when it cannot know, since when, the row only after a move to the Trash, its older part, the emptied result, "
              + "a Trash found empty, and a failed one that keeps the step)")
    }

    private typealias T = CleanTests
    static let start = Date(timeIntervalSince1970: 1_798_000_000.5)
    private static let reach = CleanCopy.emptyTrashReach

    static func trash(_ evidence: [FfiEvidence], size: UInt64 = 7_400_000_000) -> FfiCleanCategory {
        T.category("trash", risk: .destructive, desktop: .emptyTrash,
                   candidates: [T.candidate("tr-1", risk: .destructive, size: size, path: "/u/.Trash", evidence: evidence)], comesBack: .notRecoverable)
    }

    static func entry(_ name: String, _ bytes: UInt64, _ added: Int64?) -> FfiEvidence { .trashEntry(name: name, bytes: bytes, addedAt: added) }

    static func confirm(_ evidence: [FfiEvidence], cleanStartedAt: Date? = EmptyTrashStepTests.start, endsUndo: Bool = false,
                        isFloor: Bool = false, bytes: UInt64 = 7_400_000_000) -> ConfirmationCopy {
        let scope = CleanControlScope(name: "the Trash", candidateIDs: ["tr-1"], categoryIDs: ["trash"],
                                      totals: CleanScopeTotals(count: 1, bytes: bytes, isFloor: isFloor))
        let base = ConfirmationCopy(title: "Empty the Trash?", message: "base", confirmLabel: "Empty Trash", isDestructive: true)
        return EmptyTrashConfirmation.copy(base, scope: scope, categories: [trash(evidence, size: bytes)], cleanStartedAt: cleanStartedAt, endsUndo: endsUndo)
    }

    /// The owner lost 50 worktrees to a dialog that named none of them: the count is every item's, the names the five largest.
    private static func theConfirmationNamesWhatGoes() throws {
        let names = (0..<5).map { entry("tree-\($0)", UInt64(500 - $0), 1_798_000_010) }
        let copy = confirm(names + [.trashRest(count: 48, bytes: 90)])
        try check(copy.message.hasPrefix("53 items · ") && copy.message.contains("deleted for good") && copy.message.hasSuffix(reach),
                  "every item is counted, for good, and how far Finder reaches: \(copy.message)")
        try check(copy.sections.count == 1 && copy.sections[0].shown.map(\.name) == (0..<5).map { "tree-\($0)" }
                  && copy.sections[0].rest?.text == "and 48 more", "the largest by name, then the rest: \(copy.sections)")
        try check(copy.sections[0].shown[0].caption?.hasPrefix("In the Trash since ") == true, "and since when")
        try check(copy.trashFolder == "/u/.Trash", "a way to take one out first")
        try check(copy.isDestructive && copy.title == "Empty the Trash?" && copy.confirmLabel == "Empty Trash" && copy.cancelLabel == "Cancel",
                  "the red button and Cancel stay")
        let one = confirm([entry("a.mov", 10, 1_798_000_010)])
        try check(one.message.hasPrefix("1 item · ") && one.sections[0].rest == nil, "one item, nothing more: \(one.message)")
        try check(confirm([]).message == "base" && confirm([]).sections.isEmpty && confirm([]).trashFolder == nil, "a Trash whose contents were not read keeps today's words")
    }

    /// Without Full Disk Access the dialog read `1 item · 0 KB+ from the Trash.` over a Trash of thousands, and never that it goes for good.
    private static func aTrashItCouldNotReadSaysSo() throws {
        var row = trash([], size: 0)
        row.candidates[0].unreadableEntries = 1
        func ask(_ ids: Set<String>, in categoryIDs: Set<String>, endsUndo: Bool = false) -> ConfirmationCopy {
            let scope = CleanControlScope(name: "the Trash", candidateIDs: ids, categoryIDs: categoryIDs, totals: CleanScopeTotals(count: ids.count, bytes: 0, isFloor: true))
            let base = ConfirmationCopy(title: "Empty the Trash?", message: "1 item · 0 KB+ from the Trash.", confirmLabel: "Empty Trash", isDestructive: true)
            return EmptyTrashConfirmation.copy(base, scope: scope, categories: [row], cleanStartedAt: start, endsUndo: endsUndo)
        }
        let copy = ask(["tr-1"], in: ["trash"])
        try check(copy.message == "\(EmptyTrashConfirmation.unread) \(EmptyTrashConfirmation.deletes) \(reach)", "no count, no 0 KB, and for good: \(copy.message)")
        try check(copy.trashFolder == "/u/.Trash" && copy.sections.isEmpty && copy.isDestructive && copy.title == "Empty the Trash?" && copy.confirmLabel == "Empty Trash",
                  "the Trash to open and look in first: \(copy)")
        try check(ask(["tr-1"], in: ["trash"], endsUndo: true).message.contains(EmptyTrashConfirmation.undoEnds), "an Undo that stands is named")
        let mixed = ask(["tr-1", "uc-1"], in: ["trash", "user-caches"])
        try check(mixed.message == "1 item · 0 KB+ from the Trash. \(EmptyTrashConfirmation.unreadInTheTrash)" && mixed.trashFolder == nil,
                  "among other groups, one sentence more: \(mixed.message)")
        try check(ask(["uc-1"], in: ["user-caches"]).message == "1 item · 0 KB+ from the Trash.", "a clean without the Trash is untouched")
    }

    /// The owner emptied 3.1 GB after a clean that had moved 0.3 GB: what was there before has its own box, asked about in the title.
    private static func whatWasThereBeforeIsNeverOverstated() throws {
        let gb: UInt64 = 1_000_000_000
        let size = { (bytes: UInt64) in CleanFigure.sizeText(bytes).replacingOccurrences(of: " ", with: "\u{00A0}") }
        let old = entry("old.mov", 2 * gb, 1_797_999_000), new = entry("new", 5 * gb, 1_798_000_001)
        let known = confirm([new, old])
        try check(known.title == "Also delete \(size(2 * gb)) from before this clean?" && known.confirmLabel == "Delete All \(size(7_400_000_000))",
                  "the title asks about the older part, the button names it all: \(known.title) \(known.confirmLabel)")
        try check(known.sections.map(\.title) == [EmptyTrashConfirmation.olderTitle, EmptyTrashConfirmation.newerTitle]
                  && known.sections.map(\.amount) == [size(2 * gb), size(5_400_000_000)] && known.sections.map(\.warns) == [true, false],
                  "two boxes that add up to the whole: \(known.sections)")
        try check(known.sections[1].rest?.text == "1 item" && known.sections[1].caution == nil && known.isDestructive && known.trashFolder == "/u/.Trash",
                  "the rest is a count, in red, with the Trash to open: \(known.sections[1])")
        let all = confirm([old, entry("older.zip", gb, 1)])
        try check(all.title == "Delete \(size(3 * gb)) from before this clean?" && all.sections.count == 1, "nothing of it is the clean's: \(all.title)")
        let many = confirm((0..<6).map { entry("old-\($0)", gb, 1) } + [entry("new", gb, 1_798_000_001)])
        try check(many.sections[0].shown.count == 4 && many.sections[0].rest?.text == "and 2 more" && many.sections[0].rest?.bytes == 2 * gb,
                  "four names, then what the others hold: \(many.sections[0])")
        // Two older clones of each other: emptying frees their blocks once, so no part's own share is known.
        let shared = confirm([entry("a", 4 * gb, 1), entry("b", 4 * gb, 1), entry("new", 3 * gb, 1_798_000_001)])
        try check(shared.title == "Also delete up to \(size(7_400_000_000)) from before this clean?" && shared.sections[1].amount == "up to \(size(3 * gb))",
                  "ceilings, never more than emptying frees: \(shared.title) \(shared.sections)")
        let clones = confirm((0..<8).map { entry("clone-\($0)", gb, 1_798_000_001) })
        try check(clones.sections[0].rest?.text == "and 3 more" && clones.sections[0].restAmount.isEmpty, "clones: a count, never 0 KB: \(clones.sections)")
        let few = confirm((0..<7).map { entry("item-\($0)", gb, 1_798_000_001) }, isFloor: true)
        try check(few.sections[0].restAmount == "at least \(CleanFigure.sizeText(2_400_000_000))", "with a folder it could not read, a floor: \(few.sections[0].restAmount)")
        let blind = confirm([entry("read", gb, 1_798_000_001), entry("closed", 0, 1_798_000_001)], isFloor: true).sections[0]
        try check(blind.shown.map(blind.size(of:)) == ["at least \(CleanFigure.sizeText(gb))", ""], "a folder it could not read is never 0 KB: \(blind)")
        // Clones of files outside the Trash: emptying frees nothing and still deletes them.
        let nothing = confirm([entry("a", 4 * gb, 1), entry("b", gb, 1_798_000_001)], bytes: 0)
        try check(nothing.confirmLabel == "Delete All 2 items" && nothing.sections.map(\.amount) == ["1 item", "1 item"], "no 0 KB over what goes: \(nothing)")
        try check(confirm([entry("b", gb, 1_798_000_001)], bytes: 0).message.hasPrefix("1 item. "), "nor in the message")
        let unread = confirm([new, old], isFloor: true)
        try check(unread.title == "Also delete at least \(size(2 * gb)) from before this clean?", "a folder it could not read makes it a floor: \(unread.title)")
        try check(unread.sections[1].amount == "at least \(size(5_400_000_000))", "on both sides: \(unread.sections[1])")
        let unsized = confirm([entry("empty", 0, 1), new])
        try check(unsized.title == "Also delete 1 item from before this clean?", "nothing to measure: a count: \(unsized.title)")
        for unsure in [[new, old, .trashRest(count: 1, bytes: 1)], [new, old, entry("undated", 1, nil)]] {
            let copy = confirm(unsure)
            try check(copy.title == "Also delete at least \(size(2 * gb)) from before this clean?"
                      && copy.sections[1].title == EmptyTrashConfirmation.restTitle && copy.sections[1].caution?.hasPrefix("1 of them may") == true,
                      "an item it cannot date makes it a floor, and is said: \(copy.title) \(copy.sections[1])")
        }
        // Core dates in whole seconds: an item moved in the second the clean began is the clean's.
        for evidence in [[new], [entry("same-second", gb, 1_798_000_000)]] {
            let copy = confirm(evidence)
            try check(!copy.message.contains("before this clean") && copy.title == "Empty the Trash?" && copy.sections.map(\.title) == [EmptyTrashConfirmation.allTitle]
                      && copy.sections[0].caution == nil, "every item is the clean's: nothing is said: \(copy.message)")
        }
        // The names are the clean's, the older items are among those core did not name: silence would hide them.
        for evidence in [[new, .trashRest(count: 48, bytes: 90)], [entry("undated", gb, nil)]] {
            try check(confirm(evidence).sections[0].caution == EmptyTrashConfirmation.mayBeOlder,
                      "an item it cannot date is never passed over: \(confirm(evidence).sections)")
        }
        let without = confirm([new, old], cleanStartedAt: nil)
        try check(without.title == "Empty the Trash?" && without.sections.map(\.title) == [EmptyTrashConfirmation.allTitle], "no clean to compare with: nothing is said")
    }

    private static func sinceWhenIsSaidByDay() throws {
        let calendar = Calendar.current
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: start)!
        func since(_ days: Int) -> String? {
            EmptyTrashConfirmation.since(Int64(calendar.date(byAdding: .day, value: -days, to: noon)!.timeIntervalSince1970), now: noon, calendar: calendar)
        }
        try check(EmptyTrashConfirmation.since(nil, now: noon) == nil, "no date, nothing said")
        try check(since(1) == "In the Trash since yesterday", "yesterday: \(String(describing: since(1)))")
        try check(Set([since(0), since(1), since(9)]).count == 3, "today is a time, an older day a date")
    }

    private static func theTrashAmongOtherGroupsSaysSo() throws {
        let scope = CleanControlScope(name: "the selected groups", candidateIDs: ["tr-1", "uc-1"], categoryIDs: ["trash", "user-caches"],
                                      totals: CleanScopeTotals(count: 2, bytes: 100))
        var base = ConfirmationCopy(title: "Clean?", message: "base", confirmLabel: "Clean", isDestructive: true)
        base.note = "note"
        let copy = EmptyTrashConfirmation.copy(base, scope: scope, categories: [trash([entry("a", 1, nil), .trashRest(count: 2, bytes: 1)])])
        try check(copy.message == "base This also deletes the 3 items in the Trash." && copy.note == "note" && copy.sections.isEmpty,
                  "one sentence more, the rest as it was: \(copy.message)")
        let without = CleanControlScope(name: "x", candidateIDs: ["uc-1"], categoryIDs: ["user-caches"], totals: CleanScopeTotals(count: 1, bytes: 1))
        try check(EmptyTrashConfirmation.copy(base, scope: without, categories: [trash([entry("a", 1, nil)])]) == base, "a clean without the Trash is untouched")
    }

    // MARK: On the board

    static func make(storage: any StorageEngine = FakeStorageEngine()) async -> (AppState, FakeCleanEngine, () -> Void) {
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
        // A flight over the board holds the Result sheet back for its whole length (D277).
        state.boardFlightTimes = BoardFlightTimes(lands: .zero, rest: .zero)
        // The checks' process has no window in front, and a flight waits for one (D294).
        state.isFront = { true }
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
        try check(freed.trashStep == nil && freed.title == BoardResult.completeTitle, "everything freed: no step")
        let (other, otherEngine, otherCleanup) = await make()
        defer { otherCleanup() }
        let result = try await clean(other, otherEngine, moved)
        try check(result.trashStep == BoardResult.stepText(CleanCopy.bytes(200)),
                  "something moved: the step says how much: \(String(describing: result.trashStep))")
    }

    private static func theRowSaysWhatWasThereBefore() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        let table = SmartCleanRefreshResults.make(clean: state.clean)
        func result(_ older: FfiTrashOlder?, run: BoardResult.TrashRun? = nil, left: UInt64 = 0, gone: Bool = false) -> BoardResult {
            let done = SmartCleanRefreshDone(stopped: false, freedBytes: 0, freedMark: .exact,
                                             summary: CleanDoneModel(freedBytes: 0, trashBytes: 300_000_000, failures: []), table: table)
            return BoardResult.make(done: done, freeSpace: nil, left: nil, finishedAt: nil, now: Date(), trashRun: run, trashLeft: left,
                                    trashGone: gone, trashOlder: older)
        }
        let older = FfiTrashOlder(items: 6, bytes: 2_700_000_000, incomplete: false)
        let row = result(older).trashOlder
        try check(row?.fromClean == "\(CleanCopy.bytes(300_000_000)) from this clean" && row?.fromBefore == "\(CleanCopy.bytes(2_700_000_000)) from before",
                  "both parts: \(String(describing: row))")
        let floor = result(FfiTrashOlder(items: 1, bytes: 0, incomplete: true)).trashOlder
        try check(floor?.fromBefore == "at least 1 item from before", "a floor says so, and nothing measured is a count: \(String(describing: floor))")
        let undated = result(FfiTrashOlder(items: 0, bytes: 0, incomplete: true)).trashOlder
        try check(undated?.title == BoardResult.mayHoldOlderTitle, "an item nobody can date is said: \(String(describing: undated))")
        for none in [result(nil), result(FfiTrashOlder(items: 0, bytes: 0, incomplete: false)), result(older, run: .notEmptied), result(older, left: 5)] {
            try check(none.trashOlder == nil && none.trashStep != nil, "nothing older known, or a failed Empty Trash: the one step")
        }
        try check(result(older, gone: true).trashOlder == nil, "a Trash found empty has no row")
    }

    /// The row's reading is asked for the run's own start, and a run that moved nothing asks for none.
    private static func theRowReadsTheTrashAfterAMove() async throws {
        let trash = OlderTrashEngine()
        let (state, engine, cleanup) = await make(storage: trash)
        defer { cleanup() }
        _ = try await clean(state, engine, moved)
        await state.readOlderTrash()
        let asked = await trash.asked
        try check(!asked.isEmpty && asked.allSatisfy { $0 == state.clean.runRecorder.current?.startedAt }, "asked for the run's start: \(asked)")
        let said = state.boardResult(now: Date())?.trashOlder
        await trash.fail()
        await state.readOlderTrash()
        try check(said != nil && state.boardResult(now: Date())?.trashOlder == said, "the sheet says it, also after a later read that failed")
        let (blind, blindEngine, blindCleanup) = await make(storage: OlderTrashEngine(older: nil))
        defer { blindCleanup() }
        _ = try await clean(blind, blindEngine, moved)
        await blind.readOlderTrash()
        try check(blind.boardResult(now: Date())?.trashOlder?.title == BoardResult.mayHoldOlderTitle, "a Trash that cannot be read is not called this clean's alone")
        let other = OlderTrashEngine()
        let (freed, freedEngine, freedCleanup) = await make(storage: other)
        defer { freedCleanup() }
        _ = try await clean(freed, freedEngine, report("uc-1", "user-caches", .deleted, .removed, freed: 200))
        await freed.readOlderTrash()
        let none = await other.asked
        try check(none.isEmpty && freed.boardResult(now: Date())?.trashOlder == nil, "nothing moved: the Trash is not read")
    }

    private actor OlderTrashEngine: StorageEngine {
        private(set) var asked: [Date] = []
        private var older: FfiTrashOlder?
        func fail() { older = nil }
        init(older: FfiTrashOlder? = FfiTrashOlder(items: 1, bytes: 500, incomplete: false)) { self.older = older }
        func storageScan(_ root: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiStorageReport {
            throw FfiError.Unsupported(detail: "no scan")
        }
        func diskCapacity() async -> FfiDiskCapacity? { nil }
        func trashOlder(than date: Date) async -> FfiTrashOlder? {
            asked.append(date)
            return older
        }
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
        try check(asked[0].sections.map(\.title) == [EmptyTrashConfirmation.olderTitle, EmptyTrashConfirmation.newerTitle]
                  && asked[0].sections[0].shown.map(\.name) == ["mine.mov"], "the dialog puts the older one apart, by name: \(asked[0].sections)")
        try await Task.sleep(nanoseconds: 50_000_000)
        let afterCancel = await engine.executed.count
        try check(afterCancel == ran && state.boardResult(now: Date())?.trashStep != nil, "a Cancel runs nothing and the step stays")
        await engine.answerRemoval(with: report("tr-1", "trash", .trashEmptied, .removed, freed: 300))
        state.boardEmptyTrash(present: { _, copy, _, decide in asked.append(copy); decide(true) })
        try await until { state.boardResult(now: Date())?.title == BoardResult.emptiedTitle && state.boardCleanRun == nil }
        let emptied = state.boardResult(now: Date())
        try check(emptied?.figures.map(\.kind) == [.freed] && emptied?.leadIsCleanable == true && emptied?.trashStep == nil,
                  "freed leads in green, no step left: \(String(describing: emptied?.figures))")
        try check(state.boardSheet == nil, "read from the Review sheet's head: no sheet opens by itself (D283)")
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
        try check(asked == 0 && result != nil && result?.trashStep == nil, "nothing asks and the step goes")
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
        try check(asked?.sections.first?.title == EmptyTrashConfirmation.olderTitle, "after a failed Empty Trash, still compared with the clean before it")
        // The clean is this state's own last one, whatever was pressed in between.
        try check(state.clean.cleanBeforeTrash != nil, "the failed run did not take its place")
        await engine.answerRemoval(with: report("tr-1", "trash", .trashEmptied, .removed, freed: 300))
        state.boardEmptyTrash(present: { _, _, _, decide in decide(true) })
        try await until { state.boardResult(now: Date())?.title == BoardResult.emptiedTitle }
        try check(state.clean.cleanBeforeTrash == nil, "an emptied Trash has no clean before it")
    }
}
