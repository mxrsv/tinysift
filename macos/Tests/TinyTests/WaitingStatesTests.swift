import Foundation
import TinyEngine

/// What a held scan waits for, and the scan left to start by itself (spec 2026-12-24-waiting-states, AC3 to AC7). Scripted engines only:
/// nothing is scanned, moved or updated.
@MainActor enum WaitingStatesTests {
    static func run() async throws {
        try await homebrewHoldsOnlyTheScansItDisturbs()
        try await aScanBesideHomebrewLeavesDeletingHeld()
        try await aRunningScanHoldsOnlyWhatItDisturbs()
        try await aHeldSheetNamesTheJob()
        try await aQueuedScanStartsOnceHoweverTheJobEnds()
        try await aCancelledScanNeverStarts()
        try await aQueuedScanWaitsForAnOpenConfirmation()
        try await theFeaturesOwnCleanUsesTheQueuedScanUp()
        try await aQueuedScanWaitsForAConfirmationOnItsWay()
        try await onlyTheScanStarts()
        try await aQueuedScanWaitsForAStoppedOne()
        try await aQueuedScanOpensNoSheet()
        try await theFirstScansQuestionComesBeforeTheQueueInTheSheet()
        try await aClosedReviewHoldsTheGateUntilHomebrewAnswers()
        try await dockersScanWaitsForDockersOwnUpdate()
        try await tilesSayWhatRunsAndWhatIsNext()
        try await scanEverythingRunsBesideHomebrewAndSaysWhatWaited()
        try aKeptListWithNothingLeftNeverAsksForAQueuedScan()
        print("PASS: 18 waiting-state checks (which scans run beside Homebrew, deleting stays held, the job by name with its count and sheet, a queued scan starts once after a finish, a failure and a Stop, Cancel, an open confirmation and one on its way, the feature's own Clean, nothing but scans starts, a stopped scan core still ends, a queued scan opens no sheet, the first scan's question in the sheet, a closed review holds the gate, Docker's own update, the tiles, a kept list with nothing left, Scan Everything beside Homebrew)")
    }

    private struct Rig {
        let state: AppState
        let clean: FakeCleanEngine
        let cask: FakeCaskEngine
        let largeFiles: FakeLargeFilesEngine
        let cleanup: () -> Void
    }

    private static let ghostty = CaskRunReport(done: ["ghostty", "cursor"], failed: [], skipped: [])

    private static func make(permissions: PermissionsState? = nil) async -> Rig {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-waiting-\(UUID().uuidString)")
        let suite = "tinysift-waiting-\(UUID().uuidString)"
        let clean = FakeCleanEngine(), largeFiles = FakeLargeFilesEngine()
        let cask = FakeCaskEngine(marker: InFlightMarker(directory: directory))
        await largeFiles.use([FfiLargeFile(id: "l1-0", path: "/Users/alice/Downloads/Cap.dmg", name: "Cap installer", group: "installers",
                                           reason: "Cap is installed in Applications", freesBytes: 600_000_000, freesIsExact: true,
                                           matchedAppPath: "/Applications/Cap.app")])
        let state = AppState(cleanEngine: clean, largeFilesEngine: largeFiles, duplicatesEngine: FakeDuplicatesEngine(), caskEngine: cask,
                             worktreeEngine: FakeWorktreeEngine(list: FfiWorktreeList(gitMissing: nil, repos: []), sizes: []),
                             browsersEngine: FakeBrowsersEngine(report: BrowsersPageTests.report()),
                             markerDirectory: directory, permissions: permissions, cleanDefaults: UserDefaults(suiteName: suite)!)
        return Rig(state: state, clean: clean, cask: cask, largeFiles: largeFiles, cleanup: {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        })
    }

    private static func waitFor(_ what: String, _ condition: @escaping () async -> Bool) async throws {
        for _ in 0..<2_000 where !(await condition()) { try await Task.sleep(for: .milliseconds(1)) }
        let reached = await condition()
        try check(reached, "timed out waiting for \(what)")
    }

    /// Two apps updating, held at the engine with `ghostty` under way.
    private static func startUpdates(_ rig: Rig) async throws -> Task<Void, Never>? {
        let cask = rig.state.cask
        await cask.loadOutdated()?.value
        await cask.openUpdate(["ghostty", "cursor"])?.value
        await rig.cask.holdExecute()
        let run = cask.update()
        try await waitFor("the update to reach its engine") { await rig.cask.heldCount == 1 }
        await rig.cask.emit(.installing, token: "ghostty")
        try await waitFor("its first report") { rig.state.cask.currentToken == "ghostty" }
        return run
    }

    // MARK: Who waits

    private static func homebrewHoldsOnlyTheScansItDisturbs() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let run = try await startUpdates(rig)
        let state = rig.state
        try check(!state.largeFiles.scanBlocked && !state.duplicates.scanBlocked && state.browsers.scanWaitsFor == nil && state.docker.scanHeld == nil
                      && !state.projects.clean.scanBlocked, "the five features Homebrew does not touch may scan")
        try check(state.clean.scanBlocked && state.breakdown.heldReason != nil && state.leftovers.scanHeld != nil,
                  "Smart Clean, the disk and Leftovers wait")
        try check(state.projects.clean.heldBy() == "Homebrew", "a held Clean or worktree move on the Projects sheet names Homebrew")
        await state.largeFiles.scan()?.value
        try check(state.largeFiles.phase == .found && state.cask.isExecuting, "Large Files scans to its end while the updates run")
        await rig.cask.release(report: ghostty)
        await run?.value
    }

    private static func aScanBesideHomebrewLeavesDeletingHeld() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        await rig.state.largeFiles.scan()?.value
        rig.state.largeFiles.toggle("l1-0")
        try check(rig.state.largeFiles.canMove, "the ticked file can move before the updates")
        let run = try await startUpdates(rig)
        let files = rig.state.largeFiles
        try check(!files.scanBlocked && files.writeBlocked && !files.canMove && files.requestMove(present: { _, _ in }) == nil,
                  "a move waits for the updates though a scan does not")
        await rig.cask.release(report: ghostty)
        await run?.value
        try check(files.canMove, "and may start after them")
    }

    private static func aRunningScanHoldsOnlyWhatItDisturbs() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let scan = rig.state.largeFiles.scan()
        try check(rig.state.runningScans == [.largeFiles] && rig.state.scanHoldingHomebrew == nil && rig.state.cask.scanElsewhere() == nil,
                  "Homebrew does not wait for Large Files' scan")
        await scan?.value
        await rig.clean.holdDiscovery()
        let cleaning = rig.state.clean.scan()
        try check(rig.state.cask.scanElsewhere() == RunningScan.clean.holdsUp, "it waits for Smart Clean's")
        await rig.clean.releaseDiscovery()
        await cleaning?.value
    }

    private static func dockersScanWaitsForDockersOwnUpdate() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        await rig.cask.useUpdates([CaskUpdate(id: "docker-desktop", name: "Docker", from: "4.1", to: "4.2", isRunning: false)])
        let cask = rig.state.cask
        await cask.loadOutdated()?.value
        await cask.openUpdate(["docker-desktop"])?.value
        await rig.cask.holdExecute()
        let run = cask.update()
        try await waitFor("the update to reach its engine") { await rig.cask.heldCount == 1 }
        try check(cask.touchesDocker && rig.state.docker.scanHeld != nil && !rig.state.largeFiles.scanBlocked,
                  "Docker's scan waits while Docker itself is replaced; the others do not")
        await rig.cask.release(report: CaskRunReport(done: ["docker-desktop"], failed: [], skipped: []))
        await run?.value
    }

    // MARK: The words

    private static func aHeldSheetNamesTheJob() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let state = rig.state
        try check(state.boardHold(for: .clean) == nil, "nothing runs, so nothing is held")
        let run = try await startUpdates(rig)
        guard let hold = state.boardHold(for: .clean), let job = hold.job else { throw CheckFailure(message: "Smart Clean's sheet is held") }
        try check(hold.waits && !hold.queued && hold.title == "Apps are updating" && job.line == "Updating Ghostty · 1 of 2" && job.level == 0
                      && job.sheet == .applications && job.showTitle == "Show Updates" && hold.show != nil && hold.queue != nil && hold.stop == nil,
                  "the body names the job, its count and its sheet: \(job)")
        try check(state.clean.scanBlockedReason == "Wait for Homebrew to finish.", "Smart Clean never says only that another operation runs (AC3)")
        guard let beside = state.boardHold(for: .duplicates) else { throw CheckFailure(message: "Duplicates' footer is held") }
        try check(!beside.waits && beside.queue == nil && beside.job == job, "a sheet whose scan runs beside it holds only its footer")
        await rig.cask.emit(.installing, token: "cursor")
        try await waitFor("the second app") { state.cask.currentToken == "cursor" }
        try check(state.boardHold(for: .clean)?.job?.line == "Updating Cursor · 2 of 2" && state.boardHold(for: .clean)?.job?.level == 0.5,
                  "the count and the bar follow the run")
        hold.show?()
        try check(state.boardSheet == .applications, "Show goes to the sheet that owns the job")
        await rig.cask.release(report: ghostty)
        await run?.value

        await rig.clean.holdDiscovery()
        let cleaning = state.clean.scan()
        guard let footer = state.boardHold(for: .largeFiles) else { throw CheckFailure(message: "a scan holds a move up") }
        try check(!footer.waits && footer.job?.stops == .clean && footer.job?.stopTitle == "Stop Scan" && footer.show == nil,
                  "a scan in a Clean's way offers its Stop in place")
        await rig.clean.stopHeldDiscoveryWhenCancelled()
        footer.stop?()
        await rig.clean.releaseDiscovery()
        await cleaning?.value
        try check(state.clean.phase != .scanning && state.boardHold(for: .largeFiles) == nil, "and the Stop ends that scan")
    }

    private static func tilesSayWhatRunsAndWhatIsNext() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let state = rig.state
        try check(state.boardAppsRun == nil, "no run, no change to the Applications tile")
        let install = BoardApps(installed: .reading, updates: nil, loginItemsOn: .reading,
                                run: BoardApps.Run(caption: "Installing Slack…", short: BoardApps.installing)).tiles[0]
        try check(install.figure == "Installing…" && install.shortCaption == "Installing…", "an install never reads as an update")
        let run = try await startUpdates(rig)
        let apps = BoardApps(installed: .count(142), updates: 2, loginItemsOn: .reading, run: state.boardAppsRun).tiles[0]
        try check(apps.figure == "1 of 2" && apps.captionText == "Updating Ghostty…" && apps.progress == 0 && apps.target == .screen(.apps),
                  "the Applications tile shows the run with its sheet closed")
        state.queueScan(.clean)
        let smart = state.marked(state.boardClean(now: Date()).smart, for: .clean)
        try check(smart.figure == "Scan is next" && smart.captionText == "after app updates" && smart.target == .smartClean,
                  "a queued Smart Clean's tile says what it comes after")
        state.cancelQueuedScan(.clean)
        await rig.cask.release(report: ghostty)
        await run?.value
    }

    // MARK: The queue

    /// AC4: after a finish, a run with a failure, and a Stop.
    private static func aQueuedScanStartsOnceHoweverTheJobEnds() async throws {
        enum End: CaseIterable { case finish, failure, stop }
        for end in End.allCases {
            let rig = await make()
            defer { rig.cleanup() }
            let run = try await startUpdates(rig)
            rig.state.queueScan(.clean)
            try check(rig.state.queuedScans == [.clean] && rig.state.boardHold(for: .clean)?.title == "Your scan is next", "the scan is queued")
            let before = await rig.clean.discoveryCount
            try check(before == 0, "nothing scans while the updates run")
            switch end {
            case .finish: await rig.cask.release(report: ghostty)
            case .failure:
                await rig.cask.release(report: CaskRunReport(done: ["ghostty"], failed: CaskStateCopy.stopped(["cursor"], installing: false), skipped: []))
            case .stop: rig.state.cask.cancel()
            }
            await run?.value
            try await waitFor("the queued scan after a \(end)") { await rig.clean.discoveryCount == 1 && rig.state.clean.phase != .scanning }
            try await Task.sleep(for: .milliseconds(20))
            let after = await rig.clean.discoveryCount
            try check(after == 1 && rig.state.queuedScans.isEmpty, "it starts once and leaves the queue (\(end))")
        }
    }

    private static func aCancelledScanNeverStarts() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let run = try await startUpdates(rig)
        rig.state.queueScan(.clean)
        rig.state.boardHold(for: .clean)?.cancel?()
        await rig.cask.release(report: ghostty)
        await run?.value
        try await Task.sleep(for: .milliseconds(30))
        let scans = await rig.clean.discoveryCount
        try check(scans == 0 && rig.state.queuedScans.isEmpty, "Cancel Scan drops it")
    }

    /// AC5.
    private static func aQueuedScanWaitsForAnOpenConfirmation() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let run = try await startUpdates(rig)
        rig.state.queueScan(.clean)
        rig.state.clean.reviewing = true
        await rig.cask.release(report: ghostty)
        await run?.value
        try await Task.sleep(for: .milliseconds(30))
        let during = await rig.clean.discoveryCount
        try check(during == 0 && rig.state.queuedScans == [.clean], "the scan waits behind the confirmation on its sheet")
        rig.state.clean.reviewing = false
        try await waitFor("the scan once it is answered") { await rig.clean.discoveryCount == 1 }
    }

    /// Clean is pressed while its scan is queued: the scan ending the job must not take the preview the confirmation is made of.
    private static func aQueuedScanWaitsForAConfirmationOnItsWay() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let clean = rig.state.clean, cask = rig.state.cask
        await clean.scan()?.value
        await cask.loadOutdated()?.value
        await rig.cask.holdPreview()
        let review = cask.openUpdate(["ghostty"])
        try await waitFor("the preview to reach its engine") { await rig.cask.heldPreviewCount == 1 }
        rig.state.queueScan(.clean)
        await rig.clean.holdPreviews()
        var shown: String?
        let asking = clean.confirmPreview { _, id in shown = id }
        await rig.cask.releasePreview()
        await review?.value
        cask.close()
        try await Task.sleep(for: .milliseconds(20))
        await rig.clean.releasePreviews()
        await asking?.value
        try await Task.sleep(for: .milliseconds(20))
        let during = await rig.clean.discoveryCount
        guard let shown else { throw CheckFailure(message: "the confirmation opens") }
        try check(during == 1 && rig.state.queuedScans == [.clean], "and the scan waits behind it")
        clean.finishConfirmation(false, previewId: shown)
        try await waitFor("the scan once it is cancelled") { await rig.clean.discoveryCount == 2 }
    }

    /// A scan started right after a Clean would take its result away, so the Clean uses the queued one up.
    private static func theFeaturesOwnCleanUsesTheQueuedScanUp() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let clean = rig.state.clean, cask = rig.state.cask
        await clean.scan()?.value
        await cask.loadOutdated()?.value
        await rig.cask.holdPreview()
        let review = cask.openUpdate(["ghostty"])
        try await waitFor("the preview to reach its engine") { await rig.cask.heldPreviewCount == 1 }
        rig.state.queueScan(.clean)
        try check(rig.state.queuedScans == [.clean], "the scan is queued")
        clean.reviewing = true
        await clean.requestPreview()?.value
        await rig.cask.releasePreview()
        await review?.value
        cask.close()
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "the review can clean") }
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        clean.reviewing = false
        try await Task.sleep(for: .milliseconds(30))
        let scans = await rig.clean.discoveryCount
        try check(scans == 1 && rig.state.queuedScans.isEmpty && clean.report != nil, "no scan follows the Clean, and its result stays")
    }

    /// With Smart Clean's scan in its sheet, a scan that starts by itself still leaves the open sheet alone.
    private static func aQueuedScanOpensNoSheet() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let run = try await startUpdates(rig)
        rig.state.boardSheet = .projects
        rig.state.resumeScan(.boardSmartClean)
        try check(rig.state.queuedScans == [.clean] && rig.state.boardSheet?.kind == .projects, "a scan kept for Full Disk Access waits its turn quietly")
        await rig.cask.release(report: ghostty)
        await run?.value
        try await waitFor("the queued scan") { await rig.clean.discoveryCount == 1 }
        try check(rig.state.boardSheet?.kind == .projects, "the sheet in use stays")
    }

    private static func theFirstScansQuestionComesBeforeTheQueueInTheSheet() async throws {
        let name = "tinysift-waiting-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let permissions = PermissionsState(
            defaults: defaults,
            probes: PermissionProbes(fullDiskAccess: { .blocked("blocked") }, finderAutomation: { .observed("allowed") }),
            open: { _ in true })
        permissions.beginLaunch()
        let rig = await make(permissions: permissions)
        defer { rig.cleanup() }
        let state = rig.state
        let run = try await startUpdates(rig)
        state.openReviewSheet()
        state.boardHold(for: .clean)?.queue?()
        try check(state.queuedScans.isEmpty && state.boardSheet?.kind == .review && state.boardAsksInSheet,
                  "Scan When Done asks first, in the sheet that is open")
        permissions.scanWithoutAccess()
        state.boardScanAnswered()
        try check(state.queuedScans == [.clean] && state.boardSheet?.kind == .review && state.boardHold(for: .clean)?.queued == true,
                  "the answer queues the scan and the sheet says it is next")
        await rig.cask.release(report: ghostty)
        await run?.value
        try await waitFor("the queued scan") { await rig.clean.discoveryCount == 1 }
    }

    /// AC6: ticks, a review and an update offer are all there when the queue runs, and none of them is acted on.
    private static func onlyTheScanStarts() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        await rig.state.largeFiles.scan()?.value
        rig.state.largeFiles.toggle("l1-0")
        await rig.state.clean.scan()?.value
        let run = try await startUpdates(rig)
        rig.state.queueScan(.clean)
        await rig.cask.release(report: ghostty)
        await run?.value
        try await waitFor("the queued scan") { await rig.clean.discoveryCount == 2 && rig.state.clean.phase != .scanning }
        try await Task.sleep(for: .milliseconds(20))
        let removed = await rig.clean.executed, moved = await rig.largeFiles.moveRequests, updates = await rig.cask.executeCount
        try check(removed.isEmpty && moved.isEmpty && updates == 1, "no Clean, move or update starts from the queue")
    }

    /// D291: core still ends a scan Stop was pressed on, so the queued scan waits for it and is not dropped as already started.
    private static func aQueuedScanWaitsForAStoppedOne() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let state = rig.state
        await state.largeFiles.scan()?.value
        let stopped = state.largeFiles.scan()
        state.largeFiles.cancel()
        try check(state.largeFiles.isEndingScan, "core still ends the stopped scan")
        state.queueScan(.largeFiles)
        try check(state.queuedScans == [.largeFiles], "the queued scan waits for it")
        await stopped?.value
        try await waitFor("the queued scan") { await rig.largeFiles.scanRoots.count == 3 && !state.largeFiles.isBusy }
        try check(state.queuedScans.isEmpty && state.largeFiles.phase == .found, "it runs once the stopped one has ended")
    }

    /// AC7.
    private static func aClosedReviewHoldsTheGateUntilHomebrewAnswers() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let cask = rig.state.cask
        await cask.loadOutdated()?.value
        await rig.cask.holdPreview()
        let preview = cask.openUpdate(["ghostty"])
        try await waitFor("the preview to reach its engine") { await rig.cask.heldPreviewCount == 1 }
        cask.close()
        try check(cask.flow == .idle && cask.holdsGate && rig.state.clean.scanBlocked && rig.state.runningWrite(besides: .clean) == "Homebrew",
                  "core still holds its gate, so a scan would be refused as busy")
        try check(rig.state.boardHold(for: .clean)?.show == nil, "there is no review left to show")
        await rig.cask.releasePreview()
        await preview?.value
        try check(!cask.holdsGate && !rig.state.clean.scanBlocked, "the answer frees it")
    }

    /// Scan Everything during an update: four tools scan, and Smart Clean, which Homebrew would disturb, says what it waited for.
    private static func scanEverythingRunsBesideHomebrewAndSaysWhatWaited() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let state = rig.state
        let run = try await startUpdates(rig)
        await state.scanEverything()?.value
        let steps = state.everything.steps
        try check(steps[.smartClean] == .held && steps.values.filter { $0 == .done }.count == 4, "only Smart Clean waits for Homebrew: \(steps)")
        guard case .results(let shown) = state.boardEverything(now: Date()).content else { return try check(false, "no results") }
        let line = "Smart Clean had to wait for Homebrew, so there may be more."
        func says(_ next: String) -> Bool {
            guard case .results(let results) = state.boardEverything(now: Date()).content else { return false }
            return results.notes.first == "\(line) \(next)" && !results.notes.contains(BoardEverythingSheet.missingLine)
        }
        try check(says("Scan again when it’s done."), "the sheet names what held it up: \(shown.notes)")
        state.queueScan(.clean)
        try check(says("Its scan is next."), "and asks for no scan that comes by itself")
        state.cancelQueuedScan(.clean)
        await rig.cask.release(report: ghostty)
        await run?.value
        try check(says("Scan again."), "nor for a wait once the update has ended")
        await state.scanEverything()?.value
        guard case .results(let after) = state.boardEverything(now: Date()).content else { return try check(false, "no results") }
        try check(state.everything.steps[.smartClean] == .done && !after.notes.contains { $0.hasPrefix(line) }, "and nothing waits after it: \(after.notes)")
    }

    private static func aKeptListWithNothingLeftNeverAsksForAQueuedScan() throws {
        try check(KeptList.allGoneText(scanning: false, queued: false).contains("Scan again"), "with no scan coming it asks for one")
        try check(KeptList.allGoneText(scanning: false, queued: true) == "Your scan is next. It starts by itself. You can close this.", "queued")
        try check(!KeptList.allGoneText(scanning: true, queued: false).contains("Scan again"), "nor while the scan runs")
    }
}
