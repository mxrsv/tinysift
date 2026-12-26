import Foundation

// The main window's two pages: the board and Settings (spec 2026-12-13-widget-board, D280). A logic type: no view.
//
// Public API
//   SettingsTabSwitch                       the feature's switch
//   MainWindowTab                           the tabs, in the order the top bar draws them
//   AppState.settingsShowing                Settings is on screen in the main window
//   AppState.showSettings(_:window:)        the one way to Settings: the tab, or its own window with the switch off
//   AppState.showBoard()                    the board, for whatever opens something on it
//   AppState.mainWindowClosed()             the next open starts on the board

/// Whether Settings is a tab of the main window instead of a window of its own: on in development and canary builds, where the Develop
/// menu turns it off and on; off in a release until the owner says it is on. Checks set `override`.
enum SettingsTabSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.settingsTab) }
}

enum MainWindowTab: String, CaseIterable {
    case board = "Board", settings = "Settings"
}

extension AppState {
    /// With the switch turned off while Settings shows, the board is back at once.
    var settingsShowing: Bool { SettingsTabSwitch.isOn && mainTab == .settings }

    /// Opens Settings on `section`, or where it was left; `window` opens its own window while the switch is off. What the board had open
    /// stays for the way back: its sheet and that sheet's trail. Search and the first-scan question close, since both would stand over Settings.
    func showSettings(_ section: SettingsSection? = nil, window: () -> Void) {
        if let section { SettingsRoute.shared.section = section }
        guard SettingsTabSwitch.isOn else {
            window()
            return
        }
        statsSearchOpen = false
        boardScanAsking = false
        boardPopoverAsked = nil
        mainTab = .settings
    }

    /// A permission guide opened from Settings goes with it: the view that presents it is gone, and it would open again by itself on the
    /// next visit.
    func showBoard() {
        if mainTab == .settings { permissions.dismiss(in: .settings) }
        mainTab = .board
    }

    /// A closed window opens again as a new one would: on the board, and Settings on its first section.
    func mainWindowClosed() {
        showBoard()
        SettingsRoute.shared.section = nil
        SettingsRoute.shared.last = .initial
    }
}
