import SwiftUI
import TinyEngine

/// What the popover can ask of the app. Each only asks: `open` shows a window page, `reviewCleanup` opens Smart Clean without scanning,
/// and nothing here changes a file.
struct PopoverActions {
    /// A card: its page in the window.
    var open: (PopoverPage) -> Void = { _ in }
    /// A process row, or a search result's Details: the window on CPU, with the app's row chosen.
    var openApp: (String) -> Void = { _ in }
    /// `Open TinySift`: the window as it was left.
    var openWindow: () -> Void = {}
    var reviewCleanup: () -> Void = {}
    /// A search result's `Quit <app>` (UG-PO8): the window's confirmation first, nothing sent before it.
    var quitApp: (AppGroup) -> Void = { _ in }
    /// The footer's Settings button (UR-P1): the popover has no scene environment, so the app opens Settings for it.
    var openSettings: () -> Void = {}
}

/// The popover behind the status item, drawn from the app's live state (`PopoverFrame`).
struct MenuBarPopover: View {
    let state: AppState
    let recorder: MachineRecorder
    let actions: PopoverActions
    /// The screen the popover opens on and the rows it had then: the frame's height (FU70).
    let placement: PopoverPlacement
    /// The search field's text (QS-U03): every open starts without any.
    @State private var search = ""
    /// Clicks on a result's row, which take the keyboard focus: the frame gives it back to the field.
    @State private var searchFocus = 0

    var body: some View {
        Group {
            if state.popoverOpen {
                let readings = PopoverReadings(state: state, recorder: recorder)
                PopoverFrame(readings: readings, search: $search, searchFocus: searchFocus, actions: actions, height: placement.height) {
                    // A result's row acts as a process row does: Details opens CPU on the app, Quit is the popover's own.
                    PopoverSearchPage(query: search, readings: readings, open: { actions.openApp($0.id) }, clear: { search = "" },
                                      picked: { searchFocus &+= 1 }) {
                        PopoverLiveActions(pick: $0, state: state, actions: actions)
                    }
                    .overlay {
                        PopoverResultLine(banner: state.popoverQuit?.banner(state.actions, visit: state.popoverVisit)) { state.actions.dismissNotice() }
                    }
                }
            }
        }
        .onChange(of: state.popoverOpen) { _, open in
            if open, !search.isEmpty { search = "" }
        }
        .lookMaterialRoot(state.settings)
    }
}
