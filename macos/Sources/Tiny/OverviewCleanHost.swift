import SwiftUI

// The Overview dashboard's Smart Clean card host. It lives apart from the `Look*` files because `test-native.sh` forbids a periodic
// `TimelineView` there (a per-frame loop re-evaluated whole pages); this one ticks once a minute and only for the card's age and staleness.

/// Smart Clean's lead: reads Smart Clean's state only; its button scans or opens Smart Clean.
struct LookOverviewCleanHost: View {
    let state: AppState
    var height: CGFloat?
    var minHeight: CGFloat?

    var body: some View {
        // The head's age and the seven-day staleness read the clock: a minute's tick redraws them without a Clean change.
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let clean = state.clean
            let card = OverviewCleanCard.make(OverviewCleanCard.input(from: clean, now: timeline.date))
            LookOverviewCleanCard(card: card, clean: clean, height: height, minHeight: minHeight) {
                switch card.button {
                case .clean: state.openCleanReview()
                case .scan, .scanAgain: state.scanSmartCleanFromOverview()
                case .pending: break
                }
            }
        }
    }
}
