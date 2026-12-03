import SwiftUI

/// The toolbar's Refresh on CPU and Memory (UR-C4): reads the process list again at once. ⌘R is its unseen button; the list's age is the
/// tooltip, never a line on the page. One block for both drawings of the page (look v2's lane page and the released header).
struct LookRefreshButton: View {
    let state: AppState
    /// The toolbar's controls are `LookToolbarLayout.control`.
    var height = LookToolbarLayout.control

    var body: some View {
        LookIconButton(symbol: "arrow.clockwise", label: "Refresh", boxed: true, height: height) { state.requestRefresh() }
            .help(LookProcessTableWords.refreshTip(sampledAt: state.sampledAt, now: Date()))
            .background { LookShortcutButton(title: "Refresh", key: KeyboardShortcut("r", modifiers: .command)) { state.requestRefresh() } }
    }
}
