#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The CLEAN rows carrying other pages' work (SR1): the real `ProcessesView` on
/// fixture engines, open on Overview. Smart Clean's scan finished while another page was open, Storage Explorer is held after
/// 13 of 32 entries, and the app list failed. A scene render, not the running app.
extension Main {
    @MainActor static func renderStatusSidebar(minimum: Bool, markers: URL, to url: URL) async throws {
        let storage = DisplayStorageEngine(scan: .init(total: 32, finished: Array(DisplayStorageEngine.homeFinishOrder.prefix(13))))
        let state = AppState(cleanEngine: CleanCardsLiveEngine(found: SmartCleanScene.categories(of: .results)), storageEngine: storage,
                             uninstallEngine: DisplayUninstallEngine(listing: .fails), markerDirectory: markers, cleanDefaults: cleanDefaults)
        state.screen = .overview
        await state.storage.refreshCapacity().value
        await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        await state.uninstall.list()?.value
        let held = state.storage.scan(DisplayStorageEngine.home)
        try await Task.sleep(for: .milliseconds(300))
        let size = minimum ? NSSize(width: ProcessesView.minimumWidth, height: ProcessesView.minimumHeight)
            : NSSize(width: ProcessesView.defaultWidth, height: ProcessesView.defaultHeight)
        try await render(ProcessesView(state: state, startsPolling: false), size: size, to: url)
        state.storage.cancel()
        await held?.value
        print("Rendered the sidebar's status marks (\(Int(size.width)) × \(Int(size.height))) to \(url.path)")
    }
}
#endif
