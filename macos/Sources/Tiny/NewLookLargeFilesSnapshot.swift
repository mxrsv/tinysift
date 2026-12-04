#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The new Large Files page (WL-U13; mock `dir-large-files.js`) in the real window, over the old Large Files scenes' fixture files
/// (`DisplayLargeFilesEngine`: real app icons, invented files; nothing is read, moved or written), at 1180 × 760, dark, so a render can sit
/// beside `MOCK?page=large&lf=<state>&lfnote=tip&win=1180x760`. Each scene is a render, not the running app.
///
/// `new-look-large-files`: every group, nothing picked (`lf=found`). `-idle`: before any scan. `-scanning`: a scan held after 18,420
/// entries. `-picked`: the three installers picked (`lf=picked`). `-panel`: the first Copies row open in the details modal (once a panel). `-moved`: after
/// the three were moved, with Undo and Empty Trash. `-none`: a scan that found nothing. `-unreadable`: nothing found, a folder unread
/// (`lf=blocked`).
///
/// Look v2 (page `large`): `-filtered`: the three installers picked, then the
/// Video chip, so the toolbar says the picks it hides (`view=picked&kind=video`). `-filter-empty`: the Audio chip at 500 MB, the empty box.
/// `-small`: the size filter at 100 MB (`floor=100`). `-elsewhere`: group 5's UTM machine open in the modal while UTM runs
/// (`panel=elsewhere_run`). `-worst`: terabyte figures, names that truncate, 46 copies behind Show N more, a machine whose app is unknown.
/// `-panel-narrow`: the same modal in a 1060 × 760 window.
/// Review modal: `-modal`: the first installer open in the modal with one other row picked; `-modal-1024`: the
/// same at 1024 × 640; `-modal-worst`: the worst fixture's first row (a long name) open; `-row-picked`: one row picked by a click, nothing open. `-failed`: the scan's I/O error. `-stopped`: a scan stopped by the person (`Scan stopped`). `-busy`: core refused the scan because another
/// operation holds its gate (`Another operation is running`).
///
/// The hub with no list:
/// `-none-folder`: Downloads scanned, nothing found (empty single-folder scan preset). `-none-moved`: the three installers, the
/// whole list, moved through the fixture's canned move, so No large files under the notice (all moved to Trash preset).
/// `-idle-stale`: the fixture's preview finds the list out of date, so Idle under the notice. Nothing on disk is read or moved.
/// `-unreadable-worst`: five unread folders with long names (mock `WORST.unread`), so the sentence runs to its three lines.
/// `-failed-worst`: core's message about a long volume name and path (mock `WORST.failed`). Both are drawn at 1024 × 640 (`-1024`).
extension Main {
    static let newLookLargeFilesScenes: Set<SnapshotScene> = [.newLookLargeFiles, .newLookLargeFilesIdle, .newLookLargeFilesScanning,
                                                              .newLookLargeFilesPicked, .newLookLargeFilesPanel, .newLookLargeFilesMoved,
                                                              .newLookLargeFilesNone, .newLookLargeFilesUnreadable,
                                                              // Look v2 region large-files
                                                              .newLookLargeFilesFiltered, .newLookLargeFilesFilterEmpty, .newLookLargeFilesSmall,
                                                              .newLookLargeFilesElsewhere, .newLookLargeFilesWorst, .newLookLargeFilesFailed,
                                                              .newLookLargeFilesStopped, .newLookLargeFilesBusy, .newLookLargeFilesPanelNarrow,
                                                              .newLookLargeFilesNoneFolder, .newLookLargeFilesNoneMoved, .newLookLargeFilesIdleStale,
                                                              .newLookLargeFilesUnreadableWorst, .newLookLargeFilesFailedWorst,
                                                              .newLookLargeFilesScanningFolder,
                                                              .newLookLargeFilesModal, .newLookLargeFilesModal1024, .newLookLargeFilesModalWorst,
                                                              .newLookLargeFilesRowPicked,
                                                              // UR-L1: the notice while files move, and after Stop
                                                              .newLookLargeFilesMoving, .newLookLargeFilesMoveStopped]

    /// Mock `WORST.unread`: five folders, the two named first long enough to wrap the sentence past three lines.
    private static let worstUnreadable = [
        "/Volumes/Samsung Portable SSD T7 Shield 4 TB Archive 2019–2026/a folder with a very long name on an external volume that someone named after every project it ever held",
        "\(NSHomeDirectory())/Documents/Projects/a-client-with-a-very-long-folder-name-for-exports-and-final-renders-2026",
        "\(NSHomeDirectory())/Desktop", "\(NSHomeDirectory())/Movies", "\(NSHomeDirectory())/Pictures",
    ]
    /// Mock `WORST.failed`.
    private static let worstFailure = "The volume “Samsung Portable SSD T7 Shield 4 TB Archive 2019–2026” stopped answering while the scan read "
        + "~/Documents/Projects/a-client-with-a-very-long-name/exports/final/renders/2026."

    @MainActor static func renderNewLookLargeFiles(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let engine = DisplayLargeFilesEngine(empty: [.newLookLargeFilesNone, .newLookLargeFilesUnreadable, .newLookLargeFilesNoneFolder,
                                                     .newLookLargeFilesUnreadableWorst].contains(scene),
                                             unreadable: scene == .newLookLargeFilesUnreadable ? ["\(NSHomeDirectory())/Downloads"]
                                                 : scene == .newLookLargeFilesUnreadableWorst ? worstUnreadable : [],
                                             held: [.newLookLargeFilesScanning, .newLookLargeFilesStopped, .newLookLargeFilesScanningFolder].contains(scene),
                                             worst: scene == .newLookLargeFilesWorst || scene == .newLookLargeFilesModalWorst,
                                             ownerRunning: scene == .newLookLargeFilesElsewhere,
                                             fails: scene == .newLookLargeFilesFailed || scene == .newLookLargeFilesFailedWorst,
                                             failure: scene == .newLookLargeFilesFailedWorst ? worstFailure : DisplayLargeFilesEngine().failure,
                                             busy: scene == .newLookLargeFilesBusy, few: scene == .newLookLargeFilesNoneMoved,
                                             stale: scene == .newLookLargeFilesIdleStale,
                                             stoppableMove: [.newLookLargeFilesMoving, .newLookLargeFilesMoveStopped].contains(scene))
        let state = AppState(largeFilesEngine: engine, markerDirectory: markers, cleanDefaults: cleanDefaults)
        state.screen = .largeFiles
        state.sidebarWidth = AppState.clampSidebar(ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SIDEBAR_WIDTH"].flatMap(Double.init) ?? 200)
        let files = state.largeFiles
        var stalled: Task<Void, Never>?
        switch scene {
        case .newLookLargeFilesIdle: break
        case .newLookLargeFilesScanning:
            stalled = files.scan()
            try await Task.sleep(for: .milliseconds(300))
        case .newLookLargeFilesScanningFolder:
            // One folder with a long name: `In <folder>` under Stop gives way in the middle (scan-prep heroes, SH7).
            stalled = files.scan(in: "\(NSHomeDirectory())/Movies/exports-2026-10-28-final-masters-prores-4444-archive-do-not-delete-until-the-client-signs-off-v3")
            try await Task.sleep(for: .milliseconds(300))
        case .newLookLargeFilesStopped:
            // The person's Stop, as the Stop button sends it: the scan keeps no result and the page says so.
            let running = files.scan()
            try await Task.sleep(for: .milliseconds(300))
            files.cancel()
            await running?.value
        case .newLookLargeFilesNoneFolder: await files.scan(in: "\(NSHomeDirectory())/Downloads")?.value
        default:
            await files.scan()?.value
        }
        for file in files.files {
            let source: ItemIconSource = file.matchedAppPath.map { .app(URL(fileURLWithPath: $0)) } ?? .file(file.path)
            _ = await ItemIconLoader.shared.load(source, points: ListMetrics.icon, scale: 2)
            if file.isCopy { _ = await ItemIconLoader.shared.load(file.frameSource, points: ListMetrics.video, scale: 2) }
        }
        if [.newLookLargeFilesPicked, .newLookLargeFilesMoved, .newLookLargeFilesFiltered, .newLookLargeFilesNoneMoved, .newLookLargeFilesIdleStale,
            .newLookLargeFilesMoving, .newLookLargeFilesMoveStopped].contains(scene) {
            for file in files.files.prefix(3) { files.toggle(file.id) }
        }
        switch scene {
        case .newLookLargeFilesFiltered: files.showKind(.video)
        case .newLookLargeFilesFilterEmpty: files.showKind(.audio)
        case .newLookLargeFilesSmall: files.setSizeFilter(files.sizes.floorBytes)
        case .newLookLargeFilesElsewhere:
            if let machine = files.files.first(where: { $0.appName == "UTM" && $0.isAppItem }) { files.openDetails(machine.id) }
        case .newLookLargeFilesWorst:
            for file in files.files.prefix(2) { files.toggle(file.id) }
        default: break
        }
        if [.newLookLargeFilesMoved, .newLookLargeFilesNoneMoved, .newLookLargeFilesIdleStale].contains(scene) {
            var previewId: String?
            await files.requestMove { previewId = $1 }?.value
            if let previewId { await files.finishConfirmation(true, previewId: previewId)?.value }
        }
        // `-moving`: the move is under way and waits for Stop; `-move-stopped`: Stop was pressed and the move has ended (nothing is moved).
        var moving: Task<Void, Never>?
        if scene == .newLookLargeFilesMoving || scene == .newLookLargeFilesMoveStopped {
            var previewId: String?
            await files.requestMove { previewId = $1 }?.value
            if let previewId { moving = files.finishConfirmation(true, previewId: previewId) }
            if scene == .newLookLargeFilesMoveStopped {
                files.stopMove()
                await moving?.value
                moving = nil
            }
        }
        if scene == .newLookLargeFilesPanel || scene == .newLookLargeFilesPanelNarrow, let first = files.sections.first(where: { $0.group == .copies })?.files.first {
            files.openDetails(first.id)
        }
        // RM2: a click picked one row (the pick and the keys), and the modal is closed. RM3: `-modal*` open the first installer / row.
        if scene == .newLookLargeFilesRowPicked, let first = files.sections.first(where: { $0.group == .installers })?.files.first {
            files.toggle(first.id)
            files.focus(first.id)
        }
        if [.newLookLargeFilesModal, .newLookLargeFilesModal1024].contains(scene),
           let installers = files.sections.first(where: { $0.group == .installers })?.files, let open = installers.last {
            if let other = installers.first, other.id != open.id { files.toggle(other.id) }
            files.openDetails(open.id)
        }
        if scene == .newLookLargeFilesModalWorst, let first = files.sections.first?.files.first { files.openDetails(first.id) }
        do {
                        let size = scene == .newLookLargeFilesModal1024 ? NSSize(width: 1024, height: 640)
                : NSSize(width: scene == .newLookLargeFilesPanelNarrow ? 1060 : 1180, height: 760)
            try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false), size: size, to: url)
        } catch NewLookRealFixture.Failure.scrolls {
            // The groups scroll inside the page by design (mock `.lf-list`); the render is already written.
            print("The found list scrolls inside the page, as the mock's")
        }
        if let moving {
            files.stopMove()
            await moving.value
        }
        if let stalled {
            files.cancel()
            await stalled.value
        }
        print("Rendered \(scene.rawValue) on the fixture files to \(url.path)")
    }
}
#endif
