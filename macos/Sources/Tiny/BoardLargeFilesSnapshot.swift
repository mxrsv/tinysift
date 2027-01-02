#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The board's Large Files sheet scenes (spec 2026-12-13-widget-board, track B, D90 to D94, D104 to D111; renders "TinySift — Large
/// Files Sheet" and "— Moved") over the `board` scene's board, through a real `LargeFilesState` on `DisplayLargeFilesEngine`: invented
/// files, nothing is read or moved. Each is a render, not the running app.
/// `board-large-files`: a scan from 2 days ago, three files ticked, the first Copies row open with its facts and buttons.
/// `board-large-files-moved`: right after the move: the result line with Undo and Empty Trash, nothing ticked, no group of Copies left.
/// `board-large-files-emptied`: after Empty Trash on that line: what it freed in the line's place.
/// `board-large-files-never` (D94): the sheet before any scan, what it looks at and Scan. `board-large-files-scanning`: a scan with its
/// count. `board-large-files-rescanning` (D291): Scan Again over the list of `board-large-files`. `board-large-files-none`: a scan that found nothing to move. `board-large-files-failed`: a scan that could not finish.
/// `board-large-files-from-disk` (D154, D158): the sheet opened from the Startup disk sheet, the crumb and Back above the list.
/// `board-large-files-more`: the same list at the window's minimum width with a size floor raised, one group past its ten, `Show N more`.
/// `board-large-files-backups`: three invented iPhone and iPad backups lead the list, one ticked. `board-large-files-backups-confirm`: its confirmation.
/// `board-large-files-left-out`: `See what and why`, the places the scan leaves out.
extension Main {
    static let boardLargeFilesScenes: Set<SnapshotScene> = [.boardLargeFiles, .boardLargeFilesMoved, .boardLargeFilesNever, .boardLargeFilesScanning, .boardLargeFilesRescanning,
                                                            .boardLargeFilesNone, .boardLargeFilesFailed, .boardLargeFilesMore,
                                                            .boardLargeFilesFromDisk, .boardLargeFilesEmptied, .boardLargeFilesLeftOut,
                                                            .boardLargeFilesBackups, .boardLargeFilesBackupsConfirm]

    @MainActor static func renderBoardLargeFiles(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let hold = DisplayScanHold()
        let backups = [.boardLargeFilesBackups, .boardLargeFilesBackupsConfirm].contains(scene)
        if backups { DeviceBackupsSwitch.override = true }
        defer { DeviceBackupsSwitch.override = nil }
        let engine = DisplayLargeFilesEngine(empty: scene == .boardLargeFilesNone, held: scene == .boardLargeFilesScanning, rescans: hold,
                                             worst: scene == .boardLargeFilesMore, fails: scene == .boardLargeFilesFailed, backups: backups)
        let state = AppState(largeFilesEngine: engine, markerDirectory: markers, cleanDefaults: cleanDefaults)
        let files = state.largeFiles
        var stalled: Task<Void, Never>?
        switch scene {
        case .boardLargeFilesNever: break
        case .boardLargeFilesScanning:
            stalled = files.scan()
            try await Task.sleep(for: .milliseconds(300))
        default: await files.scan()?.value
        }
        for file in files.found {
            for source in BoardLargeFilesPicture.sources(of: file) {
                _ = await ItemIconLoader.shared.load(source, points: FilePictureView.size(of: source), scale: 2)
            }
        }
        if [.boardLargeFiles, .boardLargeFilesMoved, .boardLargeFilesFromDisk, .boardLargeFilesRescanning].contains(scene) {
            for file in files.found.filter({ !$0.isElsewhere }).prefix(3) { files.toggle(file.id) }
        }
        if scene == .boardLargeFiles, let first = files.sections.first?.files.first { files.openDetails(first.id) }
        if scene == .boardLargeFilesMore, let raised = files.sizes.choicesBytes.first(where: { $0 > files.sizes.defaultBytes }) { files.setSizeFilter(raised) }
        var confirmation: ConfirmationCopy?
        if backups, let first = files.found.first(where: \.isDeviceBackup) { files.toggle(first.id) }
        if scene == .boardLargeFilesBackupsConfirm { await files.requestMove { copy, _ in confirmation = copy }?.value }
        if scene == .boardLargeFilesMoved {
            var previewId: String?
            await files.requestMove { previewId = $1 }?.value
            if let previewId { await files.finishConfirmation(true, previewId: previewId)?.value }
        }
        if scene == .boardLargeFilesRescanning {
            await hold.hold()
            stalled = files.scan()
            try await Task.sleep(for: .milliseconds(300))
        }
        let worst = scene == .boardLargeFilesMore
        let size = worst ? NSSize(width: WindowLayout.minimumWidth, height: BoardLayout.height(rows: 4))
            : NSSize(width: BoardLayout.defaultWindow.width, height: BoardLayout.defaultWindow.height)
        let space = LookSmartCleanFreeSpace(before: 46_400_000_000, now: 53_800_000_000, capacity: nil)
        let emptied = TrashFreed(title: "\(CleanCopy.bytes(7_400_000_000)) \(BoardResult.freedWord)", detail: space?.aside)
        let modified = Date().addingTimeInterval(-90 * 86_400)
        try await renderInTitledWindow(
            BoardView(content: BoardFixture.busy(), openSearch: {})
                .environment(\.boardOpenTiles, BoardSheet.largeFiles.tiles)
                .overlay {
                    BoardSheetFrame(close: {}) {
                        // Two days after the scan, as the render says.
                        BoardLargeFilesSheetView(files: files, now: Date().addingTimeInterval(2 * 86_400 + 60), finder: .observed("read"),
                                                 trail: scene == .boardLargeFilesFromDisk ? [BoardCrumbStep(name: "Macintosh HD", steps: 1)] : [],
                                                 freed: scene == .boardLargeFilesEmptied ? BoardTrashFreedLine(freed: emptied) {} : nil,
                                                 showsLeftOut: scene == .boardLargeFilesLeftOut)
                    }
                    if let confirmation {
                        ZStack {
                            Theme.scrim
                            ConfirmDialogCard(copy: confirmation, respond: { _ in })
                        }
                    }
                }
                .environment(\.fileModifiedAt, { _ in modified })
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
            size: size, to: url, pageScrolls: true)
        stalled?.cancel()
        files.cancel()
        print("Rendered \(scene.rawValue) (\(files.sections.count) groups, \(files.pickedFiles.count) ticked, phase \(files.phase)) to \(url.path)")
    }
}
#endif
