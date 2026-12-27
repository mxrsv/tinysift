#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// `Scan Everything` (spec 2026-12-13-widget-board, D285 to D288) over the `board` scene's board, from fixed figures: nothing is scanned. Each is a
/// render, not the running app. `board-everything-scanning`: two tools done, Large Files running. `board-everything`: the results, a file two
/// tools list counted once. `board-everything-stopped`: stopped after two tools, a person's own ticks in Smart Clean, at the window's minimum
/// width. `board-everything-ask`: the Full Disk Access question before the first scan. `board-everything-button`: the board with its button.
extension Main {
    static let boardEverythingScenes: Set<SnapshotScene> = [.boardEverything, .boardEverythingScanning, .boardEverythingStopped, .boardEverythingAsk,
                                                            .boardEverythingButton]

    @MainActor static func renderBoardEverything(_ scene: SnapshotScene, to url: URL) async throws {
        let now = Date()
        let sheet: BoardEverythingSheet? = switch scene {
        case .boardEverythingButton: nil
        case .boardEverythingScanning, .boardEverythingAsk:
            BoardEverythingSheet.scanning(steps: [.smartClean: .done, .projects: .done, .largeFiles: .running],
                                          figures: [.smartClean: CleanFigure.sizeText(9_400_000_000), .projects: CleanFigure.sizeText(45_200_000_000)],
                                          places: [.largeFiles: "18,420 checked"], stopping: false)
        case .boardEverythingStopped:
            BoardEverythingSheet.results(everythingTotals(stopped: true),
                                         missing: [.largeFiles: BoardEverythingSheet.didNotFinish, .duplicates: BoardEverythingSheet.didNotFinish,
                                                   .browsers: BoardEverythingSheet.didNotFinish], ticks: .chosen, finishedAt: now, now: now)
        default: BoardEverythingSheet.results(everythingTotals(stopped: false), missing: [:], ticks: .safe, finishedAt: now, now: now)
        }
        let listed = NavigationSections.listed
        let size = scene == .boardEverythingStopped ? NSSize(width: WindowLayout.minimumWidth, height: BoardLayout.height(rows: 4))
            : NSSize(width: BoardLayout.defaultWindow(listed: listed).width, height: BoardLayout.defaultWindow(listed: listed).height)
        var content = BoardFixture.busy()
        let phase: ScanEverythingState.Phase = switch scene {
        case .boardEverythingButton, .boardEverythingAsk: .idle
        case .boardEverythingScanning: .running
        default: .ended
        }
        content.everything = BoardEverythingButton(phase: phase, ended: 2)
        let ask = scene == .boardEverythingAsk ? ScanAccessAsk(scanWithout: {}, allow: {}) : nil
        let shown = BoardView(content: content, openSearch: {}, openSettings: {})
            .overlay {
                if let sheet {
                    BoardSheetFrame(close: {}) { BoardEverythingSheetView(sheet: sheet, ask: ask) }
                }
            }
        try await renderInTitledWindow(shown.ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark), size: size, to: url)
        print("Rendered \(scene.rawValue) on fixed figures to \(url.path)")
    }

    private static func everythingTotals(stopped: Bool) -> ScanEverythingTotals {
        let video = ScanEverythingFound.Item(path: "/Users/me/Movies/launch copy.mov", bytes: 200_000_000)
        var parts = [ScanEverythingFound(tool: .smartClean, bytes: 9_400_000_000, ticked: 8_700_000_000),
                     ScanEverythingFound(tool: .projects, bytes: 45_200_000_000)]
        if !stopped {
            parts += [ScanEverythingFound(tool: .largeFiles, bytes: 2_100_000_000, items: [video]),
                      ScanEverythingFound(tool: .duplicates, bytes: 255_000_000, items: [video]),
                      ScanEverythingFound(tool: .browsers, bytes: 1_200_000_000, mark: .atLeast)]
        }
        return ScanEverythingTotals(parts)
    }
}
#endif
