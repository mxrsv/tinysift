import Foundation
import TinyEngine

/// The folder lists a check's core was given, in order, and whether it refuses the next as busy.
final class FakeLeftOut: @unchecked Sendable {
    var given: [[String]] = []
    var busy = false
}

/// Scripted cleanup engine for checks; it never touches the filesystem.
actor FakeCleanEngine: CleanEngine {
    nonisolated let leftOut = FakeLeftOut()
    nonisolated func setLeftOutFolders(_ folders: [String]) throws {
        if leftOut.busy { throw FfiError.Busy }
        leftOut.given.append(folders)
    }

    private(set) var executed: [String] = []
    /// The delete mode of every preview request, in order.
    private(set) var previewModes: [FfiDeleteMode] = []
    /// What a run returns; `everyOutcome` unless a check sets one.
    private var removalReport: FfiRemovalReport?
    private(set) var markersDuringExecute: [String] = []
    private var executeError: FfiError?
    private var discoverError: FfiError?
    private var previewError: FfiError?
    private var categories: [FfiCleanCategory]?
    private var panics = false
    var marker: InFlightMarker?
    private var previewCalls = 0
    private var holdingPreviews = false
    private var holdingRemoval = false
    private var heldRemoval: CheckedContinuation<Void, Never>?
    private var heldPreviews: [CheckedContinuation<Void, Never>] = []
    /// Kept-path rules, holds, failures and counters; the conformance methods live in `CleanProtectionTests.swift`.
    var script = ProtectionScript()
    /// Calls in the order Swift made them, e.g. ["discover", "protection", "preview"].
    private(set) var callLog: [String] = []
    /// The options of every discovery call, in order; `requestedIDs` is just their category lists.
    private(set) var requestedOptions: [FfiCleanOptions] = []
    var requestedIDs: [[String]] { requestedOptions.map(\.categories) }
    /// Candidate IDs of every preview request, in order.
    private(set) var previewRequests: [[String]] = []
    /// Discoveries run so far. The returned ID stays "d1": the protection reading in `CleanProtectionTests` names that one.
    private(set) var discoveryCount = 0
    /// What the engine holds after its scans, per category: a scan replaces exactly the categories it covers and leaves the
    /// rest (CO1). The scripted categories are only what the next scan finds.
    private var held: [String: FfiCleanCategory] = [:]
    /// Which discovery last replaced each category, so a preview built before a rescan can be refused (CO5).
    private var replacedAt: [String: Int] = [:]
    /// The categories and their stamps behind each preview, by preview ID.
    private var previewStamps: [String: [String: Int]] = [:]
    /// Candidates of the held categories, and of every category held so far: core refuses a preview of one that an earlier
    /// scan offered and the current set does not ("unknown candidate d1-0; scan again"). Core never reuses an ID; here a
    /// scripted ID is reused only when a check scripts the same one, so a check renames items to retire them.
    private var offered: Set<String> = []
    private var everOffered: Set<String> = []
    /// The items of every preview answered, by preview ID, for `streamRemoval`.
    private var previewItems: [String: [FfiPreviewItem]] = [:]
    /// Per-item removal as core does it (see `streamRemoval`); off, a run answers its scripted report.
    private var streaming = false
    private var failingItems: Set<String> = []
    private var pauseAfterEvents: Int?
    private var streamPause: CheckedContinuation<Void, Never>?
    private var holdingDiscovery = false
    /// Every held scan: the pages' own states scan through the same fake beside Smart Clean's.
    private var heldDiscoveries: [CheckedContinuation<Void, Never>] = []
    /// Previews answer without `covers`, as an engine that lists only descendants would.
    private var omitsCovers = false
    func record(_ call: String) { callLog.append(call) }
    var previewCount: Int { previewCalls }

    /// Previews are computed on call but answered only when released; the error, if any, is the one set at call time.
    func holdPreviews() { holdingPreviews = true }
    var heldPreviewCount: Int { heldPreviews.count }
    func releasePreview(at index: Int = 0) { heldPreviews.remove(at: index).resume() }
    func releasePreviews() {
        holdingPreviews = false
        for held in heldPreviews { held.resume() }
        heldPreviews = []
    }

    /// What `visibleCleanPlaceCount` answers; nil like the real engine until core exports the list.
    var places: Int?
    func visibleCleanPlaceCount() async -> Int? { places }
    func setPlaces(_ count: Int?) { places = count }

    /// What core says of any process that holds a cache; by default what an engine that cannot tell says.
    private var toolState = FfiToolState.unsupported
    func cleanToolState(_ process: String) async -> FfiToolState { toolState }
    func setToolState(_ state: FfiToolState) { toolState = state }

    /// The next discovery waits, with the scan visible as running, until released.
    func holdDiscovery() { holdingDiscovery = true }
    private var stopsWhenHeld = false
    /// A held discovery that was cancelled meanwhile ends as cancelled, instead of finishing as the older checks expect.
    func stopHeldDiscoveryWhenCancelled() { stopsWhenHeld = true }
    func releaseDiscovery() {
        holdingDiscovery = false
        for held in heldDiscoveries { held.resume() }
        heldDiscoveries = []
    }
    func omitCovers(_ on: Bool) { omitsCovers = on }

    /// The next runs go item by item, as core's do: administrator items first, then the rest in preview order, one `trash` event naming
    /// each item just before it is acted on and `Done` at the end unless the run was stopped. `failing` candidates end failed; every
    /// other item is deleted (or moved to the Trash where the preview says it is not permanent). A cancelled token stops the run before
    /// the next item: the rest are not attempted and the report says `cancelled`. `pausingAfter` waits after that many events, as a long
    /// item does, until `resumeStream`, so a check can press Stop mid-run.
    func streamRemoval(failing: Set<String> = [], vanished: Set<String> = [], pausingAfter: Int? = nil) {
        streaming = true
        vanishedItems = vanished
        failingItems = failing
        pauseAfterEvents = pausingAfter
    }

    var streamPaused: Bool { streamPause != nil }

    func resumeStream() {
        streamPause?.resume()
        streamPause = nil
    }

    private func stream(_ items: [FfiPreviewItem], token: CancellationToken, progress: any ProgressListener) async -> FfiRemovalReport {
        let ordered = items.filter(\.needsAdmin) + items.filter { !$0.needsAdmin }
        var results: [FfiRemovalResult] = []
        var stopped: FfiStopReason?
        for (step, item) in ordered.enumerated() {
            if stopped == nil, token.isCancelled() { stopped = .cancelled }
            if stopped == nil {
                progress.onProgress(progress: FfiProgress(operation: "trash", completed: UInt64(step), total: UInt64(ordered.count), message: item.path))
                if pauseAfterEvents == step + 1 { await withCheckedContinuation { streamPause = $0 } }
                if token.isCancelled() { stopped = .cancelled }
            }
            let outcome: FfiRemovalOutcome = stopped != nil ? .notAttempted
                : vanishedItems.contains(item.candidateId) ? .skipped(reason: .missing, detail: nil)
                : failingItems.contains(item.candidateId)
                ? .failed(reason: .deleteFailed, detail: "Directory not empty", sourceStillPresent: true)
                : item.permanent ? .deleted : .movedToTrash
            // As core fills them: measured freed bytes for a deletion, the leftover and its cause for a failure.
            let failed: Bool = if case .failed = outcome { true } else { false }
            let extent: FfiRemovalExtent = switch outcome {
            case .deleted: .removed
            case .movedToTrash: .movedToTrash
            default: .notRemoved
            }
            results.append(FfiRemovalResult(candidateId: item.candidateId, categoryId: item.categoryId, path: item.path, sizeBytes: item.sizeBytes,
                                            outcome: outcome, extent: extent, bytesFreed: outcome == .deleted ? item.sizeBytes : 0,
                                            bytesLeft: failed ? item.sizeBytes : 0, cause: failed ? .inUse : nil,
                                            rawError: failed ? "Directory not empty" : nil))
        }
        if stopped == nil { progress.onProgress(progress: FfiProgress(operation: "trash", completed: UInt64(ordered.count), total: UInt64(ordered.count), message: "Done")) }
        func count(_ keep: (FfiRemovalOutcome) -> Bool) -> UInt64 { UInt64(results.filter { keep($0.outcome) }.count) }
        func bytes(_ keep: (FfiRemovalOutcome) -> Bool) -> UInt64 { results.filter { keep($0.outcome) }.reduce(0) { $0 + $1.sizeBytes } }
        return FfiRemovalReport(
            results: results, bytesSelected: results.reduce(0) { $0 + $1.sizeBytes },
            bytesFreed: bytes { if case .deleted = $0 { true } else { false } }, bytesFreedIsUpperBound: false,
            bytesMovedToTrash: bytes { if case .movedToTrash = $0 { true } else { false } },
            deletedCount: count { if case .deleted = $0 { true } else { false } }, movedCount: count { if case .movedToTrash = $0 { true } else { false } },
            failedCount: count { if case .failed = $0 { true } else { false } }, skippedCount: count { if case .skipped = $0 { true } else { false } },
            notAttemptedCount: count { if case .notAttempted = $0 { true } else { false } }, stopped: stopped, bytesRequested: 0,
            authenticationCancelled: false)
    }

    func failExecute(with error: FfiError) { executeError = error }
    func answerRemoval(with report: FfiRemovalReport) { removalReport = report }
    /// The next run waits, as behind the authentication dialog, until released.
    func holdRemoval() { holdingRemoval = true }
    var removalHeld: Bool { heldRemoval != nil }
    func releaseRemoval() {
        holdingRemoval = false
        heldRemoval?.resume()
        heldRemoval = nil
    }
    func failDiscover(with error: FfiError?) { discoverError = error }
    /// What core would pick for a space goal, scripted from the gap, the ticks and what the sheet offers; nil cannot say.
    private var goalPick: (@Sendable (UInt64, [String], [String]) -> [String])?
    private(set) var goalsAsked: [(gap: UInt64, ticked: [String], among: [String])] = []
    func answerGoal(_ pick: (@Sendable (UInt64, [String], [String]) -> [String])?) { goalPick = pick }
    func cleanGoal(gapBytes: UInt64, ticked: [String], among: [String], mode: FfiDeleteMode) async throws -> FfiGoalSelection? {
        goalsAsked.append((gapBytes, ticked, among))
        return goalPick.map {
            let picks = $0(gapBytes, ticked, among)
            return FfiGoalSelection(candidateIds: picks, sureBytes: 0, gapBytes: gapBytes, shortfallBytes: picks.isEmpty ? gapBytes : 0, beyondDefaultCategories: [],
                             afterTrashBytes: 0, trashMode: mode == .trash, projectsMissing: false, alreadyEnough: false)
        }
    }
    /// What the Projects page's grouping returns (`cleanProjects`).
    private var scriptedProjects: [FfiProject] = []
    func useProjects(_ projects: [FfiProject]) { scriptedProjects = projects }
    private var holdsProjects = false
    private var projectsError: FfiError?
    /// The next groupings wait until they are stopped.
    func holdProjects(_ holds: Bool) { holdsProjects = holds }
    /// The next groupings fail with `error`; nil lets them answer again.
    func failProjects(_ error: FfiError?) { projectsError = error }
    func cleanProjects(token: CancellationToken) async throws -> [FfiProject] {
        callLog.append("projects")
        if holdsProjects {
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(5)) }
            throw FfiError.Cancelled
        }
        if let projectsError { throw projectsError }
        return scriptedProjects
    }
    func failPreview(with error: FfiError?) { previewError = error }
    func useCategories(_ categories: [FfiCleanCategory]) { self.categories = categories }
    func panicExecute() { panics = true }
    func observeMarker(_ marker: InFlightMarker) { self.marker = marker }

    func cleanDiscover(_ options: FfiCleanOptions, token: CancellationToken,
                       progress: any ProgressListener) async throws -> FfiDiscovery {
        callLog.append("discover")
        requestedOptions.append(options)
        if holdingDiscovery { await withCheckedContinuation { heldDiscoveries.append($0) } }
        // A Stop pressed while the scan waited ends it, as core's scan ends at its next check (only where a check asks for it).
        if stopsWhenHeld, token.isCancelled() { throw FfiError.Cancelled }
        if let discoverError { throw discoverError }
        script.discovered = true
        // An empty list is "all" and replaces everything; otherwise the categories asked for, in the fixed order of
        // `scriptedCategories()`. An ID with no category here is dropped without an error, as core drops an unknown or absent
        // provider, and what the engine held for it goes: the scan replaced it with nothing.
        let requested = Set(options.categories)
        let scripted = scriptedCategories()
        let found = requested.isEmpty ? scripted : scripted.filter { requested.contains($0.id) }
        // Core's last update: all places checked, the bytes found so far and the category finished last.
        progress.onProgress(progress: FfiProgress(operation: "scan", completed: 1, total: 1, message: "fixture",
                                                  foundBytes: found.reduce(0) { $0 + $1.totalBytes }, category: found.last?.id, currentCategory: nil))
        discoveryCount += 1
        for id in requested.isEmpty ? Set(held.keys) : requested { replacedAt[id] = discoveryCount }
        if requested.isEmpty { held = [:] } else { held = held.filter { !requested.contains($0.key) } }
        for category in found {
            held[category.id] = category
            replacedAt[category.id] = discoveryCount
        }
        offered = Set(held.values.flatMap { $0.candidates.map(\.id) })
        everOffered.formUnion(offered)
        return FfiDiscovery(discoveryId: "d1", categories: currentCategories())
    }

    /// What the engine holds now, as core's merged set: in the scripted order, a category the script no longer names at the end.
    /// Before the first scan there is nothing held, and the script stands in for it.
    func currentCategories() -> [FfiCleanCategory] {
        guard discoveryCount > 0 else { return scriptedCategories() }
        let order = scriptedCategories().map(\.id)
        return held.values.sorted { (order.firstIndex(of: $0.id) ?? .max, $0.id) < (order.firstIndex(of: $1.id) ?? .max, $1.id) }
    }

    /// What the next scan finds.
    private func scriptedCategories() -> [FfiCleanCategory] {
        typealias T = CleanTests
        if let categories { return categories }
        // The sections pin the preselection: an unproven-idle Review item stays unticked (so its
        // parent folder stays unticked under PC-C3), and Your files starts with nothing.
        return [
            T.category("safe", candidates: [T.candidate("safe-1"), T.candidate("safe-review", risk: .review, evidence: [.notGitRepo]),
                                            T.candidate("safe-parent", path: "/Users/alice/Library/Caches")], section: .buildOutput),
            T.category("review", risk: .review, candidates: [T.candidate("review-1", risk: .review), T.candidate("review-2", risk: .review)],
                       comesBack: .trashOnly),
            T.category("report", desktop: .reportOnly(reason: .notPerPathTrash), candidates: [T.candidate("report-1")]),
            T.category("running", status: .appRunning(app: "Xcode"))]
    }

    func cleanPreview(_ candidateIds: [String], mode: FfiDeleteMode) async throws -> FfiPreview {
        callLog.append("preview")
        previewRequests.append(candidateIds)
        if let stale = candidateIds.first(where: { everOffered.contains($0) && !offered.contains($0) }) {
            throw FfiError.PreviewInvalid(detail: "unknown candidate \(stale); scan again")
        }
        previewModes.append(mode)
        previewCalls += 1
        let call = previewCalls
        let failure = previewError
        if holdingPreviews { await withCheckedContinuation { heldPreviews.append($0) } }
        if let failure { throw failure }
        let all = currentCategories().flatMap(\.candidates)
        // Like Rust: held items leave first with a typed reason, then PC-C3, then overlaps merge.
        var selected = candidateIds.compactMap { id in all.first { $0.id == id } }
        var excluded: [FfiPreviewExclusion] = []
        if script.unavailable != nil { throw FfiError.ProtectionUnavailable(detail: script.unavailable ?? "") }
        for item in selected {
            if let held = script.guards(for: item.path).first {
                excluded.append(FfiPreviewExclusion(candidateId: item.id, path: item.path, reason: .protected(heldBy: held)))
            }
        }
        selected.removeAll { item in excluded.contains { $0.candidateId == item.id } }
        for item in selected {
            // A Safe item at the very same path goes with it; one inside it has to be selected.
            let unselected = all.filter { $0.id != item.id && !candidateIds.contains($0.id) && CleanState.contains(item.path, $0.path)
                                          && ($0.risk != .safe || !CleanState.contains($0.path, item.path)) }.map(\.id)
            if !unselected.isEmpty {
                excluded.append(FfiPreviewExclusion(candidateId: item.id, path: item.path, reason: .coversUnselected(candidateIds: unselected)))
            }
        }
        selected.removeAll { item in excluded.contains { $0.candidateId == item.id } }
        var kept: [FfiCleanCandidate] = []
        for item in selected.sorted(by: { $0.path.split(separator: "/").lexicographicallyPrecedes($1.path.split(separator: "/")) }) {
            if let parent = kept.last(where: { CleanState.contains($0.path, item.path) }) {
                excluded.append(FfiPreviewExclusion(candidateId: item.id, path: item.path, reason: parent.path == item.path
                    ? .duplicate(keptCandidateId: parent.id) : .insideSelected(parentCandidateId: parent.id)))
            } else {
                kept.append(item)
            }
        }
        // Rust's routing, written out here rather than borrowed from `CleanState`: no Trash route for the Trash row,
        // runtimes and root-owned caches; Rebuilt and build output removed for good only in Permanent mode.
        let categories = currentCategories()
        var toFree: UInt64 = 0, toTrash: UInt64 = 0, requested: UInt64 = 0, admin: UInt64 = 0, pruneUpTo: UInt64 = 0, upperBound = false
        let items = kept.map { item in
            let category = categories.first { $0.candidates.contains { $0.id == item.id } }!
            let permanent = switch category.desktopAction {
            case .emptyTrash, .requestRemoval, .removeWithTool, .deleteAsAdministrator: true
            // Models, installers and npx packages go to the Trash in both modes, as core's `trash_in_every_mode` says (AM5).
            case .moveToTrash: mode == .permanent && (category.section == .rebuilt || category.section == .buildOutput)
                && !CleanModelNames.categories.contains(category.id) && !CleanCatalog.trashInEveryMode.contains(category.id)
                && !CleanState.isUnclaimed(item)
            case .reportOnly: false
            }
            if category.desktopAction == .requestRemoval { requested += item.sizeBytes }
            // A removal by a tool without an estimate (uv, Bun) is only "up to", never surely freed (FG1).
            else if permanent && category.prunes { pruneUpTo += item.sizeBytes }
            else if permanent { toFree += item.sizeBytes; upperBound = upperBound || item.sizeIsUpperBound }
            else { toTrash += item.sizeBytes }
            if category.needsAdmin { admin += item.sizeBytes }
            return FfiPreviewItem(candidateId: item.id, categoryId: category.id, path: item.path, sizeBytes: item.sizeBytes, risk: item.risk,
                                  covers: omitsCovers ? [] : all.filter { $0.id != item.id && CleanState.contains(item.path, $0.path) }.map {
                                      FfiCoveredCandidate(candidateId: $0.id, path: $0.path, risk: $0.risk, selected: candidateIds.contains($0.id))
                                  },
                                  permanent: permanent, needsAdmin: category.needsAdmin,
                                  canSkipTrash: !permanent && skipsTrash.contains(item.id))
        }
        let previewId = "p\(candidateIds.count)-\(call)"
        previewItems[previewId] = items
        previewStamps[previewId] = Dictionary(items.map { ($0.categoryId, replacedAt[$0.categoryId] ?? 0) }, uniquingKeysWith: { first, _ in first })
        return FfiPreview(previewId: previewId, items: items, excluded: excluded,
                          bytesSelected: items.reduce(0) { $0 + $1.sizeBytes }, expiresInSeconds: 900,
                          bytesToFree: toFree, bytesToFreeIsUpperBound: upperBound, bytesToTrash: toTrash,
                          bytesRequested: requested, bytesNeedingAdmin: admin, bytesPruneUpTo: pruneUpTo)
    }

    /// What core says a run left in the Trash, and what each Put Back asked for. A press gives every item its scripted outcome, `putBack`
    /// when there is none, and the run then says so.
    private(set) var putBackRun: FfiPutBackRun?
    private(set) var putBackAsks: [[String]] = []
    private var putBackOutcomes: [String: FfiPutBackOutcome] = [:]
    private var putBackError: FfiError?
    func leaveInTrash(_ run: FfiPutBackRun?, outcomes: [String: FfiPutBackOutcome] = [:], error: FfiError? = nil) {
        putBackRun = run
        putBackOutcomes = outcomes
        putBackError = error
    }
    /// Earlier runs core kept, newest first, and whether the app asked to keep them.
    private(set) var pastRuns: [FfiPutBackRun] = []
    private(set) var keepsPutBack = false
    func keepPast(_ runs: [FfiPutBackRun]) { pastRuns = runs }
    func cleanKeepPutBack(_ on: Bool) async { keepsPutBack = on }
    /// The next list of past runs is read now and answered only once released.
    private var holdsPast = false
    private var heldPast: CheckedContinuation<Void, Never>?
    var pastHeld: Bool { heldPast != nil }
    func holdPast() { holdsPast = true }
    func releasePast() { heldPast?.resume(); heldPast = nil }
    func cleanPutBackRuns() async -> [FfiPutBackRun] {
        let read = pastRuns
        if holdsPast {
            holdsPast = false
            await withCheckedContinuation { heldPast = $0 }
        }
        return read
    }
    func cleanPutBackRun(_ runId: String) async -> FfiPutBackRun? {
        let read = putBackRun?.runId == runId ? putBackRun : pastRuns.first { $0.runId == runId }
        if holdsPast {
            holdsPast = false
            await withCheckedContinuation { heldPast = $0 }
        }
        return read
    }
    func cleanPutBack(_ runId: String, items: [String]) async throws -> FfiPutBackReport {
        putBackAsks.append(items)
        if let putBackError { throw putBackError }
        guard var run = await cleanPutBackRun(runId) else { throw FfiError.InvalidInput(detail: "no such cleanup to put back from") }
        let results = items.map { FfiPutBackResult(itemId: $0, outcome: putBackOutcomes[$0] ?? .putBack) }
        let back = Set(results.filter { $0.outcome == .putBack }.map(\.itemId))
        run.items = run.items.map { item in
            var item = item
            if back.contains(item.itemId) { item.state = .putBack }
            return item
        }
        if putBackRun?.runId == runId { putBackRun = run }
        pastRuns = pastRuns.map { $0.runId == runId ? run : $0 }
        return FfiPutBackReport(results: results, run: run)
    }

    /// What was gone by itself when the streamed run reached it.
    private var vanishedItems: Set<String> = []
    /// What core would let a scheduled Clean take; nil, as before a check sets it, is nothing.
    private var unattendedIDs: [String]?
    private(set) var unattendedSkips: [[String]] = []
    func allowUnattended(_ ids: [String]) { unattendedIDs = ids }
    private(set) var unattendedModes: [FfiDeleteMode] = []
    func cleanPreviewUnattended(mode: FfiDeleteMode, skipping: [String]) async throws -> FfiPreview? {
        unattendedModes.append(mode)
        unattendedSkips.append(skipping)
        guard let unattendedIDs else { return nil }
        return try await cleanPreview(unattendedIDs, mode: mode)
    }

    /// What core would let skip the Trash, and the IDs each ticked run asked to delete for good.
    private var skipsTrash: Set<String> = []
    func letSkipTrash(_ ids: Set<String>) { skipsTrash = ids }
    private(set) var deletedForGood: [[String]] = []

    func cleanRemove(_ previewId: String, forGood: [String], token: CancellationToken,
                     progress: any ProgressListener) async throws -> FfiRemovalReport {
        deletedForGood.append(forGood)
        previewItems[previewId] = previewItems[previewId]?.map { item in
            var item = item
            if forGood.contains(item.candidateId) { item.permanent = true }
            return item
        }
        return try await cleanRemove(previewId, token: token, progress: progress)
    }

    func cleanRemove(_ previewId: String, token: CancellationToken,
                     progress: any ProgressListener) async throws -> FfiRemovalReport {
        callLog.append("execute")
        // A preview that touches a category rescanned since it was built is refused; one of untouched categories stays valid (CO5).
        if let stamps = previewStamps[previewId], stamps.contains(where: { replacedAt[$0.key] != $0.value }) {
            throw FfiError.PreviewInvalid(detail: "preview \(previewId) touches a category scanned again; scan again")
        }
        executed.append(previewId)
        markersDuringExecute = marker?.pending.map(\.summary) ?? []
        if holdingRemoval { await withCheckedContinuation { heldRemoval = $0 } }
        if panics { throw CocoaError(.featureUnsupported) }
        if let executeError { throw executeError }
        if streaming, let items = previewItems[previewId] { return await stream(items, token: token, progress: progress) }
        return removalReport ?? Self.everyOutcome(stopped: nil)
    }

    /// Every way an item can end, each 1 MB: a prune freed 400 kB of its cache, Rust's freed total counts it.
    nonisolated static func everyOutcome(stopped: FfiStopReason?) -> FfiRemovalReport {
        let outcomes: [FfiRemovalOutcome] = [
            .deleted, .trashEmptied, .pruned(bytesFreed: 400_000),
            .movedToTrash,
            .removalRequested,
            .failed(reason: .trashFailed, detail: "Finder error -8013", sourceStillPresent: true),
            .failed(reason: .automationDenied, detail: "not authorized", sourceStillPresent: false),
            .failed(reason: .deleteFailed, detail: "Directory not empty", sourceStillPresent: true),
            .failed(reason: .toolFailed, detail: "uv exited with status 2", sourceStillPresent: true),
            .skipped(reason: .changed, detail: nil),
            .skipped(reason: .appRunning, detail: "Xcode"),
            .notAttempted]
        let results = outcomes.enumerated().map { index, outcome in
            FfiRemovalResult(candidateId: "c\(index)", categoryId: "xcode-derived-data",
                             path: "/Users/alice/Library/Developer/Xcode/DerivedData/Project-\(index)", sizeBytes: 1_000_000, outcome: outcome)
        }
        return FfiRemovalReport(results: results, bytesSelected: 12_000_000, bytesFreed: 2_400_000, bytesFreedIsUpperBound: false,
                                bytesMovedToTrash: 1_000_000, deletedCount: 3, movedCount: 1, failedCount: 4, skippedCount: 2,
                                notAttemptedCount: 1, stopped: stopped, bytesRequested: 1_000_000, authenticationCancelled: false)
    }
}
