import AppKit
import Foundation

// Smart Clean and Large Files on one folder: how a page opens on a folder, returns to the whole home, and goes back
// to Storage. Each folder gets a state of its own beside the whole home's (`SmartCleanFolder`, `LargeFilesFolder`),
// sharing the same action guard and core's gate so a folder's scan and the whole home's wait for each other.

extension AppState {
    // MARK: Smart Clean

    /// Storage's `Smart Clean` row or `Scan Folder…` (FS4, FS6): Smart Clean opens on `path` and scans it for build output. The home itself
    /// is the whole home's scan. A folder outside the home scans nothing (core refuses it too).
    /// Nothing starts while `smartCleanFolderHeldReason` says why (every control that calls this is off then).
    @discardableResult
    func openSmartClean(folder path: String, fromStorage: Bool) -> Task<Void, Never>? {
        guard FolderScopePath.isInsideHome(path), let base = cleanFolderEngine, smartCleanFolderHeldReason == nil else { return nil }
        // A folder whose preview or confirmation is under way stays: nothing replaces it or scans the whole home behind it.
        guard smartCleanFolder?.clean.holdsFolderPage != true else { return nil }
        // `Library` and hidden folders hold tools' own files, never a project's build output (FS15); core refuses them too.
        guard FolderScopePath.smartCleanAllows(path) else { return nil }
        guard path != NSHomeDirectory() else {
            leaveSmartCleanFolder()
            if fromStorage, boardSheet == .disk { boardFollow(.review(.top)) } else { openReviewSheet(.top) }
            return clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
        }
        // The folder shown before goes; this folder's scan replaces its results in core, so no discard is needed.
        let engine = FolderCleanEngine(base: base, root: path, after: folderDiscard)
        let folderClean = CleanState(engine: engine, actions: actions, defaults: defaults, now: folderClock, recordsLastScan: false)
        folderClean.writeElsewhere = { [weak self] in self?.runningWrite(besides: .clean) != nil || self?.clean.isBusy == true }
        folderClean.heldBy = { [weak self] in
            guard WaitingStatesSwitch.isOn, let self else { return nil }
            return runningWrite(besides: .clean) ?? (clean.isBusy ? "Smart Clean" : nil)
        }
        folderClean.scanElsewhere = { [weak self] in
            self?.runningScan(besides: .clean)?.holdsUp ?? (self?.clean.phase == .scanning ? RunningScan.clean.holdsUp : nil)
        }
        folderClean.buildOutputIdleDays = { [weak self] in self?.clean.buildOutputIdleDays() ?? AppSettings.Default.buildOutputIdleDays }
        // A folder's Clean writes its run report (RM4) and adds to the cleaned total, as the whole home's does.
        Self.recordRuns(folderClean.runRecorder, as: clean.runRecorder)
        folderClean.runFreed = { [weak self] in self?.clean.runFreed($0, $1) }
        folderClean.scanFinished = { [weak self] in self?.clean.scanFinished() }
        folderClean.runRemoved = { [weak self] in self?.clean.runRemoved() }
        folderClean.reportArrived = { [weak self] in
            self?.trashEmptied(by: $0)
            self?.boardRemoved(BoardRemoval(tile: BoardClean.smartCleanID, freed: $0.bytesFreed, moved: $0.bytesMovedToTrash))
        }
        folderClean.trashFoundEmpty = { [weak self] in self?.noTrashToEmpty() }
        folderClean.trashHoldsUndo = { [weak self] in self?.trashHoldsUndo == true }
        shareWrites(of: folderClean)
        nameTrashedWorktrees(in: folderClean)
        let folder = SmartCleanFolder(path: path, fromStorage: fromStorage, clean: folderClean)
        smartCleanFolder = folder
        // D103, D154: opened from the Startup disk sheet, the Review sheet follows it so Back returns to that folder; elsewhere it
        // opens in place while keeping any existing Review trail.
        if fromStorage, boardSheet == .disk {
            boardFollow(.review(.top))
        } else {
            boardShowFolderSheet(.smartClean)
        }
        smartCleanFolderScan = folderClean.scan()
        return smartCleanFolderScan
    }

    /// ✕ on the chip and Done's `Whole Home` (FS8): the folder's result goes and the page shows the whole home as it was left, with no
    /// scan. A running folder scan stops first, and Smart Clean's slot counts as held until it has ended in core; a running Clean or rule
    /// change, a preview being built or an open confirmation keeps the folder (`holdsFolderPage`; the chip's ✕ is off then).
    func leaveSmartCleanFolder() {
        guard let folder = smartCleanFolder, !folder.clean.holdsFolderPage else { return }
        // A scan queued on the folder's sheet was the folder's.
        cancelQueuedScan(.clean)
        let stopping = folder.clean.phase == .scanning ? smartCleanFolderScan : nil
        if stopping != nil {
            folder.clean.cancel()
            smartCleanFolderLeaving = folder.clean
        }
        smartCleanFolder = nil
        smartCleanFolderScan = nil
        guard let base = cleanFolderEngine else { return }
        afterFolderWork(stopping) { await base.cleanDiscardFolder() }
    }

    /// A folder's scan holds Smart Clean's slot: the folder shown, or one left while it scanned (FS8).
    var smartCleanFolderScanning: Bool { smartCleanFolder?.clean.phase == .scanning || smartCleanFolderLeaving?.phase == .scanning }
    /// A folder's state of Smart Clean scans, cleans or saves a rule.
    var smartCleanFolderBusy: Bool { smartCleanFolder?.clean.isBusy == true || smartCleanFolderLeaving?.phase == .scanning }
    /// Smart Clean's folder states, shown or left while scanning: each follows the Settings switches the whole home's state is bound to
    /// (the Trash switch, idle days).
    var smartCleanFolderStates: [CleanState] { [smartCleanFolder?.clean, smartCleanFolderLeaving].compactMap { $0 } }

    /// Why Storage's `Smart Clean` row and `Scan Folder…` cannot start a folder scan now (FS5, FS6): a scan or a Clean of Smart Clean's
    /// runs, or a write elsewhere holds core's gate.
    var smartCleanFolderHeldReason: String? {
        if let write = runningWrite(besides: .clean) { return RunningScan.waitFor(write) }
        if clean.isBusy || smartCleanFolderBusy { return RunningScan.waitFor("Smart Clean") }
        return nil
    }

    // MARK: Large Files

    /// Storage's `Large Files` row, `Scan Folder…` or Smart Clean's `Find Large Files Here` (FS4, FS6, FS9, FS12): Large Files opens on
    /// `path` and lists only what lies inside it. The home itself is the whole home's page, not scanned again. Nothing starts while
    /// `largeFilesFolderHeldReason` says why, so a move or an Undo of the folder shown is never replaced under it.
    @discardableResult
    func openLargeFiles(folder path: String, fromStorage: Bool) -> Task<Void, Never>? {
        guard FolderScopePath.isInsideHome(path), largeFilesFolderHeldReason == nil else { return nil }
        // A folder whose move confirmation is open stays: nothing replaces it or scans the whole home behind it.
        guard largeFilesFolder?.files.holdsFolderPage != true else { return nil }
        guard path != NSHomeDirectory() else {
            leaveLargeFilesFolder()
            if fromStorage, boardSheet == .disk { boardFollow(.largeFiles) } else { boardShowFolderSheet(.largeFiles) }
            return largeFiles.phase == .idle ? largeFiles.scan(in: nil) : nil
        }
        let engine = FolderLargeFilesEngine(base: largeFilesFolderEngine, root: path, after: folderDiscard)
        let files = LargeFilesState(engine: engine, actions: actions, now: folderClock, sizes: largeFiles.sizes)
        files.writeElsewhere = { [weak self] in self?.runningWrite(besides: .largeFiles) != nil || self?.largeFiles.isBusy == true }
        files.runsBesideWrite = { [weak self] in self?.scansBesideHomebrew(.largeFiles) == true && self?.largeFiles.isBusy != true }
        files.heldBy = { [weak self] in
            self?.runningWrite(besides: .largeFiles) ?? (self?.largeFiles.isBusy == true ? AppState.Screen.largeFiles.title : nil)
        }
        files.scanElsewhere = { [weak self] in
            self?.runningScan(besides: .largeFiles)?.holdsUp ?? (self?.largeFiles.isScanning == true ? RunningScan.largeFiles.holdsUp : nil)
        }
        // A folder's move writes its run report (RM4), as the whole home's does.
        Self.recordRuns(files.runRecorder, as: largeFiles.runRecorder)
        largeFilesFolder = LargeFilesFolder(path: path, fromStorage: fromStorage, files: files)
        if fromStorage, boardSheet == .disk {
            boardFollow(.largeFiles)
        } else {
            boardShowFolderSheet(.largeFiles)
        }
        largeFilesFolderScan = files.scan(in: path)
        return largeFilesFolderScan
    }

    /// ✕ on Large Files' chip (FS8): the folder's list, picks and Undo go, and the page shows the whole home's list as it was left, with
    /// no scan. A running folder scan stops first, and Large Files' slot counts as held until it has ended in core; a move or an Undo
    /// keeps the folder (the ✕ is off then), and so does an open move confirmation (`holdsFolderPage`).
    func leaveLargeFilesFolder() {
        guard let folder = largeFilesFolder, !folder.files.holdsFolderPage else { return }
        cancelQueuedScan(.largeFiles)
        let stopping = folder.files.isScanning ? largeFilesFolderScan : nil
        folder.files.cancel()
        largeFilesFolder = nil
        largeFilesFolderScan = nil
        if let stopping {
            largeFilesFolderLeaving = stopping
            Task { [weak self] in
                await stopping.value
                if self?.largeFilesFolderLeaving == stopping { self?.largeFilesFolderLeaving = nil }
            }
        }
        let base = largeFilesFolderEngine
        afterFolderWork(stopping) { await base.largeFilesDiscardFolder() }
    }

    /// A folder's scan holds Large Files' slot: the folder shown, or one left while it scanned (FS8).
    var largeFilesFolderScanning: Bool { largeFilesFolder?.files.isScanning == true || largeFilesFolderLeaving != nil }
    /// A folder's state of Large Files scans, moves or undoes.
    var largeFilesFolderBusy: Bool { largeFilesFolder?.files.isBusy == true || largeFilesFolderLeaving != nil }

    /// Why Large Files' `Scan Folder…`, Storage's `Large Files` row and Smart Clean's `Find Large Files Here` cannot start a folder scan
    /// now (FS5, FS6, FS9): a scan or a move of Large Files' runs, or a write elsewhere holds core's gate.
    var largeFilesFolderHeldReason: String? {
        if let write = scanWrite(besides: .largeFiles) { return RunningScan.waitFor(write) }
        if largeFiles.isBusy || largeFilesFolderBusy { return RunningScan.waitFor(AppState.Screen.largeFiles.title) }
        return nil
    }

    // MARK: Duplicates

    /// Storage's `Find Duplicates Here` (R1): Duplicates opens on `path` and lists only what lies inside it, kept apart from the whole
    /// home's list. The home itself is the whole home's page, not scanned again. Nothing starts while `duplicatesFolderHeldReason` says
    /// why, so a move or an Undo of the folder shown is never replaced under it.
    @discardableResult
    func openDuplicates(folder path: String, fromStorage: Bool) -> Task<Void, Never>? {
        guard FolderScopePath.isInsideHome(path), duplicatesFolderHeldReason == nil else { return nil }
        guard duplicatesFolder?.state.holdsFolderPage != true else { return nil }
        guard path != NSHomeDirectory() else {
            leaveDuplicatesFolder()
            boardShowFolderSheet(.duplicates)
            return duplicates.phase == .notScanned ? duplicates.scan(in: nil) : nil
        }
        let engine = FolderDuplicatesEngine(base: duplicatesFolderEngine, root: path, after: folderDiscard)
        let state = DuplicatesState(engine: engine, actions: actions, now: folderClock)
        state.editsAfterMove = { true }
        state.writeElsewhere = { [weak self] in self?.runningWrite(besides: .duplicates) != nil || self?.duplicates.isBusy == true }
        state.runsBesideWrite = { [weak self] in self?.scansBesideHomebrew(.duplicates) == true && self?.duplicates.isBusy != true }
        state.scanElsewhere = { [weak self] in
            self?.runningScan(besides: .duplicates)?.holdsUp ?? (self?.duplicates.isScanning == true ? RunningScan.duplicates.holdsUp : nil)
        }
        duplicatesFolder = DuplicatesFolder(path: path, fromStorage: fromStorage, state: state)
        boardShowFolderSheet(.duplicates)
        duplicatesFolderScan = state.scan(in: path)
        return duplicatesFolderScan
    }

    /// ✕ on Duplicates' folder chip: the folder's list, ticks and Undo go, and the page shows the whole home's list as it was left, with
    /// no scan. A running folder scan stops first and holds the slot until it has ended in core; a move, an Undo or an open
    /// confirmation keeps the folder.
    func leaveDuplicatesFolder() {
        guard let folder = duplicatesFolder, !folder.state.holdsFolderPage else { return }
        cancelQueuedScan(.duplicates)
        let stopping = folder.state.isScanning ? duplicatesFolderScan : nil
        folder.state.cancel()
        duplicatesFolder = nil
        duplicatesFolderScan = nil
        if let stopping {
            duplicatesFolderLeaving = stopping
            Task { [weak self] in
                await stopping.value
                if self?.duplicatesFolderLeaving == stopping { self?.duplicatesFolderLeaving = nil }
            }
        }
        let base = duplicatesFolderEngine
        afterFolderWork(stopping) { await base.duplicatesDiscardFolder() }
    }

    /// A folder's scan holds Duplicates' slot: the folder shown, or one left while it scanned.
    var duplicatesFolderScanning: Bool { duplicatesFolder?.state.isScanning == true || duplicatesFolderLeaving != nil }
    /// A folder's state of Duplicates scans, moves or undoes.
    var duplicatesFolderBusy: Bool { duplicatesFolder?.state.isBusy == true || duplicatesFolderLeaving != nil }

    /// Why a Duplicates folder scan cannot start now: a scan or a move of Duplicates runs, or a write elsewhere holds core's gate.
    var duplicatesFolderHeldReason: String? {
        if let write = scanWrite(besides: .duplicates) { return RunningScan.waitFor(write) }
        if duplicates.isBusy || duplicatesFolderBusy { return RunningScan.waitFor(AppState.Screen.duplicates.title) }
        return nil
    }

    /// A folder's runs are recorded where the whole home's are: the app sets that folder at launch (`AppUpdater`), checks set their own,
    /// scenes none.
    static func recordRuns(_ recorder: CleanRunRecorder, as home: CleanRunRecorder) {
        recorder.store = home.store
        recorder.readFreeSpace = home.readFreeSpace
    }

    /// Runs `work` once what folders left behind has settled in core: the discards before it and `stopped`, a scan cancelled but
    /// perhaps not yet ended. The next folder scan of either page waits for all of it (`FolderCleanEngine.after`).
    private func afterFolderWork(_ stopped: Task<Void, Never>?, _ work: @escaping @Sendable () async -> Void) {
        let before = folderDiscard
        folderDiscard = Task {
            await before?.value
            await stopped?.value
            await work()
        }
    }

    // MARK: Scan Folder… and Back to Storage

    typealias FolderTool = FolderScopeEntry.Tool

    /// `Scan Folder…` (FS6): the system folder picker, folders only, from the home. A pick outside the home scans nothing and says why
    /// in the window's notice.
    func pickFolder(for tool: FolderTool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        panel.prompt = FolderScopeCopy.pickPrompt
        panel.message = switch tool {
        case .smartClean: FolderScopeCopy.smartCleanPickHelp
        case .largeFiles: FolderScopeCopy.largeFilesPickHelp
        case .duplicates: FolderScopeCopy.duplicatesPickHelp
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Core walks real folders only: a pick through a link is the folder it reaches.
        let path = url.resolvingSymlinksInPath().path
        guard FolderScopePath.isInsideHome(path) else {
            actions.post(ActionNotice(tone: .warning, text: FolderScopeCopy.homeOnly))
            return
        }
        guard tool != .smartClean || FolderScopePath.smartCleanAllows(path) else {
            actions.post(ActionNotice(tone: .warning, text: FolderScopeCopy.toolFolder))
            return
        }
        switch tool {
        case .smartClean: openSmartClean(folder: path, fromStorage: false)
        case .largeFiles: openLargeFiles(folder: path, fromStorage: false)
        case .duplicates: openDuplicates(folder: path, fromStorage: false)
        }
    }

    /// Done's `Back to Storage Explorer` (FS14): Storage shows the folder's place again, the folder picked, scanned again so its size
    /// matches what was freed. Smart Clean goes back to the whole home.
    @discardableResult
    func backToStorage(from folder: SmartCleanFolder) -> Task<Void, Never>? {
        leaveSmartCleanFolder()
        storagePick = folder.path
        screen = .storage
        // Storage's folder level shows the cleaned folder's place again, its row lit briefly (A11).
        if storageLevels.current != .folder { storageLevels.reset(to: .folder) }
        storageLevels.light(folder.path)
        if let requested = storage.lastRequestedPath, StorageState.contains(requested, folder.path) {
            return storage.scanAgain()
        }
        return storage.scan(folder.path)
    }
}

extension AppState {
    /// A folder scope (the sheet's own Scan Folder…, or home again) lands on its sheet as any way in does, but an open sheet keeps its
    /// trail and its crumb (D154): Large Files opened from the disk sheet still goes Back to it after a folder scan. With the sheet
    /// closed it starts a new trail, as a tile does.
    func boardShowFolderSheet(_ page: Screen) {
        if page == .smartClean {
            let kept = boardSheet?.kind == .review ? (trail: boardTrail, afterDisk: boardAfterDisk) : nil
            boardAfterDisk = kept?.afterDisk
            boardTrail = kept?.trail ?? []
            boardSheet = .review(.top)
            return
        }
        let sheet: BoardSheet = page == .duplicates ? .duplicates : .largeFiles
        let kept = boardSheet == sheet ? (trail: boardTrail, afterDisk: boardAfterDisk) : nil
        screen = page
        if let kept {
            boardTrail = kept.trail
            boardAfterDisk = kept.afterDisk
        }
    }
}
