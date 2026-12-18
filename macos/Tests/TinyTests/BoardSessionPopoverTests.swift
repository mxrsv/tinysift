import Foundation
import TinyEngine

/// Track C item 5 (spec 2026-12-13-widget-board, D127, D133, AC8): an AGENTS session tile and a session line of the Agents sheet open the
/// session's popover behind `SessionPopoverSwitch`, and off the tile still opens the Agents sheet; the popover reads the session panel's
/// own facts, at most five processes in cores, no Force Quit, and a Quit… that only asks, bound to the root's PID plus start time. Fakes
/// only: the terminate call is recorded and never reaches a process.
@MainActor enum BoardSessionPopoverTests {
    static func run() async throws {
        let previous = SessionPopoverSwitch.override
        defer { SessionPopoverSwitch.override = previous }
        try theSwitchRoutesTheTile()
        try thePopoverReadsThePanel()
        try anIdleSessionSaysHowLong()
        try quitSaysWhyItCannot()
        try await quitOnlyAsks()
        print("PASS: 5 session popover checks (the switch routes the tile; the panel's facts, five processes in cores, the branch; idle words; refused, held and ended; Quit… only asks, bound to the root)")
    }

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private static func process(_ pid: UInt32, _ name: String, parent: UInt32, cpu: Float?, start: Double = 4320,
                                refusal: FfiRefusal? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(now.timeIntervalSince1970 - start),
                       cpuPercent: cpu ?? 0, cpuMeasured: cpu != nil, memoryBytes: 100 << 20, executablePath: "/bin/\(name)",
                       cpuTimeNs: 60_000_000_000, refusal: refusal)
    }

    /// A Claude Code session in `tinysift` at 1.3 cores: the root at 96% and six children.
    private static func rows(rootRefusal: FfiRefusal? = nil) -> [FfiProcessInfo] {
        [process(900, "zsh", parent: 1, cpu: 0, start: 90_000), process(4242, "claude", parent: 900, cpu: 96, refusal: rootRefusal),
         process(4250, "node", parent: 4242, cpu: 22), process(4251, "npm", parent: 4250, cpu: 6), process(4252, "vite", parent: 4251, cpu: 4),
         process(4253, "esbuild", parent: 4252, cpu: 2), process(4260, "git", parent: 4242, cpu: 0), process(4261, "zsh", parent: 4242, cpu: 0)]
    }

    private static func session(_ rows: [FfiProcessInfo]) throws -> AgentSession {
        guard let session = AgentSessions.make(rows, workingDirectories: [4242: "/dev/tinysift"]).first(where: { $0.root.pid == 4242 }) else {
            throw CheckFailure(message: "the claude row starts a session")
        }
        return session
    }

    private static func popover(_ rows: [FfiProcessInfo], branch: String? = "feature-x", ended: Bool = false, label: String? = nil,
                                held: String? = nil, idle: AgentIdleTracker = AgentIdleTracker()) throws -> (BoardSessionPopover, AgentSession) {
        let session = try session(rows)
        let panel = AgentsDetailPanelModel.session(session, ports: [5173, 3000], ended: ended, branch: branch, now: now, limit: nil,
                                                   parent: "zsh (900)", live: rows)
        let board = AgentsBoardModel(AgentsBoardInputs(sessions: [session], idle: idle, now: now))
        let model = BoardSessionPopover.make(panel: panel, session: session, live: rows,
                                             line: ended ? nil : BoardSessionPopover.line(in: board, session: session), label: label, held: held)
        return (model, session)
    }

    /// D127 behind its switch: on, a session tile opens its popover under itself; off, it opens the Agents sheet (`BoardTarget.session`),
    /// as before. Limits and More keep what they open.
    private static func theSwitchRoutesTheTile() throws {
        let sessions = (1...5).map { BoardAgents.Session(id: "s\($0)", tool: .claudeCode, label: "repo\($0)", cpu: Double(100 - $0)) }
        let tiles = BoardAgents(limits: [BoardAgents.Limit(tool: .codex, window: "5-hour", percentLeft: 40, share: 0.4)], sessions: sessions).tiles
        guard let session = tiles.first(where: { $0.id == "session-s1" }), let limit = tiles.first, let more = tiles.last, more.id == "sessions-more" else {
            throw CheckFailure(message: "a limit, three sessions and More: \(tiles.map(\.id))")
        }
        SessionPopoverSwitch.override = false
        try check(session.target == .session("s1") && session.sessionPopover == nil && !session.opensPopover,
                  "off, a session tile opens the Agents sheet at its repo, as before")
        try check(limit.opensPopover && !more.opensPopover, "off, a limit keeps its popover and More its sheet")
        SessionPopoverSwitch.override = true
        try check(session.sessionPopover == "s1" && session.opensPopover, "on, a session tile opens its own popover under itself")
        try check(limit.opensPopover && limit.sessionPopover == nil && !more.opensPopover && more.target == .screen(.agents),
                  "on, a limit and More open what they opened")
    }

    /// D127 and the inferred lines: the cores as the tile writes them, Ran, Cost and Memory, Ports sorted, PID and Parent, the branch
    /// in the header, at most five processes in cores with the root's logo and no Quit, and no Force Quit anywhere.
    private static func thePopoverReadsThePanel() throws {
        let (model, session) = try popover(rows())
        try check(model.figure == ResourceFormat.decimal(1.3, digits: 1), "1.3 cores as the tile writes 130%: \(model.figure)")
        try check(model.caption == "cores · working", "a working session says so: \(model.caption)")
        try check(model.stats.map(\.label) == ["Ran", "Cost", "Memory"] && model.stats[0].value == AgentsFormat.ran(session.root, at: now),
                  "Ran, Cost and Memory: \(model.stats)")
        try check(model.facts.map(\.label) == ["PID", "Parent"] && model.facts[0].value == "4242" && model.facts[1].value == "zsh (900)",
                  "PID and Parent: \(model.facts)")
        try check(model.ports == [3000, 5173], "ports sorted: \(model.ports)")
        try check(model.title == "tinysift" && model.branch == "feature-x" && model.subtitle == "Claude Code · tinysift · feature-x",
                  "the folder and the branch: \(model.title), \(model.branch ?? "nil")")
        try check(model.rows.count == BoardPopoverRow.count && model.more == 2 && model.moreWords == "2 more in the Processes sheet",
                  "five of seven processes: \(model.rows.map(\.name))")
        try check(model.rows.map(\.name) == ["claude", "node", "npm", "vite", "esbuild"], "the busiest first: \(model.rows.map(\.name))")
        try check(model.rows[0].icon == .agent(.claudeCode) && model.rows[1].icon == .item(.symbol(AppGroup.neutralSymbol)),
                  "the root wears the tool's logo, a child the lists' neutral mark")
        try check(model.rows.map(\.figure) == [0.96, 0.22, 0.06, 0.04, 0.02].map { ResourceFormat.decimal($0, digits: 1) },
                  "each process in cores: \(model.rows.map(\.figure))")
        try check(model.rows.allSatisfy { !$0.quits }, "no per-process Quit in the popover: that is the Processes sheet's")
        try check(model.quits && model.quitNote == nil && model.folder && model.bound == session.root, "Quit…, Open Folder and Copy Path")
        try check(BoardSessionPopoverActions.Action.allCases.map(\.popoverAction) == [.quit, .openFolder, .copyPath],
                  "the footer offers no Force Quit (D127, D133)")
        let main = try popover(rows(), branch: "main").0
        try check(main.branch == nil && main.subtitle == "Claude Code · tinysift", "no branch word on main")
        let numbered = try popover(rows(), label: "tinysift (2)").0
        try check(numbered.title == "tinysift (2)", "the sheet's numbered name")
        let small = rows().filter { [900, 4242, 4250].contains($0.pid) }.map { $0.pid == 4242 ? process(4242, "claude", parent: 900, cpu: nil) : $0 }
        let unmeasured = try popover(small).0
        try check(unmeasured.rows.map(\.name) == ["node", "claude"] && unmeasured.rows.last?.figure == BoardPopoverRow.unread && unmeasured.more == 0,
                  "an unmeasured process reads unavailable, last, never zero: \(unmeasured.rows.map(\.figure))")
        try check(SessionPopoverModel.shownBranch("Claude Code · Unknown folder · dev", tool: .claudeCode, folder: nil) == "dev",
                  "a session with no folder keeps its branch")
    }

    /// An idle session's caption says how long, in the sheet's words.
    private static func anIdleSessionSaysHowLong() throws {
        let quiet = rows().map { $0.pid == 900 ? $0 : process($0.pid, $0.name, parent: $0.parentPid ?? 1, cpu: 0) }
        let session = try session(quiet)
        let tracker = AgentIdleTracker(idle: [session.id: AgentIdleTracker.Span(since: now.addingTimeInterval(-2520), exact: true)])
        let model = try popover(quiet, idle: tracker).0
        try check(model.caption == "cores · idle " + AgentsFormat.span(2520), "idle 42 min: \(model.caption)")
    }

    /// Quit… is offered only where it can act: a refused root says the core's reason, another action's hold says its words, and an
    /// ended session offers nothing.
    private static func quitSaysWhyItCannot() throws {
        let refused = try popover(rows(rootRefusal: .systemProcess)).0
        try check(!refused.quits && refused.quitNote != nil && refused.folder, "a refused root says why and keeps Open Folder")
        let held = try popover(rows(), held: ActionCopy.busy.text).0
        try check(!held.quits && held.quitNote == ActionCopy.busy.text, "another action holds Quit… and says so")
        let ended = try popover(rows(), ended: true).0
        try check(ended.ended && ended.caption == BoardSessionPopover.endedWords && ended.rows.isEmpty && !ended.quits && !ended.folder
                  && ended.stats.isEmpty && ended.ports.isEmpty, "an ended session says so and offers nothing")
    }

    /// AC8: Quit… asks through `ActionState` (`ConfirmDialog`) and targets the session's root by PID plus start time; nothing reaches the
    /// fake terminate until confirmed. The popover's figure is the tile's measurement.
    private static func quitOnlyAsks() async throws {
        let engine = ScriptedProcessEngine()
        await engine.setFolders([4242: "/dev/tinysift"])
        let suite = "tinysift-session-popover-" + UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        guard let defaults = UserDefaults(suiteName: suite) else { throw CheckFailure(message: "fixture defaults") }
        let recorder = AgentsBoardTests.EndRecorder()
        let state = AppState(processEngine: engine, markerDirectory: directory, cleanDefaults: defaults,
                             limitReader: { _ in AgentLimitReads() }, limitsHome: directory,
                             terminate: recorder.terminate, quitApp: { _ in .exited })
        defer {
            state.stop()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        state.readsAgents = true
        state.statsRegions = [.agents]
        await engine.next(.success(ResourceHistoryTests.snapshot(1000, rows())))
        state.requestRefresh()
        await state.waitForRefresh()
        guard let session = state.agentSessions.first(where: { $0.root.pid == 4242 }) else { throw CheckFailure(message: "the live session") }
        let board = AgentsBoardModel(state.agentsBoardInputs(held: nil, locked: false, now: Date()))
        guard let panel = state.agentsSessionPanel(board, opened: session, now: Date()) else { throw CheckFailure(message: "the session's panel") }
        let model = state.boardSessionPopover(panel, opened: session, board: board, label: nil)
        let tile = state.boardSessions.first { $0.id == session.id }
        try check(model.figure == BoardSessionPopover.cores(tile?.cpu) && model.bound == session.root, "the tile's measurement: \(model.figure)")
        BoardSessionPopoverActions.perform(.quit, session: session, state: state)
        guard case .process(let root, .graceful)? = state.actions.pending?.target else { throw CheckFailure(message: "Quit… must ask") }
        try check(root.identity == session.root && state.actions.running == nil && recorder.calls.isEmpty,
                  "Quit… asks about the root by PID plus start time, and nothing is sent")
        try check(state.boardSessionPopover(panel, opened: session, board: board, label: nil).quitNote != nil, "an open question holds Quit…")
        state.actions.cancel()
        try check(recorder.calls.isEmpty, "cancelled, nothing reached a process")
    }
}
