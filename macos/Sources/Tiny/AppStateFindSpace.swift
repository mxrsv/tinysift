import Foundation
import TinyEngine

// Find space on the window's live state (widget-board D377): which tools scan, the cards they fill, and the one confirmed run that goes through
// each tool's own preview and move. Nothing here deletes or moves by itself.

extension AppState {
    /// A size picked in Search. It opens the sheet, then scans the tools with no fresh list of this session.
    func openFindSpace(_ goal: UInt64) {
        guard FindSpaceSwitch.isOn else { return }
        findSpace.begin(goal)
        boardAfterDisk = nil
        boardTrail = []
        boardSheet = .findSpace
        guard !findSpace.isBusy else { return }
        // A folder's list stands for the home's in its tool: it goes, unless its scan or its Undo holds it. Smart Clean's goes with its scan too:
        // without the home's list its groups and their ticks would be missing here.
        leaveSmartCleanFolder()
        leaveFolderList(.largeFiles)
        leaveFolderList(.duplicates)
        scanForFindSpace()
    }

    /// The board's way back to picks that were left, or to the result of a run that ended with the sheet closed.
    func continueFindSpace() {
        guard FindSpaceSwitch.isOn, findSpace.hasLine else { return }
        // A folder's list has no cards here.
        if !findSpace.isBusy { leaveSmartCleanFolder() }
        boardTrail = []
        boardSheet = .findSpace
    }

    /// `again` scans all three; otherwise only those whose list is missing or old. While the first scan's Full Disk Access question stands the
    /// sheet asks it and nothing runs.
    @discardableResult
    func scanForFindSpace(again: Bool = false) -> Task<Void, Never>? {
        guard !boardScanAsks, !findSpace.isBusy, !findSpace.isFinding else { return nil }
        let tools = Set(FindSpaceState.tools.filter { again || !findSpaceIsFresh($0) })
        findSpace.scans(tools)
        guard !tools.isEmpty else { return nil }
        findSpace.problem = nil
        return findSpace.scan.start(everythingSources(for: findSpace.scan).filter { tools.contains($0.key) }) { [weak self] in self?.scanWrite(besides: $0.scan) }
    }

    /// The tool has a list from the last hour that it can still act on. One whose move can be undone keeps it: a new scan ends that Undo.
    private func findSpaceIsFresh(_ tool: ScanEverythingTool) -> Bool {
        let recent = { (date: Date?) in date.map { self.folderClock().timeIntervalSince($0) < 3_600 } ?? false }
        switch tool {
        case .smartClean:
            return clean.phase == .ready && clean.discovery != nil && clean.error?.needsRescan != true && recent(clean.lastScan?.finishedAt)
                // The date outlives a relaunch, and the Trash tile scans the Trash alone: the list must hold every group.
                && clean.scopeLedger.covered.isSuperset(of: clean.smartScanSet)
        case .largeFiles: return largeFiles.phase == .found && (recent(largeFiles.listDate) || largeFiles.lastMove?.moveID != nil)
        case .duplicates:
            return [.results, .empty, .done].contains(duplicates.phase) && (recent(duplicates.scannedAt) || duplicates.lastRun?.moveID != nil)
        default: return false
        }
    }

    // MARK: The cards

    func findSpaceItems() -> [FindSpaceItem] {
        let groups = findSpaceReads(.smartClean) && clean.phase != .scanning ? findSpaceGroups() : []
        // What Smart Clean lists in any group is its own, ticked there or not: no file is offered twice, nor one a group's item holds.
        // A group turned off in Settings has no card, so it holds nothing back.
        let hidden = clean.hiddenCategories
        let held = PathSet(clean.categories.filter { !hidden.contains($0.id) }.flatMap(\.candidates).map(\.path))
        let copies = findSpaceReads(.duplicates) && !duplicates.isScanning ? duplicates.groups : []
        let files = findSpaceReads(.largeFiles) && largeFiles.phase == .found ? largeFiles.found : []
        return FindSpaceList.ordered(groups)
            + FindSpaceList.ordered(FindSpaceList.files(files, held: held, duplicates: FindSpaceList.paths(of: duplicates.groups), picked: findSpace.picked)
                + FindSpaceList.copies(copies, held: held, picked: findSpace.picked))
    }

    /// The tool is not waiting for its turn in the running scan.
    private func findSpaceReads(_ tool: ScanEverythingTool) -> Bool {
        guard findSpace.isFinding, findSpace.scanned.contains(tool) else { return true }
        return ![.waiting, .running].contains(findSpace.scan.steps[tool, default: .waiting])
    }

    private func findSpaceGroups() -> [FindSpaceItem] {
        guard let discovery = clean.discovery, smartCleanFolder == nil else { return [] }
        let basis = clean.cachedHeadroomBasis
        let ahead = CleanState.preselected(discovery, held: clean.protection.heldIDs, mode: clean.deleteMode)
        let sizes = Dictionary(clean.categories.flatMap(\.candidates).map { ($0.id, $0.sizeBytes) }, uniquingKeysWith: { first, _ in first })
        let entries = clean.smartCards
        let layout = SmartCleanCards.make(clean: clean, basis: basis)
        let cards = layout.cards.compactMap { card -> FindSpaceItem? in
            guard let entry = entries.first(where: { $0.card.id == card.id }) else { return nil }
            let ids = Set(card.categoryIDs)
            let click = basis.cardClick(in: ids, part: entry.part)
            let ticked = basis.members(of: ids, part: entry.part).intersection(clean.selection)
            // Projects someone works in are offered only where they are ticked already.
            guard card.isSelected || !click.isEmpty && !card.isInUse else { return nil }
            let bytes = card.isSelected ? card.selectedBytes : min(click.reduce(UInt64(0)) { $0.saturatingAdd(sizes[$1] ?? 0) }, card.availableBytes)
            guard bytes > 0 || card.isSelected else { return nil }
            let takes = click.union(ticked)
            let safe = takes.isSubset(of: ahead) && SmartCleanSelectedToClean.ticksRebuild(clean, among: takes)
            return FindSpaceItem(id: "card:\(card.id)", source: .group(card.id), name: card.name, caption: safe ? "" : entry.card.pill, bytes: bytes,
                                 mark: card.isSelected ? card.selected.mark : card.available.mark, isSafe: safe, isPicked: card.isSelected,
                                 isPartly: card.mark == .mixed, available: max(bytes, card.foundBytes), availableMark: card.available.mark, symbol: SmartCleanGroupSymbol.of(card.id))
        }
        // A group with no card of its own can still hold a tick (a private-looking file ticked in Review, the rest of its group gone). Clean
        // takes it, so it is shown and counted.
        let shown = Set(layout.cards.map(\.id))
        return cards + entries.filter { !shown.contains($0.card.id) }.compactMap { entry in
            let ticked = basis.members(of: Set(entry.card.categoryIDs), part: entry.part).intersection(layout.selection.candidateIDs)
            guard !ticked.isEmpty else { return nil }
            let (bytes, mark) = CleanCardsAdapter.amount(basis.selection(clean.selection, in: clean.smartScanSet, groups: ["": ticked]).byGroup[""] ?? CleanScopeTotals())
            return FindSpaceItem(id: "card:\(entry.card.id)", source: .group(entry.card.id), name: CleanCatalog.cardNames[entry.card.id] ?? entry.card.title,
                                 caption: entry.card.pill, bytes: bytes, mark: mark, isPicked: true,
                                 symbol: SmartCleanGroupSymbol.of(entry.card.id))
        }
    }

    /// The groups of the preview that will run, by name and with what goes of each. Items and sizes are the preview's alone: core has settled
    /// which of two overlapping items goes, so nothing is measured again here. A cache its tool prunes counts apart, as on the cards.
    private func findSpaceGroupRows() -> [ConfirmationCopy.Row] {
        guard let preview = clean.preview else { return [] }
        let basis = clean.cachedHeadroomBasis
        let categories = Dictionary(clean.categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let partlyRead = Set(clean.categories.flatMap(\.candidates).filter { $0.unreadableEntries > 0 }.map(\.id))
        func row(_ id: String, _ name: String, _ items: [FfiPreviewItem]) -> ConfirmationCopy.Row {
            var totals = CleanScopeTotals()
            for item in items {
                let category = categories[item.categoryId]
                if let category, CleanState.prunes(category, mode: clean.deleteMode) {
                    totals.pruneBytes = totals.pruneBytes.saturatingAdd(item.sizeBytes)
                } else {
                    totals.bytes = totals.bytes.saturatingAdd(item.sizeBytes)
                }
                if partlyRead.contains(item.candidateId) || category?.unreadable.isEmpty == false { totals.isFloor = true }
                if case .appRunning? = category?.status { totals.isFloor = true }
            }
            let (bytes, mark) = CleanCardsAdapter.amount(totals)
            return ConfirmationCopy.Row(id: "group:\(id)", title: name, trailing: CleanFigure.amount(bytes, mark: mark))
        }
        var left = preview.items
        var rows = clean.smartCards.compactMap { entry -> ConfirmationCopy.Row? in
            let members = basis.members(of: Set(entry.card.categoryIDs), part: entry.part)
            let goes = left.filter { members.contains($0.candidateId) }
            guard !goes.isEmpty else { return nil }
            left.removeAll { members.contains($0.candidateId) }
            return row(entry.card.id, CleanCatalog.cardNames[entry.card.id] ?? entry.card.title, goes)
        }
        rows += left.map { row($0.candidateId, ($0.path as NSString).lastPathComponent, [$0]) }
        return rows
    }

    /// A card was clicked. A group's tick is Smart Clean's own.
    func toggleFindSpace(_ item: FindSpaceItem) {
        guard findSpace.phase == .picking, !findSpace.isFinding else { return }
        guard case .group(let id) = item.source else {
            // A copy and what it needs to stay cannot both go: core would refuse the move.
            if !item.isPicked, let conflict = findSpaceConflict(adding: item) {
                findSpace.problem = conflict
                return
            }
            findSpace.toggle(item.id)
            return
        }
        guard CleanReviewPanelModel.lockReason(clean) == nil else { return }
        findSpace.problem = nil
        clean.toggle(card: id)
    }

    private func findSpaceConflict(adding item: FindSpaceItem) -> String? {
        let ids = Set((findSpaceItems().filter(\.isPicked) + [item]).compactMap { if case .file(let id) = $0.source { id } else { nil } })
        return LargeFilesPickConflict.first(in: largeFiles.found.filter { ids.contains($0.id) })?.text
    }

    // MARK: The sheet

    func findSpaceSheet() -> FindSpaceSheet? {
        guard let goal = findSpace.goal else { return nil }
        let items = findSpaceItems()
        let content: FindSpaceSheet.Content = switch findSpace.phase {
        case .cleaning: .cleaning
        case .done(let result): .done(result)
        case .picking, .asking: findSpace.isFinding ? .finding(findSpacePlace) : .picking
        }
        var sheet = FindSpaceSheet(goal: goal, items: items, content: content, problem: findSpace.problem, freeNow: diskNow?.free)
        guard content == .picking else { return sheet }
        let missing = FindSpaceState.tools.filter { findSpace.scanned.contains($0) && findSpace.scan.steps[$0] != .done && !findSpaceIsFresh($0) }
        sheet.notes = [FindSpaceSheet.missing(missing)].compactMap { $0 }
        if missing.isEmpty, findSpaceUnread { sheet.notes.append(BoardEverythingSheet.unreadLine) }
        return sheet
    }

    private var findSpacePlace: String {
        FindSpaceState.tools.first { findSpace.scan.steps[$0] == .running }?.looksFor ?? "Looking through your Mac"
    }

    private var findSpaceUnread: Bool {
        !largeFiles.unreadableFolders.isEmpty || !largeFiles.uncheckedProjects.isEmpty || !duplicates.unreadableFolders.isEmpty || !duplicates.unreadFiles.isEmpty
            || largeFiles.librariesLeftOut || everythingSmartCleanUnread(SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis))
    }

    /// Why Clean is off; nil when it can ask.
    func findSpaceHeld(_ sheet: FindSpaceSheet) -> String? {
        if sheet.pickedItems.isEmpty { return FindSpaceSheet.pickFirst }
        if actions.isRunning { return CleanCopy.waitForAction }
        let groups = sheet.pickedItems.contains { if case .group = $0.source { true } else { false } }
        guard groups else { return (largeFiles.scanElsewhere() ?? duplicates.scanElsewhere()).map { "\($0). \(CleanCopy.waitForIt)" } }
        return BoardReviewClean.held(BoardReviewClean.scope(removal: findSpaceRemoval, clean: clean), clean: clean, busy: false)
    }

    private var findSpaceRemoval: CleanRemoval { SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection }

    // MARK: The run

    /// The previews one press built. Each is its tool's own, runs once, and is dropped unspent on Cancel.
    @MainActor private final class FindSpacePlan {
        var files: String?
        var copies: String?
        var smart: (copy: ConfirmationCopy, previewID: String, decide: @MainActor (Bool) -> Void)?
        var run: Task<Void, Never>?
        var emptiesTrash = false
    }

    typealias FindSpacePresent = @MainActor (ConfirmationCopy, _ ticked: @escaping @MainActor () -> Void, _ decide: @escaping @MainActor (Bool) -> Void) -> Bool

    /// Clean pressed: a fresh preview from each tool, one confirmation that names everything, then each tool's own run. Any preview that
    /// cannot be built drops the others, so nothing is asked about a part. `present` replaces the dialog in checks; false when none could show.
    @discardableResult
    func cleanFindSpace(present: FindSpacePresent? = nil) -> Task<Void, Never>? {
        guard findSpace.phase == .picking, !findSpace.isFinding, let sheet = findSpaceSheet(), findSpaceHeld(sheet) == nil else { return nil }
        let picked = sheet.pickedItems
        let files = picked.compactMap { if case .file(let id) = $0.source { id } else { nil } }
        let copies = Set(picked.compactMap { if case .copies(let id) = $0.source { id } else { nil } })
        let hasGroups = picked.contains { if case .group = $0.source { true } else { false } }
        findSpace.ask()
        return Task {
            let plan = FindSpacePlan()
            if let problem = await findSpacePreviews(plan, files: files, copies: copies, hasGroups: hasGroups) {
                dropFindSpace(plan)
                findSpace.backToPicking(problem)
                return
            }
            // The sheet went while the previews were built: nothing asks over what the person opened instead.
            guard boardSheet?.kind == .findSpace else {
                dropFindSpace(plan)
                findSpace.backToPicking()
                return
            }
            let copy = FindSpaceSheet.confirmation(smart: plan.smart?.copy, groups: plan.smart == nil ? [] : findSpaceGroupRows(), files: plan.files == nil ? [] : largeFiles.previewed?.items ?? [],
                                                   copies: plan.copies == nil ? nil : duplicates.previewed)
            let confirmed = await withCheckedContinuation { (answer: CheckedContinuation<Bool?, Never>) in
                let ticked: @MainActor () -> Void = { [clean] in
                    if let smart = plan.smart, let tick = copy.tick { clean.deleteForGood(tick.ids, previewId: smart.previewID) }
                }
                if !(present ?? Self.presentFindSpace)(copy, ticked, { answer.resume(returning: $0) }) { answer.resume(returning: nil) }
            }
            guard confirmed == true else {
                dropFindSpace(plan)
                findSpace.backToPicking(confirmed == nil ? ActionCopy.confirmationUnavailable.text : nil)
                return
            }
            findSpace.clean()
            await runFindSpace(plan)
        }
    }

    private static func presentFindSpace(_ copy: ConfirmationCopy, _ ticked: @escaping @MainActor () -> Void,
                                         _ decide: @escaping @MainActor (Bool) -> Void) -> Bool {
        var shown = true
        ConfirmDialog.confirmMove(copy, ticked: ticked, unavailable: { shown = false }, finish: decide)
        return shown
    }

    /// Nil once every preview stands; otherwise why one does not.
    private func findSpacePreviews(_ plan: FindSpacePlan, files: [String], copies: Set<String>, hasGroups: Bool) async -> String? {
        if !files.isEmpty {
            await largeFiles.requestMove(ids: files) { plan.files = $1 }?.value
            guard plan.files != nil else { return largeFiles.problem ?? FindSpaceSheet.nothingCleaned }
        }
        if !copies.isEmpty {
            await duplicates.requestMove(allOf: copies) { plan.copies = $1 }?.value
            guard plan.copies != nil else { return duplicates.problem ?? FindSpaceSheet.nothingCleaned }
        }
        if hasGroups {
            let ask = boardCleanAsk()
            BoardReviewClean.request(clean: clean, busy: actions.isRunning, navigation: cleanNavigation, permissions: permissions, ask: ask,
                                     deletingForGood: settings.startsDeletingForGood, started: { plan.run = $0.run },
                                     present: { plan.smart = ($1, $2, $3) })
            while ask.isWaiting { try? await Task.sleep(for: .milliseconds(20)) }
            guard plan.smart != nil else { return clean.error?.message ?? FindSpaceSheet.nothingCleaned }
            plan.emptiesTrash = clean.previewEmptiesTrash
        }
        return nil
    }

    private func dropFindSpace(_ plan: FindSpacePlan) {
        if let id = plan.files { largeFiles.finishConfirmation(false, previewId: id) }
        if let id = plan.copies { duplicates.finishConfirmation(false, previewId: id) }
        plan.smart?.decide(false)
    }

    /// Smart Clean first: it may empty the Trash, which must never take the files the same press moves there.
    private func runFindSpace(_ plan: FindSpacePlan) async {
        var result = FindSpaceResult()
        var goesOn = true
        if let smart = plan.smart {
            smart.decide(true)
            if let run = plan.run {
                let id = clean.smartCleanRun
                await run.value
                goesOn = tellSmartClean(id, emptiesTrash: plan.emptiesTrash, movesFiles: plan.files != nil || plan.copies != nil, in: &result)
            } else {
                result.problems.append(clean.error?.message ?? FindSpaceSheet.nothingCleaned)
                goesOn = false
            }
        }
        if let id = plan.files {
            let before = largeFiles.lastMove
            let run = largeFiles.finishConfirmation(goesOn && !findSpace.stopping, previewId: id)
            await run?.value
            if let move = largeFiles.lastMove, run != nil, move != before {
                result.trashed = result.trashed.saturatingAdd(move.freed.bytes)
                result.trashedMark = CleanSizeMark.combined([result.trashedMark, move.freed.mark])
            }
            if goesOn, !findSpace.stopping, run == nil || largeFiles.problem != nil { result.problems.append(largeFiles.problem ?? LargeFilesCopy.moveFailed) }
        }
        if let id = plan.copies {
            let before = duplicates.lastRun
            let run = duplicates.finishConfirmation(goesOn && !findSpace.stopping, previewId: id)
            await run?.value
            if let move = duplicates.lastRun, run != nil, move != before {
                result.trashed = result.trashed.saturatingAdd(move.freed.bytes)
                result.trashedMark = CleanSizeMark.combined([result.trashedMark, move.freed.mark])
            }
            if goesOn, !findSpace.stopping {
                if run == nil || duplicates.problem != nil { result.problems.append(duplicates.problem ?? LargeFilesCopy.moveFailed) }
                // Core ended the move itself (its saved rules changed): the copies it did not reach are in its notice alone.
                if run != nil, duplicates.stoppedEarly, let notice = duplicates.notice { result.problems.append(notice) }
            }
        }
        if findSpace.stopping { result.problems.append(FindSpaceSheet.stoppedLine) }
        findSpace.finish(result)
    }

    /// Smart Clean's run, from its own report. False when nothing may follow it: it stopped, its end is not known, or it was to empty the Trash
    /// and may not be through with it.
    private func tellSmartClean(_ run: UUID?, emptiesTrash: Bool, movesFiles: Bool, in result: inout FindSpaceResult) -> Bool {
        guard let run, clean.reportRun == run, let report = clean.report else {
            result.problems.append(clean.error?.message ?? CleanCopy.scanFirst)
            return false
        }
        result.freed = report.bytesFreed
        result.freedMark = report.bytesFreedIsUpperBound ? .upTo : .exact
        result.trashed = report.bytesMovedToTrash
        result.requested = report.bytesRequested
        result.removed = report.deletedCount + report.movedCount + report.partlyRemovedCount
        let stayed = report.failedCount + report.skippedCount
        if stayed > 0 { result.problems.append("\(ResourceFormat.count(Int(clamping: stayed))) \(stayed == 1 ? "item" : "items") could not be cleaned. Smart Clean says why.") }
        // Finder's part was refused: the reason and where to change it, never "stopped", which is the person's own word.
        if LargeFilesTrash.finderRefused(report) {
            permissions.noteAutomationDenied()
            result.problems.append(emptiesTrash ? PermissionCopy.trashNotEmptied : CleanCopy.stopped(.automationDenied) ?? FindSpaceSheet.stoppedLine)
            if movesFiles { result.problems.append(FindSpaceSheet.filesStay) }
            return false
        }
        guard report.stopped == nil else {
            if !findSpace.stopping { result.problems.append(FindSpaceSheet.stoppedLine) }
            return false
        }
        if emptiesTrash, movesFiles, !report.results.contains(where: { $0.outcome == .trashEmptied }) {
            result.problems.append(FindSpaceSheet.trashUnsure)
            return false
        }
        return true
    }

    /// Stop: what runs ends at its next item, as its own Stop ends it, and nothing after it starts.
    func stopFindSpace() {
        if findSpace.isFinding { findSpace.scan.stop(); return }
        guard findSpace.phase == .cleaning else { return }
        findSpace.stop()
        if clean.phase == .executing { boardStopSmartClean() }
        largeFiles.stopMove()
        duplicates.stopMove()
    }

    /// The result's Empty Trash: the Trash tile's own press, with its red confirmation.
    func emptyTrashAfterFindSpace() {
        findSpace.putAway()
        boardSheet = nil
        boardEmptyTrashTile()
    }

    /// What the search field's end says while the sheet is closed; nil with nothing picked, where there is nothing to go on with.
    func findSpaceLine() -> FindSpaceSheet? {
        guard let sheet = findSpaceSheet() else { return nil }
        return sheet.content == .picking && sheet.pickedItems.isEmpty ? nil : sheet
    }

    /// The sheet's Close. A result has been read, so it goes with the sheet, and so does a goal with nothing picked; picks stay for the
    /// board's Continue, those without a card until the next scan too, and a goal whose scan waits for Full Disk Access stays for it.
    func closeFindSpace() {
        let isIdle = findSpaceLine() == nil && findSpace.picked.isEmpty && permissions.pendingScan != .findSpace
        if !findSpace.isOpen || isIdle { findSpace.putAway() }
        boardSheet = nil
    }
}
