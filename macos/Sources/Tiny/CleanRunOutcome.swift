import Foundation
import TinyEngine

/// What the last run did to one category, kept until the next scan (spec clean-list-legibility, CL12–CL14).
struct CleanRowOutcome: Equatable {
    /// Items of the category in the scan.
    var total: Int
    /// Items the run deleted for good, and items it moved to the Trash.
    var deleted: Int
    var moved: Int
    /// Items the run failed, skipped or did not attempt; `reason` is the first one's, as core gave it.
    var notCleaned: Int
    var reason: String?
    /// Measured freed bytes of the category's items (FG2: deleted, pruned, emptied or partly removed); the discovery-time size of
    /// what was moved, and of what is still there.
    var deletedBytes: UInt64
    var movedBytes: UInt64
    var remainingBytes: UInt64
    /// Runtime removals handed to their tool: done, but macOS frees their space later, so never called deleted.
    var requested = 0
    var requestedBytes: UInt64 = 0

    /// Items the runs dealt with: deleted, moved or requested.
    var done: Int { deleted + moved + requested }
    /// Every item of the category is dealt with: the row can no longer be ticked.
    var isComplete: Bool { done == total && total > 0 }
}

/// The hero's one result line after a run (CL11): Rust's totals, the same figures Details shows.
struct CleanRunSummary: Equatable {
    var deletedBytes: UInt64
    var movedBytes: UInt64
    var notCleaned: Int
    /// Runtime removals macOS was asked for; they free their space later, so they are never called deleted.
    var requestedBytes: UInt64 = 0
    /// The volume could not tell which blocks were shared: the run freed at most `deletedBytes`.
    var deletedIsUpperBound = false
}

/// Where one candidate ended up in the runs since the last scan.
enum CleanFate: Equatable {
    /// Deleted for good, pruned or emptied.
    case deleted
    case moved
    /// Accepted by its tool (a runtime's removal request); macOS frees the space later.
    case requested
    /// Failed, skipped or not attempted; `reason` is core's wording of the first, from `CleanCopy.outcome`.
    case notCleaned(reason: String)

    var isDone: Bool { self == .deleted || self == .moved || self == .requested }
}

/// Everything the Clean list shows about the runs since the last scan, built once per run so a render reads a dictionary.
/// The discovery survives a run and core does not drop what it removed: a later preview that includes a removed candidate
/// still succeeds and reports it Skipped, so `doneIDs` is how the app keeps them out of every selection and total.
struct CleanRunOutcomes: Equatable {
    /// Per candidate, across every run since the scan; a later run replaces a not-cleaned fate, never a done one.
    private(set) var fates: [String: CleanFate]
    /// What a tool's prune measured freeing, per candidate. A prune keeps what is still referenced, so this is not the scan's size.
    private(set) var prunedBytes: [String: UInt64]
    /// What core measured each run freeing, per candidate it reported (FG2): a deletion, a prune, the emptied Trash, a partial removal.
    private(set) var freedBytes: [String: UInt64]
    /// Candidates gone from disk: no toggle, selection, preview or total may take them again.
    private(set) var doneIDs: Set<String>
    /// Per category the runs touched.
    private(set) var rows: [String: CleanRowOutcome]
    /// The latest run alone, as its report (the Details view) tells it.
    private(set) var summary: CleanRunSummary
    /// Candidates the latest run alone took (done by it, not by an earlier run): the freed screen counts these, never the whole record (SM5).
    private(set) var latestIDs: Set<String>
    /// Items found already gone when a run removed their path or a folder above it (CS5), worked out at run time over the items the
    /// discovery held then. A later scan of one of their categories drops them, and its new items, recreated files at the same path,
    /// are never in it.
    private(set) var alreadyGoneIDs: Set<String>

    /// Folds `report` into the earlier runs. A done preview item takes the candidates it covers along: they sat inside its
    /// path, so they are gone too. Sizes are the scan's, each path once, so a category adds up to its row.
    @MainActor init(previous: CleanRunOutcomes?, report: FfiRemovalReport, preview: FfiPreview, categories: [FfiCleanCategory],
                    adminItems: Set<String>) {
        let covers = Dictionary(preview.items.map { ($0.candidateId, $0.covers.map(\.candidateId)) }, uniquingKeysWith: { first, _ in first })
        let trashRows = CleanCopy.trashRows(categories)
        var fates = previous?.fates ?? [:]
        var prunedBytes = previous?.prunedBytes ?? [:]
        var freedBytes = previous?.freedBytes ?? [:]
        var latest = Set<String>()
        func record(_ id: String, _ fate: CleanFate) {
            guard fates[id]?.isDone != true else { return }
            fates[id] = fate
            if fate.isDone { latest.insert(id) }
        }
        var notCleaned = 0
        for result in report.results {
            let fate: CleanFate
            switch CleanOutcome(result.outcome) {
            case .freed: fate = .deleted
            case .moved: fate = .moved
            case .requested: fate = .requested
            case .failed, .skipped, .notAttempted:
                // RM1, RM2: a partly removed item and its cause in plain words; core's error text never reaches the row.
                fate = .notCleaned(reason: CleanCopy.causeLine(result, trashRows: trashRows)
                    ?? CleanCopy.outcome(result.outcome, needsAdmin: adminItems.contains(result.candidateId),
                                         emptiesTrash: trashRows.contains(result.candidateId)))
                notCleaned += 1
            }
            if case .pruned(let freed) = result.outcome, fates[result.candidateId]?.isDone != true {
                prunedBytes[result.candidateId] = freed
            }
            if result.bytesFreed > 0, fates[result.candidateId]?.isDone != true {
                freedBytes[result.candidateId, default: 0] = freedBytes[result.candidateId, default: 0].saturatingAdd(result.bytesFreed)
            }
            record(result.candidateId, fate)
            guard fate.isDone else { continue }
            for id in covers[result.candidateId] ?? [] { record(id, fate) }
        }
        self.fates = fates
        self.prunedBytes = prunedBytes
        self.freedBytes = freedBytes
        latestIDs = latest
        alreadyGoneIDs = (previous?.alreadyGoneIDs ?? []).union(
            CleanState.alreadyRemoved(in: categories.flatMap(\.candidates), done: latest.subtracting(prunedBytes.keys), fates: fates))
        doneIDs = Set(fates.filter { $0.value.isDone }.keys)
        summary = CleanRunSummary(deletedBytes: report.bytesFreed, movedBytes: report.bytesMovedToTrash, notCleaned: notCleaned,
                                  requestedBytes: report.bytesRequested, deletedIsUpperBound: report.bytesFreedIsUpperBound)
        rows = Self.rows(fates, freedBytes, categories)
    }

    /// The record without the categories a newer scan replaced (SN2): their candidates have new IDs, so the old fates and rows
    /// describe items that are no longer there. Nil when nothing is left.
    func removing(categories ids: Set<String>, candidates dropped: Set<String>) -> CleanRunOutcomes? {
        var kept = self
        kept.fates = fates.filter { !dropped.contains($0.key) }
        kept.prunedBytes = prunedBytes.filter { !dropped.contains($0.key) }
        kept.freedBytes = freedBytes.filter { !dropped.contains($0.key) }
        kept.doneIDs = doneIDs.subtracting(dropped)
        kept.latestIDs = latestIDs.subtracting(dropped)
        kept.alreadyGoneIDs = alreadyGoneIDs.subtracting(dropped)
        kept.rows = rows.filter { !ids.contains($0.key) }
        return kept.fates.isEmpty ? nil : kept
    }

    @MainActor private static func rows(_ fates: [String: CleanFate], _ freedBytes: [String: UInt64], _ categories: [FfiCleanCategory]) -> [String: CleanRowOutcome] {
        var rows: [String: CleanRowOutcome] = [:]
        for category in categories {
            var deleted: [FfiCleanCandidate] = [], moved: [FfiCleanCandidate] = [], requested: [FfiCleanCandidate] = []
            var left: [FfiCleanCandidate] = []
            var notCleaned = 0
            var reason: String?
            for candidate in category.candidates {
                switch fates[candidate.id] {
                case .deleted?: deleted.append(candidate)
                case .moved?: moved.append(candidate)
                case .requested?: requested.append(candidate)
                case .notCleaned(let why)?:
                    notCleaned += 1
                    reason = reason ?? why
                    left.append(candidate)
                case nil: left.append(candidate)
                }
            }
            guard deleted.count + moved.count + requested.count + notCleaned > 0 else { continue }
            @MainActor func size(_ items: [FfiCleanCandidate]) -> UInt64 { CleanState.bytes(CleanState.withoutOverlaps(items)) }
            rows[category.id] = CleanRowOutcome(total: category.candidates.count, deleted: deleted.count, moved: moved.count,
                                                notCleaned: notCleaned, reason: reason,
                                                // A covered item went with its parent and has no measure of its own: its scan size.
                                                deletedBytes: category.candidates.reduce(UInt64(0)) { $0.saturatingAdd(freedBytes[$1.id] ?? 0) }
                                                    .saturatingAdd(size(deleted.filter { freedBytes[$0.id] == nil })),
                                                movedBytes: size(moved), remainingBytes: size(left), requested: requested.count,
                                                requestedBytes: size(requested))
        }
        return rows
    }
}

extension CleanState {
    /// Nil before a run, after a new scan, and for categories the run did not touch.
    func rowOutcome(for categoryID: String) -> CleanRowOutcome? { runOutcomes?.rows[categoryID] }

    /// Nil before a run and after a new scan.
    var runSummary: CleanRunSummary? { runOutcomes?.summary }

    /// Candidates a run removed or handed to their tool since the last scan. They stay in the discovery, so every
    /// selection, toggle, preselection and total leaves them out.
    var cleanedIDs: Set<String> { (runOutcomes?.doneIDs ?? []).union(removedElsewhereIDs) }

    /// The categories without what a run already cleaned, so a review after a run lists only what is still there.
    func withoutCleaned(_ categories: [FfiCleanCategory]) -> [FfiCleanCategory] {
        let done = cleanedIDs
        guard !done.isEmpty else { return categories }
        return categories.map { category in
            var left = category
            left.candidates = category.candidates.filter { !done.contains($0.id) }
            return left
        }
    }
}
