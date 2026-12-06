#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The Projects page (spec tiny-cli 2026-12-04-projects-page) in the real window, over `ProjectsFixture` (nothing is read from this Mac
/// and nothing moves), at 1180 × 760, dark, so a render can sit beside the mock's shots (`clean-action/shots/`). Each is a render, not
/// the running app; `-worst` renders with `-1024`.
///
/// `projects`: the mock's recommended preset, `mixed` (sleeping output ticked, tinycore's folders and its two tickable worktrees).
/// `-part`: tinycore's row partly ticked, one worktree by hand. `-worktrees`: only the two worktrees ticked. `-confirm`: the
/// confirmation over `mixed`. `-modal`: ml-notebooks' modal. `-worktree-modal`: nudibranch's modal. `-sleeping`: the Sleeping filter
/// with tinycore's ticks hidden. `-idle`, `-scanning`, `-empty`: the hub. `-worst`: 1,208 projects, 100-character names, terabyte sizes.
extension Main {
    static let lookProjectsScenes: Set<SnapshotScene> = [.projects, .projectsPart, .projectsWorktrees, .projectsConfirm, .projectsModal,
                                                         .projectsWorktreeModal, .projectsSleeping, .projectsIdle, .projectsScanning,
                                                         .projectsEmpty, .projectsWorst]

    @MainActor static func renderLookProjects(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        ProjectsPageSwitch.override = true
        let data: ProjectsFixture.Data = scene == .projectsWorst ? .worst : .busy
        let engine = DisplayProjectsEngine(data: data, empty: scene == .projectsEmpty, stallsScan: scene == .projectsScanning)
        let state = AppState(cleanEngine: engine, worktreeEngine: engine, markerDirectory: markers, cleanDefaults: cleanDefaults)
        state.screen = .projects
        state.sidebarWidth = AppState.clampSidebar(204)
        let page = state.projects
        var running: Task<Void, Never>?
        if scene != .projectsIdle {
            let scanning = page.scan()
            if scene == .projectsScanning { running = scanning } else { await scanning?.value }
        }
        func row(_ id: String) -> ProjectsModel.Row? { ProjectsFixture.root(id, data).flatMap { root in page.rows.first { $0.id == root } } }
        func worktree(_ id: String) { ProjectsFixture.worktreePath(id).map { page.toggle(worktree: $0) } }
        switch scene {
        case .projects, .projectsConfirm, .projectsSleeping:
            row("core").map { page.toggle(row: $0) }
        case .projectsPart, .projectsWorktreeModal:
            row("core").map { page.toggle(row: $0) }
            worktree("w4")
        case .projectsWorktrees:
            for tickedRow in page.rows where tickedRow.tick == .on { page.toggle(row: tickedRow) }
            worktree("w3")
            worktree("w4")
        default: break
        }
        var confirmation: ConfirmationCopy?
        switch scene {
        case .projectsSleeping: page.setFilter(.sleeping)
        case .projectsModal: page.select(ProjectsFixture.root("ml"))
        case .projectsWorktreeModal: page.openWorktree(ProjectsFixture.worktreePath("w3"))
        case .projectsConfirm:
            page.requestClean { copy, _ in confirmation = copy }
            for _ in 0..<100 where confirmation == nil { try await Task.sleep(for: .milliseconds(50)) }
        default: break
        }
        var shown = AnyView(ProcessesView(state: state, startsPolling: false))
        if let confirmation {
            // The dialog is its own window over the app's (`ConfirmDialog.present`), which no offscreen render captures: the scene draws
            // its card over the page on the scrim.
            shown = AnyView(ZStack {
                shown
                Theme.scrim
                ConfirmDialogCard(copy: confirmation, respond: { _ in })
            })
        }
        do {
            try await renderInTitledWindow(shown, size: snapshotWindow(NSSize(width: 1180, height: 760)), to: url)
        } catch NewLookRealFixture.Failure.scrolls {
            print("The list scrolls inside the page, as the mock's")
        }
        page.cancel()
        running?.cancel()
        print("Rendered \(scene.rawValue) on \(page.projects.count) fixture projects, \(page.ticked.count) folders and \(page.tickedWorktrees.count) worktrees ticked, to \(url.path)")
    }
}
#endif
