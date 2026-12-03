import Foundation
import TinyEngine

/// What the current preview and selection say, read without changing anything.
extension CleanState {
    /// Candidate ID → path of the preview item that moves it along.
    var coveredBy: [String: String] {
        var map: [String: String] = [:]
        for item in preview?.items ?? [] {
            for covered in item.covers { map[covered.candidateId] = item.path }
        }
        return map
    }
    /// The preview empties the Trash row, whose confirmation says what else Finder empties.
    var previewEmptiesTrash: Bool {
        let rows = CleanCopy.trashRows(categories)
        return preview?.items.contains { rows.contains($0.candidateId) } == true
    }
    /// Finder handles only the Empty Trash route: moves go through `NSFileManager` in TinySift's own process (RM3).
    var previewUsesFinder: Bool { previewEmptiesTrash }
    /// The hero's totals come from Rust's preview of the selection (shared blocks counted once). The screen asks for one
    /// whenever none applies; a preview is read-only and does not walk the disk.
    var needsTotals: Bool { preview == nil && canUpdatePreview }
    /// What the selection does: frees, moves to the Trash, requests. Rust's preview once there is one, a plain sum before.
    var selectionSplit: HeroFigures.CleanSplit {
        preview.map { HeroFigures.CleanSplit($0, categories: categories) }
            ?? HeroFigures.CleanSplit(selecting: effectiveSelection, categories: categories, mode: deleteMode)
    }
    /// Its tool prunes it in `mode` (uv, pnpm): the run keeps what projects use, so it stays out of the figures.
    nonisolated static func prunes(_ category: FfiCleanCategory, mode: FfiDeleteMode) -> Bool {
        category.prunes && isPermanent(category, mode: mode)
    }
    /// OC5: the forward action reads "Clean…" when any selected item is removed for good, "Move to Trash…" otherwise.
    var removesForGood: Bool { selectionSplit.removesForGood }
    /// How a reviewed item leaves: as its preview item (or the one that carries it) says, else as its category and the
    /// delete mode say.
    func isPermanent(candidate id: String, in category: FfiCleanCategory) -> Bool {
        let item = preview?.items.first { $0.candidateId == id || $0.covers.contains { $0.candidateId == id } }
        if let item { return item.permanent }
        guard let candidate = category.candidates.first(where: { $0.id == id }) else { return Self.isPermanent(category, mode: deleteMode) }
        return Self.isPermanent(candidate, in: category, mode: deleteMode)
    }
    /// The run's items needing administrator rights go first, behind one macOS dialog without a timeout. Until Rust
    /// reports past them, the run waits for the user, and Stop cannot reach it.
    var waitingForAuthentication: Bool {
        phase == .executing && !adminItems.isEmpty && (progress?.completed ?? 0) < UInt64(adminItems.count)
    }
    var canReview: Bool { phase == .ready && !previewSelection.isEmpty && error?.needsRescan != true }
    /// A category can be inspected with nothing selected, including while saved rules block cleanup.
    func canInspect(category id: String) -> Bool {
        phase == .ready && !protection.isWriting && rowOutcome(for: id)?.isComplete != true
            && categories.contains { $0.id == id && Self.isSelectable($0) }
    }
    /// Rust refuses a preview it cannot check against the saved rules, so Swift does not ask for one.
    var canUpdatePreview: Bool {
        canReview && !previewLoading && previewFailedFor != previewSelection.sorted() && protection.permitsCleanup
    }
}
