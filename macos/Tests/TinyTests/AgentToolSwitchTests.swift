import Foundation
import TinyEngine

/// The tool switches and `Claude Code limits` (AT1, AT2, AC9): a tool switched off is in no
/// model, its limit source is not read, its processes stay ordinary ones, and the switch and the tile follow one state.
@MainActor enum AgentToolSwitchTests {
    static func run() async throws {
        try await aToolSwitchedOffLeavesEveryModel()
        try await aToolSwitchedOffIsNotRead()
        try await theSwitchAndTheTileShowOneState()
        try await switchingAToolOffEndsNothing()
        try theEmptyLineNamesTheToolsThatAreOn()
        print("PASS: 5 agent tool switch checks (no session, tile, logo or line of a tool that is off and its processes stay listed, its limit source is not read, the switch and the tile follow one state, off then on records no ended session, the empty line names the tools that are on)")
    }

    private static let base = Date(timeIntervalSince1970: 1_800_000_000)

    private final class ToolLog: @unchecked Sendable {
        private let lock = NSLock()
        private var asked: [Set<AgentTool>] = []
        var all: [Set<AgentTool>] { lock.withLock { asked } }
        func add(_ tools: Set<AgentTool>) { lock.withLock { asked.append(tools) } }
    }

    private static func suite() -> (UserDefaults, () -> Void) {
        let name = "tinysift-agent-tools-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        return (defaults, { defaults.removePersistentDomain(forName: name) })
    }

    private static func process(_ pid: UInt32, _ name: String, parent: UInt32 = 1, cpu: Float, path: String) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(pid), cpuPercent: cpu,
                       cpuMeasured: true, memoryBytes: 1 << 20, executablePath: path, refusal: nil)
    }

    nonisolated private static func reading(_ tool: AgentTool, used: Double) -> AgentLimitReading {
        AgentLimitReading(tool: tool, windows: [.init(minutes: 300, usedPercent: used, resetsAt: Date().addingTimeInterval(1_800))], readAt: Date())
    }

    /// What the two sources would say if they were read, for the tools asked for only.
    nonisolated private static func fakeReads(_ tools: Set<AgentTool>) -> AgentLimitReads {
        AgentLimitReads(claudeCode: tools.contains(.claudeCode) ? .reading(reading(.claudeCode, used: 93)) : .noReading,
                        codex: tools.contains(.codex) ? .reading(reading(.codex, used: 95)) : .noReading, claudeSetup: .installed)
    }

    private static func aToolSwitchedOffLeavesEveryModel() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let rows = [process(10, "Editor", cpu: 10, path: "/Applications/Editor.app/Contents/MacOS/Editor"),
                    process(20, "claude", cpu: 80, path: "/bin/claude"), process(21, "node", parent: 20, cpu: 5, path: "/bin/node"),
                    process(30, "codex", cpu: 40, path: "/bin/codex"), process(31, "node", parent: 30, cpu: 5, path: "/bin/node")]
        let engine = ScriptedProcessEngine()
        await engine.next(.success(ResourceHistoryTests.snapshot(10, rows, cpu: 40, used: 500)))
        await engine.setFolders([20: "/dev/tinysift", 30: "/dev/other"])
        let state = AppState(processEngine: engine, cleanDefaults: defaults, limitReader: { fakeReads($0) })
        state.readsAgents = true
        state.statsRegions = [.overview]
        state.requestRefresh()
        await state.waitForRefresh()
        await state.refreshLimits()
        let codex = try require(state.agentSessions.first { $0.tool == .codex }, "a Codex session")
        let claude = try require(state.agentSessions.first { $0.tool == .claudeCode }, "a Claude Code session")
        // Six minutes over one core for each session, and both of them ended once, as the facts stores would hold them.
        for tick in 0...180 {
            state.statsFacts.observeOverCore([OverCoreStreaks.Reading(subject: .session(codex.id, .codex), name: codex.label, cpu: 130),
                                              OverCoreStreaks.Reading(subject: .session(claude.id, .claudeCode), name: claude.label, cpu: 130)],
                                             at: base.addingTimeInterval(TimeInterval(tick) * ResourceSeries.sampleInterval))
        }
        state.statsFacts.observeEnded([codex, claude], at: base)
        state.statsFacts.observeEnded([], at: base.addingTimeInterval(60))

        func tools(of inputs: AgentsBoardInputs) -> Set<AgentTool> {
            let model = AgentsBoardModel(inputs)
            return Set(model.sessions.repos.flatMap(\.tools) + model.sessions.ended.map(\.tool) + model.limits.flatMap { $0.card.map { [$0.tool] } ?? [] }
                       + model.limits.compactMap { if case .tile(let tile) = $0 { tile.tool } else { nil } })
        }
        let board = { state.agentsBoardInputs(held: nil, pinned: nil, locked: false, now: Date()) }
        let overview = { OverviewBoardModel(state.overviewBoardInputs(ranking: OverviewRanking(), locked: false, now: Date())) }
        let marks = { AttentionRules.lines(state.overviewAttentionInputs(now: Date())).map(\.mark) }
        try check(tools(of: board()) == [.claudeCode, .codex] && overview().sessions?.count == 2 && marks().contains(.tool(.codex)),
                  "both on: both tools are in the Agents model, Overview and the attention lines")

        state.settings.agentToolsOn = [.claudeCode]
        // Nothing was sampled or read again: the switch alone takes the tool out.
        try check(state.agentSessions.map(\.tool) == [.claudeCode], "Codex has no session as soon as it is off")
        try check(tools(of: board()) == [.claudeCode] && AgentsBoardModel(board()).liveCount == 1,
                  "the Agents model holds no session, ended session or limit card of Codex")
        let column = overview()
        try check(column.sessions?.count == 1 && Set(column.limits.compactMap(\.limit).map(\.tool)) == [.claudeCode],
                  "Overview's Agents column holds no session and no limit of Codex")
        let attention = state.overviewAttentionInputs(now: Date())
        try check(attention.limits.map(\.tool) == [.claudeCode] && attention.streaks.contains { $0.subject == .session(claude.id, .claudeCode) }
                  && !attention.streaks.contains { $0.subject == .session(codex.id, .codex) }, "the attention inputs keep Claude Code's limit and streak, and drop Codex's")
        try check(marks().contains(.tool(.claudeCode)) && !marks().contains(.tool(.codex)), "no attention line of Codex carries its logo")
        let popover = PopoverReadings(usage: nil, groups: state.groups, sessions: state.agentSessions, disk: nil, diskAlmostFull: false, lastScan: nil)
        try check(popover.agents?.repos.flatMap(\.tools) == [.claudeCode] && popover.railValue(.agents) == "1", "the popover's Agents page holds no Codex session and counts one")
        let table = ResourceTable(sessions: state.agentSessions, groups: [], processes: [], current: true)
        try check(table.toolsRunning == [.claudeCode], "the CPU and RAM lists fold only Claude Code's sessions, with only its logo")
        let listed = ResourceTable.withoutSessions(state.groups, sessions: state.agentSessions).flatMap(\.members).map(\.pid)
        try check(listed.contains(30) && listed.contains(31) && !listed.contains(20), "Codex's processes are listed like any other process; Claude Code's stay in its session")

        // The next sample does not read Codex's folder either.
        let calls = await engine.folderCalls.count
        state.requestRefresh()
        await state.waitForRefresh()
        let asked = await engine.folderCalls
        try check(asked.count == calls + 1 && asked.last == [20], "only the tool that is on has its working directory read")

        state.settings.agentToolsOn = []
        try check(state.agentSessions.isEmpty && state.agentLimits.tiles(at: Date()).isEmpty, "both off: no session and no tile")
        try check(tools(of: board()).isEmpty && AgentsBoardModel(board()).liveCount == 0 && overview().sessions?.count == 0 && overview().limits.isEmpty,
                  "both off: the Agents model and Overview hold nothing of either tool")
        try check(marks().isEmpty, "both off: no attention line about an agent")
        try check(state.settings.agentToolsOn.isEmpty, "both off is what the Agents screen's one line and its button stand for")
        state.requestRefresh()
        await state.waitForRefresh()
        let after = await engine.folderCalls.count
        try check(after == calls + 1, "both off: no working directory is read at all")
        try check(ResourceTable.withoutSessions(state.groups, sessions: state.agentSessions).flatMap(\.members).map(\.pid).sorted() == [10, 20, 21, 30, 31],
                  "both off: every agent process is an ordinary process")

        state.settings.agentToolsOn = AgentTool.all
        state.requestRefresh()
        await state.waitForRefresh()
        try check(Set(state.agentSessions.map(\.tool)) == [.claudeCode, .codex], "switched on again, both tools have their sessions back")
        state.stop()
    }

    private static func aToolSwitchedOffIsNotRead() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let log = ToolLog()
        let state = AppState(processEngine: ScriptedProcessEngine(), cleanDefaults: defaults, limitReader: { log.add($0); return fakeReads($0) })
        await state.refreshLimits()
        state.settings.agentToolsOn = [.claudeCode]
        await state.refreshLimits()
        state.settings.agentToolsOn = [.codex]
        await state.refreshLimits()
        state.settings.agentToolsOn = []
        await state.refreshLimits()
        try check(log.all == [AgentTool.all, [.claudeCode], [.codex], []], "the reader is asked for the tools that are on, and no other")
        try check(state.agentLimits.tiles(at: Date()).isEmpty && state.agentLimits.outcomes.isEmpty, "a reader that answered anyway is not shown for a tool that is off")

        // The real sources: a source that is skipped is never opened, so a log in an unknown format reads as nothing, not as unreadable.
        let home = FileManager.default.temporaryDirectory.appending(path: "tiny-tools-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let limits = ClaudeLimitsSetup.limitsDirectory(home)
        try FileManager.default.createDirectory(at: limits, withIntermediateDirectories: true)
        let now = Int(Date().timeIntervalSince1970)
        try Data("{\"written_at\":\(now),\"seven_day\":{\"used_percentage\":8,\"resets_at\":\(now + 3600)}}".utf8)
            .write(to: limits.appending(path: ClaudeLimitsTap.fileName))
        let day = home.appending(path: ".codex/sessions/2026/11/02")
        try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
        try Data("{\"payload\":{\"rate_limits\":\"changed\"}}\n".utf8).write(to: day.appending(path: "log.jsonl"))
        let both = AgentLimitReads.read(home: home)
        guard case .reading = both.claudeCode, both.codex == .unrecognised else { throw CheckFailure(message: "both sources are there to be read") }
        let claudeOnly = AgentLimitReads.read(home: home, tools: [.claudeCode])
        try check(claudeOnly.codex == .noReading && claudeOnly.claudeCode == both.claudeCode, "Codex off: its session log is not read")
        let codexOnly = AgentLimitReads.read(home: home, tools: [.codex])
        try check(codexOnly.claudeCode == .noReading && codexOnly.codex == .unrecognised, "Claude Code off: its limits file is not read")
        try check(AgentLimitReads.read(home: home, tools: []).claudeCode == .noReading && AgentLimitReads.read(home: home, tools: []).codex == .noReading,
                  "both off: neither source is read")
        try check(LimitHistoryRecorder.readHome(home, tools: []).isEmpty && !LimitHistoryRecorder.readHome(home, tools: [.claudeCode]).isEmpty,
                  "the history's own read skips a tool that is off too")
        let seen = ToolLog()
        let recorder = LimitHistoryRecorder(readFiles: { seen.add($0); return [] })
        recorder.tools = [.codex]
        await recorder.readOnce()
        try check(seen.all == [[.codex]], "the history recorder reads for the tools it was told are on")
    }

    private static func theSwitchAndTheTileShowOneState() async throws {
        func claudeTile(_ setup: ClaudeLimitsSetup.State, on: Bool = true) -> AgentLimitTile? {
            AgentLimitReads(claudeSetup: setup, tools: on ? AgentTool.all : [.codex]).tiles(at: Date()).first { $0.tool == .claudeCode }
        }
        let absent = ClaudeLimitsSwitch(setup: .absent)
        try check(absent.isDisabled && !absent.isOn && claudeTile(.absent) == nil, "where Claude Code is not set up the switch is off and disabled, and there is no tile")
        for statusLine in [false, true] {
            let available = ClaudeLimitsSwitch(setup: .available(statusLine: statusLine))
            guard case .offer? = claudeTile(.available(statusLine: statusLine))?.content else { throw CheckFailure(message: "available offers") }
            try check(!available.isOn && !available.isDisabled, "set up but not installed: the switch is off and can be turned on, as the tile offers")
        }
        let installed = ClaudeLimitsSwitch(setup: .installed)
        try check(installed.isOn && !installed.isDisabled && claudeTile(.installed)?.removable == true, "installed: the switch is on, and the tile has `Turn off`")
        try check(claudeTile(.installed, on: false) == nil && installed.isOn && !installed.isDisabled,
                  "Claude Code switched off: the tile is gone, and the switch still shows what is installed and can be turned off")
        try check(ClaudeLimitsSwitch.note == "Adds a step to Claude Code’s status line. Turning this off restores yours.", "the line under the switch")

        // The real change: the switch follows what is installed, from a state's own reads and its own button.
        let home = FileManager.default.temporaryDirectory.appending(path: "tiny-switch-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: ClaudeLimitsSetup.claudeDirectory(home), withIntermediateDirectories: true)
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let state = AppState(processEngine: ScriptedProcessEngine(), cleanDefaults: defaults,
                             limitReader: { AgentLimitReads.read(home: home, tools: $0) }, limitsHome: home)
        func shown() -> (ClaudeLimitsSwitch, AgentLimitTile?) {
            let reads = state.agentLimits
            return (ClaudeLimitsSwitch(setup: reads.claudeSetup),
                    reads.tiles(at: Date(), note: state.claudeLimitsError).first { $0.tool == .claudeCode })
        }
        await state.refreshLimits()
        try check(!shown().0.isOn && !shown().0.isDisabled && shown().1?.removable == false, "before: off, and the tile offers")
        await state.claudeLimits(.turnOn)
        try check(shown().0.isOn && shown().1?.removable == true, "turning it on installs the step: the switch is on and the tile has `Turn off`")
        state.settings.agentToolsOn = [.codex]
        try check(shown().0.isOn && !shown().0.isDisabled && shown().1 == nil, "with Claude Code off the installed step is still shown, and the switch can remove it")
        state.settings.agentToolsOn = AgentTool.all
        await state.claudeLimits(.turnOff)
        try check(!shown().0.isOn && shown().1?.removable == false, "turning it off removes the step: the switch is off and the tile offers again")

        // A change that did nothing leaves the switch where it was and shows the tile's own note.
        try Data("{\"statusLine\":5}".utf8).write(to: ClaudeLimitsSetup.settingsFile(home))
        await state.claudeLimits(.turnOn)
        let refused = shown()
        try check(!refused.0.isOn && refused.1?.note != nil && refused.1?.note == state.claudeLimitsError,
                  "a refused change leaves the switch off and gives the switch the tile's reason")
        state.stop()
    }

    /// A session is ended when its process is gone, not when its tool is switched off: off then on with the process still there is one
    /// running session and no ended one, and a process that exits while its tool is on is still recorded.
    private static func switchingAToolOffEndsNothing() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let claude = [process(20, "claude", cpu: 80, path: "/bin/claude")]
        let codex = [process(30, "codex", cpu: 40, path: "/bin/codex"), process(31, "node", parent: 30, cpu: 5, path: "/bin/node")]
        let engine = ScriptedProcessEngine()
        await engine.setFolders([20: "/dev/tinysift", 30: "/dev/other"])
        let state = AppState(processEngine: engine, cleanDefaults: defaults, limitReader: { fakeReads($0) })
        state.readsAgents = true
        state.statsRegions = [.agents]
        func sample(_ at: UInt64, _ rows: [FfiProcessInfo]) async {
            await engine.next(.success(ResourceHistoryTests.snapshot(at, rows, cpu: 40, used: 500)))
            state.requestRefresh()
            await state.waitForRefresh()
        }
        let endedRows = { AgentsBoardModel(state.agentsBoardInputs(held: nil, pinned: nil, locked: false, now: Date())).sessions.ended.map(\.tool) }
        await sample(10, claude + codex)
        try check(Set(state.agentSessions.map(\.tool)) == [.claudeCode, .codex] && state.statsFacts.ended.entries.isEmpty, "both running, nothing ended")
        state.settings.agentToolsOn = [.claudeCode]
        await sample(12, claude + codex)
        try check(state.agentSessions.map(\.tool) == [.claudeCode] && state.statsFacts.ended.entries.isEmpty, "Codex switched off: its session leaves the list with no ended record")
        state.settings.agentToolsOn = AgentTool.all
        await sample(14, claude + codex)
        try check(Set(state.agentSessions.map(\.tool)) == [.claudeCode, .codex] && state.statsFacts.ended.entries.isEmpty && endedRows().isEmpty,
                  "switched on again with the process still there: one running session, no ended twin")
        await sample(16, claude)
        try check(state.agentSessions.map(\.tool) == [.claudeCode] && state.statsFacts.ended.entries.map(\.tool) == [.codex] && endedRows() == [.codex],
                  "a process that really exited while its tool was on is recorded as ended")
        state.stop()
    }

    private static func theEmptyLineNamesTheToolsThatAreOn() throws {
        try check(AgentsPresentation.noSessions(on: [.claudeCode]) == "No Claude Code session running", "only Claude Code on: its form")
        try check(AgentsPresentation.noSessions(on: [.codex]) == "No Codex session running", "only Codex on: its form")
        try check(AgentsPresentation.noSessions(on: [.claudeCode, .codex]) == "No Claude Code or Codex session running", "both on: today's sentence")
        try check(AgentsPresentation.noSessions(on: AgentTool.all) == "No Claude Code, Codex, Antigravity or OpenCode session running"
                  && AgentsPresentation.noSessions == AgentsPresentation.noSessions(on: AgentTool.all), "every tool on: commas, then or before the last")
        for tools in [[AgentTool.claudeCode], [.codex], Array(AgentTool.all)] {
            let verdict = AgentsBoardModel(AgentsBoardInputs(sessions: [], tools: Set(tools), now: base)).verdict
            try check(verdict.second.spoken == AgentsPresentation.noSessions(on: Set(tools)), "the Agents page says it for \(tools.count) tool(s) on")
        }
    }

    private static func require<Value>(_ value: Value?, _ message: String) throws -> Value {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }
}
