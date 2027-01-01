
import SwiftUI
import TinyEngine

/// Done's before/after line (LV-S4, spec section 5): the free space read before the run (`CleanRunReport.freeSpace`) and now (the disk
/// Storage reads when the page appears and when a run ends). The bar is the disk: used now, the part the free space rose by, free before.
/// Nothing when either reading is missing; it never shows a planned figure.
struct LookSmartCleanFreeSpace: Equatable {
    let before: Int64
    let now: Int64
    let capacity: Int64?

    init?(before: Int64?, now: Int64?, capacity: Int64?) {
        guard let before, let now, before >= 0, now >= 0 else { return nil }
        self.before = before
        self.now = now
        self.capacity = capacity.flatMap { $0 >= max(before, now) && $0 > 0 ? $0 : nil }
    }

    static let usedName = "Used now", freedName = "Freed", beforeName = "Free before"

    /// `Free now 251 GB · was 248 GB`.
    var line: String { "Free now \(Self.text(now)) · was \(Self.text(before))" }

    /// `40.0 GB free now, was 39.0 GB`, beside the words it follows (D361).
    var aside: String { "\(Self.text(now)) free now, was \(Self.text(before))" }

    /// What the free space rose by; zero when macOS still holds it.
    var rise: Int64 { max(0, now - before) }

    /// The bar's parts in bar order: used now, the rise, free before; nil without a capacity.
    var parts: [(name: String, bytes: Int64)]? {
        guard let capacity else { return nil }
        return [(Self.usedName, capacity - now), (Self.freedName, rise), (Self.beforeName, min(before, now))]
    }

    private static func text(_ bytes: Int64) -> String { CleanCopy.bytes(UInt64(max(0, bytes))) }
}

/// The groups whose categories the last scan could not read in full: an unreadable path, or an item with unreadable entries, so the
/// group's figure is a floor (`CleanCopy.isLowerBound`). Read from the scan's own result, never from how the first scan's Full Disk
/// Access question was answered: access lost long after that answer leaves folders out just the same (release 0.17 T3).
enum SmartCleanUnread {
    /// Named as the sheets name them, each group once: first the groups left out entirely, which have no row to show it, in the
    /// catalogue's order; then the listed rows in theirs.
    static func names(categories: [FfiCleanCategory], rowOrder: [String], cards: [CleanCatalog.SmartEntry]) -> [String] {
        groups(categories: categories, rowOrder: rowOrder, cards: cards).map(\.name)
    }

    /// The same groups with their IDs, for a line per group (widget-board D255).
    static func groups(categories: [FfiCleanCategory], rowOrder: [String], cards: [CleanCatalog.SmartEntry]) -> [(id: String, name: String)] {
        // Safari kept private leaves the other browsers' figures exact, and is still a part that was not read.
        let unread = Set(categories.filter { CleanCopy.isLowerBound($0) || SmartCleanCards.needsAccess([$0]) }.map(\.id))
        guard !unread.isEmpty else { return [] }
        var seen: Set<String> = []
        let groups = cards.compactMap { entry -> (id: String, name: String)? in
            guard !unread.isDisjoint(with: entry.card.categoryIDs), seen.insert(entry.card.id).inserted else { return nil }
            // Project Output, or App Caches, reads the same categories and says it for both.
            if entry.part == .unclaimed { return nil }
            if entry.part == .recent { return nil }
            return (entry.card.id, CleanCatalog.cardNames[entry.card.id] ?? entry.card.title)
        }
        let rank = Dictionary(rowOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return groups.enumerated().sorted { first, second in
            (rank[first.element.id] ?? -1, first.offset) < (rank[second.element.id] ?? -1, second.offset)
        }.map(\.element)
    }

    @MainActor static func names(clean: CleanState, rowOrder: [String]) -> [String] {
        names(categories: clean.categories, rowOrder: rowOrder, cards: clean.smartCards)
    }

    /// "Some folders couldn’t be read. TinySift couldn’t read part of Trash and Mail Attachments. Full Disk Access may fix that.", its
    /// first words the Large Files and Duplicates sheets'. Full Disk Access is named only when macOS refuses it now. Nil when the scan
    /// read everything.
    static func text(_ names: [String], access: UnreadAccess) -> String? {
        names.isEmpty ? nil : "\(LargeFilesCopy.unreadTitle). \(PermissionCopy.unreadPart(names, blamesAccess: access.blamesAccess))"
    }
}
