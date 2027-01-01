import Foundation
import TinyEngine

/// The board's Smart Clean Result sheet (spec 2026-12-13-widget-board, track A; AC9): a Clean confirmed in the Review sheet closes it and the
/// Result sheet opens by itself when the run's report arrives (D70); a run that threw opens the Review sheet, which says why; another sheet
/// opened meanwhile stays; the figures are the report's, freed first and green only when above zero, else the larger of the Trash and stayed
/// (D72, D76), in the code's words (D83); Stayed has one row per cause with its action (D73); the GitHub invite asks only after a run that
/// freed something and left nothing; the Review sheet's head stands while the report does and goes with the next scan (D84).
/// Every engine is `FakeCleanEngine`: nothing is cleaned.
@MainActor enum BoardResultTests {
    static func run() async throws {
        try await aConfirmedRunOpensTheResultByItself()
        try await aRunThatThrewOpensTheReviewSheet()
        try await anotherOpenSheetStays()
        try await aWaitingResultIsForgottenElsewhere()
        try await aRunThatThrewUnderTheDiskSheetOpensReviewAfter()
        try await aRefusedCleanSaysWhy()
        try await aReviewSheetOpenedMidRunTurnsIntoTheResult()
        try await theNextScanDropsTheResult()
        try await theLeadFigureFollowsWhatTheRunDid()
        try await stayedHasOneRowPerCauseAndTheInviteWaits()
        try await sheetsOpenedFromSheetsGoBackOneStep()
        try await aStayedRowListsItsPathsLargestFirst()
        try await anOpenToolSheetKeepsItsTrailWhenItRescopes()
        try await leavingTheReviewSheetDropsTheCleanOnItsWay()
        try await aDroppedCleanNeverAsksForALaterPress()
        try await leavingTheResultSheetDropsItsEmptyTrash()
        try await stopOnTheTileSaysSoUntilTheRunEnds()
        try await theTileSaysWhatACleanFreed()
        try await theReviewSheetLeadsOnAfterAClean()
        try await aStoppedOrTrashOnlyCleanLeadsWithItsOwnWords()
        print("PASS: 20 board Result sheet checks (after a clean the Review sheet leads with what it freed and one button, Select for what comes back by itself or Done; the tile says what a Clean deleted for good until the next scan, and apart what only moved to the Trash; leaving the Review sheet by Close, a link, Back or an alert drops a Clean whose preview still loads and puts the ticks back, a dropped press never asks for a later one, "
              + "the Result sheet's Empty Trash goes the same way, the tile says Stopping… from the press until the run ends and the next run starts with its Stop; Scan Folder… in a sheet opened from the disk sheet keeps its crumb; a sheet opened from a sheet takes its place with a crumb and Back, never a loop, Show Disk "
              + "measures nothing and the disk sheet knows the clean; a Stayed row's paths largest first, adding up to its figure; a confirmed run opens it by itself while the tile shows the run with its Stop, a run that "
              + "threw opens the Review sheet, the Startup disk sheet stays and the result follows it, a popover or Find Large Files forgets it, a run that threw under the disk sheet opens the Review sheet after it, a refused Clean says why, a Review sheet opened mid-run turns into the result, the next scan drops it, the lead figure and its colour, one Stayed row per cause and the GitHub invite's rule)")
    }

    private typealias T = CleanTests

    // MARK: Fixtures

    /// App caches (uc-1 100, uc-2 200) and Logs (lg-1 300).
    private static let universe: [FfiCleanCategory] = [
        T.category("user-caches", candidates: [T.candidate("uc-1", size: 100, path: "/c/uc-1"), T.candidate("uc-2", size: 200, path: "/c/uc-2")]),
        T.category("user-logs", candidates: [T.candidate("lg-1", size: 300, path: "/l/lg-1")]),
    ]

    private struct Outcome {
        let id: String
        let category: String
        let size: UInt64
        let outcome: FfiRemovalOutcome
        var extent: FfiRemovalExtent?
        var freed: UInt64 = 0
        var left: UInt64 = 0
        var cause: FfiFailureCause?
    }

    /// uc-1 deleted (100 freed), uc-2 moved to the Trash (200), lg-1 refused for want of Full Disk Access (300 stayed).
    private static let mixed = [
        Outcome(id: "uc-1", category: "user-caches", size: 100, outcome: .deleted, extent: .removed, freed: 100),
        Outcome(id: "uc-2", category: "user-caches", size: 200, outcome: .movedToTrash, extent: .movedToTrash),
        Outcome(id: "lg-1", category: "user-logs", size: 300,
                outcome: .failed(reason: .deleteFailed, detail: "Operation not permitted", sourceStillPresent: true), extent: .notRemoved,
                left: 300, cause: .noPermission),
    ]

    private static func report(_ outcomes: [Outcome], stopped: FfiStopReason? = nil) -> FfiRemovalReport {
        let results = outcomes.map {
            FfiRemovalResult(candidateId: $0.id, categoryId: $0.category, path: "/x/\($0.id)", sizeBytes: $0.size, outcome: $0.outcome,
                             extent: $0.extent, bytesFreed: $0.freed, bytesLeft: $0.left, cause: $0.cause)
        }
        let moved = outcomes.filter { $0.outcome == .movedToTrash }
        return FfiRemovalReport(results: results, bytesSelected: outcomes.reduce(0) { $0 + $1.size },
                                bytesFreed: outcomes.reduce(0) { $0 + $1.freed }, bytesFreedIsUpperBound: false,
                                bytesMovedToTrash: moved.reduce(0) { $0 + $1.size }, deletedCount: UInt64(outcomes.filter { $0.outcome == .deleted }.count),
                                movedCount: UInt64(moved.count), failedCount: UInt64(outcomes.filter { $0.cause != nil }.count), skippedCount: 0,
                                notAttemptedCount: 0, stopped: stopped, bytesRequested: 0, authenticationCancelled: false)
    }

    private static func make() async -> (AppState, FakeCleanEngine, () -> Void) {
        let name = "tinysift-board-result-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        let permissions = PermissionsState(
            defaults: defaults,
            probes: PermissionProbes(
                fullDiskAccess: { .observed("allowed") },
                finderAutomation: { .observed("allowed") }),
            open: { _ in true })
        permissions.beginLaunch()
        let engine = FakeCleanEngine()
        let state = AppState(cleanEngine: engine, storageEngine: FakeStorageEngine(), markerDirectory: directory, permissions: permissions, cleanDefaults: defaults)
        state.clean.runRecorder.readFreeSpace = { nil }
        state.clean.runRecorder.settleDelay = .zero
        await engine.useCategories(universe)
        await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (state, engine, {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        })
    }

    /// Ticks App caches and Logs, then presses the Review sheet's Clean with the dialog answered Yes, as the board's host wires it.
    private static func pressClean(_ state: AppState) {
        state.clean.setTicks(in: Set(state.clean.categories.map(\.id)), to: [])
        state.clean.toggle(card: "user-caches")
        state.clean.toggle(card: "logs")
        state.openReviewSheet()
        state.boardRequestClean(present: { _, _, _, decide in decide(true) })
    }

    private static func until(_ condition: () async -> Bool) async throws {
        for _ in 0..<400 {
            if await condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        throw CheckFailure(message: "the flow never reached the state the check waits for")
    }

    // MARK: Checks

    /// D302: with nothing ticked after a clean, the Review sheet's one button ticks what apps and tools make again, never what the run just
    /// failed on, an AI model or a file of yours; its figure is Clean's after the press. With nothing of that kind left it is Done.
    private static func theReviewSheetLeadsOnAfterAClean() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        let clean = state.clean
        await engine.useCategories(universe + [
            T.category("yarn", candidates: [T.candidate("ya-1", size: 400, path: "/y/ya-1")]),
            T.category("playwright", candidates: [T.candidate("pw-1", size: 500, path: "/p/pw-1")]),
            T.category("huggingface", candidates: [T.candidate("om-1", size: 600, path: "/m/om-1")]),
            T.category("downloads-old", candidates: [T.candidate("dl-1", size: 700, path: "/d/dl-1")], comesBack: .trashOnly),
            T.category("android-sdk", candidates: [T.candidate("as-1", size: 800, path: "/a/as-1")]),
            T.category("homebrew", desktop: .removeWithTool, candidates: [T.candidate("hb-1", size: 900, path: "/h/hb-1")]),
        ])
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        func review() -> BoardReview { BoardReview.make(clean: clean, busy: false, now: Date(), xcode: .absent) }
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: [])
        try check(review().nextStep == nil && !review().canClean, "before any clean an empty selection is the person's own: Clean stays, off")
        await engine.answerRemoval(with: report(mixed))
        pressClean(state)
        try await until { state.boardSheet == .result }
        let step = try require(review().nextStep, "after the clean the sheet leads on")
        try check(step.ids == ["ya-1", "hb-1"],
                  "Select takes what comes back by itself, not what just failed, needs an install, a scan never ticks, a model or a file: \(step.ids)")
        try check(step.words == SmartCleanNextStep.someWords, "it says it is not everything: \(step.words)")
        let head = try require(BoardReviewCleaned(state.boardResult(now: Date())), "the head says what the clean did")
        try check(head.caption == "cleaned just now" && head.word == "freed" && head.isCleanable && head.rest?.hasSuffix(" stayed") == true,
                  "freed leads in green, the rest beside it: \(head)")
        clean.setTrashesRebuilt(true)
        try check(review().nextStep?.ids == ["ya-1"], "nor what has no Trash route while Settings moves rebuilt items there")
        clean.setTrashesRebuilt(false)
        let left = try require(review().leftToClean, "the head says what is left")
        step.select(in: clean)
        try check(clean.selection == ["ya-1", "hb-1"] && clean.phase == .ready && state.boardCleanRun == nil, "Select ticks and starts nothing: \(clean.selection)")
        try check(review().nextStep == nil && review().canClean && review().cleanTitle == step.title.replacingOccurrences(of: "Select", with: "Clean") + "…",
                  "then Clean is the button, with the same figure: \(step.title), \(review().cleanTitle)")
        try check(BoardReviewCleaned(state.boardResult(now: Date())) == head && review().leftToClean == left, "a tick leaves the head as it was")
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: [])
        try check(review().nextStep == step, "clearing the ticks brings Select back")
        // What the next run fails on is not offered, and what the run before failed on is again.
        await engine.answerRemoval(with: report([
            Outcome(id: "ya-1", category: "yarn", size: 400, outcome: .failed(reason: .deleteFailed, detail: "Busy", sourceStillPresent: true),
                    extent: .notRemoved, left: 400, cause: .noPermission),
            Outcome(id: "hb-1", category: "homebrew", size: 900, outcome: .deleted, extent: .removed, freed: 900),
        ]))
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: ["ya-1", "hb-1"])
        state.openReviewSheet()
        state.boardRequestClean(present: { _, _, _, decide in decide(true) })
        try await until { state.boardSheet == .result }
        try check(review().nextStep?.ids == ["lg-1"], "only the last run's failures are held back: \(String(describing: review().nextStep))")
        await engine.answerRemoval(with: report([
            Outcome(id: "lg-1", category: "user-logs", size: 300, outcome: .deleted, extent: .removed, freed: 300),
            Outcome(id: "ya-1", category: "yarn", size: 400, outcome: .failed(reason: .deleteFailed, detail: "Busy", sourceStillPresent: true),
                    extent: .notRemoved, left: 400, cause: .noPermission),
        ]))
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: ["lg-1", "ya-1"])
        state.openReviewSheet()
        state.boardRequestClean(present: { _, _, _, decide in decide(true) })
        try await until { state.boardSheet == .result }
        let last = try require(review().nextStep, "the sheet still has a button")
        try check(!last.selects && last.title == "Done" && last.words == SmartCleanNextStep.stayed, "only what just failed would come back: \(last)")
        last.select(in: clean)
        try check(clean.selection.isEmpty, "Done ticks nothing")
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(review().nextStep == nil && BoardReviewCleaned(state.boardResult(now: Date())) == nil, "the next scan puts its own head and ticks back")
    }

    /// D302: what a run that stopped never reached is offered again, and when all of what is left comes back the words say so; a run that
    /// freed nothing leads with the Trash, not in green.
    private static func aStoppedOrTrashOnlyCleanLeadsWithItsOwnWords() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        await engine.answerRemoval(with: report([
            Outcome(id: "uc-1", category: "user-caches", size: 100, outcome: .movedToTrash, extent: .movedToTrash),
            Outcome(id: "uc-2", category: "user-caches", size: 200, outcome: .movedToTrash, extent: .movedToTrash),
            Outcome(id: "lg-1", category: "user-logs", size: 300, outcome: .notAttempted),
        ], stopped: .automationDenied))
        pressClean(state)
        try await until { state.boardSheet == .result }
        let step = try require(BoardReview.make(clean: state.clean, busy: false, now: Date(), xcode: .absent).nextStep, "the sheet leads on")
        let hold = BoardHold(job: RunningJob(title: "Apps are updating", reason: RunningJob.sizesMove), holdsScan: true)
        var plain = BoardReview.make(clean: state.clean, busy: false, now: Date(), xcode: .absent)
        try check(plain.footerHold(hold) == nil, "Select waits for no job elsewhere, so the footer keeps its words")
        plain.nextStep = nil
        try check(plain.footerHold(hold) != nil, "and with no step the footer says what Scan Again waits for")
        try check(step.ids == ["lg-1"] && step.words == SmartCleanNextStep.allWords, "what the run never reached is offered, and is all: \(step)")
        let head = try require(BoardReviewCleaned(state.boardResult(now: Date())), "the head stands")
        try check(!head.isCleanable && head.word == "moved to the Trash" && head.caption == "Cleanup stopped · just now", "in its own words: \(head)")
        await engine.answerRemoval(with: report([Outcome(id: "lg-1", category: "user-logs", size: 300, outcome: .deleted, extent: .removed, freed: 300)]))
        step.select(in: state.clean)
        state.openReviewSheet()
        state.boardRequestClean(present: { _, _, _, decide in decide(true) })
        try await until { state.boardSheet == .result }
        let empty = BoardReview.make(clean: state.clean, busy: false, now: Date(), xcode: .absent)
        try check(empty.body == .nothing && empty.nextStep?.title == "Done" && empty.nextStep?.words == SmartCleanNextStep.nothingLeft,
                  "a clean that left no group still has its button: \(String(describing: empty.nextStep))")
    }

    /// D70: the confirmed run closes the Review sheet (the tile shows it), and its Result sheet opens with no click when the report arrives.
    private static func aConfirmedRunOpensTheResultByItself() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        await engine.answerRemoval(with: report(mixed))
        await engine.holdRemoval()
        pressClean(state)
        try await until { await engine.removalHeld }
        try check(state.boardSheet == nil, "the Review sheet closed while the run goes: \(String(describing: state.boardSheet))")
        // D78: the tile shows the run, with its white bar and its Stop.
        let tile = state.boardClean(now: Date()).smart
        try check(tile.target == .smartCleanStop && tile.progress != nil && tile.caption?.hasPrefix("Cleaning") == true,
                  "the Smart Clean tile shows the run and stops it: \(String(describing: tile.caption))")
        SmartCleanScanListSwitch.override = false
        defer { SmartCleanScanListSwitch.override = nil }
        try check(state.boardClean(now: Date()).smart.clicksOnButton, "a click beside its Stop leaves the clean running (D265)")
        // D315: with its groups listed, that click opens the sheet, and the result takes the sheet's place.
        SmartCleanScanListSwitch.override = true
        try check(state.boardClean(now: Date()).smart.faceTarget == .smartClean, "beside Stop the tile opens the sheet")
        state.openReviewSheet()
        let list = state.boardCleanList(now: Date())
        try check(Set(list?.rows.map(\.id) ?? []) == ["user-caches", "logs"] && list?.stopHeld == false, "it lists the two ticked groups: \(String(describing: list))")
        await engine.releaseRemoval()
        try await until { state.boardSheet == .result }
        try check(state.boardClean(now: Date()).smart.target != .smartCleanStop, "the tile leaves the run once it ended")
        try check(!state.boardClean(now: Date()).smart.clicksOnButton, "and the whole tile takes a click again")
        let result = try require(state.boardResult(now: Date()), "the Result sheet has the run's result")
        try check(result.figures.map(\.kind) == [.freed, .moved, .stayed] && result.leadIsCleanable,
                  "freed leads in green, then the Trash and stayed: \(result.figures)")
        try check(result.figures.map(\.word) == ["freed", "moved to the Trash", "stayed"], "the code's words (D83): \(result.figures.map(\.word))")
        try check(result.trashStep != nil && result.title == BoardResult.completeTitle, "Empty Trash for what moved, `Cleanup complete`")
    }

    /// A run that threw has no report of its own: the Review sheet opens and says why, as Smart Clean's page did; no Result sheet.
    /// Its results need a new scan, so its tile does not stand out either (D271).
    private static func aRunThatThrewOpensTheReviewSheet() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        state.clean.setTicks(in: Set(state.clean.categories.map(\.id)), to: ["uc-1"])
        try check(state.boardClean(now: Date()).smart.emphasis == .ready, "with a tick the tile is blue")
        await engine.failExecute(with: .Io(detail: "disk went away"))
        await engine.holdRemoval()
        pressClean(state)
        try await until { await engine.removalHeld }
        try check(state.boardSheet == nil, "the Review sheet closed while the run goes")
        await engine.releaseRemoval()
        try await until { state.boardSheet != nil }
        try check(state.boardSheet == .review(.top), "the Review sheet opens: \(String(describing: state.boardSheet))")
        try check(state.clean.error != nil && state.boardResult(now: Date()) == nil, "it says why, and there is no result to show")
        try check(state.boardClean(now: Date()).smart.emphasis == .none, "the tile is not blue: its Review asks for a new scan first")
    }

    /// A sheet the person opened while the run went stays; the result waits behind the Review sheet's head (D84).
    private static func anotherOpenSheetStays() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        await engine.answerRemoval(with: report(mixed))
        await engine.holdRemoval()
        pressClean(state)
        try await until { await engine.removalHeld }
        try check(!state.boardRescans, "⌘R waits while the run goes")
        state.openDiskSheet()
        await engine.releaseRemoval()
        try await until { state.clean.phase != .executing && state.boardCleanRun == nil }
        try check(state.boardSheet == .disk, "the Startup disk sheet stays: \(String(describing: state.boardSheet))")
        let line = try require(BoardReviewCleaned(state.boardResult(now: Date())), "the Review sheet can open the result")
        try check(line.word == "freed" && line.rest?.contains(" moved to the Trash · ") == true
                  && line.rest?.hasSuffix(" stayed") == true, "the head names the run's three figures: \(line)")
        state.closeDiskSheet()
        try check(state.boardSheet == .result, "closing the disk sheet opens the result the run left (D70): \(String(describing: state.boardSheet))")
        state.boardSheet = nil
        state.openDiskSheet()
        state.closeDiskSheet()
        try check(state.boardSheet == nil, "only once: the next close of the disk sheet just closes it")
    }

    /// A run that ended under the disk sheet, then the person went elsewhere (a CPU popover from the menu bar, Find Large Files): the
    /// result does not pop up late on a later close of the disk sheet; the Review sheet's head still opens it (D84).
    private static func aWaitingResultIsForgottenElsewhere() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        await engine.answerRemoval(with: report(mixed))
        await engine.holdRemoval()
        pressClean(state)
        try await until { await engine.removalHeld }
        state.openDiskSheet()
        await engine.releaseRemoval()
        try await until { state.boardCleanRun == nil }
        state.screen = .cpu
        try check(state.boardPopoverAsked == .cpu && state.boardSheet == nil, "an app row opens CPU's popover and closes the sheet")
        state.boardPopoverAsked = nil
        state.openDiskSheet()
        state.closeDiskSheet()
        try check(state.boardSheet == nil, "the result does not open late: \(String(describing: state.boardSheet))")
        try check(BoardReviewCleaned(state.boardResult(now: Date())) != nil, "the Review sheet's head still opens it")
    }

    /// D70 for a run that threw under the disk sheet: the Review sheet that says why opens when the disk sheet closes.
    private static func aRunThatThrewUnderTheDiskSheetOpensReviewAfter() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        await engine.failExecute(with: .Io(detail: "disk went away"))
        await engine.holdRemoval()
        pressClean(state)
        try await until { await engine.removalHeld }
        state.openDiskSheet()
        await engine.releaseRemoval()
        try await until { state.boardCleanRun == nil }
        try check(state.boardSheet == .disk, "the disk sheet stays")
        state.closeDiskSheet()
        try check(state.boardSheet == .review(.top) && state.clean.error != nil,
                  "closing it opens the Review sheet with the reason: \(String(describing: state.boardSheet))")
    }

    /// A confirmed Clean the rules stop (they are being read when the dialog is answered) runs nothing and says why in a toast, before
    /// the ticks go back and clear Clean's error (widget-board Status 2026-12-16: it left the sheet with no word).
    private static func aRefusedCleanSaysWhy() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        state.clean.setTicks(in: Set(state.clean.categories.map(\.id)), to: [])
        state.clean.toggle(card: "user-caches")
        state.openReviewSheet()
        BoardReviewClean.request(clean: state.clean, busy: false, started: { state.boardCleanStarted($0) },
                                 present: { clean, _, _, decide in
                                     _ = clean.protection.begin(.loading)
                                     decide(true)
                                 })
        try await until { state.actions.notice != nil }
        try check(state.actions.notice?.tone == .warning && state.actions.notice?.text == CleanCopy.protectionWorking,
                  "the toast says why: \(String(describing: state.actions.notice))")
        let executed = await engine.executed
        try check(executed.isEmpty && state.boardSheet == .review(.top), "nothing ran, and the Review sheet stays")
    }

    /// The Review sheet opened while the run went (its ticks locked) is where the person waits: the result takes its place (D70).
    private static func aReviewSheetOpenedMidRunTurnsIntoTheResult() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        await engine.answerRemoval(with: report(mixed))
        await engine.holdRemoval()
        pressClean(state)
        try await until { await engine.removalHeld }
        state.openReviewSheet()
        await engine.releaseRemoval()
        try await until { state.boardSheet == .result }
    }

    /// D84: the result stands until the next scan drops the run's report, as Done did; the open sheet then closes.
    private static func theNextScanDropsTheResult() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        await engine.answerRemoval(with: report(mixed))
        pressClean(state)
        try await until { state.boardSheet == .result }
        await state.boardScanSmartClean()?.value
        try check(state.boardResult(now: Date()) == nil, "the next scan drops the result")
    }

    /// D272: after a Clean the tile leads with what it deleted for good and says what is left, or what it moved to the Trash (D276),
    /// until the next scan.
    private static func theTileSaysWhatACleanFreed() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        await engine.answerRemoval(with: report(mixed))
        await engine.holdRemoval()
        pressClean(state)
        try await until { await engine.removalHeld }
        try check(state.boardClean(now: Date()).smart.emphasis == .none, "while it runs the tile is the run's")
        await engine.releaseRemoval()
        try await until { state.boardSheet == .result }
        let after = state.boardClean(now: Date())
        try check(after.smart.figure == "\(CleanFigure.amount(100, mark: .exact)) \(BoardResult.freedWord)" && after.smart.emphasis == .done,
                  "what was deleted for good, not what went to the Trash: \(String(describing: after.smart.figure))")
        try check(after.smart.caption == "\(CleanFigure.amount(200, mark: .exact)) \(BoardClean.inTheTrash)",
                  "and what still takes space: \(String(describing: after.smart.caption))")
        await state.boardScanSmartClean()?.value
        try check(BoardFreed.of(state.clean) == nil && state.boardClean(now: Date()).smart.emphasis != .done, "the next scan drops it")
        await engine.answerRemoval(with: report([mixed[1]]))
        pressClean(state)
        try await until { state.boardSheet == .result }
        try check(state.boardResult(now: Date()) != nil && BoardFreed.of(state.clean)?.bytes == 0 && state.boardClean(now: Date()).smart.caption == BoardClean.toTheTrash,
                  "a Clean that only moved things to the Trash freed nothing yet")
    }

    /// D72, D76: freed leads in green when above zero; with nothing freed the larger of the Trash and stayed leads, in white; with nothing
    /// at all, freed alone reads its zero, never green.
    private static func theLeadFigureFollowsWhatTheRunDid() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        let table = SmartCleanRefreshResults.make(clean: state.clean)
        func result(freed: UInt64, trash: UInt64, stayed: UInt64) -> BoardResult {
            let failures = stayed > 0 ? [CleanFailureGroup(kind: .noPermission, count: 1, bytes: stayed, paths: ["/l/lg-1"])] : []
            let summary = CleanDoneModel(freedBytes: freed, trashBytes: trash, failures: failures)
            let done = SmartCleanRefreshDone(stopped: false, freedBytes: freed, freedMark: .exact, summary: summary, table: table)
            let space = LookSmartCleanFreeSpace(before: 40_000_000_000, now: 41_000_000_000, capacity: 500_000_000_000)
            return BoardResult.make(done: done, freeSpace: space, left: nil, finishedAt: nil, now: Date())
        }
        let freed = result(freed: 1_000_000_000, trash: 5_000_000_000, stayed: 8_000_000_000)
        try check(freed.figures.map(\.kind) == [.freed, .moved, .stayed] && freed.leadIsCleanable, "freed leads, then D72's order")
        let none = result(freed: 0, trash: 5_000_000_000, stayed: 8_000_000_000)
        try check(none.figures.map(\.kind) == [.stayed, .moved] && !none.leadIsCleanable, "the larger leads, white: \(none.figures)")
        let trash = result(freed: 0, trash: 5_000_000_000, stayed: 0)
        try check(trash.figures.map(\.kind) == [.moved] && trash.trashStep != nil, "only what moved: \(trash.figures)")
        let nothing = result(freed: 0, trash: 0, stayed: 0)
        try check(nothing.figures.map(\.kind) == [.freed] && !nothing.leadIsCleanable, "freed alone, its zero never green")
        try check(freed.disk?.freed == 1_000_000_000 && none.disk == nil && nothing.disk == nil, "the disk bar follows a run that freed something (D297)")
    }

    /// D73: one Stayed row per cause with its one action; "already gone" is no failure. The GitHub invite asks only after a run that freed
    /// something, was not stopped and left nothing behind.
    private static func stayedHasOneRowPerCauseAndTheInviteWaits() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        let table = SmartCleanRefreshResults.make(clean: state.clean)
        let failures = [
            CleanFailureGroup(kind: .inUse, count: 1, bytes: 620, paths: ["/a"]),
            CleanFailureGroup(kind: .noPermission, count: 2, bytes: 410, paths: ["/b", "/c"]),
            CleanFailureGroup(kind: .alreadyGone, count: 1, bytes: 9, paths: ["/d"]),
        ]
        let left = BoardResult.Left(figure: "17.6 GB", groups: 1)
        func result(failures: [CleanFailureGroup], stopped: Bool = false) -> BoardResult {
            let done = SmartCleanRefreshDone(stopped: stopped, freedBytes: 1_000, freedMark: .exact,
                                             summary: CleanDoneModel(freedBytes: 1_000, failures: failures), table: table)
            return BoardResult.make(done: done, freeSpace: nil, left: left, finishedAt: nil, now: Date())
        }
        let stayed = result(failures: failures)
        try check(stayed.stayed.map(\.id) == [.inUse, .noPermission], "one row per cause, already gone left out: \(stayed.stayed.map(\.id))")
        try check(stayed.stayed.map(\.action) == [.scanAgain, .allowAccess], "each with its action")
        try check(!stayed.asksStar, "no invite while something stayed")
        try check(result(failures: []).asksStar, "the invite after a run that freed something and left nothing")
        let stoppedResult = result(failures: [], stopped: true)
        try check(!stoppedResult.asksStar && stoppedResult.title == BoardResult.stoppedTitle, "a stopped run asks nothing and says so")
        try check(left.line == "17.6 GB in 1 group", "Left to clean's words: \(left.line)")
    }

    private static func require<Value>(_ value: Value?, _ message: String) throws -> Value {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }

    /// D154, D155, D158: a sheet opened from another takes its place, which waits behind it; the crumb names where the person came from;
    /// Back goes one step; a link to a sheet already in the trail goes back to it, so the trail never loops; closing closes the trail; a
    /// sheet from a tile starts with none. Show Disk measures nothing, and the disk sheet knows the clean its measurement predates (D159).
    /// D154: Large Files and Duplicates opened from the disk sheet keep `‹ Macintosh HD` and ⌘[ after their own Scan Folder…, which sets
    /// `screen` as any way in does; a way in with the sheet closed still starts a new trail.
    private static func anOpenToolSheetKeepsItsTrailWhenItRescopes() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        for sheet in [BoardSheet.largeFiles, .duplicates] {
            state.openDiskSheet()
            state.boardFollow(sheet)
            try check(state.boardSheet == sheet && state.boardTrail == [.disk], "\(sheet) from the disk sheet has its crumb")
            state.boardShowFolderSheet(sheet == .largeFiles ? .largeFiles : .duplicates)
            try check(state.boardSheet == sheet && state.boardTrail == [.disk], "\(sheet)'s Scan Folder… keeps the crumb: \(state.boardTrail)")
            state.screen = sheet == .largeFiles ? .largeFiles : .duplicates
            try check(state.boardSheet == sheet && state.boardTrail.isEmpty, "\(sheet) from the menu bar or Search over the open sheet starts a new trail (D154)")
            state.boardSheet = nil
            state.screen = sheet == .largeFiles ? .largeFiles : .duplicates
            try check(state.boardSheet == sheet && state.boardTrail.isEmpty, "\(sheet) from a tile or Search starts with no crumb")
            state.boardSheet = nil
        }
    }

    private static func sheetsOpenedFromSheetsGoBackOneStep() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        await engine.answerRemoval(with: report(mixed))
        pressClean(state)
        try await until { state.boardSheet == .result }
        try check(state.boardTrail.isEmpty, "the run's Result sheet opens with no crumb")
        let disk = state.boardDiskName
        state.boardFollow(.disk)
        try check(state.boardSheet == .disk && state.boardTrail == [.result]
                  && state.boardCrumb(now: Date()) == [BoardCrumbStep(name: BoardResult.completeTitle, steps: 1)],
                  "Show Disk: the disk sheet in the Result sheet's place, its crumb the Result: \(state.boardTrail)")
        try check(!state.breakdown.isMeasuring && state.boardDiskInputs(now: Date()).cleanedAt == state.boardLastCleanAt
                  && state.boardLastCleanAt != nil, "Show Disk measures nothing and the sheet knows the clean (D159)")
        state.boardFollow(.review(.top))
        try check(state.boardTrail == [.result, .disk]
                  && state.boardCrumb(now: Date()).map(\.name) == [BoardResult.completeTitle, disk]
                  && state.boardCrumb(now: Date()).map(\.steps) == [2, 1], "Review from the disk sheet: two steps back")
        state.boardBack()
        try check(state.boardSheet == .disk && state.boardTrail == [.result], "Back goes one step: \(String(describing: state.boardSheet))")
        state.boardFollow(.review(.top))
        state.boardBack(steps: 2)
        try check(state.boardSheet == .result && state.boardTrail.isEmpty, "a crumb step goes back to its sheet")
        state.boardFollow(.review(.top))
        state.boardFollow(.disk)
        state.boardFollow(.result)
        try check(state.boardSheet == .result && state.boardTrail.isEmpty, "a link to a sheet in the trail goes back to it, never a loop")
        state.boardFollow(.disk)
        state.boardDrop(.result)
        try check(state.boardSheet == .disk && state.boardTrail.isEmpty, "a dropped Result behind the disk sheet leaves the trail only")
        state.boardFollow(.review(.top))
        state.boardSheet = nil
        try check(state.boardTrail.isEmpty, "closing the open sheet closes the trail")
        state.openDiskSheet()
        state.boardFollow(.review(.top))
        state.openReviewSheet(.top)
        try check(state.boardTrail.isEmpty, "a sheet from a tile starts with no crumb")
    }

    /// Release 0.17 C3: a Clean whose preview still loads goes with the Review sheet it was pressed on, whichever way the person leaves: no
    /// confirmation over what is open instead, no toast, no sheet reopened, and the ticks from before the press.
    private static func leavingTheReviewSheetDropsTheCleanOnItsWay() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        state.clean.setTicks(in: Set(state.clean.categories.map(\.id)), to: [])
        state.clean.toggle(card: "user-caches")
        let before = state.clean.selection
        let ways: [(name: String, leave: @MainActor () -> Void, open: BoardSheet?)] = [
            ("Close", { state.boardSheet = nil }, nil),
            ("a link", { state.boardFollow(.largeFiles) }, .largeFiles),
            ("Back", { state.boardBack() }, .disk),
            ("a CPU alert", { state.openAlertTarget(.boardPopover(.cpu)) }, nil),
        ]
        for way in ways {
            state.openDiskSheet()
            state.boardFollow(.review(.top))
            await engine.holdPreviews()
            var asked = 0
            state.boardRequestClean(present: { _, _, _, decide in asked += 1; decide(true) })
            try await until { await engine.heldPreviewCount == 1 }
            way.leave()
            try check(state.boardSheet == way.open && !state.clean.previewLoading && state.clean.cleanScope == nil,
                      "\(way.name): the preview is dropped at once and the scope given back: \(String(describing: state.boardSheet))")
            try check(state.clean.selection == before, "\(way.name): the ticks are as before the press: \(state.clean.selection.sorted())")
            await engine.releasePreviews()
            try await Task.sleep(nanoseconds: 50_000_000)
            try check(asked == 0 && state.clean.pendingConfirmation == nil && state.actions.notice == nil && state.boardSheet == way.open,
                      "\(way.name): nothing asks, says or reopens anything: \(asked) \(String(describing: state.actions.notice))")
        }
        let executed = await engine.executed
        try check(executed.isEmpty, "nothing ran")
    }

    /// The dropped press's preview can answer after a second press has its own: only the second asks, and once.
    private static func aDroppedCleanNeverAsksForALaterPress() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        state.openReviewSheet()
        await engine.holdPreviews()
        var first = 0, second = 0
        var answer: (@MainActor (Bool) -> Void)?
        state.boardRequestClean(present: { _, _, _, _ in first += 1 })
        try await until { await engine.heldPreviewCount == 1 }
        state.boardSheet = nil
        state.openReviewSheet()
        state.boardRequestClean(present: { _, _, _, decide in
            second += 1
            answer = decide
        })
        try await until { await engine.heldPreviewCount == 2 }
        await engine.releasePreview(at: 1)
        try await until { second == 1 }
        await engine.releasePreview()
        try await Task.sleep(nanoseconds: 50_000_000)
        try check(first == 0 && second == 1 && state.clean.pendingConfirmation != nil, "one confirmation, the second press's: \(first) \(second)")
        // Once the confirmation is up it is the person's to answer: the sheet going under it drops nothing.
        state.openAlertTarget(.boardPopover(.cpu))
        try check(state.clean.pendingConfirmation != nil, "an open confirmation stands")
        answer?(false)
        try check(state.clean.pendingConfirmation == nil, "and its answer is taken")
    }

    /// The Result sheet's Empty Trash scans the Trash row, then builds its preview: leaving the sheet during either drops it.
    private static func leavingTheResultSheetDropsItsEmptyTrash() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        let trash = T.category("trash", risk: .destructive, desktop: .emptyTrash,
                               candidates: [T.candidate("tr-1", risk: .destructive, size: 1_500, path: "/u/.Trash", evidence: [.trashEntry(name: "a.mov", bytes: 1_000, addedAt: 1)])], comesBack: .notRecoverable)
        await engine.useCategories(universe + [trash])
        await engine.answerRemoval(with: report(mixed))
        pressClean(state)
        try await until { state.boardSheet == .result }
        let ran = await engine.executed.count
        var asked = 0
        // While its scan runs.
        await engine.holdDiscovery()
        state.boardEmptyTrash(present: { _, _, _, decide in asked += 1; decide(false) })
        try await until { state.clean.phase == .scanning }
        state.boardSheet = nil
        await engine.releaseDiscovery()
        try await until { state.clean.phase == .ready }
        try await Task.sleep(nanoseconds: 50_000_000)
        let previews = await engine.heldPreviewCount
        try check(asked == 0 && previews == 0 && !state.clean.previewLoading && state.actions.notice == nil, "left during the scan: nothing asks or is said")
        // While its preview is built.
        state.boardSheet = .result
        await engine.holdPreviews()
        state.boardEmptyTrash(present: { _, _, _, decide in asked += 1; decide(false) })
        try await until { await engine.heldPreviewCount == 1 }
        state.boardSheet = nil
        await engine.releasePreviews()
        try await Task.sleep(nanoseconds: 50_000_000)
        try check(asked == 0 && state.clean.pendingConfirmation == nil && !state.clean.selection.contains("tr-1"), "left during the preview: nothing asks and the Trash is not ticked")
        try check(state.boardResult(now: Date()) != nil, "the run's result stays as it was")
        // Left open, it asks.
        state.boardSheet = .result
        state.boardEmptyTrash(present: { _, _, _, decide in asked += 1; decide(false) })
        try await until { asked == 1 }
        let after = await engine.executed.count
        try check(after == ran, "and a Cancel runs nothing")
    }

    /// Release 0.17 C5: core reads a cancel only between items, so the tile says `Stopping…` and is no button from the press until the run
    /// ends, in the same place as its count. The next run starts with a Stop of its own.
    private static func stopOnTheTileSaysSoUntilTheRunEnds() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        SmartCleanScanListSwitch.override = true
        defer { SmartCleanScanListSwitch.override = nil }
        await engine.answerRemoval(with: report(mixed, stopped: .cancelled))
        await engine.holdRemoval()
        pressClean(state)
        try await until { await engine.removalHeld }
        let running = state.boardClean(now: Date()).smart
        try check(running.target == .smartCleanStop, "running, the tile is Stop: \(running.spoken)")
        state.boardStopSmartClean()
        let stopping = state.boardClean(now: Date()).smart
        try check(state.clean.phase == .executing && stopping.captionText == PageCleanRunNotice.stopping && stopping.target == .smartClean,
                  "pressed, it says so, Stop is off and the tile opens the sheet: \(String(describing: stopping.captionText))")
        try check(stopping.graphic == running.graphic && stopping.figure != nil && stopping.progress != nil, "nothing else on the tile moves")
        try check(stopping.spoken.hasSuffix(PageCleanRunNotice.stopping) && !stopping.spoken.contains(", \(BoardTileContent.stop),"),
                  "VoiceOver reads it, with no Stop to press: \(stopping.spoken)")
        await engine.releaseRemoval()
        try await until { state.boardSheet == .result }
        try check(!state.clean.runStopping, "the press ends with its run")
        // The next run.
        await state.boardScanSmartClean()?.value
        await engine.holdRemoval()
        pressClean(state)
        try await until { await engine.removalHeld }
        let next = state.boardClean(now: Date()).smart
        try check(next.target == .smartCleanStop && next.caption?.hasPrefix("Cleaning") == true, "a new run has a fresh Stop: \(String(describing: next.caption))")
        await engine.releaseRemoval()
        try await until { state.boardSheet == .result }
    }

    /// D156: a Stayed row lists its cause's paths largest first, each with its size from the report, which add up to the row's figure; the
    /// ten largest, then `Show N more · <size>`.
    private static func aStayedRowListsItsPathsLargestFirst() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        let failed = FfiRemovalOutcome.failed(reason: .deleteFailed, detail: "Operation not permitted", sourceStillPresent: true)
        let outcomes = (1...12).map {
            Outcome(id: "p\($0)", category: "user-logs", size: UInt64($0) * 100, outcome: failed, extent: .notRemoved, left: UInt64($0) * 100,
                    cause: .noPermission)
        }
        let groups = CleanFailureGroup.groups(report(outcomes), trashRows: [])
        guard let group = groups.first, groups.count == 1 else { throw CheckFailure(message: "one cause: \(groups.map(\.kind))") }
        try check(group.sizes.reduce(0, +) == group.bytes && group.sizes.count == group.paths.count,
                  "each path keeps its size, adding up to the cause's: \(group.sizes)")
        let table = SmartCleanRefreshResults.make(clean: state.clean)
        let done = SmartCleanRefreshDone(stopped: false, freedBytes: 0, freedMark: .exact, summary: CleanDoneModel(freedBytes: 0, failures: groups),
                                         table: table)
        let result = BoardResult.make(done: done, freeSpace: nil, left: nil, finishedAt: nil, now: Date(), home: "/x")
        let row = try require(result.stayed.first, "the cause's row")
        try check(row.items.map(\.name) == (1...12).reversed().map { "p\($0)" } && row.items.first?.folder == "~",
                  "largest first, the folder from the home: \(row.items.map(\.name))")
        try check(row.items.reduce(UInt64(0)) { $0 + $1.bytes } == group.bytes && row.items.first?.size == CleanCopy.bytes(1_200),
                  "the sizes add up to the row's figure")
        try check(row.shown(expanded: false).count == 10 && row.shown(expanded: true).count == 12
                  && row.more == "Show 2 more · \(CleanCopy.bytes(300))", "the ten largest, then the rest: \(String(describing: row.more))")
    }
}
