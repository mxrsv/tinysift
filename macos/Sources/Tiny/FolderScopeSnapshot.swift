#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Scenes for Smart Clean and Large Files on one folder (default and worst-case presets), rendered in the app's look. Fixture engines only:
/// nothing is read from the disk, removed or moved. Each is a scene render, not the running app.
///
/// Storage Explorer in the real window, the folder picked (FS4, FS5): `folder-storage` (`~/Developer`, both rows), `-outside` (a volume
/// outside the home: the rows dim under the home-only sentence), `-opaque` (`~/Library/Mail`, which macOS kept closed: the rows dim, the
/// tooltip says why), `-worst` (the worst tree's folder whose name fills a sentence), `-guarded` (`~/Library`: Smart Clean's row dims under
/// the reason line `FolderScopeCopy.toolFolder`, FS15; Large Files' runs).
/// Smart Clean's page beside the 200 pt sidebar on `~/Work/clients`, a folder outside the default project folders (FS6 to FS9):
/// `folder-smart-clean-scanning`, `-results`, `-review` (Project Output's panel, each project with its `~/` path), `-confirm` (the dialog
/// over the page, its scope sentence naming the folder), `-done` (from Storage: `Back to Storage Explorer`), `-done-home` (from `Scan
/// Folder…`: `Whole Home`), `-empty` (`No build output here` and `Find Large Files Here`), and on the mock's worst case (`data=long`: a
/// 55-character folder name in a deep path, 1,204 items, 186 GB, the 1024 × 640 window) `-results-worst` and `-done-worst`.
/// Large Files in the real window on a folder (FS12): `folder-large-files` (`~/Downloads`, from Storage), `-worst` (a deep path with the
/// 55-character name at 1024 × 640). `Scan Folder…`'s tooltip is the system's own and draws in no offscreen render; its words are
/// `FolderScopeCopy.smartCleanPickHelp` and `.largeFilesPickHelp`.
extension Main {
    static let folderScopeScenes: Set<SnapshotScene> = [
        .folderStorage, .folderStorageOutside, .folderStorageOpaque, .folderStorageWorst, .folderStorageGuarded,
        .folderSmartCleanScanning, .folderSmartCleanResults, .folderSmartCleanReview, .folderSmartCleanConfirm, .folderSmartCleanDone,
        .folderSmartCleanDoneHome, .folderSmartCleanEmpty, .folderSmartCleanResultsWorst, .folderSmartCleanDoneWorst,
        .folderLargeFiles, .folderLargeFilesWorst,
    ]

    @MainActor static func renderFolderScope(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        switch scene {
        case .folderStorage, .folderStorageOutside, .folderStorageOpaque, .folderStorageWorst, .folderStorageGuarded:
            try await renderFolderStorage(scene, markers: markers, to: url)
        case .folderLargeFiles, .folderLargeFilesWorst:
            try await renderFolderLargeFiles(scene, markers: markers, to: url)
        default:
            try await renderFolderSmartClean(scene, markers: markers, to: url)
        }
    }

    // MARK: Storage Explorer

    @MainActor private static func renderFolderStorage(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let home = DisplayStorageEngine.home
        var engine = DisplayStorageEngine(capacity: FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/System/Volumes/Data",
                                                                    totalBytes: 494_000_000_000, availableBytes: 248_000_000_000))
        engine.worst = scene == .folderStorageWorst
        engine.partial = scene == .folderStorageOpaque
        engine.mounts = [FolderScopeScene.volume: "\(home)/Developer"]
        let state = AppState(storageEngine: engine, markerDirectory: markers, cleanDefaults: cleanDefaults)
        state.screen = .storage
        state.sidebarWidth = AppState.clampSidebar(ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SIDEBAR_WIDTH"].flatMap(Double.init) ?? 200)
        await state.storage.refreshCapacity().value
        switch scene {
        case .folderStorageOutside:
            await state.storage.scan(FolderScopeScene.volume)?.value
            state.storagePick = "\(FolderScopeScene.volume)/tinysift-core"
        case .folderStorageOpaque:
            await state.storage.scan(home)?.value
            if let library = state.storage.children.first(where: { $0.name == "Library" }) { await state.storage.drillDown(into: library)?.value }
            state.storagePick = "\(home)/Library/Mail"
        case .folderStorageWorst:
            await state.storage.scan(home)?.value
            state.storagePick = state.storage.children.max { $0.bytes < $1.bytes }?.path
        case .folderStorageGuarded:
            await state.storage.scan(home)?.value
            state.storagePick = "\(home)/Library"
        default:
            await state.storage.scan(home)?.value
            state.storagePick = "\(home)/Developer"
        }
        try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false), size: NSSize(width: 1180, height: 760), to: url)
        print("Rendered \(scene.rawValue) (\(state.storagePick.map { FolderScopePath.display($0) } ?? "no pick") picked) to \(url.path)")
    }

    // MARK: Large Files

    @MainActor private static func renderFolderLargeFiles(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let worst = scene == .folderLargeFilesWorst
        let state = AppState(largeFilesEngine: DisplayLargeFilesEngine(worst: worst), markerDirectory: markers, cleanDefaults: cleanDefaults)
        state.sidebarWidth = AppState.clampSidebar(ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SIDEBAR_WIDTH"].flatMap(Double.init) ?? 200)
        let folder = worst ? FolderScopeScene.worstFolder : "\(NSHomeDirectory())/Downloads"
        await state.openLargeFiles(folder: folder, fromStorage: true)?.value
        guard let files = state.largeFilesFolder?.files else { throw CocoaError(.fileNoSuchFile) }
        for file in files.files {
            let source: ItemIconSource = file.matchedAppPath.map { .app(URL(fileURLWithPath: $0)) } ?? .file(file.path)
            _ = await ItemIconLoader.shared.load(source, points: ListMetrics.icon, scale: 2)
            if file.isCopy { _ = await ItemIconLoader.shared.load(file.frameSource, points: ListMetrics.video, scale: 2) }
        }
        if worst { for file in files.files.prefix(2) { files.toggle(file.id) } }
        let size = worst ? SmartCleanRefreshScene.small : SmartCleanRefreshScene.reference
        do {
            try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false), size: size, to: url)
        } catch NewLookRealFixture.Failure.scrolls {
            print("The found list scrolls inside the page, as the mock's")
        }
        print("Rendered \(scene.rawValue) (Large Files on \(FolderScopePath.display(folder)), \(files.files.count) files) to \(url.path)")
    }

    // MARK: Smart Clean

    @MainActor private static func renderFolderSmartClean(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let shot = FolderScopeScene.Shot(scene)
        let actions = ActionState(terminate: { _, _ in .alreadyExited }, quitApp: { _ in .alreadyExited }, marker: InFlightMarker(directory: markers))
        let found = shot.empty ? [] : shot.worst ? FolderScopeScene.worstCategories() : FolderScopeScene.categories()
        let live = CleanCardsLiveEngine(found: found)
        let engine: any CleanEngine = shot.runs ? SmartCleanRefreshFinishingEngine(inner: live, ending: .complete) : live
        let clean = CleanState(engine: engine, actions: actions, defaults: cleanDefaults, recordsLastScan: false)
        var readings: [Int64] = [FolderScopeScene.freeBefore, FolderScopeScene.freeAfter]
        clean.runRecorder.readFreeSpace = { readings.isEmpty ? nil : readings.removeFirst() }
        if !shot.scanning { await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value }
        var plan: SmartCleanRefreshRunPlan?
        var began: SmartCleanRefreshResults?
        if shot.runs {
            plan = SmartCleanRefreshRunPlan(clean: clean)
            began = SmartCleanRefreshResults.make(clean: clean)
            try await SmartCleanRefreshScene.clean(clean, finishing: true)
        }
        var confirmation: ConfirmationCopy?
        if shot.confirms { confirmation = try await FolderScopeScene.confirmation(clean, folder: FolderScopePath.display(shot.folder)) }
        let status: SmartCleanStatus = shot.scanning ? SmartCleanStatus(mode: .scanning, isWaiting: false, inertReason: "A scan is running")
            : SmartCleanStatus.of(clean)
        let drawn: SmartCleanRefreshDrawn = shot.scanning
            ? .scanning(startedAt: Date().addingTimeInterval(-SmartCleanRefreshScene.elapsed))
            : .make(.of(clean, status: status, ranHere: true), clean: clean, scanStartedAt: Date(), plan: plan, began: began)
        let tracker = SmartCleanRefreshScene.tracker()
        var column = SmartCleanReviewColumn()
        if shot.reviews { column.review(FolderScopeScene.projectOutput) }
        let reviewing = column.shown(table: drawn.opensReview, phase: clean.phase, cards: drawn.cards)
        let disk = CleanDiskReading(capacity: FolderScopeScene.capacity, free: shot.runs ? FolderScopeScene.freeAfter : FolderScopeScene.freeBefore)
        let folder = SmartCleanFolderView(path: shot.folder, fromStorage: shot.fromStorage, clear: {}, backToStorage: {}, findLargeFiles: {})
        let page = SmartCleanRefreshPage(drawn: drawn, clean: clean, status: status, actions: SmartCleanActions(), tracker: { tracker },
                                         meter: { clean.runMeter }, manual: [], reviewing: reviewing,
                                         notices: SmartCleanRefreshPageRules.showsNotices(state: drawn.state, clean: clean), disk: disk,
                                         folder: folder, pickFolder: {}, pickFolderBlocked: nil,
                                         panel: { SmartCleanRefreshReviewPanel(shown: reviewing, table: drawn.table, clean: clean, close: {}) })
        var shown = AnyView(page.environment(\.reviewHome, NSHomeDirectory()))
        if let confirmation {
            // The dialog is its own window over the app's (`ConfirmDialog.present`), which no offscreen render captures:
            // the scene draws its card over the page on the scrim.
            shown = AnyView(ZStack {
                shown
                Theme.scrim
                ConfirmDialogCard(copy: confirmation, respond: { _ in })
            })
        }
        let window = shot.worst ? SmartCleanRefreshScene.small : SmartCleanRefreshScene.reference
        try await render(shown, size: NSSize(width: window.width - SmartCleanRefreshScene.sidebar, height: window.height), to: url)
        print("Rendered \(scene.rawValue) (\(drawn.state) on \(FolderScopePath.display(shot.folder)), \(clean.discovery?.categories.flatMap(\.candidates).count ?? 0) items"
              + "\(confirmation.map { ", confirming “\($0.message)”" } ?? "")) to \(url.path)")
    }
}

private enum FolderScopeScene {
    struct Shot {
        let folder: String
        var fromStorage = true
        var scanning = false, runs = false, reviews = false, confirms = false, empty = false, worst = false

        init(_ scene: Main.SnapshotScene) {
            worst = [.folderSmartCleanResultsWorst, .folderSmartCleanDoneWorst].contains(scene)
            folder = worst ? FolderScopeScene.worstFolder : FolderScopeScene.folder
            scanning = scene == .folderSmartCleanScanning
            runs = [.folderSmartCleanDone, .folderSmartCleanDoneHome, .folderSmartCleanDoneWorst].contains(scene)
            reviews = scene == .folderSmartCleanReview
            confirms = scene == .folderSmartCleanConfirm
            empty = scene == .folderSmartCleanEmpty
            fromStorage = ![.folderSmartCleanDoneHome, .folderSmartCleanDoneWorst].contains(scene)
        }
    }

    static let home = NSHomeDirectory()
    /// A folder outside the five default project folders (`~/dev`, `~/work`, …).
    static let folder = "\(home)/Work/clients"
    /// The mock's worst case (`data=long`): a 55-character folder name deep in the home.
    static let longName = "acme-industries-2026-customer-portal-rebuild-and-design"
    static let worstFolder = "\(home)/Documents/Clients/Archive 2019–2026/\(longName)/apps"
    /// A volume outside the home, for Storage's blocked rows.
    static let volume = "/Volumes/Work"
    /// Project Output's card (`SmartCleanCards`).
    static let projectOutput = "out"

    static let capacity: Int64 = 494_380_000_000
    static let freeBefore: Int64 = 48_380_000_000
    static let freeAfter: Int64 = 60_380_000_000

    private typealias Engine = DisplayCleanEngine
    private static let mb: UInt64 = 1_000_000

    /// One project's build output: idle ones (their manifest untouched since August) are what the page ticks; recent ones review first.
    private static func output(_ id: String, _ path: String, _ megabytes: UInt64, idle: Bool) -> FfiCleanCandidate {
        Engine.item(id, path, megabytes * mb, idle ? .safe : .review,
                    [.manifestModified(file: "package.json", at: Engine.day(2026, idle ? 8 : 11, idle ? 2 : 25))])
    }

    /// `~/Work/clients`: three JavaScript projects, two Rust ones, a build folder and a Python environment, some idle, some recent.
    static func categories() -> [FfiCleanCategory] {
        let p = { (project: String, inside: String) in "\(folder)/\(project)/\(inside)" }
        return [
            Engine.category("node-modules", "node_modules", "Sample", .review, .rebuild(command: "npm install"), [
                output("nm-0", p("shop-admin", "node_modules"), 1_840, idle: true), output("nm-1", p("landing-2025", "node_modules"), 920, idle: true),
                output("nm-2", p("portal", "node_modules"), 1_310, idle: false)]),
            Engine.category("rust-targets", "Rust build files", "Sample", .review, .rebuild(command: "cargo build"), [
                output("rt-0", p("billing-engine", "target"), 4_200, idle: true), output("rt-1", p("sync-agent", "target"), 2_600, idle: false)]),
            Engine.category("build-folders", "Build folders", "Sample", .review, .rebuild(command: "npm run build"), [
                output("bf-0", p("landing-2025", "dist"), 310, idle: true)]),
            Engine.category("python-caches", "Python environments", "Sample", .review, .rebuild(command: "uv sync"), [
                output("py-0", p("forecasting", ".venv"), 1_150, idle: true)]),
        ]
    }

    /// The worst case: 1,204 items, 186 GB, every path deep under the 55-character folder.
    static func worstCategories() -> [FfiCleanCategory] {
        let spread = { (id: String, count: Int, totalGB: UInt64, inside: String) -> [FfiCleanCandidate] in
            (0..<count).map { index in
                let megabytes = totalGB * 1_000 / UInt64(count) + UInt64(index % 7)
                return output("\(id)-\(index)", "\(worstFolder)/project-with-a-long-name-\(index)/\(inside)", megabytes, idle: index % 3 != 0)
            }
        }
        return [
            Engine.category("node-modules", "node_modules", "Sample", .review, .rebuild(command: "npm install"), spread("nm", 900, 96, "node_modules")),
            Engine.category("rust-targets", "Rust build files", "Sample", .review, .rebuild(command: "cargo build"), spread("rt", 180, 71, "target")),
            Engine.category("build-folders", "Build folders", "Sample", .review, .rebuild(command: "npm run build"), spread("bf", 100, 12, "dist")),
            Engine.category("python-caches", "Python environments", "Sample", .review, .rebuild(command: "uv sync"), spread("py", 24, 7, ".venv")),
        ]
    }

    /// The confirmation the round button opens, from the page's own scope and core's preview, through the path every Clean takes
    /// (`CleanCardsOperations`); the dialog is answered Cancel, so nothing runs.
    @MainActor static func confirmation(_ clean: CleanState, folder: String) async throws -> ConfirmationCopy? {
        var operations = CleanCardsOperations(clean: clean, navigation: CleanCardsNavigation(), screen: .cachesLogs,
                                              hooks: CleanRowsHooks())
        operations.screenScoped = false
        var shown: ConfirmationCopy?
        operations.showConfirmation = { _, copy, _, decide in
            shown = copy
            decide(false)
        }
        let selection = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection
        operations.requestClean(SmartCleanRefreshConfirmation.scope(removal: selection, clean: clean, folder: folder), rowID: nil, busy: false)
        for _ in 0..<300 where shown == nil { try await Task.sleep(for: .milliseconds(20)) }
        return shown
    }
}
#endif
