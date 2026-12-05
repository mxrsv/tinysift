#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Apps snapshot scenes over the approved mock's app list. Nothing is listed, previewed or moved for real:
/// the display engine answers from memory, and its "run" only returns a canned report. Paths point at
/// `/Applications`, so Finder supplies a real icon where that app is installed and a generic one otherwise.
extension Main {
    static let uninstallScenes: Set<SnapshotScene> = [.apps, .appsReview, .appsReviewRunning, .appsReviewUnsearched, .appsReport,
                                                      .appsReportDetails, .appsReportLoading, .appsLoading, .appsFailed, .appsEmpty]

    /// `apps`: the list with three running apps. `storage-apps-uninstall-review`: Discord's review. `storage-apps-uninstall-review-running`: Spotify,
    /// running. `storage-apps-uninstall-review-unsearched`: an app without a bundle identifier (O1). `storage-apps-uninstall-done`: the Apps screen after a
    /// confirmed Discord run in which one item changed after review, with the payoff in the hero; `storage-apps-uninstall-report`
    /// is that payoff's Show Details. `storage-apps-loading` holds core's listing open (the loading arc reads the real
    /// /Applications itself), `storage-apps-failed` is a listing core refused and `storage-apps-empty` a listing with no apps.
    /// `storage-apps-uninstall-done-loading` is `storage-apps-uninstall-done` while the list is read again after the run.
    @MainActor static func renderApps(_ scene: SnapshotScene, minimum: Bool, markers: URL, to url: URL) async throws {
        let listing: DisplayUninstallEngine.Listing = switch scene {
        case .appsLoading: .stalls
        case .appsFailed: .fails
        case .appsEmpty: .empty
        case .appsReportLoading: .stallsAfterFirst
        default: .apps
        }
        let state = AppState(uninstallEngine: DisplayUninstallEngine(listing: listing), markerDirectory: markers, cleanDefaults: cleanDefaults)
        state.screen = .apps
        if let width = ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SIDEBAR_WIDTH"].flatMap(Double.init) {
            state.sidebarWidth = AppState.clampSidebar(width)
        }
        state.apply(DisplayUninstallEngine.runningSnapshot())
        if listing == .stalls {
            state.uninstall.list()
            try await Task.sleep(for: .milliseconds(300))
        } else {
            await state.uninstall.list()?.value
        }
        let uninstall = state.uninstall
        guard ![.apps, .appsLoading, .appsFailed, .appsEmpty].contains(scene) else {
            let size = minimum ? NSSize(width: ProcessesView.minimumWidth, height: ProcessesView.minimumHeight)
                : NSSize(width: ProcessesView.defaultWidth, height: ProcessesView.defaultHeight)
            try await render(ProcessesView(state: state, startsPolling: false), size: size, to: url)
            print("Rendered the fixture Apps screen (\(scene.rawValue), \(Int(size.width)) × \(Int(size.height))) to \(url.path)")
            return
        }
        let name = scene == .appsReviewRunning ? "Spotify" : scene == .appsReviewUnsearched ? "Legacy Sync" : "Discord"
        guard let app = uninstall.apps.first(where: { $0.name == name }) else { throw CocoaError(.fileReadNoSuchFile) }
        await uninstall.openReview(app)?.value
        if [.appsReport, .appsReportDetails, .appsReportLoading].contains(scene) {
            uninstall.toggle(DisplayUninstallEngine.itemID(app, "Preferences"))
            if uninstall.requestMove() != nil, let id = uninstall.pendingConfirmation { await uninstall.finishConfirmation(true, previewId: id)?.value }
            // What the Apps screen does when a run finishes: close the sheet, which reads the list again.
            if scene == .appsReportLoading {
                uninstall.close()
                try await Task.sleep(for: .milliseconds(300))
            } else {
                await uninstall.close()?.value
            }
            guard let payoff = uninstall.payoff, let report = payoff.report else { throw CocoaError(.fileReadUnknown) }
            if scene == .appsReportDetails {
                let size = minimum ? UninstallReviewSheet.minimumSize : UninstallReviewSheet.defaultSize
                try await render(UninstallReportView(payoff: payoff, report: report) {}, size: NSSize(width: size.width, height: size.height), to: url)
                print("Rendered the fixture uninstall details (\(Int(size.width)) × \(Int(size.height))) to \(url.path)")
                return
            }
            let size = minimum ? NSSize(width: ProcessesView.minimumWidth, height: ProcessesView.minimumHeight)
                : NSSize(width: ProcessesView.defaultWidth, height: ProcessesView.defaultHeight)
            try await render(ProcessesView(state: state, startsPolling: false), size: size, to: url)
            print("Rendered the fixture Apps screen after an uninstall (\(Int(size.width)) × \(Int(size.height))) to \(url.path)")
            return
        }
        let size = minimum ? UninstallReviewSheet.minimumSize : UninstallReviewSheet.defaultSize
        try await render(UninstallReviewSheet(uninstall: uninstall) { path in state.groups.first { $0.bundlePath == path } }, size: NSSize(width: size.width, height: size.height), to: url)
        print("Rendered the fixture uninstall sheet (\(scene.rawValue), \(Int(size.width)) × \(Int(size.height))) to \(url.path)")
    }
}

/// Display-only uninstall answers. `uninstallExecute` returns a canned report and touches nothing; an app whose bundle it
/// "moved" is left out of the next list, as the real list would be.
actor DisplayUninstallEngine: UninstallEngine {
    /// What the listing answers: the fixture apps, nothing, an error, or no answer until the process ends (from the
    /// first listing, or from the second, after a run).
    enum Listing { case apps, empty, fails, stalls, stallsAfterFirst }

    private static let home = NSHomeDirectory()
    private let listing: Listing
    private var listings = 0
    private var removed: Set<String> = []

    init(listing: Listing = .apps) { self.listing = listing }
    private static let running = ["Google Chrome", "Cursor", "Spotify"]

    /// (name, bundle ID, size in MB, days since last use)
    private static let catalog: [(String, String?, Double, UInt64?)] = [
        ("Google Chrome", "com.google.Chrome", 1410, 0), ("Cursor", "com.todesktop.230313mzl4w4u92", 780, 0),
        ("OBS", "com.obsproject.obs-studio", 640, 150), ("Claude", "com.anthropic.claudefordesktop", 608, 0),
        ("Postman", "com.postmanlabs.mac", 590, 64), ("Discord", "com.hnc.Discord", 412, 0),
        ("GitHub Desktop", "com.github.GitHubClient", 410, 122), ("Obsidian", "md.obsidian", 360, 8),
        ("Spotify", "com.spotify.client", 330, 0), ("Firefox", "org.mozilla.firefox", 320, 21),
        ("Telegram", "ru.keepcoder.Telegram", 280, 1), ("Linear", "com.linear", 250, 1),
        ("Notion Calendar", "com.cron.electron", 190, nil), ("Raycast", "com.raycast.macos", 180, 0),
        ("Legacy Sync", nil, 42, 400), ("Safari", "com.apple.Safari", 13, 2),
    ]

    func uninstallListApps() async throws -> [FfiInstalledApp] {
        listings += 1
        switch listing {
        case .apps: break
        case .empty: return []
        case .fails: throw FfiError.Io(detail: "failed to read /Applications: Operation not permitted (os error 1)")
        case .stalls: while true { try await Task.sleep(for: .seconds(1)) }
        case .stallsAfterFirst: if listings > 1 { while true { try await Task.sleep(for: .seconds(1)) } }
        }
        return apps()
    }

    private func apps() -> [FfiInstalledApp] {
        Self.catalog.filter { !removed.contains("fixture-\($0.0)") }.map { name, bundle, mb, days in
            FfiInstalledApp(appId: "fixture-\(name)", name: name, bundleId: bundle, path: "/Applications/\(name).app",
                            sizeBytes: UInt64(mb * 1e6), lastUsedDays: days,
                            blockedReason: bundle?.hasPrefix("com.apple.") == true ? "system app (\(bundle ?? "")) — refuse" : nil)
        }
    }

    func uninstallPreview(_ appId: String) async throws -> FfiUninstallPreview {
        guard let app = apps().first(where: { $0.appId == appId }) else {
            throw FfiError.PreviewInvalid(detail: "unknown app \(appId); list the apps again")
        }
        let items = Self.items(app)
        return FfiUninstallPreview(previewId: "preview-\(appId)", appId: appId, appName: app.name, items: items,
                                   runState: Self.running.contains(app.name) ? .running : .notRunning, bundleId: app.bundleId,
                                   leftoversSearched: app.bundleId != nil,
                                   leftoversSkippedReason: app.bundleId == nil ? "the app's bundle identifier could not be read" : nil,
                                   selectableBytes: items.filter(\.selectable).reduce(0) { $0 + $1.sizeBytes },
                                   expiresInSeconds: 900, expiresAt: Int64(Date().timeIntervalSince1970) + 900)
    }

    /// Bundle first, as core orders the run; the rebuilt cache "changed after review", everything else moved.
    func uninstallExecute(_ previewId: String, itemIds: [String], token: CancellationToken,
                          progress: any ProgressListener) async throws -> FfiUninstallReport {
        let appId = String(previewId.dropFirst("preview-".count))
        guard let app = apps().first(where: { $0.appId == appId }) else { throw FfiError.PreviewInvalid(detail: previewId) }
        let results = Self.items(app).filter { itemIds.contains($0.itemId) }.map { item in
            FfiUninstallItemResult(itemId: item.itemId, path: item.path, kind: item.kind, sizeBytes: item.sizeBytes,
                                   outcome: item.ownership == .cache ? .skipped(reason: .changed, detail: nil) : .movedToTrash)
        }
        let moved = results.filter { $0.outcome == .movedToTrash }
        if moved.contains(where: { $0.kind == .appBundle }) { removed.insert(appId) }
        return FfiUninstallReport(results: results, bytesSelected: results.reduce(0) { $0 + $1.sizeBytes },
                                  bytesMovedToTrash: moved.reduce(0) { $0 + $1.sizeBytes }, movedCount: UInt64(moved.count),
                                  failedCount: 0, skippedCount: UInt64(results.count - moved.count), notAttemptedCount: 0, stopped: nil)
    }

    static func itemID(_ app: FfiInstalledApp, _ folder: String) -> String { "\(app.appId)/\(folder)" }

    /// The mock's leftovers under the real home folder: one cache, four data items (one held by a kept path),
    /// two shared and one unverified. An app without a bundle ID has only its bundle (O1).
    private static func items(_ app: FfiInstalledApp) -> [FfiUninstallItem] {
        let bundle = FfiUninstallItem(itemId: itemID(app, "app"), path: app.path, sizeBytes: app.sizeBytes, kind: .appBundle,
                                      ownership: .app, selectable: true, heldBy: nil)
        guard let id = app.bundleId else { return [bundle] }
        let library = "\(home)/Library"
        func leftover(_ folder: String, _ name: String, _ bytes: Double, _ ownership: FfiUninstallOwnership,
                      held: FfiProtectionGuard? = nil) -> FfiUninstallItem {
            let selectable = held == nil && [.cache, .data].contains(ownership)
            return FfiUninstallItem(itemId: itemID(app, folder), path: "\(library)/\(folder)/\(name)", sizeBytes: UInt64(bytes),
                                    kind: .leftover, ownership: ownership, selectable: selectable, heldBy: held)
        }
        let kept = "\(library)/Application Support/\(id)"
        return [bundle,
                leftover("Caches", id, 1.2e9, .cache),
                leftover("Application Support", id, 820e6, .data, held: .kept(ruleId: "fixture-rule", rulePath: kept)),
                leftover("Preferences", "\(id).plist", 4e3, .data),
                leftover("Saved Application State", "\(id).savedState", 96e3, .data),
                leftover("HTTPStorages", id, 2.1e6, .data),
                leftover("Group Containers", "group.\(id)", 38e6, .reportOnly(reason: "group containers are shared between apps")),
                leftover("LaunchAgents", "\(id).helper.plist", 2e3,
                         .reportOnly(reason: "name only starts with the bundle id at a dot; may belong to a helper or another app")),
                leftover("WebKit", id, 14e6, .uncertain(reason: "its parent folder is not a real directory"))]
    }

    /// One process inside each running fixture app, so the list's Running pills come from the same path as the app.
    static func runningSnapshot() -> FfiProcessSnapshot {
        let processes = running.enumerated().map { index, name in
            FfiProcessInfo(pid: UInt32(90_001 + index), name: name, user: NSUserName(), isCurrentUser: true, parentPid: nil,
                           startTime: 1, cpuPercent: 1, cpuMeasured: true, memoryBytes: 200_000_000,
                           executablePath: "/Applications/\(name).app/Contents/MacOS/\(name)", refusal: nil)
        }
        return FfiProcessSnapshot(processes: processes, sampledAt: UInt64(Date().timeIntervalSince1970), cpuMeasured: true,
                                  systemUsage: FfiSystemUsage(cpuPercent: nil, cpuWarmingUp: true, memoryUsedBytes: nil, memoryTotalBytes: nil, memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil,
                                                              cpuCores: [], cpuBrand: nil, logicalCores: nil, loadAverage: nil,
                                                              swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: nil))
    }
}
#endif
