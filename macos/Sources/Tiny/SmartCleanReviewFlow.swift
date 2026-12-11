import Foundation

/// Which card Smart Clean's Review panel shows and what closes it. Logic only:
/// `CleanFlowScreen` keeps the asked card, `SmartCleanScreen` draws the panel for `shown(...)`, and the round button's Clean runs with
/// `hooks(...)`. The panel never runs a Clean itself.
enum SmartCleanReviewFlow {
    /// The card the panel shows now. Review on another card shows that card. None while a run goes (RP13), while the cards are not on
    /// screen (a full scan's sphere), or once the card has left the groups found (a run emptied it: it is then listed as cleaned and opens nothing). A scan that keeps the cards keeps the
    /// panel, its ticks locked (RP12).
    static func shown(_ cardID: String?, drawn: SmartCleanMode, phase: CleanState.Phase, cards: [SmartCleanCard]) -> String? {
        guard let cardID, drawn == .results, phase != .executing, cards.contains(where: { $0.id == cardID }) else { return nil }
        return cardID
    }

    /// The round button's Clean while the panel may be open: confirming closes it as the run starts; Cancel keeps the panel and the ticks.
    static func hooks(close: @escaping @MainActor () -> Void) -> CleanRowsHooks {
        CleanRowsHooks(cleanConfirmed: { _ in close() })
    }
}
