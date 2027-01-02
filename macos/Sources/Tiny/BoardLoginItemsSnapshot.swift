#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The board's Login Items sheet scenes (spec 2026-12-13-widget-board, track B, D201, D242 to D248; no render, D201) over the `board`
/// scene's board, through a real `LoginItemsState` on `LoginItemsFixture`: invented items, nothing is read from this Mac and nothing is
/// switched (`DisplayLoginItemsEngine`). Each is a render, not the running app.
/// `board-login-items`: the page mock's 24 items, read 2 minutes ago, `In the background` folded after ten. `board-login-items-undo`
/// (D246): AltTab just turned off, the result line with Undo and no ×. `board-login-items-pending`: Shottr's switch pressed, its change
/// still running. `board-login-items-locked`: a press on a daemon's locked switch, the line with Open Login Items and a ×.
/// `board-login-items-reading`: the first read. `board-login-items-empty`: nothing starts on its own. `board-login-items-failed`: a first
/// read that failed, with Try Again. `board-login-items-worst`: 80 items with long names and labels, TinySift's own item, at the window's
/// minimum width, both groups opened past ten. `board-login-items-left`: three startup files of removed apps first in the list, two ticked.
extension Main {
    static let boardLoginItemsScenes: Set<SnapshotScene> = [.boardLoginItems, .boardLoginItemsUndo, .boardLoginItemsPending,
                                                            .boardLoginItemsLocked, .boardLoginItemsReading, .boardLoginItemsEmpty,
                                                            .boardLoginItemsFailed, .boardLoginItemsWorst, .boardLoginItemsLeft]

    /// Tall enough that the worst case's first group and the second's start are on the picture.
    static let boardLoginItemsTall: CGFloat = 1500

    @MainActor static func renderBoardLoginItems(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let items: [FfiLoginItem] = switch scene {
        case .boardLoginItemsEmpty: []
        case .boardLoginItemsWorst: LoginItemsFixture.worst
        case .boardLoginItemsLeft: LoginItemsFixture.leftBehind
        default: LoginItemsFixture.typical
        }
        let engine = DisplayLoginItemsEngine(items: items, stallsRead: scene == .boardLoginItemsReading, failsRead: scene == .boardLoginItemsFailed,
                                             stallsChange: scene == .boardLoginItemsPending)
        let state = AppState(loginItemsEngine: engine, markerDirectory: markers, cleanDefaults: cleanDefaults)
        let login = state.loginItems
        login.openSystemSettings = {}
        if scene == .boardLoginItemsWorst { login.ownItem = LaunchAtLogin(item: LoginItemsFixture.OwnItem()) }
        let read = login.refresh()
        if scene != .boardLoginItemsReading { await read?.value }
        var change: Task<Void, Never>?
        switch scene {
        case .boardLoginItemsUndo: await login.toggle("gui:/Users/fixture/Library/LaunchAgents/com.lwouis.alt-tab-macos.plist")?.value
        case .boardLoginItemsPending: change = login.toggle("login:/Applications/Shottr.app")
        case .boardLoginItemsLocked: login.toggle("system:/Library/LaunchDaemons/com.google.keystone.daemon.plist")
        case .boardLoginItemsLeft: for row in login.startupRows.prefix(2) { login.toggleStartupTick(row.id) }
        default: break
        }
        let worst = scene == .boardLoginItemsWorst
        let size = worst ? NSSize(width: WindowLayout.minimumWidth, height: Self.boardLoginItemsTall)
            : NSSize(width: BoardLayout.defaultWindow.width, height: BoardLayout.defaultWindow.height)
        try await renderInTitledWindow(
            BoardView(content: BoardFixture.busy(), openSearch: {})
                .overlay {
                    BoardSheetFrame(close: {}) {
                        BoardLoginItemsSheetView(items: login, now: (login.readAt ?? Date()).addingTimeInterval(125), opened: worst ? [.openAtLogin, .background] : [])
                    }
                }
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
            size: size, to: url, pageScrolls: true)
        change?.cancel()
        read?.cancel()
        print("Rendered \(scene.rawValue) (\(login.rows.count) items, \(login.page.on) on, notice \(login.notice?.text ?? "none")) to \(url.path)")
    }
}
#endif
