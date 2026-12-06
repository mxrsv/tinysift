import Foundation
import TinyEngine

/// Agent worktrees on the Projects page and its one Clean (spec 2026-12-04-projects-page, D12-D16, AC2, AC3), on `FakeCleanEngine` and
/// `FakeWorktreeEngine`: nothing is read from disk, no git runs and nothing moves.
@MainActor enum ProjectsWorktreeTests {
    private typealias T = CleanTests
    private typealias W = AgentWorktreesTests
    private static let mb: UInt64 = 1_000_000
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let day: Int64 = 86_400

    static func run() async throws {
        try await worktreesSitUnderTheirProjectAndAScanTicksNone()
        try await aProjectTickTakesItsFoldersAndUnlockedWorktreesOnly()
        try await aPartlyTickedRowTicksTheRest()
        try await everyFigureAddsUpTheTickedFoldersAndWorktrees()
        try await clearUnticksHiddenWorktrees()
        try await anUnmeasurableWorktreeIsLeftByAProjectTick()
        try aWorktreeStillMeasuredHoldsClean()
        try await onlyWorktreesTickedAsksNoPreviewAndMovesThem()
        try await bothKindsShowOneDialogThenRunInTurn()
        try await aCancelledDialogChangesNothing()
        try await aWorktreeThatStaysSaysWhy()
        try await aLinkedWorktreeProjectFoldsIntoItsTickableWorktreeOnly()
        try attachMatchesOnlyTheProjectAtTheRepoRoot()
        try await hiddenTickedWorktreesAreListedAndMoved()
        try await aBuildPartThatDoesNotStartLeavesTheWorktrees()
        try await theDialogNamesWhatThePreviewTakes()
        try await theMoveReportDecidesWhatMoved()
        try await aReadBeforeTheConfirmStillMovesTheConfirmedRows()
        try await ticksANewListNoLongerAllowsAreDropped()
        print("PASS: 19 Projects worktree checks (worktrees under their project and none ticked by a scan, a project tick takes folders and "
              + "unlocked worktrees only, a dash ticks the rest, every figure adds up both kinds, Clear unticks hidden worktrees, an unmeasurable "
              + "worktree, a worktree being measured, worktrees alone ask no preview, both kinds one dialog then run in turn, a cancel changes "
              + "nothing, a worktree that stays says why, linked-worktree projects folded only when their worktree can take them, the repo-root "
              + "match, hidden ticks in the dialog and the move, a build part that does not start, the preview's figure, the move report, a "
              + "read before the confirm, ticks a new list drops)")
    }

    // MARK: Fixtures

    private static func root(_ name: String) -> String { "/Users/alice/Code/\(name)" }

    private static func project(_ name: String, sleeping: Bool, outputs: [(String?, String, UInt64)], kept: String? = nil) -> FfiProject {
        let folders = outputs.map {
            FfiProjectOutput(candidateId: $0.0, path: "\(root(name))/\($0.1)", kind: $0.1, sizeBytes: $0.2 * mb, keptReason: kept, inUseBy: nil)
        }
        return FfiProject(root: root(name), name: name, gitRoot: root(name), outputs: folders,
                          totalBytes: folders.filter { $0.keptReason == nil }.reduce(0) { $0 + $1.sizeBytes },
                          lastActivityAt: Int64(now.timeIntervalSince1970) - (sleeping ? 200 : 3) * day, activitySource: .commit,
                          sleeping: sleeping, activityProven: true, linkedWorktree: false)
    }

    private static let projects = [
        project("sleeper", sleeping: true, outputs: [("s-node", "node_modules", 900), ("s-next", ".next", 100)]),
        project("busy", sleeping: false, outputs: [("b-target", "target", 500)]),
        project("tracked", sleeping: false, outputs: [(nil, "dist", 50)], kept: "git tracks files inside it"),
    ]

    private static let categories = [
        T.category("node-modules", risk: .review, candidates: [T.candidate("s-node", risk: .review, size: 900 * mb, path: "\(root("sleeper"))/node_modules")]),
        T.category("build-folders", risk: .review, candidates: [T.candidate("s-next", risk: .review, size: 100 * mb, path: "\(root("sleeper"))/.next")]),
        T.category("rust-targets", risk: .review, candidates: [T.candidate("b-target", risk: .review, size: 500 * mb, path: "\(root("busy"))/target")]),
    ]

    /// sleeper: two that can go and one locked; busy: one Merged; tracked (kept output): one Last change; a repo with no project row.
    private static func list(unmeasured: Bool = false) -> FfiWorktreeList {
        func size(_ value: UInt64) -> UInt64? { unmeasured ? nil : value * mb }
        return FfiWorktreeList(gitMissing: nil, repos: [
            FfiWorktreeRepo(name: "sleeper", gitDir: "\(root("sleeper"))/.git", worktrees: [
                W.worktree("/wt/s-idle", .lastChange(days: 9), bytes: size(100)),
                W.worktree("/wt/s-merged", .merged, bytes: size(400)),
                W.worktree("/wt/s-dirty", .uncommitted, bytes: size(50)),
            ]),
            FfiWorktreeRepo(name: "busy", gitDir: "\(root("busy"))/.git", worktrees: [W.worktree("/wt/b-merged", .merged, bytes: size(200))]),
            FfiWorktreeRepo(name: "tracked", gitDir: "\(root("tracked"))/.git", worktrees: [W.worktree("/wt/t-idle", .lastChange(days: 40), bytes: size(70))]),
            FfiWorktreeRepo(name: "orphan", gitDir: "/Users/alice/Code/orphan/.git", worktrees: [W.worktree("/wt/o-merged", .merged, bytes: size(999))]),
        ])
    }

    private struct Fixture {
        let state: ProjectsState
        let clean: FakeCleanEngine
        let worktrees: FakeWorktreeEngine
        let cleanup: () -> Void
    }

    private static func make(unmeasured: Bool = false, projects extra: [FfiProject] = [], categories: [FfiCleanCategory]? = nil,
                             reads: Bool = true, engine custom: (any WorktreeEngine)? = nil) async -> Fixture {
        let (clean, engine, _, cleanup) = T.make(now: { now })
        // Settings' "move rebuilt items to the Trash": on here, so the build output goes to the Trash as D14's words say.
        clean.setTrashesRebuilt(true)
        await engine.useCategories(categories ?? Self.categories)
        await engine.useProjects(projects + extra)
        let fake = FakeWorktreeEngine(list: list(unmeasured: unmeasured), sizes: [])
        let worktrees = AgentWorktreesState(engine: custom ?? fake, actions: clean.actions)
        let state = ProjectsState(engine: engine, clean: clean, actions: clean.actions, worktrees: worktrees, now: { now })
        state.readsWorktrees = { reads }
        await state.scan()?.value
        return Fixture(state: state, clean: engine, worktrees: fake, cleanup: cleanup)
    }

    private static func row(_ state: ProjectsState, _ name: String) -> ProjectsModel.Row { state.rows.first { $0.name == name }! }

    /// Waits for a confirmed Clean to end: both parts run and the page grouped again.
    private static func settle(_ state: ProjectsState) async throws {
        for _ in 0..<800 where state.cleaning || state.phase != .ready || state.clean.previewLoading || state.worktrees?.isMoving == true {
            try await Task.sleep(for: .milliseconds(5))
        }
        try check(!state.cleaning && state.phase == .ready, "the Clean ended and the page grouped again: \(state.phase)")
    }

    // MARK: Checks

    private static func worktreesSitUnderTheirProjectAndAScanTicksNone() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        try check(state.tickedWorktrees.isEmpty && state.rows.allSatisfy { $0.worktrees.allSatisfy { !$0.ticked } },
                  "a scan ticks no worktree, though the Agents card starts its Merged ones ticked (D15)")
        let sleeper = row(state, "sleeper")
        try check(sleeper.tick == .mixed, "a sleeping project with unlocked worktrees reads partly ticked: \(sleeper.tick)")
        try check(sleeper.worktrees.map(\.id) == ["/wt/s-merged", "/wt/s-idle", "/wt/s-dirty"], "its worktrees, largest first: \(sleeper.worktrees.map(\.id))")
        let dirty = sleeper.worktrees[2]
        try check(dirty.locked && dirty.status == "Uncommitted" && dirty.lockReason == "It has changes that are not committed",
                  "a locked worktree carries the app's words: \(dirty)")
        try check(sleeper.worktreeIDs == ["/wt/s-idle", "/wt/s-merged"], "the row's tick takes only the unlocked ones: \(sleeper.worktreeIDs)")
        try check(!state.rows.flatMap(\.worktrees).contains { $0.id == "/wt/o-merged" }, "a repo with no project row is not shown")
        try check(row(state, "tracked").tick == .off, "a kept project with an unlocked worktree can still be ticked")
        try check(fixture.worktrees.counts.list >= 1, "the scan read the worktree list")
    }

    private static func aProjectTickTakesItsFoldersAndUnlockedWorktreesOnly() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(row: row(state, "sleeper"))
        try check(row(state, "sleeper").tick == .on, "the click ticked the rest")
        try check(state.ticked == ["s-node", "s-next"] && state.tickedWorktrees == ["/wt/s-idle", "/wt/s-merged"],
                  "its folders and unlocked worktrees: \(state.ticked.sorted()) \(state.tickedWorktrees.sorted())")
        state.toggle(worktree: "/wt/s-dirty")
        state.toggle(worktree: "/wt/o-merged")
        try check(!state.tickedWorktrees.contains("/wt/s-dirty") && !state.tickedWorktrees.contains("/wt/o-merged"),
                  "a hand tick never reaches a locked or unshown worktree")
        state.toggle(row: row(state, "sleeper"))
        try check(state.ticked.isEmpty && state.tickedWorktrees.isEmpty, "a click on a full row unticks all of it")
        state.toggle(worktree: "/wt/b-merged")
        try check(state.tickedWorktrees == ["/wt/b-merged"] && state.ticked.isEmpty, "a worktree row ticks only itself")
        try check(row(state, "busy").tick == .mixed, "and its project reads partly ticked")
    }

    private static func aPartlyTickedRowTicksTheRest() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(worktree: "/wt/s-idle")
        try check(row(state, "sleeper").tick == .mixed, "folders and one worktree: still a dash")
        state.toggle(row: row(state, "sleeper"))
        try check(row(state, "sleeper").tick == .on && state.tickedWorktrees == ["/wt/s-idle", "/wt/s-merged"], "a dash then a click ticks all")
    }

    private static func everyFigureAddsUpTheTickedFoldersAndWorktrees() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        var totals = state.totals
        try check(totals.pickedBytes == 1000 * mb && totals.pickedWorktrees == 0, "after a scan: the sleeping folders only: \(totals)")
        // Stays: busy's target, every unlocked worktree (the kept project's one too), never a locked or unshown one.
        try check(totals.staysBytes == (500 + 400 + 100 + 200 + 70) * mb, "what stays: \(totals.staysBytes)")
        try check(row(state, "sleeper").bytes == 1500 * mb && row(state, "tracked").bytes == 70 * mb, "a row's size is what its tick takes")
        state.toggle(worktree: "/wt/s-merged")
        state.toggle(worktree: "/wt/t-idle")
        totals = state.totals
        try check(totals.pickedBytes == 1470 * mb && totals.pickedWorktrees == 2 && totals.pickedWorktreeBytes == 470 * mb
                  && totals.pickedOutputBytes == 1000 * mb, "hero: folders plus worktrees: \(totals)")
        try check(totals.staysBytes == (500 + 100 + 200) * mb, "a kept project's ticked worktree leaves Stays: \(totals.staysBytes)")
        try check(state.scope.bytes == totals.pickedOutputBytes, "Clean's own scope is the build output part: \(state.scope.bytes)")
        try check(state.sidebarFigure == SmartCleanBand.sidebarFigure(bytes: 1470 * mb, mark: .exact), "the sidebar mark is the same sum: \(state.sidebarFigure ?? "nil")")
        var shown: ConfirmationCopy?
        state.requestClean { copy, decide in shown = copy; decide(false) }
        for _ in 0..<400 where shown == nil { try await Task.sleep(for: .milliseconds(5)) }
        try check(shown?.title == "Move \(ProjectsCleanCopy.amount(totals.pickedBytes)) to Trash?", "the dialog's title is the button's figure: \(shown?.title ?? "nil")")
        try check(shown?.paths == ["/wt/s-merged", "/wt/t-idle"], "it lists the ticked worktrees' folders only: \(shown?.paths ?? [])")
        try await settle(state)
        // With the switch off, Clean removes build output for good: the dialog says Clean, in red, never the Trash for it.
        state.clean.setTrashesRebuilt(false)
        shown = nil
        state.requestClean { copy, decide in shown = copy; decide(false) }
        for _ in 0..<400 where shown == nil { try await Task.sleep(for: .milliseconds(5)) }
        try check(shown?.title == "Clean \(ProjectsCleanCopy.amount(1000 * mb))?" && shown?.isDestructive == true,
                  "a permanent build-output part makes the dialog Clean, naming only what is removed for good: \(shown?.title ?? "nil")")
        try check(shown?.note == ProjectsCleanCopy.worktreeNote && shown?.message.contains("2 worktrees, \(ProjectsCleanCopy.amount(470 * mb)), go to the Trash") == true,
                  "the worktrees keep their own Trash sentence and note: \(shown?.message ?? "")")
        try await settle(state)
    }

    private static func clearUnticksHiddenWorktrees() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(row: row(state, "busy"))
        state.toggle(worktree: "/wt/s-merged")
        state.setFilter(.sleeping)
        try check(state.hiddenPicks == 1 && state.hiddenWorktreePicks == 1, "one hidden project, one hidden worktree: \(state.hiddenPicks) \(state.hiddenWorktreePicks)")
        state.clearHidden()
        try check(!state.ticked.contains("b-target") && !state.tickedWorktrees.contains("/wt/b-merged"), "Clear unticks the hidden folder and worktree")
        try check(state.ticked == ["s-node", "s-next"] && state.tickedWorktrees == ["/wt/s-merged"], "and leaves what the filter shows")
        try check(state.hiddenPicks == 0 && state.hiddenWorktreePicks == 0, "nothing hidden is ticked any more")
    }

    /// Sizing ended without a size: a project click leaves the worktree, a hand tick holds Clean with its own words until unticked.
    private static func anUnmeasurableWorktreeIsLeftByAProjectTick() async throws {
        let fixture = await make(unmeasured: true)
        defer { fixture.cleanup() }
        let state = fixture.state
        let merged = row(state, "sleeper").worktrees.first { $0.id == "/wt/s-merged" }
        try check(merged?.unmeasurable == true && merged?.bytes == nil, "core gave it no size: \(String(describing: merged))")
        try check(row(state, "sleeper").tick == .on && row(state, "sleeper").worktreeIDs.isEmpty, "the project tick does not take it")
        state.toggle(row: row(state, "sleeper"))
        state.toggle(row: row(state, "sleeper"))
        try check(state.tickedWorktrees.isEmpty && state.cleanHeld == nil, "a project click never ticks it: \(state.tickedWorktrees)")
        state.toggle(worktree: "/wt/s-merged")
        try check(state.totals.unmeasurableWorktrees && state.cleanHeld == ProjectsCleanCopy.unmeasurable, "a hand tick holds Clean: \(state.cleanHeld ?? "nil")")
        var shown = false
        state.requestClean { _, _ in shown = true }
        try check(!shown, "and no dialog opens")
        state.toggle(worktree: "/wt/s-merged")
        try check(state.cleanHeld == nil, "unticked, Clean can go: \(state.cleanHeld ?? "nil")")
    }

    /// Sizes still being read: a ticked worktree without a size holds Clean until it is measured (as the Agents card waits).
    private static func aWorktreeStillMeasuredHoldsClean() throws {
        let project = projects[0]
        let group = AgentWorktreesModel(list: list(unmeasured: true)).groups[0]
        let attached = ProjectsModel.attach([group], to: [project], sized: false)
        try check(attached[project.root]?.allSatisfy { !$0.unmeasurable } == true, "not sized yet: none is unmeasurable")
        let totals = ProjectsModel.totals([project], ticked: [], worktrees: attached, tickedWorktrees: ["/wt/s-merged"])
        try check(totals.unmeasuredWorktrees && !totals.unmeasurableWorktrees && totals.pickedWorktrees == 1, "it waits for its size: \(totals)")
    }

    private static func onlyWorktreesTickedAsksNoPreviewAndMovesThem() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(row: row(state, "sleeper"))
        state.toggle(row: row(state, "sleeper"))
        state.toggle(worktree: "/wt/s-merged")
        try check(state.cleanHeld == nil, "worktrees alone can be cleaned: \(state.cleanHeld ?? "nil")")
        // Core's list after the move no longer has it.
        var after = list()
        after.repos[0].worktrees.removeAll { $0.path == "/wt/s-merged" }
        fixture.worktrees.listed = after
        var shown: ConfirmationCopy?
        state.requestClean { copy, decide in shown = copy; decide(true) }
        try check(shown?.message.contains("build output") == false && shown?.paths == ["/wt/s-merged"], "the dialog names only the worktree")
        try await settle(state)
        let previews = await fixture.clean.previewRequests
        try check(previews.isEmpty, "no Clean preview was asked for: \(previews)")
        try check(fixture.worktrees.moves == [["/wt/s-merged"]], "exactly the ticked worktree moved: \(fixture.worktrees.moves)")
        try check(state.problem == nil && state.cleanedBytes == 400 * mb, "nothing stayed, and Done counts it: \(state.cleanedBytes ?? 0)")
        try check(!state.actions.isRunning, "the shared guard is free again")
    }

    private static func bothKindsShowOneDialogThenRunInTurn() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(worktree: "/wt/s-merged")
        await fixture.clean.holdRemoval()
        var dialogs = 0
        var answer: (@MainActor (Bool) -> Void)?
        state.requestClean { _, decide in dialogs += 1; answer = decide }
        for _ in 0..<400 where answer == nil { try await Task.sleep(for: .milliseconds(5)) }
        let asked = await fixture.clean.previewRequests.last
        try check(asked.map(Set.init) == ["s-node", "s-next"], "the preview lists the ticked folders only: \(asked ?? [])")
        answer?(true)
        for _ in 0..<400 where await fixture.clean.executed.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        try check(state.cleaning && fixture.worktrees.moves.isEmpty, "while the build output runs, no worktree moves and the page is cleaning")
        await fixture.clean.releaseRemoval()
        for _ in 0..<800 where fixture.worktrees.moves.isEmpty {
            try check(state.cleaning, "cleaning holds between the two parts")
            try await Task.sleep(for: .milliseconds(2))
        }
        try await settle(state)
        try check(dialogs == 1, "one dialog for both kinds: \(dialogs)")
        try check(fixture.worktrees.moves == [["/wt/s-merged"]], "then the worktree moved: \(fixture.worktrees.moves)")
        let runs = await fixture.clean.executed.count
        try check(runs == 1, "the build output ran once: \(runs)")
    }

    private static func aCancelledDialogChangesNothing() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(worktree: "/wt/s-merged")
        let before = (state.ticked, state.tickedWorktrees)
        var answered = false
        state.requestClean { _, decide in decide(false); answered = true }
        for _ in 0..<400 where !answered || state.clean.pendingConfirmation != nil || state.clean.previewLoading {
            try await Task.sleep(for: .milliseconds(5))
        }
        try check(state.ticked == before.0 && state.tickedWorktrees == before.1, "a cancel keeps every tick: \(state.ticked.sorted())")
        let executed = await fixture.clean.executed
        try check(!state.cleaning && fixture.worktrees.moves.isEmpty && executed.isEmpty, "and nothing ran")
        var onlyWorktrees = false
        state.toggle(row: row(state, "sleeper"))
        state.toggle(row: row(state, "sleeper"))
        state.toggle(worktree: "/wt/b-merged")
        state.requestClean { _, decide in decide(false); onlyWorktrees = true }
        try check(onlyWorktrees && !state.cleaning && fixture.worktrees.moves.isEmpty, "nor for worktrees alone")
    }

    private static func aWorktreeThatStaysSaysWhy() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        let report = FfiWorktreeMoveReport(results: [FfiWorktreeMoveResult(path: "/wt/b-merged", outcome: .gone)], pruneFailures: [], stopped: nil)
        fixture.worktrees.report = report
        state.toggle(worktree: "/wt/b-merged")
        state.requestClean { _, decide in decide(true) }
        try await settle(state)
        let line = AgentWorktreesMoveCopy.line(report, titles: ["/wt/b-merged": "/wt/b-merged"])
        try check(line != nil && state.problem == line, "the move's one line reaches the page: \(state.problem ?? "nil")")
        let ran = await fixture.clean.executed.count
        try check(ran == 1, "and the build output still ran: \(ran)")
    }

    // MARK: Second pass (review findings)

    private static func linked(_ path: String, node id: String, _ size: UInt64) -> FfiProject {
        FfiProject(root: path, name: "sleeper · \(URL(fileURLWithPath: path).lastPathComponent)", gitRoot: path,
                   outputs: [FfiProjectOutput(candidateId: id, path: "\(path)/node_modules", kind: "node_modules", sizeBytes: size * mb,
                                              keptReason: nil, inUseBy: nil)],
                   totalBytes: size * mb, lastActivityAt: Int64(now.timeIntervalSince1970) - 200 * day, activitySource: .commit,
                   sleeping: true, activityProven: true, linkedWorktree: true)
    }

    /// Two linked worktrees core lists as projects: one under a tickable worktree, one under a locked one.
    private static let linkedProjects = [linked("/wt/s-merged", node: "l-merged", 300), linked("/wt/s-dirty", node: "l-dirty", 30)]
    private static let linkedCategories = [
        T.category("node-modules", risk: .review, candidates: [
            T.candidate("s-node", risk: .review, size: 900 * mb, path: "\(root("sleeper"))/node_modules"),
            T.candidate("l-merged", risk: .review, size: 300 * mb, path: "/wt/s-merged/node_modules"),
            T.candidate("l-dirty", risk: .review, size: 30 * mb, path: "/wt/s-dirty/node_modules")]),
        T.category("build-folders", risk: .review, candidates: [T.candidate("s-next", risk: .review, size: 100 * mb, path: "\(root("sleeper"))/.next")]),
        T.category("rust-targets", risk: .review, candidates: [T.candidate("b-target", risk: .review, size: 500 * mb, path: "\(root("busy"))/target")]),
    ]

    /// B1: a flagged project folds into its worktree row only when that row can be ticked and has a size; otherwise it stays a row,
    /// and no figure counts a worktree and its folded project both.
    private static func aLinkedWorktreeProjectFoldsIntoItsTickableWorktreeOnly() async throws {
        let fixture = await make(projects: linkedProjects, categories: linkedCategories)
        defer { fixture.cleanup() }
        let state = fixture.state
        let names = state.rows.map(\.id)
        try check(!names.contains("/wt/s-merged"), "a flagged project under a tickable worktree is not a row: \(names)")
        try check(names.contains("/wt/s-dirty"), "a flagged project under a locked worktree stays a row: \(names)")
        try check(state.ticked == ["s-node", "s-next", "l-dirty"], "the folded one's folder is never ticked, the kept row's is: \(state.ticked.sorted())")
        var totals = state.totals
        try check(totals.pickedBytes == 1030 * mb, "the hero counts the folded folder nowhere: \(totals.pickedBytes)")
        try check(totals.staysBytes == (500 + 400 + 100 + 200 + 70) * mb, "Stays counts the worktree once, the locked one not at all: \(totals.staysBytes)")
        state.toggle(row: row(state, "sleeper"))
        totals = state.totals
        try check(totals.pickedBytes == (1030 + 400 + 100) * mb && state.scope.candidateIDs == ["s-node", "s-next", "l-dirty"],
                  "the worktree's size holds its output; Clean's scope never names it: \(state.scope.candidateIDs.sorted())")
        state.toggle(worktree: "/wt/s-dirty")
        try check(!state.tickedWorktrees.contains("/wt/s-dirty"), "the locked worktree never ticks, so its kept row is never taken twice")

        let off = await make(projects: linkedProjects, categories: linkedCategories, reads: false)
        defer { off.cleanup() }
        try check(off.state.rows.map(\.id).contains("/wt/s-merged") && off.state.ticked.contains("l-merged"),
                  "with no worktree list the flagged project stays a row and can be cleaned")
    }

    /// S7: a worktree belongs only to the project at its repo's root.
    private static func attachMatchesOnlyTheProjectAtTheRepoRoot() throws {
        func project(_ root: String, git: String?) -> FfiProject {
            FfiProject(root: root, name: root, gitRoot: git, outputs: [], totalBytes: 0, lastActivityAt: nil, activitySource: .commit,
                       sleeping: false, activityProven: true, linkedWorktree: false)
        }
        func group(_ gitDir: String) -> AgentWorktreeGroup {
            AgentWorktreeGroup(id: gitDir, name: gitDir, rows: [AgentWorktreesCopy.row(W.worktree("\(gitDir)-wt", .merged, bytes: 1), home: "")])
        }
        let dotfiles = ProjectsModel.attach([group("/Users/alice/.git")], to: [project("/Users/alice/Code/loose", git: "/Users/alice")])
        try check(dotfiles.isEmpty, "a home dotfiles repo captures no project: \(dotfiles.keys)")
        let package = project("/r/mono/packages/web", git: "/r/mono")
        try check(ProjectsModel.attach([group("/r/mono/.git")], to: [package]).isEmpty, "a package deep in a monorepo does not own its worktrees")
        let atRoot = ProjectsModel.attach([group("/r/mono/.git")], to: [package, project("/r/mono/", git: "/r/mono")])
        try check(atRoot.keys.sorted() == ["/r/mono/"], "the project at the repo root does: \(atRoot.keys.sorted())")
    }

    /// S1: with the Sleeping filter on, hidden ticked worktrees are the ones the dialog lists and the move takes.
    private static func hiddenTickedWorktreesAreListedAndMoved() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(row: row(state, "sleeper"))
        state.toggle(row: row(state, "sleeper"))
        state.toggle(worktree: "/wt/b-merged")
        state.setFilter(.sleeping)
        try check(!state.rows.contains { $0.name == "busy" } && state.totals.pickedWorktrees == 1, "busy is hidden, its worktree still ticked")
        var shown: ConfirmationCopy?
        state.requestClean { copy, decide in shown = copy; decide(true) }
        try check(shown?.paths == ["/wt/b-merged"] && shown?.title == "Move \(ProjectsCleanCopy.amount(200 * mb)) to Trash?",
                  "the dialog lists the hidden worktree: \(shown?.paths ?? [])")
        try await settle(state)
        try check(fixture.worktrees.moves == [["/wt/b-merged"]], "and the move takes it: \(fixture.worktrees.moves)")
    }

    /// S2: a build part that does not start skips the worktrees and says why; a preview that fails says why too.
    private static func aBuildPartThatDoesNotStartLeavesTheWorktrees() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(worktree: "/wt/s-merged")
        var answer: (@MainActor (Bool) -> Void)?
        state.requestClean { _, decide in answer = decide }
        for _ in 0..<400 where answer == nil { try await Task.sleep(for: .milliseconds(5)) }
        let other = UUID()
        try check(state.actions.beginTracked(other, summary: "Another action"), "another action takes the guard while the dialog is open")
        answer?(true)
        state.actions.endTracked(other)
        try await Task.sleep(for: .milliseconds(20))
        let executed = await fixture.clean.executed
        try check(executed.isEmpty && fixture.worktrees.moves.isEmpty && !state.cleaning, "neither part ran: \(fixture.worktrees.moves)")
        try check(state.problem != nil, "and the page says why")
        try check(state.ticked == ["s-node", "s-next"] && state.tickedWorktrees == ["/wt/s-merged"], "every tick stays")

        await fixture.clean.failPreview(with: .PreviewInvalid(detail: "gone"))
        var opened = false
        state.requestClean { _, _ in opened = true }
        for _ in 0..<400 where state.problem == nil || state.clean.previewLoading { try await Task.sleep(for: .milliseconds(5)) }
        try check(!opened && state.problem != nil && fixture.worktrees.moves.isEmpty, "a failed preview opens nothing and says why: \(state.problem ?? "nil")")
    }

    /// S3: the build-output figure and its marks are the fresh preview's, not the scan's.
    private static func theDialogNamesWhatThePreviewTakes() async throws {
        var categories = Self.categories
        categories[0] = T.category("node-modules", risk: .review, candidates: [
            T.candidate("s-node", risk: .review, size: 950 * mb, path: "\(root("sleeper"))/node_modules", upperBound: true)])
        let fixture = await make(categories: categories)
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(worktree: "/wt/s-merged")
        try check(state.totals.pickedOutputBytes == 1000 * mb, "the scan says 1 GB of build output")
        var shown: ConfirmationCopy?
        var split: HeroFigures.CleanSplit?
        state.requestClean { copy, decide in shown = copy; split = state.clean.selectionSplit; decide(false) }
        for _ in 0..<400 where shown == nil { try await Task.sleep(for: .milliseconds(5)) }
        let marks = split?.uncertainty ?? CleanSizeUncertainty()
        try check(marks.upperBound, "the preview marks its size an upper bound")
        try check(shown?.title == "Move \(ProjectsCleanCopy.amount(1450 * mb, marks)) to Trash?", "the title is the preview's plus the worktree: \(shown?.title ?? "nil")")
        try check(shown?.message.hasPrefix("\(ProjectsCleanCopy.amount(1050 * mb, marks)) of build output") == true, "and so is the sentence: \(shown?.message ?? "")")
        try await settle(state)
    }

    /// S4: what moved and the line come from core's report; a list read that fails after it changes neither, and Done waits for both parts.
    private static func theMoveReportDecidesWhatMoved() async throws {
        let engine = RelistFailingEngine(list: list(), report: FfiWorktreeMoveReport(results: [
            FfiWorktreeMoveResult(path: "/wt/s-merged", outcome: .moved), FfiWorktreeMoveResult(path: "/wt/s-idle", outcome: .gone)],
            pruneFailures: [], stopped: nil))
        let fixture = await make(engine: engine)
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(row: row(state, "sleeper"))
        state.toggle(row: row(state, "sleeper"))
        state.toggle(worktree: "/wt/s-merged")
        state.toggle(worktree: "/wt/s-idle")
        engine.failsLists = true
        engine.holds = true
        state.requestClean { _, decide in decide(true) }
        for _ in 0..<400 where !engine.isHolding { try await Task.sleep(for: .milliseconds(5)) }
        try check(state.cleaning && state.cleanedBytes == nil, "Done has no figure while the worktrees still move")
        engine.release()
        try await settle(state)
        try check(state.cleanedBytes == 400 * mb, "only the worktree the report moved counts: \(state.cleanedBytes ?? 0)")
        try check(state.problem?.hasPrefix("/wt/s-idle stayed.") == true, "the report's line stands though the list read failed: \(state.problem ?? "nil")")
    }

    /// S5: a list read between the press and the confirm (a new commit, a size gone) still moves exactly the confirmed rows, as shown,
    /// and the Agents card's ticks are never touched.
    private static func aReadBeforeTheConfirmStillMovesTheConfirmedRows() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        guard let worktrees = state.worktrees else { throw CheckFailure(message: "no worktree state") }
        state.toggle(row: row(state, "sleeper"))
        state.toggle(row: row(state, "sleeper"))
        state.toggle(worktree: "/wt/s-merged")
        let cardTicks = worktrees.model.ticked
        var answer: (@MainActor (Bool) -> Void)?
        state.requestClean { _, decide in answer = decide }
        var changed = list(unmeasured: true)
        changed.repos[0].worktrees[1] = W.worktree("/wt/s-merged", head: "9d8e7f6a5b4c3d2e1f00", .merged)
        fixture.worktrees.listed = changed
        await worktrees.open(sessions: []).value
        answer?(true)
        try await settle(state)
        let head = W.worktree("x", .merged).head
        try check(fixture.worktrees.moveItems == [[FfiWorktreeMoveItem(path: "/wt/s-merged", branch: "/wt/s-merged", head: head)]],
                  "the confirmed row moves with the commit the dialog showed: \(fixture.worktrees.moveItems)")
        try check(worktrees.model.ticked == AgentWorktreesModel(list: changed).ticked && cardTicks.contains("/wt/b-merged"),
                  "the card's ticks are its own: \(worktrees.model.ticked.sorted())")
    }

    /// A new list drops a tick it no longer allows for good: a worktree that became locked, or a path git reused for another commit.
    private static func ticksANewListNoLongerAllowsAreDropped() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        guard let worktrees = state.worktrees else { throw CheckFailure(message: "no worktree state") }
        state.toggle(worktree: "/wt/s-merged")
        state.toggle(worktree: "/wt/s-idle")
        var next = list()
        next.repos[0].worktrees[0] = W.worktree("/wt/s-idle", head: "0000000000aaaaaaaaaa", .lastChange(days: 1), bytes: 100 * mb)
        next.repos[0].worktrees[1] = W.worktree("/wt/s-merged", .uncommitted, bytes: 400 * mb)
        fixture.worktrees.listed = next
        await worktrees.open(sessions: []).value
        try check(state.tickedWorktrees.isEmpty, "locked now, or another commit at the path: no tick: \(state.tickedWorktrees)")
        fixture.worktrees.listed = list()
        await worktrees.open(sessions: []).value
        try check(state.tickedWorktrees.isEmpty, "and the tick does not come back with the old list")
    }
}

/// A worktree engine whose list reads can be made to fail and whose move can be held, for the report-driven checks.
private final class RelistFailingEngine: WorktreeEngine, @unchecked Sendable {
    private let lock = NSLock()
    private let list: FfiWorktreeList
    private let report: FfiWorktreeMoveReport
    private var failing = false
    private var holding = false
    private var waiting: CheckedContinuation<Void, Never>?

    init(list: FfiWorktreeList, report: FfiWorktreeMoveReport) {
        self.list = list
        self.report = report
    }

    var failsLists: Bool {
        get { lock.withLock { failing } }
        set { lock.withLock { failing = newValue } }
    }
    var holds: Bool {
        get { lock.withLock { holding } }
        set { lock.withLock { holding = newValue } }
    }
    var isHolding: Bool { lock.withLock { waiting != nil } }

    func release() { lock.withLock { () -> CheckedContinuation<Void, Never>? in defer { waiting = nil }; return waiting }?.resume() }

    func worktreeRemember(_ sessions: [FfiAgentProcess]) async {}

    func worktreeList(_ sessions: [FfiAgentProcess]) async throws -> FfiWorktreeList {
        if failsLists { throw FfiError.Io(detail: "git worktree list failed") }
        return list
    }

    func worktreeSizes() async -> [FfiWorktreeSize] { [] }

    func worktreeMove(_ items: [FfiWorktreeMoveItem], sessions: [FfiAgentProcess], token: CancellationToken,
                      progress: any ProgressListener) async throws -> FfiWorktreeMoveReport {
        if holds { await withCheckedContinuation { continuation in lock.withLock { waiting = continuation } } }
        return report
    }
}
