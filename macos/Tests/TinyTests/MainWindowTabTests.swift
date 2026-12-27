import Foundation
import TinyEngine

/// Settings as the main window's second tab (spec 2026-12-13-widget-board, D282): what the board keeps, and the way back.
@MainActor enum MainWindowTabTests {
    static func run() throws {
        defer {
            SettingsRoute.shared.section = nil
            SettingsRoute.shared.last = .initial
        }
        try theTabKeepsTheBoardsSheet()
        try aClosedWindowStartsOnTheBoard()
        print("PASS: 2 Settings tab checks (the tab keeps the open sheet and closes what would stand over it; a closed window starts on the board)")
    }

    private static func theTabKeepsTheBoardsSheet() throws {
        let (state, cleanup) = make()
        defer { cleanup() }
        state.boardSheet = .agents
        state.statsSearchOpen = true
        state.boardScanAsking = true
        state.showSettings(.agents)
        try check(state.settingsShowing && SettingsRoute.shared.section == .agents, "the main window shows Settings on the asked section")
        try check(state.boardSheet?.kind == .agents, "the open sheet waits on the board")
        try check(!state.statsSearchOpen && !state.boardScanAsking, "Search and the first-scan question close")
        state.showBoard()
        try check(!state.settingsShowing && state.boardSheet?.kind == .agents, "back on the board, the sheet is still open")
    }

    private static func aClosedWindowStartsOnTheBoard() throws {
        let (state, cleanup) = make()
        defer { cleanup() }
        state.showSettings(.clean)
        state.permissions.showGuide(.fullDiskAccess, host: .settings)
        SettingsRoute.shared.last = .clean
        state.mainWindowClosed()
        try check(!state.settingsShowing && SettingsRoute.shared.section == nil && SettingsRoute.shared.last == .initial,
                  "the next open is the board, and Settings' first section")
        try check(state.permissions.sheet == nil, "a guide opened from Settings goes with it")
    }

    private static func make() -> (AppState, () -> Void) {
        let name = "tinysift-window-tab-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        return (AppState(cleanEngine: FakeCleanEngine(), markerDirectory: directory, cleanDefaults: defaults), {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        })
    }
}
