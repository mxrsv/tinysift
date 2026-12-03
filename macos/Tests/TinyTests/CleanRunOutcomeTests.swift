import Foundation
import TinyEngine

/// CL10–CL15: after a run the screen stays on its list, each row remembers what happened to it, and what a run cleaned can
/// never be ticked again until a new scan. Core keeps the discovery and does not drop removed candidates, so the app does.
@MainActor enum CleanRunOutcomeTests {
    static func run() async throws {
        try await runStaysOnTheList()
        try await rowsAndSummaryTellWhatHappened()
        try await cleanedItemsCannotBeTickedAgain()
        try await secondRunOnlyTakesWhatIsLeft()
        try await aCoveredCandidateGoesWithItsParent()
        try await scanClearsTheOutcomes()
        try await unknownOutcomeStillRequiresARescan()
        try await aRequestedRemovalIsNotDeleted()
        print("PASS: 8 clean run outcome checks (list stays, row outcomes and summary, no re-ticking, second run, covered items, scan clears, unknown outcome, requested runtimes)")
    }

    private typealias T = CleanTests

    private static let failure = FfiRemovalOutcome.failed(reason: .deleteFailed, detail: "Directory not empty", sourceStillPresent: true)

    /// Four rows: `logs` deleted whole, `docs` moved whole, `builds` half deleted with one failure, `tool` not attempted, and
    /// `idle`, which no run touches. Distinct sizes, so a wrong sum cannot match by luck.
    private static func categories() -> [FfiCleanCategory] {
        [T.category("logs", candidates: [T.candidate("l1", size: 100), T.candidate("l2", size: 200), T.candidate("l3", size: 300)]),
         T.category("docs", risk: .review, candidates: [T.candidate("d1", risk: .review, size: 1_000), T.candidate("d2", risk: .review, size: 2_000)],
                    comesBack: .trashOnly),
         T.category("builds", candidates: [T.candidate("b1", size: 40), T.candidate("b2", size: 50)]),
         T.category("tool", candidates: [T.candidate("t1", size: 7)]),
         T.category("idle", candidates: [T.candidate("u1", size: 9)])]
    }

    private static let outcomes: [String: FfiRemovalOutcome] = [
        "l1": .deleted, "l2": .deleted, "l3": .pruned(bytesFreed: 250), "d1": .movedToTrash, "d2": .movedToTrash,
        "b1": failure, "b2": .deleted, "t1": .notAttempted]

    private static func make() async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(categories())
        return (clean, engine, cleanup)
    }

    /// Selects exactly `ids`, previews, confirms and runs; core answers `outcomes` for the items the preview carries.
    @discardableResult
    private static func run(_ clean: CleanState, _ engine: FakeCleanEngine, selecting ids: Set<String>,
                            answers: [String: FfiRemovalOutcome] = outcomes) async throws -> FfiPreview {
        for id in clean.selection.symmetricDifference(ids) { clean.toggle(candidate: id) }
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        // Core measures what each item freed (FG2); here a deletion frees its scan size and a prune what its tool reported.
        let results = preview.items.map { item in
            let outcome = answers[item.candidateId] ?? .notAttempted
            let freed: UInt64 = switch outcome {
            case .deleted, .trashEmptied: item.sizeBytes
            case .pruned(let bytes): bytes
            default: 0
            }
            return FfiRemovalResult(candidateId: item.candidateId, categoryId: item.categoryId, path: item.path, sizeBytes: item.sizeBytes,
                                    outcome: outcome, bytesFreed: freed)
        }
        var report = T.removal(results.map(\.outcome))
        report.results = results
        await engine.answerRemoval(with: report)
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        return preview
    }

    private static let everything: Set<String> = ["l1", "l2", "l3", "d1", "d2", "b1", "b2", "t1"]

    /// CL10: a report lands back on the same list, not on a result page; the full result stays for Details.
    private static func runStaysOnTheList() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        let before = clean.categories
        try await run(clean, engine, selecting: everything)
        try check(clean.phase == .ready && clean.categories == before && clean.discovery != nil, "the run returns to the same discovery")
        try check(clean.report != nil && clean.preview == nil && !clean.reviewing, "the report is kept for Details; the preview is consumed")
        try check(clean.error == nil, "a run that returned a report shows no error")
    }

    /// CL11–CL13: per row what was deleted, moved and left, with core's first reason; per run the hero's three figures.
    private static func rowsAndSummaryTellWhatHappened() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        try check(clean.rowOutcome(for: "logs") == nil && clean.runSummary == nil, "before a run nothing is cleaned")
        try await run(clean, engine, selecting: everything)
        let logs = clean.rowOutcome(for: "logs"), docs = clean.rowOutcome(for: "docs")
        try check(logs == CleanRowOutcome(total: 3, deleted: 3, moved: 0, notCleaned: 0, reason: nil, deletedBytes: 550, movedBytes: 0, remainingBytes: 0)
                  && logs?.isComplete == true, "a row whose items were all deleted or pruned is complete; every item counts what core measured it freeing (a prune 250 of its 300)")
        try check(docs == CleanRowOutcome(total: 2, deleted: 0, moved: 2, notCleaned: 0, reason: nil, deletedBytes: 0, movedBytes: 3_000, remainingBytes: 0)
                  && docs?.isComplete == true, "a row whose items all went to the Trash is complete as moved")
        let builds = clean.rowOutcome(for: "builds")
        try check(builds == CleanRowOutcome(total: 2, deleted: 1, moved: 0, notCleaned: 1, reason: CleanCopy.outcome(failure),
                                            deletedBytes: 50, movedBytes: 0, remainingBytes: 40) && builds?.isComplete == false,
                  "a partly cleaned row keeps core's reason and only what is left")
        let tool = clean.rowOutcome(for: "tool")
        try check(tool?.notCleaned == 1 && tool?.deleted == 0 && tool?.reason == CleanCopy.outcome(.notAttempted) && tool?.remainingBytes == 7,
                  "an item the run did not reach is not cleaned, with core's wording")
        try check(clean.rowOutcome(for: "idle") == nil && clean.rowOutcome(for: "nothing") == nil, "a row the run did not touch has no outcome")
        // The fake report's totals count items (4 freed incl. pruned, 2 moved): the summary carries Rust's totals, as Details does.
        try check(clean.runSummary == CleanRunSummary(deletedBytes: 4, movedBytes: 2, notCleaned: 2),
                  "the run's deleted bytes, moved bytes and not-cleaned count, from the report like Details")
    }

    /// The state, not the view, keeps cleaned items out: toggles, the checkbox, the hero's totals and the preselection.
    private static func cleanedItemsCannotBeTickedAgain() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        let movableBefore = clean.movableBytes
        try await run(clean, engine, selecting: everything)
        try check(clean.cleanedIDs == ["l1", "l2", "l3", "d1", "d2", "b2"], "done items are the deleted, pruned and moved ones")
        try check(clean.selection.isEmpty, "nothing stays ticked after a run, not even what failed (CL11)")
        clean.toggle(candidate: "b1")
        clean.toggle(candidate: "t1")
        try check(clean.selection == ["b1", "t1"], "what failed or was not attempted can be ticked again")
        try check(clean.reviewedCategories.flatMap(\.candidates).map(\.id).sorted() == ["b1", "t1"],
                  "the review lists only what is still there, not b2 beside b1")
        clean.toggle(candidate: "l1")
        clean.toggle(candidate: "d1")
        try check(clean.selection == ["b1", "t1"], "a cleaned item cannot be ticked")
        clean.toggle(category: "logs")
        clean.toggle(category: "docs")
        try check(clean.selection == ["b1", "t1"] && clean.checkState(of: clean.categories[0]) == .off && !clean.canInspect(category: "logs"),
                  "a category with nothing left cannot be toggled, ticked or inspected")
        try check(clean.canInspect(category: "builds") && clean.canInspect(category: "idle"), "a row with something left can still be inspected")
        clean.toggle(candidate: "b1")
        try check(clean.selection == ["t1"], "a failed item can be unticked")
        clean.toggle(candidate: "b1")
        try check(clean.selection == ["b1", "t1"], "a failed item can be ticked again")
        clean.toggle(category: "builds")
        try check(clean.selection == ["t1"], "a click on a partly cleaned category clears it")
        clean.toggle(category: "builds")
        try check(clean.selection == ["b1", "t1"] && clean.checkState(of: clean.categories[2]) == .on,
                  "and ticks only what is left: b2 is gone, so b1 alone makes it fully ticked")
        try check(clean.selectedBytes == 47, "the hero counts the failed and unattempted items only")
        try check(clean.movableBytes == 40 + 7 + 9 && clean.movableBytes < movableBefore, "the total drops by what was cleaned")
        clean.toggle(candidate: "u1")
        try check(clean.selection.contains("u1"), "an item the run never touched is still tickable")
    }

    /// AC4: a second Clean from the same list succeeds without a rescan, and only carries what is left.
    private static func secondRunOnlyTakesWhatIsLeft() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        try await run(clean, engine, selecting: everything)
        for id in ["b1", "t1", "u1"] { clean.toggle(candidate: id) }
        await clean.requestPreview()?.value
        try check(Set(clean.preview?.items.map(\.candidateId) ?? []) == ["b1", "t1", "u1"], "the next preview holds no cleaned id")
        let second = try await run(clean, engine, selecting: ["b1", "t1", "u1"], answers: ["b1": .deleted, "t1": .movedToTrash, "u1": .deleted])
        try check(Set(second.items.map(\.candidateId)) == ["b1", "t1", "u1"], "the second run carries the three items")
        let executed = await engine.executed
        try check(executed.count == 2 && clean.phase == .ready, "a second run needs no scan")
        try check(clean.rowOutcome(for: "logs")?.isComplete == true && clean.rowOutcome(for: "builds")?.isComplete == true
                  && clean.rowOutcome(for: "builds")?.notCleaned == 0 && clean.rowOutcome(for: "tool")?.moved == 1,
                  "the first run's rows stay, and the retried item is cleaned now")
        try check(clean.cleanedIDs.count == 9 && clean.selection.isEmpty, "everything is cleaned and nothing stays ticked")
        try check(clean.runSummary == CleanRunSummary(deletedBytes: 2, movedBytes: 1, notCleaned: 0), "the summary is the latest run's")
        try check(!clean.canReview, "with nothing selected there is nothing to review")
    }

    /// A preview item carries the candidates inside its path: when it is cleaned, so are they, and the hero never counts them.
    private static func aCoveredCandidateGoesWithItsParent() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories([
            T.category("outer", candidates: [T.candidate("parent", size: 500, path: "/Users/alice/Library/Caches/app")]),
            T.category("inner", candidates: [T.candidate("child", size: 120, path: "/Users/alice/Library/Caches/app/thumbs")])])
        await clean.scan()?.value
        clean.toggle(candidate: "child")
        let preview = try await run(clean, engine, selecting: ["parent"], answers: ["parent": .deleted])
        try check(preview.items.first?.covers.map(\.candidateId) == ["child"], "the preview says the parent carries the child")
        try check(clean.cleanedIDs == ["parent", "child"] && clean.rowOutcome(for: "inner")?.isComplete == true
                  && clean.rowOutcome(for: "inner")?.deletedBytes == 120, "the child is cleaned with the parent")
        try check(clean.runSummary?.deletedBytes == clean.report?.bytesFreed && clean.movableBytes == 0,
                  "the summary takes Rust's total, never parent plus child, and nothing is left to clean")
        clean.toggle(candidate: "child")
        try check(clean.selection.isEmpty, "and it cannot be ticked")
    }

    /// CL14: outcomes live until the next scan, which starts from a clean slate.
    private static func scanClearsTheOutcomes() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        try await run(clean, engine, selecting: everything)
        try check(clean.rowOutcome(for: "logs") != nil, "outcomes are there after the run")
        try check(clean.showsResult && CleanHeroCopy.resultFigure(clean.runSummary!)?.suffix == "freed", "right after a run the hero shows the result")
        clean.toggle(candidate: "b1")
        try check(!clean.showsResult, "the first tick brings the selection back")
        await clean.scan()?.value
        try check(clean.report == nil && clean.runSummary == nil && clean.rowOutcome(for: "logs") == nil && clean.cleanedIDs.isEmpty,
                  "a new scan clears the report and every outcome")
        try check(clean.selection == ["l1", "l2", "l3", "b1", "b2", "t1", "u1"], "the same items are preselected again")
    }

    /// CL15, AC5: when the outcome is unknown or the run fails as a whole, nothing is shown as cleaned and a scan is required.
    private static func unknownOutcomeStillRequiresARescan() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        await engine.panicExecute()
        for id in clean.selection.symmetricDifference(["l1", "d1"]) { clean.toggle(candidate: id) }
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        try check(clean.error?.needsRescan == true && clean.phase == .ready && !clean.canReview, "an unknown outcome requires a scan")
        try check(clean.report == nil && clean.runSummary == nil && clean.rowOutcome(for: "logs") == nil && clean.cleanedIDs.isEmpty,
                  "and nothing is shown as cleaned")

        let (failed, failingEngine, cleanupFailed) = await make()
        defer { cleanupFailed() }
        await failed.scan()?.value
        await failingEngine.failExecute(with: .Busy)
        await failed.requestPreview()?.value
        guard let busy = failed.preview, failed.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        await failed.finishConfirmation(true, previewId: busy.previewId)?.value
        try check(failed.error?.needsRescan == true && failed.runSummary == nil && failed.cleanedIDs.isEmpty,
                  "a run that fails as a whole requires a scan and cleans nothing on screen")
    }

    /// A runtime's removal handed to `simctl` is done (it cannot be ticked again) but stays apart from what was deleted.
    private static func aRequestedRemovalIsNotDeleted() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories([T.category("runtimes", candidates: [T.candidate("r1", size: 8_000), T.candidate("r2", size: 2_000)])])
        await clean.scan()?.value
        try await run(clean, engine, selecting: ["r1"], answers: ["r1": .removalRequested])
        let row = clean.rowOutcome(for: "runtimes")
        try check(row?.requested == 1 && row?.deleted == 0 && row?.requestedBytes == 8_000 && row?.remainingBytes == 2_000
                  && row?.isComplete == false && clean.cleanedIDs == ["r1"], "a requested runtime is done, counted apart from deleted")
        clean.toggle(candidate: "r1")
        try check(clean.selection.isEmpty, "a requested runtime cannot be ticked again")
    }
}
