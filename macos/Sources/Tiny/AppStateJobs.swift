import Foundation

/// Each CLEAN row's work, read from the feature states (SR1). The sidebar is the one
/// place a page shows what the others are doing (SD26): there is no banner.
extension AppState {
    /// The row that carries Clean's work: Smart Clean.
    var cleanRow: Screen { .smartClean }

    /// The row Large Files' work shows on: its own page (LF1).
    var largeFilesRow: Screen { .largeFiles }

    /// The jobs running for the features behind `screen`'s row.
    func sidebarJobs(of screen: Screen) -> [SidebarJob] {
        var jobs: [SidebarJob] = []
        if screen == cleanRow {
            // Only Smart Clean's own work: Projects and Browsers scan and clean on states of their own (IS1).
            if clean.phase == .scanning { jobs.append(.reading) }
            if clean.phase == .executing || clean.protection.isWriting { jobs.append(.writing) }
        }
        if screen == .projects {
            if projects.isScanning { jobs.append(.reading) }
            if projects.cleaning || projects.clean.writes { jobs.append(.writing) }
        }
        if screen == .storage, storage.isScanning { jobs.append(.reading) }
        if screen == largeFilesRow {
            if largeFiles.isScanning { jobs.append(.reading) }
            if largeFiles.isWorking { jobs.append(.writing) }
        }
        if screen == .duplicates {
            if duplicates.isScanning { jobs.append(.reading) }
            if duplicates.isWorking { jobs.append(.writing) }
        }
        if screen == .browsers {
            if browsers.ownScanRunning { jobs.append(.reading) }
            if browsers.cleaning || browsers.clean.writes { jobs.append(.writing) }
        }
        if screen == .apps {
            // A names-first list reads on after its names are in, until every size is.
            if uninstall.isReplacingListing || uninstall.sizing != nil { jobs.append(.reading) }
            if cask.isLoadingLists { jobs.append(.reading) }
            if uninstall.phase == .executing { jobs.append(.writing) }
            if cask.isExecuting { jobs.append(.writing) }
        }
        return jobs
    }

    /// How the last job of `screen`'s features ended. A cancelled job has none: the person stopped it.
    func sidebarOutcome(of screen: Screen) -> SidebarOutcome? {
        if screen == cleanRow {
            // A scan the person stopped is not a failure (`scanCancelled`); its "Scan stopped" line is no reason for a triangle.
            if let error = clean.error, !clean.scanCancelled { return .failure("clean-error \(error.message)") }
            // Smart Clean's own run that left part of what it was asked to remove is no success, whatever it freed (SD19); the next
            // scan clears `runOutcomes`, and with it the mark.
            if let run = clean.reportRun, run == clean.smartCleanRun, clean.runOutcomes != nil, let report = clean.report,
               CleanFailureGroup.leftSome(report) {
                return .failure("clean-run-left \(run)")
            }
            guard let scan = clean.lastScan else { return nil }
            // As Storage and Large Files (SD19): with Full Disk Access refused, a scan that left groups unread counts as blocked
            // (Inferred: the Smart Clean row's mark).
            if diskAccessBlocked, clean.categories.contains(where: CleanCopy.isLowerBound) {
                return .failure("clean-blocked \(scan.finishedAt.timeIntervalSinceReferenceDate)")
            }
            return .result("clean \(scan.finishedAt.timeIntervalSinceReferenceDate)", scan.words)
        }
        if screen == .storage || screen == largeFilesRow {
            var outcomes: [SidebarOutcome] = []
            if screen == .storage { storageOutcome.map { outcomes.append($0) } }
            if screen == largeFilesRow { largeFilesOutcome.map { outcomes.append($0) } }
            guard !outcomes.isEmpty else { return nil }
            // One row, two features: a failure of either wins, the words are the first feature's.
            return SidebarOutcome(id: outcomes.map(\.id).joined(separator: "|"), words: outcomes.lazy.compactMap(\.words).first,
                                  failed: outcomes.contains(where: \.failed))
        }
        if screen == .duplicates {
            // A move or an Undo that went wrong, or a scan that failed. A scan refused because a write elsewhere held core's gate is
            // said on the page in neutral words, so it is no failure here either. The found total is the row's figure, so no words.
            if let problem = duplicates.problem { return .failure("duplicates-problem \(problem)") }
            if case .failed(let message) = duplicates.phase, message != DuplicatesCopy.busyMessage { return .failure("duplicates-error \(message)") }
            return nil
        }
        if screen == .apps {
            if case .failed(let message) = uninstall.listing { return .failure("apps-error \(message)") }
            if case .failed(let message) = cask.outdated { return .failure("updates-error \(message)") }
            // A Homebrew run that failed for an app ends with no notice: the row is the only place another page learns it (SD19).
            // An app the person stopped is not a failure.
            if let report = cask.report, report.failed.contains(where: { $0.problem != CaskStateCopy.stoppedProblem }) {
                return .failure("cask-run \(report.done) \(report.failed.map(\.token))")
            }
            let count = cask.updates.count
            guard count > 0 else { return nil }
            // With the background check the result is the set of updates, not their number (UP5): three other updates are news.
            let id = appUpdatesOn ? cask.updates.map { "\($0.id)@\($0.to)" }.sorted().joined(separator: ",") : "\(count)"
            return .result("updates \(id)", "\(count) \(count == 1 ? "update" : "updates")")
        }
        return nil
    }

    private var storageOutcome: SidebarOutcome? {
        switch storage.phase {
        case .loaded(let report, let path):
            if diskAccessBlocked, report.skippedCount > 0 { return .failure("storage-blocked \(path) \(storage.scannedAt?.timeIntervalSinceReferenceDate ?? 0)") }
            return .result("storage \(path) \(storage.scannedAt?.timeIntervalSinceReferenceDate ?? 0)", CleanCopy.bytes(report.root.bytes))
        case .failed(let message): return .failure("storage-error \(message)")
        case .idle, .scanning, .cancelled: return nil
        }
    }

    /// The sidebar's Large Files count: the rows the summary strip counts (groups 1 to 4 at the size filter; group 5 is
    /// listed only, nothing to act on here).
    static func largeFilesSidebarCount(_ largeFiles: LargeFilesState) -> Int {
        largeFiles.summary.files
    }

    private var largeFilesOutcome: SidebarOutcome? {
        // A move or review that went wrong (core's refusal, or what moved could not be confirmed).
        if let problem = largeFiles.problem { return .failure("large-problem \(problem)") }
        switch largeFiles.phase {
        case .found:
            if diskAccessBlocked, !largeFiles.unreadableFolders.isEmpty {
                return .failure("large-blocked \(largeFiles.files.map(\.id).hashValue)")
            }
            let count = Self.largeFilesSidebarCount(largeFiles)
            return .result("large \(largeFiles.files.map(\.id).hashValue)", count == 0 ? nil : "\(count) large \(count == 1 ? "file" : "files")")
        case .failed(let message): return .failure("large-error \(message)")
        case .idle, .scanning, .cancelled: return nil
        }
    }

    /// The row's mark: the page that is open counts as seen. With the background check, Applications counts only in a visible window,
    /// so a check that ends while the window is hidden still shows its mark (UP5).
    func sidebarMark(of screen: Screen) -> SidebarMark? {
        // Storage carries the Applications marks too:
        // its update count and its uninstall or update running, beside Storage's own; Applications counts as seen on its level only.
        if screen == .storage {
            let apps = sidebarOutcome(of: .apps)
            let appsSeen = (showsApplications && (visible || !appUpdatesOn)) || apps?.id == seenOutcomes[.apps]
            let own = sidebarOutcome(of: .storage)
            let ownSeen = self.screen == .storage || own?.id == seenOutcomes[.storage]
            return SidebarMark.merged(.make(jobs: sidebarJobs(of: .apps), outcome: apps, seen: appsSeen),
                                      .make(jobs: sidebarJobs(of: .storage), outcome: own, seen: ownSeen))
        }
        let outcome = sidebarOutcome(of: screen)
        let shown = self.screen == screen && (visible || !appUpdatesOn || screen != .apps)
        let seen = shown || outcome?.id == seenOutcomes[screen]
        return .make(jobs: sidebarJobs(of: screen), outcome: outcome, seen: seen)
    }

    /// A Clean, Large Files, uninstall or Homebrew run is under way: its row shows it, so the running banner does not.
    /// Only runs that hold the shared action guard count: a Quit cannot overlap them, so the running action is theirs. A Large
    /// Files preview or a Kept rule does not take the guard, and a Quit beside it keeps its line.
    var cleanFeatureWrites: Bool {
        // Login Items draws its own pending toast at the page's foot.
        clean.phase == .executing || pageCleanStates.contains { $0.phase == .executing } || largeFiles.holdsActionGuard || duplicates.holdsActionGuard || uninstall.phase == .executing || cask.isExecuting || loginItems.isChanging
    }

    /// The window draws the action toast (`ActionToast`): a notice to read, or a running action no CLEAN feature's write owns. A page
    /// with notices of its own steps aside only then; stepping aside for any banner hid a Homebrew update's progress and its Stop, which
    /// the window leaves to the page.
    var drawsActionToast: Bool {
        switch actions.banner {
        case .notice: true
        case .running: !cleanFeatureWrites
        case nil: false
        }
    }

    /// Full Disk Access is refused: a scan that skipped folders then counts as blocked (SD19), not as a result.
    private var diskAccessBlocked: Bool { if case .blocked = permissions.observation(.fullDiskAccess) { true } else { false } }

    /// The page showed its outcome: on opening it, on leaving it, and at launch for what was there before.
    func markSeen(_ screen: Screen) {
        guard appUpdatesOn, screen == .apps else {
            seenOutcomes[screen] = sidebarOutcome(of: screen)?.id
            return
        }
        // Seen only in a visible window, and remembered across launches (UP5). A row with nothing to say (the list still loading, or
        // no updates) is never stored, in memory or on disk, so a visit before the launch's check ends never forgets what was seen.
        guard visible, let id = sidebarOutcome(of: .apps)?.id else { return }
        seenOutcomes[.apps] = id
        appUpdates.saveSeen(id)
    }

    func markEveryRowSeen() { [cleanRow, .storage, largeFilesRow, .apps].forEach(markSeen) }
}
