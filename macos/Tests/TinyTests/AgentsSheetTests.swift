import Foundation
import TinyEngine

@MainActor enum AgentsSheetTests {
    static func run() async throws {
        let previous = AgentsSheetSwitch.override
        defer { AgentsSheetSwitch.override = previous }
        AgentsSheetSwitch.override = true
        try strip()
        try windows()
        try await confirmations()
        print("PASS: Agents sheet states and wrapping, numbered names, window readings and age, board routing, session confirmations and its switch")
    }

    private static func strip() throws {
        let waiting = AgentsSheetModel(AgentsBoardInputs(sessions: nil))
        let empty = AgentsSheetModel(AgentsBoardInputs(sessions: []))
        let off = AgentsSheetModel(AgentsBoardInputs(sessions: nil, tools: []))
        try check(waiting.tiles.first?.state == .warming && waiting.empty == LookAgentsStatus.waiting, "no false zero before a sample")
        try check(empty.tiles.count == 1 && empty.tiles[0].figure == "0" && empty.tiles[0].target == nil, "an inert Sessions tile")
        try check(off.tiles.isEmpty && off.empty == LookAgentsStatus.off, "tools off hides readings")
        try check(AgentsSheetModel.columns(width: 984) == 4 && AgentsSheetModel.columns(width: 1110) == 5, "wrap inside the strip")
        let offer = AgentLimitTile(tool: .claudeCode, content: .offer(collapsed: true, hidesHints: true))
        let model = AgentsSheetModel(AgentsBoardInputs(sessions: [], limits: [offer, .init(tool: .codex, content: .unavailable)]))
        try check(model.tiles[1].limit?.offerHidesHints == true && model.tiles[1].captionText == "Show limits", "retain the offer after Not now")
        try check(model.tiles[2].limit?.explanation == BoardReason.unreadableLimit(.codex), "the unavailable reason, with no invented retry")
        try labels()
        try check(AgentsMemory.sheetSize(1010 << 20, locale: Locale(identifier: "vi_VN")) == "1010 MB"
                  && AgentsMemory.sheetSize(1010 << 20, locale: Locale(identifier: "en_US")) == "1010 MB", "no thousands separator under a gigabyte")
    }

    /// Two tools in one folder: `AgentSessions.make` numbers per tool, the sheet's list numbers across them in the order it shows them.
    private static func labels() throws {
        func row(_ pid: UInt32, _ tool: String) -> FfiProcessInfo {
            FfiProcessInfo(pid: pid, name: tool, user: "me", isCurrentUser: true, parentPid: 1, startTime: UInt64(pid),
                           cpuPercent: 0, cpuMeasured: true, memoryBytes: 310 << 20, executablePath: "/bin/\(tool)", cpuTimeNs: nil, refusal: nil)
        }
        let sessions = AgentSessions.make([row(30, "codex"), row(20, "claude"), row(40, "claude")],
                                          workingDirectories: [20: "/dev/tinysift", 30: "/dev/tinysift", 40: "/dev/tinysift"])
        try check(Set(sessions.map(\.tool)) == [.claudeCode, .codex], "the fixture holds both tools")
        let shown = [30, 40, 20].compactMap { pid in sessions.first { $0.root.pid == pid } }
        let labels = AgentsSheetModel.labels(shown)
        let read = shown.map { labels[$0.id] ?? "" }
        try check(read == ["tinysift", "tinysift (2)", "tinysift (3)"], "one name per line across tools, numbered down the list: \(read)")
    }

    private static func windows() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let reset = now.addingTimeInterval(3600)
        var history = LimitHistory()
        var source: [AgentLimitTile] = []
        for (age, used) in [(3720.0, 50.0), (120.0, 90.0)] {
            let reading = AgentLimitReading(tool: .claudeCode, windows: [
                .init(minutes: 300, usedPercent: used, resetsAt: reset),
                .init(minutes: 10080, usedPercent: 20, resetsAt: reset.addingTimeInterval(86400)),
            ], readAt: now.addingTimeInterval(-age))
            history.record(reading)
            source = AgentLimitReads(claudeCode: .reading(reading), claudeSetup: .installed).tiles(at: now)
        }
        let tab = AgentsSheetModel(AgentsBoardInputs(sessions: [], limits: source, history: history, now: now))
        try check(tab.tiles.count == 3 && Set(tab.tiles.map(\.id)).count == 3, "one distinct tile per window after Sessions")
        let short = tab.tiles[1], long = tab.tiles[2]
        try check(short.lowLimit && !long.lowLimit && short.figure == "10%" && long.figure == "80%", "inclusive low threshold")
        try check(short.limit?.runsOut != nil && short.limit?.resets != nil && long.limit?.runsOut == nil, "project only the rising window")
        try check(short.spoken.contains("2m ago") && long.limit?.removable == true, "age and local tap controls on each window")
        let words = short.limit?.explanation ?? ""
        try check(words.contains("\u{00A0}·") == false && words.contains("out\u{00A0}~") && words.contains("resets\u{00A0}")
                  && words.hasSuffix("read\u{00A0}2m\u{00A0}ago") && !words.contains("Out") && !words.contains("Resets"),
                  "the popover's words are the caption's, lower case, and break only at a dot")
        let board = BoardAgents.Limit.readings(source, history: history, now: now, locale: .current, tab: false)
        try check(board.count == 1 && board.first == short.limit, "the board takes the same shortest window and its age")
    }

    private static func confirmations() async throws {
        let engine = ScriptedProcessEngine()
        await engine.setFolders([20: "/dev/repo", 30: "/dev/repo", 40: "/dev/other"])
        let suite = "tinysift-agents-sheet-" + UUID().uuidString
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
        state.screen = .agents
        try check(state.boardSheet?.kind == .agents && state.boardTrail.isEmpty && state.screen == .overview && state.actions.notice == nil,
                  "an Agents landing opens the sheet as a new trail")
        state.openDiskSheet()
        state.screen = .agents
        try check(state.boardSheet?.kind == .agents && state.boardTrail.isEmpty, "a landing over another sheet starts a new trail")
        state.showBoardPopover(.cpu)
        try check(state.boardSheet == nil && state.boardPopoverAsked == .cpu, "the SYSTEM tile is present for a popover")
        state.boardPopoverAsked = nil
        state.screen = .agents
        func row(_ pid: UInt32, _ cpu: Float) -> FfiProcessInfo {
            FfiProcessInfo(pid: pid, name: "claude", user: "me", isCurrentUser: true, parentPid: 1, startTime: UInt64(pid),
                           cpuPercent: cpu, cpuMeasured: true, memoryBytes: 310 << 20, executablePath: "/bin/claude", cpuTimeNs: nil, refusal: nil)
        }
        await engine.next(.success(ResourceHistoryTests.snapshot(1000, [row(20, 110), row(30, 0), row(40, 0)])))
        state.requestRefresh()
        await state.waitForRefresh()
        let tab = AgentsSheetModel(state.agentsBoardInputs(held: nil, locked: false, now: Date()))
        guard let repo = tab.sessions.repos.first, let working = repo.workingSessions.first, let idle = repo.idleSessions.first else {
            throw CheckFailure(message: "the live repo holds two sessions")
        }
        let missing = AgentsSheetModel(AgentsBoardInputs(sessions: [working]))
        try check(missing.tiles.last?.state == .unavailable && missing.tiles.last?.limit?.missingReading == true,
                  "a live tool without a current reading explains the gap")
        let codexReading = AgentLimitReading(tool: .codex, windows: [.init(minutes: 300, usedPercent: 20, resetsAt: Date().addingTimeInterval(3600))],
                                             readAt: Date())
        let order = AgentsSheetModel(AgentsBoardInputs(sessions: [working], limits: AgentLimitReads(codex: .reading(codexReading)).tiles(at: Date())))
        try check(order.tiles.dropFirst().map { $0.limit?.tool } == [.claudeCode, .codex],
                  "Claude Code keeps its place before Codex while it has no reading")
        try check(repo.sheetWords == "1 working, 1 idle" && !AgentsSheetModel.spoken(repo).contains(", ,"),
                  "a repo with no pill reads no empty slot")
        let hot = AgentsSessionRow(id: "/dev/repo", name: "repo", tools: [.claudeCode], sessions: [], working: 0, aboveOneCore: 1, idle: 1, last: "110%")
        try check(hot.sheetWords == "1 working, 1 idle" && AgentsSheetModel.spoken(hot).hasPrefix("repo, 1 above one core, 1 working, 1 idle, CPU "),
                  "STATUS counts the sessions the pill counts, so the column adds up to the Sessions tile")
        try check(tab.tiles[0].caption == "1 working · 2 idle" && tab.back == "about 620 MB back", "idle memory agrees with the header")
        try check(AgentsSheetModel.cores(repo.workingSessions) == ResourceFormat.decimal(1.1, digits: 1) + " cores", "cores, including over one")
        state.endOnAgentsSheet([idle.id, working.id], scope: .repo(repo.name))
        guard case .processes(let roots)? = state.actions.pending?.target else { throw CheckFailure(message: "End must ask") }
        try check(roots.map(\.identity) == [idle.root] && state.actions.running == nil, "only the listed idle identity reaches confirmation")
        state.actions.cancel()
        state.actOnAgentsSheet(.quit, session: working)
        guard case .process(let root, .graceful)? = state.actions.pending?.target else { throw CheckFailure(message: "Quit must ask") }
        try check(root.identity == working.root, "Quit targets the session root")
        state.actions.cancel()
        state.actOnAgentsSheet(.forceQuit, session: working)
        try check(state.actions.pending?.isDestructive == true, "Force Quit opens a destructive confirmation")
        state.actions.cancel()
        state.endOnAgentsSheet([idle.id], scope: .session)
        guard let pending = state.actions.pending else { throw CheckFailure(message: "idle at the time of the question") }
        await engine.next(.success(ResourceHistoryTests.snapshot(1025, [row(20, 110), row(30, 80), row(40, 0)])))
        state.requestRefresh()
        await state.waitForRefresh()
        try check(state.actions.confirm(pending) == nil && state.actions.pending == nil && state.actions.running == nil,
                  "a session that went back to work while the dialog was open is left alone")
        guard let other = tab.endable.first(where: { $0.root.pid == 40 }) else { throw CheckFailure(message: "another idle session") }
        state.actions.onFinish = {}
        state.endOnAgentsSheet([other.id], scope: .session)
        guard let valid = state.actions.pending, let task = state.actions.confirm(valid) else { throw CheckFailure(message: "still idle") }
        await task.value
        try check(recorder.calls.map(\.pid) == [other.root.pid] && recorder.calls.first?.startTime == other.root.startTime,
                  "only the confirmed, still idle session reaches the fake once")
        state.endOnAgentsSheet([other.id], scope: .session)
        guard let next = state.actions.pending else { throw CheckFailure(message: "another End asks") }
        state.apply(ResourceHistoryTests.snapshot(1050, [row(40, 100)]))
        try check(state.actions.confirm(next) == nil, "a newer process list invalidates the old sessions before folders arrive")
        state.visible = false
        state.endOnAgentsSheet([other.id], scope: .session)
        try check(state.actions.pending == nil, "a stale menu cannot start an End")
        // Off for release (`AgentsSheetSwitch`): the Develop menu closes the sheet, and no landing reaches it.
        state.visible = true
        state.screen = .agents
        try check(state.boardSheet?.kind == .agents, "the sheet is open before its switch turns off")
        AgentsSheetSwitch.override = false
        defer { AgentsSheetSwitch.override = true }
        state.devFlagsChanged()
        try check(state.boardSheet == nil, "turning the switch off closes the sheet")
        state.screen = .agents
        try check(state.boardSheet == nil && state.screen == .overview && state.actions.notice?.text == BoardNotYet.text(.agents),
                  "with the switch off an Agents landing stays on the board with D68's toast")
    }
}
