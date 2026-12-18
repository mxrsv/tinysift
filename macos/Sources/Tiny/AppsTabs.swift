import SwiftUI

/// The three views of the Apps screen (A1).
enum AppsTab: CaseIterable {
    case installed, getApps, updates, leftovers

    /// The tabs the control offers. Get apps is hidden while its rows show letter placeholders instead of the apps' icons
    /// (2026-10-28); its views and snapshot scenes stay so it can come back by adding it here. Leftovers is hidden until it is
    /// wanted (2026-11-08); same way back.
    static let shown: [AppsTab] = [.installed, .updates]

    var symbol: String {
        switch self {
        case .installed: "checkmark.square"
        case .getApps: "arrow.down.to.line"
        case .updates: "arrow.up.circle"
        case .leftovers: "folder.badge.questionmark"
        }
    }
}
