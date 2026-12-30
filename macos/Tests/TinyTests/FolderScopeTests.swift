import Foundation
import TinyEngine

/// Smart Clean and Large Files on one folder (AC2) against fake engines: the chip's `~/` path,
/// Storage's `Clean inside this folder` block, a folder scan that leaves the whole home's results, ticks, Undo and Last scan as they were,
/// and ✕, which shows the whole home again without scanning and stops a running folder scan. Nothing is removed or moved.
@MainActor enum FolderScopeTests {
    static func run() async throws {
        try displayPath()
        try storageBlock()
        try confirmationNamesTheFolder()
        try await clearDuringAScanStopsIt()
        try await outsideTheHomeScansNothing()
        try await aFolderStateScansBuildOutputOnly()
        try await nothingReplacesABusyLargeFilesFolder()
        try await toolFoldersAreLargeFilesOnly()
        try await aFolderFollowsTheTrashSwitch()
        try await aFolderFollowsTheIdleDays()
        try await theBoardSheetKeepsAFolderScan()
        print(
            "PASS: 11 folder-scope checks (the board's Large Files sheet keeps a folder's scan, list and ticks from every way in, a folder's preview or open confirmation keeps it on the page, Library and hidden folders are Large Files' only, the chip's ~/ path, Storage's block in and outside the home, the confirmation names the folder, a Smart Clean folder scan keeps the whole home's results and Last scan, ✕ during a scan stops it and holds the slot until core ends it, a folder outside the home scans nothing, a Large Files folder scan keeps the whole home's list, picks and Undo, Back to Storage Explorer rescans and picks the folder, a folder state refuses a Trash scan, unread folders warn, a busy Large Files is never replaced, a folder follows the Trash switch and idle days and holds them while busy, whole-home entries leave the folder, a folder's run writes its report and adds to the cleaned total)"
        )
    }

    typealias T = CleanTests

    static let home = "/Users/alice"
    static let domain = "tinysift-folder-scope-check"
    static let gigabyte: UInt64 = 1_000_000_000

    // MARK: Words

    /// Spec D94: with the board on, the tile and the menu bar open the sheet over the folder, as Search does; only the sheet's own
    /// `Whole Home` leaves it.
    private static func theBoardSheetKeepsAFolderScan() async throws {
        let rig = try await makeApp()
        defer { rig.cleanup() }
        let state = rig.state
        let file = FfiLargeFile(id: "f-cap", path: "\(folderPath)/Cap.dmg", name: "Cap installer", group: "installers",
                                reason: "Cap is installed in Applications", freesBytes: 900_000_000, freesIsExact: true, matchedAppPath: nil)
        await rig.files.use([file])
        await state.openLargeFiles(folder: folderPath, fromStorage: false)?.value
        let files = try unwrap(state.largeFilesFolder).files
        files.toggle("f-cap")
        let ways: [(String, () -> Void)] = [("the tile", { state.openLargeFiles() }), ("the menu bar", { state.openFromPopoverBoard(.screen(.largeFiles)) })]
        for (way, open) in ways {
            state.boardSheet = nil
            open()
            try check(state.boardSheet == .largeFiles && state.largeFilesFolder?.files === files && files.phase == .found && files.isPicked("f-cap"),
                      "\(way) opens the sheet over the folder, its list and ticks kept: \(String(describing: state.boardSheet))")
        }
        state.leaveLargeFilesFolder()
        try check(state.largeFilesFolder == nil, "the sheet's Whole Home leaves the folder")

        await state.openLargeFiles(folder: folderPath, fromStorage: false)?.value
        state.boardSheet = nil
        _ = state.run(.scan(.largeFiles))
        try check(state.boardSheet == .largeFiles && state.largeFilesFolder == nil && state.largeFiles.isScanning, "a scan asked for in Search shows the list it fills")
    }

    private static func displayPath() throws {
        try check(FolderScopePath.display("/Users/alice/dev", home: home) == "~/dev", "a folder in the home reads from ~")
        try check(FolderScopePath.display("/Users/alice", home: home) == "~", "the home itself is ~")
        try check(FolderScopePath.display("/Users/alicia/dev", home: home) == "/Users/alicia/dev", "a sibling sharing the prefix is not the home's")
        try check(FolderScopePath.display("/tmp/build", home: home) == "/tmp/build", "outside the home the path stays")
        try check(FolderScopePath.isInsideHome("/Users/alice/dev/app", home: home), "a folder in the home can be scanned")
        try check(!FolderScopePath.isInsideHome("dev", home: home), "a relative path cannot")
        try check(!FolderScopePath.isInsideHome("/Volumes/Work", home: home), "another volume cannot")
        try check(!FolderScopePath.isInsideHome("/Users/alicia", home: home), "a sibling of the home cannot")
    }

    private static func storageBlock() throws {
        let both: [FolderScopeEntry.Tool: String?] = [.smartClean: nil, .largeFiles: nil]
        let entry = try unwrap(FolderScopeEntry.of(path: "/Users/alice/dev", isDirectory: true, opaque: false, held: both, home: home))
        try check(entry.label == FolderScopeCopy.insideLabel && !entry.explains, "a folder in the home: `Clean inside this folder`")
        try check(entry.rows.map(\.tool) == [.smartClean, .largeFiles] && entry.rows.allSatisfy { $0.enabled && $0.help == nil },
                  "both rows run, Smart Clean first")

        let outside = try unwrap(FolderScopeEntry.of(path: "/Applications", isDirectory: true, opaque: false, held: both, home: home))
        try check(outside.label == FolderScopeCopy.homeOnly && outside.explains, "outside the home the label is the home-only sentence")
        try check(outside.rows.allSatisfy { !$0.enabled && $0.help == nil }, "outside the home both rows dim; the label says why")
        try check(FolderScopeCopy.homeOnly == "Only folders in your home folder can be scanned.", "one sentence for both tools (FS5)")

        let opaque = try unwrap(FolderScopeEntry.of(path: "/Users/alice/Private", isDirectory: true, opaque: true, held: both, home: home))
        try check(opaque.rows.allSatisfy { !$0.enabled && $0.help == FolderScopeCopy.notOpened }, "a folder macOS kept closed dims both, with why")

        let held: [FolderScopeEntry.Tool: String?] = [.smartClean: .some("Wait for Smart Clean to finish"), .largeFiles: nil]
        let busy = try unwrap(FolderScopeEntry.of(path: "/Users/alice/dev", isDirectory: true, opaque: false, held: held, home: home))
        try check(busy.rows[0] == .init(tool: .smartClean, enabled: false, help: "Wait for Smart Clean to finish") && busy.rows[1].enabled,
                  "a running scan dims only its own tool's row, with today's reason")

        let largeOnly = try unwrap(FolderScopeEntry.of(path: "/Users/alice/dev", isDirectory: true, opaque: false,
                                                       held: [.largeFiles: nil], home: home))
        try check(largeOnly.rows.map(\.tool) == [.largeFiles], "a page hidden from the sidebar has no row")
        try check(FolderScopeEntry.of(path: "/Users/alice/a.mov", isDirectory: false, opaque: false, held: both, home: home) == nil,
                  "a file keeps today's actions")
        try check(FolderScopeEntry.of(path: "/Users/alice/dev", isDirectory: true, opaque: false, held: [:], home: home) == nil,
                  "neither page listed: no block")
    }

    private static func confirmationNamesTheFolder() throws {
        let base = ConfirmationCopy(title: "Clean?", message: "Rebuilt items are deleted.", confirmLabel: "Clean", isDestructive: true)
        var scope = CleanControlScope(name: "Smart Clean", candidateIDs: [], categoryIDs: ["node-modules"],
                                      totals: CleanScopeTotals(count: 14, bytes: 3 * gigabyte))
        scope.folder = "~/dev"
        let copy = CleanCardsConfirmation.copy(base, scope: scope)
        try check(copy.message.hasPrefix("14 items in ~/dev."), "the confirmation's scope sentence names the folder: \(copy.message)")
        try check(!copy.message.contains("from Smart Clean"), "and not the page's scope name")
    }

    // MARK: Smart Clean

    private static func clearDuringAScanStopsIt() async throws {
        let rig = try await makeApp()
        defer { rig.cleanup() }
        let state = rig.state
        await rig.clean.folder.holdDiscovery()
        await rig.clean.folder.stopHeldDiscoveryWhenCancelled()
        let scan = state.openSmartClean(folder: folderPath, fromStorage: false)
        let folder = try unwrap(state.smartCleanFolder)
        try await waitUntil("the folder scan reaches core") { await rig.clean.roots.count == 1 }
        try check(folder.clean.phase == .scanning && !folder.fromStorage, "`Scan Folder…` scans the folder")
        try check(state.runningScans.contains(.clean), "the folder scan holds Smart Clean's slot")
        state.leaveSmartCleanFolder()
        try check(state.smartCleanFolder == nil, "✕ during the scan goes back to the whole home")
        try check(state.runningScans.contains(.clean) && state.smartCleanFolderHeldReason != nil,
                  "until core ends the stopped scan, Smart Clean's slot still counts as held")
        await rig.clean.folder.releaseDiscovery()
        await scan?.value
        await state.folderDiscard?.value
        try check(folder.clean.phase != .scanning, "and the folder scan stopped")
        try check(!state.runningScans.contains(.clean) && state.smartCleanFolderHeldReason == nil, "then the slot is free again")
        let discards = await rig.clean.discards
        try check(discards == 1, "the discard ran after the stopped scan")
        try check(state.clean.lastScan == nil && CleanLastScan.load(from: rig.store) == nil, "a stopped folder scan writes no Last scan")
    }

    private static func outsideTheHomeScansNothing() async throws {
        let rig = try await makeApp()
        defer { rig.cleanup() }
        let state = rig.state
        try check(state.openSmartClean(folder: "/Applications", fromStorage: false) == nil, "Smart Clean refuses a folder outside the home")
        try check(state.openLargeFiles(folder: "/Volumes/Work", fromStorage: false) == nil, "Large Files does too")
        try check(state.smartCleanFolder == nil && state.largeFilesFolder == nil, "neither page shows a folder")
        let (roots, calls) = (await rig.clean.roots, await rig.files.calls)
        try check(roots.isEmpty && calls.isEmpty, "nothing was scanned")
    }

    // MARK: Large Files

    private static func aFolderStateScansBuildOutputOnly() async throws {
        let rig = try await makeApp()
        defer { rig.cleanup() }
        await rig.clean.folder.useCategories([T.category("node-modules", candidates: [T.candidate("f1", path: "\(folderPath)/a/node_modules")])])
        await rig.state.openSmartClean(folder: folderPath, fromStorage: false)?.value
        let folder = try unwrap(rig.state.smartCleanFolder)
        let engine = FolderCleanEngine(base: rig.clean, root: folderPath)
        var refused = false
        var trash = CleanState.options
        trash.categories = ["trash"]
        do { _ = try await engine.cleanDiscover(trash, token: CancellationToken(), progress: ProgressRelay { _ in }) } catch FfiError.InvalidInput { refused = true }
        let roots = await rig.clean.roots
        try check(refused && roots == [folderPath], "a Trash scan on a folder's state is refused before core: it would clear the folder's results")
        try check(folder.clean.discovery?.categories.map(\.id) == ["node-modules"], "and the folder's results stay")
        let folderCards = folder.clean.smartCards.map(\.card.id), homeCards = rig.state.clean.smartCards.map(\.card.id)
        try check(folderCards.contains("out") && folderCards.contains("recent") && folder.clean.smartScanSet.contains("node-modules"),
                  "a folder's Smart Clean lists build output: \(folderCards)")
        try check(homeCards.contains("out") && homeCards.contains("recent"), "and so does the whole home's: \(homeCards)")
        try check(folder.clean.smartScanSet.contains("xcode-derived") && rig.state.clean.smartScanSet.contains("xcode-derived") != ProjectsPageSwitch.isOn,
                  "the whole home's leaves DerivedData to Projects only while that page is on")
    }

    private static func toolFoldersAreLargeFilesOnly() async throws {
        let apps = { (path: String) in path.hasSuffix(".app") }
        for open in ["/Users/alice/clients/acme", "/Users/alice/LibraryProjects/app", "/Users/alice/dev/site.v2", "/Users/alice"] {
            try check(FolderScopePath.smartCleanAllows(open, home: home, isPackage: apps), "Smart Clean may scan \(open)")
        }
        for refused in ["/Users/alice/Library", "/Users/alice/Library/Python/3.13", "/Users/alice/library/Caches", "/Users/alice/.vscode/extensions",
                        "/Users/alice/.cursor", "/Users/alice/.codex/worktrees/app", "/Users/alice/.x/y/z", "/Users/alice/Applications/Foo.app",
                        "/Users/alice/dev/Tool.app/Contents/Resources", "/Applications/Xcode.app"] {
            try check(!FolderScopePath.smartCleanAllows(refused, home: home, isPackage: apps), "Smart Clean never scans \(refused) (FS15)")
        }
        let both: [FolderScopeEntry.Tool: String?] = [.smartClean: nil, .largeFiles: nil]
        let library = try unwrap(FolderScopeEntry.of(path: "/Users/alice/Library/Python", isDirectory: true, opaque: false, held: both, home: home,
                                                     isPackage: apps))
        try check(library.label == FolderScopeCopy.insideLabel && !library.explains && library.note == FolderScopeCopy.toolFolder,
                  "a folder in Library keeps the block's label and says why under it")
        try check(library.rows == [.init(tool: .smartClean, enabled: false, help: FolderScopeCopy.toolFolder),
                                   .init(tool: .largeFiles, enabled: true, help: nil)],
                  "its Smart Clean row dims; Large Files still runs: \(library.rows)")
        let app = try unwrap(FolderScopeEntry.of(path: "/Users/alice/Applications/Foo.app", isDirectory: true, opaque: false, held: both, home: home,
                                                 isPackage: apps))
        try check(app.note == FolderScopeCopy.toolFolder && !app.rows[0].enabled && app.rows[1].enabled, "an app is Large Files' only too")
        let project = try unwrap(FolderScopeEntry.of(path: "/Users/alice/clients/acme", isDirectory: true, opaque: false, held: both, home: home,
                                                     isPackage: apps))
        try check(project.note == nil && project.rows.allSatisfy(\.enabled), "a project folder has no reason line")
        try check(FolderScopeCopy.toolFolder == "Smart Clean looks in project folders, not in Library, hidden folders or apps.", "FS15's sentence")

        let rig = try await makeApp()
        defer { rig.cleanup() }
        try check(rig.state.openSmartClean(folder: NSHomeDirectory() + "/Library/Python", fromStorage: true) == nil
                  && rig.state.smartCleanFolder == nil, "Smart Clean starts nothing in Library")
        let roots = await rig.clean.roots
        try check(roots.isEmpty, "core is never asked")
    }

    // MARK: Settings and the way in

    /// A folder's build output, ticked from the scan; the fake keeps core's one preview store on the whole home's side, so it holds it too.
    private static func folderResult(_ rig: App) async -> [FfiCleanCategory] {
        let found = [T.category("node-modules", candidates: [T.candidate("f1", size: 2 * gigabyte, path: "\(folderPath)/a/node_modules")])]
        await rig.clean.home.useCategories(found)
        await rig.clean.folder.useCategories(found)
        return found
    }

    /// Opens Smart Clean on the folder with its item ticked.
    private static func openFolder(_ rig: App) async throws -> CleanState {
        await rig.state.openSmartClean(folder: folderPath, fromStorage: false)?.value
        let folder = try unwrap(rig.state.smartCleanFolder).clean
        if folder.selection.isEmpty { folder.toggle(candidate: "f1") }
        try check(folder.selection == ["f1"] && folder.error == nil, "the folder's item is ticked: \(folder.selection)")
        return folder
    }

    /// Settings' "Use Trash for rebuilt items" is bound to the whole home's state: a flip reaches the folder's, its preview frozen under
    /// the old mode goes, and its next preview asks core for the new mode. The switch waits while the folder's state scans, shown or left.
    private static func aFolderFollowsTheTrashSwitch() async throws {
        let rig = try await makeApp()
        defer { rig.cleanup() }
        let state = rig.state
        _ = await folderResult(rig)
        let folder = try await openFolder(rig)
        try check(!state.clean.trashesRebuilt && !folder.trashesRebuilt, "the switch starts off in both states")
        await folder.requestPreview()?.value
        try check(folder.preview != nil, "the folder holds a preview under the old mode")

        state.clean.setTrashesRebuilt(true)
        try check(folder.trashesRebuilt && folder.deleteMode == .trash, "Settings' switch reaches the folder's state")
        try check(folder.preview == nil, "and the folder's preview, frozen under the old mode, goes")
        await folder.requestPreview()?.value
        let modes = await rig.clean.home.previewModes
        try check(modes == [.permanent, .trash], "the folder's next preview asks core for the Trash: \(modes)")
        try check(folder.preview?.items.isEmpty == false && folder.preview?.items.allSatisfy { !$0.permanent } == true,
                  "nothing in it is deleted for good")

        await rig.clean.folder.holdDiscovery()
        let rescan = folder.scan()
        try check(folder.phase == .scanning, "the folder scans again")
        try check(!state.clean.canChangeDeletionMode && !state.clean.canChangeIdleDays,
                  "while the folder's state scans, the Trash switch and the idle days wait")
        state.clean.setTrashesRebuilt(false)
        try check(state.clean.trashesRebuilt && folder.trashesRebuilt, "a flip then changes neither state")
        await rig.clean.folder.releaseDiscovery()
        await rescan?.value
        try check(state.clean.canChangeDeletionMode, "the switch is free once the folder's scan ends")

        await rig.clean.folder.holdDiscovery()
        await rig.clean.folder.stopHeldDiscoveryWhenCancelled()
        let stopped = folder.scan()
        state.leaveSmartCleanFolder()
        try check(state.smartCleanFolder == nil && !state.clean.canChangeDeletionMode,
                  "a folder left while it scans holds the switch until core ends its scan")
        await rig.clean.folder.releaseDiscovery()
        await stopped?.value
        await state.folderDiscard?.value
        try check(state.clean.canChangeDeletionMode, "then the switch is free")
        state.clean.setTrashesRebuilt(false)
        try check(!state.clean.trashesRebuilt && !folder.trashesRebuilt, "and the state left behind follows it too")
    }

    /// CA1 on a folder: Settings' idle days reach the folder's state, whose ticks scanned with the old number go until a new scan, and the
    /// row waits while the folder's state scans.
    private static func aFolderFollowsTheIdleDays() async throws {
        let rig = try await makeApp()
        defer { rig.cleanup() }
        let state = rig.state
        _ = await folderResult(rig)
        let folder = try await openFolder(rig)
        let asked = await rig.clean.folder.requestedOptions.last?.buildOutputSafeDays
        try check(asked == UInt64(AppSettings.Default.buildOutputIdleDays), "the folder was scanned with the chosen days: \(String(describing: asked))")

        state.settings.buildOutputIdleDays = 30
        try await waitUntil("the change reaches the folder's state") { folder.error != nil }
        try check(folder.selection.isEmpty && folder.error?.needsRescan == true && !folder.canReview,
                  "the folder's ticks, scanned with the old number, go: only a new scan can Clean")

        await rig.clean.folder.holdDiscovery()
        let rescan = folder.scan()
        try check(!state.clean.canChangeIdleDays, "the idle-days row waits while the folder's state scans")
        await rig.clean.folder.releaseDiscovery()
        await rescan?.value
        let again = await rig.clean.folder.requestedOptions.last?.buildOutputSafeDays
        try check(again == 30 && folder.error == nil && state.clean.canChangeIdleDays, "the rescan asks core for 30 days, and the row is free again")
    }

    private static func nothingReplacesABusyLargeFilesFolder() async throws {
        let rig = try await makeApp()
        defer { rig.cleanup() }
        let state = rig.state
        let scan = state.largeFiles.scan(in: nil)
        try check(state.largeFilesFolderHeldReason != nil, "a whole-home Large Files scan holds the folder entries")
        try check(state.openLargeFiles(folder: folderPath, fromStorage: false) == nil && state.largeFilesFolder == nil,
                  "Find Large Files Here and the rows start nothing then")
        await scan?.value
        // A folder left right after Stop on its Scan Again: core still ends that scan, so the slot stays held until it has.
        await state.openLargeFiles(folder: folderPath, fromStorage: false)?.value
        let files = try unwrap(state.largeFilesFolder?.files)
        let rescan = files.scan()
        files.cancel()
        try check(rescan != nil && files.phase == .found, "Stop gives the folder's list back")
        try check(state.runningScans == [.largeFiles] && state.emptyTrashHeld != nil, "and no write starts beside the scan core still ends")
        state.leaveLargeFilesFolder()
        try check(state.largeFilesFolder == nil && state.largeFilesFolderBusy, "the folder is gone and its scan still holds the slot")
        await rescan?.value
        try await waitUntil("the slot is free once core has ended the scan") { !state.largeFilesFolderBusy }
        try check(state.runningScans.isEmpty && state.emptyTrashHeld == nil, "writes too")
        let whole = state.largeFiles.scan()
        state.largeFiles.cancel()
        try check(state.largeFiles.phase == .found && state.runningScan(besides: .duplicates) == .largeFiles && state.runningScan(besides: .largeFiles) == nil,
                  "a stopped scan of the whole home holds the others' writes the same way")
        await whole?.value
        try check(state.runningScans.isEmpty, "until it has ended")
    }

    // MARK: Rig

    /// A folder the checks name; the fakes never read it.
    static var folderPath: String { NSHomeDirectory() + "/dev" }

    private struct App {
        let state: AppState
        let clean: FakeFolderCleanEngine
        let files: FakeLargeFilesEngine
        let store: UserDefaults
        let cleanup: () -> Void
    }

    private static func makeApp(storage: FakeStorageEngine? = nil) async throws -> App {
        let store = try unwrap(UserDefaults(suiteName: domain))
        store.removePersistentDomain(forName: domain)
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-folder-scope-\(UUID().uuidString)")
        let clean = FakeFolderCleanEngine()
        let files = FakeLargeFilesEngine()
        let state = AppState(cleanEngine: clean, storageEngine: storage, largeFilesEngine: files, markerDirectory: markers, cleanDefaults: store)
        state.clean.runRecorder.readFreeSpace = { nil }
        return App(state: state, clean: clean, files: files, store: store, cleanup: {
            store.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(at: markers)
        })
    }

    private static func waitUntil(_ what: String, _ condition: () async -> Bool) async throws {
        for _ in 0..<200 {
            if await condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        throw CheckFailure(message: what)
    }

    private static func unwrap<V>(_ value: V?, _ what: String = "a value") throws -> V {
        guard let value else { throw CheckFailure(message: "expected \(what)") }
        return value
    }
}

/// Core's two Clean scans as two fakes (folder-scope FS10): the whole home's and the folder's, each holding its own results, as core's
/// `Scope::Home` and `Scope::Folder` slots do. Nothing is removed.
actor FakeFolderCleanEngine: CleanFolderEngine {
    let home = FakeCleanEngine()
    let folder = FakeCleanEngine()
    /// The folder each folder scan was asked to walk.
    private(set) var roots: [String] = []
    private(set) var discards = 0

    func cleanDiscover(_ options: FfiCleanOptions, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiscovery {
        try await home.cleanDiscover(options, token: token, progress: progress)
    }

    func cleanDiscoverIn(_ root: String, options: FfiCleanOptions, token: CancellationToken,
                         progress: any ProgressListener) async throws -> FfiDiscovery {
        roots.append(root)
        return try await folder.cleanDiscover(options, token: token, progress: progress)
    }

    func cleanPreview(_ candidateIds: [String], mode: FfiDeleteMode) async throws -> FfiPreview {
        try await home.cleanPreview(candidateIds, mode: mode)
    }

    func cleanProtection() async throws -> FfiProtection { try await home.cleanProtection() }
    func cleanFolderProtection() async throws -> FfiProtection { try await folder.cleanProtection() }

    func cleanKeep(_ candidateId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        try await home.cleanKeep(candidateId, expectedRevision: expectedRevision)
    }

    func cleanUnkeep(_ ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        try await home.cleanUnkeep(ruleId, expectedRevision: expectedRevision)
    }

    func cleanFolderUnkeep(_ ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        try await folder.cleanUnkeep(ruleId, expectedRevision: expectedRevision)
    }

    func cleanRemove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiRemovalReport {
        try await home.cleanRemove(previewId, token: token, progress: progress)
    }

    func cleanDiscardFolder() async { discards += 1 }
}
