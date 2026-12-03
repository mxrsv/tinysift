#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// A real run on a real `CleanState`, caught mid-way: a card screen's round button, while `CleanCardsLiveEngine` names the first items of
/// the confirmed scope and then waits for Stop (it never removes anything). The screen mounts after the run began, as when a person comes
/// back to it, so this also covers a screen that appears mid-run. Smart Clean's run is `SmartCleanRefreshScene.cleaning`. A scene render,
/// not the running app.
enum CleanRunScene: String, CaseIterable {
    case rows = "clean-rows-cleaning"
}

extension Main {
    @MainActor static func renderCleanRun(_ scene: CleanRunScene, minimum: Bool, markers: URL, to url: URL) async throws {
        let actions = ActionState(terminate: { _, _ in .alreadyExited }, quitApp: { _ in .alreadyExited }, marker: InFlightMarker(directory: markers))
        let clean = CleanState(engine: CleanCardsLiveEngine(runsNamingItems: 6), actions: actions, defaults: cleanDefaults)
        let navigation = CleanCardsNavigation()
        let screen: CleanCatalog.Screen = .developer
        var operations = CleanCardsOperations(clean: clean, navigation: navigation, screen: screen, hooks: CleanRowsHooks())
        operations.screenScoped = true
        // The confirmation is answered Yes at once: the dialog is the app's own and needs a window.
        operations.showConfirmation = { _, _, _, decide in decide(true) }
        await operations.scanAll()?.value
        operations.syncScope()
        operations.requestRoundClean(busy: false)
        // Past the pace (1.2 s), so the level has reached what the engine reported.
        for _ in 0..<300 where clean.phase != .executing || (clean.runMeter?.processedBytes ?? 0) == 0 { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(1500))
        let size = NSSize(width: minimum ? 784 : 1200, height: 900)
        let view = CleanCardsScreen(screen: screen, clean: clean, actions: actions, navigation: navigation, disk: CleanRowsFixture.disk)
        try await render(view.padding(Theme.Space.s6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.Look.page).tint(Theme.accentFill).foregroundStyle(Theme.text), size: size, to: url)
        clean.cancel()
        print("Rendered \(scene.rawValue) from a real CleanState to \(url.path)")
    }
}
#endif
