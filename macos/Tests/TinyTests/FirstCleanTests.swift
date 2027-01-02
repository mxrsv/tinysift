import Foundation
import TinyEngine

/// The first clean in the welcome (spec 2026-12-24-onboarding-and-tour, Part C): one card that scans, cleans and says what was freed.
@MainActor enum FirstCleanTests {
    private typealias T = CleanTests

    static func run() async throws {
        defer { FirstCleanSwitch.override = nil }
        FirstCleanSwitch.override = true
        try theSwitchPicksTheWelcome()
        try await theFirstLookAsksNothing()
        try await aFirstLookIsNotTheWholeScan()
        try await theCardCleansInPlace()
        try await nothingIsRemovedWithoutTheYes()
        try await whatCannotRunSaysWhy()
        try await accessScansEverything()
        try await lateAccessScansTheRest()
        try await theLowSpaceNoticeWorksAfterIt()
        try whatElseOpensEndsIt()
        try theRelaunchGoesOn()
        print("PASS: 11 first clean checks (the switch; the first look leaves out what macOS asks about; the next scan still asks; the card cleans in place; no run without the yes; failures said; access scans all, also late; the low space notice; a sheet ends it; the relaunch)")
    }

    private static let found = [
        T.category("user-caches", candidates: [T.candidate("uc-1", size: 300, path: "/c/uc-1"), T.candidate("uc-2", size: 200, path: "/c/uc-2")]),
        T.category("user-logs", candidates: [T.candidate("lg-1", size: 100, path: "/l/lg-1")]),
        T.category("huggingface", candidates: [T.candidate("hf-1", size: 900, path: "/m/hf-1")]),
        T.category("downloads-old", risk: .review, candidates: [T.candidate("dl-1", risk: .review, size: 700, path: "/d/dl-1")]),
    ]

    /// Full Disk Access as a probe reads it, turned on in the middle of a check.
    private final class Access: @unchecked Sendable { var isOn = false }

    private static func make(access: Bool = false) async -> (AppState, FakeCleanEngine, () -> Void) {
        let made = GuidedCleanTests.make(fullDisk: access ? .observed("read") : .blocked("blocked"))
        await made.1.useCategories(found)
        return made
    }

    private static func until(_ condition: () async -> Bool) async throws {
        for _ in 0..<400 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw CheckFailure(message: "the card never reached the state the check waits for")
    }

    private static func theSwitchPicksTheWelcome() throws {
        let (state, _, cleanup) = GuidedCleanTests.make(fullDisk: .blocked("blocked"))
        defer { cleanup() }
        FirstCleanSwitch.override = false
        state.startWelcome()
        try check(state.guidedCard == .welcome && state.firstCleanStage == nil && state.guidedCovers, "off: the five cards")
        state.guidedEnd()
        FirstCleanSwitch.override = true
        state.startWelcome()
        try check(state.guidedCard == nil && state.firstCleanStage == .welcome && state.guidedCovers, "on: the one card")
        state.firstCleanEnd()
        try check(!state.guidedCovers, "Skip leaves the board")
    }

    private static func theFirstLookAsksNothing() async throws {
        let offered = Set(CleanCatalog.smartCleanIDs(projectsOn: false))
        try check(FirstClean.leavesOut.isSubset(of: offered), "every place left out is one Smart Clean scans")
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        state.startWelcome()
        let none = await engine.callLog
        try check(none.isEmpty, "the welcome scans nothing")
        state.firstCleanScan()
        try check(state.firstCleanStage == .scanning && state.boardSheet == nil, "the scan shows in the card, not in a sheet")
        try await until { state.firstCleanStage == .found }
        let asked = Set(await engine.requestedIDs.first ?? [])
        try check(!asked.isEmpty && asked.isDisjoint(with: FirstClean.leavesOut), "no place macOS asks about or keeps: \(asked.sorted())")
        try check(asked.union(FirstClean.leavesOut).isSuperset(of: state.clean.smartScanSet), "and everything else")
        guard case .found(let result, let asksAccess, let held, _)? = state.firstCleanModel(now: Date())?.body else { throw CheckFailure(message: "no result") }
        try check(result.groups.map(\.id) == ["user-caches", "logs"] && result.figure == CleanCopy.bytes(600), "what is ticked, largest first: \(result)")
        try check(result.comesBack && result.findsMore && asksAccess && held == nil, "the model is left to the person, and access is offered: \(result)")
        try check(FirstCleanFound.items(of: "user-caches", clean: state.clean).map(\.size) == [CleanCopy.bytes(300), CleanCopy.bytes(200)], "an open group lists its items")
        state.clean.setTicks(of: ["hf-1"], to: ["hf-1"])
        try check(!FirstCleanFound.make(clean: state.clean).comesBack, "a ticked model is not made again, so the card does not say it is")
    }

    private static func aFirstLookIsNotTheWholeScan() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        state.startWelcome()
        state.firstCleanScan()
        try await until { state.firstCleanStage == .found }
        await state.clean.scan(categoryIDs: ["user-caches"])?.value
        let rescanned = Set(await engine.requestedIDs.last ?? [])
        try check(rescanned.contains("user-caches") && rescanned.isDisjoint(with: FirstClean.leavesOut), "a rescan of one kind brings none it left out: \(rescanned.sorted())")
        state.clean.scan(categoryIDs: ["user-logs"])
        state.clean.firstLookScan()
        try await until { await engine.requestedIDs.last?.contains("user-caches") == true && state.clean.phase == .ready }
        let queued = Set(await engine.requestedIDs.last ?? [])
        let looked = state.clean.firstLook
        state.clean.firstLook = nil
        state.clean.scan(categoryIDs: ["user-logs"])
        state.clean.firstLookScan()
        state.clean.cancel()
        try check(state.clean.firstLook == nil, "a Stop before it starts leaves no first look behind")
        try await until { state.clean.phase == .ready }
        state.clean.firstLook = looked
        try check(queued.isDisjoint(with: FirstClean.leavesOut), "nor does a first look that waited: \(queued.sorted())")
        state.firstCleanEnd()
        try check(SmartCleanStatus.of(state.clean).mode == .results, "the tile keeps what was found")
        try check(state.clean.lastScan == nil, "it is no scan of the whole Mac")
        state.boardScanSmartClean()
        try check(state.boardAsksInSheet, "Scan Again still asks about Full Disk Access")
        state.permissions.scanWithoutAccess()
        await state.boardScanSmartClean()?.value
        let last = Set(await engine.requestedIDs.last ?? [])
        try check(last.isSuperset(of: state.clean.smartScanSet) && state.clean.firstLook == nil && state.clean.lastScan != nil, "then the whole scan takes its place")
    }

    private static func theCardCleansInPlace() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        await engine.streamRemoval()
        state.startWelcome()
        state.firstCleanScan()
        try await until { state.firstCleanStage == .found }
        var sheets: [BoardSheet.Kind] = []
        state.boardRequestClean(present: { _, _, _, decide in decide(true) })
        try await until {
            if let kind = state.boardSheet?.kind { sheets.append(kind) }
            return state.firstCleanStage == .done
        }
        // The run's end is handled a turn after its report.
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(5)) }
        try check(state.firstCleanStage == .done && state.boardSheet == nil && sheets.isEmpty, "the card says it, and no Result sheet opens: \(sheets)")
        let previewed = Set(await engine.previewRequests.last ?? [])
        try check(previewed == ["uc-1", "uc-2", "lg-1"], "Clean took exactly what the card listed: \(previewed)")
        guard case .done(let result, _)? = state.firstCleanModel(now: Date())?.body else { throw CheckFailure(message: "no report") }
        try check(result.figures.first?.text == CleanCopy.bytes(600), "with what the run reports: \(result.figures)")
        state.firstCleanEnd()
        try check(state.firstCleanStage == nil && state.boardSheet == nil, "Done leaves the board")
    }

    private static func nothingIsRemovedWithoutTheYes() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        state.startWelcome()
        state.firstCleanScan()
        try await until { state.firstCleanStage == .found }
        var answered = false
        state.boardRequestClean(present: { _, _, _, decide in
            decide(false)
            answered = true
        })
        try await until { answered }
        try check(state.firstCleanStage == .found, "Cancel goes back to the result")
        await engine.holdPreviews()
        var shown = false
        state.boardRequestClean(present: { _, _, _, decide in
            shown = true
            decide(false)
        })
        state.firstCleanEnd()
        await engine.releasePreviews()
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(5)) }
        state.startWelcome()
        state.firstCleanScan()
        try await until { state.firstCleanStage == .found }
        await engine.holdPreviews()
        state.boardRequestClean(present: { _, _, _, decide in
            shown = true
            decide(false)
        })
        state.firstCleanFindMore()
        await engine.releasePreviews()
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(5)) }
        try check(!shown && state.firstCleanStage == .access, "so does Find More")
        try check(!shown, "Not Now drops a Clean whose confirmation is not up yet")
        let log = await engine.callLog
        try check(!log.contains("execute"), "nothing ran: \(log)")
    }

    private static func whatCannotRunSaysWhy() async throws {
        let access = Access()
        let (state, engine, cleanup) = GuidedCleanTests.make(fullDisk: access.isOn ? .observed("read") : .blocked("blocked"))
        defer { cleanup() }
        await engine.useCategories(found)
        await engine.failDiscover(with: .Operation(detail: "broken"))
        state.startWelcome()
        state.firstCleanScan()
        try await until { state.clean.scanFailed }
        try check(state.firstCleanStage == .welcome && state.firstCleanModel(now: Date())?.note != nil, "a failed scan is back at the welcome, and says so")
        await engine.failDiscover(with: nil)
        await engine.failExecute(with: .PreviewInvalid(detail: "the folder changed"))
        state.firstCleanScan()
        try await until { state.firstCleanStage == .found }
        try check(state.firstCleanModel(now: Date())?.note == nil, "the next scan clears it")
        state.boardRequestClean(present: { _, _, _, decide in decide(true) })
        try await until { state.clean.error != nil && state.firstCleanStage == .found }
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(5)) }
        try check(state.boardSheet == nil && state.firstCleanModel(now: Date())?.note != nil, "a clean that threw says so on the result, with no sheet over it")
        guard case .found(_, _, _, let rescans)? = state.firstCleanModel(now: Date())?.body else { throw CheckFailure(message: "no result") }
        try check(rescans, "and its button scans again")
        access.isOn = true
        state.permissions.refresh()
        try await until { state.guidedHasAccess }
        try check(!state.firstCleanOwesScan, "access that comes now does not scan over what went wrong")
    }

    private static func accessScansEverything() async throws {
        let (state, engine, cleanup) = await make(access: true)
        defer { cleanup() }
        state.startWelcome()
        state.firstClean.go(to: .access)
        state.firstCleanAccessChanged()
        try check(state.firstCleanStage == .scanning, "access that comes while its card stands scans at once")
        try await until { state.firstCleanStage == .found }
        let asked = Set(await engine.requestedIDs.last ?? [])
        try check(asked.isSuperset(of: state.clean.smartScanSet) && state.clean.firstLook == nil, "the whole scan")
        guard case .found(_, let asksAccess, _, _)? = state.firstCleanModel(now: Date())?.body else { throw CheckFailure(message: "no result") }
        try check(!asksAccess, "and nothing is left to ask")
        let scans = await engine.discoveryCount
        state.firstCleanAccessChanged()
        try check(state.firstCleanStage == .found, "a whole result is not scanned again")
        let after = await engine.discoveryCount
        try check(after == scans, "no second scan")
    }

    private static func lateAccessScansTheRest() async throws {
        let access = Access()
        let (state, engine, cleanup) = GuidedCleanTests.make(fullDisk: access.isOn ? .observed("read") : .blocked("blocked"))
        defer { cleanup() }
        await engine.useCategories(found)
        state.startWelcome()
        state.firstCleanScan()
        // The switch is turned on while it scans.
        access.isOn = true
        state.permissions.refresh()
        try await until { state.firstCleanStage == .found }
        guard case .found(_, let asksAccess, _, _)? = state.firstCleanModel(now: Date())?.body else { throw CheckFailure(message: "no result") }
        try check(state.firstCleanOwesScan && asksAccess, "what was left out is still owed")
        await engine.holdPreviews()
        var answer: ((Bool) -> Void)?
        state.boardRequestClean(present: { _, _, _, decide in answer = decide })
        try check(!state.firstCleanOwesScan, "never under a Clean on its way to its confirmation")
        await engine.releasePreviews()
        try await until { answer != nil }
        let scans = await engine.discoveryCount
        state.firstCleanAccessChanged()
        let during = await engine.discoveryCount
        try check(!state.firstCleanOwesScan && during == scans && state.clean.isAsking, "nor under the confirmation")
        answer?(false)
        try await until { state.firstCleanOwesScan }
        state.firstCleanAccessChanged()
        try await until { state.firstCleanStage == .found }
        try check(!state.firstCleanOwesScan && state.clean.firstLook == nil && state.clean.lastScan != nil, "Cancel, then the whole scan, once")
    }

    private static func theLowSpaceNoticeWorksAfterIt() async throws {
        var passed: TimeInterval = 0
        let (state, engine, cleanup) = GuidedCleanTests.make(fullDisk: .blocked("blocked"), now: { Date().addingTimeInterval(passed) })
        defer { cleanup() }
        await engine.useCategories(found)
        await engine.streamRemoval()
        state.settings.lowSpaceAction = .ask
        try check(state.lowSpaceWaitsForFirstScan, "before any clean it waits")
        state.startWelcome()
        state.firstCleanScan()
        try await until { state.firstCleanStage == .found }
        state.boardRequestClean(present: { _, _, _, decide in decide(true) })
        try await until { state.firstCleanStage == .done }
        // A run's result holds every scan that starts by itself for a day.
        passed = CleanState.touchHolds + 60
        try check(!state.isQuietForLowSpace, "no scan takes the report from under the card")
        state.visible = false
        try check(state.isQuietForLowSpace, "a window closed on the report holds nothing back")
        await state.startLowSpaceScan()?.value
        try check(state.firstCleanStage == nil, "the card goes before its report does")
        state.visible = true
        try check(!state.lowSpaceWaitsForFirstScan, "after the card's clean Ask me works without access")
        LowSpaceCleanSwitch.override = true
        defer { LowSpaceCleanSwitch.override = nil }
        state.settings.lowSpaceAction = .clean
        try check(state.lowSpaceWaitsForFirstScan, "what cleans by itself still waits for the whole scan")
        state.settings.lowSpaceAction = .ask
        await state.startLowSpaceScan()?.value
        let asked = Set(await engine.requestedIDs.last ?? [])
        try check(!asked.isEmpty && asked.isDisjoint(with: FirstClean.leavesOut), "it reads nothing macOS asks about: \(asked.sorted())")
        try check(state.clean.firstLookRecord != nil && state.clean.lastScan == nil, "its find is kept for the notice, not as the last scan")
    }

    private static func whatElseOpensEndsIt() throws {
        let (state, _, cleanup) = GuidedCleanTests.make(fullDisk: .blocked("blocked"))
        defer { cleanup() }
        state.startWelcome()
        state.openDiskSheet()
        try check(state.firstClean.step == nil && state.boardSheet == .disk, "a sheet takes its place")
        state.boardSheet = nil
        try check(!state.guidedCovers, "and it does not come back")
    }

    private static func theRelaunchGoesOn() throws {
        let (state, _, cleanup) = GuidedCleanTests.make(fullDisk: .blocked("blocked"))
        defer { cleanup() }
        state.startWelcome()
        state.firstCleanFindMore()
        state.firstCleanOpenSettings()
        try check(state.firstCleanStage == .access && state.permissions.openedSettingsFor == .fullDiskAccess, "the card stays while System Settings is open")
        state.firstClean.go(to: .welcome)
        state.resumeWelcome()
        try check(state.firstCleanStage == .access, "still without access: its card again")
        state.firstClean.go(to: .welcome)
        state.resumeWelcome()
        try check(state.firstCleanStage == .welcome, "once")
        state.firstCleanOpenSettings()
        state.resumeWelcome(now: Date().addingTimeInterval(86_400))
        try check(state.firstCleanStage == .welcome, "and not a day later")
        state.firstCleanOpenSettings()
        state.firstCleanBack()
        try check(!state.firstClean.takeResume() && state.firstCleanStage == .welcome, "Back forgets it, and with nothing found it is the welcome")
        state.firstCleanOpenSettings()
        state.resumeWelcome(yielding: true)
        try check(!state.firstClean.takeResume(), "another scan going on forgets it too")
        state.firstCleanOpenSettings()
        state.firstCleanEnd()
        try check(!state.firstClean.takeResume(), "so does leaving")
    }
}
