#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The Docker page in the real window over `DockerFixture` (no engine is asked and nothing is removed), at 1180 × 760. Each is a
/// render, not the running app. `docker`: the results with the starting ticks. `-many`: 60 more images, to show the scroll. `-idle`: before a scan. `-down`: the engine not
/// running. `-cleaning`: the third object's turn. `-done`: after a run that kept one object.
extension Main {
    static let lookDockerScenes: Set<SnapshotScene> = [.docker, .dockerMany, .dockerIdle, .dockerDown, .dockerCleaning, .dockerDone]

    @MainActor static func renderLookDocker(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        DockerPageSwitch.override = true
        let engine = DockerFixture(many: scene == .dockerMany ? 60 : 0, down: scene == .dockerDown, stallsAfter: scene == .dockerCleaning ? 2 : nil)
        let state = AppState(dockerEngine: engine, markerDirectory: markers, cleanDefaults: cleanDefaults)
        state.screen = .docker
        state.sidebarWidth = AppState.clampSidebar(204)
        let page = state.docker
        if scene != .dockerIdle { await page.scan()?.value }
        var running: Task<Void, Never>?
        if scene == .dockerCleaning || scene == .dockerDone, let report = page.report {
            page.toggle("i:sha256:python")
            page.toggle("v:es-data")
            running = page.remove(page.picked, generation: report.generation)
            if scene == .dockerDone { await running?.value } else { try await Task.sleep(for: .milliseconds(200)) }
        }
        try await renderInTitledWindow(AnyView(ProcessesView(state: state, startsPolling: false)),
                                       size: snapshotWindow(NSSize(width: 1180, height: 760)), to: url, pageScrolls: true)
        running?.cancel()
        print("Rendered \(scene.rawValue) on fixture Docker objects to \(url.path)")
    }
}
#endif
