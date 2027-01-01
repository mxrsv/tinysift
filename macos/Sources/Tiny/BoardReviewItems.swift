import Foundation
import TinyEngine

// A group's items inside its Review row on the board (spec 2026-12-13-widget-board, track A; D79 to D81, D85; render "TinySift — Review
// Sheet — App Caches"). Logic only: the rows are Smart Clean's Review panel's (`CleanReviewPanelModel`), so an item's tick takes exactly
// what the same tick took in the panel, and its words are the panel's.
//
// Public API
//   BoardReviewItems(clean:cardID:panel:home:)   the open group's items: what Clean can take largest first, then what an app holds, then
//                                           report only; nil for a group the panel does not know
//   .shown(expanded:) / .more / .lessTitle  the ten largest, then `Show N more · <size>`, which lists the rest with `Show fewer` (D81)
//   .notes(expanded:)                       why a shown item has no tick, and the paths core never offers, once each
//   .parts                                  Project Output's lines (`Merged or idle`, `Not in git`, `Hard to get back`), each one tick; its folders
//                                           wait behind `Show N folders`
//   BoardReviewItems.toggle(_:in:)          one item's tick, as the panel's, or one part's

@MainActor struct BoardReviewItems {
    struct Item: Identifiable, Equatable {
        let row: CleanReviewPanelModel.Row
        let bytes: UInt64
        /// An app holds it (its section is held) or a process had it open at the scan (`In use by tail`): its line is in the warning orange.
        let warns: Bool
        /// `Always keep…` (UR-M1): none, offered, or off with the app's reason while the rules are held.
        var keep: CleanReviewKeepOffer = .none
        /// Core gave its size as at most (`up to`).
        var upperBound = false
        /// Why its section has no tick, or the paths core never offers there (`CleanReviewPanelModel.Section.note`).
        var note: String?
        /// The Trash's items never tick, whatever the panel's row says: the Trash empties whole (RP10).
        var inTrash = false
        /// Every candidate its tick moves: its own, or each part of one app's caches (`SandboxAndWebCaches.app`).
        var ids: [String]
        /// Its words by column (D367).
        var face = Face(title: "", note: "", spoken: "", tip: "")

        var id: String { row.id }
        /// No tick: a held or report-only item, one a Kept path holds, or the Trash's.
        var tickable: Bool { row.showsCheckbox && !inTrash }

        /// Its box: mixed when only some of an app's parts are ticked.
        func mark(_ ticked: Set<String>) -> ListCheck {
            let on = ids.filter(ticked.contains).count
            return on == 0 ? .off : on == ids.count ? .on : .mixed
        }
    }

    /// One kind of Project Output's build output, all of it on one tick (spec 2026-12-24-smart-clean-build-output, D4).
    struct Part: Identifiable, Equatable {
        let id: String
        let title: String
        let figure: String
        /// What the tick takes, and everything unticking it clears.
        let pool: Set<String>
        let members: Set<String>

        func check(ticked: Set<String>) -> ListCheck { CleanReviewPanelModel.mark(members: members, pool: pool, ticked: ticked) }
    }

    /// D81: an open group lists its ten largest items first.
    static let limit = 10
    static let lessTitle = "Show fewer"

    let cardID: String
    let panel: CleanReviewPanelModel
    /// Every item of the group, in the order drawn.
    let items: [Item]
    /// The items are apps' caches: each has its app's name and icon.
    let listsApps: Bool
    /// What follows from cleaning the group, for one that needs a decision (`CleanCopy.afterCleaning`); nil otherwise.
    let after: String?
    /// Empty for every group but Project Output.
    let parts: [Part]
    /// The Trash's five largest and the rest in one line: it empties whole, so no tick (RP10).
    var trash: CleanReviewPanelModel.TrashContents? { panel.trash }

    /// `home` abbreviates folders to `~` (scenes pass the fixture's).
    init?(clean: CleanState, cardID: String, panel: CleanReviewPanelModel? = nil, home: String = NSHomeDirectory()) {
        guard let panel = panel ?? CleanReviewPanelModel(clean: clean, cardID: cardID, home: home) else { return nil }
        let candidates = Dictionary(clean.categories.flatMap(\.candidates).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = CleanReviewPanelModel.flatOrder(panel.sections)
        func listed(_ section: CleanReviewPanelModel.Section) -> [Item] {
            let held = if case .held = section.kind { true } else { false }
            return section.rows.map { row in
                let candidate = candidates[row.id]
                return Item(row: row, bytes: candidate?.sizeBytes ?? 0, warns: held || candidate?.inUseBy != nil,
                            keep: CleanReviewKeepOffer.of(candidate: row.id, in: clean), upperBound: candidate?.sizeIsUpperBound == true,
                            note: section.note?.isEmpty == false ? section.note : nil, inTrash: cardID == CleanCardsOperations.trashID, ids: [row.id])
            }
        }
        // What Clean can take is one list, largest first across the group's categories (D81's ten largest); what an app holds and what is
        // report only follow in the panel's order (build line, "Items inside a Review row").
        let tickable = ordered.filter { $0.kind == .tickable }.flatMap { Self.byApp(listed($0), of: $0, candidates: candidates, in: clean) }
            .sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.row.name < $1.row.name }
        let rest = ordered.filter { $0.kind != .tickable }.flatMap(listed)
        self.cardID = cardID
        self.panel = panel
        let entry = clean.smartCards.first { $0.card.id == cardID }
        let several = panel.sections.count > 1
        let listsApps = entry.map { CleanRoute.listsApps($0.card) } ?? false
        var faces: [String: Face] = [:]
        if let entry, listsApps {
            let owners = Self.cacheRows(tickable + rest, sections: ordered, candidates: candidates, in: clean)
            faces = Self.faces(owners, route: CleanRoute.shared(by: entry, in: clean), known: cardID != FoundMore.unknownID, home: home)
        }
        items = (tickable + rest).map { item in
            var item = item
            let line = [item.row.line(head: several), item.row.folder ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
            item.face = faces[item.id] ?? Face(title: item.row.name, note: line, spoken: line,
                                               tip: item.row.path.map { CleanReviewPresentation.abbreviate($0, home: home) } ?? item.row.name)
            return item
        }
        self.listsApps = listsApps
        after = clean.smartCards.first { $0.card.id == cardID }.flatMap { entry in
            let ids = Set(entry.card.categoryIDs)
            // Recent Projects and Project Output share their categories: each line follows its own items.
            let own = clean.categories.filter { ids.contains($0.id) }.map { category in
                var left = CleanState.withoutGone(category, gone: clean.goneIDs)
                left.candidates = entry.part.items(of: left)
                return left
            }
            return CleanCopy.afterCleaning(entry.card, categories: own, noBuild: clean.cachedHeadroomBasis.noBuildRestores(in: ids, part: entry.part))
        }
        parts = Self.parts(of: panel, candidates: candidates, in: clean)
    }

    /// What each row of a group that lists apps knows of its cache.
    private static func cacheRows(_ items: [Item], sections: [CleanReviewPanelModel.Section], candidates: [String: FfiCleanCandidate],
                                  in clean: CleanState) -> [(id: String, row: CleanReviewPanelModel.Row, cache: CacheRow)] {
        let section = Dictionary(sections.flatMap { section in section.rows.map { ($0.id, section.id) } }, uniquingKeysWith: { first, _ in first })
        let categories = Dictionary(clean.categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return items.compactMap { item in
            guard let candidate = candidates[item.id], let category = section[item.id].flatMap({ categories[$0] }) else { return nil }
            let app = SandboxAndWebCaches.app(of: candidate, in: category.id)
            let unclaimed = CleanState.isUnclaimed(candidate)
            // Core names no owner for a folder that is an app's own (`Application Support/Slack`): the folder is the app.
            let owner = CleanReviewPanesModel.ownerName(of: candidate) ?? (unclaimed ? nil : app?.name)
            let leftover = ToolLeftovers.name(categoryID: category.id, path: candidate.path)
            let plain = clean.protection.guards(for: item.id).isEmpty && candidate.inUseBy == nil && !CleanState.isSensitive(candidate)
            let forGood = item.ids.compactMap { candidates[$0] }.contains { CleanRoute.of($0, in: category, mode: clean.deleteMode) == .forGood }
            let count = item.ids.count > 1 ? "\(item.ids.count) items" : nil
            return (item.id, item.row, CacheRow(
                owner: owner, named: leftover, unclaimed: unclaimed, folder: app?.folder ?? (candidate.path as NSString).lastPathComponent,
                fact: !plain ? item.row.fact : leftover == nil ? nil : ToolLeftovers.headlessChromeOrigin,
                route: !item.tickable ? nil : forGood ? .forGood : .trash, count: count,
                age: count == nil ? CleanReviewPanesModel.age(of: candidate, now: clean.currentDate) : nil))
        }
    }

    /// One row per app for the categories that list parts of an app's data, under the app's name. An item the group's click leaves out
    /// (kept, private-looking) or a process had open keeps its own row, so no tick takes it unseen.
    private static func byApp(_ items: [Item], of section: CleanReviewPanelModel.Section, candidates: [String: FfiCleanCandidate],
                              in clean: CleanState) -> [Item] {
        var apps: [SandboxAndWebCaches.App: [Item]] = [:]
        var order: [SandboxAndWebCaches.App] = []
        var rest: [Item] = []
        let owners = items.reduce(into: [String: SandboxAndWebCaches.App]()) { found, item in
            found[item.id] = candidates[item.id].flatMap { SandboxAndWebCaches.app(of: $0, in: section.id) }
        }
        for item in items {
            guard item.tickable, !item.warns, section.pool.contains(item.id),
                  let own = owners[item.id] else { rest.append(item); continue }
            let app = own.row(among: owners.values)
            if apps[app] == nil { order.append(app) }
            apps[app, default: []].append(item)
        }
        let names = Dictionary(grouping: order, by: \.name)
        return rest + order.compactMap { app in
            guard let parts = apps[app], let first = parts.first else { return nil }
            let bytes = parts.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
            let upperBound = parts.contains(where: \.upperBound)
            let category = clean.categories.first { $0.id == section.id }
            let forGood = parts.contains { part in
                guard let category, let candidate = candidates[part.id] else { return false }
                return CleanState.isPermanent(candidate, in: category, mode: clean.deleteMode)
            }
            let fact = [parts.count == 1 ? nil : "\(parts.count) items", forGood ? "Deleted for good" : "To Trash"].compactMap { $0 }
            let row = CleanReviewPanelModel.Row(
                id: first.id, name: app.name, fact: fact.joined(separator: " · "),
                // Two apps of one name are told apart by their folders.
                folder: (names[app.name]?.count ?? 0) > 1 ? app.folder : nil,
                size: parts.count == 1 ? first.row.size : (upperBound ? CleanSizeMark.upTo : .exact).write(CleanCopy.bytes(bytes)),
                path: SandboxAndWebCaches.commonFolder(parts.compactMap(\.row.path)), showsCheckbox: true, icon: first.row.icon, tool: first.row.tool)
            // A rule covers one path, so only an app with one part offers `Always keep…`.
            return Item(row: row, bytes: bytes, warns: false, keep: parts.count == 1 ? first.keep : .none, upperBound: upperBound,
                        note: first.note, ids: parts.map(\.id))
        }
    }

    /// Project Output by whether a scan ticks it: what nobody works on, then what no git tells about, then what no build gives back as it was,
    /// wherever it is.
    private static func parts(of panel: CleanReviewPanelModel, candidates: [String: FfiCleanCandidate], in clean: CleanState) -> [Part] {
        guard panel.cardID == CleanCatalog.projectOutputID else { return [] }
        let hard = panel.members.filter { candidates[$0].map(CleanState.comesBackChanged) == true }
        let outsideGit = panel.members.filter { candidates[$0].map(CleanState.isIdleUnproven) == true }.subtracting(hard)
        let split = [(id: "part-idle", title: SmartCleanBuildOutputCopy.mergedOrIdle, members: panel.members.subtracting(outsideGit).subtracting(hard)),
                     (id: "part-not-in-git", title: SmartCleanBuildOutputCopy.notInGit, members: outsideGit),
                     (id: "part-hard-to-get-back", title: SmartCleanBuildOutputCopy.hardToGetBack, members: hard)]
        // All from one pass over what the group's figure counts, so their figures add up to the group's.
        let amounts = clean.cachedHeadroomBasis.selection(panel.tickAll, in: clean.smartScanSet,
                                                          groups: Dictionary(uniqueKeysWithValues: split.map { ($0.id, $0.members) })).byGroup
        return split.compactMap { part in
            let pool = part.members.intersection(panel.tickAll)
            guard !pool.isEmpty, let totals = amounts[part.id] else { return nil }
            let (bytes, mark) = CleanCardsAdapter.amount(totals)
            return Part(id: part.id, title: part.title, figure: CleanFigure.amount(bytes, mark: mark), pool: pool, members: part.members)
        }
    }

    /// How many items an open group lists before `more` is pressed: ten, or none under Project Output's lines.
    private var listed: Int { parts.isEmpty ? Self.limit : 0 }
    /// What `more` reads once the whole list shows.
    var less: String { parts.isEmpty ? Self.lessTitle : SmartCleanBuildOutputCopy.hideFolders }

    /// Why the shown items have no tick, and the paths core never offers beside them, once each: a note about items `Show N more` still
    /// hides waits until they show.
    func notes(expanded: Bool) -> [String] {
        var seen: Set<String> = []
        return shown(expanded: expanded).compactMap(\.note).filter { seen.insert($0).inserted }
    }

    /// The ten largest, or every item once `Show N more` was pressed.
    func shown(expanded: Bool) -> [Item] { expanded ? items : Array(items.prefix(listed)) }

    /// `Show 38 more · 590 MB`: the items after the ten and what they hold on disk, `up to` when core gave one of them as at most; nil
    /// when the group has ten or fewer. It counts what the items hold, as each item's size does, not what the group's tick takes: an item
    /// left unticked, held or report only is in the list and in this figure (build line, "Items inside a Review row").
    var more: String? {
        let rest = items.dropFirst(listed)
        guard !rest.isEmpty else { return nil }
        // The lines above it say the sizes.
        guard parts.isEmpty else { return SmartCleanBuildOutputCopy.showFolders(rest.count) }
        let bytes = rest.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
        let mark: CleanSizeMark = rest.contains(where: \.upperBound) ? .upTo : .exact
        return "Show \(rest.count) more · \(CleanFigure.amount(bytes, mark: mark))"
    }

    /// One item's tick, as the panel's (`CleanReviewPanelModel.toggle`): a row with no tick does nothing; ticks wait while a scan or a
    /// clean runs (`lockReason`), as the group's own tick does.
    static func toggle(_ item: Item, in clean: CleanState) {
        guard item.tickable, CleanReviewPanelModel.lockReason(clean) == nil else { return }
        clean.setTicks(of: Set(item.ids), to: item.mark(clean.selection) == .off ? Set(item.ids) : [])
    }

    /// One part's tick, as a group's: anything of it ticked clears it, otherwise it ticks what its figure counts.
    static func toggle(_ part: Part, in clean: CleanState) {
        guard CleanReviewPanelModel.lockReason(clean) == nil else { return }
        clean.setTicks(of: part.members, to: part.members.isDisjoint(with: clean.selection) ? part.pool : [])
    }
}
