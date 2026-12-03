import Foundation
import TinyEngine

// The FFI consent rule, in one place: core leaves out a path at or above a Review or private-looking item that the request does not
// name, so no selection, figure or run may count it. Callers differ only in what "the request" is (their `requested` set).
//
// Public API
//   CleanState.isGuarded(_:)                  Review risk or private-looking: the items the rule protects
//   CleanConsentIndex(_:)                     every guarded item's ancestors (and its own path), built once per snapshot
//   .blocks(_:unless:)                        whether a path is at or above a guarded item that `requested` does not name
//   .without(_:requested:)                    `items` minus the paths that block

extension CleanState {
    /// The items the consent rule protects: Review risk, or looks private (recovery codes, keys, ...).
    static func isGuarded(_ candidate: FfiCleanCandidate) -> Bool { candidate.risk != .safe || isSensitive(candidate) }
}

/// Prefix of a path's components → the guarded items at or below it. Index it once; ask per request. Paths compare per component, as
/// `CleanState.contains` does, so "/a/b/" and "/a//b" are one path.
@MainActor struct CleanConsentIndex {
    private let owners: [ArraySlice<String>: [String]]

    init(_ candidates: some Sequence<FfiCleanCandidate>) {
        var owners: [ArraySlice<String>: [String]] = [:]
        for candidate in candidates where CleanState.isGuarded(candidate) {
            let parts = CleanReviewPresentation.components(candidate.path)
            for depth in 0...parts.count { owners[parts.prefix(depth), default: []].append(candidate.id) }
        }
        self.owners = owners
    }

    /// True when `path` is the path of a guarded item or above it, and some such item is not in `requested`.
    func blocks(_ path: String, unless requested: Set<String>) -> Bool {
        guard !owners.isEmpty, let ids = owners[CleanReviewPresentation.components(path)[...]] else { return false }
        return ids.contains { !requested.contains($0) }
    }

    func without(_ items: [FfiCleanCandidate], requested: Set<String>) -> [FfiCleanCandidate] {
        owners.isEmpty ? items : items.filter { !blocks($0.path, unless: requested) }
    }
}
