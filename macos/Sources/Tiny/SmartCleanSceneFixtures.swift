#if TINY_SNAPSHOTS
import AppKit
import os
import SwiftUI
import TinyEngine

/// Smart Clean scenes' sizes and fixtures (`LookSmartCleanSnapshot`, `FolderScopeSnapshot`, the window scenes).
enum SmartCleanRefreshScene {
    /// The mock's sidebar: a scene draws the page that sits beside it.
    static let sidebar: CGFloat = 200
    /// The sidebar dragged to its widest: the narrowest page a 1024 pt window leaves.
    static let widestSidebar: CGFloat = 320
    static let reference = NSSize(width: 1180, height: 760)
    static let small = NSSize(width: 1024, height: 640)
    static let large = NSSize(width: 1440, height: 850)
    /// The mock's still frame: 27 of 43 places checked, 29 s in.
    static let checked = 27
    static let elapsed: TimeInterval = 29
    /// The group whose Review panel the review scene opens: App Caches, as the mock.
    static let reviewedCard = "user-caches"
    /// The item of the reviewed group a process holds in the in-use scene, and that process: a background helper, not an app to quit.
    static let heldItem = "uc-1"
    static let heldBy = "figma_agent"
    /// Ticked too in the size scenes: a prune, so its `up to` lengthens the band and its Clean.
    static let longestCard = "docker"
    /// A held run names this many items, then waits for Stop (`CleanCardsLiveEngine`).
    static let namedItems = 6
    /// Free space before and after the run: up 100 MB for gigabytes freed, so macOS still holds part of it.
    static let freeSpaceHeld: [Int64] = [100_000_000_000, 100_100_000_000]

    /// `found` as a scan reports it while `heldBy` holds `heldItem`: the item is listed, unticked, and its row names the process.
    static func withHeldItem(_ found: [FfiCleanCategory]) -> [FfiCleanCategory] {
        found.map { category in
            var category = category
            category.candidates = category.candidates.map { candidate in
                var candidate = candidate
                if candidate.id == heldItem { candidate.inUseBy = heldBy }
                return candidate
            }
            return category
        }
    }

    /// The place whose plain name is the longest: the scan sits on it for the worst-case `Currently checking`.
    static var longestPlace: Int {
        let ids = SmartCleanPlaces.scanIDs
        return ids.indices.max { CleanCatalog.displayName(of: ids[$0], engineLabel: ids[$0]).count < CleanCatalog.displayName(of: ids[$1], engineLabel: ids[$1]).count } ?? checked
    }

    /// A scan `checked` places into `SmartCleanPlaces.scanIDs`, the next one under way, `Found` what the busy Mac holds in the places
    /// checked; core's updates as it sends them (each names the place it starts and the one it finished).
    @MainActor static func tracker(checked: Int = checked) -> SmartCleanScanTracker {
        let ids = SmartCleanPlaces.scanIDs
        let sizes = Dictionary(SmartCleanFixture.busy.map { ($0.id, $0.candidates.reduce(UInt64(0)) { $0 + $1.sizeBytes }) },
                               uniquingKeysWith: { first, _ in first })
        var tracker = SmartCleanScanTracker()
        var found: UInt64 = 0
        for index in 0...min(checked, ids.count - 1) {
            let finished = index > 0 ? ids[index - 1] : nil
            found += finished.flatMap { sizes[$0] } ?? 0
            tracker.observe(FfiProgress(operation: "scan", completed: UInt64(index), total: UInt64(ids.count),
                                        message: CleanCatalog.displayName(of: ids[index], engineLabel: ids[index]), foundBytes: found,
                                        category: finished, currentCategory: ids[index]))
        }
        return tracker
    }

    /// The band's Clean, its confirmation answered Yes at once (the dialog needs a window), as `CleanFlowScreen` runs it. A held run is
    /// caught once its level has reached what the engine reported; a finishing one once its report is in.
    @MainActor static func clean(_ clean: CleanState, finishing: Bool) async throws {
        var operations = CleanCardsOperations(clean: clean, navigation: CleanCardsNavigation(), screen: .cachesLogs,
                                              hooks: CleanRowsHooks())
        operations.screenScoped = false
        operations.showConfirmation = { _, _, _, decide in decide(true) }
        let selection = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection
        operations.requestClean(SmartCleanRefreshConfirmation.scope(removal: selection, clean: clean), rowID: nil, busy: false)
        if finishing {
            for _ in 0..<300 where clean.report == nil || clean.phase == .executing { try await Task.sleep(for: .milliseconds(20)) }
        } else {
            for _ in 0..<300 where clean.phase != .executing || (clean.runMeter?.processedBytes ?? 0) == 0 {
                try await Task.sleep(for: .milliseconds(20))
            }
            // Past the pace (1.2 s), as the round button's scene waits.
            try await Task.sleep(for: .milliseconds(1500))
        }
    }
}

/// `CleanCardsLiveEngine`'s Mac, with a run that finishes: every item deleted for its size (or moved to the Trash where the preview says
/// so), except what Slack holds open, so Done shows `<size> in use by Slack` (HC4). `stopped`: the person's Stop after half the items, the
/// rest not attempted (SC-F61). `noAccess`: User logs could not be read without Full Disk Access, a cause Done names on its own line (HC4).
/// It never touches a file.
struct SmartCleanRefreshFinishingEngine: CleanEngine {
    /// `causes`: one line per cause, each from its own category: an administrator, Full Disk Access, macOS's protection and a change since
    /// the scan, besides the one app that holds its files. `nothingFreed`: every item already gone when the run reached it, so no byte is freed.
    enum Ending { case complete, stopped, noAccess, causes, nothingFreed }

    let inner: CleanCardsLiveEngine
    var ending = Ending.complete
    private let lastPreview = OSAllocatedUnfairLock<FfiPreview?>(initialState: nil)
    private static let heldCategory = "chat-caches"
    private static let heldBy = "Slack"
    private static let deniedCategory = "user-logs"
    private static let causes: [String: FfiFailureCause] = [
        "user-logs": .needsAdministrator, "browser-caches": .noPermission, "android-sdk": .protectedByMacos, "vscode": .changedSinceScan,
    ]

    init(inner: CleanCardsLiveEngine, ending: Ending = .complete) {
        self.inner = inner
        self.ending = ending
    }

    func cleanDiscover(_ options: FfiCleanOptions, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiscovery {
        try await inner.cleanDiscover(options, token: token, progress: progress)
    }

    func cleanPreview(_ candidateIds: [String], mode: FfiDeleteMode) async throws -> FfiPreview {
        let preview = try await inner.cleanPreview(candidateIds, mode: mode)
        lastPreview.withLock { $0 = preview }
        return preview
    }

    func cleanProtection() async throws -> FfiProtection { try await inner.cleanProtection() }

    func cleanKeep(_ candidateId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        try await inner.cleanKeep(candidateId, expectedRevision: expectedRevision)
    }

    func cleanUnkeep(_ ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        try await inner.cleanUnkeep(ruleId, expectedRevision: expectedRevision)
    }

    func cleanRemove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiRemovalReport {
        guard let preview = lastPreview.withLock({ $0 }) else { throw FfiError.Unsupported(detail: "no preview to run") }
        let reached = ending == .stopped ? preview.items.count / 2 : preview.items.count
        let results = preview.items.enumerated().map { index, item in
            let result = { (outcome: FfiRemovalOutcome, extent: FfiRemovalExtent?, freed: UInt64, left: UInt64, cause: FfiFailureCause?) in
                FfiRemovalResult(candidateId: item.candidateId, categoryId: item.categoryId, path: item.path, sizeBytes: item.sizeBytes,
                                 outcome: outcome, extent: extent, bytesFreed: freed, bytesLeft: left, cause: cause)
            }
            if index >= reached { return result(.notAttempted, nil, 0, 0, nil) }
            if item.categoryId == Self.heldCategory { return result(.skipped(reason: .appRunning, detail: Self.heldBy), .notRemoved, 0, 0, .inUse) }
            if ending == .noAccess, item.categoryId == Self.deniedCategory {
                return result(.failed(reason: .deleteFailed, detail: "Operation not permitted", sourceStillPresent: true), .notRemoved, 0, item.sizeBytes,
                              .noPermission)
            }
            if ending == .causes, let cause = Self.causes[item.categoryId] {
                return result(.failed(reason: .deleteFailed, detail: "Operation not permitted", sourceStillPresent: true), .notRemoved, 0, item.sizeBytes,
                              cause)
            }
            if ending == .nothingFreed { return result(.skipped(reason: .missing, detail: ""), nil, 0, 0, nil) }
            return item.permanent ? result(.deleted, .removed, item.sizeBytes, 0, nil) : result(.movedToTrash, .movedToTrash, 0, 0, nil)
        }
        func count(_ keep: (FfiRemovalOutcome) -> Bool) -> UInt64 { UInt64(results.filter { keep($0.outcome) }.count) }
        let moved = results.filter { $0.outcome == .movedToTrash }
        return FfiRemovalReport(results: results, bytesSelected: preview.bytesSelected, bytesFreed: results.reduce(UInt64(0)) { $0 + $1.bytesFreed },
                                bytesFreedIsUpperBound: false, bytesMovedToTrash: moved.reduce(UInt64(0)) { $0 + $1.sizeBytes },
                                deletedCount: count { $0 == .deleted }, movedCount: UInt64(moved.count),
                                failedCount: count { if case .failed = $0 { true } else { false } },
                                skippedCount: count { if case .skipped = $0 { true } else { false } },
                                notAttemptedCount: count { $0 == .notAttempted }, stopped: ending == .stopped ? .cancelled : nil, bytesRequested: 0,
                                authenticationCancelled: false)
    }
}
#endif
