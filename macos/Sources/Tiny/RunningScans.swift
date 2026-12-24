import Foundation

/// A read-only scan that holds one of core's scan slots. Scans of different features run together; while any of them runs,
/// no write starts (PR8, PR10). Its progress shows on its sidebar row (status-display SR1).
enum RunningScan: Hashable, CaseIterable {
    case clean, projects, storage, largeFiles, appList, caskList, browsers, duplicates, docker, leftovers

    /// What a control that starts a write says while this scan holds it up (PR10).
    var holdsUp: String {
        switch self {
        case .clean: "Clean is scanning"
        case .projects: "Projects is scanning"
        case .storage: "Storage is scanning"
        case .largeFiles: "Large Files is scanning"
        case .appList: "The app list is loading"
        case .caskList: "Homebrew’s lists are loading"
        case .browsers: "Browsers is scanning"
        case .duplicates: "Duplicates is scanning"
        case .docker: "Docker is scanning"
        case .leftovers: "Leftovers is scanning"
        }
    }

    /// What a Scan held up by a write elsewhere says, from that write's name ("Clean", "the uninstall", "Homebrew").
    static func waitFor(_ write: String) -> String { "Wait for \(write) to finish." }
}
