import Foundation
import TinyEngine

/// Agent worktrees' card (UG-W1, UG-W2, UG-W6, UG-W12; AC-W3's ticks, AC-W8): Merged rows
/// ticked and nothing else, locked rows never ticked, a group's box and size take only what it can, the footer's count and the button
/// waiting for sizes, and core asked once per page opening, never per sample. Core's own fixtures cover git (tinysift-core
/// `worktrees/tests.rs`).
@MainActor enum AgentWorktreesTests {
    private static let home = "/Users/me"

    static func run() async throws {
        try onlyMergedStartsTickedAndLockedRowsNeverTick()
        try aGroupTakesOnlyWhatItCanAndShowsThatSize()
        try theButtonWaitsForSizes()
        try titlesAndToolsFollowTheRow()
        try noGitAndNoWorktreesAreTheirOwnStates()
        try await theListIsReadOncePerOpeningAndSizesOnce()
        try await sessionsReachCoreOnlyWhenTheyChange()
        try await aReadThatEndsAfterTheCardClosedChangesNothing()
        try theSwitchIsOffInEveryBuild()
        print("PASS: 9 Agent worktrees checks (default ticks, locks, group box and size, footer and waiting button, titles, no git and none, one list and one size read per opening, sessions passed only on change, a late read dropped, the switch)")
    }

    // MARK: Fixtures

    static func worktree(_ path: String, branch: String? = nil, head: String = "3f9c2e1aa0b1c2d3e4f5", _ status: FfiWorktreeStatus,
                         tool: String? = "claudeCode", bytes: UInt64? = nil) -> FfiWorktree {
        FfiWorktree(path: path, branch: branch ?? path, head: head, status: status, tool: tool, bytes: bytes)
    }

    static var list: FfiWorktreeList {
        FfiWorktreeList(gitMissing: nil, repos: [
            FfiWorktreeRepo(name: "deck", gitDir: "/r/deck/.git", worktrees: [
                worktree("m1", .merged, bytes: 300), worktree("m2", .merged, bytes: 200), worktree("idle", .lastChange(days: 9), bytes: 100),
                worktree("dirty", .uncommitted, bytes: 50), worktree("busy", .activeSession, bytes: 40),
            ]),
            FfiWorktreeRepo(name: "core", gitDir: "/r/core/.git", worktrees: [
                worktree("unpushed", .unpushed, bytes: 10), worktree("locked", .lockedByGit(reason: "tool x"), bytes: 10),
            ]),
        ])
    }

    // MARK: Checks

    private static func onlyMergedStartsTickedAndLockedRowsNeverTick() throws {
        var model = AgentWorktreesModel(list: list, home: home)
        try check(model.ticked == ["m1", "m2"], "Merged rows start ticked, nothing else (FU20, AC-W3)")
        try check(model.count == 7 && model.selectable.map(\.id) == ["m1", "m2", "idle"], "the card counts every row; only Merged and Last change tick")
        for locked in ["dirty", "busy", "unpushed", "locked"] {
            model.toggle(locked)
            try check(!model.ticked.contains(locked), "\(locked) is locked and never ticks")
        }
        model.toggle("idle")
        try check(model.ticked == ["m1", "m2", "idle"], "a Last change row ticks on a click")
        try check(model.selectionText == "3 of 3 selected", "the footer counts ticked of tickable (UG-W2): \(model.selectionText)")
        let reasons = model.rows.filter(\.locked).compactMap(\.lockReason)
        try check(reasons.count == 4 && reasons.contains("Locked with git worktree lock: tool x"), "every lock names its reason (UG-W6)")
    }

    private static func aGroupTakesOnlyWhatItCanAndShowsThatSize() throws {
        var model = AgentWorktreesModel(list: list, home: home)
        let deck = try require(model.groups.first)
        let core = try require(model.groups.last)
        try check(model.groupBytes(deck) == 600, "a group's size is what its box takes, locked rows left out (FU29)")
        try check(model.groupMark(deck) == .mixed, "two of three tickable rows: mixed")
        model.toggleGroup(deck.id)
        try check(model.groupMark(deck) == .on && model.ticked == ["m1", "m2", "idle"], "a mixed box ticks every row it can take")
        model.toggleGroup(deck.id)
        try check(model.ticked.isEmpty, "a full box unticks them")
        try check(core.selectable.isEmpty && model.groupMark(core) == .off, "a group of locked rows has nothing to tick")
        model.toggleGroup(core.id)
        try check(model.ticked.isEmpty, "its box ticks nothing")
    }

    private static func theButtonWaitsForSizes() throws {
        var unsized = list
        unsized.repos[0].worktrees[1].bytes = nil
        var model = AgentWorktreesModel(list: unsized, home: home)
        try check(model.measuring && model.selectedBytes == nil && !model.canMove, "while a ticked size is read the button waits (UG-W12)")
        model.apply([FfiWorktreeSize(path: "m2", bytes: 250)])
        model.sized = true
        try check(!model.measuring && model.selectedBytes == 550 && model.canMove, "the sizes fill in and the button takes their sum")
        model.ticked = []
        try check(!model.canMove, "nothing ticked: nothing to move")
    }

    private static func titlesAndToolsFollowTheRow() throws {
        let detached = AgentWorktreesCopy.row(FfiWorktree(path: "/w/d", branch: nil, head: "3f9c2e1aa0b1", status: .lastChange(days: 0),
                                                          tool: nil, bytes: nil), home: home)
        try check(detached.title == "(detached) 3f9c2e1" && detached.tool == nil, "a detached row names its short commit: \(detached.title)")
        try check(detached.statusText == "Last change today", "zero days reads today")
        let managed = AgentWorktreesCopy.row(FfiWorktree(path: "\(home)/.codex/worktrees/a1b2/app", branch: "x", head: "1", status: .managed(by: .codex),
                                                         tool: nil, bytes: nil), home: home)
        try check(managed.title == "~/.codex/worktrees/a1b2/app" && managed.tool == .codex, "a tool's worktree shows its path and the tool's logo")
        try check(managed.statusText == "Managed by Codex" && managed.locked, "and is locked")
        let named = AgentWorktreesCopy.row(worktree("b", branch: "agent/x", .merged, tool: "codex"), home: home)
        try check(named.title == "agent/x" && named.tool == .codex, "a branch row shows its branch and the last session's tool")
    }

    private static func noGitAndNoWorktreesAreTheirOwnStates() throws {
        let noGit = AgentWorktreesModel(list: FfiWorktreeList(gitMissing: "no developer folder", repos: []), home: home)
        try check(noGit.phase == .noGit && noGit.rows.isEmpty, "no git lists nothing")
        let none = AgentWorktreesModel(list: FfiWorktreeList(gitMissing: nil, repos: []), home: home)
        try check(none.phase == .listed && none.groups.isEmpty && !none.measuring, "no worktrees is a listed card with none")
    }

    private static func theListIsReadOncePerOpeningAndSizesOnce() async throws {
        var unsized = list
        unsized.repos[0].worktrees[0].bytes = nil
        let engine = FakeWorktreeEngine(list: unsized, sizes: [FfiWorktreeSize(path: "m1", bytes: 700)])
        let state = AgentWorktreesState(engine: engine, actions: actions())
        await state.open(sessions: []).value
        try check(engine.counts == (remember: 0, list: 1, sizes: 1), "one opening: one list, one size read (AC-W8): \(engine.counts)")
        try check(state.model.rows.first?.bytes == 700 && !state.model.measuring, "the read sizes fill in")
        for _ in 0..<20 { state.remember([]) }
        try check(engine.counts.list == 1 && engine.counts.sizes == 1, "samples never list or measure")
        engine.listed = list
        await state.open(sessions: []).value
        try check(engine.counts == (remember: 0, list: 2, sizes: 1), "a list whose sizes are all cached reads no sizes: \(engine.counts)")
    }

    private static func sessionsReachCoreOnlyWhenTheyChange() async throws {
        let engine = FakeWorktreeEngine(list: list, sizes: [])
        let state = AgentWorktreesState(engine: engine, actions: actions())
        let one = AgentSessions.make([process(10)], workingDirectories: [10: "/dev/a"])
        let two = AgentSessions.make([process(10), process(11)], workingDirectories: [10: "/dev/a", 11: "/dev/b"])
        for _ in 0..<5 { state.remember(one) }
        state.remember(two)
        state.remember(two)
        for _ in 0..<200 where engine.counts.remember < 2 { try await Task.sleep(for: .milliseconds(5)) }
        try check(engine.counts == (remember: 2, list: 0, sizes: 0), "only a change of sessions reaches core, and never a list: \(engine.counts)")
        // Each change reaches core in its own task, so the two calls may land in either order.
        let both = engine.remembered.first { $0.map(\.pid).sorted() == [10, 11] }
        try check(both?.first?.tool == "claudeCode", "core gets each session's root PID and tool: \(engine.remembered)")
    }

    private static func aReadThatEndsAfterTheCardClosedChangesNothing() async throws {
        let engine = FakeWorktreeEngine(list: list, sizes: [])
        let state = AgentWorktreesState(engine: engine, actions: actions())
        let task = state.open(sessions: [])
        state.close()
        await task.value
        try check(state.model.phase == .waiting, "a list that returns after the page closed is dropped")
    }

    private static func theSwitchIsOffInEveryBuild() throws {
        try check(!AgentWorktreesSwitch.built, "no build lists Agent worktrees on the Agents page (they move to Projects, 2026-12-06)")
        let state = AppState()
        try check(!state.agentWorktreesOn && state.worktrees.model == .waiting, "with the switch off nothing is read")
    }

    /// A shared action guard whose in-flight markers go to a temporary folder.
    static func actions() -> ActionState {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-worktrees-\(UUID().uuidString)")
        return ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: folder))
    }

    private static func process(_ pid: UInt32) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: "claude", user: "me", isCurrentUser: true, parentPid: 1, startTime: UInt64(pid), cpuPercent: 1,
                       cpuMeasured: true, memoryBytes: 1, executablePath: "/bin/claude", cpuTimeNs: nil, refusal: nil)
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw CheckFailure(message: "an Agent worktrees fixture has no value") }
        return value
    }
}

/// A core that answers from fixtures and counts what it was asked; it never runs git and never moves a file. A move answers `report`
/// (every path moved when it is nil), sends `worktree-moved` for each path it reports moved first, and with `holds` waits for `release()`.
final class FakeWorktreeEngine: WorktreeEngine, @unchecked Sendable {
    private let lock = NSLock()
    private var listedValue: FfiWorktreeList
    private let sizes: [FfiWorktreeSize]
    private var calls = (remember: 0, list: 0, sizes: 0)
    private var rememberedValue: [[FfiAgentProcess]] = []
    private var movesValue: [[FfiWorktreeMoveItem]] = []
    private var reportValue: FfiWorktreeMoveReport?
    private var ignoredValue: [String: FfiIgnored] = [:]
    private var ignoredAsksValue: [[String]] = []
    private var historyValue: [FfiCleanRun]? = []
    private var buildOutputsValue: [(folders: UInt64, projects: UInt64, bytes: UInt64)] = []
    private var holdsValue = false
    private var waiting: CheckedContinuation<Void, Never>?

    init(list: FfiWorktreeList, sizes: [FfiWorktreeSize]) {
        listedValue = list
        self.sizes = sizes
    }

    var counts: (remember: Int, list: Int, sizes: Int) { lock.withLock { calls } }
    var remembered: [[FfiAgentProcess]] { lock.withLock { rememberedValue } }
    var listed: FfiWorktreeList {
        get { lock.withLock { listedValue } }
        set { lock.withLock { listedValue = newValue } }
    }

    func worktreeRemember(_ sessions: [FfiAgentProcess]) async {
        lock.withLock {
            calls.remember += 1
            rememberedValue.append(sessions)
        }
    }

    func worktreeList(_ sessions: [FfiAgentProcess]) async throws -> FfiWorktreeList {
        lock.withLock {
            calls.list += 1
            return listedValue
        }
    }

    func worktreeSizes() async -> [FfiWorktreeSize] {
        lock.withLock {
            calls.sizes += 1
            return sizes
        }
    }

    /// The paths of each move asked for.
    var moves: [[String]] { lock.withLock { movesValue.map { $0.map(\.path) } } }
    /// Each move asked for, with the branch and commit sent for every worktree.
    var moveItems: [[FfiWorktreeMoveItem]] { lock.withLock { movesValue } }
    var report: FfiWorktreeMoveReport? {
        get { lock.withLock { reportValue } }
        set { lock.withLock { reportValue = newValue } }
    }
    var holds: Bool {
        get { lock.withLock { holdsValue } }
        set { lock.withLock { holdsValue = newValue } }
    }
    /// What git ignores in each worktree; none where it is not set.
    var ignored: [String: FfiIgnored] {
        get { lock.withLock { ignoredValue } }
        set { lock.withLock { ignoredValue = newValue } }
    }
    /// The worktrees of each question about ignored files.
    var ignoredAsks: [[String]] { lock.withLock { ignoredAsksValue } }
    /// Clean History; nil when it cannot be read.
    var history: [FfiCleanRun]? {
        get { lock.withLock { historyValue } }
        set { lock.withLock { historyValue = newValue } }
    }
    /// The build-output runs written into the history.
    var buildOutputs: [(folders: UInt64, projects: UInt64, bytes: UInt64)] { lock.withLock { buildOutputsValue } }
    /// A held move is waiting for `release()`.
    var isHolding: Bool { lock.withLock { waiting != nil } }

    func release() {
        let held = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            defer { waiting = nil }
            return waiting
        }
        held?.resume()
    }

    func worktreeIgnored(_ paths: [String]) async -> [FfiWorktreeIgnored] {
        lock.withLock {
            ignoredAsksValue.append(paths)
            return paths.map { FfiWorktreeIgnored(path: $0, ignored: ignoredValue[$0] ?? FfiIgnored(names: [], more: 0, unread: nil)) }
        }
    }

    func cleanHistory() async throws -> [FfiCleanRun] {
        guard let runs = history else { throw FfiError.Io(detail: "the history could not be read") }
        return runs
    }

    func cleanHistoryAddBuildOutput(folders: UInt64, projects: UInt64, bytes: UInt64) async {
        lock.withLock { buildOutputsValue.append((folders, projects, bytes)) }
    }

    func worktreeMove(_ items: [FfiWorktreeMoveItem], sessions: [FfiAgentProcess], token: CancellationToken,
                      progress: any ProgressListener) async throws -> FfiWorktreeMoveReport {
        let paths = items.map(\.path)
        let (answer, holds) = lock.withLock { () -> (FfiWorktreeMoveReport, Bool) in
            movesValue.append(items)
            let all = FfiWorktreeMoveReport(results: paths.map { FfiWorktreeMoveResult(path: $0, outcome: .moved) }, pruneFailures: [],
                                            stopped: nil)
            return (reportValue ?? all, holdsValue)
        }
        for (index, result) in answer.results.enumerated() where result.outcome == .moved {
            progress.onProgress(progress: FfiProgress(operation: "worktree-moved", completed: UInt64(index + 1), total: UInt64(paths.count),
                                                      message: result.path, foundBytes: nil, category: nil, currentCategory: nil))
        }
        if holds { await withCheckedContinuation { continuation in lock.withLock { waiting = continuation } } }
        return answer
    }
}
