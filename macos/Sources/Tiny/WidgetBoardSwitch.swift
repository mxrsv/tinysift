import Foundation

/// The widget board's switch (spec 2026-12-13-widget-board, D7): the main window draws the board in development and canary
/// builds only (`TINY_SNAPSHOTS`, `TINY_UNRELEASED`) until the maintainer turns it on for release; a distribution build keeps the sidebar window. Checks and scenes
/// set `override`.
enum WidgetBoardSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? built }

    private static var built: Bool {
        #if TINY_SNAPSHOTS || TINY_UNRELEASED
        // A development or canary build can still open the sidebar window: `defaults write <bundle id> TinyDevSidebarWindow -bool true`.
        !UserDefaults.standard.bool(forKey: sidebarWindowKey)
        #else
        false
        #endif
    }

    /// The development-only default that keeps the sidebar window while the board is being built.
    static let sidebarWindowKey = "TinyDevSidebarWindow"
}
