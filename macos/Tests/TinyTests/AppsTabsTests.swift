import Foundation

/// The wiring behind the Apps tabs that needs no view: a Mac that asks Homebrew nothing until a tab opens. Nothing here runs `brew`.
@MainActor enum AppsTabsTests {
    static func run() async throws {
        try await openingAppsAsksHomebrewNothing()
        print("PASS: 1 Apps tab check (nothing asked on open)")
    }

    // MARK: Startup

    private static func openingAppsAsksHomebrewNothing() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-apps-tabs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let engine = FakeCaskEngine(marker: InFlightMarker(directory: directory))
        let state = AppState(caskEngine: engine, markerDirectory: directory)
        state.screen = .apps
        await Task.yield()
        let calls = await engine.calls
        try check(calls.isEmpty && state.cask.homebrew == nil && state.cask.catalogue == .idle && state.cask.outdated == .idle,
                  "an app that opens on Apps has asked Homebrew nothing: \(calls)")
        try check(state.cask.actions === state.actions, "Get apps and Updates share the one ActionState with every other mutation")
    }
}
