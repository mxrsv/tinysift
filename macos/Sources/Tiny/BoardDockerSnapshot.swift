#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The board's Docker sheet scenes (spec 2026-12-13-widget-board, track B, D117 to D119, D200; renders "TinySift — Docker Sheet", "— Done"
/// and "— Not running") over the `board` scene's board, through a real `DockerState` on `DockerFixture`: invented objects, no engine is
/// asked and nothing is removed. Each is a render, not the running app.
/// `board-docker`: a scan from 2 minutes ago with the starting ticks. `board-docker-removing`: the third object's turn, with Stop.
/// `board-docker-done` (D117): right after a removal that kept one volume: the result line, the recounted kinds, Scan Again in the footer.
/// `board-docker-not-running` (D119): Docker Desktop off, `Open Docker Desktop` beside Scan Again. `board-docker-first` (D94): before any
/// scan. `board-docker-empty`: Docker holds nothing. `board-docker-failed`: a scan that threw. `board-docker-more`: more images than ten,
/// at the window's minimum width, the untagged row first and `Show N more` under the tenth.
extension Main {
    static let boardDockerScenes: Set<SnapshotScene> = [.boardDocker, .boardDockerRemoving, .boardDockerDone, .boardDockerNotRunning,
                                                        .boardDockerFirst, .boardDockerEmpty, .boardDockerFailed, .boardDockerMore]

    /// Tall enough that the untagged row, the tenth image and `Show N more` are on the picture, and short enough that the list scrolls
    /// (scripts/table-scenes.txt).
    static let boardDockerTall: CGFloat = 1000

    @MainActor static func renderBoardDocker(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        DockerPageSwitch.override = true
        let engine = DockerFixture(many: scene == .boardDockerMore ? 9 : 0, down: scene == .boardDockerNotRunning, runtime: .dockerDesktop,
                                   empty: scene == .boardDockerEmpty, fails: scene == .boardDockerFailed,
                                   stallsAfter: scene == .boardDockerRemoving ? 2 : nil)
        let state = AppState(dockerEngine: engine, markerDirectory: markers, cleanDefaults: cleanDefaults)
        let docker = state.docker
        if scene != .boardDockerFirst { await docker.scan()?.value }
        var running: Task<Void, Never>?
        if scene == .boardDockerRemoving || scene == .boardDockerDone, let report = docker.report {
            docker.toggle("i:sha256:python")
            docker.toggle("v:es-data")
            running = docker.remove(docker.picked, generation: report.generation)
            if scene == .boardDockerDone { await running?.value } else { try await Task.sleep(for: .milliseconds(300)) }
        }
        let listed = NavigationSections.listed
        let size = scene == .boardDockerMore ? NSSize(width: WindowLayout.minimumWidth, height: Self.boardDockerTall)
            : NSSize(width: BoardLayout.defaultWindow(listed: listed).width, height: BoardLayout.defaultWindow(listed: listed).height)
        // The runtime counts as installed, whatever this Mac has, so the render always shows `Open Docker Desktop`.
        let actions = BoardDockerSheetView.Actions(open: { _ in {} })
        try await renderInTitledWindow(
            BoardView(content: BoardFixture.busy(), openSearch: {})
                .overlay {
                    BoardSheetFrame(close: {}) {
                        BoardDockerSheetView(docker: docker, now: Date().addingTimeInterval(125), actions: actions)
                    }
                }
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
            size: size, to: url, pageScrolls: true)
        running?.cancel()
        print("Rendered \(scene.rawValue) (\(docker.rows.count) rows, \(docker.ticks.count) ticked, phase \(docker.isScanning ? "scanning" : "settled")) to \(url.path)")
    }
}
#endif
