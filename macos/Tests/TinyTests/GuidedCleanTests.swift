import Foundation
import TinyEngine

/// Onboarding (spec 2026-12-24-onboarding-and-tour): every scan a person starts shows in the Smart Clean sheet, and the cards go
/// welcome, scan, clean, access without scanning or cleaning anything.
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
        try await theCardsGoThroughOnce()
        try accessIsTheLastCard()
        try whatIsOpenedEndsTheCards()
        try theLastCardOutlivesTheRelaunch()
        print("PASS: 6 onboarding checks (only a fresh install; the question and the scan in the sheet; four cards in order and no scan; access asked last, and not where granted; a sheet ends the cards; the relaunch keeps the last card)")
    }

    private static func onlyAFreshInstallIsWelcomed() throws {
        try check(GuidedClean.isFreshInstall(storedKeys: []), "no key of the app's: a fresh install")
        try check(!GuidedClean.isFreshInstall(storedKeys: [PermissionsState.introKey]), "a launch before this one left its key")
        try check(!GuidedClean.isFreshInstall(storedKeys: [AppSettings.Key.look]), "so did a stored look")
    }

    private static func theQuestionStandsInTheSheet() async throws {
        let (state, engine, cleanup) = make(fullDisk: .blocked("blocked"))
        defer { cleanup() }
        let none = state.boardScanSmartClean()
        try check(none == nil && state.boardSheet?.kind == .review, "a scan a person starts opens the sheet")
        try check(state.boardAsksInSheet && !state.boardScanAsking, "the question stands in the sheet, not under the tile")
        state.permissions.scanWithoutAccess()
        let scan = state.boardScanSmartClean()
        try check(state.boardSheet?.kind == .review && state.clean.phase == .scanning, "the scan runs in the sheet")
        state.boardSheet = nil
        try check(state.clean.phase == .scanning, "closing the sheet does not stop the scan")
        await scan?.value
        let log = await engine.callLog
        try check(log.first == "discover" && Set(log).isSubset(of: ["discover", "protection"]), "nothing but a scan and its read of the Kept rules ran: \(log)")
    }

    private static func theCardsGoThroughOnce() async throws {
        let (state, engine, cleanup) = make(fullDisk: .blocked("blocked"))
        defer { cleanup() }
        try check(state.guidedCard == nil, "no card until the flow starts")
        state.guided.go(to: .welcome)
        var seen: [GuidedClean.Card] = []
        while let card = state.guidedCard, seen.count < 9 {
            seen.append(card)
            state.guidedNext()
        }
        try check(seen == [.welcome, .scan, .clean, .access] && seen == state.guidedCards, "four cards in order, one dot each: \(seen)")
        let log = await engine.callLog
        try check(log.isEmpty && state.boardSheet == nil && state.boardScanAsks, "they scan nothing, open nothing, and the first scan still asks")
    }

    private static func accessIsTheLastCard() throws {
        let (granted, _, cleanup) = make(fullDisk: .observed("read"))
        defer { cleanup() }
        try check(granted.guidedCards == [.welcome, .scan, .clean], "access already there: three cards")
        granted.guided.go(to: .clean)
        granted.guidedNext()
        try check(granted.guidedCard == nil, "and the third is the last")
        granted.guided.go(to: .access)
        granted.guidedAccessChanged()
        try check(granted.guided.card == nil, "access that comes while its card stands ends the flow")
    }

    private static func whatIsOpenedEndsTheCards() throws {
        let (state, _, cleanup) = make(fullDisk: .blocked("blocked"))
        defer { cleanup() }
        state.guided.go(to: .scan)
        state.openDiskSheet()
        try check(state.guided.card == nil && state.boardSheet == .disk, "what was asked for opens and the flow ends")
        state.boardSheet = nil
        state.guided.go(to: .scan)
        state.openBoardPopover(.cpu)
        try check(state.guidedCard == nil && state.boardPopoverAsked == .cpu, "so does a popover asked from outside")
    }

    private static func theLastCardOutlivesTheRelaunch() throws {
        let (state, _, cleanup) = make(fullDisk: .blocked("blocked"))
        defer { cleanup() }
        state.guided.go(to: .access)
        state.guidedOpenSettings()
        try check(state.guidedCard == .access && state.permissions.openedSettingsFor == .fullDiskAccess, "the card stays while System Settings is open")
        let now = Date()
        try check(state.guided.takeResume(now: now) == .access && state.guided.takeResume(now: now) == nil, "a relaunch goes on from it, once")
        state.guidedOpenSettings()
        try check(state.guided.takeResume(now: now.addingTimeInterval(86_400)) == nil, "and not a day later")
        state.guidedOpenSettings()
        state.guidedEnd()
        try check(state.guided.takeResume() == nil && state.permissions.openedSettingsFor == nil, "Not Now ends it for good")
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
