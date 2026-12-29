#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The waiting states (spec 2026-12-24-waiting-states) over the `board` scene's board; nothing runs or scans.
/// `board-waiting`: Smart Clean never scanned while Homebrew updates, with the way to the updates and `Scan When Done`.
/// `board-waiting-next`: the same once that is pressed. `board-waiting-footer`: a Duplicates list whose move waits for the updates.
/// `board-waiting-stop`: the same list while the disk is measured, with Stop in place. `board-waiting-tiles`: the board with the updates
/// on the Applications tile, and Smart Clean's and Browsers' queued scans.
extension Main {
    static let waitingScenes: Set<SnapshotScene> = [.boardWaiting, .boardWaitingNext, .boardWaitingFooter, .boardWaitingStop, .boardWaitingTiles]

    private static let updates = RunningJob(title: "Apps are updating", reason: RunningJob.sizesMove, step: "Updating Slack", count: "3 of 11",
                                            level: 2.0 / 11, sheet: .applications, showTitle: "Show Updates", after: "app updates")
    private static let measuring = RunningJob(title: RunningScan.storage.holdsUp, reason: "", step: "Measuring Disk", count: "1.3M files",
                                              stops: .storage, stopTitle: "Stop Measuring")

    @MainActor static func renderWaiting(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        var content = BoardFixture.busy()
        let sheet: AnyView?
        switch scene {
        case .boardWaiting, .boardWaitingNext:
            let next = scene == .boardWaitingNext
            sheet = AnyView(BoardReviewSheetView(review: BoardReview(body: .never, subtitle: CleanStageCopy.idleTitle, rows: []))
                .boardHold(BoardHold(job: updates, holdsScan: true, queued: next, show: {}, queue: {}, cancel: {})))
        case .boardWaitingFooter, .boardWaitingStop:
            let groups = boardDuplicatesGroups
            let scan = FfiDuplicatesScan(scanId: "scene", groups: groups.map(DuplicatesFixture.record), sharedGroupCount: 0, unreadableFolders: [],
                                         unreadFiles: [], filesChecked: 48_210, bytesRead: 21_800_000_000)
            let state = AppState(duplicatesEngine: DisplayDuplicatesEngine(scan: scan, groups: groups, stallsScan: false, keeperChanges: nil),
                                 markerDirectory: markers, cleanDefaults: cleanDefaults)
            let page = state.duplicates
            page.readFreeSpace = { nil }
            await page.scan()?.value
            if let first = page.groups.first { page.toggleGroup(first.id) }
            // The move waits, so its button is held as the app holds it.
            page.writeElsewhere = { true }
            let hold = scene == .boardWaitingFooter ? BoardHold(job: updates, show: {}, cancel: {}) : BoardHold(job: measuring, stop: {}, cancel: {})
            for group in page.groups {
                guard let keeper = group.keeperMember?.path else { continue }
                let source = FilePicture.source(keeper)
                _ = await ItemIconLoader.shared.load(source, points: FilePictureView.size(of: source), scale: 2)
            }
            sheet = AnyView(BoardDuplicatesSheetView(page: page, now: Date().addingTimeInterval(60), finder: .observed("read")).boardHold(hold))
        default:
            content.clean.smart = content.clean.smart.queued(after: updates.after, opens: .smartClean)
            content.apps = BoardApps(installed: .count(142), updates: 11, loginItemsOn: .count(9),
                                     run: BoardApps.Run(count: updates.count, caption: "Updating Slack…", level: updates.level))
            content.tools = content.tools.queued(AppState.Screen.browsers.rawValue)
            sheet = nil
        }
        let window = BoardLayout.defaultWindow(listed: NavigationSections.listed)
        try await renderInTitledWindow(
            BoardView(content: content, openSearch: {})
                .overlay { if let sheet { BoardSheetFrame(close: {}) { sheet } } }
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
            size: NSSize(width: window.width, height: window.height), to: url, pageScrolls: true)
        print("Rendered \(scene.rawValue) to \(url.path)")
    }
}

extension BoardTools {
    /// One tool's scan queued, as `AppState.marked` marks its tile.
    fileprivate func queued(_ id: String) -> BoardTools {
        var tools = self
        tools.tiles = tiles.map { $0.id == id ? $0.queued(after: nil, opens: nil) : $0 }
        return tools
    }
}
#endif
