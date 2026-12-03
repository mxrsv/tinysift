#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The new Storage page (section 3.6) in the real window, over the old Storage scenes'
/// fixture tree (`DisplayStorageEngine`, the mock's folders under the real home path) on a 494 GB disk with 248 GB available, the mock's
/// reference. Nothing reads the disk and nothing is written. Each scene is a render, not the running app; it renders in a titled window, so
/// the page gets the height the app gives it.
///
/// `new-look-storage` (and `-1024`, `-1440`): Home scanned, the first row picked. `-idle`: before any scan. `-scanning`: a Home scan held
/// after 13 of 32 entries. `-opening`: Library open at once, then a held scan of Library/Caches. `-cancelled`, `-failed`, `-unavailable`
/// (macOS refused the folder): the states of NL-F85. `-partial`: Library with folders that could not be read or were too deep. `-other`:
/// a root that is not Home (`Rest of the disk`). `-file`: Downloads, whose first row is a file. `-full`: 19 GB available, the disk's
/// critical state on the figure and the available part.
/// Look v2 region storage: `-empty` (a folder in which nothing was counted) and `-worst` (a 4,000 GB disk with 5 GB available and one
/// 1,011 GB folder under a name that fills a sentence, the mock's `X_WORST`). `-search` and `-search-worst` (UR-E1): `Search Folders` open in
/// Home, and in that long-named folder, where the breadcrumb stays and the field sits at the end of its line.
extension Main {
    static let newLookStorageScenes: Set<SnapshotScene> = [.newLookStorage, .newLookStorage1024, .newLookStorage1440, .newLookStorageIdle,
                                                           .newLookStorageScanning, .newLookStorageOpening, .newLookStorageCancelled,
                                                           .newLookStorageFailed, .newLookStorageUnavailable, .newLookStoragePartial,
                                                           .newLookStorageOther, .newLookStorageFile, .newLookStorageFull,
                                                           // Look v2 region storage
                                                           .newLookStorageEmpty, .newLookStorageWorst, .newLookStorageSearch, .newLookStorageSearchWorst
                                                           // End of look v2 region storage
    ]

    @MainActor static func renderNewLookStorage(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let home = DisplayStorageEngine.home
        let worst = scene == .newLookStorageWorst || scene == .newLookStorageSearchWorst
        var engine = DisplayStorageEngine(capacity: FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/System/Volumes/Data",
                                                                    totalBytes: worst ? 4_000_000_000_000 : 494_000_000_000,
                                                                    availableBytes: worst ? 5_000_000_000 : scene == .newLookStorageFull ? 19_000_000_000 : 248_000_000_000))
        engine.partial = scene == .newLookStoragePartial
        engine.worst = worst
        engine.scan = switch scene {
        case .newLookStorageScanning, .newLookStorageCancelled:
            DisplayStorageEngine.Script(total: 32, finished: Array(DisplayStorageEngine.homeFinishOrder.prefix(13)))
        case .newLookStorageOpening:
            DisplayStorageEngine.Script(total: 340, finished: (1...150).map { "cache-\($0)" }, only: "\(home)/Library/Caches")
        case .newLookStorageFailed:
            DisplayStorageEngine.Script(total: 32, finished: Array(DisplayStorageEngine.homeFinishOrder.prefix(10)),
                                        error: .Io(detail: "failed to read \(home)/Movies: No such file or directory (os error 2)"))
        case .newLookStorageUnavailable:
            DisplayStorageEngine.Script(total: 0, finished: [], error: .Io(detail: "failed to read \(home): Operation not permitted (os error 1)"))
        default: nil
        }
        let state = AppState(storageEngine: engine, markerDirectory: markers, cleanDefaults: cleanDefaults)
        state.screen = .storage
        state.sidebarWidth = AppState.clampSidebar(ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SIDEBAR_WIDTH"].flatMap(Double.init) ?? 200)
        await state.storage.refreshCapacity().value
        var stalled: Task<Void, Never>?
        switch scene {
        case .newLookStorageIdle: break
        case .newLookStorageScanning:
            stalled = state.storage.scan(home)
            try await Task.sleep(for: .milliseconds(300))
        case .newLookStorageCancelled:
            let running = state.storage.scan(home)
            try await Task.sleep(for: .milliseconds(300))
            state.storage.cancel()
            await running?.value
        case .newLookStorageOpening:
            await state.storage.scan(home)?.value
            if let library = state.storage.children.first(where: { $0.name == "Library" }) { state.storage.drillDown(into: library) }
            if let caches = state.storage.children.first(where: { $0.name == "Caches" }) { stalled = state.storage.drillDown(into: caches) }
            try await Task.sleep(for: .milliseconds(300))
        case .newLookStoragePartial:
            await state.storage.scan(home)?.value
            if let library = state.storage.children.first(where: { $0.name == "Library" }) { await state.storage.drillDown(into: library)?.value }
        case .newLookStorageOther:
            await state.storage.scan("\(home)/Developer")?.value
        case .newLookStorageEmpty:
            await state.storage.scan("\(home)/Developer")?.value
            if let folder = state.storage.children.first(where: { $0.name == "go" }) { await state.storage.drillDown(into: folder)?.value }
        case .newLookStorageSearchWorst:
            await state.storage.scan(home)?.value
            if let folder = state.storage.children.first(where: { $0.name.hasPrefix("A folder named") }) { await state.storage.drillDown(into: folder)?.value }
        case .newLookStorageFile:
            await state.storage.scan(home)?.value
            if let downloads = state.storage.children.first(where: { $0.name == "Downloads" }) { await state.storage.drillDown(into: downloads)?.value }
        default:
            await state.storage.scan(home)?.value
        }
        let size = switch scene {
        case .newLookStorage1024: NSSize(width: 1024, height: 640)
        case .newLookStorage1440: NSSize(width: 1440, height: 850)
        default: NSSize(width: 1180, height: 760)
        }
        let searching = scene == .newLookStorageSearch || scene == .newLookStorageSearchWorst
        try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false).environment(\.lookStorageSearchOpen, searching), size: size, to: url)
        state.storage.cancel()
        await stalled?.value
        print("Rendered \(scene.rawValue) on the fixture tree to \(url.path)")
    }
}
#endif
