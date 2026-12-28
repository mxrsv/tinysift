import Foundation
import TinyEngine

/// Scoped scans for the card screens: which IDs may be asked for, the queue, and what each category reads as
/// (SN1, SN2, SN6, CS1).
extension CleanState {
    /// Leftovers belong to Applications, not to a card, but it is a Clean category the engine accepts by ID.
    static let appOrphansID = "app-orphans"
    /// The only IDs a scoped scan may name. Core ignores unknown IDs, and names like `docker-volumes` bypass its risk
    /// filter, so this list is what keeps them out.
    static var requestableIDs: Set<String> { Set(CleanCatalog.offeredIDs).union([appOrphansID]) }

    /// What an all-categories scan (`options.categories` empty) covers.
    static var fullScanIDs: Set<String> { requestableIDs }

    /// The scan refreshed every category the card screens offer: the old all-categories scan, or Smart Clean's list of them all.
    static func isFullScan(_ requested: [String]) -> Bool {
        requested.isEmpty || Set(CleanCatalog.smartCleanIDs).isSubset(of: requested)
    }

    /// `ids` without repeats and in the same order, or nil when the list is empty (core reads that as "all") or names an ID
    /// no card screen offers.
    static func validatedScanIDs(_ ids: [String]) -> [String]? {
        guard !ids.isEmpty, ids.allSatisfy(requestableIDs.contains) else { return nil }
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }
    }

    /// SN1: the IDs to send for a scan on `screen`, in the catalogue's order. Nil when nothing is requested or a requested
    /// ID is not on that screen. A scan replaces exactly these categories and leaves every other result alone (SN2).
    static func scanRequest(screen: CleanCatalog.Screen, requested: [String]) -> [String]? {
        let onScreen = (CleanCatalog.cards[screen] ?? []).flatMap(\.categoryIDs)
        guard !requested.isEmpty, requested.allSatisfy(onScreen.contains) else { return nil }
        let wanted = Set(requested)
        return onScreen.filter(wanted.contains)
    }

    /// `ids` plus the categories nested inside them (`CleanCatalog.overlapPartners`) that no scan has covered yet, in the catalogue's
    /// order. Unchanged when nothing is added, and empty stays empty (the all-categories scan).
    static func withOverlapPartners(_ ids: [String], covered: Set<String>, partners: [String: [String]] = CleanCatalog.overlapPartners) -> [String] {
        let wanted = Set(ids)
        let added = Set(ids.flatMap { partners[$0] ?? [] }).subtracting(wanted).subtracting(covered)
        return added.isEmpty ? ids : requestOrder(wanted.union(added))
    }

    /// A scan of `requested` on a card screen. Results of every other category, on this screen or any other, stay current
    /// with their ticks (SN2); pressed while a scan or a clean runs it waits for it (SN6).
    @discardableResult
    func scan(screen: CleanCatalog.Screen, requesting requested: [String], keepingFeedback: Bool = false) -> Task<Void, Never>? {
        guard let ids = Self.scanRequest(screen: screen, requested: requested) else { return nil }
        return scan(categoryIDs: ids, keepingFeedback: keepingFeedback)
    }

    /// Scan all on a card screen.
    @discardableResult
    func scanAll(screen: CleanCatalog.Screen) -> Task<Void, Never>? {
        scan(screen: screen, requesting: (CleanCatalog.cards[screen] ?? []).flatMap(\.categoryIDs))
    }

    /// What waits for the running operation (SN6), for a row to read Waiting (CR4).
    var queuedScanIDs: Set<String> { scopeLedger.queued }

    /// Queued IDs as a request: the catalogue's order, Leftovers last, so the same set always sends the same list.
    static func requestOrder(_ ids: Set<String>) -> [String] {
        let order = CleanCatalog.offeredIDs + [appOrphansID]
        return order.filter(ids.contains)
    }

    // MARK: Readings

    /// What a card shows for one category.
    func reading(of categoryID: String) -> CleanCategoryReading {
        if scopeLedger.scanning.contains(categoryID) { return .scanning }
        guard scopeLedger.covered.contains(categoryID) else { return .notScanned }
        guard let category = categories.first(where: { $0.id == categoryID }) else { return .nothingFound }
        return Self.reading(of: category, gone: goneIDs)
    }

    static func reading(of category: FfiCleanCategory, gone: Set<String>) -> CleanCategoryReading {
        switch category.status {
        case .appRunning(let app): return .skipped(app: app)
        case .unavailable(let reason): return .unavailable(reason: reason)
        case .failed(let detail): return .failed(reason: detail)
        case .found: break
        }
        let summary = summary(of: category, gone: gone)
        if isReportOnly(category) { return summary.bytes > 0 ? .reportOnly(summary) : .nothingFound }
        if category.candidates.isEmpty {
            return category.unreadable.isEmpty && !SmartCleanCards.needsAccess([category]) ? .nothingFound : .noPermission
        }
        return .results(summary)
    }

    /// Report-only by the engine's word or by the catalogue's (SC3): shown with a size, never ticked or cleaned.
    static func isReportOnly(_ category: FfiCleanCategory) -> Bool {
        !isActionable(category) || CleanCatalog.reportOnly.contains(category.id)
    }

    /// The category with its items minus those in `gone`; everything else about it stays.
    static func withoutGone(_ category: FfiCleanCategory, gone: Set<String>) -> FfiCleanCategory {
        var left = category
        left.candidates = category.candidates.filter { !gone.contains($0.id) }
        return left
    }

    /// The category's items without those in `gone`, each path once. A category with no items keeps the size core gave it
    /// (a report-only row has a size and no items).
    static func summary(of category: FfiCleanCategory, gone: Set<String>) -> CleanCategorySummary {
        let remaining = category.candidates.filter { !gone.contains($0.id) }
        guard !category.candidates.isEmpty else {
            return CleanCategorySummary(bytes: category.totalBytes, itemCount: 0, isLowerBound: !category.unreadable.isEmpty)
        }
        let unreadable = CleanSizeUncertainty(remaining).unreadable || !category.unreadable.isEmpty
        return CleanCategorySummary(bytes: bytes(withoutOverlaps(remaining)), itemCount: remaining.count, isLowerBound: unreadable)
    }

    /// Candidates a run removed, or whose path went with another item's: out of every summary, selection and total.
    var goneIDs: Set<String> { cleanedIDs.union(alreadyRemovedIDs) }

    // MARK: Ticks across a rescan

    /// Per category that has items now: its ticked items by path. Item IDs belong to one scan of a category, so a tick survives
    /// a rescan by path, unless the item found there now needs more care (`needsMoreCare`); for a category the scan leaves alone
    /// the items are its own, and the tick simply stays. A category with no items (failed, skipped, absent) carries nothing, so
    /// its next scan starts like a first one. `held` are ticks a scheduled scan held for its first open, kept as if shown.
    func carriedTicks(adding held: Set<String> = []) -> [String: [String: FfiCleanCandidate]] {
        var carried: [String: [String: FfiCleanCandidate]] = [:]
        // A category whose result a change of idle days discarded has no ticks of the user's to keep: it starts again (CA1).
        let stale = staleIdleDayIDs
        for category in categories where !category.candidates.isEmpty && !stale.contains(category.id) {
            carried[category.id] = Dictionary(category.candidates.filter { selection.contains($0.id) || held.contains($0.id) }.map { ($0.path, $0) },
                                              uniquingKeysWith: { first, _ in first })
        }
        return carried
    }

    /// The ticks went from `old` to `new` by the person's hand: remembers what they cleared, by path, until they tick it again.
    func notePersonTicks(from old: Set<String>, to new: Set<String>) {
        let changed = old.symmetricDifference(new)
        guard !changed.isEmpty else { return }
        for candidate in categories.lazy.flatMap(\.candidates) where changed.contains(candidate.id) {
            if new.contains(candidate.id) { personCleared.remove(candidate.path) } else { personCleared.insert(candidate.path) }
        }
    }

    /// What the person had unticked before it left the results (its app held it, a tool was in use, a scan failed): listed again, it stays
    /// unticked, whether its folder was held (`released`) or its category had no item left to carry a tick. A category in `stale` starts as
    /// in a first scan (CA1), and one with items follows its own carried ticks.
    func clearedBeforeHeld(in found: [FfiCleanCategory], released: Set<String>, carried: Set<String>, stale: Set<String>) -> Set<String> {
        guard !personCleared.isEmpty else { return [] }
        let again = found.filter { !carried.contains($0.id) && !stale.contains($0.id) }.flatMap(\.candidates).map(\.path)
        return personCleared.intersection(released.union(again))
    }

    /// A rescan found `new` at the path of the ticked `old` needing more care: riskier (an idle project in use again), newly
    /// private-looking, newly held by a running process, newly marked by core as one to leave to the person (`careMarks`), a cache whose app is
    /// gone since, newly idle by a manifest's age alone, or, while `SmartCleanBuildOutputSwitch` is on, no longer idle (`isIdleUnticked`). A
    /// scan's tick and a person's are one set, so the tick is not carried either way: it was made on an item that is no longer there (Fable
    /// review 2026-11-10, SC1).
    static func needsMoreCare(_ new: FfiCleanCandidate, than old: FfiCleanCandidate) -> Bool {
        let rank = { (risk: FfiRisk) -> Int in
            switch risk {
            case .safe: 0
            case .review: 1
            case .destructive: 2
            }
        }
        let inUseAgain = SmartCleanBuildOutputSwitch.isOn && new.risk != .safe && isIdleUnticked(old) && !isIdleUnticked(new)
        return rank(new.risk) > rank(old.risk) || (isSensitive(new) && !isSensitive(old)) || (isIdleUnproven(new) && !isIdleUnproven(old))
            || (isHeldByProcess(new) && !isHeldByProcess(old)) || careMarks(new).contains { !careMarks(old).contains($0) }
            || (isUnclaimed(new) && !isUnclaimed(old)) || inUseAgain
    }

    /// CS1 and the consent rules together. A category without an earlier result starts with the existing preselection
    /// (consent, kept paths, private-looking items, administrator, ancestors of unticked Review items) narrowed to
    /// `CleanCatalog.startsSelected` (SL6: CS1's kinds plus every project's build output, owner 2026-12-02); a rescanned category keeps the ticks it had, as far as its items still exist,
    /// may be ticked and need no more care than before. Emptying the Trash is never carried over by a scan of the Trash itself: it is irreversible, and its contents may have changed.
    /// `scanned` are the categories this scan replaced: only their Trash and report-only ticks are dropped, since another category's
    /// stay as the user left them (an earlier tick on the Trash survives a scan of Leftovers).
    /// An item a process held at the earlier scan is not ticked by a rescan that finds it free: a rescan adds no tick to a category that
    /// has a result, because the user may have cleared it since. The item counts in its row's Clean again, and a click takes it.
    /// `released` folders were held by an app at the earlier scan, so they start as in a first scan. Build output does too when the scan
    /// asked for the work-stopped rule (`buildOutputStartsAgain`), since time alone makes it Safe. Neither ticks a path in `cleared`, whose
    /// tick the user took.
    static func scopedStart(_ found: FfiDiscovery, mode: FfiDeleteMode, carried: [String: [String: FfiCleanCandidate]], scanned: Set<String>,
                            released: Set<String> = [], buildOutputStartsAgain: Bool = false, cleared: Set<String> = []) -> Set<String>
    {
        let ahead = Set(found.categories.filter { CleanCatalog.startsSelected.contains($0.id) }.flatMap { category -> [String] in
            let startsAgain = carried[category.id] == nil
                || (buildOutputStartsAgain && scanned.contains(category.id) && SmartCleanBuildOutputSwitch.covers(category.id))
            return category.candidates.filter { (startsAgain || released.contains($0.path)) && !cleared.contains($0.path) }.map(\.id)
        })
        var kept = Set<String>()
        for category in found.categories {
            guard let ticked = carried[category.id], isSelectable(category) else { continue }
            if scanned.contains(category.id), category.desktopAction == .emptyTrash || CleanCatalog.reportOnly.contains(category.id) { continue }
            kept.formUnion(category.candidates.filter { new in ticked[new.path].map { !needsMoreCare(new, than: $0) } ?? false }.map(\.id))
        }
        // `preselected` guarded paths against the items it left unticked; narrowing leaves more unticked, so the
        // guard runs again on what is left (a path above an unticked item is never ticked).
        let narrowed = preselected(found, mode: mode).intersection(ahead)
        let ticked = narrowed.union(kept)
        let consent = CleanConsentIndex(found.categories.flatMap(\.candidates))
        let paths = Dictionary(found.categories.flatMap(\.candidates).map { ($0.id, $0.path) }, uniquingKeysWith: { first, _ in first })
        return narrowed.filter { id in !consent.blocks(paths[id] ?? "", unless: ticked) }.union(kept)
    }
}
