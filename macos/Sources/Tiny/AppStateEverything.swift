import Foundation
import TinyEngine

// `Scan Everything` on the window's live state (spec 2026-12-13-widget-board, D285 to D288): the tools' own scans, and what they say they found.

extension AppState {
    /// The top bar's button. The first press opens the sheet and scans; while that scan runs, and once it has ended, a press opens the sheet
    /// alone, whose Scan Again scans.
    func openEverything() {
        guard ScanEverythingSwitch.isOn else { return }
        boardAfterDisk = nil
        boardTrail = []
        boardSheet = .everything
        if everything.phase == .idle { scanEverything() }
    }

    /// Scans every tool in turn. While the first scan's Full Disk Access question stands the sheet asks it and nothing runs.
    @discardableResult
    func scanEverything() -> Task<Void, Never>? {
        guard ScanEverythingSwitch.isOn, !boardScanAsks else { return nil }
        return everything.start(everythingSources)
    }

    private var everythingSources: [ScanEverythingTool: ScanEverythingState.Source] {
        [.smartClean: .init(isScanning: { [weak self] in self?.clean.phase == .scanning },
                            start: { [weak self] in self?.scanSmartCleanForEverything() },
                            cancel: { [weak self] in self?.boardStopSmartClean() },
                            finished: { [weak self] in
                                guard let clean = self?.clean else { return false }
                                return clean.discovery != nil && !clean.scanCancelled && !clean.scanFailed
                            }),
         .projects: Self.source(self, isScanning: { $0.projects.isScanning }, start: { $0.projects.scan() },
                                cancel: { $0.projects.cancel() }, stamp: { $0.projects.scannedAt }),
         .largeFiles: Self.source(self, isScanning: { $0.largeFiles.isScanning }, start: { $0.largeFiles.scan(in: nil) },
                                  cancel: { $0.largeFiles.cancel() }, stamp: { $0.largeFiles.scannedAt }),
         .duplicates: Self.source(self, isScanning: { $0.duplicates.isScanning }, start: { $0.duplicates.scan(in: nil) },
                                  cancel: { $0.duplicates.cancel() }, stamp: { $0.duplicates.scannedAt }),
         .browsers: Self.source(self, isScanning: { $0.browsers.ownScanRunning }, start: { $0.browsers.scan() },
                                cancel: { $0.browsers.cancel() }, stamp: { $0.browsers.scannedAt })]
    }

    /// A tool that keeps its last list when a scan is stopped or fails: the scan finished only if it dated a new one.
    private static func source(_ state: AppState, isScanning: @escaping @MainActor (AppState) -> Bool,
                               start: @escaping @MainActor (AppState) -> Task<Void, Never>?, cancel: @escaping @MainActor (AppState) -> Void,
                               stamp: @escaping @MainActor (AppState) -> Date?) -> ScanEverythingState.Source {
        let before = stamp(state)
        return ScanEverythingState.Source(
            isScanning: { [weak state] in
                guard let state else { return false }
                return isScanning(state)
            },
            start: { [weak state] in
                guard let state else { return nil }
                return start(state)
            },
            cancel: { [weak state] in if let state { cancel(state) } },
            finished: { [weak state] in
                guard let state, let after = stamp(state) else { return false }
                return after != before
            })
    }

    /// Smart Clean's whole-home scan, as `boardScanSmartClean` starts it, with no sheet of its own and no toast.
    private func scanSmartCleanForEverything() -> Task<Void, Never>? {
        leaveSmartCleanFolder()
        guard smartCleanFolder == nil, !clean.scanBlocked, !clean.reviewing else { return nil }
        guard smartCleanFolderLeaving?.phase == .scanning, let settling = folderDiscard else {
            return clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
        }
        return Task { [weak self] in
            await settling.value
            guard let self, smartCleanFolder == nil else { return }
            await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        }
    }

    // MARK: What the sheet shows

    func boardEverything(now: Date) -> BoardEverythingSheet {
        let steps = everything.steps
        guard everything.phase == .ended else {
            var figures: [ScanEverythingTool: String] = [:]
            for tool in ScanEverythingTool.allCases where steps[tool] == .done {
                figures[tool] = everythingFound(tool, items: false).map { CleanFigure.amount($0.bytes, mark: $0.mark) }
            }
            let running = ScanEverythingTool.allCases.first { steps[$0] == .running }
            return .scanning(steps: steps, figures: figures, place: running.flatMap { everythingPlace($0) }, stopping: everything.stopping)
        }
        var found: [ScanEverythingFound] = []
        var missing: [ScanEverythingTool: String] = [:]
        for tool in ScanEverythingTool.allCases {
            // A scan pressed since in the tool's own sheet speaks for the tool from then on.
            if everythingScans(tool) {
                missing[tool] = "Scanning…"
            } else if steps[tool] == .done || everythingScannedSince(tool), let part = everythingFound(tool, items: true) {
                found.append(part)
            } else {
                missing[tool] = steps[tool] == .held ? BoardEverythingSheet.couldNotStart : BoardEverythingSheet.didNotFinish
            }
        }
        return .results(ScanEverythingTotals(found), missing: missing, safe: smartCleanTicksAreTheScans, finishedAt: everything.finishedAt, now: now)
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

    /// The tool's own Scan Again finished after this run ended.
    private func everythingScannedSince(_ tool: ScanEverythingTool) -> Bool {
        guard let ended = everything.finishedAt else { return false }
        let last = switch tool {
        case .smartClean: clean.lastScan?.finishedAt
        case .projects: projects.scannedAt
        case .largeFiles: largeFiles.scannedAt
        case .duplicates: duplicates.scannedAt
        case .browsers: browsers.scannedAt
        }
        return last.map { $0 > ended } ?? false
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

    /// Nothing is ticked but what a scan ticks for the person: every category of it is made again by its app or tool.
    private var smartCleanTicksAreTheScans: Bool {
        guard let discovery = clean.discovery else { return false }
        return clean.selection.isSubset(of: CleanState.preselected(discovery, held: clean.protection.heldIDs, mode: clean.deleteMode))
    }

    /// What the tool's last finished scan found, its figure the one its own tile and sheet show; nil without one. `items` false leaves out the
    /// paths, which only the total needs.
    func everythingFound(_ tool: ScanEverythingTool, items: Bool) -> ScanEverythingFound? {
        switch tool {
        case .smartClean: return clean.discovery == nil ? nil : everythingSmartClean(items: items)
        case .projects: return everythingPage(.projects, tool, items: items ? everythingProjectItems : [])
        case .largeFiles: return everythingPage(.largeFiles, tool, items: items ? everythingLargeItems : [])
        case .duplicates: return everythingPage(.duplicates, tool, items: items ? everythingDuplicateItems : [])
        case .browsers: return everythingPage(.browsers, tool, items: items ? everythingBrowserItems : [])
        }
    }

    private func everythingPage(_ screen: Screen, _ tool: ScanEverythingTool, items: [ScanEverythingFound.Item]) -> ScanEverythingFound? {
        guard case .found(let total) = pageFound(screen) else { return nil }
        guard let total else { return ScanEverythingFound(tool: tool, bytes: 0) }
        return ScanEverythingFound(tool: tool, bytes: total.bytes, mark: total.mark, items: items)
    }

    /// Smart Clean's found figure and its ticked part, as its tile and its Clean count them.
    private func everythingSmartClean(items: Bool) -> ScanEverythingFound {
        let basis = clean.cachedHeadroomBasis
        let layout = SmartCleanCards.make(clean: clean, basis: basis)
        // A card's ticks can hold more than a click on it takes (a private-looking item ticked by hand): what is found is never less.
        let bytes = layout.cards.reduce(UInt64(0)) { $0.saturatingAdd(max($1.foundBytes, $1.selectedBytes)) }
        let ticked = layout.cards.reduce(UInt64(0)) { $0.saturatingAdd($1.selectedBytes) }
        var part = ScanEverythingFound(tool: .smartClean, bytes: bytes, mark: CleanSizeMark.combined(layout.cards.map(\.foundMark)), ticked: ticked,
                                       tickedMark: CleanSizeMark.combined(layout.cards.filter { $0.selectedBytes > 0 }.map(\.selected.mark)))
        guard items else { return part }
        var ids = layout.selection.candidateIDs
        // Projects someone works in count only what is ticked of them, as in the found figure.
        for card in layout.cards where !card.isInUse {
            let cardPart = clean.smartCards.first { $0.card.id == card.id }?.part ?? .idle
            ids.formUnion(basis.ownClean(in: Set(card.categoryIDs), part: cardPart).candidateIDs)
        }
        part.items = Self.items(ids, in: clean.categories)
        return part
    }

    private var everythingProjectItems: [ScanEverythingFound.Item] {
        let worktrees = projects.attached
        return projects.shownProjects.flatMap { project -> [ScanEverythingFound.Item] in
            let outputs = ProjectsModel.cleanable(project).map { ScanEverythingFound.Item(path: $0.path, bytes: $0.sizeBytes) }
            let trees = ProjectsModel.unlocked(worktrees[project.root] ?? []).map { ScanEverythingFound.Item(path: $0.row.id, bytes: $0.row.bytes ?? 0) }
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

    /// An open browser's folders come with no path from core, and Smart Clean lists none of an open app either.
    private var everythingBrowserItems: [ScanEverythingFound.Item] {
        let ids = browsers.settledProfiles.reduce(into: Set<String>()) { ids, profile in
            for part in [profile.space.bytes, profile.offline.bytes].compactMap({ $0 }) { ids.formUnion(part.ids) }
        }
        return Self.items(ids, in: browsers.clean.categories)
    }

    private static func items(_ ids: Set<String>, in categories: [FfiCleanCategory]) -> [ScanEverythingFound.Item] {
        categories.flatMap(\.candidates).filter { ids.contains($0.id) }.map { ScanEverythingFound.Item(path: $0.path, bytes: $0.sizeBytes) }
    }
}
