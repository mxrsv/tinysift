import Foundation

// The widget board's place in the window (spec 2026-12-13-widget-board, build step 2). While `WidgetBoardSwitch` is on, the board is the
// window's home: it stands where Overview stood, so every way into Overview (the sidebar's row, the stranded-screen guard) comes back to
// it. A tile opens the page its feature has today by the app's own routes, and the window shows the sidebar window at that page, with
// Back to Board beside the sidebar button; Search, a notification and the menu bar reach their pages the same way.
//
// Why the sidebar window and not a sheet: the pages draw their own toolbar under the window's buttons, present their confirmations and
// the Full Disk Access question on the main window (`ConfirmDialog.hostWindow`, `permissionSheet`), and float their toasts over the
// window; inside a sheet those would stack sheet on sheet or wait for the sheet to close. Until each sheet is designed (D20), the page
// in its own window is the one that works as it does today.
//
// Public API
//   AppState.boardShows          the window draws the board: the switch is on and the window is at home
//   AppState.open(_:)            a tile's click: the page for its feature, by the route the app already has; never a clean
//   AppState.backToBoard()       Back to Board: home again

extension AppState {
    /// The window draws the board: the switch is on and no page is open over it.
    var boardShows: Bool { WidgetBoardSwitch.isOn && screen == .overview }

    /// Opens what a tile names. Smart Clean's results and a group open Review without ticking anything; `Scan this Mac` opens Smart Clean
    /// and starts its scan as that page's own button does, Full Disk Access question included.
    func open(_ destination: BoardDestination) {
        switch destination {
        case .smartClean: openCleanReview()
        case .scanSmartClean: findSpaceToClean()
        case .cleanGroup(let id): openCleanReview(card: id)
        case .largeFiles: openLargeFiles()
        case .duplicates: screen = .duplicates
        case .projects: screen = .projects
        case .docker: screen = .docker
        case .browsers: screen = .browsers
        case .applications: screen = .apps
        case .loginItems: screen = .loginItems
        case .agents: screen = .agents
        case .storage: screen = .storage
        }
    }

    /// Back to Board: the window's home again.
    func backToBoard() { screen = .overview }
}
