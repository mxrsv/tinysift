import Foundation
import TinyEngine

/// The done screen's figures come from the run's outcomes.
@MainActor enum CleanDoneTests {
    static func run() async throws {
        try await freedEqualsTheOutcomes()
        try await noRunNoScreenAndOtherScreensAreLeftOut()
        try await aNewScanClearsTheDoneScreen()
        try await aSecondCleanCountsOnlyItself()
        try await totalsAreTheReportsAndTheSplitIsProportional()
        try await theUpperBoundMarkComesFromTheReport()
        try await anAllFailedRunNamesItsCause()
        try await aRequestedRunIsAScreenWithNothingFreed()
        try await aRunThatThrewLeavesThePreviousFigures()
        try trashLineOnlyWhenNonZero()
        try freeLineAndBarFollowTheReading()
        try freedBarSplitsByScreenAndAddsUp()
        try await aStreamedRunFeedsTheMeterAndStopKeepsOnlyWhatWasRemoved()
        try await aPartialRunNamesWhatCouldntBeRemoved()
        try await stopBeforeAnythingWasRemovedLeavesNothingToCelebrate()
        print("PASS: 15 clean done checks (round button run: meter from progress, Stop mid-run, couldn't-be-removed cause, Stop with nothing removed; measured freed, no run, new scan, a second Clean counts only itself, report totals with a measured split, upper bound from the report, all-failed run names its cause, requested run, a run that threw, Trash line, free line and bar, freed bar by screen)")
    }

    private typealias T = CleanTests

    private static let failure = FfiRemovalOutcome.failed(reason: .deleteFailed, detail: "Directory not empty", sourceStillPresent: true)

    /// One category per card screen plus `app-orphans`, which no card screen owns. Distinct sizes, so a wrong sum cannot match
    /// by luck; `n2` fails and `a1` is out of every screen.
    private static func categories() -> [FfiCleanCategory] {
        [
            T.category("node-modules", candidates: [T.candidate("n1", size: 1_000), T.candidate("n2", size: 2_000)]),
            T.category("user-caches", candidates: [T.candidate("u1", size: 400), T.candidate("u2", size: 300)]),
            T.category(
                "downloads-old", risk: .review, candidates: [T.candidate("d1", risk: .review, size: 5_000)], comesBack: .trashOnly),
            T.category("app-orphans", candidates: [T.candidate("a1", size: 7_777)]),
        ]
    }

    private static let answers: [String: FfiRemovalOutcome] = [
        "n1": .deleted, "n2": failure, "u1": .deleted, "u2": .pruned(bytesFreed: 90), "d1": .movedToTrash, "a1": .deleted,
    ]

    private static func ran() async throws -> (CleanState, () -> Void) {
        let (clean, _, cleanup) = try await ranWithEngine()
        return (clean, cleanup)
    }

    private static func ranWithEngine() async throws -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(categories())
        await clean.scan()?.value
        try await perform(clean, engine, ids: ["n1", "n2", "u1", "u2", "d1", "a1"])
        return (clean, engine, cleanup)
    }

    /// Ticks exactly `ids`, previews, confirms and answers each item as `answers` says. The report's totals follow the items' sizes the way
    /// core's do (a prune by what it measured); `adjust` changes the report before the engine answers with it.
    private static func perform(_ clean: CleanState, _ engine: FakeCleanEngine, ids: Set<String>,
                                answers: [String: FfiRemovalOutcome] = CleanDoneTests.answers,
                                adjust: (inout FfiRemovalReport) -> Void = { _ in }) async throws {
        for id in clean.selection.symmetricDifference(ids) { clean.toggle(candidate: id) }
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        // As core fills them (FG2, RM1, RM2): measured freed bytes, the extent, and a cause with the leftover for a failure.
        let results = preview.items.map { item in
            let outcome = answers[item.candidateId] ?? .notAttempted
            let freed: UInt64 = switch outcome {
            case .deleted, .trashEmptied: item.sizeBytes
            case .pruned(let bytes): bytes
            default: 0
            }
            let failed: Bool = if case .failed = outcome { true } else { false }
            let extent: FfiRemovalExtent = switch outcome {
            case .deleted, .trashEmptied, .pruned: .removed
            case .movedToTrash: .movedToTrash
            case .removalRequested: .requested
            default: .notRemoved
            }
            return FfiRemovalResult(candidateId: item.candidateId, categoryId: item.categoryId, path: item.path, sizeBytes: item.sizeBytes,
                                    outcome: outcome, extent: extent, bytesFreed: freed, bytesLeft: failed ? item.sizeBytes : 0,
                                    cause: failed ? .other : nil, rawError: failed ? "Directory not empty" : nil)
        }
        var report = T.removal(results.map(\.outcome))
        report.results = results
        report.bytesFreed = results.reduce(0) {
            switch $1.outcome {
            case .deleted, .trashEmptied: $0 + $1.sizeBytes
            case .pruned(let freed): $0 + freed
            default: $0
            }
        }
        report.bytesMovedToTrash = results.filter { CleanOutcome($0.outcome) == .moved }.reduce(0) { $0 + $1.sizeBytes }
        adjust(&report)
        await engine.answerRemoval(with: report)
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
    }

    /// AC14: freed is what the run deleted (the pruned cache by what its tool measured), never the planned amount, and the
    /// Trash is named apart.
    private static func freedEqualsTheOutcomes() async throws {
        let (clean, cleanup) = try await ran()
        defer { cleanup() }
        let planned = clean.preview?.bytesSelected ?? 0
        let all = CleanCatalog.Screen.allCases
        let model = CleanDoneModel.make(clean: clean, screens: all, afterRun: nil)
        // n1 1,000 + u1 400 + u2 pruned 90; n2 failed, d1 went to the Trash, a1 belongs to no screen.
        try check(model?.freedBytes == 1_490, "freed is the outcomes' deleted bytes: \(String(describing: model?.freedBytes))")
        try check(model?.trashBytes == 5_000, "the Trash is counted apart: \(String(describing: model?.trashBytes))")
        try check(planned != 1_490, "the planned amount is not the freed amount")
        try check(model?.freedMark == .exact && model?.reading == nil && model?.freeLine == nil, "no reading, no free line; exact amount")
        let cachesOnly = CleanDoneModel.make(clean: clean, screens: [.cachesLogs], afterRun: nil)
        try check(cachesOnly?.freedBytes == 490 && cachesOnly?.trashLine == nil, "one screen counts its own categories only")
        let filesOnly = CleanDoneModel.make(clean: clean, screens: [.filesTrash], afterRun: nil)
        try check(filesOnly?.freedBytes == 0 && filesOnly?.trashBytes == 5_000, "a run that only moved to the Trash frees nothing")
    }

    private static func noRunNoScreenAndOtherScreensAreLeftOut() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(categories())
        await clean.scan()?.value
        try check(CleanDoneModel.make(clean: clean, screens: CleanCatalog.Screen.allCases, afterRun: nil) == nil, "no run, no done screen")
        let (ranClean, ranCleanup) = try await ran()
        defer { ranCleanup() }
        try check(CleanDoneModel.make(clean: ranClean, screens: [], afterRun: nil) == nil, "a done screen for no screen has nothing to say")
    }

    private static func aNewScanClearsTheDoneScreen() async throws {
        let (clean, cleanup) = try await ran()
        defer { cleanup() }
        try check(CleanDoneModel.make(clean: clean, screens: CleanCatalog.Screen.allCases, afterRun: nil) != nil, "a run gives a done screen")
        await clean.scan()?.value
        try check(CleanDoneModel.make(clean: clean, screens: CleanCatalog.Screen.allCases, afterRun: nil) == nil, "a new scan clears it")
    }

    /// SM5/AC14: the record spans every run since the scan, but the freed screen speaks for the latest run alone.
    private static func aSecondCleanCountsOnlyItself() async throws {
        let (clean, engine, cleanup) = try await ranWithEngine()
        defer { cleanup() }
        let all = CleanCatalog.Screen.allCases
        try check(CleanDoneModel.make(clean: clean, screens: all, afterRun: nil)?.freedBytes == 1_490, "the first run frees 1,490")
        // n2 failed the first time; the second Clean takes it.
        try await perform(clean, engine, ids: ["n2"], answers: ["n2": .deleted])
        let second = CleanDoneModel.make(clean: clean, screens: all, afterRun: nil)
        try check(second?.freedBytes == 2_000, "the second run frees its own 2,000, not 3,490: \(String(describing: second?.freedBytes))")
        try check(second?.trashBytes == 0 && second?.trashLine == nil, "the first run's Trash move is not repeated: \(String(describing: second?.trashBytes))")
        try check(second?.freedByScreen == [CleanDoneModel.ScreenShare(screen: .developer, bytes: 2_000)], "by screen: \(String(describing: second?.freedByScreen))")
        try check(CleanDoneModel.make(clean: clean, screens: [.cachesLogs], afterRun: nil) == nil, "a screen the latest run did not touch has nothing to say")
        try check(clean.runOutcomes?.fates["n1"] == .deleted && clean.runOutcomes?.doneIDs.isSuperset(of: ["n1", "n2", "u1"]) == true,
                  "the record itself still holds every run: the Clean list keeps dimming earlier rows")
    }

    /// A scanned tree: what is deleted here (n1 1,000 and u1 400 and u2 90 pruned) is not what the report says. The report is core's own count,
    /// so the total and the Trash line take it; the items' measured bytes only apportion the bar between the screens.
    private static func totalsAreTheReportsAndTheSplitIsProportional() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(categories())
        await clean.scan()?.value
        try await perform(clean, engine, ids: ["n1", "u1", "u2", "d1"]) { $0.bytesFreed = 1_234; $0.bytesMovedToTrash = 4_321 }
        let model = CleanDoneModel.make(clean: clean, screens: CleanCatalog.Screen.allCases, afterRun: nil)
        try check(model?.freedBytes == 1_234 && model?.trashBytes == 4_321, "the report's totals win over the scan's 1,490 and 5,000: \(String(describing: model))")
        try check(model?.freedByScreen == [.init(screen: .cachesLogs, bytes: 490), .init(screen: .developer, bytes: 1_000)],
                  "the split is the items' measured bytes: \(String(describing: model?.freedByScreen))")
        let gb: Int64 = 1_000_000_000
        let reading = HeadroomReading.build(capacity: 494 * gb, freeNow: 85 * gb, screens: [], ownBytes: [:], round: [:])
        let bar = CleanDoneModel(freedBytes: 1_234 * UInt64(gb) / 1_000, reading: reading, freedByScreen: model?.freedByScreen ?? [])
        try check(bar.freedParts.reduce(0) { $0 + $1.bytes } == bar.freedOnBar && bar.freedParts.count == 2, "the parts add up to the total: \(bar.freedParts)")
    }

    /// AC14: the `up to` mark and the amount it qualifies come from the same report.
    private static func theUpperBoundMarkComesFromTheReport() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(categories())
        await clean.scan()?.value
        try await perform(clean, engine, ids: ["n1"]) { $0.bytesFreedIsUpperBound = true; $0.bytesFreed = 900 }
        let model = CleanDoneModel.make(clean: clean, screens: CleanCatalog.Screen.allCases, afterRun: nil)
        try check(model?.freedMark == .upTo && model?.freedBytes == 900 && model?.freed.lead == "up to" && model?.freed.text == "up to " + CleanCopy.bytes(900), "an upper-bound report shows at most: \(String(describing: model))")
        try await perform(clean, engine, ids: ["u1"])
        let next = CleanDoneModel.make(clean: clean, screens: CleanCatalog.Screen.allCases, afterRun: nil)
        try check(next?.freedMark == .exact && next?.freedBytes == 400, "the next report is exact again: \(String(describing: next))")
    }

    /// RM2: a run that removed nothing still says why, so its done screen is the cause, never an empty "0 freed" with no reason.
    private static func anAllFailedRunNamesItsCause() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(categories())
        await clean.scan()?.value
        try await perform(clean, engine, ids: ["n2", "u1"], answers: ["n2": failure, "u1": failure])
        let model = CleanDoneModel.make(clean: clean, screens: CleanCatalog.Screen.allCases, afterRun: nil)
        try check(model?.freedBytes == 0 && model?.failures.map(\.kind) == [.other] && model?.couldntBytes == 2_400,
                  "an all-failed run names its cause and size: \(String(describing: model))")
    }

    /// A tool accepted the removal: macOS frees it later, so the run did something but freed and moved nothing.
    private static func aRequestedRunIsAScreenWithNothingFreed() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(categories())
        await clean.scan()?.value
        try await perform(clean, engine, ids: ["n1"], answers: ["n1": .removalRequested])
        let model = CleanDoneModel.make(clean: clean, screens: CleanCatalog.Screen.allCases, afterRun: nil)
        try check(model != nil && model?.freedBytes == 0 && model?.trashBytes == 0 && model?.trashLine == nil && model?.freedByScreen.isEmpty == true,
                  "a requested removal is a done screen with nothing freed: \(String(describing: model))")
    }

    /// The first failure SM5 must not hide: a run that threw (core Busy while Storage Explorer holds the gate) leaves the record of the
    /// run before, so `make` alone would show that run's figures again. `ranSince` is what tells the screen to stay on the results.
    private static func aRunThatThrewLeavesThePreviousFigures() async throws {
        let (clean, engine, cleanup) = try await ranWithEngine()
        defer { cleanup() }
        let all = CleanCatalog.Screen.allCases
        let before = clean.runOutcomes
        try check(CleanDoneModel.make(clean: clean, screens: all, afterRun: nil)?.freedBytes == 1_490, "the first run is on record")
        await engine.failExecute(with: .Busy)
        try await perform(clean, engine, ids: ["n2"], answers: ["n2": .deleted])
        try check(clean.error != nil && clean.phase == .ready, "the failed run left an error to show: \(String(describing: clean.error))")
        try check(!CleanDoneModel.ranSince(before, clean: clean), "no new report: no done screen for this run")
        try check(CleanDoneModel.make(clean: clean, screens: all, afterRun: nil)?.freedBytes == 1_490, "make alone would show the previous run again")
        let (fresh, freshEngine, _, freshCleanup) = T.make()
        defer { freshCleanup() }
        await freshEngine.useCategories(categories())
        await fresh.scan()?.value
        try check(!CleanDoneModel.ranSince(nil, clean: fresh), "no run yet")
        try await perform(fresh, freshEngine, ids: ["n1"])
        try check(CleanDoneModel.ranSince(nil, clean: fresh), "a run that returned a report counts, with nothing on record before it")
    }

    private static func trashLineOnlyWhenNonZero() throws {
        try check(CleanDoneModel(freedBytes: 9_000_000_000).trashLine == nil, "nothing in the Trash, no line")
        let line = CleanDoneModel(freedBytes: 9_000_000_000, trashBytes: 1_200_000_000).trashLine
        try check(line == "\(CleanCopy.bytes(1_200_000_000)) moved to the Trash", "one short line: \(String(describing: line))")
        try check(CleanDoneModel(freedBytes: 1, upperBound: true).freedMark == .upTo, "core's upper bound shows as at most")
    }

    private static func freeLineAndBarFollowTheReading() throws {
        let gb: Int64 = 1_000_000_000
        let reading = HeadroomReading.build(
            capacity: 494 * gb, freeNow: 85 * gb, screens: [.developer], ownBytes: [.developer: UInt64(10 * gb)], round: [:])
        let model = CleanDoneModel(freedBytes: UInt64(37 * gb), reading: reading)
        try check(model.freeLine == "\(CleanCopy.bytes(UInt64(85 * gb))) free on this Mac", "free line from the after-run reading")
        try check(model.freedOnBar == 37 * gb, "the freed part is marked as freed")
        try check(CleanDoneModel(freedBytes: UInt64(200 * gb), reading: reading).freedOnBar == 85 * gb, "never wider than the free space")
        try check(CleanDoneModel(freedBytes: 5).freedOnBar == 0 && CleanDoneModel(freedBytes: 5).freeLine == nil, "no reading, no bar")
    }

    /// VX1: the freed part of the bar is data, so it is split by screen; the parts add up to the width the bar draws.
    private static func freedBarSplitsByScreenAndAddsUp() throws {
        let gb: Int64 = 1_000_000_000
        let reading = HeadroomReading.build(capacity: 494 * gb, freeNow: 85 * gb, screens: [], ownBytes: [:], round: [:])
        let shares = [
            CleanDoneModel.ScreenShare(screen: .cachesLogs, bytes: UInt64(3 * gb)), CleanDoneModel.ScreenShare(screen: .developer, bytes: UInt64(7 * gb)),
            CleanDoneModel.ScreenShare(screen: .filesTrash, bytes: 0),
        ]
        let model = CleanDoneModel(freedBytes: UInt64(10 * gb), reading: reading, freedByScreen: shares)
        try check(model.freedByScreen.map(\.screen) == [.cachesLogs, .developer], "an empty screen is left out")
        try check(model.freedParts.map(\.screen) == [.cachesLogs, .developer] && model.freedParts.map(\.bytes) == [3 * gb, 7 * gb], "proportions: \(model.freedParts)")
        // Narrower than the free space: the parts shrink together and still add up.
        let narrow = CleanDoneModel(freedBytes: UInt64(200 * gb), reading: reading, freedByScreen: shares)
        try check(narrow.freedParts.reduce(0) { $0 + $1.bytes } == 85 * gb, "never wider than the free space: \(narrow.freedParts)")
        try check(CleanDoneModel(freedBytes: 5, reading: reading).freedParts.map(\.bytes) == [5] && CleanDoneModel(freedBytes: 5, reading: reading).freedParts[0].screen == nil,
                  "no breakdown: one neutral part")
        try check(CleanDoneModel(freedBytes: 5).freedParts.isEmpty && CleanDoneModel(freedBytes: 0, reading: reading).freedParts.isEmpty, "no reading or nothing freed: no part")
    }

    // MARK: Round button run (RD3, RD4, RD7, RD8, AC16, AC17)

    /// Starts a run that goes item by item. Items are d1 (5,000, to the Trash), n1 (1,000), n2 (2,000), u1 (400), u2 (300), in that order,
    /// which is the preview's path order; the total is 8,700.
    private static func startStreamed(failing: Set<String> = [], pausingAfter: Int? = nil)
        async throws -> (CleanState, FakeCleanEngine, Task<Void, Never>, () -> Void)
    {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(categories())
        await clean.scan()?.value
        await engine.streamRemoval(failing: failing, pausingAfter: pausingAfter)
        for id in clean.selection.symmetricDifference(["n1", "n2", "u1", "u2", "d1"]) { clean.toggle(candidate: id) }
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil, let run = clean.finishConfirmation(true, previewId: preview.previewId) else {
            throw CheckFailure(message: "preview and confirmation")
        }
        return (clean, engine, run, cleanup)
    }

    /// Progress reaches the main actor on a task of its own, so a check waits for the figure it expects.
    private static func until(_ condition: () async -> Bool) async throws {
        for _ in 0..<400 {
            if await condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        throw CheckFailure(message: "the run never reached the state the check waits for")
    }

    private static func aStreamedRunFeedsTheMeterAndStopKeepsOnlyWhatWasRemoved() async throws {
        let (clean, engine, run, cleanup) = try await startStreamed(pausingAfter: 3)
        defer { cleanup() }
        // Three events named d1, n1 and n2: the first two are processed (6,000 of 8,700), n2 is in progress.
        try await until { await engine.streamPaused && clean.runMeter?.processedBytes == 6_000 }
        let later = Date().addingTimeInterval(100)
        try check(clean.phase == .executing && clean.runMeter?.settlement == nil, "the run is on the button")
        try check(abs((clean.runMeter?.level(at: later) ?? -1) - 6_000.0 / 8_700.0) < 1e-9, "the level is processed over total, from the engine's events")
        // The person presses Stop: the engine goes on, sees the token and leaves the rest.
        clean.cancel()
        await engine.resumeStream()
        await run.value
        let meter = clean.runMeter
        try check(meter?.settlement?.removed == ["d1", "n1"], "the report says d1 and n1 were removed: \(String(describing: meter?.settlement))")
        try check(meter?.isPartial == true && abs((meter?.level(at: later) ?? -1) - 6_000.0 / 8_700.0) < 1e-9, "the level stops at what was removed")
        try check(meter?.couldntRemoveBytes == 0, "what Stop left is not couldn't-be-removed")
        let done = CleanDoneModel.make(clean: clean, screens: CleanCatalog.Screen.allCases, afterRun: nil)
        // AC17: the freed screen lists only what was removed; the live count was 6,000 and freed is n1's 1,000 alone (d1 went to the Trash).
        try check(done?.freedBytes == 1_000 && done?.trashBytes == 5_000, "the done view is the outcomes, not the live count: \(String(describing: done))")
        try check(done?.failures.isEmpty == true && done?.couldntBytes == 0, "a Stop leaves no cause to name (RD8)")
    }

    private static func aPartialRunNamesWhatCouldntBeRemoved() async throws {
        let (clean, _, run, cleanup) = try await startStreamed(failing: ["n2"])
        defer { cleanup() }
        await run.value
        let later = Date().addingTimeInterval(100)
        guard let meter = clean.runMeter else { throw CheckFailure(message: "no meter after a run") }
        try check(meter.isPartial && meter.couldntRemoveBytes == 2_000, "n2 failed: 2,000 bytes could not be removed")
        try check(abs(meter.level(at: later) - 6_700.0 / 8_700.0) < 1e-9, "the level stops at 6,700 of 8,700")
        // Developer holds n1 (removed) and n2 (failed): two thirds of its arc stay, dimmed after the report (RD8).
        try check(abs(meter.remainingShare(of: .developer, at: later) - 2.0 / 3.0) < 1e-9, "Developer keeps n2's share of its arc")
        try check(meter.remainingShare(of: .filesTrash, at: later) == 0 && meter.remainingShare(of: .cachesLogs, at: later) == 0, "fully removed screens lose their arcs")
        let done = CleanDoneModel.make(clean: clean, screens: CleanCatalog.Screen.allCases, afterRun: nil)
        try check(done?.couldntBytes == 2_000 && done?.failures.map(\.kind) == [.inUse] && done?.failures.first?.action == .scanAgain,
                  "the done view names it by cause, with one action: \(String(describing: done?.failures))")
        // Without a run of the failing kind the line is absent, and the all-removed model carries none.
        try check(CleanDoneModel(freedBytes: 1).failures.isEmpty, "no failure, no line")
    }

    private static func stopBeforeAnythingWasRemovedLeavesNothingToCelebrate() async throws {
        let (clean, engine, run, cleanup) = try await startStreamed(pausingAfter: 1)
        defer { cleanup() }
        try await until { await engine.streamPaused }
        clean.cancel()
        await engine.resumeStream()
        await run.value
        try check(clean.runMeter?.fraction == 0 && clean.runMeter?.couldntRemoveBytes == 0, "nothing removed, nothing failed")
        try check(CleanDoneModel.make(clean: clean, screens: CleanCatalog.Screen.allCases, afterRun: nil) == nil, "no freed screen for a run that removed nothing")
    }
}
