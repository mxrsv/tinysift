#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The board's Projects sheet scenes (spec 2026-12-13-widget-board, track B, D114 to D116, D124; renders "TinySift — Projects Sheet" and
/// "— Confirm") over the `board` scene's board, through a real `ProjectsState` on `DisplayProjectsEngine` and `ProjectsFixture`: invented
/// projects, nothing is read or moved. Each is a render, not the running app.
/// `board-projects`: a scan from 3 days ago, three sleeping projects and one worktree selected, tinysift-core open and partly ticked.
/// `board-projects-confirm`: the page's confirmation over it; `-confirm-for-good`: the same with the build output removed for good.
/// `board-projects-cleaned` (D115): the result line with Empty Trash and what stayed. `board-projects-sleeping`: the Sleeping chip, a
/// ticked worktree hidden by it, Show and Clear. `board-projects-worktree`: the locked worktree's row open on its reason, in its open project.
/// `board-projects-freed`: a Clean that removed build output for good, `up to` an upper estimate, beside what went to the Trash.
/// `board-projects-worktrees-off` (D124): the same scan with `AgentWorktreesSwitch` off.
/// `board-projects-move`: the move's confirmation, twelve worktrees that scroll. `board-projects-moved`: the line after a move, with Clean
/// History and no Empty Trash. `board-projects-empty-trash`: the Empty Trash confirmation that names the worktrees in the Trash.
/// `board-clean-history`: the last runs, a move open on its folders. `board-interrupted`: what a Clean cut short left, 24 items.
/// `board-projects-never` (D94), `-scanning` (D153), `-empty`, `-failed`: the sheet with no list.
/// `board-projects-kept`: the last list after a relaunch, no ticks and Scan Again blue; `-kept-scanning`: a scan over it, at the window's
/// minimum size (spec 2026-12-24-kept-lists-and-group-reasons).
/// `board-projects-reasons`: a sleeping project open, one folder ticked and three with why no scan ticks them.
/// `board-projects-more`: 1,208 projects at the window's minimum width, ten rows and `Show N more`, a 100-character name.
extension Main {
    static let boardProjectsScenes: Set<SnapshotScene> = [.boardProjects, .boardProjectsConfirm, .boardProjectsConfirmForGood, .boardProjectsCleaned, .boardProjectsFreed,
                                                          .boardProjectsSleeping, .boardProjectsWorktree, .boardProjectsWorktreesOff,
                                                          .boardProjectsNever, .boardProjectsKept, .boardProjectsKeptScanning, .boardProjectsScanning, .boardProjectsEmpty, .boardProjectsFailed,
                                                          .boardProjectsReasons, .boardProjectsMore, .boardProjectsMove, .boardProjectsMoved, .boardProjectsEmptyTrash,
                                                          .boardCleanHistory, .boardInterrupted]

    @MainActor static func renderBoardProjects(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        AgentWorktreesSwitch.override = scene != .boardProjectsWorktreesOff
        let data: ProjectsFixture.Data = scene == .boardProjectsMore ? .worst : scene == .boardProjectsReasons ? .marked : .board
        let engine = DisplayProjectsEngine(data: data, empty: scene == .boardProjectsEmpty, stallsScan: scene == .boardProjectsScanning || scene == .boardProjectsKeptScanning,
                                           failsGrouping: scene == .boardProjectsFailed)
        let state = AppState(cleanEngine: engine, worktreeEngine: engine, markerDirectory: markers, cleanDefaults: cleanDefaults)
        let projects = state.projects
        // Settings' Trash switch for rebuilt items: on, as the render's confirmation moves everything to the Trash.
        projects.clean.setTrashesRebuilt(scene != .boardProjectsConfirmForGood)
        // The kept scenes' list is another launch's finished scan; the sheet itself was not scanned.
        var kept: KeptList?
        if scene == .boardProjectsKept || scene == .boardProjectsKeptScanning {
            let last = DisplayProjectsEngine(data: data)
            // Projects reads its worktrees through the state, which it holds weakly.
            let before = AppState(cleanEngine: last, worktreeEngine: last, markerDirectory: markers, cleanDefaults: cleanDefaults)
            await before.projects.scan()?.value
            kept = withExtendedLifetime(before) { KeptList(rows: KeptList.rows(of: before.projects), finishedAt: Date()) }
        }
        var running: Task<Void, Never>?
        switch scene {
        case .boardProjectsNever, .boardProjectsKept: break
        case .boardProjectsScanning, .boardProjectsKeptScanning:
            running = projects.scan()
            try await Task.sleep(for: .milliseconds(300))
        default: await projects.scan()?.value
        }
        let fixRing = ProjectsFixture.worktreePath("b1", .board)
        switch scene {
        case .boardProjects, .boardProjectsConfirm, .boardProjectsConfirmForGood, .boardProjectsSleeping, .boardProjectsWorktree,
             .boardProjectsCleaned, .boardProjectsFreed, .boardProjectsMove:
            fixRing.map { projects.toggle(worktree: $0) }
        default: break
        }
        var confirmation: ConfirmationCopy?
        switch scene {
        case .boardProjects: projects.select(ProjectsFixture.root("tiny", .board))
        case .boardProjectsReasons: projects.select(ProjectsFixture.root("shop", .marked))
        case .boardProjectsWorktree:
            projects.select(ProjectsFixture.root("tiny", .board))
            projects.openWorktree(ProjectsFixture.worktreePath("b2", .board))
        case .boardProjectsSleeping: projects.setFilter(.sleeping)
        case .boardProjectsFreed:
            // Something removed for good, and core's figure for it an upper estimate: `up to <size> freed`, then the Trash part.
            projects.showResultForScene(cleaned: 4_300_000_000, toTrash: 1_200_000_000, problem: nil, upperBound: true)
        case .boardProjectsCleaned:
            projects.showResultForScene(cleaned: 10_500_000_000, toTrash: 10_500_000_000,
                                        problem: "“fix-scan-ring” changed since the list was read, so it stays where it is.")
        case .boardProjectsMoved:
            projects.showResultForScene(cleaned: 1_800_000_000, toTrash: 1_800_000_000, problem: nil, worktrees: 2)
        case .boardProjectsMove:
            let worktrees = (1...12).map { index in
                AgentWorktreesCopy.row(FfiWorktree(path: ProjectsFixture.home("~/Code/winch/.claude/worktrees/change-\(index)"), branch: "fix/change-\(index)",
                                                   head: "91c04de1aa0b1c2d3e4f", status: .merged, tool: nil, bytes: UInt64(index) * 150_000_000), home: NSHomeDirectory())
            }
            let ignored = Dictionary(uniqueKeysWithValues: worktrees.enumerated().map { index, row in
                (row.id, FfiIgnored(names: index == 0 ? [".env", ".env.local"] : [], more: 0, unread: nil))
            })
            confirmation = ProjectsCleanCopy.moveConfirmation(worktrees, ignored: ignored)
        case .boardProjectsEmptyTrash:
            // As `EmptyTrashConfirmation.copy` words it on a tool's sheet.
            let now = Date(), day: Int64 = 86_400
            let trash = [("tray-icon", 1.1, 0), ("menu-order", 0.7, 0), ("Screen Recording 2026-11-30.mov", 6.2, 26), ("Xcode_26.xip", 3.4, 40)]
            let items = trash.map { name, gb, days in
                ConfirmationCopy.Section.Item(path: "/Users/fixture/.Trash/\(name)", bytes: UInt64(gb * 1e9),
                                              caption: EmptyTrashConfirmation.since(Int64(now.timeIntervalSince1970) - 60 - Int64(days) * day, now: now))
            }
            var base = ConfirmationCopy(title: "Empty the Trash?",
                                        message: "9 items · 16.2 GB. \(EmptyTrashConfirmation.deletes) \(CleanCopy.emptyTrashReach)",
                                        confirmLabel: "Empty Trash", isDestructive: true)
            base.sections = [ConfirmationCopy.Section(title: EmptyTrashConfirmation.allTitle, amount: "16.2 GB", count: 9, bytes: 16_200_000_000,
                                                      items: items, limit: EmptyTrashConfirmation.listed)]
            base.trashFolder = "/Users/fixture/.Trash"
            confirmation = CleanHistory.naming(CleanHistory.trashed(ProjectsFixture.history(now: Date())) { _ in true }, in: base,
                                               trashBytes: 16_200_000_000, now: now)
        case .boardProjectsConfirm, .boardProjectsConfirmForGood:
            projects.requestClean { copy, _ in confirmation = copy }
            for _ in 0..<100 where confirmation == nil { try await Task.sleep(for: .milliseconds(50)) }
        default: break
        }
        let worst = scene == .boardProjectsMore || scene == .boardProjectsKeptScanning
        let listed = NavigationSections.listed
        let size = worst ? NSSize(width: WindowLayout.minimumWidth, height: BoardLayout.height(rows: 4))
            : NSSize(width: BoardLayout.defaultWindow(listed: listed).width, height: BoardLayout.defaultWindow(listed: listed).height)
        // The history sheet is opened from the Projects sheet, which its crumb names.
        let history = scene == .boardCleanHistory
            ? CleanHistory.sections(ProjectsFixture.history(now: Date()), now: Date()) { _ in true } : []
        var shown = AnyView(BoardView(content: BoardFixture.busy(), openSearch: {})
            .overlay {
                BoardSheetFrame(close: {}) {
                    if scene == .boardInterrupted {
                        BoardInterruptedSheetView(sections: ProjectsFixture.interrupted())
                    } else if scene == .boardCleanHistory {
                        BoardCleanHistorySheetView(content: .runs(history), trail: [BoardCrumbStep(name: BoardProjectsSheet.title, steps: 1)],
                                                   opened: history.first?.rows.first?.id)
                    } else {
                        // Three days after the scan, as the render says.
                        BoardProjectsSheetView(projects: projects, now: Date().addingTimeInterval(3 * 86_400 + 60), finder: .observed("read"),
                                               saved: kept.map { CleanLastScan(bytes: $0.rows.reduce(0) { $0 + $1.bytes }, isLowerBound: false, finishedAt: $0.finishedAt) },
                                               kept: kept,
                                               actions: BoardProjectsSheetView.Actions(history: AgentWorktreesSwitch.isOn ? {} : nil))
                    }
                }
            })
        if let confirmation {
            // The dialog is its own window over the app's (`ConfirmDialog.present`), which no offscreen render captures: the scene draws
            // its card over the sheet on the scrim.
            shown = AnyView(ZStack {
                shown
                Theme.scrim
                ConfirmDialogCard(copy: confirmation, respond: { _ in })
            })
        }
        try await renderInTitledWindow(shown.ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
                                       size: size, to: url, pageScrolls: true)
        projects.cancel()
        running?.cancel()
        AgentWorktreesSwitch.override = nil
        print("Rendered \(scene.rawValue) (\(projects.rows.count) projects, \(projects.ticked.count) folders and \(projects.tickedWorktrees.count) worktrees ticked, phase \(projects.phase), confirmation \(confirmation?.title ?? "none")) to \(url.path)")
    }
}
#endif
