#if TINY_SNAPSHOTS
import Foundation
import os
import TinyEngine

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
