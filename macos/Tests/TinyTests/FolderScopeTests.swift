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
        try await smartCleanFolderKeepsTheWholeHome()
        try await clearDuringAScanStopsIt()
        try await outsideTheHomeScansNothing()
        try await largeFilesFolderKeepsTheWholeHome()
        try await backToStorageRescansTheFolder()
        try await aFolderStateScansBuildOutputOnly()
        try unreadFoldersWarn()
        try await nothingReplacesABusyLargeFilesFolder()
        try await toolFoldersAreLargeFilesOnly()
        try await aFolderFollowsTheTrashSwitch()
        try await aFolderFollowsTheIdleDays()
        try await wholeHomeEntriesLeaveTheFolder()
        try await aFolderRunIsRecordedAndKeepsItsPage()
        try await aPreviewOrConfirmationKeepsTheFolder()
        try await theBoardSheetKeepsAFolderScan()
        print("PASS: 18 folder-scope checks (the board's Large Files sheet keeps a folder's scan, list and ticks from every way in, a folder's preview or open confirmation keeps it on the page, Library and hidden folders are Large Files' only, the chip's ~/ path, Storage's block in and outside the home, the confirmation names the folder, a Smart Clean folder scan keeps the whole home's results and Last scan, ✕ during a scan stops it and holds the slot until core ends it, a folder outside the home scans nothing, a Large Files folder scan keeps the whole home's list, picks and Undo, Back to Storage Explorer rescans and picks the folder, a folder state refuses a Trash scan, unread folders warn, a busy Large Files is never replaced, a folder follows the Trash switch and idle days and holds them while busy, whole-home entries leave the folder, a folder's run writes its report and adds to the cleaned total)")
    }

    typealias T = CleanTests

    static let home = "/Users/alice"
    static let domain = "tinysift-folder-scope-check"
    static let gigabyte: UInt64 = 1_000_000_000

    // MARK: Words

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

    private static func smartCleanFolderKeepsTheWholeHome() async throws {
        let rig = try await makeApp()
        defer { rig.cleanup() }
        let state = rig.state
        await rig.clean.home.useCategories([T.category("node-modules", candidates: [T.candidate("h1", size: 2 * gigabyte, path: "/Users/alice/dev/a/node_modules")])])
        await state.clean.scan()?.value
        let saved = state.clean.lastScan
        let homeDiscovery = state.clean.discovery
        let homeSelection = state.clean.selection
        try check(saved != nil && CleanLastScan.load(from: rig.store) == saved, "the whole home's scan keeps its figure")

        await rig.clean.folder.useCategories([T.category("rust-targets", candidates: [T.candidate("f1", size: 5 * gigabyte, path: "\(folderPath)/x/target")])])
        await state.openSmartClean(folder: folderPath, fromStorage: true)?.value
        let folder = try unwrap(state.smartCleanFolder)
        try check(state.screen == .smartClean && folder.fromStorage, "Storage's row opens Smart Clean on the folder")
        let roots = await rig.clean.roots
        try check(roots == [folderPath], "core is asked to walk the folder: \(roots)")
        try check(folder.clean.discovery?.categories.map(\.id) == ["rust-targets"], "the folder's own state holds the folder's result")
        try check(folder.display == "~/dev", "the chip reads the folder from ~")
        try check(state.clean.discovery == homeDiscovery && state.clean.selection == homeSelection,
                  "the whole home's results and ticks are as they were (FS10)")
        try check(state.clean.lastScan == saved && CleanLastScan.load(from: rig.store) == saved, "the folder scan never writes Last scan (FS11)")
        try check(folder.clean.lastScan == nil, "the folder's state reads no Last scan of its own")

        let homeScans = await rig.clean.home.discoveryCount
        state.leaveSmartCleanFolder()
        await state.folderDiscard?.value
        try check(state.smartCleanFolder == nil, "✕ shows the whole home")
        let (scansAfter, rootsAfter, discards) = (await rig.clean.home.discoveryCount, await rig.clean.roots, await rig.clean.discards)
        try check(scansAfter == homeScans && rootsAfter.count == 1, "✕ starts no scan (FS8)")
        try check(discards == 1, "✕ forgets the folder's result in core")
        try check(state.clean.discovery == homeDiscovery && state.clean.lastScan == saved, "the whole home is shown as it was left")
    }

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

    private static func largeFilesFolderKeepsTheWholeHome() async throws {
        let rig = try await makeApp()
        defer { rig.cleanup() }
        let state = rig.state
        let movie = FfiLargeFile(id: "h1", path: "/Users/alice/Downloads/Cap.dmg", name: "Cap installer", group: "installers",
                                 reason: "Cap is installed in Applications", freesBytes: 900_000_000, freesIsExact: true,
                                 matchedAppPath: "/Applications/Cap.app")
        await rig.files.use([movie])
        await state.largeFiles.scan(in: nil)?.value
        state.largeFiles.toggle("h1")
        let homeFound = state.largeFiles.found.map(\.id), homePicked = state.largeFiles.picked
        try check(homeFound == ["h1"] && homePicked == ["h1"], "the whole home's list and pick")

        await state.openLargeFiles(folder: folderPath, fromStorage: true)?.value
        let folder = try unwrap(state.largeFilesFolder)
        try check(state.screen == .largeFiles && folder.files.root == folderPath, "Storage's row lists the folder")
        let scanRoots = await rig.files.scanRoots
        try check(scanRoots == [nil, folderPath], "core is asked for the folder: \(scanRoots)")
        try check(state.largeFiles.found.map(\.id) == homeFound && state.largeFiles.picked == homePicked && state.largeFiles.root == nil,
                  "the whole home's list and picks are as they were (FS10)")
        try check(LargeFilesPageStatus.of(folder.files, chipNamesFolder: true) == nil,
                  "the chip names the folder, so the status does not: \(String(describing: LargeFilesPageStatus.of(folder.files, chipNamesFolder: true)))")

        let scans = await rig.files.calls.filter { $0 == "scan" }.count
        state.leaveLargeFilesFolder()
        await state.folderDiscard?.value
        try check(state.largeFilesFolder == nil, "✕ shows the whole home's list")
        let (scansAfter, discards) = (await rig.files.calls.filter { $0 == "scan" }.count, await rig.files.discards)
        try check(scansAfter == scans, "✕ starts no scan (FS8)")
        try check(discards == 1, "✕ forgets the folder's list in core")
        try check(state.largeFiles.found.map(\.id) == homeFound && state.largeFiles.picked == homePicked, "the whole home is shown as it was left")
    }

    private static func backToStorageRescansTheFolder() async throws {
        let storage = FakeStorageEngine()
        let rig = try await makeApp(storage: storage)
        defer { rig.cleanup() }
        let state = rig.state
        let home = NSHomeDirectory()
        await state.storage.scan(home)?.value
        await rig.clean.folder.useCategories([T.category("node-modules", candidates: [T.candidate("f1", path: "\(folderPath)/a/node_modules")])])
        await state.openSmartClean(folder: folderPath, fromStorage: true)?.value
        let folder = try unwrap(state.smartCleanFolder)
        await state.backToStorage(from: folder)?.value
        let scanned = await storage.scanned
        try check(state.screen == .storage && state.storagePick == folderPath, "Storage shows the folder picked (FS14)")
        try check(state.smartCleanFolder == nil, "Smart Clean is back on the whole home")
        try check(scanned == [home, home], "Storage measures the folder's place again: \(scanned)")
    }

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
                  "a folder's Smart Clean keeps its build-output cards, whatever the Projects page does: \(folderCards)")
        try check(ProjectsPageSwitch.isOn == !homeCards.contains("out"), "the whole home's drops them only while the Projects page is on")
    }

    private static func unreadFoldersWarn() throws {
        // FS13 through the page's own reading (permission-warnings R1): a folder's category with an unread path names its group, and
        // the status warns in place of `Nothing to clean`.
        var category = T.category("node-modules", candidates: [])
        let order = ["out", "recent"]
        // A folder's state keeps the build-output cards while the Projects page takes them from the whole home's.
        let cards = CleanCatalog.smartCards(projectsOn: false)
        try check(SmartCleanUnread.names(categories: [category], rowOrder: order, cards: cards).isEmpty, "a folder scan that read everything warns of nothing")
        category.unreadable = [FfiUnreadablePath(path: "\(home)/dev/locked", entries: 1, detail: "Operation not permitted")]
        let names = SmartCleanUnread.names(categories: [category], rowOrder: order, cards: cards)
        try check(!names.isEmpty, "an unread folder inside the scanned one names its group: \(names)")
        let status = LookSmartCleanStatus.make(state: .results, waiting: false, rows: 0, byHand: 0, stopped: false, failed: false, unread: names)
        try check(status.mark == .warning && status.text == LookSmartCleanStatus.unreadTitle, "and the page warns instead of Nothing to clean (FS13)")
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

    /// Every way in that speaks of the whole home (Overview's Find space to clean and cleanup card, the popover's Review cleanup and rail,
    /// a notification, the menu, Storage's Find Large Files) leaves the folder as ✕ does (FS8), so a whole-home figure opens the whole home's
    /// results (FS11) and a whole-home scan never runs behind a folder.
    private static func wholeHomeEntriesLeaveTheFolder() async throws {
        let rig = try await makeApp()
        defer { rig.cleanup() }
        let state = rig.state
        await rig.clean.folder.useCategories([T.category("node-modules", candidates: [T.candidate("f1", path: "\(folderPath)/a/node_modules")])])

        await state.openSmartClean(folder: folderPath, fromStorage: false)?.value
        state.screen = .overview
        let scan = state.findSpaceToClean()
        try check(state.screen == .smartClean && state.smartCleanFolder == nil && state.clean.phase == .scanning,
                  "Find space to clean shows the whole home and scans it there, not behind the folder")
        await scan?.value
        await state.folderDiscard?.value
        var (homeScans, discards) = (await rig.clean.home.discoveryCount, await rig.clean.discards)
        try check(homeScans == 1 && discards == 1, "one whole-home scan, and the folder's result forgotten in core")

        for (way, open) in [("Review cleanup", { state.openCleanReview() })] {
            await state.openSmartClean(folder: folderPath, fromStorage: false)?.value
            state.screen = .cpu
            open()
            try check(state.screen == .smartClean && state.smartCleanFolder == nil, "\(way) opens the whole home's results")
        }
        homeScans = await rig.clean.home.discoveryCount
        try check(homeScans == 1, "and scans nothing")

        // A folder scan under way stops first; the whole home's scan starts once core has ended it.
        await rig.clean.folder.holdDiscovery()
        await rig.clean.folder.stopHeldDiscoveryWhenCancelled()
        state.openSmartClean(folder: folderPath, fromStorage: false)
        try await waitUntil("the folder scan reaches core") { await rig.clean.roots.count == 3 }
        let waiting = state.findSpaceToClean()
        try check(state.smartCleanFolder == nil && state.clean.phase != .scanning, "Find space to clean leaves a scanning folder and waits for its stop")
        await rig.clean.folder.releaseDiscovery()
        await waiting?.value
        homeScans = await rig.clean.home.discoveryCount
        try check(homeScans == 2 && state.clean.phase == .ready, "then the whole home's scan runs")

        // Large Files: Storage's Find Large Files and the resumed whole-home scan.
        let file = FfiLargeFile(id: "f-cap", path: "\(folderPath)/Cap.dmg", name: "Cap installer", group: "installers",
                                reason: "Cap is installed in Applications", freesBytes: 900_000_000, freesIsExact: true, matchedAppPath: nil)
        await rig.files.use([file])
        for (way, open) in [("Storage's Find Large Files", { state.openLargeFiles() })] {
            await state.openLargeFiles(folder: folderPath, fromStorage: false)?.value
            state.screen = .storage
            open()
            try check(state.screen == .largeFiles && state.largeFilesFolder == nil, "\(way) opens the whole home's list")
        }
        let scansBefore = await rig.files.calls.filter { $0 == "scan" }.count
        await state.openLargeFiles(folder: folderPath, fromStorage: false)?.value
        await state.folderDiscard?.value
        await state.resumeScan(.largeFilesHome)?.value
        let roots = await rig.files.scanRoots
        try check(state.largeFilesFolder == nil && roots.count == scansBefore + 2 && roots.last == .some(nil),
                  "the resumed whole-home scan leaves the folder and scans the home: \(roots)")
    }

    /// A folder's Clean and move write their run report (RM4) where the whole home's do and add to the cleaned total; while the Clean runs,
    /// the whole home's ways in keep the folder on the page and start no scan behind it.
    private static func aFolderRunIsRecordedAndKeepsItsPage() async throws {
        let rig = try await makeApp()
        defer { rig.cleanup() }
        let state = rig.state
        let runs = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-folder-runs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: runs) }
        let store = CleanRunReportStore(directory: runs)
        state.clean.runRecorder.store = store
        state.largeFiles.runRecorder.store = store
        state.largeFiles.runRecorder.readFreeSpace = { nil }
        var freed: [UInt64] = []
        state.clean.runFreed = { bytes, _ in freed.append(bytes) }

        _ = await folderResult(rig)
        // The fake runs a removal only of what its own last scan found, so the whole home holds the folder's item too, as it would.
        await state.clean.scan()?.value
        let homeScans = await rig.clean.home.discoveryCount
        let folder = try await openFolder(rig)
        var shown: [String] = []
        await folder.confirmPreview { _, id in shown.append(id) }?.value
        let previewId = try unwrap(shown.first, "the folder's confirmation")
        await rig.clean.home.holdRemoval()
        let run = folder.finishConfirmation(true, previewId: previewId)
        try check(folder.phase == .executing, "the folder's Clean runs")
        try check(state.findSpaceToClean() == nil && state.smartCleanFolder?.clean === folder,
                  "Find space to clean keeps a cleaning folder on the page and scans nothing behind it")
        state.openCleanReview()
        try check(state.smartCleanFolder?.clean === folder && state.screen == .smartClean, "Review cleanup keeps it too")
        await rig.clean.home.releaseRemoval()
        await run?.value
        let homeScansAfter = await rig.clean.home.discoveryCount
        try check(homeScansAfter == homeScans, "no whole-home scan ran behind the folder: \(homeScansAfter)")
        let report = try unwrap(folder.report, "the folder's run report")
        try check(store.names().count == 1, "the folder's Clean writes its run report (RM4)")
        try check(freed == [report.bytesFreed], "and adds what it freed to the cleaned total: \(freed)")

        let file = FfiLargeFile(id: "f-cap", path: "\(folderPath)/Cap.dmg", name: "Cap installer", group: "installers",
                                reason: "Cap is installed in Applications", freesBytes: 900_000_000, freesIsExact: true, matchedAppPath: nil)
        await rig.files.use([file])
        await state.openLargeFiles(folder: folderPath, fromStorage: false)?.value
        let files = try unwrap(state.largeFilesFolder).files
        var moves: [String] = []
        await files.requestMove(only: "f-cap") { moves.append($1) }?.value
        await files.finishConfirmation(true, previewId: try unwrap(moves.first, "the move's confirmation"))?.value
        try check(store.names().count == 2, "a folder's move writes its run report too: \(store.names())")
        try check(files.canUndo, "the folder's move offers Undo")
        state.screen = .storage
        state.openLargeFiles()
        try check(state.screen == .largeFiles && state.largeFilesFolder?.files === files,
                  "Storage's Find Large Files keeps a folder whose move still offers Undo: only its ✕ gives that up")
    }

    /// A folder's preview being built or its confirmation open keeps it on the page as a running Clean does: the chip's ✕ and the whole
    /// home's ways in leave it alone, nothing replaces it and no whole-home scan runs behind it, so the answer reaches the state shown.
    private static func aPreviewOrConfirmationKeepsTheFolder() async throws {
        let rig = try await makeApp()
        defer { rig.cleanup() }
        let state = rig.state
        _ = await folderResult(rig)
        let folder = try await openFolder(rig)

        await rig.clean.home.holdPreviews()
        let loading = folder.requestPreview()
        try check(folder.previewLoading && folder.holdsFolderPage, "the folder's preview is being built: the chip's ✕ is off")
        state.screen = .cpu
        try check(state.findSpaceToClean() == nil && state.screen == .smartClean && state.smartCleanFolder?.clean === folder,
                  "Find space to clean keeps the folder while its preview is built, and scans nothing behind it")
        state.leaveSmartCleanFolder()
        try check(state.smartCleanFolder?.clean === folder, "nor does ✕ take it then")
        await rig.clean.home.releasePreviews()
        await loading?.value

        var shown: [String] = []
        await folder.confirmPreview { _, id in shown.append(id) }?.value
        let previewId = try unwrap(shown.first, "the folder's confirmation")
        try check(folder.pendingConfirmation == previewId && folder.holdsFolderPage, "the folder's confirmation is open")
        for (way, open) in [("Review cleanup", { state.openCleanReview() }),
                            ("Find space to clean", { _ = state.findSpaceToClean() })] {
            state.screen = .cpu
            open()
            try check(state.screen == .smartClean && state.smartCleanFolder?.clean === folder && folder.pendingConfirmation == previewId,
                      "\(way) keeps the folder and its confirmation")
        }
        try check(state.openSmartClean(folder: NSHomeDirectory(), fromStorage: true) == nil && state.smartCleanFolder?.clean === folder,
                  "Storage's Smart Clean row on the home neither replaces the folder nor scans behind it")
        let homeScans = await rig.clean.home.discoveryCount
        try check(homeScans == 0, "no whole-home scan ran: \(homeScans)")
        try check(folder.finishConfirmation(false, previewId: previewId) == nil && !folder.holdsFolderPage, "Cancel answers it")
        state.openCleanReview()
        try check(state.smartCleanFolder == nil, "then Review cleanup shows the whole home")

        let file = FfiLargeFile(id: "f-cap", path: "\(folderPath)/Cap.dmg", name: "Cap installer", group: "installers",
                                reason: "Cap is installed in Applications", freesBytes: 900_000_000, freesIsExact: true, matchedAppPath: nil)
        await rig.files.use([file])
        await state.openLargeFiles(folder: folderPath, fromStorage: false)?.value
        let files = try unwrap(state.largeFilesFolder).files
        var moves: [String] = []
        await files.requestMove(only: "f-cap") { moves.append($1) }?.value
        let moveId = try unwrap(moves.first, "the move's confirmation")
        try check(files.holdsFolderPage, "the folder's move confirmation is open")
        state.openLargeFiles()
        try check(state.largeFilesFolder?.files === files, "Large Files keeps the folder while its move confirmation is open")
        try check(state.openLargeFiles(folder: NSHomeDirectory(), fromStorage: true) == nil && state.largeFilesFolder?.files === files,
                  "Storage's Large Files row on the home neither replaces it nor scans behind it")
        try check(files.finishConfirmation(false, previewId: moveId) == nil && !files.holdsFolderPage, "Cancel answers it")
        state.openLargeFiles()
        try check(state.largeFilesFolder == nil, "then Find Large Files shows the whole home's list")
    }

    /// Spec D94: with the board on, the tile and the menu bar open the sheet over the folder, as Search does; only the sheet's own
    /// `Whole Home` leaves it. With the board off, the page's ✕ rule is unchanged (above).
    private static func theBoardSheetKeepsAFolderScan() async throws {
        let previous = WidgetBoardSwitch.override
        defer { WidgetBoardSwitch.override = previous }
        WidgetBoardSwitch.override = true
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
