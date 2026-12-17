import Foundation
import TinyEngine

/// Storage navigation, sidebar migration and pending folder scans.
@MainActor enum StorageMergeTests {
    static func run() async throws {
        try cleanListsStorageOnceAndNamesIt()
        try searchListsApplicationsAfterStorage()
        try oneStorageSwitchWithTheUpgradeRule()
        try oneRowCarriesBothFeaturesMarks()
        try backAndCrumbsGoUpAndLightTheRowLeft()
        print("PASS: 6 Storage navigation checks")
    }

    private static func make(storage: FakeStorageEngine = FakeStorageEngine()) -> (AppState, () -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-storage-merge-\(UUID().uuidString)")
        let suite = "tiny-storage-merge-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let state = AppState(storageEngine: storage, markerDirectory: directory, cleanDefaults: defaults, settings: AppSettings(defaults: defaults))
        return (
            state,
            {
                try? FileManager.default.removeItem(at: directory)
                UserDefaults.standard.removePersistentDomain(forName: suite)
            }
        )
    }

    /// AC7: CLEAN is `[.smartClean, .largeFiles, .storage]` plus Browsers; `.storage` is titled `Storage`.
    private static func cleanListsStorageOnceAndNamesIt() throws {
        let clean = NavigationSections.sections[1]
        try check(
            clean.title == NavigationSections.cleanTitle
                && clean.screens == [.smartClean, .largeFiles, .duplicates, .projects, .browsers, .storage, .loginItems],
            "CLEAN lists Smart Clean, Large Files, Duplicates, Projects, Browsers, Storage and Login Items, no Applications")
        try check(
            clean.screens.filter { ![.browsers, .duplicates, .projects, .loginItems].contains($0) } == [.smartClean, .largeFiles, .storage],
            "without Browsers CLEAN is the three pages of A8")
        try check(
            AppState.Screen.storage.navigationTitle == "Storage" && AppState.Screen.storage.title == "Storage", "Storage Explorer is renamed Storage")
        try check(
            !NavigationSections.listed.contains(.apps) && !NavigationSections.switchable(hasBattery: false).contains(.apps),
            "Applications is neither listed nor switchable")
        try check(FolderScopeCopy.backToStorage == "Back to Storage", "Smart Clean's way back says Back to Storage")
    }

    private static func searchListsApplicationsAfterStorage() throws {
        let (state, cleanup) = make()
        defer { cleanup() }
        let pages = state.searchSources(locked: false).pages.map(\.screen)
        guard let storage = pages.firstIndex(of: .storage) else { throw CheckFailure(message: "search lists Storage") }
        try check(pages.indices.contains(storage + 1) && pages[storage + 1] == .apps, "search lists Applications right after Storage")
        try check(state.searchSources(locked: false).pages.contains { $0.screen == .apps && $0.title == "Applications" }, "under its own name")
        state.settings.hiddenSidebarPages = [.storage, .apps]
        try check(
            !state.searchSources(locked: false).pages.contains { $0.screen == .apps || $0.screen == .storage },
            "hiding Storage hides Applications from search with it")
    }

    /// A8 Inferred: one `Storage` switch; a person who hid one of the two old pages keeps Storage; hidden only when both were.
    private static func oneStorageSwitchWithTheUpgradeRule() throws {
        let (state, cleanup) = make()
        defer { cleanup() }
        for (hidden, shown) in [([AppState.Screen.apps], true), ([.storage], true), ([.storage, .apps], false), ([], true)] {
            state.settings.hiddenSidebarPages = Set(hidden)
            try check(state.listedScreens.contains(.storage) == shown, "hidden \(hidden.map(\.rawValue)): Storage \(shown ? "shown" : "hidden")")
            try check(!state.listedScreens.contains(.apps), "Applications is never a sidebar item")
        }
        let off = NavigationSections.hidden([], setting: .storage, listed: false)
        try check(off == [.storage, .apps], "switching Storage off hides both")
        try check(NavigationSections.hidden(off, setting: .storage, listed: true).isEmpty, "switching it on shows both")
        try check(NavigationSections.hidden([.apps], setting: .cpu, listed: false) == [.apps, .cpu], "another page's switch writes only its page")
    }

    /// A8 Inferred: the Storage item carries Applications' marks beside its own.
    private static func oneRowCarriesBothFeaturesMarks() throws {
        try check(SidebarMark.merged(.result("3 updates"), nil) == .result("3 updates"), "an unseen update count shows on Storage's row")
        try check(SidebarMark.merged(.running(count: 1), .running(count: 1)) == .running(count: 2), "both features' jobs count on one row")
        try check(SidebarMark.merged(.result("3 updates"), .failed) == .failed, "a failure of either wins")
        try check(SidebarMark.merged(nil, .result("12 GB")) == .result("12 GB"), "Storage's own result when Applications has none")
        try check(SidebarMark.merged(nil, nil) == nil, "an idle row draws nothing")
    }

    /// A11: `‹` and the crumb go up and light the row of the level left; at the top `‹` has nothing to do.
    private static func backAndCrumbsGoUpAndLightTheRowLeft() throws {
        let (state, cleanup) = make()
        defer { cleanup() }
        state.screen = .storage
        state.storageBack()
        try check(state.storageLevels.atTop && state.storageLevels.lit == nil, "back at the top does nothing")
        state.openStorageLevel(.applications)
        try check(
            state.storageCrumbs.map(\.name).suffix(1) == ["Applications"] && state.storageCrumbs.first?.target == .top,
            "the crumb is the disk, then Applications")
        state.storageBack()
        try check(
            state.storageLevels.atTop && state.storageLevels.lit?.row == "group:Applications", "back returns to the breakdown and lights Applications"
        )
        state.openStorageLevel(.group(.developer))
        state.openStorageLevel(.notMeasured)
        guard let top = state.storageCrumbs.first else { throw CheckFailure(message: "the crumb has a first step") }
        state.openStorageCrumb(top)
        try check(
            state.storageLevels.atTop && state.storageLevels.lit?.row == "group:Developer",
            "the disk's crumb jumps two levels and lights the row left")
        let lit = state.storageLevels.lit
        state.storageLevels.light("gap")
        if let lit { state.storageLevels.fade(lit) }
        try check(state.storageLevels.lit?.row == "gap", "a fading light never puts out a newer one")
    }
}
