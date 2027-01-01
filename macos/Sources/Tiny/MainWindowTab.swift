import Foundation

// The main window's two pages: the board and Settings (spec 2026-12-13-widget-board, D282). The board's own pages
// are `BoardPage`'s (D310). A logic type: no view.
//
// Public API
//   MainWindowTab                           the tabs, in the order the top bar draws them
//   AppState.settingsShowing                Settings is on screen in the main window
//   AppState.showSettings(_:)               the one way to Settings
//   AppState.showBoard()                    the board, for whatever opens something on it
//   AppState.mainWindowClosed()             the next open starts on the board

enum MainWindowTab: String, CaseIterable {
    case board = "Board", settings = "Settings"
}

extension AppState {
    var settingsShowing: Bool { mainTab == .settings }

    /// Opens Settings on `section`, or where it was left. What the board had open stays for the way back: its sheet and that
    /// sheet's trail. Search closes, since it would stand over Settings.
    func showSettings(_ section: SettingsSection? = nil) {
        if let section { SettingsRoute.shared.section = section }
        statsSearchOpen = false
        boardPopoverAsked = nil
        mainTab = .settings
    }

    /// A permission guide opened from Settings goes with it: the view that presents it is gone, and it would open again by itself on the
    /// next visit.
    func showBoard() {
        if mainTab == .settings { permissions.dismiss(in: .settings) }
        mainTab = .board
        boardReturned()
    }

    /// A closed window opens again as a new one would: on the board, and Settings on its first section.
    func mainWindowClosed() {
        boardPage = .clean
        closeSearch()
        showBoard()
        SettingsRoute.shared.section = nil
        SettingsRoute.shared.row = nil
        SettingsRoute.shared.last = .initial
    }
}
