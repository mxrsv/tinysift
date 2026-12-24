import Foundation
import TinyEngine

/// The guided first clean (spec 2026-12-24-onboarding-and-tour): every scan a person starts shows in the Smart Clean sheet, and the flow
/// goes welcome, scan, choose, Clean without scanning or cleaning by itself.
@MainActor enum GuidedCleanTests {
    static func run() async throws {
        ScanInSheetSwitch.override = true
        GuidedCleanSwitch.override = true
        defer {
            ScanInSheetSwitch.override = nil
            GuidedCleanSwitch.override = nil
        }
        try onlyAFreshInstallIsWelcomed()
        try await theQuestionStandsInTheSheet()
        try await theFlowEndsWithNothingToChoose()
        try await anotherSheetEndsTheFlow()
        try accessIsAskedAfterTheWelcome()
        try theFlowOutlivesTheRelaunch()
        print("PASS: 6 guided clean checks (only a fresh install; access asked after the welcome; the question and the scan in the sheet; nothing found ends it; another sheet ends it; the relaunch keeps it)")
    }

    private static func onlyAFreshInstallIsWelcomed() throws {
        try check(GuidedClean.isFreshInstall(storedKeys: []), "no key of the app's: a fresh install")
        try check(!GuidedClean.isFreshInstall(storedKeys: [PermissionsState.introKey]), "a launch before this one left its key")
        try check(!GuidedClean.isFreshInstall(storedKeys: [AppSettings.Key.look]), "so did a stored look")
    }

    private static func theQuestionStandsInTheSheet() async throws {
        let (state, engine, cleanup) = make(fullDisk: .blocked("blocked"))
        defer { cleanup() }
        state.guided.go(to: .welcome)
        try check(state.guidedStep == .welcome, "the welcome shows on the board")
        state.guidedBegin()
        try check(state.guidedStep == .open && state.boardSheet == nil, "Get Started points at Smart Clean's tile and opens nothing")
        openFromTile(state)
        try check(state.guidedStep == .scan && state.boardSheet?.kind == .review, "pressing the tile opens the sheet at the scan")
        var log = await engine.callLog
        try check(log.isEmpty, "and scans nothing")
        let none = state.boardScanSmartClean()
        state.guidedScanPressed()
        try check(none == nil && state.boardAsksInSheet && !state.boardScanAsking, "the question stands in the sheet, not under the tile")
        try check(state.guidedStep == nil && state.guided.step == .choose, "no step shows over the question")
        state.permissions.scanWithoutAccess()
        let scan = state.boardScanSmartClean()
        try check(state.boardSheet?.kind == .review && state.clean.phase == .scanning, "the scan runs in the sheet")
        state.boardSheet = nil
        state.guidedSheetChanged()
        try check(state.clean.phase == .scanning && state.guided.step == .choose, "closing the sheet stops neither the scan nor the flow")
        await scan?.value
        log = await engine.callLog
        try check(log.allSatisfy { $0 == "discover" }, "the flow asks for no preview and no Clean: \(log)")
    }

    private static func theFlowEndsWithNothingToChoose() async throws {
        let (state, _, cleanup) = make(fullDisk: .observed("read"))
        defer { cleanup() }
        state.guidedBegin()
        openFromTile(state)
        let scan = state.boardScanSmartClean()
        state.guidedScanPressed()
        state.boardStopSmartClean()
        await scan?.value
        state.guidedPhaseChanged()
        try check(state.guided.step == nil, "a stopped scan ends the flow")
    }

    private static func anotherSheetEndsTheFlow() async throws {
        let (state, _, cleanup) = make(fullDisk: .observed("read"))
        defer { cleanup() }
        state.guidedBegin()
        state.openDiskSheet()
        state.guidedSheetChanged()
        try check(state.guided.step == nil && state.boardSheet == .disk, "what was asked for opens and the flow ends")
    }

    private static func accessIsAskedAfterTheWelcome() throws {
        let (state, _, cleanup) = make(fullDisk: .blocked("blocked"))
        defer { cleanup() }
        try check(GuidedClean.Step.tour == [.open, .scan, .choose, .clean], "the dots count the tour's four steps, not the welcome")
        state.guided.go(to: .welcome)
        state.guidedStart()
        try check(state.permissions.sheet == .guide(.fullDiskAccess) && state.guidedStep == nil, "Get Started opens the guide, and no step shows over it")
        state.permissions.dismiss()
        state.guidedPermissionChanged()
        try check(state.guidedStep == .open && state.boardScanAsks, "Not Now goes on to the tile, and the first scan still asks")
        try check(state.guided.takeResume() == nil, "a later quit does not bring the flow back")
        let (granted, _, clean) = make(fullDisk: .observed("read"))
        defer { clean() }
        granted.guided.go(to: .welcome)
        granted.guidedStart()
        try check(granted.permissions.sheet == nil && granted.guidedStep == .open, "with access already there nothing asks")
    }

    private static func theFlowOutlivesTheRelaunch() throws {
        let name = "tinysift-guided-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let before = GuidedClean(defaults: defaults)
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        before.keepForRelaunch(now: now)
        try check(GuidedClean(defaults: defaults).takeResume(now: now) == nil, "outside the flow nothing is kept")
        before.go(to: .choose)
        before.keepForRelaunch(now: now)
        let after = GuidedClean(defaults: defaults)
        try check(after.takeResume(now: now) == .choose && after.takeResume(now: now) == nil, "the kept flow goes on once")
        before.keepForRelaunch(now: now)
        try check(after.takeResume(now: now.addingTimeInterval(86_400)) == nil, "and not a day later")
    }

    /// The tile's press during the tour, and the window's answer to the sheet it opens.
    private static func openFromTile(_ state: AppState) {
        state.openReviewSheet(.top)
        state.guidedSheetChanged()
    }

    private static func make(fullDisk: PermissionObservation) -> (AppState, FakeCleanEngine, () -> Void) {
        let name = "tinysift-guided-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        let engine = FakeCleanEngine()
        let permissions = PermissionsState(
            defaults: defaults,
            probes: PermissionProbes(fullDiskAccess: { fullDisk }, finderAutomation: { .observed("allowed") }),
            open: { _ in true })
        permissions.beginLaunch()
        let state = AppState(cleanEngine: engine, markerDirectory: directory, permissions: permissions, cleanDefaults: defaults)
        return (state, engine, {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        })
    }
}
