import Foundation
import TinyEngine

/// Who reads: the window, the popover and a sleeping Mac each have their own say, and the window's history and probes keep
/// the meaning they had before the popover existed.
@MainActor enum SamplingReaderTests {
    static func run() async throws {
        try await popoverAloneSamplesAndRecordsNoHistory()
        try await closingThePopoverStopsSampling()
        try await windowShowingOverASamplingPopoverKeepsOneSample()
        try await popoverOverVisibleWindowChangesNothingTheWindowShows()
        try await sleepStopsEveryReader()
        try await sessionsReadFoldersForRootsOnly()
        try await sidebarValuesAreCurrentReadingsOnly()
        try await limitsAreReadOnlyWhileAScreenShowsThem()
        try await overviewRanksWithoutAgentsOnlyBehindTheSwitch()
        try limitFilesBecomeTiles()
        try await lsofProbesKeepThePortsPace()
        try await theListMovesEvery25SecondsAndTheTotalsEveryTick()
        try await theOpenPanelReadsItsPIDsAtTheTotalsPace()
        try await theListCountsItsTwentyFiveSecondsFromTheReadsStart()
        try await aListReadOverAShortStretchIsReadAgainAtTheNextTick()
        try await aShortReadIsRememberedByTheReadAfterIt()
        try await aTotalsReadThatBeganBeforeAListReadNeverOverwritesIt()
        print("PASS: 17 sampling reader checks (a short read's start still dates the next read's window, the list every 25 s and the totals every tick, the open panel's PIDs at the totals' pace, popover alone, closing, window over popover, popover over window, sleep, sessions, sidebar values, limit reads follow the screen, Overview's ranking behind the switch, limit files, lsof probes' pace, the 25 s counted from the read's start, a short-window list read again at the next tick, a totals read that began before a list read is dropped)")
    }

    /// SP96: a tick reads the totals alone until 25 s have passed since the list; the grid's groups change only on a list read, the
    /// totals on every tick, and opening CPU, an action finishing and the 25 s mark each read the list at once.
    private static func theListMovesEvery25SecondsAndTheTotalsEveryTick() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        var now: TimeInterval = 1_000
        state.uptime = { now }
        await engine.next(.success(sample(10, [row(1, "First")])))
        state.requestRefresh()
        await state.waitForRefresh()
        try check(state.groups.map(\.name) == ["First"] && state.systemUsage?.cpuPercent == 40, "the first list read sets the groups and the totals")
        await engine.next(.success(sample(35, [row(2, "Second")])))
        for (step, cpu) in [(2.0, Float(55)), (12, 70), (23, 85)] {
            now = 1_000 + step
            await engine.nextTotals(ResourceHistoryTests.snapshot(0, [], cpu: cpu, used: 600).systemUsage)
            state.tick()
            await state.waitForTotals()
            await state.waitForRefresh()
            try check(state.systemUsage?.cpuPercent == cpu, "\(step) s: the verdict follows the totals' tick")
            try check(state.groups.map(\.name) == ["First"], "\(step) s: the grid keeps the last list's groups")
        }
        var lists = await engine.listCalls
        try check(lists == 1, "no list read before 25 s")
        now = 1_024
        state.tick()
        await state.waitForRefresh()
        lists = await engine.listCalls
        try check(lists == 2 && state.groups.map(\.name) == ["Second"], "the 25 s tick (with half a tick of slack) reads the list")
        now = 1_026
        state.screen = .cpu
        await state.waitForRefresh()
        lists = await engine.listCalls
        try check(lists == 3, "opening CPU reads the list at once")
        now = 1_028
        state.actions.onFinish()
        await state.waitForRefresh()
        lists = await engine.listCalls
        try check(lists == 4, "a finished Quit or Force Quit reads the list at once")
        now = 1_030
        state.tick()
        await state.waitForTotals()
        lists = await engine.listCalls
        try check(lists == 4, "and the 25 s count starts again from that read")
        state.stop()
    }

    /// The 25 s count starts when the read starts: a read that takes 3 s still has its next list at the tick 24 s after it began, not 27.
    private static func theListCountsItsTwentyFiveSecondsFromTheReadsStart() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        var now: TimeInterval = 1_000
        state.uptime = { now }
        await engine.next(.success(sample(10)))
        await engine.hold(call: 1)
        state.requestRefresh()
        await engine.waitForCall(1)
        now = 1_003
        await engine.release(call: 1)
        await state.waitForRefresh()
        await engine.nextTotals(ResourceHistoryTests.snapshot(0, [], cpu: 50, used: 600).systemUsage)
        now = 1_024
        state.tick()
        await state.waitForTotals()
        await state.waitForRefresh()
        let lists = await engine.listCalls
        try check(lists == 2, "the list comes at the tick 24 s after the read began, not 3 s later")
        state.stop()
    }

    /// A list that follows the last by less than a totals tick, or that had to warm up, measured CPU over a sliver: the next tick reads
    /// the list again instead of holding it for 25 s. A list after a full gap is held.
    private static func aListReadOverAShortStretchIsReadAgainAtTheNextTick() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        var now: TimeInterval = 1_000
        state.uptime = { now }
        await engine.next(.success(sample(10)))
        state.requestRefresh()
        await state.waitForRefresh()
        now = 1_001
        state.requestRefresh()
        await state.waitForRefresh()
        now = 1_003
        state.tick()
        await state.waitForRefresh()
        var lists = await engine.listCalls
        try check(lists == 3, "a read 1 s after the last is read again at the next tick")
        now = 1_005
        state.tick()
        await state.waitForTotals()
        lists = await engine.listCalls
        try check(lists == 3, "a read a full tick after the last is held for 25 s")
        let first = sample(10)
        await engine.next(.success(FfiProcessSnapshot(processes: first.processes, sampledAt: first.sampledAt, cpuMeasured: false,
                                                      systemUsage: first.systemUsage)))
        now = 1_010
        state.requestRefresh()
        await state.waitForRefresh()
        lists = await engine.listCalls
        await engine.next(.success(first))
        now = 1_012
        state.tick()
        await state.waitForRefresh()
        let after = await engine.listCalls
        try check(after == lists + 1, "a list that had to warm up is read again at the next tick")
        state.stop()
    }

    /// A short read's own start still dates the next read's CPU window, though it is not held for 25 s: a chain of quick reads stays short.
    private static func aShortReadIsRememberedByTheReadAfterIt() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        var now: TimeInterval = 1_000
        state.uptime = { now }
        await engine.next(.success(sample(10)))
        for step in 0..<3 {
            now = 1_000 + Double(step) * 0.6
            state.requestRefresh()
            await state.waitForRefresh()
        }
        now = 1_003.2
        state.tick()
        await state.waitForRefresh()
        var lists = await engine.listCalls
        try check(lists == 4, "the third read 0.6 s after the second is short too, so the next tick reads again")
        // One full read, a short one at 1.5 s, and a tick that re-reads 1 s after it: that re-read is short as well.
        let other = ScriptedProcessEngine()
        let second = AppState(processEngine: other)
        now = 2_000
        second.uptime = { now }
        await other.next(.success(sample(10)))
        second.requestRefresh()
        await second.waitForRefresh()
        now = 2_001.5
        second.requestRefresh()
        await second.waitForRefresh()
        now = 2_002.5
        second.tick()
        await second.waitForRefresh()
        now = 2_003.5
        second.tick()
        await second.waitForRefresh()
        lists = await other.listCalls
        try check(lists == 4, "a read 1 s after a short read is short: the next tick reads it again")
        state.stop()
        second.stop()
    }

    /// DA-core3, SP96: opening the panel reads the list at once; then each totals tick also reads the panel's PIDs (its group's members, and
    /// no other) and its figures move while the grid's groups stay; a PID core has not measured yet keeps the list read's figure; a list
    /// read replaces the panel's readings; closing stops the PID reads.
    private static func theOpenPanelReadsItsPIDsAtTheTotalsPace() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        var now: TimeInterval = 1_000
        state.uptime = { now }
        let chrome = [row(1, "Chrome"), row(2, "Chrome")], other = row(3, "Other")
        await engine.next(.success(sample(10, chrome + [other])))
        state.requestRefresh()
        await state.waitForRefresh()
        let group = try require(state.groups.first { $0.name == "Chrome" }, "Chrome is a group of two")
        now = 1_002
        state.openDetailPanel(bound: chrome[0].identity)
        await state.waitForRefresh()
        var lists = await engine.listCalls
        try check(lists == 2, "opening the panel reads the list at once")
        try check(Set(state.detailMembers) == Set(chrome.map(\.identity)), "the panel's PIDs are its group's members")
        func measured(_ pid: UInt32, _ cpu: Float?) -> FfiProcessInfo { ResourceHistoryTests.process(pid, name: pid == 3 ? "Other" : "Chrome", cpu: cpu, app: true) }
        await engine.nextPIDReadings([measured(1, 55), measured(2, nil), measured(3, 99)])
        await engine.nextTotals(ResourceHistoryTests.snapshot(0, [], cpu: 60, used: 600).systemUsage)
        now = 1_004
        state.tick()
        await state.waitForTotals()
        let calls = await engine.listForCalls
        try check(calls == [[1, 2]], "a totals tick reads the open panel's PIDs and no other")
        try check(state.systemUsage?.cpuPercent == 60, "and still the machine's totals")
        let shown = state.withDetailReads(group)
        try check(shown.members.first { $0.pid == 1 }?.cpuPercent == 55 && shown.members.first { $0.pid == 2 }?.cpuPercent == 10,
                  "the panel takes a measured PID's figure and keeps the list read's for one not yet measured")
        try check(state.detailProcesses.first { $0.pid == 3 }?.cpuPercent == 10, "a PID outside the panel's group is never taken")
        try check(state.groups.first { $0.name == "Chrome" }?.cpuPercent == 20 && state.groups.map(\.name).sorted() == ["Chrome", "Other"],
                  "the grid's groups and figures stay the list read's")
        lists = await engine.listCalls
        try check(lists == 2, "no list read before 25 s")
        now = 1_027
        state.tick()
        await state.waitForRefresh()
        try check(state.detailReads.isEmpty && state.groups.first { $0.name == "Chrome" }?.cpuPercent == 20, "a list read replaces the panel's readings")
        state.closeDetailPanel()
        now = 1_029
        state.tick()
        await state.waitForTotals()
        let after = await engine.listForCalls
        try check(after.count == 1, "a closed panel reads no PIDs")
        state.stop()
    }

    /// A totals read that began before a list read and resumes after it is older than what the list read applied: it is dropped, never
    /// written over the newer figures.
    private static func aTotalsReadThatBeganBeforeAListReadNeverOverwritesIt() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        var now: TimeInterval = 1_000
        state.uptime = { now }
        await engine.next(.success(sample(10, [row(1)])))
        state.requestRefresh()
        await state.waitForRefresh()
        await engine.nextTotals(ResourceHistoryTests.snapshot(0, [], cpu: 55, used: 600).systemUsage)
        await engine.holdTotals()
        now = 1_002
        state.tick()
        await engine.waitForTotalsCall(1)
        // The list read lands while the totals read is still out, then the older totals answer.
        await engine.next(.success(sample(35, [row(2)])))
        state.requestRefresh()
        await state.waitForRefresh()
        try check(state.systemUsage?.cpuPercent == 40, "the list read set the totals")
        await engine.releaseTotals()
        await state.waitForTotals()
        try check(state.systemUsage?.cpuPercent == 40, "the older totals read does not overwrite the list read's figures")
        now = 1_004
        state.tick()
        await state.waitForTotals()
        try check(state.systemUsage?.cpuPercent == 55, "a totals read that began after it is taken")
        state.stop()
    }

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }

    /// The selected process's detail and the listening ports each run `lsof` and extra samples: they keep a 10 s pace, not the
    /// list's, a new selection reads its detail at once, and ports are probed only while a screen shows them.
    private static func lsofProbesKeepThePortsPace() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        let process = row(1)
        await engine.next(.success(sample(10, [process])))
        func tick() async { state.requestRefresh(); await state.waitForRefresh() }
        await tick()
        var probes = await engine.listenerCalls
        try check(probes == 1, "the first window read on Overview probes the ports")
        state.select(process.identity)
        await state.waitForRefresh()
        var details = await engine.detailCalls
        try check(details == 1, "a new selection reads its detail at once")
        await tick()
        details = await engine.detailCalls
        probes = await engine.listenerCalls
        try check(details == 1 && probes == 1, "the next list sample inside 10 s probes neither the detail nor the ports")
        state.screen = .storage
        state.select(nil)
        await state.waitForRefresh()
        state.requestRefresh(includingPorts: true)
        await state.waitForRefresh()
        probes = await engine.listenerCalls
        try check(probes == 1, "a screen that shows no ports never probes them, even when asked")
        state.screen = .cpu
        await tick()
        probes = await engine.listenerCalls
        try check(probes == 2, "the first read back on a screen with ports probes them at once")
        state.stop()
    }

    /// The ranking and the rows follow one source: behind the switch a busy agent ranks as its own row and opens its session, and its
    /// editor ranks by what it uses itself; without the switch the editor keeps the agent and no session has a row.
    private static func overviewRanksWithoutAgentsOnlyBehindTheSwitch() async throws {
        func process(_ pid: UInt32, _ name: String, parent: UInt32 = 1, cpu: Float, memory: UInt64, path: String) -> FfiProcessInfo {
            FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(pid), cpuPercent: cpu,
                           cpuMeasured: true, memoryBytes: memory, executablePath: path, refusal: nil)
        }
        let rows = [process(10, "Editor", cpu: 10, memory: 100, path: "/Applications/Editor.app/Contents/MacOS/Editor"),
                    process(20, "claude", parent: 10, cpu: 80, memory: 1000, path: "/bin/claude"),
                    process(30, "Browser", cpu: 40, memory: 500, path: "/Applications/Browser.app/Contents/MacOS/Browser")]
        func ranked(behindSwitch: Bool) async -> (cpu: [String], memory: [String], sessions: Int, opened: [String]) {
            let engine = ScriptedProcessEngine()
            await engine.next(.success(sample(10, rows)))
            await engine.setFolders([20: "/dev/tinysift"])
            let state = AppState(processEngine: engine)
            state.readsAgents = true
            if behindSwitch { state.machine = MachineRecorder(engine: Engine()) }
            state.requestRefresh()
            await state.waitForRefresh()
            let cpu = state.overviewRanking.ordered(state.overviewRows, sort: .cpu)
            state.sort = .memory
            let memory = state.overviewRanking.ordered(state.overviewRows, sort: .memory)
            state.stop()
            return (cpu.map(\.name), memory.map(\.name), state.agentSessions.count, cpu.compactMap { state.overviewSession(of: $0)?.label })
        }
        let release = await ranked(behindSwitch: false), dev = await ranked(behindSwitch: true)
        try check(release.sessions == 1 && dev.sessions == 1, "both paths know the session")
        try check(release.cpu == ["Editor", "Browser"] && release.memory == ["Editor", "Browser"] && release.opened.isEmpty,
                  "with no recorder the editor ranks with its agent and no row is a session")
        try check(dev.cpu == ["tinysift", "Browser", "Editor"] && dev.memory == ["tinysift", "Browser", "Editor"] && dev.opened == ["tinysift"],
                  "with one the session ranks as its own row and the editor by what it uses itself")
    }

    private static func limitsAreReadOnlyWhileAScreenShowsThem() async throws {
        let later = Date.now.addingTimeInterval(3600)
        let reading = AgentLimitReading(tool: .codex, windows: [.init(minutes: 10080, usedPercent: 9, resetsAt: later)], readAt: .now)
        let reads = LimitReadCounter()
        let state = AppState(processEngine: ScriptedProcessEngine(), limitReader: { _ in
            reads.add()
            return AgentLimitReads(codex: .reading(reading))
        })
        try check(!state.limitsOnScreen, "a release's window never reads limits")
        state.readsAgents = true
        state.screen = .overview
        try check(state.limitsOnScreen, "Overview shows limits")
        state.screen = .agents
        try check(state.limitsOnScreen, "Agents shows limits")
        state.screen = .cpu
        try check(!state.limitsOnScreen, "CPU does not")
        state.screen = .agents
        state.popoverOpen = true
        state.visible = false
        try check(!state.limitsOnScreen, "the popover shows no limits, so a hidden window stops the read")
        state.visible = true
        state.popoverOpen = false
        state.asleep = true
        try check(!state.limitsOnScreen, "nothing reads while the Mac sleeps")
        state.asleep = false
        await state.refreshLimits()
        try check(reads.count == 1 && state.agentLimits.tiles(at: .now).map(\.tool) == [.codex], "a read reaches the tiles; a tool with no reading has none")
        let watch = Task { await state.watchLimits(every: .seconds(3600)) }
        while reads.count < 2 { await Task.yield() }
        watch.cancel()
        await watch.value
        try check(reads.count == 2, "watching reads at once, and cancelling ends it")
        state.stop()
    }

    private static func limitFilesBecomeTiles() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "tiny-limits-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let now = Date.now
        try check(AgentLimitReads.read(home: home) == AgentLimitReads() && AgentLimitReads.read(home: home).tiles(at: now).isEmpty,
                  "no file is no reading, and no tile")
        let claude = ClaudeLimitsSetup.limitsDirectory(home)
        try FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
        let reset = Int(now.timeIntervalSince1970) + 3600
        try Data("{\"written_at\":\(Int(now.timeIntervalSince1970)),\"seven_day\":{\"used_percentage\":8,\"resets_at\":\(reset)}}".utf8)
            .write(to: claude.appending(path: ClaudeLimitsTap.fileName))
        let day = home.appending(path: ".codex/sessions/2026/11/02")
        try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
        try Data("{\"payload\":{\"rate_limits\":\"changed\"}}\n".utf8).write(to: day.appending(path: "log.jsonl"))
        let tiles = AgentLimitReads.read(home: home).tiles(at: now)
        try check(tiles.map(\.tool) == [.claudeCode, .codex], "Claude Code, then Codex")
        if case .windows(let windows) = tiles[0].content {
            try check(windows.map(\.percentText) == ["92"], "the file's used percent becomes percent left")
        } else {
            try check(false, "Claude Code's file has windows")
        }
        if case .unavailable = tiles[1].content {} else { try check(false, "a log in a changed format is unavailable, never a number") }
    }

    private final class LimitReadCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var reads = 0
        var count: Int { lock.withLock { reads } }
        func add() { lock.withLock { reads += 1 } }
    }

    private static func row(_ pid: UInt32, _ name: String = "App", app: Bool = true) -> FfiProcessInfo {
        ResourceHistoryTests.process(pid, name: name, memory: 100, app: app)
    }

    private static func sample(_ at: UInt64, _ rows: [FfiProcessInfo]? = nil) -> FfiProcessSnapshot {
        ResourceHistoryTests.snapshot(at, rows ?? [row(1)], cpu: 40, used: 500)
    }

    /// With the window hidden, an open popover reads the process list, and that read stays out of the window's chart and
    /// never probes a port or a selection.
    private static func popoverAloneSamplesAndRecordsNoHistory() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        await engine.next(.success(sample(10)))
        state.visible = false
        state.popoverOpen = true
        await state.waitForRefresh()
        let calls = await engine.listCalls, probes = await engine.listenerCalls, details = await engine.detailCalls
        try check(calls == 2 && state.popoverFresh && state.processes.map(\.pid) == [1],
                  "a popover that opens first discards one sample, then shows the next as current")
        try check(state.history.cpu.samples.isEmpty && !state.snapshotIsCurrent && probes == 0 && details == 0,
                  "the popover's reads leave the window's history, freshness and probes alone")
        state.stop()
    }

    private static func closingThePopoverStopsSampling() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        await engine.next(.success(sample(10)))
        state.visible = false
        state.popoverOpen = true
        await state.waitForRefresh()
        state.popoverOpen = false
        try check(!state.popoverFresh, "closing the popover ends its freshness")
        state.requestRefresh()
        await state.waitForRefresh()
        let calls = await engine.listCalls
        try check(calls == 2 && !state.refreshing, "nothing samples once the window is hidden and the popover is closed")
        state.stop()
    }

    /// The popover was already sampling, so showing the window needs no warm-up discard, and only what the window then
    /// samples enters its history.
    private static func windowShowingOverASamplingPopoverKeepsOneSample() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        await engine.next(.success(sample(10)))
        state.visible = false
        state.popoverOpen = true
        await state.waitForRefresh()
        await engine.next(.success(sample(12)))
        state.visible = true
        await state.waitForRefresh()
        let calls = await engine.listCalls
        try check(calls == 3 && state.snapshotIsCurrent && state.history.cpu.samples.map(\.at) == [Date(timeIntervalSince1970: 12)],
                  "the window shown over a sampling popover takes one sample, and its history starts there")
        state.stop()
    }

    /// Opening the popover over a window that is already reading adds no sample and flickers nothing in the window.
    private static func popoverOverVisibleWindowChangesNothingTheWindowShows() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        await engine.next(.success(sample(10)))
        state.requestRefresh()
        await state.waitForRefresh()
        state.popoverOpen = true
        try check(state.snapshotIsCurrent && state.popoverFresh && !state.refreshing, "the window stays current and the popover shares its sample")
        state.popoverOpen = false
        let calls = await engine.listCalls
        try check(calls == 1 && state.snapshotIsCurrent, "closing the popover leaves the window's reading alone")
        state.stop()
    }

    private static func sleepStopsEveryReader() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        await engine.next(.success(sample(10)))
        state.visible = false
        state.popoverOpen = true
        await state.waitForRefresh()
        state.asleep = true
        try check(!state.popoverFresh && !state.popoverReads, "a sleeping Mac ends the popover's freshness")
        state.requestRefresh()
        await state.waitForRefresh()
        var calls = await engine.listCalls
        try check(calls == 2, "nothing samples while asleep, popover open or not")
        state.asleep = false
        await state.waitForRefresh()
        calls = await engine.listCalls
        try check(calls == 4 && state.popoverFresh, "waking with the popover open discards one sample and reads again")
        state.stop()
    }

    /// Only the agent processes that start a session have their folder read, and only when sessions are wanted.
    private static func sessionsReadFoldersForRootsOnly() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        let agent = row(7, "claude", app: false)
        await engine.next(.success(sample(10, [agent, row(8, "node", app: false), row(1)])))
        await engine.setFolders([7: "/Users/me/dev/tinysift"])
        state.visible = false
        state.popoverOpen = true
        await state.waitForRefresh()
        var asked = await engine.folderCalls
        try check(asked.isEmpty && state.agentSessions.isEmpty, "sessions are not read unless asked for")
        state.popoverOpen = false
        state.readsAgents = true
        state.popoverOpen = true
        await state.waitForRefresh()
        asked = await engine.folderCalls
        try check(asked == [[7]] && state.agentSessions.map(\.label) == ["tinysift"], "only the root's folder is read and names its session")
        state.stop()
    }

    /// A sidebar row shows a figure only from a current sample, and only for the rows that carry one.
    private static func sidebarValuesAreCurrentReadingsOnly() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        try check(AppState.Screen.allCases.allSatisfy { state.sidebarValue(of: $0) == nil }, "no sample, no sidebar value")
        let usage = FfiSystemUsage(cpuPercent: 38, cpuWarmingUp: false, memoryUsedBytes: 500, memoryTotalBytes: 1_000, memoryAppsBytes: nil,
                                   memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil,
                                   loadAverage: nil, swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: .warning)
        let agent = row(7, "claude", app: false)
        await engine.next(.success(FfiProcessSnapshot(processes: [agent, row(1)], sampledAt: 10, cpuMeasured: true, systemUsage: usage)))
        state.readsAgents = true
        state.requestRefresh()
        await state.waitForRefresh()
        try check(state.sidebarValue(of: .cpu) == ResourceFormat.percent(38) && state.sidebarValue(of: .memory) == "Warning"
                  && state.sidebarValue(of: .agents) == "\(state.workingAgentCount) working" && state.agentSessions.count == 1,
                  "CPU, RAM pressure and the working-session count come from the current sample")
        try check([AppState.Screen.overview, .clean, .storage, .apps].allSatisfy { state.sidebarValue(of: $0) == nil },
                  "Overview and the tools carry no value")
        state.visible = false
        try check(state.sidebarValue(of: .cpu) == nil && state.sidebarValue(of: .agents) == nil, "a sample that is not current shows nothing")
        try check(AppState.Screen.listed.contains(.agents), "a release's sidebar has the Agents row")
        state.stop()
    }
}
