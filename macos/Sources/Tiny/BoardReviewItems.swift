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
//   BoardReviewItems.toggle(_:in:)          one item's tick, as the panel's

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

        var id: String { row.id }
        /// No tick: a held or report-only item, one a Kept path holds, or the Trash's.
        var tickable: Bool { row.showsCheckbox && !inTrash }
    }

    /// D81: an open group lists its ten largest items first.
    static let limit = 10
    static let lessTitle = "Show fewer"

    let cardID: String
    let panel: CleanReviewPanelModel
    /// Every item of the group, in the order drawn.
    let items: [Item]
    /// More than one category in the group: each line names its tool first, as the panel's modal does (RM7).
    let showsTool: Bool
    /// What follows from cleaning the group, for one that needs a decision (`CleanCopy.afterCleaning`); nil otherwise.
    let after: String?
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
                            note: section.note?.isEmpty == false ? section.note : nil, inTrash: cardID == CleanCardsOperations.trashID)
            }
        }
        // What Clean can take is one list, largest first across the group's categories (D81's ten largest); what an app holds and what is
        // report only follow in the panel's order (build line, "Items inside a Review row").
        let tickable = ordered.filter { $0.kind == .tickable }.flatMap(listed)
            .sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.row.name < $1.row.name }
        let rest = ordered.filter { $0.kind != .tickable }.flatMap(listed)
        self.cardID = cardID
        self.panel = panel
        items = tickable + rest
        showsTool = panel.sections.count > 1
        after = GroupReasonsSwitch.isOn ? clean.smartCards.first { $0.card.id == cardID }.flatMap { entry in
            let ids = Set(entry.card.categoryIDs)
            return CleanCopy.afterCleaning(entry.card, categories: clean.categories.filter { ids.contains($0.id) }.map { CleanState.withoutGone($0, gone: clean.goneIDs) })
        } : nil
    }

    /// Why the shown items have no tick, and the paths core never offers beside them, once each: a note about items `Show N more` still
    /// hides waits until they show.
    func notes(expanded: Bool) -> [String] {
        var seen: Set<String> = []
        return shown(expanded: expanded).compactMap(\.note).filter { seen.insert($0).inserted }
    }

    /// The ten largest, or every item once `Show N more` was pressed.
    func shown(expanded: Bool) -> [Item] { expanded ? items : Array(items.prefix(Self.limit)) }

    /// `Show 38 more · 590 MB`: the items after the ten and what they hold on disk, `up to` when core gave one of them as at most; nil
    /// when the group has ten or fewer. It counts what the items hold, as each item's size does, not what the group's tick takes: an item
    /// left unticked, held or report only is in the list and in this figure (build line, "Items inside a Review row").
    var more: String? {
        let rest = items.dropFirst(Self.limit)
        guard !rest.isEmpty else { return nil }
        let bytes = rest.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
        let mark: CleanSizeMark = rest.contains(where: \.upperBound) ? .upTo : .exact
        return "Show \(rest.count) more · \(CleanFigure.amount(bytes, mark: mark))"
    }

    /// One item's tick, as the panel's (`CleanReviewPanelModel.toggle`): a row with no tick does nothing; ticks wait while a scan or a
    /// clean runs (`lockReason`), as the group's own tick does.
    static func toggle(_ item: Item, in clean: CleanState) {
        guard item.tickable, CleanReviewPanelModel.lockReason(clean) == nil else { return }
        clean.setTicks(of: [item.id], to: clean.selection.contains(item.id) ? [] : [item.id])
    }
}
