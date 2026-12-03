import Foundation

/// A page of the new look (and Large Files): the page its screen draws in every build
/// since the 0.9.0 cut-over (DS90).
enum NewLookPage: String, CaseIterable, Sendable {
    case overview, memory, cpu, applications, storage, largeFiles
    /// Network: it takes the frame of the new-look pages (no screen header, its own margins and surface).
    case network
    /// Browsers (task 08).
    case browsers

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
        case .apps: .applications
        case .storage: .storage
        case .largeFiles: .largeFiles
        case .network: .network
        case .browsers: .browsers
        case .agents, .battery, .clean, .cachesLogs, .developer, .filesTrash, .smartClean: nil
        }
    }
}

extension AppState {
    /// The new-look page the window draws for `screen`, or nil for a screen with its own view. It never reads `statsRegions`.
    func newLookPage(for screen: Screen) -> NewLookPage? { screen.newLookPage }
}
