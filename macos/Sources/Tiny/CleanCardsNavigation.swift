import Foundation
import Observation

/// Where each card screen is open: its cards, one group, or one category (CD5).
/// Choosing a screen only reads this; it never scans (NV2). The app keeps one instance, so a screen reopens where it was left.
@MainActor @Observable
final class CleanCardsNavigation {
    enum Location: Equatable {
        case cards
        /// A card with several categories, by the card's id.
        case group(String)
        /// One category's items; `group` is the card it was opened from, nil for a card of one category.
        case category(id: String, group: String?)
    }

    private(set) var locations: [CleanCatalog.Screen: Location] = [:]
    /// The card order shown when the last scan began, so the cards do not move while it runs (CD1).
    private(set) var shownOrder: [CleanCatalog.Screen: [String]] = [:]

    func location(of screen: CleanCatalog.Screen) -> Location { locations[screen] ?? .cards }

    /// A group opens only from a card that has several categories and sits on that screen.
    func openGroup(_ cardID: String, on screen: CleanCatalog.Screen) {
        guard let card = Self.card(cardID, on: screen), card.isGroup else { return }
        locations[screen] = .group(cardID)
    }

    func rememberOrder(_ ids: [String], of screen: CleanCatalog.Screen) { shownOrder[screen] = ids }

    nonisolated static func card(_ id: String, on screen: CleanCatalog.Screen) -> CleanCatalog.Card? {
        CleanCatalog.cards[screen]?.first { $0.id == id }
    }

    /// The categories the clean button speaks for at `location` (CS2): the whole screen, that group, or that category.
    nonisolated static func scope(of location: Location, on screen: CleanCatalog.Screen) -> Set<String> {
        switch location {
        case .cards: Set((CleanCatalog.cards[screen] ?? []).flatMap(\.categoryIDs))
        case .group(let id): Set(card(id, on: screen)?.categoryIDs ?? [])
        case .category(let id, _): [id]
        }
    }
}
