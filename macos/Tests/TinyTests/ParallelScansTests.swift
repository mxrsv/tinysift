import Foundation
import TinyEngine

/// Scans of different features run together and a write waits for every scan
/// (AC-P7 to AC-P12). Scripted engines only: nothing is scanned or moved.
@MainActor enum ParallelScansTests {
    static func run() async throws {
        try await scansOfDifferentFeaturesRunTogether()
        try await stopEndsOnlyItsOwnScan()
        try await aWriteElsewhereHoldsEveryScan()
        try await aWriteWaitsForAScanElsewhere()
        try await theAppListLoadsBesideAScan()
        try await aScanStartedDuringTheConfirmationHoldsTheCleanAndKeepsTheReview()
        try await everyJobIsOnItsRow()
        try await eachCleanPageScansOnItsOwnRow()
        try await eachCleanPageKeepsItsOwnTicks()
        print("PASS: 9 parallel-scan checks (scans start together, nothing starts by itself, Stop is local, a write holds scans, a scan holds writes with its name, app list beside a scan and its retry counts as one, a scan during the confirmation, every job on its sidebar row, each Clean page scans on its own row, each Clean page keeps its own ticks)")
    }

    private struct Rig {
        let state: AppState
        let clean: FakeCleanEngine
        let storage: FakeStorageEngine
        let largeFiles: FakeLargeFilesEngine
        let uninstall: FakeUninstallEngine
        let cleanup: () -> Void
    }

    private static let root = "/a"
    private static let megabyte: UInt64 = 1_048_576

    private static func make() async -> Rig {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-parallel-\(UUID().uuidString)")
        let suite = "tiny-parallel-\(UUID().uuidString)"
        let clean = FakeCleanEngine(), storage = FakeStorageEngine(), largeFiles = FakeLargeFilesEngine()
        let uninstall = FakeUninstallEngine(marker: InFlightMarker(directory: directory))
        await storage.use(root, report: StorageTests.report(root, children: []))
        await largeFiles.use([file(0)])
        let state = AppState(cleanEngine: clean, storageEngine: storage, largeFilesEngine: largeFiles, uninstallEngine: uninstall,
                             browsersEngine: FakeBrowsersEngine(report: BrowsersPageTests.report()),
                             markerDirectory: directory, cleanDefaults: UserDefaults(suiteName: suite)!)
        return Rig(state: state, clean: clean, storage: storage, largeFiles: largeFiles, uninstall: uninstall, cleanup: {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        })
    }

    private static func file(_ index: Int) -> FfiLargeFile {
        FfiLargeFile(id: "l1-\(index)", path: "/Users/alice/Downloads/Cap-\(index).dmg", name: "Cap \(index) installer", group: "installers",
                     reason: "Cap is installed in Applications", freesBytes: 600 * megabyte, freesIsExact: true,
                     matchedAppPath: "/Applications/Cap.app")
    }

    private static func waitFor(_ what: String, _ condition: @escaping () async -> Bool) async throws {
        for _ in 0..<2_000 where !(await condition()) { try await Task.sleep(for: .milliseconds(1)) }
        let reached = await condition()
        try check(reached, "timed out waiting for \(what)")
    }

    /// Starts a Storage scan that answers only when `rig.storage.release(root)` is called.
    private static func holdStorageScan(_ rig: Rig) async throws -> Task<Void, Never>? {
        await rig.storage.hold(root)
        let scan = rig.state.storage.scan(root)
        try await waitFor("the Storage scan to reach its engine") { await rig.storage.heldCount == 1 }
        return scan
    }

    // MARK: Checks

    /// AC-P7, AC-P11: Clean's scan, then Storage's and Large Files' beside it; nothing but Clean starts from "Find space to clean".
    private static func scansOfDifferentFeaturesRunTogether() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        try check(rig.state.runningScans.isEmpty, "nothing scans in a new app")
        await rig.clean.holdDiscovery()
        let cleaning = rig.state.findSpaceToClean()
        try check(rig.state.clean.phase == .scanning && rig.state.runningScans == [.clean], "Find space to clean starts the Clean scan")
        let storageCalls = await rig.storage.scanned
        let largeFilesCalls = await rig.largeFiles.calls
        try check(storageCalls.isEmpty && largeFilesCalls.isEmpty && !rig.state.storage.isScanning && !rig.state.largeFiles.isScanning,
                  "Find space to clean starts no other scan")

        try check(!rig.state.storage.scanBlocked && !rig.state.largeFiles.scanBlocked, "Clean's scan turns no other scan button off")
        let storing = try await holdStorageScan(rig)
        try check(storing != nil && rig.state.storage.isScanning && rig.state.clean.phase == .scanning, "Storage scans while Clean scans")
        let large = rig.state.largeFiles.scan()
        try check(large != nil && rig.state.runningScans == [.clean, .storage, .largeFiles], "Large Files scans beside both")
        await large?.value
        try check(rig.state.largeFiles.phase == .found && rig.state.runningScans == [.clean, .storage], "one scan ending leaves the others running")

        // PS2: inside Clean a second scan still queues.
        let again = SmartCleanPlaces.scanIDs[0]
        try check(rig.state.clean.scan(categoryIDs: [again]) == nil && rig.state.clean.queuedScanIDs == [again], "a second Clean scan queues (SN6)")
        rig.state.clean.cancel()
        await rig.clean.releaseDiscovery()
        await cleaning?.value
        try check(rig.state.storage.isScanning, "the Storage scan outlives the Clean scan")
        try check(!rig.state.clean.scanBlocked, "a Storage scan does not hold a new Clean scan up")
        await rig.storage.release(root)
        await storing?.value
        try check(rig.state.runningScans.isEmpty, "every scan ended")
    }

    /// AC-P10: Stop on one screen leaves the other screen's scan alone, both ways.
    private static func stopEndsOnlyItsOwnScan() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        await rig.clean.holdDiscovery()
        let cleaning = rig.state.clean.scan()
        let storing = try await holdStorageScan(rig)
        rig.state.storage.cancel()
        try check(!rig.state.storage.isScanning && rig.state.clean.phase == .scanning, "Stop on Storage leaves the Clean scan running")
        await rig.storage.release(root)
        await storing?.value

        let again = try await holdStorageScan(rig)
        rig.state.clean.cancel()
        let storageToken = await rig.storage.lastToken
        try check(rig.state.storage.isScanning && storageToken?.isCancelled() == false, "Stop on Clean leaves the Storage scan running")
        await rig.clean.releaseDiscovery()
        await cleaning?.value
        await rig.storage.release(root)
        await again?.value
    }

    /// AC-P7: a write on another screen holds core's gate alone, so no scan starts; when it ends they may.
    private static func aWriteElsewhereHoldsEveryScan() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        await rig.state.largeFiles.scan()?.value
        rig.state.largeFiles.toggle("l1-0")
        try check(rig.state.runningWrite(besides: .storage) == nil && !rig.state.storage.scanBlocked, "nothing writes yet")
        // Large Files is working from the press to the confirmation: its preview and its move are one write to the other screens.
        let asking = rig.state.largeFiles.requestMove(present: { _, _ in })
        try check(asking != nil && rig.state.runningWrite(besides: .storage) == "Large Files" && rig.state.runningWrite(besides: .largeFiles) == nil,
                  "a Large Files move is a write to every other screen, not to its own")
        try check(rig.state.storage.scanBlocked && rig.state.storage.scan(root) == nil, "a Storage scan waits for a write elsewhere")
        try check(rig.state.storage.scanHeldReason == "Wait for Large Files to finish." && rig.state.largeFiles.scanHeldReason == nil,
                  "the held Scan names the write in its tooltip (status-display SR6, AC-S4)")
        try check(rig.state.clean.scanBlocked && rig.state.clean.scan() == nil && rig.state.clean.phase == .idle, "a Clean scan waits for a write elsewhere")
        await asking?.value
        let storageCalls = await rig.storage.scanned
        let cleanCalls = await rig.clean.callLog
        try check(storageCalls.isEmpty && !cleanCalls.contains("discover"), "a refused scan never reaches core")
        try check(!rig.state.storage.scanBlocked && !rig.state.clean.scanBlocked, "both may scan once the write is over")
        try check(rig.state.storage.scanHeldReason == nil, "no write, no tooltip")
    }

    /// AC-P9: while another feature scans, every control that starts a write is held up and says which scan.
    private static func aWriteWaitsForAScanElsewhere() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        await rig.state.largeFiles.scan()?.value
        rig.state.largeFiles.toggle("l1-0")
        await rig.state.uninstall.list()?.value
        let discord = rig.state.uninstall.apps[0]
        try check(rig.state.largeFiles.canMove && rig.state.largeFiles.moveBlockedReason == nil && SmartCleanStatus.of(rig.state.clean).cleanHeldBy == nil,
                  "nothing scans, so nothing is held up")

        let storing = try await holdStorageScan(rig)
        let held = "Storage is scanning"
        let smart = SmartCleanStatus.of(rig.state.clean)
        try check(rig.state.clean.scanElsewhere() == held && smart.cleanHeldBy == held && smart.inertReason == nil,
                  "Clean's button names the Storage scan, and the cards still tick")
        try check(rig.state.clean.requestMove() == nil && rig.state.clean.error?.message == ActionCopy.waitsForScan(held),
                  "a Clean that reaches the state anyway is refused in words, and nothing is sent")
        let refusedMove = rig.state.largeFiles.requestMove(present: { _, _ in })
        try check(!rig.state.largeFiles.canMove && rig.state.largeFiles.moveBlockedReason == held && refusedMove == nil,
                  "Move to Trash waits and names the scan")
        try check(rig.state.uninstall.scanElsewhere() == held && rig.state.uninstall.openReview(discord) == nil && rig.state.uninstall.phase == .closed,
                  "an uninstall review waits and names the scan")
        try check(rig.state.cask.scanElsewhere() == held, "Install and Update name the scan")
        let moves = await rig.largeFiles.calls
        let previews = await rig.uninstall.previewCount
        try check(!moves.contains("preview") && previews == 0, "a held-up write never reaches core")

        await rig.storage.release(root)
        await storing?.value
        try check(rig.state.clean.scanElsewhere() == nil && rig.state.largeFiles.canMove && rig.state.cask.scanElsewhere() == nil,
                  "the controls come back when the scan ends")
        await rig.state.uninstall.openReview(discord)?.value
        try check(rig.state.uninstall.phase == .reviewing, "the review opens once the scan is over")

        // A feature's own scan is not "elsewhere": its own state says so in its own words.
        await rig.clean.holdDiscovery()
        let cleaning = rig.state.clean.scan()
        let own = SmartCleanStatus.of(rig.state.clean)
        try check(rig.state.clean.scanElsewhere() == nil && own.inertReason == "A scan is running" && own.cleanHeldBy == nil,
                  "Clean's own scan keeps Clean's own line")
        try check(rig.state.largeFiles.moveBlockedReason == "Clean is scanning", "Large Files names the Clean scan")
        rig.state.clean.cancel()
        await rig.clean.releaseDiscovery()
        await cleaning?.value
    }

    /// AC-P8: the installed-apps list is a scan of its own, so it loads while another feature scans; a busy core is still a wait.
    private static func theAppListLoadsBesideAScan() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let storing = try await holdStorageScan(rig)
        await rig.state.uninstall.list()?.value
        try check(rig.state.uninstall.apps.count == 2 && !rig.state.uninstall.isWaitingToList, "the app list loads while Storage scans")
        await rig.storage.release(root)
        await storing?.value
        await rig.uninstall.failList(with: .Busy)
        await rig.state.uninstall.list()?.value
        try check(rig.state.uninstall.isWaitingToList, "core's busy answer (a write holds the gate) is still a wait, not a failure")
        // The retry reads the list while the screen still says Waiting: it holds the Apps slot all the same.
        await rig.uninstall.failList(with: nil)
        let retry = rig.state.uninstall.listIfNeeded()
        try check(retry != nil && rig.state.uninstall.isWaitingToList && rig.state.runningScans == [.appList]
                  && rig.state.clean.scanElsewhere() == "The app list is loading", "a retry of the waiting list holds writes up like any list read")
        await retry?.value
        try check(rig.state.runningScans.isEmpty && rig.state.clean.scanElsewhere() == nil, "and frees them when it ends")
    }

    /// A scan that starts elsewhere while Clean's confirmation is open: confirming sends nothing and costs no review.
    private static func aScanStartedDuringTheConfirmationHoldsTheCleanAndKeepsTheReview() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        await rig.state.clean.scan()?.value
        var asked: String?
        await rig.state.clean.confirmPreview { _, previewId in asked = previewId }?.value
        guard let previewId = asked else { throw CheckFailure(message: "the fixture scan offers a Clean to confirm") }
        let storing = try await holdStorageScan(rig)
        let run = rig.state.clean.finishConfirmation(true, previewId: previewId)
        let executed = await rig.clean.executed
        try check(run == nil && executed.isEmpty && rig.state.clean.phase == .ready, "the confirmed Clean is not sent while Storage scans")
        try check(rig.state.clean.error?.message == ActionCopy.waitsForScan("Storage is scanning") && rig.state.clean.error?.needsRescan == false
                  && rig.state.clean.preview?.previewId == previewId, "it says which scan, and the review and its preview stay")
        await rig.storage.release(root)
        await storing?.value
        var again: String?
        await rig.state.clean.confirmPreview { _, id in again = id }?.value
        await rig.state.clean.finishConfirmation(true, previewId: again ?? "")?.value
        let sent = await rig.clean.executed
        try check(sent.count == 1, "the same Clean runs once the scan is over")
    }

    /// status-display AC-S1: every running job shows on its own CLEAN row, a finished one stays until its page is open,
    /// and the page that is open counts as seen. There is no banner (SD26).
    private static func everyJobIsOnItsRow() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let state = rig.state
        try check(state.sidebarMark(of: state.cleanRow) == nil && state.sidebarMark(of: .storage) == nil && state.sidebarMark(of: .apps) == nil,
                  "an idle row draws nothing (SD22)")
        await rig.clean.holdDiscovery()
        let cleaning = state.findSpaceToClean()
        state.screen = .overview
        try check(state.sidebarMark(of: state.cleanRow) == .running(count: 1), "Clean's scan is a spinner on its row (SD28)")
        let storing = try await holdStorageScan(rig)
        let large = state.largeFiles.scan()
        try check(state.sidebarMark(of: .storage) == .running(count: 1) && state.sidebarMark(of: .largeFiles) == .running(count: 1),
                  "Storage Explorer and Large Files each carry their own scan (LF1)")
        await large?.value
        guard case .result? = state.sidebarMark(of: .largeFiles) else { throw CheckFailure(message: "Large Files' finished scan stays on its row") }
        try check(state.sidebarMark(of: .storage) == .running(count: 1), "the other row keeps running")
        await rig.storage.release(root)
        await storing?.value
        guard case .result? = state.sidebarMark(of: .storage) else { throw CheckFailure(message: "a scan finished elsewhere leaves its result (SD17)") }
        state.screen = .storage
        try check(state.sidebarMark(of: .storage) == nil, "the open page shows its own result")
        state.screen = .overview
        try check(state.sidebarMark(of: .storage) == nil, "a result seen once does not come back")
        rig.state.clean.cancel()
        await rig.clean.releaseDiscovery()
        await cleaning?.value
        try check(!state.cleanFeatureWrites, "no write runs, so a quit's running line may show")
        try check(Set(RunningScan.allCases.map(\.holdsUp)).count == RunningScan.allCases.count, "every scan holds a write up in its own words")
    }

    /// Independent page scans (IS1, AC2): Smart Clean, Projects and Browsers each scan on a state of their own. With Smart Clean's scan
    /// running, a Browsers or a Projects scan starts its own Clean scan at once (no queue, no wait), and each runs on its own row only.
    private static func eachCleanPageScansOnItsOwnRow() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let state = rig.state
        state.screen = .overview
        await rig.clean.stopHeldDiscoveryWhenCancelled()
        await rig.clean.holdDiscovery()
        SmartCleanRefreshPageRules.scan(state.clean)
        try check(state.clean.phase == .scanning, "Smart Clean's scan runs")
        try check(state.sidebarJobs(of: state.cleanRow) == [.reading], "on Smart Clean's row")
        try check(state.sidebarJobs(of: .browsers).isEmpty && state.sidebarJobs(of: .projects).isEmpty,
                  "and on no other: \(state.sidebarJobs(of: .browsers)) \(state.sidebarJobs(of: .projects))")
        let operation = state.clean.operation

        let browsers = state.browsers.scan()
        try check(browsers != nil && state.browsers.clean.phase == .scanning, "a Browsers scan runs its own Clean scan beside it")
        let projects = state.projects.scan()
        try check(projects != nil && state.projects.isScanning && state.projects.clean.phase == .scanning,
                  "a Projects scan runs its own Clean scan beside both")
        try check(state.clean.operation == operation && state.clean.queuedScanIDs.isEmpty,
                  "neither page touches or queues Smart Clean's scan")
        try check(state.sidebarJobs(of: state.cleanRow) == [.reading], "Smart Clean's row shows its scan only: \(state.sidebarJobs(of: state.cleanRow))")
        try check(state.sidebarJobs(of: .browsers) == [.reading], "the Browsers row shows its scan")
        try check(state.sidebarJobs(of: .projects) == [.reading], "the Projects row shows its scan")

        state.projects.cancel()
        try check(state.clean.phase == .scanning && state.browsers.clean.phase == .scanning, "Stop on Projects stops only Projects' scan")
        await rig.clean.releaseDiscovery()
        await browsers?.value
        await projects?.value
        try await waitFor("Smart Clean's scan to end") { await MainActor.run { state.clean.phase != .scanning } }
        try check(state.projects.phase == .idle && state.projects.clean.discovery == nil,
                  "Projects' scan stopped, back to idle and not a failure: \(state.projects.phase)")
        try check(state.clean.discovery != nil && state.browsers.clean.discovery != nil, "the other two ended with their results")
        try check(state.sidebarJobs(of: state.cleanRow).isEmpty && state.sidebarJobs(of: .browsers).isEmpty
                  && state.sidebarJobs(of: .projects).isEmpty, "every row ends idle")
    }

    /// IS3, AC4: each page keeps its own ticks. Ticking on Projects leaves Smart Clean's and Browsers' selections as they were, and the
    /// reverse.
    private static func eachCleanPageKeepsItsOwnTicks() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let state = rig.state
        typealias T = CleanTests
        await rig.clean.useCategories([
            T.category("user-caches", candidates: [T.candidate("cache")]),
            T.category("node-modules", risk: .review, candidates: [T.candidate("modules", risk: .review)])])
        await state.clean.scan(categoryIDs: ["user-caches"])?.value
        await state.browsers.clean.scan(categoryIDs: ["user-caches"])?.value
        await state.projects.clean.scan(categoryIDs: ["node-modules"])?.value
        try check(state.projects.clean.categories.contains { $0.id == "node-modules" }, "the Projects state has its own result")
        let smartTicks = state.clean.selection
        let browsersTicks = state.browsers.clean.selection
        state.projects.clean.setTicks(of: ["modules"], to: state.projects.clean.selection.contains("modules") ? [] : ["modules"])
        try check(state.clean.selection == smartTicks, "a tick on Projects leaves Smart Clean's ticks")
        try check(state.browsers.clean.selection == browsersTicks, "and Browsers' ticks")
        let projectsTicks = state.projects.clean.selection
        state.clean.setTicks(of: ["cache"], to: state.clean.selection.contains("cache") ? [] : ["cache"])
        try check(state.clean.selection != smartTicks, "Smart Clean's tick changed")
        try check(state.projects.clean.selection == projectsTicks, "a tick on Smart Clean leaves Projects' ticks")

        // A page's run removes a path Smart Clean's result also holds: Smart Clean drops it from its ticks and figures at once.
        state.clean.setTicks(of: ["cache"], to: ["cache"])
        guard let path = state.clean.categories.flatMap(\.candidates).first(where: { $0.id == "cache" })?.path else {
            throw CheckFailure(message: "Smart Clean holds the cache item")
        }
        try check(state.browsers.clean.categories.flatMap(\.candidates).contains { $0.id == "cache" }, "Browsers holds the same item")
        state.projects.clean.removedPaths([path])
        try check(!state.clean.selection.contains("cache") && state.clean.goneIDs.contains("cache"),
                  "what another page removed leaves Smart Clean's ticks and figures: \(state.clean.selection.sorted())")
        try check(state.browsers.clean.goneIDs.contains("cache"), "and Browsers' figures")
        try check(state.projects.clean.removedElsewhereIDs.isEmpty, "the state that removed it keeps only its own run's record")

        // CA2: a page's ticks hold a scheduled scan back, as Smart Clean's do.
        for clean in [state.clean] + state.pageCleanStates { clean.setTicks(of: Set(clean.selection), to: []) }
        state.visible = false
        try check(state.isQuietForScheduledScan, "nothing ticked anywhere: a scheduled scan may run")
        state.projects.clean.setTicks(of: ["modules"], to: ["modules"])
        try check(!state.isQuietForScheduledScan, "ticks on Projects hold the scheduled scan back")

        // A Kept rule written on one state makes every other state with results read the shared rules again.
        state.clean.rulesChanged()
        try check(state.projects.clean.protection.work != nil && state.browsers.clean.protection.work != nil,
                  "both pages read the rules again after Smart Clean's rule write")
    }
}
