import Foundation
import TinyEngine

// The FFI consent rule, in one place: core leaves out a path above any item the request does not name, and a path at a Review or
// private-looking item it does not name, so no selection, figure or run may count it. Callers differ only in what "the request" is
// (their `requested` set).
//
// Public API
//   CleanState.isGuarded(_:)                  Review risk or private-looking: protected at their own path too
//   CleanConsentIndex(_:)                     every item's ancestors (and a guarded one's own path), built once per snapshot
//   .blocks(_:unless:)                        whether a path would carry an item that `requested` does not name
//   .without(_:requested:)                    `items` minus the paths that block

extension CleanState {
    /// Review risk, or looks private (recovery codes, keys, ...): naming another item at the same path does not take it.
    static func isGuarded(_ candidate: FfiCleanCandidate) -> Bool { candidate.risk != .safe || isSensitive(candidate) }
}

/// Prefix of a path's components → the items a removal of it would carry. Index it once; ask per request. Paths compare per component, as
/// `CleanState.contains` does, so "/a/b/" and "/a//b" are one path.
@MainActor struct CleanConsentIndex {
    private let owners: [ArraySlice<String>: [String]]

    init(_ candidates: some Sequence<FfiCleanCandidate>) {
        var owners: [ArraySlice<String>: [String]] = [:]
        for candidate in candidates {
            let parts = CleanReviewPresentation.components(candidate.path)
            // A Safe item counts for the folders above it only: another category may list the very path the request names.
            let depths = CleanState.isGuarded(candidate) ? parts.count + 1 : parts.count
            for depth in 0..<depths { owners[parts.prefix(depth), default: []].append(candidate.id) }
        }
        self.owners = owners
    }

    /// True when `path` is above an item, or at a guarded one, that is not in `requested`.
    func blocks(_ path: String, unless requested: Set<String>) -> Bool {
        guard !owners.isEmpty, let ids = owners[CleanReviewPresentation.components(path)[...]] else { return false }
        return ids.contains { !requested.contains($0) }
    }

    func without(_ items: [FfiCleanCandidate], requested: Set<String>) -> [FfiCleanCandidate] {
        owners.isEmpty ? items : items.filter { !blocks($0.path, unless: requested) }
    }
}
