#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The Login Items page (spec 2026-12-04-login-items-page, AC6) in the real window, over `LoginItemsFixture` (nothing is read from this
/// Mac and nothing is switched), at 1180 × 760, dark, so a render can sit beside the mock's shots. Each is a render, not the running app;
/// each also renders at the 740 × 600 minimum with `-1024`.
///
/// `login-items`: the mock's 24 items, read (`final-top.png`). `-pending`: Shottr's switch pressed, its change still running (`pending`).
/// `-undo`: BetterDisplay turned off, the notice with Undo (`undo`). `-empty`: nothing starts on its own (`empty`). `-worst`: 80 items,
/// long names and labels, many owners, several gone or unknown, TinySift's own item (`worst-1024`). `-reading`: the first read.
extension Main {
    static let lookLoginItemsScenes: Set<SnapshotScene> = [.loginItems, .loginItemsPending, .loginItemsUndo, .loginItemsEmpty,
                                                           .loginItemsWorst, .loginItemsReading]

    @MainActor static func renderLookLoginItems(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let items: [FfiLoginItem] = switch scene {
        case .loginItemsEmpty: []
        case .loginItemsWorst: LoginItemsFixture.worst
        default: LoginItemsFixture.typical
        }
        let engine = DisplayLoginItemsEngine(items: items, stallsRead: scene == .loginItemsReading, stallsChange: scene == .loginItemsPending)
        let state = AppState(loginItemsEngine: engine, markerDirectory: markers, cleanDefaults: cleanDefaults)
        state.screen = .loginItems
        state.sidebarWidth = AppState.clampSidebar(204)
        let page = state.loginItems
        page.openSystemSettings = {}
        if scene == .loginItemsWorst { page.ownItem = LaunchAtLogin(item: LoginItemsFixture.OwnItem()) }
        let read = page.refresh()
        if scene != .loginItemsReading { await read?.value }
        var change: Task<Void, Never>?
        switch scene {
        case .loginItemsPending:
            change = page.toggle("login:/Applications/Shottr.app")
        case .loginItemsUndo:
            await page.toggle("login:/Applications/BetterDisplay.app")?.value
        default: break
        }
        do {
            try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false), size: snapshotWindow(NSSize(width: 1180, height: 760)),
                                           to: url)
        } catch NewLookRealFixture.Failure.scrolls {
            print("The page scrolls as a whole, as the mock's")
        }
        change?.cancel()
        read?.cancel()
        print("Rendered \(scene.rawValue) on the fixture login items to \(url.path)")
    }
}
#endif
