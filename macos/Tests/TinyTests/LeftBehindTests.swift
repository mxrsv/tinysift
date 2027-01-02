import Foundation
import TinyEngine

/// What ended agent sessions left running: who is remembered, what may be quit, its words, and the order a Quit asks in. Nothing here
/// reads or signals a real process.
@MainActor
enum LeftBehindTests {
    static func run() async throws {
        try remembersWhatRanInASession()
        try aServerThatDetachesIsStillTheSessions()
        try nothingIsGuessed()
        try pidReuseIsAnotherProcess()
        try laterChildrenJoinAndLiveSessionsAreLeftAlone()
        try sharedServicesAreNeverListed()
        try onlyTestBrowsersAmongInstalledApps()
        try toolsSwitchedOffAreForgotten()
        try namesAndCaptions()
        try theSheetLeadsWithThem()
        try theQuestion()
        try await quitAsksTheTopFirst()
        try await theAnswerChecksTheListAgain()
        try await theAppListsWhatASessionLeft()
        print("PASS LeftBehindTests")
    }

    private struct Failure: Error, CustomStringConvertible { let description: String }
    private static func expect(_ condition: Bool, _ what: String, line: Int = #line) throws {
        if !condition { throw Failure(description: "LeftBehindTests:\(line): \(what)") }
    }

    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    private static func row(_ pid: UInt32, _ name: String, parent: UInt32 = 1, started: UInt64? = nil, path: String? = nil, memory: UInt64? = 100 << 20,
                            refusal: FfiRefusal? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: started ?? UInt64(pid), cpuPercent: 0,
                       cpuMeasured: true, memoryBytes: memory, executablePath: path ?? "/bin/\(name)", cpuTimeNs: nil, refusal: refusal)
    }

    private static func task(_ row: FfiProcessInfo, _ name: String?, runner: Bool = false, automated: Bool = false) -> (ProcessIdentity, FfiProcessTask) {
        (row.identity, FfiProcessTask(pid: row.pid, startTime: row.startTime, name: name, isRunner: runner, isAutomatedBrowser: automated))
    }

    /// Samples `lists` 25 seconds apart.
    private static func track(_ lists: [[FfiProcessInfo]], tools: Set<AgentTool> = AgentTool.all) -> LeftBehindTracker {
        var tracker = LeftBehindTracker()
        for (index, rows) in lists.enumerated() {
            let folders = Dictionary(rows.map { ($0.pid, "/dev/landing") }, uniquingKeysWith: { first, _ in first })
            tracker.observe(AgentSessions.make(rows, workingDirectories: folders), rows: rows, at: start.addingTimeInterval(Double(index) * 25), tools: tools)
        }
        return tracker
    }

    private static func trees(_ tracker: LeftBehindTracker, _ rows: [FfiProcessInfo], _ tasks: [(ProcessIdentity, FfiProcessTask)] = []) -> [LeftBehindTree] {
        LeftBehindFinder.trees(tracker.left, rows: rows, sessions: AgentSessions.make(rows, workingDirectories: [:]), tasks: Dictionary(uniqueKeysWithValues: tasks))
    }

    private static let claude = row(10, "claude"), shell = row(11, "zsh", parent: 10), server = row(12, "node", parent: 11)
    private static let orphan = row(12, "node", parent: 1)

    private static func remembersWhatRanInASession() throws {
        let running = track([[claude, shell, server]])
        try expect(running.seen.count == 2 && running.left.isEmpty, "a running session's processes are remembered and not left")
        let ended = track([[claude, shell, server], [orphan]])
        try expect(ended.left.isEmpty, "the first sample without the session leaves its processes time to close")
        let left = track([[claude, shell, server], [orphan], [orphan]])
        try expect(left.left.keys.map(\.pid) == [12], "what outlived the session is left")
        try expect(left.left.values.first?.endedAt == start, "the session ended at the last sample that held it")
        try expect(trees(left, [orphan]).first?.session.folder == "landing", "the folder is the session's")
        try expect(track([[claude, shell, server], [orphan], [orphan], []]).seen.isEmpty, "one that exited is forgotten")
        var late = left
        late.observe([], rows: [], at: start, tools: AgentTool.all)
        try expect(late == left, "a sample older than the newest changes nothing")
    }

    private static func aServerThatDetachesIsStillTheSessions() throws {
        let detached = track([[claude, shell, server], [claude, orphan]])
        try expect(detached.seen[orphan.identity] != nil && detached.left.isEmpty, "a detached server is remembered while its session runs")
        let list = [orphan]
        try expect(trees(track([[claude, shell, server], [claude, orphan], list, list]), list).count == 1, "and is left once the session ends")
    }

    private static func nothingIsGuessed() throws {
        let stranger = row(40, "node", parent: 1)
        let list = [orphan, stranger]
        let left = trees(track([[claude, shell, server, stranger], list, list]), list)
        try expect(left.flatMap(\.members).map(\.pid) == [12], "a process never seen in a session is not listed, whatever its parent")
        let locked = row(12, "node", parent: 1, refusal: .systemProcess)
        try expect(trees(track([[claude, shell, server], [locked], [locked]]), [locked]).isEmpty, "one core refuses is not listed")
    }

    private static func pidReuseIsAnotherProcess() throws {
        let other = row(12, "node", parent: 1, started: 900)
        try expect(track([[claude, shell, server], [other], [other]]).left.isEmpty, "the same PID with another start time is another process")
    }

    private static func laterChildrenJoinAndLiveSessionsAreLeftAlone() throws {
        let worker = row(13, "esbuild", parent: 12)
        let list = [orphan, worker]
        let found = trees(track([[claude, shell, server], [orphan], list]), list)
        try expect(found.count == 1 && found[0].members.map(\.pid) == [12, 13], "what it started later is in its tree, below it")
        try expect(trees(track([[claude, shell, server], list, [row(13, "esbuild")]]), [row(13, "esbuild")]).count == 1, "and stays when its parent exits")
        let agent = row(50, "codex", parent: 12), tool = row(51, "git", parent: 50)
        let busy = [orphan, agent, tool]
        try expect(trees(track([[claude, shell, server], busy, busy]), busy).isEmpty, "a process above a running session is not listed")
        let sibling = row(15, "node", parent: 12)
        let shared = [orphan, sibling, agent, tool]
        try expect(trees(track([[claude, shell, server, sibling], shared, shared]), shared).isEmpty, "nor a worker of that process")
        let older = row(14, "node", parent: 12, started: 2)
        try expect(!track([[claude, shell, server], [orphan, older]]).seen.keys.contains(older.identity), "a child older than its parent is a reused PID")
    }

    private static func sharedServicesAreNeverListed() throws {
        let git = [row(22, "git")]
        try expect(trees(track([[claude, shell, row(22, "git", parent: 11)], git, git]), git).isEmpty, "Git's file monitor is not a leftover")
        let tmux = row(20, "tmux", parent: 11), pane = row(21, "vim", parent: 20)
        let list = [row(20, "tmux"), pane]
        try expect(trees(track([[claude, shell, tmux, pane], list, list]), list).isEmpty, "a terminal multiplexer and what runs in it are nobody's leftovers")
    }

    private static func onlyTestBrowsersAmongInstalledApps() throws {
        let path = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
        let inside = row(30, "Google Chrome", parent: 11, path: path), chrome = row(30, "Google Chrome", path: path)
        let tracker = track([[claude, shell, inside], [chrome], [chrome]])
        try expect(trees(tracker, [chrome]).isEmpty, "an installed browser waits for its command line")
        try expect(trees(tracker, [chrome], [task(chrome, nil)]).isEmpty, "a browser a person uses is not listed")
        try expect(trees(tracker, [chrome], [task(chrome, nil, automated: true)]).count == 1, "one a program drives is")
        let helper = row(32, "Google Chrome Helper", parent: 30, path: "/Applications/Google Chrome.app/Contents/Frameworks/H.app/Contents/MacOS/H")
        try expect(trees(tracker, [chrome, helper], [task(chrome, nil, automated: true)]).first?.members.count == 2, "its helpers are its own, flag or not")
        let editor = "/Applications/Editor.app/Contents/MacOS/Editor"
        let opened = [row(33, "Editor", path: editor), row(34, "zsh", parent: 33), row(35, "node", parent: 34)]
        let during = [claude, shell, row(33, "Editor", parent: 11, path: editor), opened[1], opened[2]]
        try expect(trees(track([during, opened, opened]), opened).isEmpty, "what a person runs in an app an agent opened is theirs")
        let make = row(36, "make", parent: 11, path: "/Applications/Xcode.app/Contents/Developer/usr/bin/make"), web = row(37, "node", parent: 36)
        let kept = [row(37, "node")]
        try expect(trees(track([[claude, shell, make, web], kept, kept]), kept).count == 1, "Xcode's command line tools are not its app")
        let test = row(31, "Google Chrome for Testing", path: "/Users/me/Library/Caches/ms-playwright/Google Chrome for Testing.app/Contents/MacOS/x")
        try expect(!LeftBehindFinder.isInstalledApp(test), "a downloaded test browser is not an installed app")
    }

    private static func toolsSwitchedOffAreForgotten() throws {
        try expect(track([[claude, shell, server], [orphan], [orphan]], tools: [.codex]).seen.isEmpty, "a tool switched off is not remembered")
        var tracker = track([[claude, shell, server], [orphan], [orphan]])
        tracker.observe([], rows: [orphan], at: start.addingTimeInterval(75), tools: [.codex])
        try expect(tracker.seen.isEmpty, "switching it off forgets what it left")
    }

    private static func tree(_ members: [FfiProcessInfo], ago: Double = 0) -> LeftBehindTree {
        LeftBehindTree(session: .init(id: "s\(members[0].pid)", tool: .claudeCode, folder: "landing"), endedAt: start.addingTimeInterval(-ago), members: members)
    }

    private static func namesAndCaptions() throws {
        func name(_ members: [FfiProcessInfo], _ tasks: [(ProcessIdentity, FfiProcessTask)] = []) -> String {
            LeftBehindFinder.name(tree(members), tasks: Dictionary(uniqueKeysWithValues: tasks))
        }
        let npm = row(12, "node", parent: 11)
        let next = row(13, "node", parent: 12)
        try expect(name([shell, npm, next], [task(npm, "npm run dev", runner: true), task(next, "next dev")]) == "next dev", "the server names a tree")
        try expect(name([shell, npm], [task(npm, "npm run dev", runner: true)]) == "npm run dev", "else the command that started it")
        try expect(name([shell]) == "zsh", "else the process itself")
        try expect(name([row(14, "Google Chrome for Testing")]) == "Chrome for Testing" && name([row(14, "redis-server")]) == "redis-server", "a program by its own name")
        let words: [(Double, String)] = [(5, "ended just now"), (720, "ended 12 min ago"), (7500, "ended 2 h ago"), (90000, "ended yesterday"), (260_000, "ended 3 days ago")]
        for (ago, text) in words { try expect(LeftBehindRow.ended(start.addingTimeInterval(-ago), now: start) == text, text) }
        let model = LeftBehindModel([tree([npm, next], ago: 7500)], ports: [npm.identity: [3000], next.identity: [3000, 24678, 9229]], now: start)
        try expect(model.rows[0].caption == "landing · ports 3000, 9229 +1 · ended 2 h ago", "ports once each, in order: \(model.rows[0].caption)")
        try expect(model.rows[0].memory == AgentsMemory.sheetSize(200 << 20) && model.total == model.rows[0].memory, "memory sums the tree")
        try expect(model.quitAll == nil && LeftBehindModel([tree([npm]), tree([shell])]).quitAll == "Quit All 2…", "Quit All only for more than one")
    }

    private static func theSheetLeadsWithThem() throws {
        var inputs = AgentsBoardInputs(sessions: AgentSessions.make([claude], workingDirectories: [:]))
        try expect(AgentsSheetModel(inputs).left == nil && !AgentsSheetModel(inputs).caption.contains("left"), "nothing left, nothing said")
        inputs.left = LeftBehindModel([tree([server])], now: start)
        let model = AgentsSheetModel(inputs)
        try expect(model.left?.rows.count == 1 && model.caption.hasSuffix(" · 1 process left behind"), "the header counts them: \(model.caption)")
        inputs.sessions = nil
        try expect(AgentsSheetModel(inputs).left == nil, "none while the sessions are unread")
    }

    private static func theQuestion() throws {
        let one = LeftBehindModel([tree([server])], tasks: Dictionary(uniqueKeysWithValues: [task(server, "next dev")]), ports: [server.identity: [3000]], now: start)
        let single = LeftBehindQuit.request(one.rows)
        try expect(single?.title == "Quit “next dev”?" && single?.confirmLabel == "Quit" && single?.isDestructive == false, "one is named")
        try expect(single?.copy.rows.first?.caption == "landing · 3000" && single?.copy.rows.first?.symbol == "terminal", "its line says where")
        let two = LeftBehindQuit.request(LeftBehindModel([tree([server]), tree([shell])], now: start).rows)
        try expect(two?.title == "Quit 2 processes?" && two?.confirmLabel == "Quit 2" && two?.rows.count == 2, "several are counted and listed")
        try expect(LeftBehindQuit.request([]) == nil, "nothing to ask about asks nothing")
    }

    /// Keeps what it was asked to end, in order, and ends nothing.
    @MainActor private final class Recorder {
        var calls: [FfiTerminateTarget] = []
        var results: [UInt32: FfiTerminateOutcome] = [:]
        var terminate: ActionState.Terminate {
            { target, _ in await self.record(target) }
        }
        private func record(_ target: FfiTerminateTarget) -> FfiTerminateOutcome {
            calls.append(target)
            return results[target.pid] ?? .exited
        }
    }

    private static func snapshot(_ sampledAt: UInt64, _ rows: [FfiProcessInfo]) -> FfiProcessSnapshot {
        FfiProcessSnapshot(processes: rows, sampledAt: sampledAt, cpuMeasured: true,
                           systemUsage: FfiSystemUsage(cpuPercent: nil, cpuWarmingUp: false, memoryUsedBytes: nil, memoryTotalBytes: nil, memoryAppsBytes: nil,
                                                       memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil,
                                                       loadAverage: nil, swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: nil))
    }

    /// Runs one Quit through the real action state and a recorder in place of the engine.
    private static func quit(_ targets: [LeftBehindTarget], _ results: [UInt32: FfiTerminateOutcome]) async throws -> (asked: [UInt32], notice: ActionNotice?) {
        let recorder = Recorder()
        recorder.results = results
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-left-behind-checks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let actions = ActionState(terminate: recorder.terminate, quitApp: { _ in .exited }, marker: InFlightMarker(directory: directory))
        let request = ActionRequest(target: .leftBehind(targets), title: "", message: "", confirmLabel: "Quit", isDestructive: false, summary: "Quit")
        actions.request(request)
        await actions.confirm(request)?.value
        return (recorder.calls.map(\.pid), actions.notice)
    }

    private static func quitAsksTheTopFirst() async throws {
        let targets = [LeftBehindTarget(name: "next dev", processes: [shell, server]), LeftBehindTarget(name: "vite", processes: [row(30, "node"), row(31, "node", parent: 30)])]
        let both = try await quit(targets, [12: .alreadyExited])
        try expect(both.asked == [11, 12, 30, 31] && both.notice?.text == "Quit 2 of 2 processes." && both.notice?.tone == .success, "each top first: \(both)")
        let busy = try await quit(targets, [11: .stillRunning])
        try expect(busy.asked == [11, 30, 31], "nothing below one that is still running is touched: \(busy.asked)")
        try expect(busy.notice?.text == "Quit 1 of 2 processes. 1 still running." && busy.notice?.tone == .warning, "and the notice says so")
        let single = try await quit([targets[0]], [11: .identityChanged])
        try expect(single.asked == [11] && single.notice?.tone == .failure, "a changed process stops its tree")
        let deep = [LeftBehindTarget(name: "next dev", processes: [shell, server, row(13, "node", parent: 12), row(14, "node", parent: 11)])]
        try expect(try await quit(deep, [12: .stillRunning]).asked == [11, 12, 14], "nor below one further down; its siblings are asked")
        let gone = try await quit([targets[0]], [11: .alreadyExited, 12: .alreadyExited])
        try expect(gone.notice?.text == "“next dev” had already exited. Nothing was quit.", "one already gone is said")
    }

    private static func theAnswerChecksTheListAgain() async throws {
        let targets = [LeftBehindTarget(name: "next dev", processes: [orphan, row(13, "esbuild", parent: 12)])]
        let now = [orphan]
        try expect(LeftBehindQuit.stands(targets, trees: [tree(now)], rows: now), "one that exited meanwhile is no reason to stop")
        try expect(!LeftBehindQuit.stands(targets, trees: [], rows: now), "one that may no longer be quit is")
        LeftBehindSwitch.override = false
        defer { LeftBehindSwitch.override = nil }
        try expect(!LeftBehindSwitch.isOn, "off")
    }

    private static func theAppListsWhatASessionLeft() async throws {
        LeftBehindSwitch.override = true
        defer { LeftBehindSwitch.override = nil }
        let engine = ScriptedProcessEngine()
        let suite = "tinysift-left-behind-" + UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        guard let defaults = UserDefaults(suiteName: suite) else { throw Failure(description: "fixture defaults") }
        let recorder = Recorder()
        let state = AppState(processEngine: engine, markerDirectory: directory, cleanDefaults: defaults, limitReader: { _ in AgentLimitReads() },
                             limitsHome: directory, terminate: recorder.terminate, quitApp: { _ in .exited })
        defer {
            state.stop()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        state.readsAgents = true
        state.statsRegions = [.agents]
        await engine.setTasks([FfiProcessTask(pid: 12, startTime: 12, name: "next dev", isRunner: false, isAutomatedBrowser: false)])
        func sample(_ at: UInt64, _ rows: [FfiProcessInfo]) async {
            await engine.next(.success(snapshot(at, rows)))
            state.requestRefresh()
            await state.waitForRefresh()
        }
        func sheet() -> AgentsSheetModel { AgentsSheetModel(state.agentsBoardInputs(held: nil, locked: false, now: Date(timeIntervalSince1970: 1_200))) }
        // The session is seen by a read taken while nothing is open.
        await engine.next(.success(snapshot(1_000, [claude, shell, server])))
        await state.readAppsInBackground()
        await sample(1_060, [orphan])
        try expect(sheet().left == nil, "not in the first list after the session")
        await sample(1_085, [orphan])
        try expect(sheet().left?.rows.map(\.name) == ["next dev"], "then it is listed, by what it runs")
        try expect(await engine.taskCalls == [[12]], "a command line is read once, and only for what was left")
        await sample(1_110, [orphan])
        try expect(await engine.taskCalls.count == 1, "and not again")

        state.quitLeftBehind([ProcessIdentity(pid: 12, startTime: 13)])
        try expect(state.actions.pending == nil && state.actions.notice == LeftBehindQuit.gone, "one that is not listed asks nothing")
        state.quitLeftBehind([orphan.identity])
        try expect(state.actions.pending?.title == "Quit “next dev”?" && recorder.calls.isEmpty, "a listed one asks first")
        // A new session takes it up before the answer; its tool is off in Settings, and it still counts.
        state.settings.agentToolsOn = [.claudeCode]
        await sample(1_135, [orphan, row(50, "codex", parent: 12)])
        if let asked = state.actions.pending { await state.actions.confirm(asked)?.value }
        try expect(recorder.calls.isEmpty && state.actions.notice == LeftBehindQuit.changed, "and nothing is sent once a session runs in it")

        LeftBehindSwitch.override = false
        await sample(1_160, [orphan])
        try expect(state.statsFacts.left == LeftBehindTracker() && state.statsFacts.leftTasks.isEmpty && sheet().left == nil, "off, it forgets")
    }
}
