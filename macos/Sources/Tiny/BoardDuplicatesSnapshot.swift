#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The board's Duplicates sheet scenes (spec 2026-12-13-widget-board, track B, D90 to D95, D104 to D113; renders "TinySift — Duplicates
/// Sheet" and "— Moved") over the `board` scene's board, through a real `DuplicatesState` on `DisplayDuplicatesEngine`: invented files,
/// nothing is read or moved. Each is a render, not the running app.
/// `board-duplicates`: a scan from 2 days ago, two groups ticked, the first open with its copies. `board-duplicates-moved`: right after
/// the move: the result line with Undo and Empty Trash, the rest of the groups listed and editable (D110).
/// `board-duplicates-skipped`: a move where one group stayed because its kept copy changed, and a group ticked again under the line.
/// `board-duplicates-family`: an open group with two clones that free one copy together, over a scan that could not read everything.
/// `board-duplicates-more`: a file kept in 50 places, open, cut at ten copies with `Show N more`, at the window's minimum width.
/// `board-duplicates-never` (D94): the sheet before any scan. `board-duplicates-scanning`: a scan in its third stage.
/// `board-duplicates-none`: a scan that found nothing. `board-duplicates-blocked`: nothing found in what could be read.
/// `board-duplicates-failed`: a scan that could not finish.
/// Share Space (`ShareSpaceSwitch`; mock approved 2026-12-25). `board-duplicates-share`: picked, two groups ticked, the first open.
/// `board-duplicates-sharing`: a run in its second file, with Stop. `board-duplicates-shared`: a run that freed part of what it shared,
/// with one file skipped, over the groups left.
extension Main {
    static let boardDuplicatesScenes: Set<SnapshotScene> = [.boardDuplicates, .boardDuplicatesMoved, .boardDuplicatesSkipped, .boardDuplicatesFamily,
                                                            .boardDuplicatesMore, .boardDuplicatesNever, .boardDuplicatesScanning, .boardDuplicatesNone,
                                                            .boardDuplicatesBlocked, .boardDuplicatesFailed, .boardDuplicatesShare,
                                                            .boardDuplicatesSharing, .boardDuplicatesShared]

    private static func duplicatesGroup(_ id: String, _ kind: String, _ gigabytes: Double, reason: String = DuplicatesFixture.old,
                                        _ copies: [(String, (Int, Int, Int), DuplicatesFixture.Group.Clone)]) -> DuplicatesFixture.Group {
        DuplicatesFixture.Group(id: id, kind: kind, gigabytes: gigabytes, copies: copies.map { (path: $0.0, created: $0.1, clone: $0.2) }, reason: reason)
    }

    /// The renders' five groups.
    private static var boardDuplicatesGroups: [DuplicatesFixture.Group] {
        [duplicatesGroup("japan", "video", 2.4, reason: DuplicatesFixture.out,
                         [("Movies/Exports/Japan-trip.mov", (2026, 3, 14), .none), ("Downloads/Japan-trip.mov", (2026, 4, 2), .none),
                          ("Desktop/Japan-trip copy.mov", (2026, 4, 2), .none)]),
         duplicatesGroup("photos", "archive", 2.1,
                         [("Documents/photos-2023.zip", (2023, 12, 30), .none), ("Downloads/photos-2023.zip", (2024, 1, 4), .none)]),
         duplicatesGroup("dataset", "other", 1.4,
                         [("Projects/ml/data/dataset-v3.parquet", (2026, 1, 8), .none), ("Downloads/dataset-v3.parquet", (2026, 2, 1), .none)]),
         duplicatesGroup("demo", "video", 0.98,
                         [("Desktop/Product-demo.mp4", (2026, 5, 6), .none), ("Movies/Product-demo.mp4", (2026, 5, 6), .none)]),
         duplicatesGroup("contract", "document", 0.012, reason: "first_by_path",
                         [("Documents/Legal/Contract-signed.pdf", (2025, 11, 3), .none), ("Documents/Signed/Contract-signed.pdf", (2025, 11, 4), .none),
                          ("Downloads/Contract-signed.pdf", (2025, 11, 6), .none), ("Desktop/Contract-signed.pdf", (2025, 11, 9), .none)])]
    }

    @MainActor static func renderBoardDuplicates(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        var groups = boardDuplicatesGroups
        switch scene {
        case .boardDuplicatesFamily:
            groups = DuplicatesFixture.named.filter { $0.id == "g9" }
        case .boardDuplicatesMore:
            groups = DuplicatesFixture.worstNamed.filter { $0.id == "w2" }
        default: break
        }
        let empty = scene == .boardDuplicatesNone || scene == .boardDuplicatesBlocked
        let unread = scene == .boardDuplicatesBlocked || scene == .boardDuplicatesFamily
        let scan = FfiDuplicatesScan(scanId: "scene", groups: empty ? [] : groups.map(DuplicatesFixture.record),
                                     sharedGroupCount: scene == .boardDuplicatesNone ? 0 : 2,
                                     unreadableFolders: unread ? DuplicatesFixture.unreadableFolders : [],
                                     unreadFiles: unread ? DuplicatesFixture.unreadFiles : [], filesChecked: 48_210, bytesRead: 21_800_000_000)
        let engine: any DuplicatesEngine = scene == .boardDuplicatesFailed ? BoardDuplicatesFailingEngine()
            : DisplayDuplicatesEngine(scan: scan, groups: groups, stallsScan: scene == .boardDuplicatesScanning,
                                      stallsShare: scene == .boardDuplicatesSharing,
                                      keeperChanges: [.boardDuplicatesSkipped, .boardDuplicatesShared].contains(scene) ? "dataset" : nil)
        let state = AppState(duplicatesEngine: engine, markerDirectory: markers, cleanDefaults: cleanDefaults)
        let page = state.duplicates
        page.readFreeSpace = { nil }
        var stalled: Task<Void, Never>?
        switch scene {
        case .boardDuplicatesNever: break
        case .boardDuplicatesScanning:
            stalled = page.scan()
            try await Task.sleep(for: .milliseconds(300))
        default: await page.scan()?.value
        }
        if let demo = page.group("demo") { await page.makeKeeper(DuplicatesFixture.memberID(groups.first { $0.id == demo.id }!, 1), in: demo.id)?.value }
        let shares = [.boardDuplicatesShare, .boardDuplicatesSharing, .boardDuplicatesShared].contains(scene)
        if shares { page.choose(.shareSpace) }
        if shares || [.boardDuplicates, .boardDuplicatesMoved, .boardDuplicatesSkipped].contains(scene) {
            for id in ["japan", "dataset"] { page.toggleGroup(id) }
        }
        switch scene {
        case .boardDuplicates, .boardDuplicatesShare: page.openDetails("japan")
        case .boardDuplicatesFamily:
            page.toggleGroup("g9")
            page.openDetails("g9")
        case .boardDuplicatesMore: page.openDetails("w2")
        default: break
        }
        if scene == .boardDuplicatesMoved || scene == .boardDuplicatesSkipped {
            var previewID: String?
            await page.requestMove { _, id in previewID = id }?.value
            if let previewID { await page.finishConfirmation(true, previewId: previewID)?.value }
            if scene == .boardDuplicatesSkipped { page.toggleGroup("photos") }
        }
        if scene == .boardDuplicatesSharing || scene == .boardDuplicatesShared {
            var previewID: String?
            await page.requestShare { _, id in previewID = id }?.value
            let run = previewID.flatMap { page.finishShareConfirmation(true, previewId: $0) }
            if scene == .boardDuplicatesSharing {
                stalled = run
                try await Task.sleep(for: .milliseconds(300))
            } else {
                await run?.value
            }
        }
        for group in page.groups {
            guard let keeper = group.keeperMember?.path else { continue }
            _ = await ItemIconLoader.shared.load(.file(keeper), points: BoardDuplicatesSheetView.icon, scale: 2)
        }
        let narrow = scene == .boardDuplicatesMore
        let listed = NavigationSections.listed
        // Tall enough to show the ten copies and `Show N more` under them.
        let size = narrow ? NSSize(width: WindowLayout.minimumWidth, height: 1_040)
            : NSSize(width: BoardLayout.defaultWindow(listed: listed).width, height: BoardLayout.defaultWindow(listed: listed).height)
        try await renderInTitledWindow(
            BoardView(content: BoardFixture.busy(), openSearch: {}, openSettings: {})
                .overlay {
                    BoardSheetFrame(close: {}) {
                        // Two days after the scan, as the render says.
                        BoardDuplicatesSheetView(page: page, now: Date().addingTimeInterval(2 * 86_400 + 60), finder: .observed("read"))
                    }
                }
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
            size: size, to: url, pageScrolls: true)
        stalled?.cancel()
        page.cancel()
        print("Rendered \(scene.rawValue) (\(page.groups.count) groups, \(page.tickedGroups.count) ticked, phase \(page.phase)) to \(url.path)")
    }
}

/// A scan that cannot finish, for `board-duplicates-failed`.
private actor BoardDuplicatesFailingEngine: DuplicatesEngine {
    func duplicatesScan(root: String?, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDuplicatesScan {
        throw FfiError.InvalidInput(detail: "your home folder could not be listed")
    }
    func duplicatesEvaluate(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesEvaluation { throw FfiError.Cancelled }
    func duplicatesPreview(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesPreview { throw FfiError.Cancelled }
    func duplicatesMove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDuplicatesMoveReport {
        throw FfiError.Cancelled
    }
    func duplicatesUndo(_ moveId: String) async throws -> FfiDuplicatesUndoReport { throw FfiError.Cancelled }
    func duplicatesSharePreview(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesSharePreview { throw FfiError.Cancelled }
    func duplicatesShare(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDuplicatesShareReport {
        throw FfiError.Cancelled
    }
    func duplicatesInterruptedShares() async throws -> [FfiInterruptedShare] { [] }
    func duplicatesDiscardFolder() async {}
}
#endif
