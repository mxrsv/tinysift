import Foundation
import TinyEngine

// The Smart Clean sheet in columns (spec 2026-12-13-widget-board, D367): what a line is called, one note beside it, its size. Logic only;
// `BoardReviewSheet` and `BoardReviewItemsView` draw them.
//
// Public API
//   CleanRoute.shared(by:in:)     where Clean sends all of a group's items, for its line to say once; nil when they part ways
//   BoardReviewItems.Face         an item's words by column: its app's name in place of the cache folder's
//   BoardReviewColumns.name(ticks:)   the width of a group's name, up to its note's column

enum BoardReviewColumns {
    /// A group's name, after its tick (a kept scan has none) and its symbol.
    static func name(ticks: Bool) -> CGFloat {
        let start = BoardLayout.sheetRowInset + (ticks ? BoardLayout.sheetTick + BoardLayout.sheetRowSpace : 0) + BoardLayout.glyph + BoardLayout.sheetRowSpace
        return BoardLayout.sheetNoteColumn - start - BoardLayout.sheetRowSpace
    }
}

/// Where Clean sends an item.
enum CleanRoute: Equatable {
    case forGood, trash

    /// On an item's own line, the words every sheet uses.
    var words: String { self == .forGood ? "Deleted for good" : "To Trash" }
    /// After a group's pill.
    var groupWords: String { self == .forGood ? "deleted for good" : "moves to the Trash" }

    static func of(_ candidate: FfiCleanCandidate, in category: FfiCleanCategory, mode: FfiDeleteMode) -> CleanRoute {
        CleanState.isPermanent(candidate, in: category, mode: mode) ? .forGood : .trash
    }

    /// Every item of the card that a tick can take goes one way: the card's line says it and no item repeats it. Nil when they differ, so
    /// each item says its own, and for a card whose items are not apps' caches.
    @MainActor static func shared(by entry: CleanCatalog.SmartEntry, in clean: CleanState) -> CleanRoute? {
        guard listsApps(entry.card) else { return nil }
        var route: CleanRoute?
        for category in clean.categories where entry.card.categoryIDs.contains(category.id) && CleanState.isSelectable(category) && !CleanState.isReportOnly(category) {
            // A kept item has no tick and goes nowhere.
            for candidate in entry.part.items(of: CleanState.withoutGone(category, gone: clean.goneIDs)) where clean.protection.guards(for: candidate.id).isEmpty {
                let own = of(candidate, in: category, mode: clean.deleteMode)
                if let route, route != own { return nil }
                route = own
            }
        }
        return route
    }

    /// The card's items are caches or data of apps, so a row is called by its app and has its icon.
    static func listsApps(_ card: CleanCatalog.Card) -> Bool {
        card.categoryIDs.allSatisfy { $0 == CleanCatalog.appCachesID || SandboxAndWebCaches.listedByApp.contains($0) }
    }
}

extension BoardReviewItems {
    /// An item in the sheet's columns.
    struct Face: Equatable {
        /// The app whose cache it is, else the item's own name.
        let title: String
        /// One quiet line: what tells it from its namesake, why it is not a plain cache, where it goes when the group's items differ, its age.
        let note: String
        /// The note for VoiceOver, with what the group's line says for the eye.
        let spoken: String
        /// The whole path, in the tooltip.
        let tip: String
        /// Whose icon stands before the title; nil in a group that lists no apps.
        var app: Owner?
    }

    /// An app as its cache names it: enough to find its icon.
    struct Owner: Hashable {
        let name: String
        /// The folders its caches are in, most of them bundle ids.
        let folders: [String]

        /// Apps that keep their caches under another name than their own.
        static let known = ["Code": (name: "Visual Studio Code", bundleID: "com.microsoft.VSCode"),
                            "Code - Insiders": (name: "Visual Studio Code - Insiders", bundleID: "com.microsoft.VSCodeInsiders")]

        /// The bundle ids `folders` may be: a shared folder has its team or `group` before one (`group.com.acme.paint`).
        var bundleIDs: [String] {
            Self.known.values.filter { $0.name == name }.map(\.bundleID) + folders.flatMap { folder in
                [folder] + (folder.firstIndex(of: ".").map { [String(folder[folder.index(after: $0)...])] } ?? [])
            }.filter { $0.contains(".") }
        }
    }

    /// What a cache's row knows apart from its words.
    struct CacheRow {
        var owner: String?
        /// Its own name where its app's would mislead: headless Chrome's leftovers are not the cache of the Chrome that is open.
        var named: String?
        /// Core looked for its app and found none.
        var unclaimed = false
        /// The folder in Caches, Application Support or Containers that names it.
        let folder: String
        /// Not a plain cache: `Looks private`, `In use by tail`, `Kept`. It stands before the age.
        var fact: String?
        /// Nil for an item with no tick, which Clean never takes.
        let route: CleanRoute?
        /// `14 items`, for an app's caches in one row.
        var count: String?
        /// `today`, `12 days ago`.
        var age: String?
    }

    /// The items of a group that lists apps. `route` is what the group's line says already; `known`: the group is not the one of unknown
    /// apps, which its name says.
    static func faces(_ rows: [(id: String, row: CleanReviewPanelModel.Row, cache: CacheRow)], route: CleanRoute?, known: Bool,
                      home: String) -> [String: Face] {
        func title(_ row: CleanReviewPanelModel.Row, _ cache: CacheRow) -> String {
            cache.named ?? cache.owner.map { Owner.known[$0]?.name ?? $0 } ?? row.name
        }
        let titles = Dictionary(grouping: rows, by: { title($0.row, $0.cache) })
        return Dictionary(rows.map { id, row, cache in
            let title = title(row, cache)
            // Two rows of one app are told apart by their folders, by what is inside where they share one, or by the kind of cache where that
            // only repeats the app's name.
            let alike = titles[title] ?? []
            let shares = cache.count == nil && alike.count { $0.cache.folder == cache.folder } > 1
            let inside = shares ? row.path.flatMap { path in path.range(of: "/\(cache.folder)/").map { String(path[$0.upperBound...]) } } : nil
            let own = inside ?? cache.folder
            let folder = alike.count < 2 ? nil : own != title ? own : row.tool
            let owner = cache.unclaimed && known ? CleanReviewPanesModel.noOwner : nil
            let age = cache.count ?? cache.age.map { $0.prefix(1).uppercased() + $0.dropFirst() }
            // The fact first: it may ask for a decision, and a narrow row cuts the line at its end.
            let note = [cache.fact, folder, owner, route == nil ? cache.route?.words : nil, age]
            let spoken = [cache.fact, folder, owner, cache.route?.words, cache.count, cache.age.map { "Modified \($0)" }]
            return (id, Face(title: title, note: note.compactMap { $0 }.joined(separator: " · "), spoken: spoken.compactMap { $0 }.joined(separator: " · "),
                             tip: row.path.map { CleanReviewPresentation.abbreviate($0, home: home) } ?? row.name,
                             app: Owner(name: cache.named == nil ? title : cache.owner ?? title, folders: [cache.folder])))
        }, uniquingKeysWith: { first, _ in first })
    }
}
