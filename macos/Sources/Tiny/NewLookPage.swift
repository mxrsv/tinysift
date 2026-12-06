import Foundation

/// A page of the new look (and Large Files): the page its screen draws in every build
/// since the 0.9.0 cut-over (DS90). Applications is a level of Storage (`AppState.screen` turns `.apps` into it); Network and Battery
/// are listed nowhere and have no page.
enum NewLookPage: String, CaseIterable, Sendable {
    case overview, memory, cpu, storage, largeFiles
    /// Browsers (task 08).
    case browsers
    /// Login Items (spec 2026-12-04-login-items-page), development builds only (`LoginItemsSwitch`).
    case loginItems
    /// Duplicates (spec 2026-12-04-duplicates-page), development builds only (`DuplicatesSwitch`).
    case duplicates

    /// The Memory page's name, in its title and the sidebar (spec section 2, `[I 3]`).
    static let memoryTitle = "Memory"
}

extension AppState.Screen {
    /// The new-look page that draws this screen; nil for a screen the new look leaves to its own view (spec section 9).
    var newLookPage: NewLookPage? {
        switch self {
        case .overview: .overview
        case .memory: .memory
        case .cpu: .cpu
        case .storage: .storage
        case .largeFiles: .largeFiles
        case .browsers: .browsers
        // A release build neither lists nor draws it (AC8).
        case .loginItems: LoginItemsSwitch.built ? .loginItems : nil
        // A release build neither lists nor draws it (spec Constraints).
        case .duplicates: DuplicatesSwitch.built ? .duplicates : nil
        case .apps, .network, .agents, .battery, .clean, .cachesLogs, .developer, .filesTrash, .smartClean, .projects: nil
        }
    }
}

extension AppState {
    /// The new-look page the window draws for `screen`, or nil for a screen with its own view. It never reads `statsRegions`.
    func newLookPage(for screen: Screen) -> NewLookPage? { screen.newLookPage }
}
