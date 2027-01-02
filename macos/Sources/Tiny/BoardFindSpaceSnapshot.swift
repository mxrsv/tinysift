#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// Find space (spec 2026-12-13-widget-board, D377) on invented files: nothing is scanned and no file is read. Each is a render, not the running
/// app. `board-find-space`: Smart Clean's ticks fill the bar part of the way. `-finding`: the scan. `-reached`: picks past the goal, whose line
/// stands inside the bar. `-short`: everything found stays under the goal, at the window's minimum width. `-done`: what was freed and what waits in
/// the Trash. `-continue`: the board after the sheet was closed.
extension Main {
    static let boardFindSpaceScenes: Set<SnapshotScene> = [
        .boardFindSpace, .boardFindSpaceFinding, .boardFindSpaceReached, .boardFindSpaceShort, .boardFindSpaceDone, .boardFindSpaceContinue,
    ]

    @MainActor static func renderBoardFindSpace(_ scene: SnapshotScene, to url: URL) async throws {
        let goal: UInt64 = scene == .boardFindSpaceShort ? 200_000_000_000 : 50_000_000_000
        let picked: Set<String> = scene == .boardFindSpaceReached ? ["film", "xcode", "copies"] : []
        let content: FindSpaceSheet.Content = switch scene {
        case .boardFindSpaceFinding: .finding("Large files")
        case .boardFindSpaceDone: .done(FindSpaceResult(freed: 15_200_000_000, trashed: 38_600_000_000))
        default: .picking
        }
        let items = findSpaceItems(picked: picked).prefix(scene == .boardFindSpaceFinding ? 3 : .max)
        let sheet = FindSpaceSheet(goal: goal, items: Array(items), content: content)
        let size = scene == .boardFindSpaceShort ? NSSize(width: WindowLayout.minimumWidth, height: BoardLayout.height(rows: 4))
            : NSSize(width: BoardLayout.defaultWindow.width, height: BoardLayout.defaultWindow.height)
        let waits = scene == .boardFindSpaceContinue
        let shown = BoardView(content: BoardFixture.busy(), openSearch: {}, lead: waits ? AnyView(BoardFindSpaceContinue(sheet: sheet, putAway: {})) : nil)
            .overlay {
                if !waits { BoardSheetFrame(close: {}) { BoardFindSpaceSheetView(sheet: sheet) } }
            }
        try await renderInTitledWindow(shown.ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark), size: size, to: url,
                                       pageScrolls: content == .picking && !waits)
        print("Rendered \(scene.rawValue) on fixed figures to \(url.path)")
    }

    private static func findSpaceItems(picked: Set<String>) -> [FindSpaceItem] {
        func group(_ id: String, _ name: String, _ bytes: UInt64) -> FindSpaceItem {
            FindSpaceItem(id: id, source: .group(id), name: name, caption: "", bytes: bytes, isSafe: true, isPicked: true, symbol: SmartCleanGroupSymbol.of(id))
        }
        func file(_ id: String, _ path: String, _ caption: String, _ bytes: UInt64) -> FindSpaceItem {
            FindSpaceItem(id: id, source: .file(id: id), name: (path as NSString).lastPathComponent, caption: caption, bytes: bytes,
                          isPicked: picked.contains(id), path: path)
        }
        return [
            group("user-caches", "App Caches", 8_400_000_000), group("pkg", "Downloaded packages", 4_600_000_000),
            group("browser-caches", "Browser Caches", 2_200_000_000),
            file("film", "/Users/me/Movies/Trip to Da Lat.mov", "Not changed for 8 months", 21_400_000_000),
            file("xcode", "/Users/me/Downloads/Xcode_27.xip", "Already unpacked", 12_100_000_000),
            file("copies", "/Users/me/Documents/Photos backup.zip", "An extra copy, one stays", 5_100_000_000),
            file("disk", "/Users/me/Virtual Machines/Windows 11.img", "Not changed for a year", 48_000_000_000),
            file("talk", "/Users/me/Movies/Talk recording.mp4", "Not changed for 3 months", 3_900_000_000),
        ]
    }
}
#endif
