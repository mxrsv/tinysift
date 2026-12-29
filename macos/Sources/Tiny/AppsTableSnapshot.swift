#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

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

    func uninstallPreview(_ appId: String, byName: Bool, homebrew: Bool) async throws -> FfiUninstallPreview {
        throw FfiError.PreviewInvalid(detail: "the review is not part of this fixture")
    }

    func uninstallExecute(_ previewId: String, itemIds: [String], token: CancellationToken,
                          progress: any ProgressListener) async throws -> FfiUninstallReport {
        throw FfiError.PreviewInvalid(detail: previewId)
    }
}
#endif
