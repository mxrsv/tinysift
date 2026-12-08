import SwiftUI

// The Overview dashboard's Smart Clean card host and the Disk map's clock. They live apart from the `Look*` files because `test-native.sh`
// forbids a periodic `TimelineView` there (a per-frame loop re-evaluated whole pages); these tick once a minute and only for the kept
// result's age and its seven-day staleness.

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

/// The Disk map with a minute's clock: after a relaunch its head says how old the kept map is, and past seven days it turns to the preview
/// (spec D16, D17).
struct LookOverviewDiskMapClock: View {
    let state: AppState
    var mapHeight: CGFloat = LookOverviewDiskMap.twoColumnHeight

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            LookOverviewDiskMapHost(state: state, mapHeight: mapHeight, now: timeline.date)
        }
    }
}

/// One Clean list with the same minute's clock: past seven days the kept cards give way to names without figures (D16).
struct LookOverviewCleanListClock: View {
    let state: AppState
    let kind: OverviewCleanLists.Kind

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            LookOverviewCleanListHost(state: state, kind: kind, now: timeline.date)
        }
    }
}
