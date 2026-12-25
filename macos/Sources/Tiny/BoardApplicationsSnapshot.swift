#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The board's Applications sheet scenes (spec 2026-12-13-widget-board, track B, D97, D207 to D217; renders "TinySift — Applications Sheet"
/// and "— Uninstall") over the `board` scene's board, through real `UninstallState` and `CaskState` on display engines: nothing is listed,
/// quit, updated or moved for real. Each is a render, not the running app.
/// `board-applications`: sixteen apps with Homebrew's updates, Visual Studio Code's row drawn as under the pointer with its actions.
/// `board-applications-blocked` (D211): Safari's row under the pointer, saying why TinySift will not uninstall it.
/// `board-applications-many`: sixty apps with long names at the window's minimum width. `board-applications-calculating`: sizes arriving.
/// `board-applications-first`: before the names are in. `board-applications-empty`: no apps. `board-applications-failed`: the list could
/// not be read. `board-applications-waiting`: another task holds the list. `board-applications-no-match`: a filter nothing matches.
/// `board-applications-no-homebrew`: the line in place of updates.
/// `board-applications-quit-refused` (D216): the app was asked to quit and did not. `board-applications-updating`: an update running.
/// `board-applications-updates` (D213): the update review in the sheet's place.
/// `board-applications-uninstall` (D97): Discord's review. `board-applications-uninstall-running`: Spotify's, with the app-running banner.
/// `board-applications-uninstall-named`: Claude's, with a folder found by its name unticked, one ticked and one another app uses too.
/// `board-applications-uninstalled`: the list after a run, its result line. `board-applications-report` (D213): Show Details.
/// `board-applications-leftovers`: the Leftovers list with two apps ticked and one a kept path holds.
extension Main {
    static let boardApplicationsScenes: Set<SnapshotScene> = [
        .boardApplications, .boardApplicationsBlocked, .boardApplicationsMany, .boardApplicationsCalculating, .boardApplicationsFirst,
        .boardApplicationsEmpty, .boardApplicationsFailed, .boardApplicationsWaiting, .boardApplicationsNoMatch, .boardApplicationsNoHomebrew,
        .boardApplicationsQuitRefused, .boardApplicationsUpdating, .boardApplicationsUpdates, .boardApplicationsUninstall,
        .boardApplicationsUninstallRunning, .boardApplicationsUninstallNamed, .boardApplicationsUninstalled, .boardApplicationsReport,
        .boardApplicationsLeftovers,
    ]

    @MainActor static func renderBoardApplications(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let engine: any UninstallEngine = switch scene {
        case .boardApplicationsFirst: DisplayUninstallEngine(listing: .stalls)
        case .boardApplicationsEmpty: DisplayUninstallEngine(listing: .empty)
        case .boardApplicationsUninstall, .boardApplicationsUninstallRunning, .boardApplicationsUninstallNamed, .boardApplicationsUninstalled,
             .boardApplicationsReport:
            DisplayUninstallEngine()
        case .boardApplicationsCalculating: AppsTableFixtureEngine(mode: .partly, long: false)
        case .boardApplicationsFailed: AppsTableFixtureEngine(mode: .fails, long: false)
        case .boardApplicationsWaiting: AppsTableFixtureEngine(mode: .busy, long: false)
        default: AppsTableFixtureEngine(mode: .all, long: scene == .boardApplicationsMany)
        }
        let cask = LookAppsFixtureCask(homebrew: scene == .boardApplicationsNoHomebrew ? .missing : .present, long: false, outdated: .some, run: .holds)
        let state = AppState(uninstallEngine: engine, leftoversEngine: LeftoversFixtureEngine(), caskEngine: cask, markerDirectory: markers, cleanDefaults: cleanDefaults,
                             quitApp: { _ in .stillRunning })
        let fromDisplay = engine is DisplayUninstallEngine
        state.apply(fromDisplay ? DisplayUninstallEngine.runningSnapshot() : LookAppsFixtureEngine.runningSnapshot())
        let uninstall = state.uninstall
        var stalled: Task<Void, Never>?
        if [.boardApplicationsFirst, .boardApplicationsCalculating].contains(scene) {
            stalled = uninstall.list()
            try await Task.sleep(for: .milliseconds(500))
        } else {
            await uninstall.list()?.value
        }
        await state.cask.loadOutdated()?.value
        let sheet = BoardApplicationsSheet(uninstall: uninstall, cask: state.cask, actions: state.actions, leftovers: state.leftovers, measuring: { false },
                                           isLive: { _ in true },
                                           resolveQuit: { path, name in
            .ready(AppQuitTarget(name: name, bundlePath: path, pid: 90_001, launchDate: Date(timeIntervalSince1970: 1)))
        })
        var pointed: String?
        func app(_ name: String) throws -> FfiInstalledApp {
            guard let app = uninstall.apps.first(where: { $0.name == name }) else { throw CocoaError(.fileReadNoSuchFile) }
            return app
        }
        switch scene {
        case .boardApplications: pointed = "/Applications/Visual Studio Code.app"
        case .boardApplicationsBlocked:
            sheet.query = "Safari"
            pointed = "/Applications/Safari.app"
        case .boardApplicationsNoMatch: sheet.query = "xyzzy"
        case .boardApplicationsQuitRefused:
            guard let row = sheet.rows(running: state.runningBundlePaths).first(where: { $0.running && $0.app.blockedReason == nil }) else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            let task = sheet.uninstallPressed(row)
            for _ in 0..<200 where state.actions.pending == nil { try await Task.sleep(for: .milliseconds(10)) }
            guard let request = state.actions.pending else { throw CocoaError(.fileReadUnknown) }
            state.actions.confirm(request)
            await task?.value
        case .boardApplicationsUpdates:
            await sheet.updateAllPressed()?.value
        case .boardApplicationsUpdating:
            await sheet.updateAllPressed()?.value
            state.cask.update()
            try await Task.sleep(for: .milliseconds(400))
        case .boardApplicationsUninstall:
            await uninstall.openReview(try app("Discord"))?.value
        case .boardApplicationsUninstallRunning:
            await uninstall.openReview(try app("Spotify"))?.value
        case .boardApplicationsUninstallNamed:
            let claude = try app("Claude")
            await uninstall.openReview(claude)?.value
            uninstall.toggle(DisplayUninstallEngine.itemID(claude, "Logs/name"))
        case .boardApplicationsUninstalled, .boardApplicationsReport:
            await uninstall.openReview(try app("Discord"))?.value
            if uninstall.requestMove() != nil, let id = uninstall.pendingConfirmation { await uninstall.finishConfirmation(true, previewId: id)?.value }
            // What the sheet's host does when a run finishes.
            await uninstall.close()?.value
            if scene == .boardApplicationsReport { sheet.showDetails() }
        case .boardApplicationsLeftovers:
            state.leftovers.readsContainers = { true }
            sheet.segment = .leftovers
            await state.leftovers.scan()?.value
            for app in state.leftovers.found?.apps.prefix(2) ?? [] { state.leftovers.toggle(app) }
        default: break
        }
        for listed in (uninstall.sizing ?? uninstall.apps) {
            _ = await ItemIconLoader.shared.load(.app(URL(fileURLWithPath: listed.path)),
                                                 points: CGSize(width: BoardLayout.sheetPicture, height: BoardLayout.sheetPicture), scale: 2)
        }
        let listed = NavigationSections.listed
        let size = scene == .boardApplicationsMany ? NSSize(width: WindowLayout.minimumWidth, height: BoardLayout.height(rows: 4))
            : NSSize(width: BoardLayout.defaultWindow(listed: listed).width, height: BoardLayout.defaultWindow(listed: listed).height)
        let face = sheet.face
        try await renderInTitledWindow(
            BoardView(content: BoardFixture.busy(), openSearch: {}, openSettings: {})
                .overlay {
                    BoardSheetFrame(close: {}) {
                        BoardApplicationsSheetView(sheet: sheet, running: state.runningBundlePaths,
                                                   group: { path in state.groups.first { $0.bundlePath == path } }, reviewAccess: {}, pointed: pointed)
                    }
                }
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
            size: size, to: url, pageScrolls: true)
        stalled?.cancel()
        state.cask.cancel()
        print("Rendered \(scene.rawValue) (face \(face), \(uninstall.apps.count) apps) to \(url.path)")
    }
}

/// Made-up leftovers for the scene: nothing is read.
private struct LeftoversFixtureEngine: LeftoversEngine {
    func uninstallGoneApps(withContainers: Bool, token: CancellationToken) async throws -> FfiGoneApps {
        func app(_ id: String, _ name: String?, _ folders: [String], _ bytes: UInt64, _ changed: Int64, held: FfiProtectionGuard? = nil) -> FfiGoneApp {
            FfiGoneApp(appId: id, bundleId: id, name: name, paths: folders.map { "/Users/sample/Library/\($0)/\(id)" }, sizeBytes: bytes, lastChangedAt: changed,
                       heldBy: held)
        }
        return FfiGoneApps(listingId: "g1", apps: [app("com.example.studio", "Studio", ["Application Support", "Caches", "Preferences"], 1_800_000_000, 1_773_446_400),
                                  app("com.example.design.Desktop", "Design", ["Caches", "Preferences"], 640_000_000, 1_780_358_400),
                                  app("org.example.player", nil, ["Saved Application State"], 18_000_000, 1_762_646_400,
                                      held: .kept(ruleId: "r1", rulePath: "/Users/sample/Library/Saved Application State/org.example.player"))],
                           unsure: [FfiUnsureLeftovers(name: "OldRecorder", bundleId: nil, paths: ["/Users/sample/Library/Application Support/OldRecorder"],
                                                       sizeBytes: 771_000_000, lastChangedAt: 1_774_569_600, why: .nameOnly),
                                    FfiUnsureLeftovers(name: "Acme Draw", bundleId: "com.acme.draw", paths: ["/Users/sample/Library/Caches/com.acme.draw"],
                                                       sizeBytes: 412_000_000, lastChangedAt: 1_773_446_400, why: .vendorPresent(vendor: "acme"))],
                           unreadPlaces: [], unidentifiedApps: [], movable: withContainers, expiresInSeconds: 900)
    }

    func uninstallMoveLeftovers(_ listingId: String, appIds: [String], token: CancellationToken,
                                progress: any ProgressListener) async throws -> FfiUninstallReport {
        throw FfiError.Operation(detail: "the scene moves nothing")
    }
}
#endif
