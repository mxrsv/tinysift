import Foundation

/// Get apps and Updates against a fake engine. `brew` is never run and nothing is installed or updated: the fake answers
/// from a script, and the in-flight markers go to a throwaway directory.
@MainActor enum CaskTests {
    static func run() async throws {
        try await nothingRunsUntilAsked()
        try await missingHomebrewHasNoLists()
        try await listFailuresAreStatesWithRetry()
        try await installReviewRunsNothing()
        try await administratorInstallIsRefused()
        try await refusalsKeepTheCoresWords()
        try await expiredPreviewNeverRuns()
        try await previewIsSingleUse()
        try await oneMutationAtATime()
        try await stagesArriveInOrder()
        try await progressNamesTheCask()
        try await cancelStopsTheRun()
        try await failuresNameTheRecovery()
        try await unknownOutcomeIsPreservedAndNotRetried()
        try await runningAppsStartUnticked()
        try await reviewAgainKeepsTheTicks()
        try await rowsFollowTheCurrentCask()
        try await staleHomebrewRecordIsNotReviewable()
        try installedBundleIsWhatTheMacReallyHas()
        try await missingAppStartsUntickedButStillRuns()
        try await updateRunsTheTickedTokensOnce()
        try await latePreviewAfterCloseIsDropped()
        try await interruptedRunIsReportedOnRelaunch()
        try copyIsHonest()
        print("PASS: 24 cask checks (Review Again keeps the ticks, nothing runs until asked, no Homebrew, list failures, review runs nothing, administrator refused, core refusals, expiry, single-use preview, one mutation at a time, stage order, current cask, cancel, failures with recovery, unknown outcome, running apps unticked, rows follow the current cask, stale Homebrew record, installed bundle predicate, missing app unticked but runnable, ticked tokens once, late preview, interrupted relaunch, copy)")
    }

    private static func nothingRunsUntilAsked() async throws {
        let (state, engine, _, cleanup) = make()
        defer { cleanup() }
        await Task.yield()
        let first = await engine.calls
        try check(first.isEmpty && state.homebrew == nil && state.catalogue == .idle && state.flow == .idle, "a new state has asked nothing")
        await state.loadCatalogueIfNeeded()?.value
        try check(state.apps.map(\.id) == ["ghostty", "zed", "cursor", "iterm2"] && state.homebrew == .present, "the catalogue loads")
        try check(state.loadCatalogueIfNeeded() == nil, "the screen loads the catalogue only once by itself")
        await state.loadOutdatedIfNeeded()?.value
        try check(state.updates.map(\.id) == ["ghostty", "zed", "cursor"], "the updates load")
        let calls = await engine.calls
        try check(calls == ["homebrew", "catalogue", "homebrew", "outdated"], "loading never previews or runs: \(calls)")
    }

    private static func missingHomebrewHasNoLists() async throws {
        let (state, engine, _, cleanup) = make()
        defer { cleanup() }
        await engine.useStatus(.missing)
        await state.loadCatalogue()?.value
        try check(state.homebrew == .missing && state.catalogue == .idle && state.catalogue.items.isEmpty, "no Homebrew: no list, and a state to say so")
        await state.loadOutdated()?.value
        try check(state.outdated == .idle, "no Homebrew: no updates either")
        try check(state.loadCatalogueIfNeeded() == nil && state.loadOutdatedIfNeeded() == nil, "nothing polls while Homebrew is missing")
        let calls = await engine.calls
        try check(!calls.contains("catalogue") && !calls.contains("outdated"), "the lists were never asked for")
        await engine.useStatus(.present)
        await state.loadCatalogue()?.value
        try check(state.homebrew == .present && state.apps.count == 4, "Check Again finds Homebrew and loads")
    }

    private static func listFailuresAreStatesWithRetry() async throws {
        let (state, engine, _, cleanup) = make()
        defer { cleanup() }
        await engine.failList(with: CaskEngineError.busy)
        await state.loadCatalogue()?.value
        guard case .failed(let busy) = state.catalogue else { throw failure("a busy catalogue is a failed state") }
        try check(busy.contains("Another operation") && state.apps.isEmpty, "busy is a state with a reason, never an empty list")
        await engine.failList(with: NSError(domain: "bridge", code: 1, userInfo: [NSLocalizedDescriptionKey: "no route"]))
        await state.loadOutdated()?.value
        guard case .failed(let text) = state.outdated else { throw failure("a failed update list") }
        try check(text == "Nothing was changed. no route", "a read failure says that nothing changed and why; the stage's title says what")
        await engine.failList(with: nil)
        await state.loadCatalogue()?.value
        try check(state.apps.count == 4, "Retry loads")
    }

    private static func installReviewRunsNothing() async throws {
        let (state, engine, _, cleanup) = await ready()
        defer { cleanup() }
        let zed = app("zed")
        try check(state.openInstall(app("iterm2")) == nil && state.flow == .idle, "an app the Mac already has cannot be reviewed")
        try check(state.openInstall(CaskApp(id: "nope", name: "Nope", blurb: "", group: .more, availability: .available)) == nil,
                  "an app outside the catalogue cannot be reviewed")
        await state.openInstall(zed)?.value
        try check(state.flow == .reviewing(.install(zed)) && state.installApp == zed, "the sheet opens for the app")
        try check(state.installPreview?.command == "brew install --cask zed" && state.installPreview?.version == "1.2.0"
                  && state.installPreview?.downloadHost == "github.com" && state.expiresAt != nil && state.canInstall,
                  "the preview names the command, the version and the host")
        try check(state.openInstall(app("ghostty")) == nil && state.openUpdate(["ghostty"]) == nil, "one review at a time")
        try check(state.loadCatalogue() == nil && state.loadOutdated() == nil, "no list is read while a sheet is open")
        state.close()
        try check(state.flow == .idle && state.installPreview == nil && state.expiresAt == nil, "Cancel closes the review and keeps nothing")
        let executed = await engine.executeCount
        try check(executed == 0, "a review runs nothing")
    }

    private static func administratorInstallIsRefused() async throws {
        let (state, engine, _, cleanup) = await ready()
        defer { cleanup() }
        await engine.requireAdministrator()
        await state.openInstall(app("zed"))?.value
        try check(!state.canInstall && state.installBlockedReason?.contains("administrator password") == true
                  && state.installBlockedReason?.contains("brew install --cask zed") == true,
                  "an install that needs a password is blocked and says what to do instead")
        try check(state.install() == nil && state.message?.text == state.installBlockedReason, "the forward button explains instead of running")
        let executed = await engine.executeCount
        try check(executed == 0, "a non-interactive brew would hang on sudo, so it is never called")
    }

    private static func refusalsKeepTheCoresWords() async throws {
        let (state, engine, _, cleanup) = await ready()
        defer { cleanup() }
        let manual = CaskRefusal(problem: "zed only comes with an installer to open by hand.", recovery: "Run the command in Terminal to see where Homebrew keeps the installer.")
        await engine.refuseInstall(with: manual)
        await state.openInstall(app("zed"))?.value
        try check(state.installPreview?.refusal == manual && state.installPreview?.needsAdministrator == false && !state.canInstall,
                  "a refused install is blocked, and the preview keeps the core's refusal")
        try check(state.installBlockedReason == "zed only comes with an installer to open by hand. Run the command in Terminal to see where Homebrew keeps the installer.",
                  "the reason is the core's problem and recovery, word for word")
        try check(state.install() == nil && state.message?.text == state.installBlockedReason, "the forward button explains instead of running")
        state.close()

        // The password case keeps Swift's words even when the core also sends its own.
        await engine.requireAdministrator()
        await state.openInstall(app("zed"))?.value
        try check(state.installBlockedReason?.contains("administrator password") == true && state.installBlockedReason?.contains("brew install --cask zed") == true,
                  "the administrator refusal says what to run in Terminal instead")
        state.close()

        // A refused update starts unticked like a running one, and ticking it explains instead of looping through a refusal.
        let admin = CaskRefusal(problem: "This app's installer asks for an administrator password, which TinySift cannot give Homebrew.", recovery: "Run the command in Terminal.")
        await engine.useUpdates([CaskUpdate(id: "ghostty", name: "Ghostty", from: "1.1.0", to: "1.2.0", isRunning: false, refusal: admin),
                                 CaskTests.updates()[2]])
        await state.loadOutdated()?.value
        await state.openUpdate(["ghostty", "cursor"])?.value
        try check(state.selection == ["cursor"] && state.canUpdate, "an update the core would refuse starts unticked")
        state.toggle("ghostty")
        try check(!state.canUpdate && state.updateBlockedReason == "Ghostty: This app's installer asks for an administrator password, which TinySift cannot give Homebrew. Run the command in Terminal.",
                  "ticking it names the app and the core's words")
        try check(state.update() == nil, "the forward button explains instead of running")
        let executed = await engine.executeCount
        try check(executed == 0, "a refused app is never sent to brew")
    }

    private static func expiredPreviewNeverRuns() async throws {
        var clock = Date(timeIntervalSince1970: 1_000)
        let (state, engine, _, cleanup) = await ready(now: { clock })
        defer { cleanup() }
        await state.openInstall(app("zed"))?.value
        try check(state.expiresAt == Date(timeIntervalSince1970: 1_900), "expiry counts from the request")
        clock = Date(timeIntervalSince1970: 1_899)
        try check(state.canInstall, "still valid one second before")
        clock = Date(timeIntervalSince1970: 1_900)
        try check(state.install() == nil && state.installPreview == nil && state.message?.text == CaskStateCopy.expired(after: 900)
                  && state.message?.text.contains("15 minutes") == true && state.recovery == .reviewAgain && !state.canInstall,
                  "an expired review asks for a new one")
        await state.reviewAgain()?.value
        try check(state.installPreview?.previewId == "ip2" && state.message == nil && state.expiresAt == Date(timeIntervalSince1970: 2_800),
                  "Review Again asks for a fresh preview and clears the message")
        clock = Date(timeIntervalSince1970: 2_800)
        try check(state.install() == nil, "the fresh preview expires too")
        let executed = await engine.executeCount
        try check(executed == 0, "an expired review never runs")
    }

    private static func previewIsSingleUse() async throws {
        let (state, engine, marker, cleanup) = await ready()
        defer { cleanup() }
        await state.openInstall(app("zed"))?.value
        let task = state.install()
        try check(state.install() == nil && state.flow == .executing(.install(app("zed")), .working), "a second tap while it runs does nothing")
        await task?.value
        try check(state.report == CaskRunReport(done: ["zed"], failed: [], skipped: []) && state.install() == nil && state.reviewAgain() == nil,
                  "a finished run cannot run or review again")
        var runs = await engine.executions
        try check(runs == [.init(previewId: "ip1", tokens: ["zed"])], "one run with the preview's cask")
        let during = await engine.markersDuringExecute
        try check(during == ["Install “Zed” with Homebrew"], "the durable marker names the app during the run")
        try check(marker.pending.isEmpty && !state.actions.isRunning, "the guard and the marker are released")
        await state.close()?.value
        let calls = await engine.calls
        try check(calls.last == "catalogue" && state.flow == .idle, "Done reads the catalogue again")

        // Refused after the preview was spent: a fresh preview replaces it and the old id never runs again.
        await engine.failExecute(with: CaskEngineError.previewInvalid)
        await state.openInstall(app("ghostty"))?.value
        let first = state.installPreview?.previewId
        await state.install()?.value
        try await waitFor { state.installPreview != nil && state.installPreview?.previewId != first }
        try check(state.flow == .reviewing(.install(app("ghostty"))) && state.message?.text.contains("no longer valid") == true,
                  "a spent preview comes back to the review with the reason")
        await engine.failExecute(with: nil)
        await state.install()?.value
        runs = await engine.executions
        try check(runs.count == 3 && Set(runs.map(\.previewId)).count == 3 && runs[2].previewId == "ip3" && runs[2].tokens == ["ghostty"],
                  "every run used a different preview")

        // Refused before the core spent it: the preview stays.
        await state.close()?.value
        await engine.failExecute(with: CaskEngineError.busy)
        await state.openInstall(app("cursor"))?.value
        let kept = state.installPreview?.previewId
        let before = await engine.previewCount
        await state.install()?.value
        let after = await engine.previewCount
        try check(state.installPreview?.previewId == kept && before == after && state.canInstall && state.message?.text == CaskStateCopy.busy,
                  "a busy refusal keeps the unspent preview and offers the button again")
    }

    private static func oneMutationAtATime() async throws {
        let (state, engine, _, cleanup) = await reviewing("zed")
        defer { cleanup() }
        let other = UUID()
        try check(state.actions.beginTracked(other, summary: "Quit “Mail”"), "another mutation claims the guard")
        try check(!state.canInstall && state.install() == nil && state.message?.text.contains("Another operation") == true,
                  "an install waits for it, with the reason")
        var executed = await engine.executeCount
        try check(executed == 0 && state.flow == .reviewing(.install(app("zed"))), "nothing ran, and the review stays open")
        state.actions.endTracked(other)
        state.actions.dismissNotice()
        await engine.holdExecute()
        let task = state.install()
        try await waitFor { await engine.heldCount == 1 }
        try check(state.actions.isRunning && !state.actions.beginTracked(UUID(), summary: "Move 2 items to Trash"),
                  "Clean, Uninstall or Quit cannot start during an install")
        try check(state.openUpdate(["ghostty"]) == nil && state.openInstall(app("ghostty")) == nil && state.loadOutdated() == nil && state.close() == nil,
                  "no second sheet, no list read, and no closing mid-run")
        await engine.release(report: CaskRunReport(done: ["zed"], failed: [], skipped: []))
        await task?.value
        try check(!state.actions.isRunning && state.flow == .finished(.install(app("zed")), CaskRunReport(done: ["zed"], failed: [], skipped: [])),
                  "the guard is released after the run")
        await state.close()?.value
        await state.openUpdate(["ghostty"])?.value
        try check(state.flow == .reviewing(.updates(["ghostty"])), "an update can start once the install is done")
        executed = await engine.executeCount
        try check(executed == 1, "only the install ran")
    }

    private static func stagesArriveInOrder() async throws {
        let (state, engine, _, cleanup) = await reviewing("zed")
        defer { cleanup() }
        await engine.holdExecute()
        let task = state.install()
        try await waitFor { await engine.heldCount == 1 }
        try check(state.stage == .working && state.isExecuting, "a run starts with the generic stage, never a percent")
        await engine.emit(.downloading)
        try await waitFor { state.stage == .downloading }
        // A burst that ends on a stage seen nowhere else: a stage delivered late would overwrite it.
        for _ in 0..<25 {
            await engine.emit(.working)
            await engine.emit(.downloading)
        }
        await engine.emit(.installing)
        try await waitFor { state.stage == .installing }
        for _ in 0..<10 { await Task.yield() }
        try check(state.stage == .installing, "stages reach the screen in the order they were sent")
        await engine.release(report: CaskRunReport(done: ["zed"], failed: [], skipped: []))
        await task?.value
        await engine.emit(.downloading)
        for _ in 0..<10 { await Task.yield() }
        try check(state.stage == nil && state.report?.done == ["zed"], "a stage that arrives after the run ended changes nothing")
    }

    private static func progressNamesTheCask() async throws {
        let (state, engine, _, cleanup) = await ready()
        defer { cleanup() }
        await state.openUpdate(["ghostty", "cursor"])?.value
        await engine.holdExecute()
        let task = state.update()
        try await waitFor { await engine.heldCount == 1 }
        try check(state.currentToken == nil && state.stage == .working, "no cask is named before the first report")
        await engine.emit(.downloading, token: "ghostty")
        try await waitFor { state.currentToken == "ghostty" }
        try check(state.flow == .executing(.updates(["ghostty", "cursor"]), .downloading), "the flow keeps the subject and the stage")
        await engine.emit(.installing, token: "ghostty")
        await engine.emit(.downloading, token: "cursor")
        try await waitFor { state.currentToken == "cursor" }
        try check(state.stage == .downloading, "a batch moves to the next cask, one at a time")
        await engine.release(report: CaskRunReport(done: ["ghostty", "cursor"], failed: [], skipped: []))
        await task?.value
        try check(state.currentToken == nil && state.report?.done == ["ghostty", "cursor"], "the cask is cleared when the run ends")
        await engine.emit(.installing, token: "cursor")
        for _ in 0..<10 { await Task.yield() }
        try check(state.currentToken == nil, "a report that arrives after the run ended names nothing")

        // A stop clears it too.
        await state.close()?.value
        await state.openUpdate(["ghostty"])?.value
        await engine.holdExecute()
        let stopped = state.update()
        try await waitFor { await engine.heldCount == 1 }
        await engine.emit(.downloading, token: "ghostty")
        try await waitFor { state.currentToken == "ghostty" }
        state.cancel()
        await stopped?.value
        try check(state.currentToken == nil && state.report?.failed.map(\.token) == ["ghostty"], "a stopped run names no cask")
    }

    private static func cancelStopsTheRun() async throws {
        let (state, engine, marker, cleanup) = await reviewing("zed")
        defer { cleanup() }
        state.cancel()
        try check(state.flow != .idle && !state.isExecuting, "Cancel with no run does nothing")
        await engine.holdExecute()
        let task = state.install()
        try await waitFor { await engine.heldCount == 1 }
        state.cancel()
        await task?.value
        let cancelled = await engine.cancelled
        try check(cancelled, "Cancel cancels the engine's task")
        guard let report = state.report, report.done.isEmpty else { throw failure("a stopped run is finished, not done") }
        try check(report.failed.map(\.token) == ["zed"] && report.failed[0].problem.contains("Stopped")
                  && report.failed[0].recovery.contains("Check Get apps"), "a stopped install names the problem and how to find out")
        try check(!state.actions.isRunning && marker.pending.isEmpty && state.actions.notice == nil, "the guard and marker are released; a stop is not an unknown outcome")
        await state.close()?.value
        try check(state.flow == .idle, "the sheet closes after a stop")

        // A stopped update batch lists every token it was asked to run.
        await state.openUpdate(["ghostty", "cursor"])?.value
        await engine.holdExecute()
        let batch = state.update()
        try await waitFor { await engine.heldCount == 1 }
        try check(!state.stopping, "a run starts without Stopping")
        state.cancel()
        try check(state.stopping && CaskStateCopy.stopping("Ghostty", stage: .installing) == "Stopping after Ghostty…"
                  && CaskStateCopy.stopping("Ghostty", stage: .downloading) == "Stopping…",
                  "Stop says the app on hand finishes first (status-display SR5)")
        await batch?.value
        try check(!state.stopping, "the finished run is no longer stopping")
        try check(state.report?.failed.map(\.token) == ["ghostty", "cursor"] && state.report?.failed[0].recovery.contains("Check Updates") == true,
                  "a stopped update says which apps and where to look")
    }

    private static func failuresNameTheRecovery() async throws {
        let (state, engine, _, cleanup) = await reviewing("zed")
        defer { cleanup() }
        let failed = CaskRunReport.Failure(token: "zed", problem: "Homebrew could not download Zed.", recovery: "Check your connection, then install it again.")
        await engine.useReport(CaskRunReport(done: [], failed: [failed], skipped: []))
        await state.install()?.value
        try check(state.report?.failed == [failed] && state.report?.done.isEmpty == true && !state.actions.isRunning && state.actions.notice == nil,
                  "a failed install keeps the core's problem and recovery, and is not an unknown outcome")
        await state.close()?.value

        await engine.useReport(CaskRunReport(done: ["ghostty"], failed: [failed], skipped: ["cursor"]))
        await state.openUpdate(["ghostty", "zed", "cursor"])?.value
        await state.update()?.value
        try check(state.report == CaskRunReport(done: ["ghostty"], failed: [failed], skipped: ["cursor"]), "a partial update keeps done, failed and skipped apart")
        await state.close()?.value

        // Refused before anything ran: back to the review with the core's own words, and a fresh preview.
        await engine.failExecute(with: CaskEngineError.refused(problem: "Homebrew is not responding.", recovery: "Run `brew doctor` in Terminal, then review again."))
        await state.openInstall(app("zed"))?.value
        let spent = state.installPreview?.previewId
        await state.install()?.value
        try await waitFor { state.installPreview != nil && state.installPreview?.previewId != spent }
        try check(state.flow == .reviewing(.install(app("zed"))) && state.message?.text == "Homebrew is not responding. Run `brew doctor` in Terminal, then review again.",
                  "a refusal names the problem and the recovery")
    }

    private static func unknownOutcomeIsPreservedAndNotRetried() async throws {
        let (state, engine, marker, cleanup) = await reviewing("zed")
        defer { cleanup() }
        await engine.panicExecute()
        await state.install()?.value
        try check(state.report?.done.isEmpty == true && state.report?.failed.first?.problem.contains("could not confirm") == true
                  && state.report?.failed.first?.recovery.contains("nothing is repeated") == true, "the sheet says the result is unknown")
        try check(state.actions.notice?.tone == .unknown && state.actions.notice?.text.contains("Zed") == true, "the shared unknown notice outlives the sheet")
        state.close()
        try check(state.actions.notice?.tone == .unknown && state.install() == nil, "closing keeps the notice and nothing runs again")
        let executed = await engine.executeCount
        try check(executed == 1 && marker.pending.isEmpty, "never retried; the marker is cleared once the call returned")
    }

    /// Review Again on a review still on screen starts from the person's ticks: what they unticked stays unticked, and the app they
    /// ticked while it ran is ticked once it has quit (code review, 2026-11-25). A first review still ticks every app that may start.
    private static func reviewAgainKeepsTheTicks() async throws {
        let (state, engine, _, cleanup) = await ready()
        defer { cleanup() }
        await state.openUpdate(["ghostty", "zed", "cursor"])?.value
        state.toggle("cursor")
        state.toggle("zed")
        try check(state.selection == ["ghostty", "zed"] && state.updateBlockedByRunning, "Cursor unticked, Zed ticked while it runs: blocked")
        await engine.useUpdates(updates().map { CaskUpdate(id: $0.id, name: $0.name, from: $0.from, to: $0.to, isRunning: false) })
        await state.reviewAgain()?.value
        try check(state.selection == ["ghostty", "zed"] && state.canUpdate && !state.updateBlockedByRunning,
                  "the fresh review keeps the ticks, Cursor still unticked: \(state.selection.sorted())")
        // An app whose bundle is gone starts unticked but may be ticked: a tick the person gave it survives too.
        state.toggle("cursor")
        await engine.useUpdates(updates().map { CaskUpdate(id: $0.id, name: $0.name, from: $0.from, to: $0.to, isRunning: false, appMissing: $0.id == "cursor") })
        await state.reviewAgain()?.value
        try check(state.selection == ["ghostty", "zed", "cursor"], "a tick on an app with no bundle is kept: \(state.selection.sorted())")
        state.close()
        await state.openUpdate(["ghostty", "zed", "cursor"])?.value
        try check(state.selection == ["ghostty", "zed"], "a first review ticks every app that may start, the one with no bundle left unticked")
    }

    private static func runningAppsStartUnticked() async throws {
        let (state, engine, _, cleanup) = await ready()
        defer { cleanup() }
        try check(state.openUpdate([]) == nil && state.openUpdate(["ghostty", "not-listed"]) == nil, "only listed tokens can be reviewed")
        await state.openUpdate(["ghostty", "zed", "cursor"])?.value
        try check(state.updatePreview?.updates.map(\.id) == ["ghostty", "zed", "cursor"] && state.selection == ["ghostty", "cursor"] && state.canUpdate,
                  "a running app starts unticked")
        state.toggle("zed")
        try check(state.selection == ["ghostty", "cursor", "zed"] && state.updateBlockedReason?.contains("Quit Zed first") == true && !state.canUpdate,
                  "ticking a running app blocks the update and says to quit it first")
        try check(state.update() == nil && state.message?.text.contains("Quit Zed first") == true, "the forward button explains instead of running")
        state.toggle("zed")
        state.toggle("not-listed")
        try check(state.selection == ["ghostty", "cursor"] && state.canUpdate, "unticking restores the update; an unknown token is ignored")
        state.toggle("ghostty")
        state.toggle("cursor")
        try check(state.selection.isEmpty && !state.canUpdate && state.updateBlockedReason == CaskStateCopy.nothingTicked, "nothing ticked: nothing to run")
        try check(state.update() == nil, "an empty selection does not run")
        let executed = await engine.executeCount
        try check(executed == 0, "none of it ran anything")
    }

    /// What each Updates row shows during a run: only the cask the last progress named spins, the ones after it wait, and the ones
    /// before it only passed (progress carries no outcome, so "Updated" waits for the report).
    private static func rowsFollowTheCurrentCask() async throws {
        let queue = ["a", "b", "c"]
        func rows(_ current: String?) -> [CaskRowStatus] {
            queue.map { CaskRunRows.status(of: $0, queue: queue, current: current, stage: .downloading) }
        }
        try check(rows(nil) == [.working(.downloading), .waiting, .waiting], "before the first report the run is on the first cask")
        try check(rows("b") == [.passed, .working(.downloading), .waiting], "only the current cask shows the stage")
        try check(rows("c") == [.passed, .passed, .working(.downloading)], "every cask before it only passed")
        try check(rows("elsewhere") == [.waiting, .waiting, .waiting], "a current cask outside the run is claimed by no row")
        try check(CaskRunRows.status(of: "unticked", queue: queue, current: "a", stage: .working) == .idle, "a cask outside the run stays idle")
        try check(CaskRunRows.reached(in: [], current: nil) == nil && CaskRunRows.reached(in: queue, current: "b") == 1, "the place in the batch")

        let failed = CaskRunReport.Failure(token: "b", problem: "Homebrew could not download B.", recovery: "Check your connection.")
        let report = CaskRunReport(done: ["a"], failed: [failed], skipped: ["c"])
        try check(queue.map { CaskRunRows.status(of: $0, report: report) } == [.updated, .failed(failed), .idle],
                  "the report settles each row: updated, failed with the core's words, or left alone")

        // Fed by the state: its current token and stage drive the rows, one cask at a time.
        let (state, engine, _, cleanup) = await ready()
        defer { cleanup() }
        await state.openUpdate(["ghostty", "cursor"])?.value
        await engine.holdExecute()
        let task = state.update()
        try await waitFor { await engine.heldCount == 1 }
        let batch = ["ghostty", "cursor"]
        func shown() -> [CaskRowStatus] {
            batch.map { CaskRunRows.status(of: $0, queue: batch, current: state.currentToken, stage: state.stage ?? .working) }
        }
        try check(shown() == [.working(.working), .waiting], "a run starts on its first cask, the other waits")
        await engine.emit(.downloading, token: "ghostty")
        try await waitFor { state.currentToken == "ghostty" }
        try check(shown() == [.working(.downloading), .waiting], "the first cask downloads while the second waits")
        await engine.emit(.installing, token: "cursor")
        try await waitFor { state.currentToken == "cursor" }
        try check(shown() == [.passed, .working(.installing)], "the batch moves on: the first only passed, the second spins")
        await engine.release(report: CaskRunReport(done: ["ghostty", "cursor"], failed: [], skipped: []))
        await task?.value
    }

    /// Homebrew lists the app but its bundle is gone: it is flagged, it is not "on this Mac", and it cannot be sent to a review that
    /// the core would refuse.
    private static func staleHomebrewRecordIsNotReviewable() async throws {
        let (state, engine, _, cleanup) = make()
        defer { cleanup() }
        let stale = CaskApp(id: "zed", name: "Zed", blurb: "Code editor", group: .recommended, availability: .available, trackedByHomebrew: true)
        let installed = CaskApp(id: "iterm2", name: "iTerm2", blurb: "Terminal", group: .recommended, availability: .onThisMac, trackedByHomebrew: true)
        let fresh = CaskApp(id: "ghostty", name: "Ghostty", blurb: "Fast terminal", group: .recommended, availability: .available)
        try check(stale.hasStaleHomebrewRecord && !installed.hasStaleHomebrewRecord && !fresh.hasStaleHomebrewRecord,
                  "stale means Homebrew lists it and the Mac does not have it")
        await engine.useApps([stale, installed, fresh])
        await state.loadCatalogue()?.value
        try check(state.openInstall(stale) == nil && state.flow == .idle, "an app Homebrew still lists cannot be reviewed")
        await state.openInstall(fresh)?.value
        try check(state.flow == .reviewing(.install(fresh)), "an app with no record still can")
        let calls = await engine.calls
        try check(calls.filter { $0 == "installPreview" }.count == 1, "only the other app reached the core")
    }

    /// Launch Services lists every copy of an app it has ever seen; only a bundle under /Applications or ~/Applications that exists
    /// is one this Mac has. The first four are the stale paths found for UTM on the owner's Mac.
    private static func installedBundleIsWhatTheMacReallyHas() throws {
        let home = "/Users/alice"
        func accepts(_ path: String, exists: Bool = true) -> Bool {
            InstalledBundle.accepts(path: path, home: home, exists: { _ in exists })
        }
        try check(!accepts("/Users/alice/.Trash/UTM.app"), "a copy in the Trash is not installed")
        try check(!accepts("/Volumes/UTM/UTM.app"), "a copy on a mounted disk image is not installed")
        try check(!accepts("/opt/homebrew/Caskroom/utm/4.5.4/UTM.app") && !accepts("/usr/local/Caskroom/utm/4.5.4/UTM.app"), "Homebrew's Caskroom is not an install location")
        try check(!accepts("/tmp/UTM.app") && !accepts("/private/tmp/UTM.app"), "a temporary folder is not an install location")
        try check(accepts("/Applications/UTM.app") && accepts("/Users/alice/Applications/UTM.app"), "/Applications and ~/Applications are")
        try check(accepts("/Applications/Utilities/Terminal.app") && accepts("/Users/alice/Applications/Dev/Tool.app"), "subfolders of both roots are")
        try check(!accepts("/Applications/UTM.app", exists: false), "a path with nothing behind it is not")
        try check(!accepts("/Applications/../tmp/UTM.app") && !accepts("/Users/alice/Applications/../.Trash/UTM.app"), "dot-dot cannot climb out of a root")
        try check(!accepts("/Applications") && !accepts("/Applications/Utilities") && !accepts("/Applications/Notes.txt"), "only an .app bundle counts")
        try check(!accepts("/ApplicationsOld/UTM.app") && !accepts("/Users/alice/Applications.old/UTM.app") && !accepts("/Users/other/Applications/UTM.app"),
                  "a lookalike folder or another user's folder is not a root")
        try check(!accepts("") && !accepts("Applications/UTM.app") && !accepts("UTM.app"), "an empty or relative path is not")

        let urls = ["/Users/alice/.Trash/UTM.app", "/Volumes/UTM/UTM.app", "/Applications/UTM.app"].map { URL(fileURLWithPath: $0) }
        let found = InstalledBundle.first(of: urls, home: home, exists: { _ in true })
        try check(found?.path == "/Applications/UTM.app", "of every copy Launch Services knows, the installed one is picked")
        try check(InstalledBundle.first(of: Array(urls.prefix(2)), home: home, exists: { _ in true }) == nil, "with only stale copies there is no app")
    }

    /// An update whose app TinySift could not find starts unticked (it would install the app again), like a running app, but nothing
    /// blocks it: ticked, it runs once with the rest, and Update All with only such apps asks for a tick first.
    private static func missingAppStartsUntickedButStillRuns() async throws {
        let (state, engine, _, cleanup) = await ready()
        defer { cleanup() }
        let missing = CaskUpdate(id: "ghostty", name: "Ghostty", from: "1.1.0", to: "1.2.0", isRunning: false, appPath: "/Applications/Ghostty.app", appMissing: true)
        await engine.useUpdates([missing, CaskTests.updates()[2]])
        await state.loadOutdated()?.value
        await state.openUpdate(["ghostty", "cursor"])?.value
        try check(state.selection == ["cursor"] && state.canUpdate && state.updateBlockedReason == nil, "an app TinySift could not find starts unticked and blocks nothing")
        state.toggle("ghostty")
        try check(state.selection == ["ghostty", "cursor"] && state.canUpdate && state.updateBlockedReason == nil, "it can still be ticked")
        await state.update()?.value
        var runs = await engine.executions
        try check(runs.count == 1 && runs[0].tokens == ["ghostty", "cursor"], "ticked, it runs once with the others")
        await state.close()?.value

        // Update All with nothing but such apps: nothing is ticked until the person says so.
        await engine.useUpdates([missing])
        await state.loadOutdated()?.value
        await state.openUpdate(["ghostty"])?.value
        try check(state.selection.isEmpty && !state.canUpdate && state.updateBlockedReason == CaskStateCopy.nothingTicked, "nothing runs until it is ticked")
        state.toggle("ghostty")
        await state.update()?.value
        runs = await engine.executions
        try check(runs.count == 2 && runs[1].tokens == ["ghostty"], "ticked on purpose, it runs")
    }

    private static func updateRunsTheTickedTokensOnce() async throws {
        let (state, engine, marker, cleanup) = await ready()
        defer { cleanup() }
        await state.openUpdate(["ghostty", "zed", "cursor"])?.value
        state.toggle("cursor")
        await engine.useUpdates([CaskTests.updates()[1], CaskTests.updates()[2]])
        let task = state.update()
        try check(state.update() == nil && state.flow == .executing(.updates(["ghostty", "zed", "cursor"]), .working),
                  "a second tap while it runs does nothing")
        await task?.value
        let runs = await engine.executions
        try check(runs == [.init(previewId: "up1", tokens: ["ghostty"])], "exactly the ticked app, once, with the preview's id")
        let during = await engine.markersDuringExecute
        try check(during == ["Update 1 app with Homebrew (ghostty)"], "the durable marker names the tokens")
        try check(state.report == CaskRunReport(done: ["ghostty"], failed: [], skipped: []) && state.update() == nil && marker.pending.isEmpty && !state.actions.isRunning,
                  "the report is kept, the preview is spent and the guard released")
        await state.close()?.value
        try check(state.updates.map(\.id) == ["zed", "cursor"] && state.flow == .idle, "Done reads the updates again")
    }

    private static func latePreviewAfterCloseIsDropped() async throws {
        let (state, engine, _, cleanup) = await ready()
        defer { cleanup() }
        await engine.holdPreview()
        let task = state.openInstall(app("zed"))
        try await waitFor { await engine.heldPreviewCount == 1 }
        try check(state.previewLoading && !state.canInstall, "nothing can run while the preview loads")
        state.close()
        await engine.releasePreview()
        await task?.value
        try check(state.installPreview == nil && state.flow == .idle && !state.previewLoading && state.expiresAt == nil,
                  "a late preview cannot reopen a closed review")
        await engine.failPreview(with: CaskEngineError.previewInvalid)
        await state.openInstall(app("zed"))?.value
        try check(state.installPreview == nil && state.recovery == .listAgain && state.message?.text.contains("out of date") == true && !state.canInstall,
                  "a preview for a token the core no longer knows asks for a fresh list")
    }

    private static func interruptedRunIsReportedOnRelaunch() async throws {
        let (state, engine, marker, cleanup) = await reviewing("zed")
        defer { cleanup() }
        await engine.holdExecute()
        let task = state.install()
        try await waitFor { await engine.heldCount == 1 }
        try check(marker.pending.map(\.summary) == ["Install “Zed” with Homebrew"], "the marker is durable before the call runs")
        let relaunched = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: marker)
        try check(relaunched.notice?.tone == .unknown && relaunched.notice?.text.contains("Install “Zed”") == true,
                  "a relaunch reports the interrupted install")
        let executed = await engine.executeCount
        try check(executed == 1, "nothing is replayed at launch")
        await engine.release(report: CaskRunReport(done: ["zed"], failed: [], skipped: []))
        await task?.value
    }

    private static func copyIsHonest() throws {
        try check(CaskStateCopy.expired(after: nil) == "This review expired. Nothing was run; review again.", "no invented lifetime")
        try check(CaskStateCopy.updateSummary(["a", "b"]) == "Update 2 apps with Homebrew (a, b)", "the summary counts and names")
        try check(CaskStateCopy.quitFirst(["Zed", "Arc"]).contains("Zed, Arc"), "every running app is named")
        try check(CaskStateCopy.executeError(.previewInvalid).contains("Nothing was run"), "a refusal says nothing ran")
        let unknown = CaskStateCopy.unknownOutcome("Install “Zed” with Homebrew")
        try check(unknown.tone == .unknown && unknown.text.contains("nothing is repeated automatically"), "an unknown outcome is never retried")
    }

    // MARK: Fixtures

    nonisolated static func apps() -> [CaskApp] {
        [CaskApp(id: "ghostty", name: "Ghostty", blurb: "Fast terminal", group: .recommended, availability: .available),
         CaskApp(id: "zed", name: "Zed", blurb: "Code editor", group: .recommended, availability: .available),
         CaskApp(id: "cursor", name: "Cursor", blurb: "AI code editor", group: .more, availability: .available),
         CaskApp(id: "iterm2", name: "iTerm2", blurb: "Terminal", group: .recommended, availability: .onThisMac)]
    }

    nonisolated static func updates() -> [CaskUpdate] {
        [CaskUpdate(id: "ghostty", name: "Ghostty", from: "1.1.0", to: "1.2.0", isRunning: false),
         CaskUpdate(id: "zed", name: "Zed", from: "0.150.0", to: "0.151.0", isRunning: true),
         CaskUpdate(id: "cursor", name: "Cursor", from: "0.4.0", to: "0.5.0", isRunning: false)]
    }

    private static func app(_ id: String) -> CaskApp { apps().first { $0.id == id } ?? apps()[0] }

    static func make(now: @escaping () -> Date = Date.init) -> (CaskState, FakeCaskEngine, InFlightMarker, () -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-cask-\(UUID().uuidString)")
        let marker = InFlightMarker(directory: directory)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: marker)
        let engine = FakeCaskEngine(marker: marker)
        return (CaskState(engine: engine, actions: actions, now: now), engine, marker, { try? FileManager.default.removeItem(at: directory) })
    }

    /// Both lists loaded.
    static func ready(now: @escaping () -> Date = Date.init) async -> (CaskState, FakeCaskEngine, InFlightMarker, () -> Void) {
        let made = make(now: now)
        await made.0.loadCatalogue()?.value
        await made.0.loadOutdated()?.value
        return made
    }

    /// Both lists loaded, with the install review of `id` open.
    static func reviewing(_ id: String) async -> (CaskState, FakeCaskEngine, InFlightMarker, () -> Void) {
        let made = await ready()
        await made.0.openInstall(app(id))?.value
        return made
    }

    private static func waitFor(_ condition: @escaping () async -> Bool) async throws {
        for _ in 0..<200 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw failure("timed out waiting for a condition")
    }

    private static func failure(_ message: String) -> NSError {
        NSError(domain: "CaskTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
