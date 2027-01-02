import Foundation
import TinyEngine

// Search's commands on the window's state (widget-board D340): what the app already holds for them, and what each does. A command calls what its
// own button on the board calls, so every guard, review and confirmation of that button stands here too.
//
// Public API
//   AppState.searchCommandSources(now:)   what the commands and details are built from; reads nothing new
//   AppState.run(_: SearchCommand)        runs one; whether Search closes

extension AppState {
    /// Search stands on the board alone: over a sheet, a card or Settings it would cover what the person is doing.
    var searchFits: Bool { shows(.search) && boardSheet == nil && guidedCard == nil && !settingsShowing && !boardEditor.editing }

    func searchCommandSources(now: Date, goals: [SpaceGoal] = []) -> SearchCommandSources {
        var sources = SearchCommandSources()
        if !goals.isEmpty { sources.goal = searchSpaceGoal(now: now, goals: goals) }
        let source = OverviewCleanLists.source(clean: clean, now: now)
        sources.smartClean = searchSmartClean(source, now: now)
        sources.cleanup = source.catalogue.map { entry in
            let card = source.cards.first { $0.id == entry.id && $0.foundBytes > 0 }
            return .init(id: entry.id, found: card.map { CleanFigure.amount($0.foundBytes, mark: $0.foundMark) })
        }
        if listedScreens.contains(.projects) { sources.cleanup.append(.init(id: SearchWords.derivedData)) }
        if case let .holds(bytes, items, mark) = trash.phase, items > 0, trash.press == .none {
            sources.trash = .init(size: bytes == 0 ? nil : CleanFigure.amount(bytes, mark: mark), items: items)
        }
        readApps(into: &sources)
        sources.browsers = searchBrowsers
        sources.files = largeFiles.found.map { .init(name: $0.name, path: $0.path, size: $0.freesBytes == 0 ? nil : LargeFilesFigure(files: [$0]).text,
                                                             onDisk: LargeFilesElsewhereCopy.onDisk($0),
                                                             backup: LargeFilesBackupCopy.search($0)) }
        sources.logins = loginItems.rows.map {
            .init(id: $0.id, name: $0.said, owner: $0.ownerName, identifier: $0.name, on: $0.on, running: $0.running,
                  starts: LoginItemsCopy.starts($0.start, on: $0.on), locked: $0.lock.map(LoginItemsCopy.lockedHelp))
        }
        sources.tools = Self.searchScans.filter(listedScreens.contains).map {
            .init(screen: $0, title: title(of: $0), scanning: scans($0))
        }
        if let own = loginItems.ownItem, !own.needsApproval { sources.toggles[.openAtLogin] = own.isOn }
        sources.toggles[.sharesUsage] = settings.sharesUsage
        sources.scansEverything = everything.phase == .running
        return sources
    }

    /// The tools whose sheet has a scan of its own to start.
    private static let searchScans: [Screen] = [.projects, .largeFiles, .duplicates, .browsers, .docker]

    private func scans(_ tool: Screen) -> Bool {
        switch tool {
        case .projects: projects.isScanning
        case .largeFiles: largeFiles.isScanning
        case .duplicates: duplicates.isScanning
        case .browsers: browsers.phase == .scanning
        case .docker: docker.isScanning
        default: false
        }
    }

    private func searchSmartClean(_ source: (phase: OverviewCleanLists.Phase, catalogue: [OverviewCleanLists.Entry], cards: [SmartCleanCard], refused: Set<String>),
                                  now: Date) -> SearchCommandSources.SmartClean {
        let board = boardClean(now: now)
        let phase: SearchCommandSources.SmartClean.Phase = switch source.phase {
        case _ where boardCleaning(now: now) != nil: .cleaning
        case .never: .never
        case .scanning: .scanning
        case .results: .results
        }
        let groups = source.cards.filter { $0.foundBytes > 0 }.sorted { $0.foundBytes > $1.foundBytes }
            .map { SearchFact(label: $0.name, value: CleanFigure.amount($0.foundBytes, mark: $0.foundMark)) }
        // A failed scan keeps the figure before it, as the tile does.
        let before: String? = if case .failed(let kept) = board.smart.state { kept } else { nil }
        let status = SmartCleanStatus.of(clean)
        return .init(phase: phase, found: board.foundAmount ?? before, groups: groups, age: board.age, failed: clean.scanFailed, waiting: status.isWaiting,
                     cleanable: status.mode == .results)
    }

    private func readApps(into sources: inout SearchCommandSources) {
        let installed = uninstall.sizing ?? uninstall.apps
        let casks = cask.homebrew == .missing ? [] : cask.updates
        let releases = releases?.offered(in: installed, besides: casks) ?? []
        let rows = AppsTableModel.rows(listed: installed, sizing: uninstall.sizing != nil, kinds: uninstall.kinds, details: uninstall.details,
                                       failed: uninstall.detailsFailed, running: runningBundlePaths, updates: casks,
                                       releases: releases)
        let now = groups.isEmpty ? nil : searchRunning(), listed = Set(rows.map(\.app.path))
        // What the sheet's own Update All counts: Homebrew may update an app the list does not show.
        sources.updates = casks.map { SearchFact(label: $0.name, value: $0.to) } + releases.map { SearchFact(label: $0.name, value: $0.to) }
        sources.updatesPartly = updatesPartly
        sources.apps = rows.map { row in
            let running = now.map { row.running || $0.contains(row.app, listed: listed) }
            return .init(name: row.app.name, path: row.app.path, bytes: row.unread ? nil : row.size,
                  lastUsed: UninstallCopy.lastUsed(days: row.app.lastUsedDays, running: running ?? row.running), blocked: row.app.blockedReason.map(UninstallCopy.blocked),
                  running: running, update: row.update?.to ?? row.release?.to)
        }
    }

    private var searchBrowsers: [SearchCommandSources.Browser] {
        guard browsers.report != nil else { return [] }
        return browsers.page.groups.map { group in
            let read = group.profiles.compactMap(\.space.bytes)
            let bytes = read.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
            let whole = read.count == group.profiles.count && !read.contains(where: \.isFloor)
            return .init(name: group.browser.name, size: read.isEmpty ? nil : CleanFigure.amount(bytes, mark: CleanSizeMark(unreadable: !whole, upperBound: false)),
                         profiles: group.profiles.count, extensions: group.profiles.reduce(0) { $0 + $1.extensions.count })
        }
    }

    /// Whether Search closes. A switch turns under Search, which stays; everything else goes on in the sheet, review or dialog it opens.
    func run(_ command: SearchCommand) -> Bool {
        switch command {
        case .turn(let toggle):
            turn(toggle)
            return false
        case .turnLoginItem(let id):
            turnLoginItem(id)
            return false
        case .stopSmartClean:
            boardStopSmartClean()
            return false
        case .type:
            return false
        default: break
        }
        closeSearch()
        switch command {
        case .reviewSmartClean: openReviewSheet(.top)
        case .reviewGroup(let id): openReviewSheet(.group(id))
        case .scanSmartClean: boardScanSmartClean()
        case .reviewForGoal(let target, let more): openReviewSheet(.goal(target, more: more))
        case .scanForGoal(let target, let more): scanForSpaceGoal(target: target, more: more)
        case .emptyTrash: boardEmptyTrashTile()
        case .updateApps: review(.all)
        case .updateApp(let path): review(.app(path: path))
        case .uninstall(let path, let name): boardUninstall(BoardUninstallAsk(path: path, name: name))
        case .scanEverything:
            // The button's first press scans; asked for by name it scans again as well.
            // A move that can still be undone keeps its list, as in one tool's scan below: the last results open, or the sheet with that Undo.
            // A scan that already runs there ends that Undo by itself.
            let undo: AppState.Screen? = undoStands(.largeFiles) && !largeFiles.isScanning ? .largeFiles
                : undoStands(.duplicates) && !duplicates.isScanning ? .duplicates : nil
            let again = everything.phase == .ended
            if let undo, everything.phase == .idle {
                _ = leaveFolderList(undo)
                openOnBoard(undo)
            } else {
                openEverything()
                if again, undo == nil { scanEverything() }
            }
        case .scan(let tool):
            // The sheet comes up either way: it says what a scan that cannot start waits for, and asks what a first scan asks.
            let home = leaveFolderList(tool), asks = tool == .largeFiles && permissions.asksBeforeScan && largeFiles.root == nil && largeFiles.phase == .idle
            // A move that can still be undone keeps its list, also while its Undo waits for another scan: the sheet says a new scan ends that,
            // beside its Scan Again.
            let undo = undoStands(tool)
            openOnBoard(tool)
            if home, !asks, !undo, boardRetryHeld(.scan(tool)) == nil { boardRetry(.scan(tool)) }
        case .editBoard: boardEditor.begin()
        case .settings(let section): showSettings(section)
        case .turn, .turnLoginItem, .stopSmartClean, .type: break
        }
        return true
    }

    private func undoStands(_ tool: AppState.Screen) -> Bool {
        tool == .largeFiles && largeFiles.lastMove?.moveID != nil || tool == .duplicates && duplicates.lastRun?.moveID != nil
    }

    private func review(_ updates: BoardUpdateAsk) {
        openApplicationsSheet()
        // As `boardUninstall`: a move that has the sheet keeps it.
        boardUpdateAsk = uninstall.phase == .closed && !leftovers.holdsSheet ? updates : nil
    }

    private func turn(_ toggle: SearchToggle) {
        switch toggle {
        case .openAtLogin:
            guard let own = loginItems.ownItem else { return }
            own.set(!own.isOn)
            let outcome = LoginItemsCopy.ownOutcome(own.isOn, needsApproval: own.needsApproval, name: "TinySift", failure: own.failure)
            if outcome.tone != .success { actions.post(ActionNotice(tone: outcome.tone, text: outcome.text)) }
        case .sharesUsage: settings.sharesUsage.toggle()
        }
    }

    /// The Login Items sheet's own switch. That sheet's result line is not on screen, so a change that did not happen is said in a toast.
    private func turnLoginItem(_ id: String) {
        let change = loginItems.toggle(id)
        Task { [weak self] in
            await change?.value
            guard let self, let notice = loginItems.notice, let tone = notice.tone, tone != .success else { return }
            actions.post(ActionNotice(tone: tone, text: notice.text))
        }
    }
}
