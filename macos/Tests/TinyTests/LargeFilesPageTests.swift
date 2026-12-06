import Foundation
import TinyEngine

/// Large Files as its own page (AC-F1 to AC-F6). The per-page switches are checked
/// for every page in `MonitorSettingsTests`; these cover what is particular to the new page.
@MainActor enum LargeFilesPageTests {
    static func run() async throws {
        try await thePageIsListedSearchedAndRemembered()
        try await openingThePageScansNothing()
        try storageOffersTheWayOnlyBesideAWarning()
        try await theWindowOffersTheWayFromTheDiskReading()
        try await theSidebarCountsTheRowsTheStripCounts()
        print("PASS: 5 Large Files page checks (the sidebar counts the strip's rows, listed after Smart Clean, found by search, hidden by its own switch and remembered, opening scans nothing, Storage's entry only at a warning, the entry follows the disk reading and the switch)")
    }

    private static func make() -> (AppState, FakeLargeFilesEngine, UserDefaults, () -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-large-files-page-\(UUID().uuidString)")
        let suite = "tiny-large-files-page-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let engine = FakeLargeFilesEngine()
        let state = AppState(storageEngine: FakeStorageEngine(), largeFilesEngine: engine, markerDirectory: directory,
                             cleanDefaults: defaults, settings: AppSettings(defaults: defaults))
        return (state, engine, defaults, {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        })
    }

    /// AC-F1 to AC-F4.
    private static func thePageIsListedSearchedAndRemembered() async throws {
        let (state, _, defaults, cleanup) = make()
        defer { cleanup() }
        let page = AppState.Screen.largeFiles
        try check(page.title == "Large Files" && page.icon == "doc.text.magnifyingglass" && page.hasOwnDetail, "the page keeps the tab's name and symbol")
        let clean = state.listedScreens.filter(NavigationSections.sections[1].screens.contains)
        try check(clean == [.smartClean, .largeFiles, .duplicates, .projects, .browsers, .storage, .loginItems], "the sidebar lists it after Smart Clean")
        let found = state.searchSources(locked: false).pages.contains { $0.screen == .largeFiles && $0.title == "Large Files" }
        try check(found, "search lists the page under the sidebar's name")

        state.settings.hiddenSidebarPages = NavigationSections.hidden([], setting: .storage, listed: false)
        try check(state.listedScreens.contains(.largeFiles) && !state.listedScreens.contains(.storage), "hiding Storage leaves Large Files")
        state.settings.hiddenSidebarPages = [.largeFiles]
        try check(state.listedScreens.contains(.storage) && !state.listedScreens.contains(.largeFiles), "its own switch hides it and nothing else")
        try check(AppSettings(defaults: defaults).hiddenSidebarPages == [.largeFiles], "the choice is read back from the saved name")
        let none = state.searchSources(locked: false).pages.contains { $0.screen == .largeFiles }
        try check(!none, "a hidden page is not in search either")
    }

    /// LF3: nothing scans when the page opens, from the sidebar or from Storage's entry.
    private static func openingThePageScansNothing() async throws {
        let (state, engine, _, cleanup) = make()
        defer { cleanup() }
        state.screen = .largeFiles
        await Task.yield()
        let calls = await engine.calls
        try check(calls.isEmpty && state.largeFiles.phase == .idle && state.runningScans.isEmpty, "opening Large Files starts no scan")
    }

    /// AC-F5, on the state the window reads: the entry follows the disk reading and the page's switch, and opening it scans nothing.
    private static func theWindowOffersTheWayFromTheDiskReading() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-large-files-entry-\(UUID().uuidString)")
        let suite = "tiny-large-files-entry-\(UUID().uuidString)"
        defer {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        let defaults = UserDefaults(suiteName: suite)!
        let storage = FakeStorageEngine(), largeFiles = FakeLargeFilesEngine()
        let state = AppState(storageEngine: storage, largeFilesEngine: largeFiles, markerDirectory: directory,
                             cleanDefaults: defaults, settings: AppSettings(defaults: defaults))
        let disk = { (free: UInt64) in FfiDiskCapacity(name: "Data", mountPoint: "/", totalBytes: 1_000, availableBytes: free) }
        try check(!state.offersLargeFilesFromStorage, "no disk reading, no entry")
        await storage.use(capacity: disk(600))
        await state.storage.refreshCapacity().value
        try check(state.diskSeverity == .normal && !state.offersLargeFilesFromStorage, "a normal reading has no entry")
        await storage.use(capacity: disk(10))
        await state.storage.refreshCapacity().value
        try check(state.diskSeverity != .normal && state.offersLargeFilesFromStorage, "a disk that is filling up has the entry")
        state.settings.hiddenSidebarPages = [.largeFiles]
        try check(!state.offersLargeFilesFromStorage, "with the page switched off the entry goes too")
        state.settings.hiddenSidebarPages = []
        state.screen = .storage
        state.openLargeFiles()
        await Task.yield()
        let calls = await largeFiles.calls
        try check(state.screen == .largeFiles && calls.isEmpty && state.largeFiles.phase == .idle, "the entry opens the page and scans nothing")
    }

    /// AC-F5, the rule itself.
    private static func storageOffersTheWayOnlyBesideAWarning() throws {
        try check(LargeFilesEntry.isOffered(disk: .warning, pageListed: true) && LargeFilesEntry.isOffered(disk: .critical, pageListed: true),
                  "a disk reading that is not normal has the way to Large Files beside it")
        try check(!LargeFilesEntry.isOffered(disk: .normal, pageListed: true), "a normal reading has no entry")
        try check(!LargeFilesEntry.isOffered(disk: .critical, pageListed: false), "a page switched off in Settings is not offered")
        try check(LargeFilesEntry.title == "Find large files", "the entry's words")
    }

    /// Finding 6: the sidebar count is the strip's, groups 1 to 4 at the size filter; group 5 is listed only.
    private static func theSidebarCountsTheRowsTheStripCounts() async throws {
        let (state, engine, _, cleanup) = make()
        defer { cleanup() }
        func row(_ id: String, _ group: LargeFilesGroup) -> FfiLargeFile {
            FfiLargeFile(id: id, path: "/Users/alice/Documents/\(id).bin", name: id, group: group.rawValue, reason: "reason",
                         freesBytes: 2_000_000_000, freesIsExact: true, matchedAppPath: nil, lens: "other")
        }
        await engine.use([row("i", .installers), row("o", .onlyCopy), row("e", .elsewhere), row("f", .elsewhere)])
        state.screen = .overview
        await state.largeFiles.scan()?.value
        let strip = state.largeFiles.summary.files
        let listed = state.largeFiles.files.count
        try check(strip == 2 && listed == 4, "the strip counts 2 of the 4 listed rows: \(strip) of \(listed)")
        try check(AppState.largeFilesSidebarCount(state.largeFiles) == strip, "the row says the strip's \(strip)")
        // The real mark follows it.
        try check(state.sidebarMark(of: .largeFiles) == .result("\(strip) large files"),
                  "the row says \(strip): \(String(describing: state.sidebarMark(of: .largeFiles)))")
    }
}
