#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The missing-permission warnings (R1 to R7, AC1 to AC7) in the real window, over the
/// fixture engines the pages' own scenes use and fixed probe answers, so each scene shows the state it names on any Mac. Nothing probes
/// macOS, reads or moves a file, writes the app's defaults or opens System Settings. Render beside the mock
/// (screen and state named per scene).
///
/// Smart Clean results (screen `smart`; 1440 × 850, the mock's window): `-smart` one group unread with Full Disk Access blocked; `-smart-six`
/// six groups, blocked (state `worst`, whose tooltip is the status's help, drawn by macOS on hover); `-smart-unverified` six, Not verified
/// (the button stays, the sentence drops Full Disk Access); `-smart-observed` six, observed (the pill alone, no button).
/// Large Files over a list (screen `large`, 1180 × 760): `-large` the list with a folder unread; `-large-folder` a one-folder scan under a
/// long name with three files picked, so the name gives way first. Storage (screen `storage`): `-storage` Library with folders unread;
/// `-storage-full` the same on a full disk, whose own pill wins. Empty Trash (screen `trash`): `-trash` the move's notice with Finder
/// switched off; `-trash-refused` after macOS refused Empty Trash. The first launch (screen `first`): `-welcome` the Welcome page's
/// permission step; `-first-smart`, `-first-large`, `-first-storage` the first scan after the step was skipped (state `worst`).
extension Main {
    static let permissionWarningScenes: Set<SnapshotScene> = [
        .permissionWarningsSmart, .permissionWarningsSmartSix, .permissionWarningsSmartUnverified, .permissionWarningsSmartObserved,
        .permissionWarningsLarge, .permissionWarningsLargeLong, .permissionWarningsStorage, .permissionWarningsStorageFull,
        .permissionWarningsTrash, .permissionWarningsTrashRefused, .permissionWarningsWelcome,
        .permissionWarningsFirstSmart, .permissionWarningsFirstLarge, .permissionWarningsFirstStorage,
    ]

    /// The long folder of `-large-long` (the mock's worst Large Files header).
    private static let longFolder = "\(NSHomeDirectory())/Client Projects 2026 — Final Exports Archive (backup from the external drive)"

    @MainActor static func renderPermissionWarnings(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let domain = "tinysift-permission-warnings-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let fullDisk: PermissionObservation = switch scene {
        case .permissionWarningsSmartUnverified: .notVerified(PermissionCopy.fullDiskUnknown)
        case .permissionWarningsSmartObserved: .observed(PermissionCopy.fullDiskObserved("~/Library/Safari"))
        default: .blocked(PermissionCopy.fullDiskBlocked("~/Library/Safari"))
        }
        let finderOff = scene == .permissionWarningsTrash || scene == .permissionWarningsTrashRefused
        let probes = PermissionProbes(fullDiskAccess: { fullDisk },
                                      finderAutomation: { finderOff ? .blocked(PermissionCopy.finderBlocked) : .notVerified(PermissionCopy.finderNotAsked) },
                                      safariData: { fullDisk })
        // The first-scan scenes: the Welcome step was skipped (Not Now), so the question stands.
        if [.permissionWarningsFirstSmart, .permissionWarningsFirstLarge, .permissionWarningsFirstStorage].contains(scene) {
            defaults.set(true, forKey: PermissionsState.introKey)
        }
        let permissions = PermissionsState(defaults: defaults, probes: probes, open: { _ in true })
        await permissions.refresh().value
        let window = NSSize(width: 1180, height: 760)
        switch scene {
        case .permissionWarningsWelcome:
            permissions.beginLaunch()
            try await render(PermissionWelcomeStep(permissions: permissions), size: window, to: url)
        case .permissionWarningsSmart, .permissionWarningsSmartSix, .permissionWarningsSmartUnverified, .permissionWarningsSmartObserved,
             .permissionWarningsFirstSmart:
            let unread = scene == .permissionWarningsSmart ? 1 : scene == .permissionWarningsFirstSmart ? 0 : 6
            let state = AppState(cleanEngine: CleanCardsLiveEngine(found: unreadCategories(unread)), storageEngine: DisplayStorageEngine(),
                                 uninstallEngine: DisplayUninstallEngine(listing: .apps), markerDirectory: markers, permissions: permissions,
                                 cleanDefaults: cleanDefaults)
            state.screen = .smartClean
            await state.storage.refreshCapacity().value
            if scene != .permissionWarningsFirstSmart { await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value }
            try await render(ProcessesView(state: state, startsPolling: false),
                             size: NSSize(width: ProcessesView.defaultWidth, height: ProcessesView.defaultHeight), to: url)
        case .permissionWarningsLarge, .permissionWarningsLargeLong, .permissionWarningsTrash, .permissionWarningsTrashRefused,
             .permissionWarningsFirstLarge:
            let engine = DisplayLargeFilesEngine(unreadable: scene == .permissionWarningsLarge || scene == .permissionWarningsLargeLong
                                                     ? ["\(NSHomeDirectory())/Library/Mail", "\(NSHomeDirectory())/Library/Messages"] : [])
            let state = AppState(largeFilesEngine: engine, markerDirectory: markers, permissions: permissions, cleanDefaults: cleanDefaults)
            state.screen = .largeFiles
            let files = state.largeFiles
            if scene != .permissionWarningsFirstLarge {
                await (scene == .permissionWarningsLargeLong ? files.scan(in: longFolder) : files.scan())?.value
            }
            for file in files.files {
                let source: ItemIconSource = file.matchedAppPath.map { .app(URL(fileURLWithPath: $0)) } ?? .file(file.path)
                _ = await ItemIconLoader.shared.load(source, points: ListMetrics.icon, scale: 2)
                if file.isCopy { _ = await ItemIconLoader.shared.load(file.frameSource, points: ListMetrics.video, scale: 2) }
            }
            if [.permissionWarningsLargeLong, .permissionWarningsTrash, .permissionWarningsTrashRefused].contains(scene) {
                for file in files.files.prefix(3) { files.toggle(file.id) }
            }
            if scene == .permissionWarningsTrash || scene == .permissionWarningsTrashRefused {
                var previewId: String?
                await files.requestMove { previewId = $1 }?.value
                if let previewId { await files.finishConfirmation(true, previewId: previewId)?.value }
                if scene == .permissionWarningsTrashRefused { files.noteEmptyTrashRefused() }
            }
            do {
                try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false), size: window, to: url)
            } catch NewLookRealFixture.Failure.scrolls {
                print("The found list scrolls inside the page, as the mock's")
            }
        default:
            // Storage: Library with folders unread (`partial`), or before any scan for `-first-storage`.
            let home = DisplayStorageEngine.home
            var engine = DisplayStorageEngine(capacity: FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/System/Volumes/Data", totalBytes: 494_000_000_000,
                                                                        availableBytes: scene == .permissionWarningsStorageFull ? 19_000_000_000 : 248_000_000_000))
            engine.partial = scene != .permissionWarningsFirstStorage
            let state = AppState(storageEngine: engine, markerDirectory: markers, permissions: permissions, cleanDefaults: cleanDefaults)
            state.screen = .storage
            await state.storage.refreshCapacity().value
            if scene != .permissionWarningsFirstStorage {
                await state.storage.scan(home)?.value
                if let library = state.storage.children.first(where: { $0.name == "Library" }) { await state.storage.drillDown(into: library)?.value }
            } else {
                // The disk level's ⋯ › Scan Home Folder while the question stands: the folder level, unscanned, asking first.
                state.breakdown.showsDisk = false
            }
            try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false), size: window, to: url)
        }
        print("Rendered \(scene.rawValue) to \(url.path)")
    }

    /// This developer's Mac (`CleanCardsLiveEngine.categories`) with the first `count` categories that list something marked partly
    /// unread, as core reports a folder it could not open.
    private static func unreadCategories(_ count: Int) -> [FfiCleanCategory] {
        var left = count
        return CleanCardsLiveEngine.categories.map { category in
            guard left > 0, !category.candidates.isEmpty, category.totalBytes > 0 else { return category }
            left -= 1
            var unread = category
            unread.unreadable = [FfiUnreadablePath(path: "\(NSHomeDirectory())/Library/Containers/com.apple.mail/Data", entries: 3,
                                                   detail: "Operation not permitted (os error 1)")]
            return unread
        }
    }
}
#endif
