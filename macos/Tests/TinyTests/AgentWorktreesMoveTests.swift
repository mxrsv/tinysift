import Foundation
import TinyEngine

/// Agent worktrees' Move to Trash: nothing moves without confirmation, the confirmation names each row,
/// the move holds the shared action guard so Clean and scans wait, rows leave as each moves, and a partial failure names
/// its cause in one line. The fake core never runs git or moves a file.
@MainActor enum AgentWorktreesMoveTests {
    static func run() async throws {
        try await nothingMovesWithoutItsConfirmation()
        try await theMoveSendsEachRowAsTheDialogShowedIt()
        try theConfirmationSaysWhatTheSpecSays()
        try await theMoveHoldsTheSharedActionGuard()
        try await rowsLeaveAsEachMovesAndAPartialFailureNamesItsCause()
        print("PASS: 5 Agent worktrees move checks (no move without its confirmation, each row sent as the dialog showed it, "
            + "the confirmation's words, the shared action guard, rows leaving and the partial failure line)")
    }

    private typealias Base = AgentWorktreesTests

    /// A state listed from `Base.list` with every size measured: m1 and m2 (Merged) ticked.
    private static func listed(_ engine: FakeWorktreeEngine, actions: ActionState = Base.actions()) async -> AgentWorktreesState {
        let state = AgentWorktreesState(engine: engine, actions: actions)
        await state.open(sessions: []).value
        return state
    }

    /// Presses Move to Trash and returns what the dialog would show, with its id.
    private static func press(_ state: AgentWorktreesState) -> (copy: ConfirmationCopy, id: UUID)? {
        var shown: (ConfirmationCopy, UUID)?
        state.requestMove { shown = ($0, $1) }
        return shown
    }

    private static func nothingMovesWithoutItsConfirmation() async throws {
        let engine = FakeWorktreeEngine(list: Base.list, sizes: [])
        let state = await listed(engine)
        try check(state.finishConfirmation(true, id: UUID()) == nil, "an answer to no confirmation starts nothing")
        let cancelled = try require(press(state))
        try check(state.finishConfirmation(false, id: cancelled.id) == nil, "Cancel starts nothing")
        try check(state.finishConfirmation(true, id: cancelled.id) == nil, "a cancelled confirmation cannot be answered again")
        for _ in 0..<20 { state.remember([]) }
        await state.open(sessions: []).value
        try check(engine.moves.isEmpty, "samples, openings and a cancelled dialog never move (AC-W5): \(engine.moves)")

        let confirmed = try require(press(state))
        await state.finishConfirmation(true, id: confirmed.id)?.value
        try check(engine.moves == [["m1", "m2"]], "the confirmed rows move, once: \(engine.moves)")
        try check(state.finishConfirmation(true, id: confirmed.id) == nil && engine.moves.count == 1, "a confirmation runs once")
    }

    /// The page lists again while the dialog is open (a row on another commit or branch now): core still gets each confirmed row's
    /// branch and commit as the dialog showed them, so it refuses a row that changed instead of moving one the user never saw.
    private static func theMoveSendsEachRowAsTheDialogShowedIt() async throws {
        let engine = FakeWorktreeEngine(list: Base.list, sizes: [])
        let state = await listed(engine)
        let shown = try require(press(state))
        engine.listed = FfiWorktreeList(gitMissing: nil, repos: [
            FfiWorktreeRepo(name: "deck", gitDir: "/r/deck/.git", worktrees: [
                Base.worktree("m1", head: "9d8e7f6a5b4c3d2e1f00", .merged, bytes: 300),
                Base.worktree("m2", branch: "agent/renamed", .merged, bytes: 200),
            ]),
        ])
        await state.open(sessions: []).value
        try check(state.model.rows.first { $0.id == "m1" }?.head == "9d8e7f6a5b4c3d2e1f00", "the card shows the new list")
        await state.finishConfirmation(true, id: shown.id)?.value
        let head = Base.worktree("m1", .merged).head
        try check(engine.moveItems == [[FfiWorktreeMoveItem(path: "m1", branch: "m1", head: head),
                                        FfiWorktreeMoveItem(path: "m2", branch: "m2", head: head)]],
                  "the confirmed branch and commit reach core, not the new list's: \(engine.moveItems)")
    }

    private static func theConfirmationSaysWhatTheSpecSays() throws {
        let model = AgentWorktreesModel(list: Base.list, home: "/Users/me")
        let copy = AgentWorktreesMoveCopy.confirmation(model.selectedByRepo, bytes: try require(model.selectedBytes))
        try check(copy.title == "Move 2 worktrees to the Trash?", "UG-W10's title: \(copy.title)")
        try check(copy.message == "deck · m1, deck · m2. Space frees when you empty the Trash. Git forgets these worktrees, so Put Back "
            + "restores the files only.", "UG-W10's body lists repo · branch for each: \(copy.message)")
        try check(copy.confirmLabel == "Move to Trash \(ResourceFormat.fileBytes(500))" && copy.cancelLabel == "Cancel",
                  "Cancel and Move to Trash <size>: \(copy.confirmLabel)")
        let one = AgentWorktreesMoveCopy.confirmation(Array(model.selectedByRepo.prefix(1)), bytes: 300)
        try check(one.title == "Move 1 worktree to the Trash?", "one worktree reads singular: \(one.title)")
    }

    private static func theMoveHoldsTheSharedActionGuard() async throws {
        let engine = FakeWorktreeEngine(list: Base.list, sizes: [])
        engine.holds = true
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-worktrees-\(UUID().uuidString)")
        let app = AppState(worktreeEngine: engine, markerDirectory: directory)
        await app.worktrees.open(sessions: []).value
        let confirmed = try require(press(app.worktrees))
        let run = app.worktrees.finishConfirmation(true, id: confirmed.id)
        for _ in 0..<400 where !engine.isHolding { try await Task.sleep(for: .milliseconds(5)) }
        try check(app.actions.isRunning && app.worktrees.isMoving, "the move holds the shared action guard (UG-W11)")
        try check(InFlightMarker(directory: directory).pending.map(\.summary) == ["Move 2 worktrees to the Trash"],
                  "and its in-flight marker is written before core is asked")
        try check(app.runningWrite(besides: .clean) == "the worktree move" && app.clean.scanBlocked && app.largeFiles.scanBlocked
                  && app.storage.scanBlocked, "a Clean, Large Files or Storage scan waits for it")
        try check(app.clean.requestMove() == nil, "a Clean cannot start beside it")
        try check(press(app.worktrees) == nil, "nor another move")
        engine.release()
        await run?.value
        try check(!app.actions.isRunning && InFlightMarker(directory: directory).pending.isEmpty && app.runningWrite(besides: .clean) == nil,
                  "the guard and the marker are released after it")

        // Another action holding the guard: the press says so and no dialog opens.
        let tracked = UUID()
        _ = app.actions.beginTracked(tracked, summary: "Quit something")
        await app.worktrees.open(sessions: []).value
        try check(press(app.worktrees) == nil && app.worktrees.model.problem == ActionCopy.busy.text, "a busy guard opens no dialog")
        app.actions.endTracked(tracked)
    }

    private static func rowsLeaveAsEachMovesAndAPartialFailureNamesItsCause() async throws {
        let engine = FakeWorktreeEngine(list: Base.list, sizes: [])
        engine.holds = true
        engine.report = FfiWorktreeMoveReport(results: [
            FfiWorktreeMoveResult(path: "m1", outcome: .moved),
            FfiWorktreeMoveResult(path: "m2", outcome: .locked(status: .uncommitted)),
        ], pruneFailures: [], stopped: nil)
        let state = await listed(engine)
        let confirmed = try require(press(state))
        let run = state.finishConfirmation(true, id: confirmed.id)
        for _ in 0..<400 where !(engine.isHolding && state.model.moving?.done == 1) { try await Task.sleep(for: .milliseconds(5)) }
        try check(!state.model.rows.contains { $0.id == "m1" } && state.model.rows.contains { $0.id == "m2" },
                  "a moved row leaves at once, the rest stay while the move runs")
        try check(state.model.moving.map(AgentWorktreesMoveCopy.moving) == "Moving 2 of 2…" && !state.model.canMove,
                  "the button counts the move and cannot be pressed again")
        let listsBefore = engine.counts.list
        engine.release()
        await run?.value
        try check(state.model.problem == "m2 stayed. It has changes that are not committed.",
                  "one line names the cause: \(state.model.problem ?? "nil")")
        try check(engine.counts.list == listsBefore + 1 && state.model.moving == nil, "the list is read again after the move")

        let failed = FfiWorktreeMoveReport(results: [
            FfiWorktreeMoveResult(path: "a", outcome: .failed(detail: "Permission denied", stillThere: true)),
            FfiWorktreeMoveResult(path: "b", outcome: .notAttempted),
        ], pruneFailures: [], stopped: .cancelled)
        try check(AgentWorktreesMoveCopy.line(failed, titles: ["a": "agent/a"]) == "agent/a stayed. The Trash refused it: Permission denied. 1 more stayed.",
                  "a refused move names the Trash's reason and counts the rest")
        let pruned = FfiWorktreeMoveReport(results: [FfiWorktreeMoveResult(path: "a", outcome: .moved)],
                                           pruneFailures: [FfiWorktreePruneFailure(name: "deck", detail: "git exited with status 128")], stopped: nil)
        try check(AgentWorktreesMoveCopy.line(pruned, titles: [:]) == "Git still lists the moved worktrees of deck: git exited with status 128.",
                  "a prune that failed is said")
        let others = FfiWorktreeMoveReport(results: [FfiWorktreeMoveResult(path: "a", outcome: .moved)], pruneFailures: [
            FfiWorktreePruneFailure(name: "deck", detail: "pruning would also forget /Volumes/Work/deck-old, whose folder is missing"),
        ], stopped: nil)
        try check(AgentWorktreesMoveCopy.line(others, titles: [:]) == "Git still lists the moved worktrees of deck: pruning would also "
            + "forget /Volumes/Work/deck-old, whose folder is missing.", "a prune core held back names the worktree it would have lost")
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw CheckFailure(message: "an Agent worktrees move fixture has no value") }
        return value
    }
}
