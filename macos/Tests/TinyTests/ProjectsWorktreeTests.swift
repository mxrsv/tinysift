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
        try await anUnmeasuredWorktreeHoldsClean()
        try await onlyWorktreesTickedAsksNoPreviewAndMovesThem()
        try await bothKindsShowOneDialogThenRunInTurn()
        try await aCancelledDialogChangesNothing()
        try await aWorktreeThatStaysSaysWhy()
        print("PASS: 10 Projects worktree checks (worktrees under their project and none ticked by a scan, a project tick takes folders and "
              + "unlocked worktrees only, a dash ticks the rest, every figure adds up both kinds, Clear unticks hidden worktrees, an unmeasured "
              + "worktree holds Clean, worktrees alone ask no preview, both kinds one dialog then run in turn, a cancel changes nothing, a "
              + "worktree that stays says why)")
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

    private static func make(unmeasured: Bool = false) async -> Fixture {
        let (clean, engine, _, cleanup) = T.make(now: { now })
        // Settings' "move rebuilt items to the Trash": on here, so the build output goes to the Trash as D14's words say.
        clean.setTrashesRebuilt(true)
        await engine.useCategories(categories)
        await engine.useProjects(projects)
        let worktreeEngine = FakeWorktreeEngine(list: list(unmeasured: unmeasured), sizes: [])
        let worktrees = AgentWorktreesState(engine: worktreeEngine, actions: clean.actions)
        let state = ProjectsState(engine: engine, clean: clean, actions: clean.actions, worktrees: worktrees, now: { now })
        await state.scan()?.value
        return Fixture(state: state, clean: engine, worktrees: worktreeEngine, cleanup: cleanup)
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
        try check(shown?.title == "Clean \(ProjectsCleanCopy.amount(totals.pickedBytes))?" && shown?.isDestructive == true,
                  "a permanent build-output part makes the dialog Clean: \(shown?.title ?? "nil")")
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

    private static func anUnmeasuredWorktreeHoldsClean() async throws {
        let fixture = await make(unmeasured: true)
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(row: row(state, "sleeper"))
        state.toggle(row: row(state, "sleeper"))
        try check(state.cleanHeld == ProjectsCleanCopy.nothingTicked, "nothing ticked: \(state.cleanHeld ?? "nil")")
        state.toggle(worktree: "/wt/s-merged")
        try check(state.totals.unmeasuredWorktrees && state.cleanHeld == ProjectsCleanCopy.measuring, "an unmeasured tick holds Clean: \(state.cleanHeld ?? "nil")")
        var shown = false
        state.requestClean { _, _ in shown = true }
        try check(!shown, "and no dialog opens")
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
}
