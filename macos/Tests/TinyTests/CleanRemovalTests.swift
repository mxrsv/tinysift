import Foundation
import TinyEngine

/// One-click Clean against the fake engine: preselection in both delete modes,
/// the Settings switch, the forward label, the totals and the admin lock, the waiting and cancelled authentication, and
/// the copy for the new rows and outcomes. Nothing is removed.
@MainActor enum CleanRemovalTests {
    static func run() async throws {
        try await preselectionInBothModes()
        try await buildOutputStartsWithIdleProjectsOnly()
        try await settingsSwitchPersistsAndDropsThePreview()
        try await trashModeMovesTheSameItems()
        try await labelFollowsSelectionThenPreview()
        try await lockMarkerTotals()
        try await liveTotalsAskOnce()
        try await authenticationCancelledChangesNothing()
        try await waitingForAuthentication()
        try await busySimulatorNamesNoProcess()
        try await emptyTrashConfirmationSaysWhatElseGoes()
        try await failedEmptyingKeepsTheMovesOut()
        try outcomeMapping()
        try newRowsCopy()
        try sizeWording()
        try await selectedUncertaintyFollowsAuthorization()
        try await uncertaintyStaysWithItsRoute()
        try await finderConsentFollowsRoutes()
        print("PASS: 18 one-click clean checks (preselection, Settings guard and persistence, Trash mode, totals, authentication, outcomes, uncertainty by authorized selection and route, Finder consent)")
    }

    typealias T = CleanTests

    nonisolated static let runtimeEvidence = FfiEvidence.simulatorRuntime(identifier: "com.apple.CoreSimulator.SimRuntime.iOS-26-0",
                                                               version: "26.0.1", build: "23A8464")

    /// Every route: rebuilt (Safe), build output (idle Safe, active and outside git Review), your files, the Trash row,
    /// root-owned caches, a runtime, uv (Review since core 5ac2ad8, an "up to" size), pnpm (Review) and a report-only
    /// category.
    nonisolated static func categories() -> [FfiCleanCategory] {
        [T.category("user-logs", candidates: [T.candidate("logs", size: 100)]),
         T.category("rust-targets", risk: .review, candidates: [
            T.candidate("idle", size: 1_000, path: "/d/idle/target", evidence: [.lastCommit(at: 0), .workTreeClean]),
            T.candidate("active", risk: .review, size: 2_000, path: "/d/active/target"),
            T.candidate("outside-git", risk: .review, size: 500, path: "/d/scratch/target",
                        evidence: [.manifestModified(file: "Cargo.toml", at: 0), .notGitRepo])],
                    comesBack: .rebuild(command: "cargo build")),
         T.category("downloads-old", risk: .review, candidates: [T.candidate("dl", risk: .review, size: 50, path: "/u/Downloads/a.zip")],
                    comesBack: .trashOnly),
         T.category("trash", risk: .destructive, desktop: .emptyTrash,
                    candidates: [T.candidate("trash-row", risk: .destructive, size: 5_000, path: "/u/.Trash")], comesBack: .notRecoverable),
         T.category("system-simulator-caches", desktop: .deleteAsAdministrator,
                    candidates: [T.candidate("dyld", size: 3_000, path: "/Library/Developer/CoreSimulator/Caches/dyld")], needsAdmin: true),
         T.category("simulator-runtimes", risk: .review, desktop: .requestRemoval,
                    candidates: [T.candidate("runtime", size: 4_000, path: "<simulator-runtime:ABC>", evidence: [runtimeEvidence])],
                    comesBack: .redownload),
         T.category("uv", risk: .review, candidates: [T.candidate("uv-cache", risk: .review, size: 700, path: "/u/.cache/uv", upperBound: true)],
                    comesBack: .redownload),
         T.category("pnpm", risk: .review, candidates: [T.candidate("pnpm-store", risk: .review, size: 600, path: "/u/Library/pnpm/store/v11")],
                    comesBack: .redownload),
         T.category("ollama-models", risk: .review, desktop: .reportOnly(reason: .notPerPathTrash),
                    candidates: [T.candidate("vm", risk: .review, size: 9_000, path: "/v")])]
    }

    static func make(defaults: UserDefaults? = nil) async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make(defaults: defaults)
        await engine.useCategories(categories())
        return (clean, engine, cleanup)
    }

    private static func previewed(_ clean: CleanState) async throws -> FfiPreview {
        await clean.requestPreview()?.value
        guard let preview = clean.preview else { throw CheckFailure(message: "preview") }
        return preview
    }

    /// Scans, then leaves only the logs and the idle project ticked: the plain start the totals, authentication and route
    /// checks below add to, so they do not depend on what else the scan ticks.
    private static func scanKeepingLogsAndIdle(_ clean: CleanState) async {
        await clean.scan()?.value
        for id in clean.selection.symmetricDifference(["logs", "idle"]) { clean.toggle(candidate: id) }
    }

    private static func category(_ clean: CleanState, _ id: String) -> FfiCleanCategory { clean.categories.first { $0.id == id }! }

    /// Items that start ticked with the Settings switch off: everything Rebuilt automatically (uv and pnpm are Review items; the
    /// runtime is Safe, unused and installed long ago, BP6), and idle + active project build output (outside-git stays unticked).
    /// Never your files, the Trash row or the root-owned caches, so a default Clean asks for no password.
    nonisolated static let startsTicked: Set<String> = ["logs", "idle", "active", "uv-cache", "pnpm-store", "runtime"]
    /// With the switch on, nothing without a Trash route starts selected (the runtime); a click still ticks any of them.
    nonisolated static let startsTickedInTrashMode = startsTicked.subtracting(["runtime"])

    private static func preselectionInBothModes() async throws {
        let (clean, _, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        try check(clean.deleteMode == .permanent && clean.selection == startsTicked,
                  "switch off: Rebuilt automatically and git project build output start ticked; outside-git, your files, Trash and root-owned caches stay unticked")
        let discovery = FfiDiscovery(discoveryId: "d", categories: categories())
        try check(CleanState.preselected(discovery, mode: .trash) == startsTickedInTrashMode,
                  "switch on: deletion as administrator and the runtime's removal are not preselected either")
        clean.toggle(category: "system-simulator-caches")
        try check(clean.selection.contains("dyld"), "switch off: a click ticks the root-owned caches")
        clean.toggle(category: "system-simulator-caches")
        try check(CleanState.isSelectable(category(clean, "trash")) && !clean.selection.contains("trash-row"),
                  "the Trash row is selectable and never preselected")
        let safeTrash = FfiDiscovery(discoveryId: "t", categories: [
            T.category("trash", desktop: .emptyTrash, candidates: [T.candidate("safe-trash", path: "/u/.Trash")], comesBack: .notRecoverable)])
        try check(CleanState.preselected(safeTrash).isEmpty, "the Trash row is never preselected, even if Rust marked its item Safe")
        try check(!CleanState.isSelectable(T.category("odd", risk: .destructive, candidates: [T.candidate("x")])),
                  "a Destructive category that is not the Trash row stays unselectable")
        clean.toggle(category: "trash")
        try check(clean.selection.contains("trash-row"), "a click on the Trash row ticks it")

        let (trashMode, _, cleanupTrash) = await make()
        defer { cleanupTrash() }
        trashMode.setTrashesRebuilt(true)
        await trashMode.scan()?.value
        try check(trashMode.selection == startsTickedInTrashMode, "switch on: the scan starts with what goes to the Trash")
        trashMode.toggle(category: "system-simulator-caches")
        try check(trashMode.selection.contains("dyld"), "switch on: a click still ticks the root-owned caches")
    }

    /// Build output is a Review category whose idle projects are Safe: only those start ticked, and a click on the row ticks
    /// active projects too, like any Review row (owner, 2026-10-26: opening the review instead read as "cannot select").
    private static func buildOutputStartsWithIdleProjectsOnly() async throws {
        let (clean, _, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        let rust: Set<String> = ["idle", "active", "outside-git"]
        try check(clean.selection.intersection(rust) == ["idle", "active"], "idle and active git projects start ticked; outside-git stays unticked")
        clean.toggle(category: "rust-targets")
        try check(clean.selection.isDisjoint(with: rust), "a click with something ticked clears the category")
        clean.toggle(category: "rust-targets")
        try check(clean.selection.intersection(rust) == rust, "a click ticks every project, active ones too")
        clean.toggle(category: "rust-targets")
        clean.toggle(candidate: "active")
        try check(clean.selection.contains("active"), "an active project is ticked one by one")
        try check(CleanState.asksForReview(category(clean, "rust-targets"))
                  && !CleanState.asksForReview(T.category("node-modules", risk: .review, candidates: [T.candidate("n")])),
                  "build output asks for review only when a project is active or outside git")
        try check(CleanCopy.buildOutputSelection(idleDays: 7).contains("7 days"), "the popover says which projects are selected for you")
    }

    /// OC1: off by default, persisted, and frozen in each preview, so a flip drops the preview and an open confirmation.
    private static func settingsSwitchPersistsAndDropsThePreview() async throws {
        let domain = "tinysift-clean-switch-check"
        let store = UserDefaults(suiteName: domain)!
        store.removePersistentDomain(forName: domain)
        defer { store.removePersistentDomain(forName: domain) }
        let (clean, engine, cleanup) = await make(defaults: store)
        defer { cleanup() }
        try check(!clean.trashesRebuilt && clean.deleteMode == .permanent, "the switch is off by default")
        await clean.scan()?.value
        let first = try await previewed(clean)
        let firstMode = await engine.previewModes.last
        try check(firstMode == .permanent, "the preview asks for Permanent")
        guard clean.requestMove() != nil else { throw CheckFailure(message: "confirmation") }
        let selected = clean.selection
        clean.setTrashesRebuilt(true)
        try check(clean.preview == nil && clean.pendingConfirmation == nil && clean.selection == selected,
                  "a flip drops the preview and the confirmation, never the selection")
        try check(clean.finishConfirmation(true, previewId: first.previewId) == nil, "the old confirmation cannot run")
        _ = try await previewed(clean)
        let nextMode = await engine.previewModes.last
        try check(nextMode == .trash, "the next preview asks for Trash")
        let (relaunched, _, cleanupRelaunch) = await make(defaults: store)
        defer { cleanupRelaunch() }
        try check(relaunched.trashesRebuilt && store.bool(forKey: CleanState.trashesRebuiltKey), "the switch persists")
        clean.setTrashesRebuilt(false)
        try check(clean.selection == selected, "switching back never ticks anything")
        let executed = await engine.executed
        try check(executed.isEmpty, "nothing executed")
        let otherAction = UUID()
        try check(clean.actions.beginTracked(otherAction, summary: "Another mutation"), "another screen holds the shared guard")
        clean.setTrashesRebuilt(true)
        try check(!clean.canChangeDeletionMode && !clean.trashesRebuilt && !store.bool(forKey: CleanState.trashesRebuiltKey),
                  "a tracked mutation refuses changes to both mode and persisted preference")
        clean.actions.endTracked(otherAction)
        try check(clean.canChangeDeletionMode, "mode becomes editable after the mutation")
    }

    /// AC8: with the switch on, the same items go to the Trash, the button says Move to Trash… and the result says moved.
    private static func trashModeMovesTheSameItems() async throws {
        let same = startsTickedInTrashMode
        let (permanent, _, cleanupPermanent) = await make()
        defer { cleanupPermanent() }
        await permanent.scan()?.value
        try check(permanent.selection == startsTicked, "switch off: the same items plus the runtime")
        let deleted = try await previewed(permanent)
        try check(deleted.items.allSatisfy(\.permanent) && permanent.removesForGood, "switch off: they are deleted for good, Clean…")

        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        clean.setTrashesRebuilt(true)
        await clean.scan()?.value
        try check(clean.selection == same && !clean.removesForGood, "switch on: the same items without the runtime, Move to Trash… before the preview")
        let preview = try await previewed(clean)
        try check(preview.items.allSatisfy { !$0.permanent } && !clean.removesForGood
                  && preview.bytesToTrash == 4_400 && preview.bytesToFree == 0, "switch on: every item goes to the Trash")
        guard let copy = clean.requestMove() else { throw CheckFailure(message: "confirmation") }
        try check(copy.title.hasSuffix("to Trash?") && copy.confirmLabel == "Move to Trash" && !copy.isDestructive,
                  "the confirmation is the Trash one")
        let moved = preview.items.map { _ in FfiRemovalOutcome.movedToTrash }
        await engine.answerRemoval(with: T.removal(moved))
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        guard let report = clean.report else { throw CheckFailure(message: "report") }
        let result = HeroFigures.CleanResult(report, frees: clean.reportFrees)
        try check(!clean.reportFrees && !result.leadsWithFreed && CleanCopy.resultSuffix(leadsWithFreed: false) == "moved to the Trash"
                  && !CleanCopy.resultSummary(report).contains("Freed"), "the result says moved to the Trash, never freed")
    }

    /// OC5: before a preview the selection and the mode decide; after it, the preview's items.
    private static func labelFollowsSelectionThenPreview() async throws {
        let (clean, _, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        for id in clean.selection { clean.toggle(candidate: id) }
        clean.toggle(candidate: "dl")
        try check(!clean.removesForGood, "your files alone: Move to Trash…")
        _ = try await previewed(clean)
        try check(!clean.removesForGood, "and the preview agrees")
        clean.toggle(candidate: "trash-row")
        try check(clean.preview == nil && clean.removesForGood, "the Trash row is permanent by nature: Clean… before the preview")
        let preview = try await previewed(clean)
        try check(clean.removesForGood == preview.items.contains(where: \.permanent) && clean.removesForGood, "after the preview, its items decide")
        clean.setTrashesRebuilt(true)
        clean.toggle(candidate: "trash-row")
        clean.toggle(candidate: "runtime")
        try check(clean.removesForGood, "switch on: a runtime is still removed for good")
    }

    /// OC6, OC8: what the selection frees, moves and requests, and the part needing administrator rights, before and after
    /// the preview; the confirmation names the one dialog.
    private static func lockMarkerTotals() async throws {
        let (clean, _, cleanup) = await make()
        defer { cleanup() }
        await scanKeepingLogsAndIdle(clean)
        clean.toggle(candidate: "dyld")
        let before = clean.selectionSplit
        try check(before.toFree == 4_100 && !before.toFreeIsUpperBound && before.needingAdmin == 3_000 && before.toTrash == 0
                  && before.requested == 0 && before.total == 4_100, "before the preview: a plain sum routed by category and mode")
        clean.toggle(candidate: "runtime")
        clean.toggle(candidate: "dl")
        clean.toggle(candidate: "uv-cache")
        let split = clean.selectionSplit
        try check(split.requested == 4_000 && split.toTrash == 50 && split.toFree == 4_800 && split.toFreeIsUpperBound && split.total == 8_850,
                  "requested and Trash bytes stay apart; a ticked uv makes the freed part \"up to\"")
        let line = CleanCopy.splitLine(split)
        try check(line.contains("Frees up to") && line.contains("To the Trash") && line.contains("Removal requested")
                  && line.contains(CleanCopy.adminShare(3_000)), "the split line names every amount and the admin share")
        let preview = try await previewed(clean)
        try check(clean.selectionSplit == HeroFigures.CleanSplit(preview) && preview.bytesNeedingAdmin == 3_000,
                  "after the preview, Rust's totals")
        try check(preview.items.first { $0.candidateId == "dyld" }?.needsAdmin == true, "the confirmation's lock comes from the preview item")
        try check(clean.isPermanent(candidate: "dyld", in: category(clean, "system-simulator-caches"))
                  && !clean.isPermanent(candidate: "dl", in: category(clean, "downloads-old")), "each reviewed row knows its route")
        guard let copy = clean.requestMove() else { throw CheckFailure(message: "confirmation") }
        try check(copy.title.hasPrefix("Clean ") && copy.message.contains(CleanCopy.passwordPrompt) && copy.message.contains("can’t be put back")
                  && copy.message.contains("goes to the Trash") && copy.message.contains("in the background") && copy.isDestructive,
                  "the confirmation names the deletion, the Trash, the request and the one dialog")
        try check(CleanCopy.runSummary(preview).hasPrefix("Clean 6 items"), "the marker names the Clean")
    }

    /// The screen asks for a preview whenever none applies, and stops when one is loading, shown or failed.
    private static func liveTotalsAskOnce() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        try check(!clean.needsTotals, "nothing to total before a scan")
        await clean.scan()?.value
        try check(clean.needsTotals, "a fresh selection needs totals")
        let task = clean.requestPreview()
        try check(!clean.needsTotals, "not while one is loading")
        await task?.value
        try check(!clean.needsTotals && clean.preview != nil, "not while one applies")
        clean.toggle(candidate: "dl")
        try check(clean.needsTotals, "a tick needs new totals")
        await engine.failPreview(with: .InvalidInput(detail: "x"))
        await clean.requestPreview()?.value
        try check(!clean.needsTotals, "a failed selection is not asked again")
        await engine.failPreview(with: nil)
        for id in clean.selection { clean.toggle(candidate: id) }
        try check(!clean.needsTotals, "nothing selected, nothing to total")
    }

    /// AC3: a cancelled dialog changes nothing, and the result says so instead of "0 bytes freed".
    private static func authenticationCancelledChangesNothing() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await scanKeepingLogsAndIdle(clean)
        clean.toggle(candidate: "dyld")
        let preview = try await previewed(clean)
        guard clean.requestMove() != nil else { throw CheckFailure(message: "confirmation") }
        await engine.answerRemoval(with: T.removal(preview.items.map { _ in .notAttempted }, stopped: .cancelled, authenticationCancelled: true))
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        guard let report = clean.report, clean.phase == .ready else { throw CheckFailure(message: "report") }
        let result = HeroFigures.CleanResult(report, frees: clean.reportFrees)
        try check(result.authenticationCancelled && result.doneCount == 0 && result.notDoneCount == preview.items.count,
                  "every item stays as it was")
        let line = CleanCopy.resultStoppedLine(report) ?? "", full = CleanCopy.resultStopped(report) ?? ""
        try check(line.contains("nothing changed") && full.contains("authentication dialog") && !full.contains("Items after that point"),
                  "the stop says the dialog was cancelled, not that the run stopped part way")
    }

    /// The dialog has no timeout: until Rust reports past the administrator items, the run waits for the user.
    private static func waitingForAuthentication() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await scanKeepingLogsAndIdle(clean)
        clean.toggle(candidate: "dyld")
        let preview = try await previewed(clean)
        guard clean.requestMove() != nil else { throw CheckFailure(message: "confirmation") }
        await engine.holdRemoval()
        let run = clean.finishConfirmation(true, previewId: preview.previewId)
        try check(clean.phase == .executing && clean.adminItems == ["dyld"] && clean.reportFrees && clean.waitingForAuthentication,
                  "a run with root-owned caches starts waiting for authentication")
        clean.setTrashesRebuilt(true)
        try check(!clean.canChangeDeletionMode && !clean.trashesRebuilt && clean.reportFrees,
                  "the Settings setter cannot change a running cleanup's frozen mode")
        guard let id = clean.operation else { throw CheckFailure(message: "operation") }
        clean.receive(FfiProgress(operation: "trash", completed: 0, total: 4, message: "/Library/Developer/CoreSimulator/Caches/dyld"), for: id)
        try check(clean.waitingForAuthentication, "still waiting while Rust is on the administrator batch")
        // Status audit 2026-12-11: Smart Clean's Stop and a page's running notice say the wait, and Stop is off: it cannot reach the run.
        let waiting = PageCleanRunNotice.of(clean: clean, cleaning: true, stopping: false, after: nil)
        try check(SmartCleanRefreshPageRules.stopHeld(clean) != nil && waiting?.title == CleanCopy.waitingForAuthentication && waiting?.canStop == false,
                  "while macOS asks, the run says so and Stop is off: \(String(describing: waiting))")
        clean.receive(FfiProgress(operation: "trash", completed: 1, total: 4, message: "/d/idle/target"), for: id)
        try check(!clean.waitingForAuthentication, "past it, the run is cleaning")
        let counting = PageCleanRunNotice.of(clean: clean, cleaning: true, stopping: false, after: nil)
        try check(SmartCleanRefreshPageRules.stopHeld(clean) == nil && counting?.title == "\(CleanCopy.cleaning) 1 of 4" && counting?.canStop == true,
                  "past it, the count and Stop: \(String(describing: counting))")
        while !(await engine.removalHeld) { await Task.yield() }
        await engine.releaseRemoval()
        await run?.value
        try check(!clean.waitingForAuthentication && clean.phase == .ready && clean.report != nil, "done")
    }

    /// Core refuses every root-owned cache while Xcode, a build or test tool, or a booted simulator (`launchd_sim`) runs.
    /// The copy keys on the item's administrator route, never on that process name.
    private static func busySimulatorNamesNoProcess() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await scanKeepingLogsAndIdle(clean)
        clean.toggle(candidate: "dyld")
        let preview = try await previewed(clean)
        guard clean.requestMove() != nil else { throw CheckFailure(message: "confirmation") }
        let outcomes = preview.items.map { $0.needsAdmin ? FfiRemovalOutcome.skipped(reason: .appRunning, detail: "launchd_sim") : .deleted }
        var report = T.removal(outcomes)
        report.results = zip(preview.items, outcomes).map {
            FfiRemovalResult(candidateId: $0.candidateId, categoryId: $0.categoryId, path: $0.path, sizeBytes: $0.sizeBytes, outcome: $1)
        }
        await engine.answerRemoval(with: report)
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        guard let busy = clean.report?.results.first(where: { clean.adminItems.contains($0.candidateId) }) else {
            throw CheckFailure(message: "the admin item is in the report")
        }
        let line = CleanCopy.outcome(busy.outcome, needsAdmin: true)
        try check(line == "Skipped: Xcode or a simulator is running. Nothing was deleted." && !line.contains("launchd_sim"),
                  "a busy root-owned cache names Xcode or a simulator, never launchd_sim")
        try check(CleanCopy.outcome(FfiRemovalOutcome.skipped(reason: .appRunning, detail: "Xcode")).contains("its app is running (Xcode)"),
                  "any other item keeps the app it waits for")
        let scanned = T.category("system-simulator-caches", status: .appRunning(app: "launchd_sim"), needsAdmin: true)
        let row = CleanCopy.rowStatus(of: scanned) ?? "", full = CleanCopy.status(of: scanned) ?? ""
        try check(!row.contains("launchd_sim") && !full.contains("launchd_sim") && full.contains("shut down booted simulators"),
                  "the scan's busy status names no process either")
        try check(CleanCopy.rowStatus(of: T.category("vscode", status: .appRunning(app: "Code"))) == "Not scanned: Code is running.",
                  "other categories keep the app's name")
    }

    /// The Trash row's confirmation says, in one sentence, that Finder also empties other disks' Trash and what lands there
    /// meanwhile (core `traps.md`).
    private static func emptyTrashConfirmationSaysWhatElseGoes() async throws {
        let (clean, _, cleanup) = await make()
        defer { cleanup() }
        await scanKeepingLogsAndIdle(clean)
        _ = try await previewed(clean)
        guard let without = clean.requestMove() else { throw CheckFailure(message: "confirmation") }
        try check(!clean.previewEmptiesTrash && !without.message.contains(CleanCopy.emptyTrashReach), "no Trash row, no Empty Trash sentence")
        clean.toggle(candidate: "trash-row")
        _ = try await previewed(clean)
        guard let with = clean.requestMove() else { throw CheckFailure(message: "confirmation") }
        try check(clean.previewEmptiesTrash && with.message.contains(CleanCopy.emptyTrashReach)
                  && CleanCopy.emptyTrashReach.contains("other disks") && CleanCopy.emptyTrashReach.contains("meanwhile")
                  && CleanCopy.emptyTrashReach.filter { $0 == "." }.count == 1, "the Trash row adds one sentence on other disks and meanwhile")
    }

    /// Core skips every later Trash move after a failed emptying; those rows say why, and the row itself says emptying failed.
    private static func failedEmptyingKeepsTheMovesOut() async throws {
        let detail = "the Trash was not emptied cleanly, so nothing is moved into it"
        let skipped = CleanCopy.outcome(FfiRemovalOutcome.skipped(reason: .safetyCheckUnavailable, detail: detail))
        try check(skipped == "Skipped by a safety check: \(detail).", "a skipped move reads Rust's reason as a sentence")
        let failed = FfiRemovalOutcome.failed(reason: .trashFailed, detail: "AppleEvent timed out. (-1712)", sourceStillPresent: true)
        try check(CleanCopy.outcome(failed, emptiesTrash: true).hasPrefix("Finder could not empty the Trash")
                  && !CleanCopy.outcome(failed, emptiesTrash: true).contains("move"), "the Trash row failed to empty, not to move")
        try check(CleanCopy.trashRows(categories()) == ["trash-row"], "result rows find the Trash row by its route")
        let report = T.removal([.deleted, failed, .skipped(reason: .safetyCheckUnavailable, detail: detail), .skipped(reason: .safetyCheckUnavailable, detail: detail)])
        let result = HeroFigures.CleanResult(report, frees: true)
        try check(result.openingTab == .failed && result.outcomes.first { $0.outcome == .skipped }?.count == 2,
                  "the result opens on the failed emptying and counts the moves it held back")
    }

    private static func outcomeMapping() throws {
        let cases: [(FfiRemovalOutcome, CleanOutcome)] = [
            (.deleted, .freed), (.trashEmptied, .freed), (.pruned(bytesFreed: 1), .freed), (.movedToTrash, .moved),
            (.removalRequested, .requested), (.failed(reason: .toolFailed, detail: "", sourceStillPresent: true), .failed),
            (.skipped(reason: .missing, detail: nil), .skipped), (.notAttempted, .notAttempted)]
        try check(cases.allSatisfy { CleanOutcome($0.0) == $0.1 }, "every Rust outcome has its Clean outcome")
        try check(CleanOutcome.allCases.filter(\.isDone) == [.freed, .moved, .requested], "done means freed, moved or requested")
        let pruned = FfiRemovalResult(candidateId: "u", categoryId: "uv", path: "/u", sizeBytes: 900, outcome: .pruned(bytesFreed: 300))
        try check(pruned.shownBytes == 300, "a pruned row shows what its tool freed, not the cache's size")
        let requested = HeroFigures.CleanResult(T.removal([.removalRequested]), frees: true)
        try check(requested.leadsWithRequested && !requested.leadsWithFreed && requested.leadBytes == 1 && requested.notDoneCount == 0,
                  "a run that only requested runtimes leads with what it requested, never with \"freed\"")
        let freedToo = HeroFigures.CleanResult(T.removal([.deleted, .removalRequested]), frees: true)
        try check(freedToo.leadsWithFreed && !freedToo.leadsWithRequested, "anything freed still leads with freed")
    }

    private static func newRowsCopy() throws {
        try check(CleanCopy.reportOnly(.xcodeNotInstalled).contains("System Settings") && !CleanCopy.reportOnly(.needsAdministrator).isEmpty,
                  "the new report-only reasons")
        try check(CleanCopy.storageSettingsURL.absoluteString == "x-apple.systempreferences:com.apple.settings.Storage",
                  "the Storage button opens General › Storage")
        try check(CleanCopy.evidence(runtimeEvidence) == "iOS 26.0.1 (23A8464)"
                  && CleanCopy.runtimeName(identifier: "com.apple.CoreSimulator.SimRuntime.watchOS-12-0", version: "12.0", build: "23R352")
                    == "watchOS 12.0 (23R352)"
                  && CleanCopy.runtimeName(identifier: "custom-runtime", version: "1.0", build: "") == "custom-runtime 1.0",
                  "a runtime reads by platform, version and build; an unknown identifier is shown whole")
        let all = categories()
        try check(CleanCopy.runtimeNames(all) == ["runtime": "iOS 26.0.1 (23A8464)"], "result rows find runtime names by candidate ID")
        let row = CleanReviewPresentation.sections(all.filter { $0.id == "simulator-runtimes" }).first?.blocks.first?.rows.first
        try check(row?.name == "iOS 26.0.1 (23A8464)" && row?.parentPath == CleanCopy.runtimeKind && row?.name.contains("<") == false,
                  "the review never shows the placeholder path")
        try check(CleanCopy.groupTitle(.buildOutput) == "Project build output"
                  && CleanCopy.groupNote(.rebuilt, mode: .permanent, idleDays: 7).hasPrefix("Deleted for good")
                  && CleanCopy.groupNote(.buildOutput, mode: .trash, idleDays: 7).hasPrefix("Moved to the Trash")
                  && CleanCopy.groupNote(.yourFiles, mode: .permanent, idleDays: 7) == "Moved to the Trash; only ticked by you."
                  && CleanCopy.groupNote(.buildOutput, mode: .permanent, idleDays: 7).contains("those you worked on in the last 7 days rebuild"),
                  "section copy follows the mode and says what a scan ticks")
        let refused = T.category("node-modules", candidates: [T.candidate("n")], refused: [FfiRefusedPath(
            path: "/d/p/node_modules", reason: "git could not tell whether it holds tracked files (xcrun: error: invalid path (/x))")])
        try check(CleanCopy.refusedRow(refused) == "1 path never offered: git could not tell whether it holds tracked files."
                  && CleanCopy.refused(refused)?.contains("xcrun") == true, "the row keeps git's reason short; the popover has it whole")
        try check(CleanCopy.route(all.first { $0.id == "trash" }!, permanent: true) == "Emptied for good"
                  && CleanCopy.route(all[0], permanent: false) == "Moved to the Trash", "the review names each category's route")
        let trashCopy = FfiPreview(previewId: "p", items: [], excluded: [], bytesSelected: 1, expiresInSeconds: 900)
        try check(CleanCopy.runSummary(trashCopy).hasSuffix("to Trash"), "a Trash-only marker keeps its wording")
    }

    /// FR4: unreadable entries and shared blocks together establish neither bound.
    private static func sizeWording() throws {
        let upper = T.candidate("u", size: 5_000_000, upperBound: true)
        let both = FfiCleanCandidate(id: "b", path: "/b", sizeBytes: 5_000_000, unreadableEntries: 2, risk: .safe, evidence: [], sizeIsUpperBound: true)
        try check(CleanCopy.size(T.category("uv", candidates: [upper])).hasPrefix("up to ")
                  && CleanCopy.size(T.category("x", candidates: [both])).hasPrefix("about "), "combined uncertainty has no asserted bound")
        try check(ReviewSize(upper) == .upTo(5_000_000) && ReviewSize(both) == .incompleteEstimate(5_000_000)
                  && CleanCopy.reviewSize(.upTo(5_000_000)).hasPrefix("up to ") && ReviewSize(upper).bucket == .measured,
                  "review sizes follow the same rule")
        let explanation = CleanCopy.sizeExplanation(ReviewSize(both)) ?? ""
        try check(explanation.contains("could not be read") && explanation.contains("shared blocks")
                  && explanation.contains("not an upper or lower bound"), "both causes are explained")
    }

    /// Selection and preview, not category-level unreadability, decide which amounts are partial.
    private static func selectedUncertaintyFollowsAuthorization() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        let partial = FfiCleanCandidate(id: "partial", path: "/p", sizeBytes: 5_000_000, unreadableEntries: 2,
                                        risk: .review, evidence: [.notGitRepo])
        await engine.useCategories([T.category("logs", candidates: [T.candidate("whole", size: 3_000_000, path: "/w"), partial,
                                                                    T.candidate("upper", risk: .review, size: 7_000_000, path: "/s", evidence: [.notGitRepo], upperBound: true)],
                                                    section: .buildOutput)])
        await clean.scan()?.value
        _ = try await previewed(clean)
        try check(clean.selection == ["whole"] && clean.selectionSplit.uncertainty == CleanSizeUncertainty(),
                  "unselected partial and upper-bound items do not qualify a complete selection")
        clean.toggle(candidate: "partial")
        func joined(_ text: String) -> String { text.replacingOccurrences(of: " ", with: "\u{00A0}") }
        let eight = CleanCopy.bytes(8_000_000)
        try check(CleanCopy.splitLine(clean.selectionSplit) == "Frees \(eight)+", "the pre-preview subtotal keeps incomplete measurement: \(CleanCopy.splitLine(clean.selectionSplit))")
        let partialPreview = try await previewed(clean)
        let partialSplit = clean.selectionSplit
        let partialCopy = clean.requestMove()
        try check(CleanCopy.previewSummary(partialPreview, uncertainty: partialSplit.uncertainty)
                  == "\(CleanCopy.items(partialPreview.items.count)) · \(CleanCopy.bytes(partialPreview.bytesSelected))+ selected"
                  && partialCopy?.title == "Clean \(joined(eight))+?" && partialCopy?.message == "\(CleanCopy.rebuildsAgain) \(joined(eight))+ can’t be put back.",
                  "preview and final confirmation keep the selected lower bound: \(partialCopy?.title ?? "") \(partialCopy?.message ?? "")")
        clean.toggle(candidate: "upper")
        _ = try await previewed(clean)
        let both = clean.selectionSplit
        let combined = clean.requestMove()
        let fifteen = CleanCopy.bytes(15_000_000)
        try check(CleanCopy.amount(both.total, uncertainty: both.uncertainty) == "about \(fifteen)"
                  && CleanCopy.spokenAmount(both.total, uncertainty: both.uncertainty) == "incomplete estimate \(fifteen)"
                  && CleanCopy.splitLine(both) == "Frees about \(fifteen)"
                  && combined?.title == "Clean about\u{00A0}\(joined(fifteen))?"
                  && combined?.message.contains(CleanCopy.combinedSizeExplanation) == false,
                  "combined uncertainty is not converted into an unsupported bound: \(CleanCopy.splitLine(both)) \(combined?.title ?? "")")
        try check(clean.heroFigures.sections.first?.selectedUncertainty == both.uncertainty,
                  "the selected section subtotal keeps both causes too")

        let parent = FfiCleanCandidate(id: "parent", path: "/p", sizeBytes: 5_000_000, unreadableEntries: 2, risk: .safe, evidence: [])
        await engine.useCategories([T.category("logs", candidates: [T.candidate("whole", path: "/w"), parent]),
                                    T.category("review", risk: .review, candidates: [T.candidate("child", risk: .review, path: "/p/c")], comesBack: .trashOnly)])
        await clean.scan()?.value
        clean.toggle(candidate: "parent")
        let excluding = try await previewed(clean)
        try check(excluding.excluded.contains { $0.candidateId == "parent" && $0.blocksReview }
                  && clean.selectionSplit.uncertainty == CleanSizeUncertainty(),
                  "an excluded unreadable parent cannot contaminate the authorized preview")
    }

    private static func uncertaintyStaysWithItsRoute() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        let partial = FfiCleanCandidate(id: "trash", path: "/t", sizeBytes: 5_000_000, unreadableEntries: 2, risk: .review, evidence: [])
        await engine.useCategories([
            T.category("admin", desktop: .deleteAsAdministrator, candidates: [T.candidate("a", size: 3_000_000, path: "/a")], needsAdmin: true),
            T.category("downloads", risk: .review, candidates: [partial], comesBack: .trashOnly),
            T.category("simulator-runtimes", risk: .review, desktop: .requestRemoval,
                       candidates: [T.candidate("r", risk: .review, size: 7_000_000, path: "<runtime>", upperBound: true)], comesBack: .redownload)])
        await clean.scan()?.value
        if !clean.selection.contains("a") { clean.toggle(candidate: "a") }
        clean.toggle(candidate: "trash")
        if !clean.selection.contains("r") { clean.toggle(candidate: "r") }
        for _ in 0..<2 {
            let split = clean.selectionSplit
            try check(split.freeUncertainty == CleanSizeUncertainty() && split.adminUncertainty == CleanSizeUncertainty()
                      && split.trashUncertainty == CleanSizeUncertainty(unreadable: true)
                      && split.requestedUncertainty == CleanSizeUncertainty(upperBound: true),
                      "free/admin, Trash and requested-removal uncertainty stay independent before and after preview")
            let parts = CleanCopy.splitParts(split)
            try check(parts.first { $0.label == "Frees" }?.value == CleanCopy.bytes(3_000_000)
                      && parts.first { $0.label == "To the Trash" }?.value == CleanCopy.bytes(5_000_000) + "+"
                      && parts.first { $0.label == "Removal requested" }?.value == "up to " + CleanCopy.bytes(7_000_000),
                      "only affected action subtotals receive a qualifier")
            _ = try await previewed(clean)
        }
        let confirmation = clean.requestMove()
        func joined(_ text: String) -> String { text.replacingOccurrences(of: " ", with: "\u{00A0}") }
        let expected = ["\(joined(CleanCopy.bytes(3_000_000))) can’t be put back.", "\(joined(CleanCopy.bytes(5_000_000)))+ goes to the Trash.",
                        "macOS removes up\u{00A0}to\u{00A0}\(joined(CleanCopy.bytes(7_000_000))) of simulator runtimes in the background.", CleanCopy.passwordPrompt,
                        "You install these again yourself: simulator runtimes (Xcode Settings)."]
        try check(confirmation?.message == expected.joined(separator: " ")
                  && confirmation?.title == "Clean \(joined(CleanCopy.bytes(3_000_000)))?",
                  "confirmation uses each route's own mark; FG1: its title names only what is deleted for good: \(confirmation?.title ?? "")")
        let combinedCopy = confirmation?.message ?? ""
        try check(!combinedCopy.contains("could not be read") && !combinedCopy.contains("the volume could not identify shared blocks")
                  && CleanCopy.selectionRules.contains("can reflect shared blocks or a tool/runtime estimate"),
                  "the confirmation keeps to the marks; the hero's ⓘ explains them without claiming an unobserved shared-block failure")
    }

    private static func finderConsentFollowsRoutes() async throws {
        let (clean, _, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        _ = try await previewed(clean)
        try check(!clean.previewUsesFinder, "permanent-only review has no Finder consent note")
        clean.toggle(candidate: "dl")
        _ = try await previewed(clean)
        try check(!clean.previewUsesFinder && !clean.previewEmptiesTrash, "RM3: moves go through NSFileManager, so a mixed review asks nothing of Finder")
        clean.toggle(candidate: "dl")
        clean.toggle(candidate: "trash-row")
        _ = try await previewed(clean)
        try check(clean.previewUsesFinder && clean.previewEmptiesTrash, "emptying Trash needs Finder even though it is permanent")
        let trashOnly = PermissionCopy.finderConsent(blocked: false, removesForGood: false, emptiesTrash: false)
        let mixed = PermissionCopy.finderConsent(blocked: true, removesForGood: true, emptiesTrash: true)
        try check(trashOnly.contains("until it is emptied") && mixed.contains("earlier successful removals are not undone")
                  && !mixed.contains("nothing is deleted"), "consent explains recovery for the reviewed routes")
        let report = T.removal([.deleted, .failed(reason: .automationDenied, detail: "denied", sourceStillPresent: true), .notAttempted],
                               stopped: .automationDenied)
        try check(report.deletedCount == 1 && CleanCopy.resultStoppedLine(report)?.contains("not undone") == true
                  && CleanCopy.resultSummary(report).contains("Freed"), "Finder denial keeps earlier deletion and its result visible")
        let guide = PermissionCopy.finderFacts.joined(separator: " ")
        try check(!guide.contains("never deletes permanently") && guide.contains("pruning") && guide.contains("runtime removal"),
                  "the independent guide no longer makes a blanket recovery promise")
    }
}
