#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The Headroom screens on a real `CleanState` and the real `CleanCardsScreen`, driven by `CleanCardsLiveEngine`, rendered without
/// the sidebar into the content area of a 1440 pt window (1200 wide) or of the 1024 pt minimum (784 wide, with `-min`), on the panel's
/// canvas. A scene render, not the running app.
extension Main {
    static let cleanCardLiveScenes: Set<SnapshotScene> = [.cleanCardsLiveCaches, .cleanCardsLiveDeveloper, .cleanCardsLiveFiles]

    @MainActor static func renderCleanCardsLive(_ scene: SnapshotScene, minimum: Bool, markers: URL, to url: URL) async throws {
        let actions = ActionState(terminate: { _, _ in .alreadyExited }, quitApp: { _ in .alreadyExited }, marker: InFlightMarker(directory: markers))
        let clean = CleanState(engine: CleanCardsLiveEngine(), actions: actions, defaults: cleanDefaults)
        let navigation = CleanCardsNavigation()
        let screen: CleanCatalog.Screen = switch scene {
        case .cleanCardsLiveCaches: .cachesLogs
        case .cleanCardsLiveFiles: .filesTrash
        default: .developer
        }
        await CleanCardsOperations(clean: clean, navigation: navigation, screen: screen).scanAll()?.value
        let size = NSSize(width: minimum ? 784 : 1200, height: 900)
        try await render(CleanCardsScreen(screen: screen, clean: clean, actions: actions, navigation: navigation, disk: CleanRowsFixture.disk)
            .padding(Theme.Space.s6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.Look.page).tint(Theme.accentFill).foregroundStyle(Theme.text), size: size, to: url)
        print("Rendered \(scene.rawValue) from a real CleanState to \(url.path)")
    }
}
#endif
