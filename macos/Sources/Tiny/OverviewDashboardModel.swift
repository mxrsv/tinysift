
import Foundation

// MARK: The two lists

/// `Caches and tools` and `Your files` (D15): Smart Clean's categories, each found size with its ticked part in blue. Caches and tools
/// hold the cards of the Caches & Logs and Developer families; Your files holds Files & Trash, of which a scan ticks only device updates. The route of a ticked
/// item depends on the preview and the Rebuilt setting, so the split is by family, never by route.
enum OverviewCleanLists {
    enum Kind: Equatable {
        case tools, files

        var title: String { self == .tools ? "Caches and tools" : "Your files" }
        /// Rows drawn before `N more` (the mock's counts).
        var rowLimit: Int { self == .tools ? 5 : 4 }

        init(family: CleanCatalog.Screen) { self = family == .filesTrash ? .files : .tools }
    }

    enum Phase: Equatable {
        case never, scanning, results

        init(_ mode: SmartCleanMode) {
            switch mode {
            case .idle: self = .never
            case .scanning: self = .scanning
            case .results: self = .results
            }
        }
    }

    /// One Smart Clean card as the lists read it.
    struct Entry: Equatable {
        let id: String
        let name: String
        let family: CleanCatalog.Screen
    }

    struct Row: Equatable, Identifiable {
        enum Figure: Equatable {
            /// Never scanned: the name alone.
            case none
            /// A scan runs and has not read this place.
            case reading
            /// macOS refused the read.
            case noAccess
            /// The card's found figure; `ticked` of its bytes are in the round button's figure.
            case found(CleanFigure, bytes: UInt64, ticked: UInt64)
        }

        let id: String
        let name: String
        let figure: Figure
    }

    struct More: Equatable {
        let count: Int
        /// What the folded rows hold; nil when no figure is known.
        let bytes: UInt64?
    }

    struct List: Equatable {
        let kind: Kind
        let rows: [Row]
        let more: More?
        /// The head's total: the found bytes of the list's cards; nil until a scan ends.
        let total: CleanFigure?
        /// A scan ended and found nothing in this list.
        let isEmpty: Bool

        var title: String { kind.title }
    }

    /// `catalogue` is every Smart Clean card in the catalogue's order (`CleanState.smartCards`); `cards` the cards with something found,
    /// largest first (`SmartCleanCards.Layout.cards`); `refused` the ids of the cards macOS refused to read (`Layout.refused`, by id).
    static func make(phase: Phase, catalogue: [Entry], cards: [SmartCleanCard], refused: Set<String>) -> (tools: List, files: List) {
        (list(.tools, phase: phase, catalogue: catalogue, cards: cards, refused: refused),
         list(.files, phase: phase, catalogue: catalogue, cards: cards, refused: refused))
    }

    /// What Overview and the widget board read from `CleanState`: this session's cards or, after a relaunch, the kept last scan while fresh.
    @MainActor static func source(clean: CleanState, now: Date) -> (phase: Phase, catalogue: [Entry], cards: [SmartCleanCard], refused: Set<String>) {
        let layout = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
        let catalogue = clean.smartCards.map {
            Entry(id: $0.card.id, name: CleanCatalog.cardNames[$0.card.id] ?? $0.card.title, family: $0.family)
        }
        let refused = Set(catalogue.filter { layout.refused.contains($0.name) }.map(\.id))
        let resolved = source(mode: SmartCleanStatus.of(clean).mode, layout: layout, refused: refused, lastScan: clean.lastScan, catalogue: catalogue, now: now)
        return (resolved.phase, catalogue, resolved.cards, resolved.refused)
    }

    /// What the lists read (D17): this session's cards once it has scanned or while it scans; idle, the last scan's kept cards while they are
    /// fresh, drawn as results; else nothing found yet (never scanned, or older than `CleanLastScan.freshFor`). A kept card the catalogue no
    /// longer lists is dropped: it has no family.
    static func source(mode: SmartCleanMode, layout: SmartCleanCards.Layout, refused: Set<String>, lastScan: CleanLastScan?, catalogue: [Entry],
                       now: Date) -> (phase: Phase, cards: [SmartCleanCard], refused: Set<String>) {
        guard mode == .idle, let kept = lastScan?.freshCards(at: now) else { return (Phase(mode), layout.cards, refused) }
        let entries = Dictionary(catalogue.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let cards = kept.compactMap { saved in
            entries[saved.id].map { entry in
                let ticked = min(saved.ticked, saved.found)
                return SmartCleanCard(id: saved.id, name: entry.name, family: entry.family, categoryIDs: [],
                                      available: CleanFigure(bytes: saved.found, mark: saved.foundMark ?? .exact), availableBytes: saved.found,
                                      selected: CleanFigure(bytes: ticked), selectedBytes: ticked,
                                      mark: ticked == 0 ? .off : ticked >= saved.found ? .on : .mixed)
            }
        }
        return (.results, cards, [])
    }

    /// The largest found card's bytes across both lists: every row's bar is drawn on this one scale.
    static func scale(cards: [SmartCleanCard]) -> UInt64 { cards.map(\.availableBytes).max() ?? 0 }

    private static func list(_ kind: Kind, phase: Phase, catalogue: [Entry], cards: [SmartCleanCard], refused: Set<String>) -> List {
        let own = catalogue.filter { Kind(family: $0.family) == kind }
        guard phase == .results else {
            let figure: Row.Figure = phase == .scanning ? .reading : .none
            let rows = own.map { Row(id: $0.id, name: $0.name, figure: figure) }
            let shown = Array(rows.prefix(kind.rowLimit))
            let rest = rows.count - shown.count
            return List(kind: kind, rows: shown, more: rest > 0 ? More(count: rest, bytes: nil) : nil, total: nil, isEmpty: false)
        }
        let found = cards.filter { Kind(family: $0.family) == kind }
        let noAccess = own.filter { refused.contains($0.id) }.map { Row(id: $0.id, name: $0.name, figure: .noAccess) }
        // A no-access row always stays visible: the found rows give it room.
        let room = max(0, kind.rowLimit - noAccess.count)
        let rows = found.prefix(room).map { card in
            Row(id: card.id, name: card.name, figure: .found(card.available, bytes: card.availableBytes, ticked: min(card.selectedBytes, card.availableBytes)))
        } + noAccess
        let rest = found.dropFirst(room)
        let total = found.reduce(UInt64(0)) { $0.saturatingAdd($1.availableBytes) }
        let more = rest.isEmpty ? nil : More(count: rest.count, bytes: rest.reduce(UInt64(0)) { $0.saturatingAdd($1.availableBytes) })
        return List(kind: kind, rows: rows, more: more, total: CleanFigure(bytes: total, mark: mark(of: found)), isEmpty: found.isEmpty && noAccess.isEmpty)
    }

    /// A total is a floor when a card's figure is, a ceiling when one is.
    static func mark(of cards: [SmartCleanCard]) -> CleanSizeMark {
        CleanSizeMark.combined(cards.map(\.available.mark))
    }
}

