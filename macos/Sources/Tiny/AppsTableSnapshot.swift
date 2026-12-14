#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Storage's Applications level alone in a window the size of the mock's content area
/// (800 × 640, `TINY_SNAPSHOT_SIZE=570x520` for the compact window), on the new-look scenes' sixteen apps and five updates, so a render
/// can sit beside the design reference. Nothing is listed, previewed, updated, quit or moved for real; a
/// toast that follows a press is posted as the press would post it. A scene is a render, not the app.
///
/// Mock state → scene: `calc` → `-calc` (three sizes read, the rest `Calculating…`); `idle` → `-idle`; `pick` → `-pick` (Cursor);
/// `runhover` → `storage-apps` (Logitech G HUB running and picked: `Uninstall…` red, its press quits first); `quit` → `-quit`; `refuse`
/// → `-refuse`; `upd` → `-update` (Discord picked, rows with `Update`); `busy` → `-waiting`; `measblock` → `-measuring` (the disk walk
/// holds every write, a press shows the toast with Stop); `fail` → `-fail`; an update running → `-updating`; Homebrew missing →
/// `-nobrew`. Hover (`rowhover`, `backhover`) is not drawn by a scene.
extension Main {
    static let appsTableScenes: Set<SnapshotScene> = [.appsTable, .appsTableCalc, .appsTableIdle, .appsTablePick, .appsTableUpdate, .appsTableWaiting,
                                                      .appsTableMeasuring, .appsTableQuit, .appsTableRefuse, .appsTableFail, .appsTableUpdating,
                                                      .appsTableNoBrew]

    @MainActor static func renderAppsTable(_ scene: SnapshotScene, long: Bool, markers: URL, to url: URL) async throws {
        let mode: AppsTableFixtureEngine.Mode = switch scene {
        case .appsTableCalc: .partly
        case .appsTableWaiting: .busy
        case .appsTableFail: .fails
        default: .all
        }
        let cask = LookAppsFixtureCask(homebrew: scene == .appsTableNoBrew ? .missing : .present, long: false, outdated: .some, run: .holds)
        var disk = DisplayDiskEngine(capacity: FfiDiskCapacity(name: "Macintosh HD - Data", mountPoint: "/System/Volumes/Data",
                                                               totalBytes: 494_400_000_000, availableBytes: 69_500_000_000))
        disk.holds = true
        let state = AppState(storageEngine: disk, uninstallEngine: AppsTableFixtureEngine(mode: mode, long: long), caskEngine: cask, markerDirectory: markers,
                             cleanDefaults: cleanDefaults)
        state.apply(LookAppsFixtureEngine.runningSnapshot())
        state.uninstall.list()
        await state.cask.loadOutdated()?.value
        var measuring: Task<Void, Never>?
        if scene == .appsTableMeasuring { measuring = state.breakdown.measure() }
        if scene == .appsTableUpdating {
            // The review leaves Discord and UTM ticked; the fixture's run holds on the first.
            await state.cask.openUpdate(state.cask.updates.map(\.id))?.value
            state.cask.update()
        }
        // Long enough for the names and every detail that answers; a `-calc` read that never answers stays `Calculating…`.
        try await Task.sleep(for: .milliseconds(400))
        let pick: String? = switch scene {
        case .appsTable, .appsTableQuit, .appsTableRefuse: "/Applications/Logitech G HUB.app"
        case .appsTablePick, .appsTableMeasuring: "/Applications/Cursor.app"
        case .appsTableUpdate: "/Applications/Discord.app"
        default: nil
        }
        switch scene {
        case .appsTableQuit: state.actions.post(ActionNotice(tone: .success, text: AppsTableCopy.quitDone("Logitech G HUB")))
        case .appsTableRefuse: state.actions.post(ActionNotice(tone: .warning, text: AppsTableCopy.quitRefused("Logitech G HUB")))
        default: break
        }
        let view = LookApplicationsLevel(state: state)
            .environment(\.appsLevelStart, AppsLevelStart(pick: pick, waitPressed: scene == .appsTableMeasuring))
            .overlay(alignment: .bottom) {
                // As the window draws it (`ProcessesView`): a running update is the page's own notice, not this toast.
                if state.drawsActionToast, let banner = state.actions.banner { ActionToast(banner: banner) {}.padding(Theme.Space.s5) }
            }
        // Look v2 pages draw dark whatever the appearance (NL-U66): a `-light` scene is the same picture.
        try await renderInTitledWindow(view, size: NSSize(width: 800, height: 640), to: url)
        state.breakdown.cancel()
        await measuring?.value
        print("Rendered \(scene.rawValue) on the new-look apps to \(url.path)")
    }
}

/// `LookAppsFixtureEngine`'s apps, listed names first with their kinds, with each app's details: every one (`all`), three (`partly`, the
/// rest never answer), a listing that finds core's gate held (`busy`), or one that cannot read the folder (`fails`).
actor AppsTableFixtureEngine: UninstallEngine {
    enum Mode { case all, partly, busy, fails }

    private let mode: Mode
    private let apps: LookAppsFixtureEngine
    private var listed: [FfiInstalledApp] = []

    init(mode: Mode, long: Bool) {
        self.mode = mode
        apps = LookAppsFixtureEngine(listing: .apps(long: long))
    }

    func uninstallListApps() async throws -> [FfiInstalledApp] { try await apps.uninstallListApps() }

    func uninstallListAppNames() async throws -> [FfiNamedApp] {
        if mode == .busy { throw FfiError.Busy }
        if mode == .fails { throw FfiError.Io(detail: "The Applications folder could not be listed.") }
        listed = try await apps.uninstallListApps()
        return listed.map { app in
            var named = app
            named.sizeBytes = 0
            named.lastUsedDays = nil
            return FfiNamedApp(app: named, kind: Self.kind(app.appId))
        }
    }

    func uninstallAppDetails(_ appId: String) async throws -> FfiAppDetails {
        guard let app = listed.first(where: { $0.appId == appId }) else { throw FfiError.PreviewInvalid(detail: appId) }
        if mode == .partly, !["fixture-chrome", "fixture-claude", "fixture-cursor"].contains(appId) {
            while true { try await Task.sleep(for: .seconds(1)) }
        }
        let lastUsed = app.lastUsedDays.map { Int64(Date().timeIntervalSince1970) - Int64($0) * 86_400 - 3_600 }
        return FfiAppDetails(appId: appId, sizeBytes: app.sizeBytes, lastUsedAt: lastUsed)
    }

    private static func kind(_ appId: String) -> FfiAppKind {
        switch appId {
        case "fixture-chrome", "fixture-discord", "fixture-safari", "fixture-zalo": .universal
        case "fixture-obs": .intel
        case "fixture-tiktok": .other
        default: .appleSilicon
        }
    }

    func uninstallPreview(_ appId: String) async throws -> FfiUninstallPreview {
        throw FfiError.PreviewInvalid(detail: "the review is not part of this fixture")
    }

    func uninstallExecute(_ previewId: String, itemIds: [String], token: CancellationToken,
                          progress: any ProgressListener) async throws -> FfiUninstallReport {
        throw FfiError.PreviewInvalid(detail: previewId)
    }
}
#endif
