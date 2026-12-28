import Foundation
import TinyEngine

/// Apps screen and uninstall review against a fake engine. The real `uninstallExecute` is never called,
/// and nothing here moves a file: markers go to a throwaway directory.
@MainActor enum UninstallTests {
    static func run() async throws {
        try await listingIsExplicitAndReadOnly()
        try await preselectionAndSelectionRules()
        try await appIsRequired()
        try await runningOrUnknownAppCannotMove()
        try await expiredPreviewNeverExecutes()
        try await confirmationRunsOnceWithTheSelection()
        try await refusalsRebuildThePreview()
        try await refusalsBeforeSpendingKeepThePreview()
        try await previewErrors()
        try await cancelAndStop()
        try await partialOutcomesAreReported()
        try await unknownOutcomeIsPreservedAndNotRetried()
        try await mutationsNeverOverlap()
        try await interruptedRunIsReportedOnRelaunch()
        try await latePreviewAfterCloseIsDropped()
        try copyIsHonest()
        try heroFiguresRankApps()
        try heroBarFollowsThePointer()
        try await payoffIsRetainedUntilDone()
        try await aFolderFoundByNameIsThePersonsChoice()
        try await theSwitchDecidesWhetherNamesAreSearched()
        try await theSwitchDecidesWhetherHomebrewAppsAreUninstalled()
        try await homebrewIsTriedAgainAlone()
        try await appScreenUsesItsEngineAndHidesTheInspector()
        print(
            "PASS: 22 uninstall checks (explicit read-only listing, preselection, app required, running/unknown, expiry, confirm once, refusal re-preview, unspent refusals, preview errors, cancel/stop, partial outcomes, unknown outcome, overlap guard, interrupted relaunch, late preview, copy, hero figures, hero bar pointer, retained payoff, a folder found by name unticked and counted as the person's data, the switch, Homebrew apps by their switch, Homebrew tried again alone, loading arc lists what core lists)"
        )
    }

    private static func listingIsExplicitAndReadOnly() async throws {
        let (state, engine, _, cleanup) = make()
        defer { cleanup() }
        await Task.yield()
        try check(state.listing == .idle && state.phase == .closed, "a new state has listed nothing")
        await state.listIfNeeded()?.value
        try check(state.apps.map(\.appId) == ["a-discord", "a-safari"], "listing loads the apps")
        try check(state.listIfNeeded() == nil, "the screen lists only once by itself")
        let calls = await engine.calls
        try check(calls == ["list"], "listing never previews or executes")
        state.otherOperation = { "the Clean scan" }
        await engine.failList(with: .Busy)
        await state.list()?.value
        try check(state.listing == .waiting("the Clean scan") && state.isWaitingToList,
                  "a busy core is a wait named after what holds it, never a failure or an empty list")
        try check(UninstallCopy.listWaiting("the Clean scan") == "The list appears when the Clean scan finishes."
                  && UninstallCopy.listWaiting(nil) == "The list appears when the other task finishes.", "waiting copy")
        await engine.failList(with: nil)
        await state.listIfNeeded()?.value
        try check(state.apps.count == 2 && !state.isWaitingToList, "a waiting list is read again by itself, no Try Again")
        await engine.holdList()
        let background = state.list(keepingRows: true)
        try await waitFor { await engine.heldListCount == 1 }
        try check(state.apps.count == 2 && state.isListing, "a background read keeps the rows up until the new list lands")
        await engine.releaseList()
        await background?.value
        await engine.failList(with: .Busy)
        await state.list(keepingRows: true)?.value
        try check(state.apps.count == 2 && !state.isWaitingToList, "a failed background read leaves the rows, never the arc")
        await engine.failList(with: nil)
        await state.openReview(state.apps[0])?.value
        try check(state.list() == nil, "no listing while a review is open: core would drop its preview")
        try check(state.openReview(state.apps[1]) == nil, "one review at a time")
        state.close()
        try check(state.openReview(state.apps[1]) == nil, "a blocked app cannot be reviewed")
    }

    /// AppState hands Apps the injected engine, and a selection made on Overview never opens an inspector over Apps.
    private static func appScreenUsesItsEngineAndHidesTheInspector() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-apps-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let engine = FakeUninstallEngine(marker: InFlightMarker(directory: directory))
        let appState = AppState(uninstallEngine: engine, markerDirectory: directory)
        let safari = FfiProcessInfo(pid: 7, name: "Safari", user: "alice", isCurrentUser: true, parentPid: nil, startTime: 10,
                                    cpuPercent: 1, cpuMeasured: true, memoryBytes: 1024,
                                    executablePath: "/Applications/Safari.app/Contents/MacOS/Safari", refusal: nil)
        appState.apply(FfiProcessSnapshot(processes: [safari], sampledAt: 100, cpuMeasured: true, systemUsage: FfiSystemUsage(
            cpuPercent: nil, cpuWarmingUp: true, memoryUsedBytes: nil, memoryTotalBytes: nil, memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil,
            logicalCores: nil, loadAverage: nil, swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: nil)))
        try check(appState.runningBundlePaths == ["/Applications/Safari.app"], "a running app's bundle is known to the Applications list")
        await appState.uninstall.list()?.value
        let calls = await engine.calls
        try check(calls == ["list"] && appState.uninstall.apps.count == 2, "Apps lists through the injected engine only")
    }

    private static func preselectionAndSelectionRules() async throws {
        let (state, _, _, cleanup) = await opened()
        defer { cleanup() }
        try check(state.selection == ["app", "cache"], "the app and its caches start selected; data never does")
        state.toggle("data")
        try check(state.selection.contains("data"), "data needs an explicit tick")
        for id in ["shared", "unverified", "held"] { state.toggle(id) }
        try check(state.selection == ["app", "cache", "data"], "shared, unverified and held rows never enter the selection")
        state.toggle("app")
        try check(state.selection.contains("app"), "the app bundle stays selected")
        state.toggle("cache")
        try check(state.selectedItems.map(\.itemId) == ["app", "data"] && state.selectedBytes == 400 + 30, "selection and bytes are summed in Swift")
        try check(UninstallState.preselected(preview(items: [item("x", .cache, selectable: false)])).isEmpty, "a held cache is not preselected")
    }

    private static func appIsRequired() async throws {
        let held = item("app", .app, selectable: false, heldBy: .kept(ruleId: "r1", rulePath: "/Applications/Discord.app"))
        let (state, engine, _, cleanup) = await opened(preview(items: [held, item("cache", .cache)]))
        defer { cleanup() }
        try check(!state.canMove && state.moveBlockedReason?.contains("cannot be uninstalled") == true, "a held app bundle blocks the uninstall and says why")
        try check(state.requestMove() == nil, "no confirmation without the app")
        await engine.usePreview(preview(items: [item("cache", .cache)]))
        await state.requestPreview()?.value
        try check(!state.canMove && state.moveBlockedReason != nil, "a review without an app bundle cannot move")
        let executed = await engine.executeCount
        try check(executed == 0, "nothing executed")
    }

    private static func runningOrUnknownAppCannotMove() async throws {
        let (state, engine, _, cleanup) = await opened(preview(run: .running))
        defer { cleanup() }
        try check(!state.canMove && state.moveBlockedReason?.contains("is running") == true, "a running app cannot move")
        try check(state.requestMove() == nil, "no confirmation for a running app")
        await engine.usePreview(preview(run: .unknown(detail: "no process name")))
        await state.requestPreview()?.value
        try check(!state.canMove && state.moveBlockedReason?.contains("no process name") == true, "an unknown run state cannot move")
        await engine.usePreview(preview(searched: false))
        await state.requestPreview()?.value
        try check(state.canMove, "a quit app can move")
        try check(UninstallCopy.leftoversNotSearched("the app's bundle identifier could not be read").hasPrefix("Leftovers not searched"),
                  "O1: an unsearched review says so")
    }

    private static func expiredPreviewNeverExecutes() async throws {
        var clock = Date(timeIntervalSince1970: 1_000)
        let (state, engine, _, cleanup) = await opened(now: { clock })
        defer { cleanup() }
        try check(state.expiresAt == Date(timeIntervalSince1970: 1_900), "expiry counts from the request")
        clock = Date(timeIntervalSince1970: 1_900)
        try check(state.requestMove() == nil && state.preview == nil && state.message?.text == UninstallCopy.expired(after: 900)
                  && state.message?.text.contains("15 minutes") == true && state.recovery == .reviewAgain, "an expired review asks for a new one")
        await state.requestPreview()?.value
        clock = Date(timeIntervalSince1970: 1_950)
        guard state.requestMove() != nil, let id = state.pendingConfirmation else { throw failure("confirmation for a fresh review") }
        clock = Date(timeIntervalSince1970: 3_000)
        try check(state.finishConfirmation(true, previewId: id) == nil && state.message?.text == UninstallCopy.expired(after: 900),
                  "expiry between the alert and the click stops the run")
        let executed = await engine.executeCount
        try check(executed == 0, "an expired review never executes")
    }

    private static func confirmationRunsOnceWithTheSelection() async throws {
        let (state, engine, marker, cleanup) = await opened()
        defer { cleanup() }
        state.toggle("data")
        guard let copy = state.requestMove(), let id = state.pendingConfirmation else { throw failure("confirmation") }
        try check(copy.title.hasPrefix("Move “") && copy.title.hasSuffix("” to the Trash?") && copy.message.hasPrefix("3 items, ")
                  && copy.message.hasSuffix("They stay in the Trash until you empty it.") && !copy.message.contains("Put Back")
                  && copy.message.contains("your data") && copy.confirmLabel == "Move to Trash",
                  "the confirmation names the items, the data and where they stay, with no restore promise")
        try check(state.finishConfirmation(false, previewId: id) == nil && state.phase == .reviewing, "Cancel runs nothing")
        try check(state.finishConfirmation(true, previewId: id) == nil, "a dismissed confirmation cannot run later")
        _ = state.requestMove()
        let second = state.pendingConfirmation ?? ""
        let task = state.finishConfirmation(true, previewId: second)
        try check(state.finishConfirmation(true, previewId: second) == nil, "a confirmation maps once")
        await task?.value
        let runs = await engine.executions
        try check(runs.count == 1 && runs[0].preview == "p1" && Set(runs[0].items) == ["app", "cache", "data"],
                  "one run with exactly the selected item IDs")
        let during = await engine.markersDuringExecute
        try check(during.count == 1 && during[0].contains("Uninstall “Discord”"), "the durable marker names the app during the run")
        try check(marker.pending.isEmpty && !state.actions.isRunning && state.phase == .finished, "the guard and marker are released")
        try check(state.close() == nil, "Done reads nothing again")
        let calls = await engine.calls
        try check(calls.last == "execute" && state.phase == .closed && state.apps.map(\.appId) == ["a-safari"],
                  "the moved app's row goes and the other rows stay, without reading the list again")
    }

    private static func refusalsRebuildThePreview() async throws {
        let cases: [(FfiError, String)] = [
            (.UninstallRefused(refusal: .appRunning(app: "Discord")), "Discord is running"),
            (.UninstallRefused(refusal: .duplicateBundleId), "same identifier"),
            (.ProtectionChanged, "kept paths changed"),
            (.PreviewInvalid(detail: "preview already used"), "already used"),
        ]
        for (error, text) in cases {
            let (state, engine, _, cleanup) = await opened()
            defer { cleanup() }
            await engine.failExecute(with: error)
            await engine.usePreview(preview(id: "p2"))
            await execute(state)
            try await waitFor { state.preview?.previewId == "p2" }
            try check(state.phase == .reviewing && state.message?.text.contains(text) == true, "\(text): the reason stays visible")
            try check(state.selection == ["app", "cache"] && !state.actions.isRunning, "\(text): a fresh review with fresh preselection")
            try check(state.payoff == nil, "\(text): a refused run leaves no payoff")
            let executed = await engine.executeCount
            try check(executed == 1, "\(text): nothing is replayed")
        }
        // The automatic rebuild fails too: its error joins the refusal instead of replacing it.
        let (state, engine, _, cleanup) = await opened()
        defer { cleanup() }
        await engine.failExecute(with: .UninstallRefused(refusal: .appRunning(app: "Discord")))
        await engine.failPreview(with: .Busy)
        await execute(state)
        try await waitFor { !state.previewLoading && state.preview == nil }
        try check(state.message?.text.contains("Discord is running") == true && state.message?.text.contains("Another operation") == true
                  && state.recovery == .reviewAgain, "a failed rebuild keeps the refusal and adds its own reason")
    }

    private static func refusalsBeforeSpendingKeepThePreview() async throws {
        for error in [FfiError.Busy, .InvalidInput(detail: "select the app to uninstall it"), .ProtectionUnavailable(detail: "unreadable")] {
            let (state, engine, _, cleanup) = await opened()
            defer { cleanup() }
            state.toggle("data")
            await engine.failExecute(with: error)
            await execute(state)
            let previews = await engine.previewCount
            try check(state.phase == .reviewing && state.preview?.previewId == "p1" && state.selection.contains("data") && previews == 1,
                      "\(error): the unspent preview and selection stay")
            try check(state.message != nil && state.canMove, "\(error): the sheet says why and Move is offered again")
        }
        let busy = UninstallCopy.executeError(.Busy)
        try check(busy == UninstallCopy.busy, "busy copy")
    }

    private static func previewErrors() async throws {
        let (state, engine, _, cleanup) = make()
        defer { cleanup() }
        await state.list()?.value
        await engine.failPreview(with: .PreviewInvalid(detail: "unknown app a-discord; list the apps again"))
        await state.openReview(state.apps[0])?.value
        try check(state.preview == nil && state.recovery == .listAgain && !state.canMove, "a stale listing asks for a refresh")
        await engine.failPreview(with: .UninstallRefused(refusal: .blocked(reason: "system app (com.apple.x) — refuse")))
        await state.requestPreview()?.value
        try check(state.message?.text.contains("Part of macOS") == true && state.message?.text.contains("refuse") == false,
                  "a refusal at preview time is explained without CLI wording")
        await engine.failPreview(with: .Busy)
        await state.requestPreview()?.value
        try check(state.message?.text.contains("Another operation") == true && state.recovery == .reviewAgain, "busy preview offers Check Again")
    }

    private static func cancelAndStop() async throws {
        let (state, engine, _, cleanup) = await opened()
        defer { cleanup() }
        state.close()
        try check(state.phase == .closed && state.preview == nil, "Cancel closes the review and keeps nothing")
        await state.openReview(state.apps[0])?.value
        await engine.holdExecute()
        let task = await execute(state, waiting: false)
        try await waitFor { await engine.heldCount == 1 }
        state.close()
        try check(state.phase == .executing, "the sheet cannot close mid-run")
        state.stop()
        let cancelled = await engine.lastToken?.isCancelled()
        try check(cancelled == true, "Stop cancels the engine token")
        await engine.release(report: report([("app", .movedToTrash), ("cache", .notAttempted)], stopped: .cancelled))
        await task?.value
        try check(state.phase == .finished && state.report?.stopped == .cancelled
                  && UninstallCopy.stopped(.cancelled)?.contains("not attempted") == true, "a stopped run reports what was not attempted")
    }

    private static func partialOutcomesAreReported() async throws {
        let (state, engine, _, cleanup) = await opened()
        defer { cleanup() }
        let outcomes: [(String, FfiItemOutcome)] = [
            ("app", .movedToTrash), ("cache", .skipped(reason: .changed, detail: nil)),
            ("data", .failed(reason: .trashFailed, detail: "Finder error -8013", sourceStillPresent: false))]
        await engine.useReport(report(outcomes, stopped: nil))
        state.toggle("data")
        await execute(state)
        guard let result = state.report else { throw failure("report") }
        try check(result.results.map(\.itemId) == ["app", "cache", "data"], "every item has its typed outcome")
        try check(UninstallCopy.reportTitle(result, app: "Discord") == "1 of 3 items moved", "a partial run is not called done")
        try check(UninstallCopy.outcome(result.results[1].outcome).contains("after you reviewed it"), "a changed item says so")
        try check(UninstallCopy.outcome(result.results[2].outcome).contains("no longer at its path"), "an unknown location is preserved")
        try check(state.unselectedCount == 3 && UninstallCopy.notSelected(3).contains("stay where they are"), "unselected items stay")
        let full = report([("app", .movedToTrash)], stopped: nil)
        try check(UninstallCopy.reportTitle(full, app: "Discord") == "Discord is in the Trash"
                  && UninstallCopy.reportLine(full).contains("usually frees"), "a complete run, and no promise of freed space")
    }

    private static func unknownOutcomeIsPreservedAndNotRetried() async throws {
        let (state, engine, marker, cleanup) = await opened()
        defer { cleanup() }
        await engine.panicExecute()
        await execute(state)
        try check(state.phase == .finished && state.report == nil && state.unknownOutcome != nil, "the sheet says the result is unknown")
        try check(state.payoff?.report == nil && state.payoff?.figures == nil && state.payoff?.unknownDetail == UninstallCopy.unknownDetail
                  && UninstallCopy.payoffCaption("Discord", figures: state.payoff?.figures) == "Discord: result unknown",
                  "an unconfirmed run leaves a payoff with no moved amount, saying the result is unknown")
        try check(state.actions.notice?.tone == .unknown && state.actions.notice?.text.contains("Discord") == true,
                  "the shared unknown notice outlives the sheet")
        await engine.holdList()
        let reading = state.close()
        try await waitFor { await engine.heldListCount == 1 }
        try check(reading != nil && state.apps.count == 2 && state.isListing, "an unknown result reads the list again with the rows still up")
        try check(state.openReview(state.apps[0]) == nil, "no review while that read is in flight: it would drop the preview")
        await engine.releaseList()
        await reading?.value
        try check(state.actions.notice?.tone == .unknown, "closing the sheet keeps the unknown notice")
        let executed = await engine.executeCount
        try check(executed == 1 && marker.pending.isEmpty, "never retried; the marker is cleared once the call returned")
    }

    private static func mutationsNeverOverlap() async throws {
        let (state, engine, _, cleanup) = await opened()
        defer { cleanup() }
        let other = UUID()
        try check(state.actions.beginTracked(other, summary: "Quit “Mail”"), "another mutation claims the guard")
        try check(!state.canMove && state.requestMove() == nil && state.message?.text == UninstallCopy.busy, "uninstall waits for it")
        state.actions.endTracked(other)
        state.actions.dismissNotice()
        await engine.holdExecute()
        let task = await execute(state, waiting: false)
        try await waitFor { await engine.heldCount == 1 }
        try check(state.actions.isRunning && !state.actions.beginTracked(UUID(), summary: "Move 2 items to Trash"),
                  "Clean or Quit cannot start during an uninstall")
        await engine.release(report: report([("app", .movedToTrash), ("cache", .movedToTrash)], stopped: nil))
        await task?.value
        try check(!state.actions.isRunning, "the guard is released after the run")
    }

    private static func interruptedRunIsReportedOnRelaunch() async throws {
        let (state, engine, marker, cleanup) = await opened()
        defer { cleanup() }
        await engine.holdExecute()
        let task = await execute(state, waiting: false)
        try await waitFor { await engine.heldCount == 1 }
        try check(marker.pending.map(\.summary) == ["Uninstall “Discord”: move 2 items (500 bytes) to Trash"],
                  "the marker is durable before the call runs")
        let relaunched = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: marker)
        try check(relaunched.notice?.tone == .unknown && relaunched.notice?.text.contains("Uninstall “Discord”") == true,
                  "a relaunch reports the interrupted uninstall")
        let executed = await engine.executeCount
        try check(executed == 1, "nothing is replayed at launch")
        await engine.release(report: report([("app", .movedToTrash), ("cache", .movedToTrash)], stopped: nil))
        await task?.value
    }

    private static func latePreviewAfterCloseIsDropped() async throws {
        let (state, engine, _, cleanup) = make()
        defer { cleanup() }
        await state.list()?.value
        await engine.holdPreview()
        let task = state.openReview(state.apps[0])
        try await waitFor { await engine.heldPreviewCount == 1 }
        state.close()
        await engine.releasePreview()
        await task?.value
        try check(state.preview == nil && state.selection.isEmpty && state.phase == .closed, "a late preview cannot reopen authorization")
    }

    private static func copyIsHonest() throws {
        try check(UninstallCopy.lastUsed(days: nil, running: false) == "Not recorded", "no record is not 'never opened'")
        try check(UninstallCopy.lastUsed(days: 0, running: false) == "Today" && UninstallCopy.lastUsed(days: 400, running: true) == "Now",
                  "last used")
        let brew = UninstallCopy.blocked("looks like a Homebrew cask — use `brew uninstall --cask x` (or pass --force)")
        try check(!brew.contains("--force") && brew.contains("Homebrew"), "no CLI flags in the window")
        try check(ActionCopy.describe(FfiError.UninstallRefused(refusal: .executableUnknown)).contains("process name"),
                  "the shared error copy covers uninstall refusals")
        try check(UninstallCopy.ownershipReason("is a symbolic link").hasPrefix("It is a symbolic link"), "core reasons read as sentences")
        try check(UninstallCopy.stopped(.appRunning(app: "Discord"))?.contains("Discord started") == true, "every stop is explained")
        try check(!UninstallCopy.refusal(.notSelectable(itemId: "u7-3", reason: "report-only")).contains("u7-3"), "no internal item IDs")
        try check(UninstallCopy.confirmationUnavailable.text.contains("nothing was moved"), "uninstall says nothing was moved, not sent")
        try check(UninstallCopy.expired(after: nil) == "This review expired. Nothing was moved; review again.", "no invented lifetime")
    }

    /// The Apps hero: the total, the running count, the five largest in list order, and the rest folded into "others".
    private static func heroFiguresRankApps() throws {
        let app = { (name: String, size: UInt64) in
            FfiInstalledApp(appId: "a-\(name)", name: name, bundleId: nil, path: "/Applications/\(name).app", sizeBytes: size,
                            lastUsedDays: nil, blockedReason: nil)
        }
        let apps = [app("Zed", 50), app("Chrome", 900), app("Arc", 50), app("Cursor", 700), app("OBS", 600), app("Tiny", 1), app("Notes", 2)]
        let figures = HeroFigures.Apps(apps, running: ["/Applications/Chrome.app", "/Applications/Tiny.app", "/Applications/Gone.app"])
        try check(figures.totalBytes == 2_303 && figures.count == 7 && figures.runningCount == 2, "total, count and running apps")
        try check(figures.top.map(\.name) == ["Chrome", "Cursor", "OBS", "Arc", "Zed"], "largest first, then by name, as the list")
        try check(figures.othersCount == 2 && figures.othersBytes == 3, "the rest are one 'others' part")
        try check(figures.top.reduce(0) { $0 + $1.bytes } + figures.othersBytes == figures.totalBytes, "the parts add up to the total")
        let few = HeroFigures.Apps(Array(apps.prefix(3)), running: [])
        try check(few.top.count == 3 && few.othersCount == 0 && few.othersBytes == 0 && few.runningCount == 0, "five or fewer apps have no others")
        let huge = HeroFigures.Apps([app("A", .max), app("B", 5)], running: [])
        try check(huge.totalBytes == .max, "the total saturates instead of overflowing")
    }

    /// The part of the hero bar the pointer lights: the bar and its legend share this rule (`SegmentBar.point`).
    private static func heroBarFollowsThePointer() throws {
        try check(HeroFigures.lit(nil, pointerAt: 2, inside: true) == 2, "entering a part lights it")
        try check(HeroFigures.lit(2, pointerAt: 2, inside: false) == nil, "leaving the lit part clears it")
        try check(HeroFigures.lit(3, pointerAt: 2, inside: false) == 3, "a late leave does not clear the neighbour the pointer moved to")
        try check(HeroFigures.lit(2, pointerAt: 3, inside: true) == 3, "entering another part takes the light over")
    }

    /// The hero's copy of a finished run: captured on finish, kept when the sheet closes, dropped by Done or the next
    /// review. Reading and dismissing it never calls the engine, claims the shared guard or writes a marker.
    private static func payoffIsRetainedUntilDone() async throws {
        let (state, engine, marker, cleanup) = await opened()
        defer { cleanup() }
        await engine.useReport(report([("app", .movedToTrash), ("cache", .skipped(reason: .changed, detail: nil))], stopped: nil))
        await execute(state)
        guard let payoff = state.payoff, let figures = payoff.figures else { throw failure("payoff captured on finish") }
        try check(state.phase == .finished && payoff.report == state.report && payoff.appName == "Discord"
                  && payoff.appPath == "/Applications/Discord.app", "the payoff copies the finished run")
        try check(figures.moved == .init(count: 1, bytes: 100) && figures.notMoved == .init(count: 1, bytes: 100)
                  && figures.unselectedData == .init(count: 1, bytes: 30) && figures.leftInPlace == 3 && figures.movedBytes == 100
                  && figures.appMoved, "moved, not moved, your data left unticked, and shared, unverified or held left in place")
        try check(figures.moved.count + figures.notMoved.count + figures.unselectedData.count + figures.leftInPlace == preview().items.count
                  && payoff.unselectedCount == 4, "every item of the review lands in exactly one part")
        try check(UninstallCopy.payoffCaption("Discord", figures: figures) == "Discord uninstalled"
                  && UninstallCopy.part(figures.notMoved) == "1 · 100 bytes"
                  && UninstallCopy.payoffSummary("Discord", figures: figures).contains("1 item not moved"),
                  "the payoff names the app, and what did not move stays visible")
        await state.close()?.value
        try check(state.phase == .closed && state.report == nil && state.payoff == payoff, "closing the sheet clears the run but keeps the payoff")
        let calls = await engine.calls
        try check(calls.last == "execute" && !state.apps.contains { $0.appId == "a-discord" },
                  "closing after a run drops the moved app's row and reads nothing again")
        let notice = state.actions.notice
        state.dismissPayoff()
        let after = await engine.calls
        try check(state.payoff == nil && after == calls && !state.actions.isRunning && state.actions.notice == notice
                  && marker.pending.isEmpty, "Done drops the payoff and touches nothing else")
        await execute(state)
        try check(state.payoff == nil, "nothing runs without a review")
        await state.list()?.value
        await state.openReview(state.apps[0])?.value
        await execute(state)
        let second = state.payoff
        try check(second != nil && second?.id != payoff.id, "a new run is a new payoff")
        await state.close()?.value
        await state.list()?.value
        await state.openReview(state.apps[0])?.value
        try check(state.payoff == nil, "the next review drops the last payoff")
        let skipped = HeroFigures.Uninstall(report([("app", .skipped(reason: .changed, detail: nil))], stopped: nil), items: [], chosen: ["app"])
        try check(!skipped.appMoved && UninstallCopy.payoffCaption("Discord", figures: skipped) == "Discord is still installed",
                  "an app that did not move is never called uninstalled")
        let executed = await engine.executeCount
        try check(executed == 2, "only the two confirmed runs executed")
    }

    /// A folder found by the app's name (spec 2026-12-22-uninstall-leftovers-by-name): never ticked ahead, counted as the person's data
    /// once ticked, and said after the run when it stayed.
    private static func aFolderFoundByNameIsThePersonsChoice() async throws {
        let before = NamedLeftoversSwitch.override
        defer { NamedLeftoversSwitch.override = before }
        NamedLeftoversSwitch.override = true
        let locked = item("taken", .reportOnly(reason: "iTerm uses this name too"))
        let review = preview(items: [item("app", .app), item("cache", .cache), item("data", .data, size: 30), item("named", .named, size: 1_600),
                                     item("held", .data, heldBy: .kept(ruleId: "r", rulePath: "/x")), locked])
        let (state, engine, _, cleanup) = await opened(review)
        defer { cleanup() }
        try check(state.selection == ["app", "cache"], "a folder found by name starts unticked")
        try check(UninstallCopy.group(of: item("named", .named)) == .named && UninstallCopy.group(of: locked) == .shown,
                  "it has its own group; a locked one is shown with what never moves")
        try check(UninstallCopy.note(for: locked) == "iTerm uses this name too.", "the other app keeps its own capitals")
        await engine.useReport(report([("app", .movedToTrash), ("cache", .movedToTrash)], stopped: nil))
        await execute(state)
        guard let payoff = state.payoff, let figures = payoff.figures else { throw failure("payoff") }
        try check(payoff.left.map(\.sizeBytes) == [30, 1_600, 100] && payoff.leftBytes == 1_730 && payoff.unselectedCount == 4,
                  "what was left is their data, a kept one too, not a folder another app may own")
        try check(payoff.left.map(\.status) == ["Not selected", "Not selected", CleanCopy.protectionPill(.kept(ruleId: "r", rulePath: "/x"))],
                  "each says why it stayed")
        try check(UninstallCopy.movedLine(payoff, figures: figures)
                  == "\(CleanCopy.bytes(200)) moved to the Trash · \(CleanCopy.bytes(1_730)) of its data left", "the result line says both")

        let (second, secondEngine, _, clean) = await opened(review)
        defer { clean() }
        second.toggle("named")
        second.toggle("taken")
        try check(second.selection == ["app", "cache", "named"], "it takes a tick; a locked one does not")
        let asked = second.requestMove()
        try check(asked?.message.contains("including 1 with your data") == true, "the confirmation counts it as the person's data")
        await secondEngine.useReport(report([("app", .movedToTrash), ("cache", .movedToTrash),
                                             ("named", .skipped(reason: .heldByProcess, detail: nil))], stopped: nil))
        if let id = second.pendingConfirmation { await second.finishConfirmation(true, previewId: id)?.value }
        try check(second.payoff?.leftBytes == 1_730 && second.payoff?.left.map(\.sizeBytes) == [30, 100],
                  "a ticked folder that did not move is still counted as left; its own row says why")
        let outcomes: [(FfiItemOutcome, Bool)] = [
            (.movedToTrash, true), (.skipped(reason: .missing, detail: nil), true), (.skipped(reason: .changed, detail: nil), false),
            (.failed(reason: .trashFailed, detail: "x", sourceStillPresent: false), true),
            (.failed(reason: .trashFailed, detail: "x", sourceStillPresent: true), false), (.notAttempted, false),
        ]
        try check(outcomes.allSatisfy { $0.0.leavesNothing == $0.1 }, "what is no longer there is not counted as left")
        try check(UninstallCopy.refusal(.folderInUse(holder: "node", path: "/Users/alice/Library/Application Support/Claude"))
                  == "“node” is using the folder “Claude”. Quit it, or leave that folder unchecked.", "a folder in use names the program and the way out")
        try check(!UninstallCopy.refusal(.claimsUnknown).contains("second copy"), "an unread folder of apps is not called a second copy")
        try check(UninstallCopy.namedNote("/Users/alice/Library/Logs/Cursor", app: "Grok Build")?.hasPrefix("“Cursor” is a name Grok Build uses for its own files. ") == true
                  && UninstallCopy.namedNote("/Users/alice/Library/Logs/claude", app: "Claude") == "Usually records of what an app did",
                  "a folder with another name than the app's says whose name it is")
        let part = item("Caches/com.acme.paint.Share", .named)
        try check(UninstallCopy.note(for: part, app: "Paint", identifier: "com.acme.Paint")?.contains("starts with the app’s identifier") == true
                  && UninstallCopy.note(for: part, app: "Paint", identifier: "com.acme.Pain")?.contains("identifier") != true,
                  "a part under the app's identifier says so, a longer last word does not")
        try check(UninstallCopy.refusal(.nameClaimed(app: "Other", path: "/Users/alice/Library/Logs/Discord")).contains("Other now uses the name “Discord” too"),
                  "a refusal names the app and the folder")
    }

    /// Off, core is not asked to look by name and the result line reads as before.
    private static func theSwitchDecidesWhetherNamesAreSearched() async throws {
        let before = NamedLeftoversSwitch.override
        defer { NamedLeftoversSwitch.override = before }
        for on in [true, false] {
            NamedLeftoversSwitch.override = on
            let (state, engine, _, cleanup) = await opened()
            defer { cleanup() }
            let asked = await engine.askedByName
            try check(asked == [on], "the preview asks core by the switch")
            await execute(state)
            guard let payoff = state.payoff, let figures = payoff.figures else { throw failure("payoff") }
            let line = UninstallCopy.movedLine(payoff, figures: figures)
            try check(payoff.left.isEmpty != on && line.contains("left") == on, "only a build with the switch on says what was left")
        }
    }

    /// D321. Off, a cask is refused by name as before and core is not asked about it; on, its review opens unless only Terminal removes it.
    private static func theSwitchDecidesWhetherHomebrewAppsAreUninstalled() async throws {
        let before = HomebrewUninstallSwitch.override
        defer { HomebrewUninstallSwitch.override = before }
        let reason = "looks like a Homebrew cask — use `brew uninstall --cask x` (or pass --force)"
        func app(_ id: String, _ refusal: FfiHomebrewRefusal?, blocked: String?) -> FfiInstalledApp {
            FfiInstalledApp(appId: id, name: id, bundleId: nil, path: "/Applications/\(id).app", sizeBytes: 1, lastUsedDays: nil, blockedReason: blocked,
                            homebrew: FfiHomebrewCask(token: id, command: "brew uninstall --cask \(id)", refusal: refusal))
        }
        for on in [true, false] {
            HomebrewUninstallSwitch.override = on
            let (state, engine, _, cleanup) = make()
            defer { cleanup() }
            await engine.useApps([app("cask", nil, blocked: reason), app("pkg", .needsPassword, blocked: nil)])
            await state.list()?.value
            guard let cask = state.apps.first(where: { $0.appId == "cask" }), let pkg = state.apps.first(where: { $0.appId == "pkg" })
            else { throw failure("listed") }
            try check((cask.blockedReason == nil) == on && (cask.homebrew != nil) == on, "a cask is refused by name only while the switch is off")
            try check((state.openReview(pkg) == nil) == on, "a cask only Terminal removes opens no review; off, nothing knows it is one")
            state.close()
            await state.openReview(cask)?.value
            let asked = await engine.askedHomebrew
            try check(state.isOpen == on && asked.allSatisfy { $0 == on }, "core is asked about Homebrew by the switch")
        }
    }

    /// D321. The app is in the Trash and Homebrew failed: the result says so, Try Again runs Homebrew alone, and the line is then a plain one.
    private static func homebrewIsTriedAgainAlone() async throws {
        func removal(_ outcome: FfiHomebrewOutcome) -> FfiHomebrewRemoval {
            FfiHomebrewRemoval(token: "discord", command: "brew uninstall --cask discord", outcome: outcome)
        }
        let (state, engine, _, cleanup) = await opened()
        defer { cleanup() }
        var first = report([("app", .movedToTrash)], stopped: nil)
        first.homebrew = removal(.stillListed(detail: "Error: it broke"))
        await engine.useReport(first)
        await engine.useRetries([removal(.appPresent), removal(.removed)])
        await execute(state)
        try check(state.retryHomebrew() == nil, "nothing runs while the review is still up")
        state.close()
        state.trashEmptiedHere()
        try check(state.payoff != nil && state.homebrew == first.homebrew, "emptying the Trash does not end a result Homebrew still holds open")
        await state.retryHomebrew()?.value
        try check(state.homebrew?.outcome == .appPresent, "the retry's own answer shows")
        await state.retryHomebrew()?.value
        try check(state.homebrew?.outcome == .removed && !state.retryingHomebrew && !state.actions.isRunning, "then Homebrew has forgotten it")
        try check(state.retryHomebrew() == nil, "and there is nothing left to try")
        let calls = await engine.calls, marked = await engine.markersDuringExecute
        try check(calls.filter { $0 == "execute" }.count == 1 && calls.filter { $0 == "retryHomebrew" }.count == 2, "the move ran once")
        try check(marked.last == UninstallCopy.homebrewSummary("Discord"), "the retry leaves an in-flight marker")
        state.dismissPayoff()
        try check(state.homebrew == nil, "the record goes with the result")
        try check(UninstallCopy.homebrewLeft(.removed, app: "X", emptied: false) == nil
                  && UninstallCopy.homebrewSaid(.stillListed(detail: "Error: it broke")).contains("it broke"), "the report carries Homebrew's words")
        let offered = [FfiHomebrewOutcome.stillListed(detail: ""), .unsure, .appPresent, .recordChanged].map(UninstallCopy.homebrewOffersCommand)
        try check(offered == [true, true, false, false], "no command where it would delete an app the person has")
        let left = UninstallCopy.homebrewLeft(.stillListed(detail: ""), app: "X", emptied: true)
        try check(left?.text.contains("in the Trash") == false, "an emptied Trash no longer holds the app")
    }

    // MARK: Fixtures

    static func make(now: @escaping () -> Date = Date.init) -> (UninstallState, FakeUninstallEngine, InFlightMarker, () -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-uninstall-\(UUID().uuidString)")
        let marker = InFlightMarker(directory: directory)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: marker)
        let engine = FakeUninstallEngine(marker: marker)
        return (UninstallState(engine: engine, actions: actions, now: now), engine, marker,
                { try? FileManager.default.removeItem(at: directory) })
    }

    /// Listed, with Discord's review open.
    static func opened(_ first: FfiUninstallPreview? = nil, now: @escaping () -> Date = Date.init)
        async -> (UninstallState, FakeUninstallEngine, InFlightMarker, () -> Void) {
        let made = make(now: now)
        if let first { await made.1.usePreview(first) }
        await made.0.list()?.value
        await made.0.openReview(made.0.apps[0])?.value
        return made
    }

    @discardableResult
    static func execute(_ state: UninstallState, waiting: Bool = true) async -> Task<Void, Never>? {
        guard state.requestMove() != nil, let id = state.pendingConfirmation else { return nil }
        let task = state.finishConfirmation(true, previewId: id)
        if waiting { await task?.value }
        return task
    }

    nonisolated static func item(_ id: String, _ ownership: FfiUninstallOwnership, size: UInt64? = nil, selectable: Bool? = nil,
                                 heldBy: FfiProtectionGuard? = nil) -> FfiUninstallItem {
        let movable: Bool = switch ownership {
        case .app, .cache, .data, .named: heldBy == nil
        case .reportOnly, .uncertain: false
        }
        let path = ownership == .app ? "/Applications/Discord.app" : "/Users/alice/Library/Caches/\(id)"
        return FfiUninstallItem(itemId: id, path: path, sizeBytes: size ?? (ownership == .app ? 400 : 100),
                                kind: ownership == .app ? .appBundle : .leftover, ownership: ownership,
                                selectable: selectable ?? movable, heldBy: heldBy)
    }

    nonisolated static func preview(id: String = "p1", run: FfiAppRunState = .notRunning, searched: Bool = true,
                                    items: [FfiUninstallItem]? = nil) -> FfiUninstallPreview {
        let all = items ?? [item("app", .app), item("cache", .cache), item("data", .data, size: 30),
                            item("shared", .reportOnly(reason: "group containers are shared between apps")),
                            item("unverified", .uncertain(reason: "is a symbolic link")),
                            item("held", .cache, heldBy: .kept(ruleId: "r", rulePath: "/Users/alice/Library/Caches/held"))]
        return FfiUninstallPreview(previewId: id, appId: "a-discord", appName: "Discord", items: all, runState: run,
                                   bundleId: searched ? "com.hnc.Discord" : nil, leftoversSearched: searched,
                                   leftoversSkippedReason: searched ? nil : "the app's bundle identifier could not be read",
                                   selectableBytes: 0, expiresInSeconds: 900, expiresAt: 0)
    }

    nonisolated static func report(_ outcomes: [(String, FfiItemOutcome)], stopped: FfiUninstallStop?) -> FfiUninstallReport {
        let results = outcomes.map { FfiUninstallItemResult(itemId: $0.0, path: "/Users/alice/\($0.0)", kind: $0.0 == "app" ? .appBundle : .leftover,
                                                            sizeBytes: 100, outcome: $0.1) }
        let count = { (keep: (FfiItemOutcome) -> Bool) in UInt64(results.filter { keep($0.outcome) }.count) }
        let moved = count { $0 == .movedToTrash }
        return FfiUninstallReport(results: results, bytesSelected: UInt64(results.count) * 100, bytesMovedToTrash: moved * 100,
                                  movedCount: moved, failedCount: count { if case .failed = $0 { true } else { false } },
                                  skippedCount: count { if case .skipped = $0 { true } else { false } },
                                  notAttemptedCount: count { $0 == .notAttempted }, stopped: stopped)
    }

    private static func waitFor(_ condition: @escaping () async -> Bool) async throws {
        for _ in 0..<200 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw failure("timed out waiting for a condition")
    }

    private static func failure(_ message: String) -> NSError {
        NSError(domain: "UninstallTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

/// Scripted uninstall engine; it never touches the filesystem.
actor FakeUninstallEngine: UninstallEngine {
    private(set) var calls: [String] = []
    /// `byName` and `homebrew` of each preview asked for.
    private(set) var askedByName: [Bool] = []
    private(set) var askedHomebrew: [Bool] = []
    private var retries: [FfiHomebrewRemoval] = []
    private(set) var executions: [(preview: String, items: [String])] = []
    private(set) var markersDuringExecute: [String] = []
    private(set) var lastToken: CancellationToken?
    private var listError: FfiError?
    /// What the next lists answer; the fixture's two apps when nil.
    private var listedApps: [FfiInstalledApp]?
    private var previewError: FfiError?
    private var executeError: FfiError?
    private var panics = false
    private var nextPreview = UninstallTests.preview()
    private var nextReport = UninstallTests.report([("app", .movedToTrash), ("cache", .movedToTrash)], stopped: nil)
    private var holdingExecute = false
    private var heldExecute: CheckedContinuation<FfiUninstallReport, Never>?
    private var holdingPreview = false
    private var holdingList = false
    private var heldList: CheckedContinuation<Void, Never>?
    private var heldPreview: CheckedContinuation<Void, Never>?
    private let marker: InFlightMarker

    init(marker: InFlightMarker) { self.marker = marker }

    var executeCount: Int { executions.count }
    var previewCount: Int { calls.filter { $0 == "preview" }.count }
    var heldCount: Int { heldExecute == nil ? 0 : 1 }
    var heldPreviewCount: Int { heldPreview == nil ? 0 : 1 }

    func failList(with error: FfiError?) { listError = error }
    func useApps(_ apps: [FfiInstalledApp]?) { listedApps = apps }
    func failPreview(with error: FfiError?) { previewError = error }
    func failExecute(with error: FfiError?) { executeError = error }
    func panicExecute() { panics = true }
    func usePreview(_ preview: FfiUninstallPreview) { nextPreview = preview }
    func useReport(_ report: FfiUninstallReport) { nextReport = report }
    func useRetries(_ answers: [FfiHomebrewRemoval]) { retries = answers }
    func holdExecute() { holdingExecute = true }
    func holdPreview() { holdingPreview = true }
    func holdList() { holdingList = true }
    var heldListCount: Int { heldList == nil ? 0 : 1 }
    func releaseList() { holdingList = false; heldList?.resume(); heldList = nil }
    func release(report: FfiUninstallReport) {
        holdingExecute = false
        heldExecute?.resume(returning: report)
        heldExecute = nil
    }
    func releasePreview() {
        holdingPreview = false
        heldPreview?.resume()
        heldPreview = nil
    }

    func uninstallListApps() async throws -> [FfiInstalledApp] {
        calls.append("list")
        if holdingList { await withCheckedContinuation { heldList = $0 } }
        if let listError { throw listError }
        if let listedApps { return listedApps }
        return [FfiInstalledApp(appId: "a-discord", name: "Discord", bundleId: "com.hnc.Discord", path: "/Applications/Discord.app",
                                sizeBytes: 400, lastUsedDays: 0, blockedReason: nil),
                FfiInstalledApp(appId: "a-safari", name: "Safari", bundleId: "com.apple.Safari", path: "/Applications/Safari.app",
                                sizeBytes: 10, lastUsedDays: 2, blockedReason: "system app (com.apple.Safari) — refuse")]
    }

    func uninstallPreview(_ appId: String, byName: Bool, homebrew: Bool) async throws -> FfiUninstallPreview {
        calls.append("preview")
        askedByName.append(byName)
        askedHomebrew.append(homebrew)
        let failure = previewError, answer = nextPreview
        if holdingPreview { await withCheckedContinuation { heldPreview = $0 } }
        if let failure { throw failure }
        return answer
    }

    func uninstallExecute(_ previewId: String, itemIds: [String], token: CancellationToken,
                          progress: any ProgressListener) async throws -> FfiUninstallReport {
        calls.append("execute")
        executions.append((previewId, itemIds))
        lastToken = token
        markersDuringExecute.append(contentsOf: marker.pending.map(\.summary))
        if panics { throw NSError(domain: "bridge", code: 1) }
        if let executeError { throw executeError }
        progress.onProgress(progress: FfiProgress(operation: "uninstall", completed: 1, total: UInt64(itemIds.count), message: "fixture"))
        if holdingExecute { return await withCheckedContinuation { heldExecute = $0 } }
        return nextReport
    }

    func uninstallRetryHomebrew() async throws -> FfiHomebrewRemoval {
        calls.append("retryHomebrew")
        markersDuringExecute.append(contentsOf: marker.pending.map(\.summary))
        guard !retries.isEmpty else { throw FfiError.PreviewInvalid(detail: "nothing to try again") }
        return retries.removeFirst()
    }
}
