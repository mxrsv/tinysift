import Foundation
import TinyEngine

// A page's own Clean scan (spec 2026-12-10-independent-page-scans, IS1): Projects and Browsers each run a `CleanState` of their own on
// `CleanPageEngine`, so their scan, results and ticks are never Smart Clean's. Core keeps each page's result apart and gives it its own
// scan slot, so a page's scan runs beside Smart Clean's; writes still take core's gate alone and wait for every scan (IS2).

/// The calls a page's own scan adds to `CleanEngine`; `Engine` in the app. Preview, Keep and removal stay `CleanEngine`'s: core finds
/// the scan by the IDs.
protocol CleanPagesEngine: CleanEngine {
    func cleanDiscoverPage(_ page: FfiCleanPage, options: FfiCleanOptions, token: CancellationToken,
                           progress: any ProgressListener) async throws -> FfiDiscovery
    func cleanPageProtection(_ page: FfiCleanPage) async throws -> FfiProtection
    func cleanPageUnkeep(_ page: FfiCleanPage, ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection
}

extension Engine: CleanPagesEngine {}

/// `CleanEngine` for one page: the scan fills that page's result, the saved rules answer about its candidates, and everything else is
/// the shared call. A `CleanState` built on it is the page's own.
struct CleanPageEngine: CleanEngine {
    let base: any CleanPagesEngine
    let page: FfiCleanPage

    func cleanDiscover(_ options: FfiCleanOptions, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiscovery {
        try await base.cleanDiscoverPage(page, options: options, token: token, progress: progress)
    }

    func cleanPreview(_ candidateIds: [String], mode: FfiDeleteMode) async throws -> FfiPreview {
        try await base.cleanPreview(candidateIds, mode: mode)
    }

    func cleanProtection() async throws -> FfiProtection { try await base.cleanPageProtection(page) }

    func cleanKeep(_ candidateId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        try await base.cleanKeep(candidateId, expectedRevision: expectedRevision)
    }

    func cleanUnkeep(_ ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        try await base.cleanPageUnkeep(page, ruleId: ruleId, expectedRevision: expectedRevision)
    }

    func cleanRemove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiRemovalReport {
        try await base.cleanRemove(previewId, token: token, progress: progress)
    }

    func cleanRemove(_ previewId: String, forGood: [String], token: CancellationToken,
                     progress: any ProgressListener) async throws -> FfiRemovalReport {
        try await base.cleanRemove(previewId, forGood: forGood, token: token, progress: progress)
    }

    func cleanProjects(token: CancellationToken) async throws -> [FfiProject] { try await base.cleanProjects(token: token) }

    /// A page names no places (its own copy says what it checks).
    func visibleCleanPlaceCount() async -> Int? { nil }
}

extension CleanState {
    /// The person is in the middle of something on this state: a review, a preview being built or shown, an open confirmation, or, for a
    /// day after they touched it, their ticks, a run's result line or why a run failed. A scheduled scan waits for it (CA2). The ticks every scan sets by
    /// itself hold nothing, and nothing holds for good: TinySift stays open for weeks in the menu bar, and a scan by hand the person did
    /// not follow with a Clean would otherwise stop the schedule without a word (release 0.17 B14).
    var holdsUser: Bool {
        if preview != nil || previewLoading || reviewing || pendingConfirmation != nil { return true }
        guard let touchedAt, !selection.isEmpty || showsResult || error != nil else { return false }
        return now().timeIntervalSince(touchedAt) < Self.touchHolds
    }

    /// How long ticks the person changed, or a run's result line, keep a scheduled scan away.
    static let touchHolds: TimeInterval = 24 * 60 * 60
}

extension AppState {
    /// A page's own `CleanState` (IS1): on `CleanPageEngine` when the engine can scan a page apart; a check's or a scene's fake engine is
    /// used as it is. It never writes Last scan, which stays Smart Clean's.
    static func pageClean(_ page: FfiCleanPage, base: any CleanEngine, actions: ActionState, defaults: UserDefaults,
                          now: @escaping () -> Date) -> CleanState {
        let engine: any CleanEngine = (base as? any CleanPagesEngine).map { CleanPageEngine(base: $0, page: page) } ?? base
        return CleanState(engine: engine, actions: actions, defaults: defaults, now: now, recordsLastScan: false, isPage: true)
    }

    /// The pages' own Clean states.
    var pageCleanStates: [CleanState] { [projects.clean, browsers.clean] }

    /// Every Clean state: Smart Clean's whole home and folder, and each page's own.
    var everyCleanState: [CleanState] { [clean] + smartCleanFolderStates + pageCleanStates }

    /// What a write of `state` changed reaches every other state at once, as one shared state did before (IS1): what a run removed
    /// leaves their figures and ticks (the same folder can sit in several states' results, under other IDs), and a Kept rule saved or
    /// removed makes each one that has results read the rules again, which drops its preview. A state busy scanning or cleaning reads
    /// them with its scan's end.
    func shareWrites(of state: CleanState) {
        state.removedPaths = { [weak self, weak state] paths in
            for other in self?.everyCleanState ?? [] where other !== state { other.removedElsewhere(paths: paths) }
        }
        state.rulesChanged = { [weak self, weak state] in
            for other in self?.everyCleanState ?? [] where other !== state && other.discovery != nil { other.loadProtection() }
        }
    }

    /// Every Empty Trash names the worktrees the Projects sheet moved there (spec 2026-12-25-projects-worktree-safety), whichever Clean
    /// state it runs on.
    func nameTrashedWorktrees(in state: CleanState) {
        state.trashedWorktrees = { [weak self] in
            // Read at the press: the Develop menu turns worktrees on and off while the app runs.
            guard let self, AgentWorktreesSwitch.isOn else { return [] }
            guard let runs = await worktrees.history() else { return nil }
            return await Task.detached { CleanHistory.trashed(runs) }.value
        }
        state.putBackOffered = { [weak self] in await self?.putBack.offeredNow() ?? 0 }
    }

    /// Binds a page's own state to the rest of the app as Smart Clean's folder state is bound (folder-scope FS9): its scan waits only
    /// for a write elsewhere, its writes for any scan elsewhere, and it sorts by the same idle days and records its runs as Smart Clean's.
    func followClean(_ state: CleanState, as own: RunningScan) {
        state.writeElsewhere = { [weak self] in self?.runningWrite(besides: own) != nil }
        state.runsBesideWrite = { [weak self] in self?.scansBesideHomebrew(own) == true }
        state.heldBy = { [weak self] in self?.runningWrite(besides: own) }
        state.scanElsewhere = { [weak self] in self?.runningScan(besides: own)?.holdsUp }
        state.buildOutputIdleDays = { [weak self] in self?.clean.buildOutputIdleDays() ?? AppSettings.Default.buildOutputIdleDays }
        state.projectFolders = { [weak self] in self?.clean.projectFolders() ?? [] }
        // The app sets the report store after this (`AppUpdater`) and gives the pages the same one.
        Self.recordRuns(state.runRecorder, as: clean.runRecorder)
        state.runFreed = { [weak self] in self?.clean.runFreed($0, $1) }
        state.scanFinished = { [weak self] in self?.clean.scanFinished() }
        state.runRemoved = { [weak self] in self?.clean.runRemoved() }
    }
}
