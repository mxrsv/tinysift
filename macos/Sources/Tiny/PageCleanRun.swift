import Foundation

// The floating notice while a page's own Clean runs (Projects, Browsers): how far the Clean is and a Stop, as Large Files and
// Duplicates draw their moves. Before it, the two pages said only `Cleaning…` on the button, with no count and no way to stop.
// Logic only, no SwiftUI.
//
// Public API
//   PageCleanRunNotice.of(clean:cleaning:stopping:after:)   the notice for a page's Clean, nil while none runs

struct PageCleanRunNotice: Equatable {
    static let stop = "Stop"
    static let stopping = "Stopping…"
    /// Why Stop is off while a part after Clean's run goes: it is short and ends on its own.
    static let endsOnItsOwn = "This part ends on its own."

    /// `Cleaning… 3 of 12`, `Waiting for authentication…`, or the later part's own words.
    let title: String
    /// The Stop button's title: `Stop`, then `Stopping…` once pressed.
    let stopTitle: String
    let canStop: Bool
    /// Why Stop is off; nil while it can act.
    let stopHelp: String?

    /// `cleaning`: the page's Clean is under way, from the confirmation until its last part has ended. `stopping`: Stop was pressed.
    /// `after`: the words of the part that runs once Clean's run has ended (moving worktrees, clearing cookies and history), nil when
    /// none does.
    @MainActor static func of(clean: CleanState, cleaning: Bool, stopping: Bool, after: String?) -> PageCleanRunNotice? {
        guard cleaning else { return nil }
        guard clean.phase == .executing else {
            // Clean's run has ended (or never ran) and the part after it goes: nothing left for Stop to end.
            return PageCleanRunNotice(title: after ?? CleanCopy.cleaning, stopTitle: stop, canStop: false, stopHelp: endsOnItsOwn)
        }
        if clean.waitingForAuthentication {
            return PageCleanRunNotice(title: CleanCopy.waitingForAuthentication, stopTitle: stop, canStop: false,
                                      stopHelp: CleanCopy.authenticationNote)
        }
        let count = clean.progress.flatMap { update in update.total.map { "\(update.completed) of \($0)" } }
        return PageCleanRunNotice(title: count.map { "\(CleanCopy.cleaning) \($0)" } ?? CleanCopy.cleaning,
                                  stopTitle: stopping ? Self.stopping : stop, canStop: !stopping, stopHelp: nil)
    }
}
