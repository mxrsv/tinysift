import Foundation

// UR-M1: `Always keep…` on a row of Smart Clean's Review panel. The dialog it opens is the existing `Always keep this path?`
// (`CleanProtectionPanel`); the page hosts it (`SmartCleanRefreshPage`) and hands the rows the way to open it through the environment, so
// a panel drawn where nothing hosts the dialog offers nothing.
//
// Public API
//   CleanReviewKeepOffer   what a row offers: nothing, the action, or the action turned off with the app's own reason
//   CleanReviewKeep        a row's offer with the closure that opens the dialog
//   EnvironmentValues.openKeepPath   (CleanReviewPanelRows.swift) how a row asks the host to open the dialog for a candidate

/// What a row offers for `Always keep…`. Nothing when the item cannot be kept at all (Rust offers no scope: a link or a special file) or
/// is kept already (its fact says `Kept`); the action turned off, with the reason, while a scan or another action holds the rules.
enum CleanReviewKeepOffer: Equatable {
    case none
    case available
    case blocked(String)

    /// The old review row's rule (`CleanReviewRow.keepControl`): the control shows where Rust offers a scope, and is off while
    /// `canKeep` is false. `reason` is the app's own words for why.
    static func of(hasScope: Bool, isKept: Bool, canKeep: Bool, reason: String) -> Self {
        guard hasScope, !isKept else { return .none }
        return canKeep ? .available : .blocked(reason)
    }

    @MainActor static func of(candidate id: String, in clean: CleanState) -> Self {
        let protection = clean.protection
        return of(hasScope: protection.keepScope(for: id) != nil, isKept: protection.isKept(id), canKeep: clean.canKeep(id),
                  reason: clean.scanElsewhere() ?? protection.blockedReason ?? ActionCopy.busy.text)
    }
}

struct CleanReviewKeep {
    let offer: CleanReviewKeepOffer
    let open: () -> Void

    var enabled: Bool { offer == .available }

    /// The row's keep, or nil when the row offers none (nothing hosts the dialog, or the item cannot be kept).
    @MainActor static func make(candidate id: String, in clean: CleanState, open: (@MainActor (String) -> Void)?) -> CleanReviewKeep? {
        guard let open else { return nil }
        let offer = CleanReviewKeepOffer.of(candidate: id, in: clean)
        return offer == .none ? nil : CleanReviewKeep(offer: offer) { open(id) }
    }
}
