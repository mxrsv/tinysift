#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The whole window with the Monitor/Clean sidebar and one of its Clean screens: the real `ProcessesView` on fixture engines. A
/// scene render, not the running app; the sidebar shows no readings because a scene takes no samples.
extension Main {
    static let cleanNavigationScenes: Set<SnapshotScene> = [.windowCleanNavCaches, .windowCleanNavDeveloper, .windowCleanNavFiles,
                                                            .windowCleanNavApps, .windowCleanNavStorage]

    @MainActor static func renderCleanNavigation(_ scene: SnapshotScene, minimum: Bool, markers: URL, to url: URL) async throws {
        let state = AppState(cleanEngine: CleanCardsLiveEngine(), storageEngine: DisplayStorageEngine(),
                             uninstallEngine: DisplayUninstallEngine(listing: .apps), markerDirectory: markers, cleanDefaults: cleanDefaults)
        if let width = ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SIDEBAR_WIDTH"].flatMap(Double.init) {
            state.sidebarWidth = AppState.clampSidebar(width)
        }
        switch scene {
        case .windowCleanNavCaches:
            state.screen = .cachesLogs
            await state.clean.scanAll(screen: .cachesLogs)?.value
        case .windowCleanNavDeveloper:
            state.screen = .developer
            await state.clean.scanAll(screen: .developer)?.value
            // A tick in the project group, so the bar's blue part and the button naming several categories show.
            state.clean.toggle(candidate: "nm-1")
        case .windowCleanNavFiles:
            state.screen = .filesTrash
            await state.clean.scanAll(screen: .filesTrash)?.value
        case .windowCleanNavApps:
            state.screen = .apps
            state.apply(DisplayUninstallEngine.runningSnapshot())
            await state.uninstall.list()?.value
        default:
            state.screen = .storage
            await state.storage.refreshCapacity().value
            await state.storage.scan(DisplayStorageEngine.home)?.value
        }
        let size = minimum ? NSSize(width: ProcessesView.minimumWidth, height: ProcessesView.minimumHeight)
            : NSSize(width: ProcessesView.defaultWidth, height: ProcessesView.defaultHeight)
        try await render(ProcessesView(state: state, startsPolling: false), size: size, to: url)
        print("Rendered the Monitor/Clean window (\(scene.rawValue), \(Int(size.width)) × \(Int(size.height))) to \(url.path)")
    }

    /// The whole window on Smart Clean, idle (nothing scanned) or with results from a real scan: the real `ProcessesView`, so the sidebar's
    /// first CLEAN row and the page show together. A scan cannot be held mid-way, so the scanning, cleaning and done scenes are
    /// `SmartCleanRefreshScene`'s renders. Registered as `window-smart-clean` and `window-smart-clean-results`.
    @MainActor static func renderSmartCleanWindow(_ scene: SmartCleanScene, minimum: Bool, markers: URL, to url: URL) async throws {
        let state = AppState(cleanEngine: CleanCardsLiveEngine(found: SmartCleanScene.categories(of: scene)), storageEngine: DisplayStorageEngine(),
                             uninstallEngine: DisplayUninstallEngine(listing: .apps), markerDirectory: markers, cleanDefaults: cleanDefaults)
        state.screen = .smartClean
        await state.storage.refreshCapacity().value
        if scene != .idle { await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value }
        let size = minimum ? NSSize(width: ProcessesView.minimumWidth, height: ProcessesView.minimumHeight)
            : NSSize(width: ProcessesView.defaultWidth, height: ProcessesView.defaultHeight)
        try await render(ProcessesView(state: state, startsPolling: false), size: size, to: url)
        print("Rendered the Smart Clean window (\(scene), \(Int(size.width)) × \(Int(size.height))) to \(url.path)")
    }
}
#endif
