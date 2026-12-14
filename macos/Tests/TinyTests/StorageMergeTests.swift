import Foundation
import TinyEngine

/// Storage navigation, sidebar migration and pending folder scans.
@MainActor enum StorageMergeTests {
    static func run() async throws {
        try cleanListsStorageOnceAndNamesIt()
        try everyAppsOpenerLandsOnTheApplicationsLevel()
        try searchListsApplicationsAfterStorage()
        try oneStorageSwitchWithTheUpgradeRule()
        try oneRowCarriesBothFeaturesMarks()
        try backAndCrumbsGoUpAndLightTheRowLeft()
        try await backWalksUpInsideAFolderThenLeavesIt()
        try await cachedFolderReturnsToTheGroupThatOpenedIt()
        try await applicationsCancelsThePendingFolder()
        print("PASS: 9 Storage navigation checks")
    }

    private static func make(storage: FakeStorageEngine = FakeStorageEngine()) -> (AppState, () -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-storage-merge-\(UUID().uuidString)")
        let suite = "tiny-storage-merge-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let state = AppState(storageEngine: storage, markerDirectory: directory, cleanDefaults: defaults, settings: AppSettings(defaults: defaults))
        return (state, {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        })
    }

    /// AC7: CLEAN is `[.smartClean, .largeFiles, .storage]` plus Browsers; `.storage` is titled `Storage`.
    private static func cleanListsStorageOnceAndNamesIt() throws {
        let clean = NavigationSections.sections[1]
        try check(clean.title == NavigationSections.cleanTitle && clean.screens == [.smartClean, .largeFiles, .duplicates, .projects, .browsers, .storage, .loginItems],
                  "CLEAN lists Smart Clean, Large Files, Duplicates, Projects, Browsers, Storage and Login Items, no Applications")
        try check(clean.screens.filter { ![.browsers, .duplicates, .projects, .loginItems].contains($0) } == [.smartClean, .largeFiles, .storage], "without Browsers CLEAN is the three pages of A8")
        try check(AppState.Screen.storage.navigationTitle == "Storage" && AppState.Screen.storage.title == "Storage", "Storage Explorer is renamed Storage")
        try check(!NavigationSections.listed.contains(.apps) && !NavigationSections.switchable(hasBattery: false).contains(.apps),
                  "Applications is neither listed nor switchable")
        try check(FolderScopeCopy.backToStorage == "Back to Storage", "Smart Clean's way back says Back to Storage")
    }

    /// AC7: Overview, the menu bar popover, an update notice and Search set `screen = .apps`; each lands on Storage's Applications level.
    private static func everyAppsOpenerLandsOnTheApplicationsLevel() throws {
        let (state, cleanup) = make()
        defer { cleanup() }
        for start in [AppState.Screen.overview, .cpu, .storage] {
            state.screen = start
            state.storageLevels.reset(to: start == .storage ? .group(.developer) : nil)
            state.screen = .apps
            try check(state.screen == .storage && state.storageLevels.stack == [.applications] && state.showsApplications,
                      "from \(start.rawValue), opening Applications shows Storage at its Applications level")
        }
        // The popover's Applications page (`MenuBarPopoverFrameModel`), an update notice (`AppUpdater.showWindow`) and Search all set
        // the same property.
        state.screen = .overview
        state.screen = .apps
        try check(state.screen == .storage && state.storageLevels.current == .applications, "a second opener lands on the same level")
        state.screen = .cpu
        state.screen = .storage
        try check(state.storageLevels.current == .applications, "leaving Storage and coming back reopens the level left")
    }

    private static func searchListsApplicationsAfterStorage() throws {
        let (state, cleanup) = make()
        defer { cleanup() }
        let pages = state.searchSources(locked: false).pages.map(\.screen)
        guard let storage = pages.firstIndex(of: .storage) else { throw CheckFailure(message: "search lists Storage") }
        try check(pages.indices.contains(storage + 1) && pages[storage + 1] == .apps, "search lists Applications right after Storage")
        try check(state.searchSources(locked: false).pages.contains { $0.screen == .apps && $0.title == "Applications" }, "under its own name")
        state.settings.hiddenSidebarPages = [.storage, .apps]
        try check(!state.searchSources(locked: false).pages.contains { $0.screen == .apps || $0.screen == .storage },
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
        try check(state.storageCrumbs.map(\.name).suffix(1) == ["Applications"] && state.storageCrumbs.first?.target == .top,
                  "the crumb is the disk, then Applications")
        state.storageBack()
        try check(state.storageLevels.atTop && state.storageLevels.lit?.row == "group:Applications", "back returns to the breakdown and lights Applications")
        state.openStorageLevel(.group(.developer))
        state.openStorageLevel(.notMeasured)
        guard let top = state.storageCrumbs.first else { throw CheckFailure(message: "the crumb has a first step") }
        state.openStorageCrumb(top)
        try check(state.storageLevels.atTop && state.storageLevels.lit?.row == "group:Developer", "the disk's crumb jumps two levels and lights the row left")
        let lit = state.storageLevels.lit
        state.storageLevels.light("gap")
        if let lit { state.storageLevels.fade(lit) }
        try check(state.storageLevels.lit?.row == "gap", "a fading light never puts out a newer one")
    }

    /// A11, A12: inside a folder, back walks up to the folder level's root, then leaves the level, lighting the folder left each time.
    private static func backWalksUpInsideAFolderThenLeavesIt() async throws {
        let engine = FakeStorageEngine()
        let root = "/Users/me/Downloads"
        let inner = StorageTests.node("\(root)/Old", 3_000_000_000, directory: true,
                                      children: [StorageTests.file("\(root)/Old/a.dmg", 3_000_000_000)])
        await engine.use(root, report: StorageTests.report(root, children: [inner]))
        let (state, cleanup) = make(storage: engine)
        defer { cleanup() }
        state.screen = .storage
        state.openStorageLevel(.group(.documents))
        state.openStorageFolder(root)
        try check(state.storageLevels.stack == [.group(.documents)] && state.storagePendingFolder == root,
                  "a folder that needs a scan shows it on the group's row first")
        while state.storage.isScanning { await Task.yield() }
        state.storageFolderSettled()
        try check(state.storageLevels.stack == [.group(.documents), .folder], "the folder's level opens when its scan lands")
        state.storage.drillDown(into: inner)
        try check(state.storage.path == inner.path && state.storageLevels.stack == [.group(.documents), .folder], "a folder inside stays one level")
        try check(state.storageCrumbs.map(\.name).suffix(3) == ["Documents", "Downloads", "Old"], "the crumb spells out the folder trail")
        state.storageBack()
        try check(state.storage.path == root && state.storageLevels.lit?.row == inner.path, "back goes to the parent folder and lights the one left")
        state.storageBack()
        try check(state.storageLevels.stack == [.group(.documents)] && state.storageLevels.lit?.row == root, "back leaves the folder level for the group")
    }

    private static func cachedFolderReturnsToTheGroupThatOpenedIt() async throws {
        let engine = FakeStorageEngine()
        let home = "/Users/me"
        let path = "\(home)/Downloads"
        let folder = StorageTests.node(path, 30, directory: true, children: [StorageTests.file("\(path)/a.dmg", 30)])
        await engine.use(home, report: StorageTests.report(home, children: [folder]))
        let (state, cleanup) = make(storage: engine)
        defer { cleanup() }

        state.screen = .storage
        await state.storage.scan(home)?.value
        state.storageBack()
        state.openStorageLevel(.group(.documents))
        state.openStorageFolder(path)

        try check(state.storage.path == path && !state.storage.isScanning, "the cached Downloads report opens at once")
        try check(state.storageCrumbs.map(\.name).suffix(2) == ["Documents", "Downloads"], "the crumb starts at Documents")
        state.storageBack()
        try check(state.storageLevels.current == .group(.documents) && state.storageLevels.lit?.row == path,
                  "Back returns to Documents and highlights Downloads, even when its report came from a Home scan")
        let scanned = await engine.scanned
        try check(scanned == [home], "opening the cached folder and going back start no scans")
    }

    private static func applicationsCancelsThePendingFolder() async throws {
        let engine = FakeStorageEngine()
        let path = "/Users/me/Downloads"
        await engine.use(path, report: StorageTests.report(path, children: []))
        let (state, cleanup) = make(storage: engine)
        defer { cleanup() }
        state.screen = .storage
        state.openStorageLevel(.group(.documents))
        state.openStorageFolder(path)
        try check(state.storagePendingFolder == path && state.storage.isScanning, "the group has a pending folder scan")

        state.screen = .apps
        try check(state.showsApplications && state.storagePendingFolder == nil && !state.storage.isScanning,
                  "opening Applications cancels the displaced folder scan and clears its pending path")
        state.storageFolderSettled()
        try check(state.showsApplications, "a displaced folder completion cannot cover Applications")

        state.storageBack()
        state.openStorageLevel(.group(.documents))
        state.openStorageFolder(path)
        while state.storage.isScanning { await Task.yield() }
        try check(state.storageLevels.current == .folder && state.storagePendingFolder == nil,
                  "a subsequent scan opens its folder and clears the pending path")
    }
}
