import Foundation
import TinyEngine

// What Smart Clean's Review panel shows for one card and what its ticks take (RP3–RP6, RP8–RP10).
// Logic only: no SwiftUI, no disk reads. The panel's ticks are the card's selection (`CleanState.selection`), so the card, the round
// button and Free after Clean follow them; the rows, facts and Kept rules come from `CleanReviewPanesModel`, and every figure from the
// Headroom basis the cards read, so a tick here takes exactly what the same tick took in the sheet (RV3/CS2) and a card click.
//
// Public API
//   CleanReviewPanelModel(clean:cardID:)       the card's header, box, sections and rows, or the Trash's contents; nil for an unknown card
//   .footer(ticked:) / .mark(of:ticked:)       the card-wide tick (`Tick all`, `N of M · size`) and a section's three states
//   .toggleAll(in:) / .toggle(_:in:)           a tick: the card's click, a section, one row
//   CleanReviewPanelModel.lockReason(_:)       why the ticks are locked now (a scan or a clean runs, or a Clean's preview loads), for
//                                              their tooltip (RP12)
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
        /// The tool the item belongs to (`Go`, `pnpm`, `Cargo`), else its section's name: the modal's flat list names it first (RM7).
        var tool: String?

        var line: String { [fact, folder ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") }

        /// The line's start before the folder: the fact, with the tool first when `withTool`.
        func line(head withTool: Bool) -> String { [withTool ? tool ?? "" : "", fact].filter { !$0.isEmpty }.joined(separator: " · ") }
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
        /// What ticking the section takes: its part of the card's figure.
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

    static let largestInTrash = 5
    static let folderLimit = 40
    static let lockedReason = "Wait for the running scan or clean to finish."

    let cardID: String
    let name: String
    let family: CleanCatalog.Screen
    /// The card's figure: what a click on the card takes (FG4), what asks for a tick of its own counted too (`cardClick`).
    let figure: String
    /// `12 items`, `6 folders`: what the figure counts; nil when nothing is to say.
    let count: String?
    let facts: [CleanReviewFact]
    let sections: [Section]
    /// One category, one list: no section header (RP5).
    let showsSectionHeaders: Bool
    let trash: TrashContents?
    /// The IDs the card's figure counts (`ownClean`). Its click takes the same, less what asks for a tick of its own (`cardClick`).
    let tickAll: Set<String>
    /// Every item the card holds.
    let members: Set<String>
    private let clickCount: Int
    private let basis: CleanHeadroomBasis
    /// The categories this state's Smart Clean scans (`CleanState.smartScanSet`).
    private let scope: Set<String>

    init?(clean: CleanState, cardID: String, basis: CleanHeadroomBasis? = nil, home: String = NSHomeDirectory()) {
        guard let entry = clean.smartCards.first(where: { $0.card.id == cardID }) else { return nil }
        let basis = basis ?? clean.cachedHeadroomBasis
        let panes = CleanReviewPanesModel(clean: clean, screen: entry.family, basis: basis, home: home)
        let ids = entry.card.categoryIDs
        let live = Dictionary(clean.categories.map { ($0.id, CleanState.withoutGone($0, gone: clean.goneIDs)) }, uniquingKeysWith: { first, _ in first })
        let click = basis.ownClean(in: Set(ids), part: entry.part)
        let (bytes, mark) = CleanCardsAdapter.amount(click.totals)
        self.cardID = cardID
        self.basis = basis
        scope = clean.smartScanSet
        name = CleanCatalog.cardNames[cardID] ?? entry.card.title
        family = entry.family
        figure = CleanFigure(bytes: bytes, mark: mark).text
        tickAll = click.candidateIDs
        members = basis.members(of: Set(ids), part: entry.part)
        clickCount = click.totals.count
        let found = ids.compactMap { live[$0] }
        facts = CleanCopy.reviewFacts(cardID: cardID, categories: found, mode: clean.deleteMode, idleDays: ids.first.map(clean.idleDays(for:)) ?? AppSettings.Default.buildOutputIdleDays)
        let built = Self.sections(ids: ids, live: live, panes: panes, basis: basis, part: entry.part, home: home)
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

    // MARK: Sections

    /// The order the review modal draws its flat list and the arrow keys walk it: what Clean can take first, then what an app holds and what
    /// is report only, each group keeping the order it came in.
    static func flatOrder(_ sections: [Section]) -> [Section] {
        sections.filter { $0.kind == .tickable } + sections.filter { $0.kind != .tickable }
    }

    private static func sections(ids: [String], live: [String: FfiCleanCategory], panes: CleanReviewPanesModel, basis: CleanHeadroomBasis,
                                 part: CleanBuildOutputPart, home: String) -> [Section] {
        var drafts: [(id: String, name: String, amount: String, kind: SectionKind, items: [CleanReviewPanesModel.Item], pool: Set<String>,
                      members: Set<String>, bytes: UInt64)] = []
        for id in ids {
            guard let category = live[id] else { continue }
            let held = Set(part.items(of: category).map(\.id))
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
        return drafts.map { draft in
            let tickable = draft.kind == .tickable
            let rows = draft.items.map { item in
                Row(id: item.id, name: item.name, fact: item.fact,
                    folder: item.detail ?? (!item.canReveal ? item.path : sharesFolder ? nil : shortFolder(folder(of: item.fullPath, home: home))),
                    size: item.size, path: item.canReveal ? item.fullPath : nil, showsCheckbox: tickable && item.canTick,
                    icon: .of(path: item.fullPath),
                    // The leftovers' names say their tool already.
                    tool: ToolLeftovers.name(categoryID: draft.id, path: item.fullPath) == nil
                        ? live[draft.id].flatMap { CleanCatalog.toolName(of: $0.id, engineLabel: $0.label) } ?? draft.name : nil)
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
        if CleanState.group(of: category) == .buildOutput || SmartCleanBuildOutputSwitch.covers(category.id) {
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
        guard mark != .off else { return Footer(mark: .off, text: "Select all") }
        let part = basis.selection(ticked, in: scope, groups: [cardID: members]).byGroup[cardID] ?? CleanScopeTotals()
        let (bytes, sizeMark) = CleanCardsAdapter.amount(part)
        // A private-looking item ticked by hand is beyond what a click takes: count it in the total too, so the footer never reads "13 of 12".
        let byHand = ticked.intersection(members).subtracting(tickAll).count
        let total = max(clickCount + byHand, part.count)
        return Footer(mark: mark, text: "\(part.count) of \(total) · \(CleanFigure(bytes: bytes, mark: sizeMark).text)")
    }

    func mark(of section: Section, ticked: Set<String>) -> ListCheck {
        Self.mark(members: section.members, pool: section.pool, ticked: ticked)
    }

    /// As a card's mark: nothing of it ticked is off; everything its figure counts ticked is on; anything else is mixed.
    nonisolated static func mark(members: Set<String>, pool: Set<String>, ticked: Set<String>) -> ListCheck {
        let on = members.intersection(ticked)
        if on.isEmpty { return .off }
        return on.isSuperset(of: pool) ? .on : .mixed
    }

    /// Exactly a click on the card (FG4).
    func toggleAll(in clean: CleanState) { clean.toggle(card: cardID) }

    /// A section as a card: anything of it ticked clears all of it; otherwise it ticks its part of the card's figure.
    func toggle(_ section: Section, in clean: CleanState) {
        clean.setTicks(of: section.members, to: section.members.isDisjoint(with: clean.selection) ? section.pool : [])
    }

    /// One row; a Kept item or a row of a held or report-only section has no checkbox and does nothing.
    func toggle(_ row: Row, in clean: CleanState) {
        guard row.showsCheckbox else { return }
        clean.setTicks(of: [row.id], to: clean.selection.contains(row.id) ? [] : [row.id])
    }

    /// RP12: the ticks wait while a scan or a clean runs, or a Kept rule is saved; the tooltip says so. They wait too while a Clean's
    /// preview loads (release 0.17 B11): a tick then drops that preview, no dialog appears, and the press puts the ticks from before it
    /// back, so what the person just unticked would be ticked again for the next Clean.
    static func lockReason(_ clean: CleanState) -> String? { clean.isBusy || clean.previewLoading ? lockedReason : nil }
}

/// Keeps the model until the card, the discovery, the Kept rules, the delete mode or what a run removed changes. The panel owns one
/// (`@State`); building the model walks every candidate.
@MainActor final class CleanReviewPanelCache {
    private struct Key: Equatable {
        var cardID: String
        var discovery: Int
        var held: Set<String>
        var gone: Set<String>
        var mode: FfiDeleteMode
        var home: String
    }

    private var kept: (key: Key, model: CleanReviewPanelModel?)?

    func model(for state: CleanState, cardID: String, home: String = NSHomeDirectory()) -> CleanReviewPanelModel? {
        // `discoveryVersion` is not observed; reading `discovery` makes the calling view follow a new scan.
        _ = state.discovery
        let key = Key(cardID: cardID, discovery: state.discoveryVersion, held: state.protection.heldIDs, gone: state.goneIDs, mode: state.deleteMode,
                      home: home)
        if let kept, kept.key == key { return kept.model }
        let model = CleanReviewPanelModel(clean: state, cardID: cardID, home: home)
        kept = (key, model)
        return model
    }
}
