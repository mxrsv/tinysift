import Foundation

/// The status item's right-click menu (RC2), in order. A separator comes before an
/// item that starts a group. Each item only reaches an action the app already has; the controller wires them.
enum MenuBarMenuItem: CaseIterable, Equatable, Sendable {
    case openApp, smartClean, settings, openAtLogin, checkForUpdates, reportProblem, quit

    var title: String {
        switch self {
        case .openApp: "Open TinySift"
        case .smartClean: "Smart Clean…"
        case .settings: "Settings…"
        case .openAtLogin: "Open at Login"
        case .checkForUpdates: "Check for Updates…"
        case .reportProblem: "Report a Problem…"
        case .quit: "Quit TinySift"
        }
    }

    /// The command-key equivalent macOS users expect on these two; the rest have none.
    var keyEquivalent: String {
        switch self {
        case .settings: ","
        case .quit: "q"
        default: ""
        }
    }

    var startsGroup: Bool { self == .settings || self == .quit }

    /// `Check for Updates…` while an update waits (sidebar foot UF6): it opens the same Sparkle window.
    static func installTitle(_ version: String) -> String { "Install Update \(version)…" }
}
