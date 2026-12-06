import Foundation
import TinyEngine

/// The Monitor/Clean sidebar's order, headers and titles, and what choosing a row or an entry point does against the fake engine
/// (NV1-NV3, open question 7). Nothing is removed.
@MainActor enum CleanNavigationTests {
    private static let cardScreens: [AppState.Screen] = [.cachesLogs, .developer, .filesTrash]

    static func run() async throws {
        try sectionsAndTitles()
        try cardScreensAreWiredLikeTheOthers()
        try await choosingARowNeverScans()
        try smartCleanIsTheFirstCleanRow()
        try await findSpaceOpensSmartCleanAndScansEverythingOnce()
        try await theReviewEntryOpensSmartCleanWithoutScanning()
        print("PASS: 6 CleanNavigation checks (sections and order, titles, card screens wired, no scan on choosing a row, Smart Clean first in CLEAN, Find space to clean, popover Review cleanup)")
    }

    /// An app state over a fake engine, with its own marker directory and defaults, and a cleanup.
    private static func make(_ name: String) -> (AppState, FakeCleanEngine, () -> Void) {
        let engine = FakeCleanEngine()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-nav-\(UUID().uuidString)")
        let suite = "tinysift-nav-\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let state = AppState(cleanEngine: engine, markerDirectory: directory, cleanDefaults: defaults)
        return (state, engine, { try? FileManager.default.removeItem(at: directory); defaults.removePersistentDomain(forName: suite) })
    }

    private static func sectionsAndTitles() throws {
        let sections = NavigationSections.sections
        try check(sections.map(\.title) == ["MONITOR", "CLEAN"] && NavigationSections.monitorTitle == "MONITOR"
                  && NavigationSections.cleanTitle == "CLEAN", "two section headers, Monitor then Clean")
        try check(sections[0].screens == [.overview, .cpu, .memory, .agents], "HN1: Monitor lists Overview, CPU, RAM, Agents; no Network, no Battery")
        try check(sections[1].screens == [.smartClean, .largeFiles, .duplicates, .projects, .browsers, .storage, .loginItems],
                  "SL1, LF1, browser-page R1: Clean lists Smart Clean, Large Files, Duplicates, Projects, Browsers, Storage and Login Items")
        try check(!sections.flatMap(\.screens).contains(where: { cardScreens.contains($0) }), "SL1: the card screens are compiled but never listed")
        try check(NavigationSections.listed == sections.flatMap(\.screens), "the list is the sections in order")
        try check(!NavigationSections.listed.contains(.clean), "the Clean screen is never listed")
        try check(cardScreens.map(\.rawValue) == ["Caches & Logs", "Developer", "Files & Trash"], "the card screens' labels")
        try check(AppState.Screen.apps.navigationTitle == "Applications" && AppState.Screen.storage.navigationTitle == "Storage",
                  "the Applications level and Storage use their visible names")
        try check(AppState.Screen.allCases.filter { ![.apps, .storage].contains($0) }.allSatisfy { $0.navigationTitle == $0.rawValue },
                  "every other screen keeps its name")
        let (state, _, cleanup) = make("titles")
        defer { cleanup() }
        try check(state.title(of: .apps) == "Applications" && state.title(of: .storage) == "Storage", "the sidebar renames them")
    }

    private static func cardScreensAreWiredLikeTheOthers() throws {
        let (state, _, cleanup) = make("wired")
        defer { cleanup() }
        for screen in cardScreens {
            try check(screen.usesPermissions && screen.hasOwnDetail && screen.subtitle.isEmpty, "\(screen.rawValue) asks for access and has no subtitle")
            try check(state.severity(of: screen) == .normal && state.sidebarValue(of: screen) == nil, "\(screen.rawValue) carries no dot or reading")
            try check(screen.cardScreen != nil, "\(screen.rawValue) maps to a catalogue screen")
        }
        try check(cardScreens.compactMap(\.cardScreen) == [.cachesLogs, .developer, .filesTrash] && AppState.Screen.clean.cardScreen == nil,
                  "only the three card screens have a catalogue screen")
        state.screen = .developer
        try check(!state.inspectorOpen && state.effectiveSort == state.sort, "a card screen opens no inspector and keeps the sort")
    }

    private static func choosingARowNeverScans() async throws {
        let (state, engine, cleanup) = make("choose")
        defer { cleanup() }
        for screen in NavigationSections.listed { state.screen = screen }
        for screen in cardScreens {
            state.screen = screen
            try check(state.cleanNavigation.location(of: screen.cardScreen!) == .cards, "\(screen.rawValue) opens on its cards")
        }
        let log = await engine.callLog
        try check(log.isEmpty && state.clean.phase == .idle && state.actions.pending == nil, "choosing any row starts no scan and asks for nothing")
    }

    private static func smartCleanIsTheFirstCleanRow() throws {
        let clean = NavigationSections.sections[1]
        try check(clean.screens.first == .smartClean && NavigationSections.sections[0].screens.allSatisfy { $0 != .smartClean },
                  "Smart Clean is the first row under CLEAN and not under MONITOR")
        let screen = AppState.Screen.smartClean
        try check(screen.rawValue == "Smart Clean" && screen.navigationTitle == "Smart Clean" && screen.cardScreen == nil && screen.subtitle.isEmpty,
                  "its name, no catalogue screen of its own, no subtitle")
        try check(screen.usesPermissions && screen.hasOwnDetail && !screen.icon.isEmpty, "it asks for access, opens no inspector and has a symbol")
        let (state, _, cleanup) = make("smart-row")
        defer { cleanup() }
        try check(state.severity(of: screen) == .normal && state.sidebarValue(of: screen) == nil, "the row carries no dot or reading")
        state.screen = .smartClean
        try check(!state.inspectorOpen && state.effectiveSort == state.sort, "Smart Clean keeps the sort and opens no inspector")
        try check(AppState.Screen.listed.contains(.smartClean), "the sidebar lists it")
    }

    private static func findSpaceOpensSmartCleanAndScansEverythingOnce() async throws {
        let (state, engine, cleanup) = make("find")
        defer { cleanup() }
        state.screen = .overview
        let scan = state.findSpaceToClean()
        try check(state.screen == .smartClean && state.clean.phase == .scanning, "Find space to clean opens Smart Clean and scans")
        await scan?.value
        let requested = await engine.requestedIDs
        let log = await engine.callLog
        try check(requested == [SmartCleanPlaces.scanIDs] && log.filter { $0 == "discover" }.count == 1,
                  "it scans every Smart Clean category (Projects scans its own), once, by ID and never with an empty list")
        try check(SmartCleanStatus.of(state.clean).mode == .results, "Smart Clean then shows results")
    }

    private static func theReviewEntryOpensSmartCleanWithoutScanning() async throws {
        let (state, engine, cleanup) = make("review")
        defer { cleanup() }
        state.screen = .cpu
        state.openCleanReview()
        let log = await engine.callLog
        try check(state.screen == .smartClean && log.isEmpty && state.clean.phase == .idle,
                  "the popover's Review cleanup and disk warning open Smart Clean and do not scan")
        try check(SmartCleanStatus.of(state.clean).mode == .idle, "it waits at the Scan this Mac sphere")
    }
}
