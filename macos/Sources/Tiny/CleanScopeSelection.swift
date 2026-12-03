import Foundation
import TinyEngine

/// Selection, totals and results restricted to a set of categories: a screen, a group or one category
/// (CS2, CS3, CS5). A tick outside the scope stays as the user left
/// it and is never previewed, counted or run.
/// What `figures(in:)` last worked out, and the state they were worked out from. A screen draws a card per
/// category group on every render, and each figure drops overlaps over every candidate (about 11 ms at 5,000), so the answer is kept
/// until the discovery, the ticks, the saved rules, the delete mode, the preview or the scope's blocking changes. A run, a scan and a
/// tick all move one of the two versions, so they are in the key.
struct CleanScopeCache {
    struct Key: Equatable {
        var discovery: Int
        var selection: Int
        var held: Set<String>
        var mode: FfiDeleteMode
        /// Excluded items come with a preview, which arrives without moving the selection.
        var preview: String?
        /// A scope or an ID-list discovery blocks the catalogue's report-only categories.
        var blocksReportOnly: Bool
    }

    var key: Key?
    var figures: [Set<String>: CleanScopeFigures] = [:]
    /// How many figure sets were worked out rather than read back; the checks use it to see a hit and a rebuild.
    var computed = 0

    /// A screen asks for a handful of sets; far more than that means the key is wrong, so start again.
    static let limit = 64
}

extension CleanState {
    /// Gives the clean button back to everything when `screen` goes away, but only if the scope is still one of its own: a screen that
    /// appeared first has already set its own, and clearing that one would leave its Clean disabled.
    func releaseScope(of screen: CleanCatalog.Screen) {
        let own = Set((CleanCatalog.cards[screen] ?? []).flatMap(\.categoryIDs))
        if let scope = cleanScope, !scope.isEmpty, scope.isSubset(of: own) { setScope(nil) }
    }

    /// The ticks a preview, a total and a clean may use: all of them with no scope, otherwise the scope's fresh, tickable
    /// ones. Report-only categories, items a run removed and items already gone never count.
    var previewSelection: Set<String> {
        guard let scope = cleanScope else { return selection }
        return selection.intersection(Set(tickable(in: scope).flatMap(\.candidates).map(\.id)))
    }

    /// Every tick that belongs to `scope`, whether or not it can still be used: what a run of that scope clears.
    func ticks(in scope: Set<String>?) -> Set<String> {
        guard let scope else { return selection }
        return selection.intersection(Set(categories.filter { scope.contains($0.id) }.flatMap(\.candidates).map(\.id)))
    }

    /// On a card screen the catalogue's report-only categories (SC3) can never be ticked, whatever action the engine gave them:
    /// once a scope is set, or once the discovery came from an ID list. After the all-categories scan with no scope (the old
    /// Clean screen) the engine's word alone decides, as before.
    func blockedByScope(_ category: FfiCleanCategory) -> Bool {
        (cleanScope != nil || scopeLedger.fromIDList) && CleanCatalog.reportOnly.contains(category.id)
    }

    /// The scope's categories that hold items a click could tick, without the items a run removed or that are gone.
    func tickable(in ids: Set<String>) -> [FfiCleanCategory] {
        let gone = goneIDs
        return categories.compactMap { category -> FfiCleanCategory? in
            guard ids.contains(category.id), Self.isSelectable(category), !blockedByScope(category) else { return nil }
            let left = Self.withoutGone(category, gone: gone)
            return left.candidates.isEmpty ? nil : left
        }
    }

    // MARK: Totals

    /// Ticked and available figures for `ids`, each path counted once across the categories (CS3).
    func figures(in ids: Set<String>) -> CleanScopeFigures {
        let key = CleanScopeCache.Key(discovery: discoveryVersion, selection: selectionVersion, held: protection.heldIDs, mode: deleteMode,
                                      preview: preview?.previewId, blocksReportOnly: cleanScope != nil || scopeLedger.fromIDList)
        if scopeCache.key != key {
            scopeCache.key = key
            scopeCache.figures = [:]
        }
        if let kept = scopeCache.figures[ids] { return kept }
        let figures = computedFigures(in: ids)
        scopeCache.computed += 1
        if scopeCache.figures.count >= CleanScopeCache.limit { scopeCache.figures = [:] }
        scopeCache.figures[ids] = figures
        return figures
    }

    private func computedFigures(in ids: Set<String>) -> CleanScopeFigures {
        let pool = tickable(in: ids)
        let held = protection.heldIDs
        let blocked = Set(preview?.excluded.filter { $0.blocksReview || $0.isProtected }.map(\.candidateId) ?? []).union(held)
        let pruned = Set(pool.filter { Self.prunes($0, mode: deleteMode) }.flatMap(\.candidates).map(\.id))
        let available = pool.flatMap(\.candidates).filter { !held.contains($0.id) }
        let ticked = pool.flatMap(\.candidates).filter { selection.contains($0.id) && !blocked.contains($0.id) }
        // An app's folders were left out, so no figure for this set is complete.
        let leftOut = categories.contains { category in
            guard ids.contains(category.id), case .appRunning = category.status else { return false }
            return true
        }
        let unreadable = Set(pool.filter { !$0.unreadable.isEmpty }.map(\.id))
        let tickedFloor = pool.contains { unreadable.contains($0.id) && $0.candidates.contains { selection.contains($0.id) } }
        return CleanScopeFigures(selected: Self.totals(ticked, floor: leftOut || tickedFloor, pruned: pruned),
                                 available: Self.totals(available, floor: leftOut || !unreadable.isEmpty, pruned: pruned))
    }

    /// The clean button's figures: the scope set with `setScope`, else everything the discovery holds.
    var scopeFigures: CleanScopeFigures {
        figures(in: cleanScope ?? Set(categories.map(\.id)))
    }

    private static func totals(_ candidates: [FfiCleanCandidate], floor: Bool, pruned: Set<String>) -> CleanScopeTotals {
        let unique = withoutOverlaps(candidates)
        let limits = CleanSizeUncertainty(unique)
        return CleanScopeTotals(count: unique.count, bytes: bytes(unique.filter { !pruned.contains($0.id) }),
                                pruneBytes: bytes(unique.filter { pruned.contains($0.id) }), lostOverlap: unique.count < candidates.count,
                                isFloor: floor || limits.unreadable, uncertainty: limits)
    }

    // MARK: After a run

    /// Items gone without being a report result of their own: nothing of the discovery's other items was on disk any more at
    /// their path, or at a folder above it, that a run removed (CS5). Worked out when the run ended, over the items the discovery held
    /// then (`CleanRunOutcomes.alreadyGoneIDs`), so files a later scan finds at the same path are new items and show as results.
    /// A pruned cache keeps its folder, so a prune removes nothing at its path.
    var alreadyRemovedIDs: Set<String> { runOutcomes?.alreadyGoneIDs ?? [] }

    /// `done` removed their paths. Any other item with no result of its own, at one of those paths or below, is gone too.
    static func alreadyRemoved(in candidates: [FfiCleanCandidate], done: Set<String>, fates: [String: CleanFate]) -> Set<String> {
        let gone = Set(candidates.filter { done.contains($0.id) }.map { CleanReviewPresentation.components($0.path) })
        guard !gone.isEmpty else { return [] }
        return Set(candidates.filter { candidate in
            guard fates[candidate.id] == nil else { return false }
            let parts = CleanReviewPresentation.components(candidate.path)
            return (1...max(parts.count, 1)).contains { gone.contains(Array(parts.prefix($0))) }
        }.map(\.id))
    }

    /// One outcome per item a run touched, or found already gone. Build once per render, not per row.
    func itemOutcomes() -> [String: CleanItemOutcome] {
        var map: [String: CleanItemOutcome] = [:]
        for (id, fate) in runOutcomes?.fates ?? [:] {
            switch fate {
            case .deleted: map[id] = .deleted
            case .moved: map[id] = .moved
            case .requested: map[id] = .requested
            case .notCleaned(let reason): map[id] = .notCleaned(reason: reason)
            }
        }
        for id in alreadyRemovedIDs { map[id] = .alreadyRemoved }
        return map
    }
}
