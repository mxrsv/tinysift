import Foundation

/// What Smart Clean's buttons ask of the app. The integrator wires Review, the confirmation and Done: the page never runs a cleanup
/// itself (CS4), it hands the scope over.
struct SmartCleanActions {
    var scan: () -> Void = {}
    var stop: () -> Void = {}
    /// A row's `›`: the Review modal on that card (RM3; the panel of RP1 on the board).
    var review: (String) -> Void = { _ in }
    /// Closes the Review modal (×, Esc, a click on the scrim, `Done`).
    var closeReview: () -> Void = {}
    /// A group's own page, opened by its click in place of Review (B7, `SmartCleanRowPage`).
    var openPage: (AppState.Screen) -> Void = { _ in }
    /// The round button reading Clean: the selection (SL7) with the figure it names.
    var cleanRoundButton: (CleanRemoval) -> Void = { _ in }
    /// A click or Space on a card: select or clear it (SL6).
    var toggle: (SmartCleanCard) -> Void = { _ in }
    /// The manual section's actions (MN1). Scenes and checks leave them empty, so nothing reaches the pasteboard, the App Store or Finder.
    var open: (URL) -> Void = { _ in }
    var copy: (String) -> Void = { _ in }
}
