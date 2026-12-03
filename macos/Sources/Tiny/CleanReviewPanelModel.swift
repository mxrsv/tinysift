import Foundation
import TinyEngine

// What Smart Clean's Review panel shows for one card and what its ticks take (RP3–RP6, RP8–RP10).
// Logic only: no SwiftUI, no disk reads. The panel's ticks are the card's selection (`CleanState.selection`), so the card, the round
// button and Free after Clean follow them; the rows, facts and Kept rules come from `CleanReviewPanesModel`, and every figure from the
// Headroom basis the cards read, so a tick here takes exactly what the same tick took in the sheet (RV3/CS2) and a card click.
//
// Public API
//   CleanReviewPanelModel(clean:cardID:)       the card's header, box, sections and rows, or the Trash's contents; nil for an unknown card
//   CleanReviewPanelModel(clean:board) the same for a board card or `Selected to clean` on the board (
//                                              R6, R7, D13): one section per board group, its categories' rows merged; the box opens with the rule
//   .sections(matching:sort:)                  the board panel's search and Sort by: rows whose name holds the query, by size or name
//   .footer(ticked:) / .mark(of:ticked:)       the card-wide tick (`Tick all`, `N of M · size`) and a section's three states
//   .toggleAll(in:) / .toggle(_:in:)           a tick: the card's click, a section, one row
//   CleanReviewPanelModel.lockReason(_:)       why the ticks are locked now (a scan or a clean runs), for their tooltip (RP12)
//   CleanReviewPanelModel.shortFolder(_:)      a folder cut in the middle that keeps its last component
//   CleanReviewPanelCache                      keeps the model between renders; the panel owns one

@MainActor struct CleanReviewPanelModel {
    struct Row: Identifiable, Equatable {
        let id: String
        let name: String
        /// One fact first: `Not opened for 41 days`, `Kept`, `Looks private`, `Modified today`; empty when the engine gave none.
        let fact: String
        /// The folder, cut in the middle; nil when every row of the card shares it. A runtime shows its kind.
        let folder: String?
        let size: String
        /// The item's path; a runtime or a tool's placeholder has none to show or preview.
        let path: String?
        let showsCheckbox: Bool
        /// RP7: a video's frame, a photo's thumbnail, else the Finder icon.
        let icon: CleanReviewIcon
        /// The item's size, for the board panel's merged sections and its Sort by.
        var bytes: UInt64 = 0

        var line: String { [fact, folder ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") }
    }

    enum SectionKind: Equatable {
        case tickable
        /// An app holds it (RP8): rows without checkboxes under today's sentence; the amount carries a `+` after it.
        case held(String)
        /// Report only (SC3): rows without checkboxes, never counted.
        case reportOnly(String)
    }

    struct Section: Identifiable, Equatable {
        let id: String
        let name: String
        let amount: String
        let kind: SectionKind
        let rows: [Row]
        /// What ticking the section takes: its part of the card's click.
        let pool: Set<String>
        /// Every item of the section the card holds: what unticking it clears.
        let members: Set<String>

        /// Paths core found and never offers, with its first reason (`CleanCopy.refusedRow`): build output whose `deploy/` holds a program
        /// keypair, a transcript of a project an agent runs in, an app cache while its app runs.
        var refused: String?

        var note: String? {
            switch kind {
            case .tickable: refused
            case .held(let note), .reportOnly(let note): note
            }
        }
    }

    struct TrashItem: Identifiable, Equatable {
        var id: String { path }
        let name: String
        let path: String
        let added: String?
        let size: String
        var icon: CleanReviewIcon { .of(path: path) }
    }

    /// RP10: the five largest top-level items, then the rest in one line.
    struct TrashContents: Equatable {
        let largest: [TrashItem]
        /// `10 more items`; nil when nothing else is there.
        let rest: String?
        let restSize: String?
        let count: Int
    }

    struct Footer: Equatable {
        let mark: ListCheck
        let text: String
    }

    /// A board panel's subject (R6, R7): a card's groups, or the ticked groups `Review Selected…` froze when it opened.
    enum BoardSource: Hashable {
        case card(SmartCleanBoard.CardID)
        case selected([String])
    }

    static let largestInTrash = 5
    static let folderLimit = 40
    static let lockedReason = "Wait for the running scan or clean to finish."

    let cardID: String
    let name: String
    let family: CleanCatalog.Screen
    /// The card's figure: what a click on the card takes (FG4).
    let figure: String
    /// `12 items`, `6 folders`: what the figure counts; nil when nothing is to say.
    let count: String?
    let facts: [CleanReviewFact]
    let sections: [Section]
    /// One category, one list: no section header (RP5).
    let showsSectionHeaders: Bool
    let trash: TrashContents?
    /// The IDs a click on the card takes.
    let tickAll: Set<String>
    /// Every item the card holds.
    let members: Set<String>
    /// Nil on today's panel; a board panel's subject, which adds the search and Sort by and the row menu.
    let board: BoardSource?
    var showsTools: Bool { board != nil }
    private let clickCount: Int
    private let basis: CleanHeadroomBasis

    init?(clean: CleanState, cardID: String, basis: CleanHeadroomBasis? = nil, home: String = NSHomeDirectory()) {
        guard let entry = CleanCatalog.smartCards.first(where: { $0.card.id == cardID }) else { return nil }
        let basis = basis ?? clean.cachedHeadroomBasis
        let panes = CleanReviewPanesModel(clean: clean, screen: entry.family, basis: basis, home: home)
        let ids = entry.card.categoryIDs
        let live = Dictionary(clean.categories.map { ($0.id, CleanState.withoutGone($0, gone: clean.goneIDs)) }, uniquingKeysWith: { first, _ in first })
        let click = basis.ownClean(in: Set(ids), part: entry.part)
        let (bytes, mark) = CleanCardsAdapter.amount(click.totals)
        self.cardID = cardID
        self.basis = basis
        board = nil
        name = CleanCatalog.cardNames[cardID] ?? entry.card.title
        family = entry.family
        figure = CleanFigure(bytes: bytes, mark: mark).text
        tickAll = click.candidateIDs
        members = basis.members(of: Set(ids), part: entry.part)
        clickCount = click.totals.count
        let found = ids.compactMap { live[$0] }
        facts = CleanCopy.reviewFacts(cardID: cardID, categories: found, mode: clean.deleteMode, idleDays: ids.first.map(clean.idleDays(for:)) ?? AppSettings.Default.buildOutputIdleDays)
        let built = Self.sections(ids: ids, live: live, panes: { _ in panes }, basis: basis, part: entry.part, home: home)
        sections = built
        showsSectionHeaders = built.count > 1
        if cardID == "trash" {
            let contents = Self.trash(found.flatMap(\.candidates), now: clean.currentDate)
            trash = contents
            count = contents.map { "\($0.count) \($0.count == 1 ? "item" : "items")" }
        } else {
            trash = nil
            let noun = cardID == "out" || cardID == CleanCatalog.recentProjects.id ? ("folder", "folders") : ("item", "items")
            count = clickCount == 0 ? nil : "\(clickCount) \(clickCount == 1 ? noun.0 : noun.1)"
        }
    }

    /// A board card's panel (R6) or `Selected to clean` on the board (R7): one section per board group (its three-state tick, its amount,
    /// every category's rows merged largest first), what an app holds and report-only sections after, never counted; the Trash card keeps
    /// RP10. A card spans families, so each category's rows come from its own family's panes. Nil when nothing is listed.
    init?(clean: CleanState, board source: BoardSource, basis: CleanHeadroomBasis? = nil, home: String = NSHomeDirectory()) {
        let basis = basis ?? clean.cachedHeadroomBasis
        let groups: [SmartCleanBoard.Group]
        var reportOnly: [String] = []
        switch source {
        case .card(let id):
            let card = SmartCleanBoard.card(id)
            groups = card.groups
            reportOnly = SmartCleanBoard.reportOnlyCard.filter { $0.value == id }.keys.sorted()
            cardID = SmartCleanBoard.reviewID(id)
            name = card.name
            family = SmartCleanBoard.family(id)
        case .selected(let ids):
            groups = SmartCleanBoard.cards.flatMap(\.groups).filter { ids.contains($0.id) }
            cardID = "board:selected"
            name = SmartCleanSelectedToClean.title
            family = .cachesLogs
        }
        guard !groups.isEmpty else { return nil }
        self.basis = basis
        board = source
        var panes: [CleanCatalog.Screen: CleanReviewPanesModel] = [:]
        let pane = { (id: String) -> CleanReviewPanesModel? in
            guard let screen = CleanCatalog.screen(of: id) else { return nil }
            if let kept = panes[screen] { return kept }
            let made = CleanReviewPanesModel(clean: clean, screen: screen, basis: basis, home: home)
            panes[screen] = made
            return made
        }
        let live = Dictionary(clean.categories.map { ($0.id, CleanState.withoutGone($0, gone: clean.goneIDs)) }, uniquingKeysWith: { first, _ in first })
        let groupItems = groups.map { (group: $0, own: basis.ownClean(in: $0.categoryIDs, part: $0.part)) }
        tickAll = groupItems.reduce(into: Set<String>()) { $0.formUnion($1.own.candidateIDs) }
        members = groups.reduce(into: Set<String>()) { $0.formUnion(basis.members(of: $1.categoryIDs, part: $1.part)) }
        let click = basis.selection(tickAll, in: SmartCleanPlaces.scanSet).whole
        let (bytes, mark) = CleanCardsAdapter.amount(click.totals)
        figure = CleanFigure(bytes: bytes, mark: mark).text
        clickCount = click.totals.count
        let ruleFact = { (id: SmartCleanBoard.CardID) in
            CleanReviewFact(symbol: id == .trash ? "exclamationmark.triangle" : "checkmark.circle", text: SmartCleanBoard.rule(id), cannotBeUndone: id == .trash)
        }
        if case .card(.trash) = source {
            let found = live["trash"].map { [$0] } ?? []
            let contents = Self.trash(found.flatMap(\.candidates), now: clean.currentDate)
            trash = contents
            count = contents.map { "\($0.count) \($0.count == 1 ? "item" : "items")" }
            sections = []
            showsSectionHeaders = false
            facts = [ruleFact(.trash)] + SmartCleanSelectedToClean.facts(removal: click, clean: clean).filter { !$0.cannotBeUndone }
            return
        }
        trash = nil
        count = clickCount == 0 ? nil : "\(clickCount) \(clickCount == 1 ? "item" : "items")"
        if case .card(let id) = source {
            facts = [ruleFact(id)] + SmartCleanSelectedToClean.facts(removal: click, clean: clean)
        } else {
            facts = []
        }
        var tickable: [(section: Section, bytes: UInt64)] = []
        var others: [Section] = []
        for (group, own) in groupItems {
            let built = Self.sections(ids: group.categoryIDs.sorted(), live: live, panes: pane, basis: basis, part: group.part, home: home)
            let parts = built.filter { $0.kind == .tickable }
            others += built.filter { $0.kind != .tickable }
            guard !parts.isEmpty else { continue }
            let rows = parts.flatMap(\.rows).sorted { ($0.bytes, $1.name) > ($1.bytes, $0.name) }
            let refused = parts.compactMap(\.refused)
            tickable.append((Section(id: group.id, name: group.name, amount: CleanReviewPanesModel.amount(own.totals), kind: .tickable, rows: rows,
                                     pool: own.candidateIDs, members: basis.members(of: group.categoryIDs, part: group.part),
                                     refused: refused.isEmpty ? nil : refused.joined(separator: " ")),
                             own.totals.bytes + own.totals.pruneBytes))
        }
        others += Self.sections(ids: reportOnly, live: live, panes: pane, basis: basis, part: .idle, home: home).filter { $0.kind != .tickable }
        // Groups largest first; what an app holds after them, report only last (as today's panel ranks its sections).
        let ranked = tickable.enumerated().sorted { ($1.element.bytes, $0.offset) < ($0.element.bytes, $1.offset) }.map(\.element.section)
        sections = ranked + others.filter { if case .held = $0.kind { true } else { false } } + others.filter { if case .reportOnly = $0.kind { true } else { false } }
        showsSectionHeaders = true
    }

    /// `Selected to clean`'s box follows its ticks: the lines Clean would confirm for the whole selection (SC-F40); a card's box is fixed.
    func facts(in clean: CleanState) -> [CleanReviewFact] {
        guard case .selected = board else { return facts }
        return SmartCleanSelectedToClean.facts(removal: basis.selection(clean.selection, in: SmartCleanPlaces.scanSet).whole, clean: clean)
    }

    /// The board panel's search and Sort by (D13): the rows whose name holds `query`, ignoring case, by size (the model's order) or by
    /// name; a section left with no row is dropped while a query is typed. While a query filters, a section's tick holds only its rows
    /// shown: ticking it never takes an item the person cannot see.
    func sections(matching query: String, sort: SmartCleanSort) -> [Section] {
        let query = query.trimmingCharacters(in: .whitespaces)
        return sections.compactMap { section in
            var rows = query.isEmpty ? section.rows : section.rows.filter { $0.name.localizedCaseInsensitiveContains(query) }
            if sort == .name { rows.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
            guard !rows.isEmpty || query.isEmpty else { return nil }
            let shown = Set(rows.map(\.id))
            var copy = Section(id: section.id, name: section.name, amount: section.amount, kind: section.kind, rows: rows,
                               pool: query.isEmpty ? section.pool : section.pool.intersection(shown),
                               members: query.isEmpty ? section.members : section.members.intersection(shown))
            copy.refused = section.refused
            return copy
        }
    }

    // MARK: Sections

    private static func sections(ids: [String], live: [String: FfiCleanCategory], panes: (String) -> CleanReviewPanesModel?,
                                 basis: CleanHeadroomBasis, part: CleanBuildOutputPart, home: String) -> [Section] {
        var drafts: [(id: String, name: String, amount: String, kind: SectionKind, items: [CleanReviewPanesModel.Item], pool: Set<String>,
                      members: Set<String>, bytes: UInt64)] = []
        for id in ids {
            guard let category = live[id], let panes = panes(id) else { continue }
            let inBuildOutput = CleanState.group(of: category) == .buildOutput
            let held = Set(category.candidates.filter { part.holds($0, inBuildOutput: inBuildOutput) }.map(\.id))
            // Largest first, so the item that holds the space is at the top (owner, 2026-11-14).
            let sizes = Dictionary(category.candidates.map { ($0.id, $0.sizeBytes) }, uniquingKeysWith: max)
            let items = panes.items(in: id).filter { held.contains($0.id) }
                .sorted { (sizes[$0.id] ?? 0, $1.name) > (sizes[$1.id] ?? 0, $0.name) }
            let name = CleanReviewPanesModel.name(of: category)
            if case .appRunning = category.status {
                let bytes = items.isEmpty ? category.totalBytes : category.candidates.filter { held.contains($0.id) }.reduce(0) { $0 + $1.sizeBytes }
                drafts.append((id, name, bytes > 0 ? CleanSizeMark.atLeast.write(CleanCopy.bytes(bytes)) : "", .held(CleanCopy.rowStatus(of: category) ?? ""), items, [], [], bytes))
                continue
            }
            if CleanState.isReportOnly(category) || CleanCatalog.neverOffered.contains(id) || !CleanState.isSelectable(category) {
                guard !items.isEmpty || category.totalBytes > 0, CleanState.isReportOnly(category) else { continue }
                drafts.append((id, name, CleanCopy.bytes(category.totalBytes), .reportOnly(panes.note(for: id) ?? "Report only."), items, [], [],
                               category.totalBytes))
                continue
            }
            guard !items.isEmpty else { continue }
            let own = basis.ownClean(in: [id], part: part)
            drafts.append((id, name, CleanReviewPanesModel.amount(own.totals), .tickable, items, own.candidateIDs,
                           basis.members(of: [id], part: part), own.totals.bytes + own.totals.pruneBytes))
        }
        // Sections largest first too; what Clean can take before what an app holds, report only last.
        let rank = { (kind: SectionKind) -> Int in
            switch kind { case .tickable: 0; case .held: 1; case .reportOnly: 2 }
        }
        drafts.sort { (rank($0.kind), $1.bytes, $0.name) < (rank($1.kind), $0.bytes, $1.name) }
        // The folder is left out when every row shares it (Old Downloads); a runtime's kind is not a folder.
        let folders = Set(drafts.flatMap(\.items).filter(\.canReveal).map { folder(of: $0.fullPath, home: home) })
        let sharesFolder = folders.count == 1
        let sizes = Dictionary(ids.compactMap { live[$0] }.flatMap(\.candidates).map { ($0.id, $0.sizeBytes) }, uniquingKeysWith: max)
        return drafts.map { draft in
            let tickable = draft.kind == .tickable
            let rows = draft.items.map { item in
                Row(id: item.id, name: item.name, fact: item.fact,
                    folder: item.detail ?? (!item.canReveal ? item.path : sharesFolder ? nil : shortFolder(folder(of: item.fullPath, home: home))),
                    size: item.size, path: item.canReveal ? item.fullPath : nil, showsCheckbox: tickable && item.canTick,
                    icon: .of(path: item.fullPath), bytes: sizes[item.id] ?? 0)
            }
            return Section(id: draft.id, name: draft.name, amount: draft.amount, kind: draft.kind, rows: rows, pool: draft.pool, members: draft.members,
                           refused: tickable ? live[draft.id].flatMap { refusedNote($0, items: draft.items, part: part) } : nil)
        }
    }

    /// The paths core never offers, under the section that shows them. In build output a refused path belongs to the part of the project
    /// whose items share its folder (a `target/deploy` beside `target/debug`); one with no listed project is told under Project Output
    /// only, so Recent Projects never repeats it.
    private static func refusedNote(_ category: FfiCleanCategory, items: [CleanReviewPanesModel.Item], part: CleanBuildOutputPart) -> String? {
        var refused = category.refused
        if CleanState.group(of: category) == .buildOutput {
            let holder = { (path: String) in (path as NSString).deletingLastPathComponent }
            let here = Set(items.map { holder($0.fullPath) })
            let listed = Set(category.candidates.map { holder($0.path) })
            refused = refused.filter { here.contains(holder($0.path)) || (part == .idle && !listed.contains(holder($0.path))) }
        }
        return CleanCopy.refusedNote(refused)
    }

    private static func folder(of path: String, home: String) -> String {
        CleanReviewPresentation.abbreviate((path as NSString).deletingLastPathComponent, home: home)
    }

    /// `~/Documents/…/tinysift-core`: the head and the last component around an ellipsis, or `…/last` when even that is too long, so
    /// `~/.Trash` never shows as `~/....sh`.
    static func shortFolder(_ folder: String, limit: Int = folderLimit) -> String {
        guard folder.count > limit else { return folder }
        var parts = folder.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let last = parts.removeLast()
        let head = parts.first.map { $0.isEmpty ? "" : $0 } ?? ""
        let joined = "\(head)/…/\(last)"
        return joined.count <= limit ? joined : "…/\(last)"
    }

    // MARK: Trash

    private static func trash(_ candidates: [FfiCleanCandidate], now: Date) -> TrashContents? {
        var entries: [(name: String, path: String, bytes: UInt64, added: Int64?)] = []
        var restCount: UInt64 = 0, restBytes: UInt64 = 0
        for candidate in candidates {
            for fact in candidate.evidence {
                switch fact {
                case let .trashEntry(name, bytes, addedAt):
                    entries.append((name, (candidate.path as NSString).appendingPathComponent(name), bytes, addedAt))
                case let .trashRest(count, bytes):
                    restCount += count
                    restBytes += bytes
                default: break
                }
            }
        }
        guard !entries.isEmpty || restCount > 0 else { return nil }
        let sorted = entries.sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.name < $1.name }
        for extra in sorted.dropFirst(largestInTrash) {
            restCount += 1
            restBytes += extra.bytes
        }
        let largest = sorted.prefix(largestInTrash).map {
            TrashItem(name: $0.name, path: $0.path, added: CleanCopy.trashAdded($0.added, now: now), size: CleanCopy.bytes($0.bytes))
        }
        let total = Int(restCount) + largest.count
        return TrashContents(largest: largest, rest: restCount == 0 ? nil : "\(restCount) more \(restCount == 1 ? "item" : "items")",
                             restSize: restCount == 0 ? nil : CleanCopy.bytes(restBytes), count: total)
    }

    // MARK: Ticks

    /// The card-wide checkbox (RP9): `Tick all` when nothing of the card is ticked, else `N of M · size`, from the same pass that draws
    /// the card's selected part, so the footer and the card never disagree.
    func footer(ticked: Set<String>) -> Footer {
        let mark = Self.mark(members: members, pool: tickAll, ticked: ticked)
        guard mark != .off else { return Footer(mark: .off, text: "Tick all") }
        let part = basis.selection(ticked, in: SmartCleanPlaces.scanSet, groups: [cardID: members]).byGroup[cardID] ?? CleanScopeTotals()
        let (bytes, sizeMark) = CleanCardsAdapter.amount(part)
        // A private-looking item ticked by hand is beyond what a click takes: count it in the total too, so the footer never reads "13 of 12".
        let byHand = ticked.intersection(members).subtracting(tickAll).count
        let total = max(clickCount + byHand, part.count)
        return Footer(mark: mark, text: "\(part.count) of \(total) · \(CleanFigure(bytes: bytes, mark: sizeMark).text)")
    }

    func mark(of section: Section, ticked: Set<String>) -> ListCheck {
        Self.mark(members: section.members, pool: section.pool, ticked: ticked)
    }

    /// As a card's mark: nothing of it ticked is off; everything a click takes ticked is on; anything else is mixed.
    private static func mark(members: Set<String>, pool: Set<String>, ticked: Set<String>) -> ListCheck {
        let on = members.intersection(ticked)
        if on.isEmpty { return .off }
        return on.isSuperset(of: pool) ? .on : .mixed
    }

    /// Exactly a click on the card (FG4).
    /// On the board: a card's tick (R5: a dash picks all); `Selected to clean` the same over its listed groups. Picking adds and keeps
    /// what the person ticked beyond the click; clearing a full card clears every item it holds. While the board panel's search filters
    /// (`query`), the tick acts on the rows shown only, never on an item the search hides.
    func toggleAll(in clean: CleanState, matching query: String = "") {
        if board != nil, !query.trimmingCharacters(in: .whitespaces).isEmpty {
            let shown = sections(matching: query, sort: .size).filter { $0.kind == .tickable }
            let pool = shown.reduce(into: Set<String>()) { $0.formUnion($1.pool) }
            let members = shown.reduce(into: Set<String>()) { $0.formUnion($1.members) }
            let full = !pool.isEmpty && clean.selection.isSuperset(of: pool)
            clean.setTicks(of: full ? members.union(pool) : pool, to: full ? [] : pool)
            return
        }
        switch board {
        case nil: clean.toggle(card: cardID)
        case .card(let id)?: clean.toggle(board: id)
        case .selected?:
            let full = !tickAll.isEmpty && clean.selection.isSuperset(of: tickAll)
            clean.setTicks(of: full ? members.union(tickAll) : tickAll, to: full ? [] : tickAll)
        }
    }

    /// A section as a card: anything of it ticked clears all of it; otherwise it ticks its part of the card's click.
    func toggle(_ section: Section, in clean: CleanState) {
        clean.setTicks(of: section.members, to: section.members.isDisjoint(with: clean.selection) ? section.pool : [])
    }

    /// One row; a Kept item or a row of a held or report-only section has no checkbox and does nothing.
    func toggle(_ row: Row, in clean: CleanState) {
        guard row.showsCheckbox else { return }
        clean.setTicks(of: [row.id], to: clean.selection.contains(row.id) ? [] : [row.id])
    }

    /// RP12: the ticks wait while a scan or a clean runs, or a Kept rule is saved; the tooltip says so.
    static func lockReason(_ clean: CleanState) -> String? { clean.isBusy ? lockedReason : nil }
}

/// Keeps the model until the card, the discovery, the Kept rules, the delete mode or what a run removed changes. The panel owns one
/// (`@State`); building the model walks every candidate.
@MainActor final class CleanReviewPanelCache {
    private struct Key: Equatable {
        var cardID: String
        var board: CleanReviewPanelModel.BoardSource?
        var discovery: Int
        var held: Set<String>
        var gone: Set<String>
        var mode: FfiDeleteMode
        var home: String
    }

    private var kept: (key: Key, model: CleanReviewPanelModel?)?

    func model(for state: CleanState, cardID: String, board: CleanReviewPanelModel.BoardSource? = nil, home: String = NSHomeDirectory())
        -> CleanReviewPanelModel?
    {
        // `discoveryVersion` is not observed; reading `discovery` makes the calling view follow a new scan.
        _ = state.discovery
        let key = Key(cardID: cardID, board: board, discovery: state.discoveryVersion, held: state.protection.heldIDs, gone: state.goneIDs, mode: state.deleteMode,
                      home: home)
        if let kept, kept.key == key { return kept.model }
        let model = board.map { CleanReviewPanelModel(clean: state, board: $0, home: home) } ?? CleanReviewPanelModel(clean: state, cardID: cardID, home: home)
        kept = (key, model)
        return model
    }
}
