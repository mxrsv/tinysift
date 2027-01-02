import Foundation
import TinyEngine

// `Scan Everything` on the window's live state (spec 2026-12-13-widget-board, D285 to D288): the tools' own scans, and what they say they found.

extension AppState {
    /// The top bar's button. The first press opens the sheet and scans; while that scan runs, and once it has ended, a press opens the sheet
    /// alone, whose Scan Again scans.
    func openEverything() {
        boardAfterDisk = nil
        boardTrail = []
        boardSheet = .everything
        if everything.phase == .idle { scanEverything() }
    }

    /// Scans every tool in turn. While the first scan's Full Disk Access question stands the sheet asks it and nothing runs.
    @discardableResult
    func scanEverything() -> Task<Void, Never>? {
        guard !boardScanAsks else { return nil }
        return everything.start(everythingSources(for: everything)) { [weak self] in self?.scanWrite(besides: $0.scan) }
    }

    /// The tools' scans for `run`, whose Stop they heed.
    func everythingSources(for run: ScanEverythingState) -> [ScanEverythingTool: ScanEverythingState.Source] {
        [.smartClean: Self.source(self, isScanning: { $0.clean.phase == .scanning }, start: { [weak run] in $0.scanSmartClean(for: run) },
                                  cancel: { $0.boardStopSmartClean() }, result: { $0.clean.lastScanRead },
                                  scansAll: { $0.clean.scopeLedger.scanning.isSuperset(of: $0.clean.smartScanSet) }),
         .projects: Self.source(self, isScanning: { $0.projects.isScanning }, start: { $0.scanProjectsForEverything() },
                                cancel: { $0.projects.cancel() }, result: { $0.projects.scannedAt }),
         .largeFiles: Self.source(self, isScanning: { $0.largeFiles.isScanning }, start: { $0.largeFiles.scan(in: nil) },
                                  // The date a running scan gives back when it stops stands for the list from before it, so that list never counts as new.
                                  cancel: { $0.largeFiles.cancel() }, result: { $0.largeFiles.listDate }),
         .duplicates: Self.source(self, isScanning: { $0.duplicates.isScanning }, start: { $0.duplicates.scan(in: nil) },
                                  cancel: { $0.duplicates.cancel() }, result: { $0.duplicates.scannedAt }),
         // Core dates the Browsers report while the caches' half may still run: without both there is no result.
         .browsers: Self.source(self, isScanning: { $0.browsers.ownScanRunning }, start: { $0.browsers.scan() }, cancel: { $0.browsers.cancel() },
                                result: { $0.browsers.scannedAt }, whole: { !$0.browsers.clean.scanCancelled && !$0.browsers.clean.scanFailed })]
    }

    /// The result a tool had before the scan that is waited for.
    @MainActor private final class ResultMark<Value: Sendable> {
        var value: Value?
        init(value: Value?) { self.value = value }
    }

    /// Every tool keeps its last result when a scan is stopped, fails or never starts: the scan finished only if `result`, the date or ID of
    /// the scan behind that result, is a new one. `whole` is false while part of it is missing.
    private static func source<Result: Equatable & Sendable>(_ state: AppState, isScanning: @escaping @MainActor (AppState) -> Bool,
                                                  start: @escaping @MainActor (AppState) -> Task<Void, Never>?,
                                                  cancel: @escaping @MainActor (AppState) -> Void, result: @escaping @MainActor (AppState) -> Result?,
                                                  whole: @escaping @MainActor (AppState) -> Bool = { _ in true },
                                                  scansAll: @escaping @MainActor (AppState) -> Bool = { _ in true }) -> ScanEverythingState.Source {
        let before = ResultMark(value: result(state))
        return ScanEverythingState.Source(
            isScanning: { [weak state] in
                guard let state else { return false }
                return isScanning(state)
            },
            start: { [weak state] in
                guard let state else { return nil }
                // A part's scan waited for just now moved the result too: only what this scan brings counts.
                before.value = result(state)
                return start(state)
            },
            cancel: { [weak state] in if let state { cancel(state) } },
            finished: { [weak state] in
                guard let state, let after = result(state) else { return false }
                return after != before.value && whole(state)
            },
            scansAll: { [weak state] in
                guard let state else { return false }
                return scansAll(state)
            })
    }

    /// Projects' scan until its list is in. The task its own scan returns goes on to measure worktrees, which nothing can stop; their sizes join
    /// the figure as they come.
    private func scanProjectsForEverything() -> Task<Void, Never>? {
        guard projects.scan() != nil else { return nil }
        return Task { [weak self] in
            while self?.projects.isScanning == true { try? await Task.sleep(for: .milliseconds(50)) }
        }
    }

    /// Smart Clean's whole-home scan, as `boardScanSmartClean` starts it, with no sheet of its own and no toast.
    private func scanSmartClean(for run: ScanEverythingState?) -> Task<Void, Never>? {
        leaveSmartCleanFolder()
        guard smartCleanFolder == nil else { return nil }
        // Before `scanBlocked`, which counts the folder's scan until it has ended.
        guard smartCleanFolderLeaving?.phase == .scanning, let settling = folderDiscard else {
            guard !clean.scanBlocked, !clean.reviewing else { return nil }
            return clean.scan(categoryIDs: clean.smartScanIDs)
        }
        return Task { [weak self] in
            await settling.value
            // Stop pressed while the folder's scan was ending had no scan here to cancel.
            guard let self, smartCleanFolder == nil, run?.stopping != true else { return }
            await clean.scan(categoryIDs: clean.smartScanIDs)?.value
        }
    }

    // MARK: What the sheet shows

    func boardEverything(now: Date) -> BoardEverythingSheet {
        let steps = Dictionary(uniqueKeysWithValues: ScanEverythingTool.allCases.map { ($0, everythingStep($0)) })
        guard everything.phase == .ended else {
            var figures: [ScanEverythingTool: String] = [:]
            var places: [ScanEverythingTool: String] = [:]
            for tool in ScanEverythingTool.allCases {
                if steps[tool] == .done {
                    figures[tool] = everythingFound(tool, items: false).map { CleanFigure.amount($0.bytes, mark: $0.mark) }
                } else if steps[tool] == .running {
                    places[tool] = everythingPlace(tool)
                }
            }
            return .scanning(steps: steps, figures: figures, places: places, stopping: everything.stopping)
        }
        var found: [ScanEverythingFound] = []
        var missing: [ScanEverythingTool: String] = [:], waitedFor: [ScanEverythingTool: BoardEverythingSheet.Waited] = [:]
        for tool in ScanEverythingTool.allCases {
            switch steps[tool] {
            case .done: if let part = everythingFound(tool, items: true) { found.append(part) }
            case .running: missing[tool] = BoardEverythingSheet.scanningNow
            case .held:
                missing[tool] = BoardEverythingSheet.couldNotStart
                waitedFor[tool] = everything.waitedFor[tool].map {
                    .init(write: $0, next: queuedScans.contains(tool.scan) ? .queued : scanWrite(besides: tool.scan) == nil ? .free : .held)
                }
            default: missing[tool] = BoardEverythingSheet.didNotFinish
            }
        }
        return .results(ScanEverythingTotals(found), missing: missing, waitedFor: waitedFor, ticks: smartCleanTicks,
                        finishedAt: everything.finishedAt, now: now)
    }

    /// Where the tool stands now. The run's word holds until the tool's own sheet scans again, during the run or after it: from then on that
    /// scan speaks for the tool.
    func everythingStep(_ tool: ScanEverythingTool) -> ScanEverythingState.Step {
        let step = everything.steps[tool, default: .waiting]
        if step == .waiting || step == .running { return step }
        if everythingScans(tool) { return .running }
        if step == .done || everythingScannedSince(tool), everythingFound(tool, items: false) != nil { return .done }
        return step == .held ? .held : .unfinished
    }

    private func everythingScans(_ tool: ScanEverythingTool) -> Bool {
        switch tool {
        case .smartClean: clean.phase == .scanning
        case .projects: projects.isScanning
        case .largeFiles: largeFiles.isScanning
        case .duplicates: duplicates.isScanning
        case .browsers: browsers.ownScanRunning
        }
    }

    /// The tool's own scan finished since this run started.
    private func everythingScannedSince(_ tool: ScanEverythingTool) -> Bool {
        guard let started = everything.startedAt else { return false }
        let last = switch tool {
        case .smartClean: clean.lastScan?.finishedAt
        case .projects: projects.scannedAt
        case .largeFiles: largeFiles.scannedAt
        case .duplicates: duplicates.scannedAt
        case .browsers: browsers.clean.scanCancelled || browsers.clean.scanFailed ? nil : browsers.scannedAt
        }
        return last.map { $0 >= started } ?? false
    }

    /// Where the running tool is, when it says.
    private func everythingPlace(_ tool: ScanEverythingTool) -> String? {
        func checked(_ count: UInt64) -> String? { count > 0 ? "\(DuplicatesCopy.count(count)) checked" : nil }
        switch tool {
        case .smartClean:
            // `scanTracker` is not observed; reading `progress` redraws the row on each of core's updates.
            _ = clean.progress
            return clean.scanTracker.line.place.map { "Checking \($0)" }
        case .projects: return nil
        case .largeFiles: return checked(largeFiles.checked)
        case .duplicates: return checked(duplicates.progress.checked)
        case .browsers: return browsers.scanning.flatMap { $0.isEmpty ? nil : "Checking \($0)" }
        }
    }

    /// Whose ticks Smart Clean's are, and whether all of it is made again: a scan also ticks what a person has to install again.
    var smartCleanTicks: BoardEverythingSheet.Ticks {
        guard let discovery = clean.discovery, !FoundMore.isTickedByHand(in: clean),
              clean.selection.isSubset(of: CleanState.preselected(discovery, held: clean.protection.heldIDs, mode: clean.deleteMode)) else { return .chosen }
        return SmartCleanSelectedToClean.ticksRebuild(clean) ? .safe : .scanned
    }

    /// What the tool's last finished scan found, its figure the one its own tile and sheet show; nil without one. `items` false leaves out the
    /// paths, which only the total needs.
    func everythingFound(_ tool: ScanEverythingTool, items: Bool) -> ScanEverythingFound? {
        switch tool {
        case .smartClean: return clean.discovery == nil ? nil : everythingSmartClean(items: items)
        case .projects:
            var part = everythingPage(.projects, tool, items: items ? everythingProjectItems : [])
            // A worktree with no size yet counts as nothing until it is measured.
            if projects.worktrees?.model.measuring == true { part?.mark = .atLeast }
            // Xcode's build files are passed over while Xcode is open.
            part?.skipsOpenApps = Self.skipsOpenApps(projects.clean.heldCategories.filter { ProjectsState.categoryIDs.contains($0.id) })
            return part
        case .largeFiles:
            return everythingPage(.largeFiles, tool, items: items ? everythingLargeItems : [],
                                  unread: !largeFiles.unreadableFolders.isEmpty || !largeFiles.uncheckedProjects.isEmpty)
        case .duplicates:
            return everythingPage(.duplicates, tool, items: items ? everythingDuplicateItems : [],
                                  unread: !duplicates.unreadableFolders.isEmpty || !duplicates.unreadFiles.isEmpty)
        case .browsers:
            // Without the caches' scan its sizes come with no path, and could count again what Smart Clean lists.
            guard browsers.clean.scopeLedger.covered.isSuperset(of: BrowsersPageModel.categoryIDs) else { return nil }
            if browsers.needsAccess { return ScanEverythingFound(tool: tool, bytes: 0, mark: .atLeast, unread: true) }
            return everythingPage(.browsers, tool, items: items ? everythingBrowserItems : [], unread: browsers.hasLocked)
        }
    }

    private func everythingPage(_ screen: Screen, _ tool: ScanEverythingTool, items: [ScanEverythingFound.Item],
                                unread: Bool = false) -> ScanEverythingFound? {
        guard case .found(let total) = pageFound(screen) else { return nil }
        guard let total else { return ScanEverythingFound(tool: tool, bytes: 0, unread: unread) }
        return ScanEverythingFound(tool: tool, bytes: total.bytes, mark: total.mark, items: items, unread: unread)
    }

    /// Smart Clean's found figure and its ticked part, as its tile and its Clean count them.
    private func everythingSmartClean(items: Bool) -> ScanEverythingFound {
        let basis = clean.cachedHeadroomBasis
        let layout = SmartCleanCards.make(clean: clean, basis: basis)
        // A card's ticks can hold more than a click on it takes (a private-looking item ticked by hand): what is found is never less.
        // What open apps hold joins it where the tile's figure does, never without a group.
        let held = layout.cards.isEmpty ? [] : FoundMore.heldFolders(in: clean)
        let bytes = layout.cards.reduce(SmartCleanHeldCaches.bytes(held)) { $0.saturatingAdd(max($1.foundBytes, $1.selectedBytes)) }
        let ticked = layout.cards.reduce(UInt64(0)) { $0.saturatingAdd($1.selectedBytes) }
        var part = ScanEverythingFound(tool: .smartClean, bytes: bytes, mark: CleanSizeMark.combined(layout.cards.map(\.foundMark)), ticked: ticked,
                                       tickedMark: CleanSizeMark.combined(layout.cards.filter { $0.selectedBytes > 0 }.map(\.selected.mark)),
                                       unread: everythingSmartCleanUnread(layout), skipsOpenApps: Self.skipsOpenApps(everythingListed, counted: Set(held.map(\.path))))
        guard items else { return part }
        var ids = layout.selection.candidateIDs
        // Projects someone works in count only what is ticked of them, as in the found figure, and so does a pnpm store.
        for card in layout.cards where !card.isInUse && !card.countsOnlyTicks {
            let cardPart = clean.smartCards.first { $0.card.id == card.id }?.part ?? .idle
            ids.formUnion(basis.ownClean(in: Set(card.categoryIDs), part: cardPart).candidateIDs)
        }
        part.items = Self.items(ids, in: clean.categories) + held.map { ScanEverythingFound.Item(path: $0.path, bytes: $0.sizeBytes) }
        return part
    }

    /// The groups Smart Clean's own sheet warns about (`BoardReview.readGaps`): a folder that could not be read, Safari kept private, apps'
    /// data left out, a scan that failed. A cache whose safety check gave no answer counts too.
    /// What an app known to be open holds is not one of them.
    func everythingSmartCleanUnread(_ layout: SmartCleanCards.Layout) -> Bool {
        if !SmartCleanUnread.groups(categories: clean.categories, rowOrder: [], cards: clean.smartCards).isEmpty { return true }
        if !SandboxAndWebCaches.leftOutGroups(clean.categories, entries: clean.smartCards).isEmpty { return true }
        if everythingListed.contains(where: { $0.locked.contains { if case .unknown = $0.reason { true } else { false } } }) { return true }
        if SandboxedAppsLine.of(leftOut: clean.containersLeftOut, readable: false) != nil { return true }
        return layout.empty.contains { card in
            switch card.reason {
            case .unread, .needsAccess, .leftOut, .failed: true
            case .held, .nothingFound, .cleaned, .nothingToClean, .needsAdministrator: false
            }
        }
    }

    /// What a scan left alone in the groups Smart Clean lists, without the folders a Kept rule covers.
    private var everythingListed: [FfiCleanCategory] {
        let shown = Set(clean.smartCards.filter { $0.part == .idle }.flatMap(\.card.categoryIDs))
        return clean.heldCategories.filter { shown.contains($0.id) }
    }

    /// Something open holds part of a group, or all of it, so nothing found is never said without it (`BoardReview.skipsUnsaid`). The folders
    /// `counted` are in the figure already.
    private static func skipsOpenApps(_ categories: [FfiCleanCategory], counted: Set<String> = []) -> Bool {
        categories.contains { category in
            if case .appRunning = category.status { return true }
            return category.held.contains { !counted.contains($0.path) } || category.locked.contains { $0.reason == .headlessChromeRunning }
        }
    }

    private var everythingProjectItems: [ScanEverythingFound.Item] {
        let worktrees = projects.attached
        return projects.shownProjects.flatMap { project -> [ScanEverythingFound.Item] in
            let outputs = ProjectsModel.cleanable(project).map { ScanEverythingFound.Item(path: $0.path, bytes: $0.sizeBytes) }
            let trees = ProjectsModel.unlocked(worktrees[project.root] ?? [])
                .map { ScanEverythingFound.Item(path: $0.row.id, bytes: $0.row.bytes ?? 0) }
            return outputs + trees
        }
    }

    /// What only another app can remove is listed but not counted, as in the tool's own figure.
    private var everythingLargeItems: [ScanEverythingFound.Item] {
        largeFiles.found.filter { !$0.isElsewhere }.map { ScanEverythingFound.Item(path: $0.path, bytes: $0.freesBytes) }
    }

    /// The extra copies: the one that stays is not counted.
    private var everythingDuplicateItems: [ScanEverythingFound.Item] {
        duplicates.groups.flatMap { group -> [ScanEverythingFound.Item] in
            let going = Set(group.tickable)
            return group.members.filter { going.contains($0.id) }.map { ScanEverythingFound.Item(path: $0.path, bytes: group.figures.share($0.id)) }
        }
    }

    /// An open browser's caches come with a size and no path from core. Smart Clean lists none of an open app but
    /// counts them: the folders it counted then stand for that size, or the total would count it twice.
    private var everythingBrowserItems: [ScanEverythingFound.Item] {
        let ids = browsers.settledProfiles.reduce(into: Set<String>()) { ids, profile in
            for part in [profile.space.bytes, profile.offline.bytes].compactMap({ $0 }) { ids.formUnion(part.ids) }
        }
        var room = browsers.settledProfiles.compactMap(\.space.bytes).filter(\.ids.isEmpty).reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
        let held = SmartCleanHeldCaches.outermost(FoundMore.heldFolders(in: clean, of: [BrowsersPageModel.cachesID]))
            .map { folder -> ScanEverythingFound.Item in
                let bytes = min(room, folder.sizeBytes)
                room -= bytes
                return ScanEverythingFound.Item(path: folder.path, bytes: bytes)
            }
        return Self.items(ids, in: browsers.clean.categories) + held
    }

    private static func items(_ ids: Set<String>, in categories: [FfiCleanCategory]) -> [ScanEverythingFound.Item] {
        categories.flatMap(\.candidates).filter { ids.contains($0.id) }.map { ScanEverythingFound.Item(path: $0.path, bytes: $0.sizeBytes) }
    }

    /// A row's tool, over this sheet for Back. A folder's list goes first, as its own ✕ takes it: the row's figure is the whole home's. A folder
    /// still scanning or with its Undo offered stays, as from every other way in (`openLargeFiles`): only that sheet's own `Whole Home` ends those.
    func openFromEverything(_ tool: ScanEverythingTool) {
        switch tool {
        case .smartClean:
            if !smartCleanFolderScanning { leaveSmartCleanFolder() }
            boardFollow(.review(.top))
        case .projects: boardFollow(.projects)
        case .largeFiles:
            leaveFolderList(.largeFiles)
            boardFollow(.largeFiles)
        case .duplicates:
            leaveFolderList(.duplicates)
            boardFollow(.duplicates)
        case .browsers: boardFollow(.browsers)
        }
    }

    /// Puts the whole home's list back in a tool's sheet; false when a folder's stays, for its scan or its Undo.
    @discardableResult
    func leaveFolderList(_ tool: Screen) -> Bool {
        switch tool {
        case .largeFiles:
            if let files = largeFilesFolder?.files, !files.isScanning, files.lastMove?.moveID == nil { leaveLargeFilesFolder() }
            return largeFilesFolder == nil
        case .duplicates:
            if let copies = duplicatesFolder?.state, !copies.isScanning, copies.lastRun?.moveID == nil { leaveDuplicatesFolder() }
            return duplicatesFolder == nil
        default: return true
        }
    }
}
