import Foundation
import TinyEngine

@MainActor enum OverviewRankingTests {
    static func run() throws {
        try sameNamedBackgroundFolds()
        try smallSwingsKeepTheOrder()
        try clearLeadMovesUp()
        try leavingRowsDropAndNewRowsEnter()
        try firstUpdateRanksByCurrentValue()
        try workerChurnKeepsTheRow()
        try warmUpDoesNotFreezeTheOrder()
        try agentsLeaveOnlyWithAnAgentsScreen()
        try memoryRanksByItsByteCount()
        print("PASS: 9 overview ranking checks (folding, steady order, clear lead, churn, first update, worker churn, warm-up, agents behind the switch, memory value)")
    }

    /// An editor with an agent inside it, an agent started elsewhere whose `node` child folds with an unrelated `node`.
    private static func agentsLeaveOnlyWithAnAgentsScreen() throws {
        func process(_ pid: UInt32, _ name: String, parent: UInt32 = 1, cpu: Float, path: String? = nil) -> FfiProcessInfo {
            FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(pid), cpuPercent: cpu,
                           cpuMeasured: true, memoryBytes: 100, executablePath: path, refusal: nil)
        }
        let rows = [process(1, "launchd", parent: 0, cpu: 0), process(10, "Editor", cpu: 10, path: "/Applications/Editor.app/Contents/MacOS/Editor"),
                    process(20, "claude", parent: 10, cpu: 80, path: "/bin/claude"), process(21, "tool", parent: 20, cpu: 5),
                    process(50, "codex", cpu: 30, path: "/bin/codex"), process(51, "node", parent: 50, cpu: 7), process(60, "node", cpu: 2)]
        let sessions = AgentSessions.make(rows, workingDirectories: [:])
        try check(sessions.count == 2, "both agents are sessions")
        func shown(_ hasAgentsScreen: Bool) -> [AppGroup] {
            AppGroup.overviewRows(AppGroups.make(rows), sessions: sessions, hasAgentsScreen: hasAgentsScreen)
        }
        let whole = shown(false), own = shown(true)
        try check(whole.first { $0.name == "Editor" }?.members.map(\.pid) == [10, 20, 21] && whole.first { $0.name == "Editor" }?.cpuPercent == 95,
                  "with no Agents screen the editor keeps its agent, which nothing else on the Mac's window would show")
        try check(whole.contains { $0.name == "codex" } && whole.first { $0.name == "node" }?.members.map(\.pid) == [51, 60], "and every other process stays")
        try check(!whole.contains { row in sessions.contains { $0.usage.id == row.id } }, "and no session has a row")
        try check(own.first { $0.name == "Editor" }?.members.map(\.pid) == [10] && own.first { $0.name == "Editor" }?.cpuPercent == 10,
                  "behind the switch the editor is only what it uses itself")
        try check(!own.contains { $0.name == "codex" } && own.first { $0.name == "node" }?.members.map(\.pid) == [60], "a session's process leaves a folded row too")
        try check(sessions.allSatisfy { session in own.first { $0.id == session.usage.id }?.cpuPercent == session.usage.cpuPercent },
                  "and each session is one row with its tree's totals, so its CPU stays on Overview")
        try check(own.compactMap(\.cpuPercent).reduce(0, +) == whole.compactMap(\.cpuPercent).reduce(0, +), "nothing is counted twice or lost")
    }

    private static func sameNamedBackgroundFolds() throws {
        let rows = AppGroup.overviewRows(AppGroups.make([
            row(1, name: "mdworker_shared", cpu: 30), row(2, name: "mdworker_shared", cpu: 20), row(3, name: "zsh", cpu: 5),
            row(4, name: "Browser", path: "/Applications/Browser.app/Contents/MacOS/Browser"),
            row(5, name: "Browser", path: "/Users/alice/Browser.app/Contents/MacOS/Browser")]))
        let worker = rows.first { $0.name == "mdworker_shared" }
        try check(rows.count == 4, "two workers fold; same-named apps at different paths stay separate")
        try check(worker?.foldedCount == 2 && worker?.cpuPercent == 50, "a folded row sums its members")
        try check(rows.first { $0.name == "zsh" }?.foldedCount == 1, "a lone process keeps its own row")
        try check(rows.first { $0.name == "zsh" }?.id == "name:zsh", "a background row is keyed by its name")
    }

    private static func smallSwingsKeepTheOrder() throws {
        let first = OverviewRanking().updated(with: groups(["a": 21, "b": 19]), sort: .cpu)
        let next = first.updated(with: groups(["a": 18, "b": 22]), sort: .cpu)
        try check(next.order == ["a", "b"], "a swing inside the lead does not swap rows")
    }

    private static func clearLeadMovesUp() throws {
        var ranking = OverviewRanking().updated(with: groups(["a": 20, "b": 5]), sort: .cpu)
        ranking = ranking.updated(with: groups(["a": 20, "b": 200]), sort: .cpu)
        try check(ranking.order == ["b", "a"], "a jump far past the row above moves up on the next sample")
        let memory = OverviewRanking().updated(with: groups(["a": 0, "b": 0], memory: ["a": 100 << 20, "b": 90 << 20]), sort: .memory)
        try check(memory.updated(with: groups(["a": 0, "b": 0], memory: ["a": 100 << 20, "b": 110 << 20]), sort: .memory).order == ["a", "b"],
                  "memory needs the same clear lead")
    }

    private static func leavingRowsDropAndNewRowsEnter() throws {
        let first = OverviewRanking().updated(with: groups(["a": 50, "b": 40]), sort: .cpu)
        let next = first.updated(with: groups(["b": 40, "c": 90]), sort: .cpu)
        try check(next.order == ["c", "b"], "a gone row leaves; a new busy row enters at its value")
        try check(next.ordered(groups(["b": 40, "c": 90]), sort: .cpu).map(\.id) == ["c", "b"], "ordered follows the steady order")
    }

    private static func firstUpdateRanksByCurrentValue() throws {
        let listed = groups(["a": 5, "b": 50, "c": 20])
        try check(OverviewRanking().ordered(listed, sort: .cpu).map(\.id) == ["b", "c", "a"], "before any update rows rank by value")
        try check(OverviewRanking().updated(with: listed, sort: .cpu).order == ["b", "c", "a"], "the first update ranks by value")
    }

    private static func workerChurnKeepsTheRow() throws {
        let tool = row(9, name: "tool", cpu: 30)
        func sample(_ workers: Int) -> [AppGroup] {
            AppGroup.overviewRows(AppGroups.make([tool] + (0..<workers).map { row(UInt32(20 + $0), name: "worker", cpu: 16) }))
        }
        var ranking = OverviewRanking().updated(with: sample(2), sort: .cpu)
        try check(ranking.order == ["name:worker", "name:tool"], "two workers lead the tool")
        for workers in [1, 2, 1] { ranking = ranking.updated(with: sample(workers), sort: .cpu) }
        try check(ranking.order == ["name:worker", "name:tool"], "workers going 2 → 1 → 2 → 1 keep the row and its place")
    }

    private static func warmUpDoesNotFreezeTheOrder() throws {
        let warming = OverviewRanking().updated(with: groups(["a": nil, "b": nil, "c": nil]), sort: .cpu)
        let measured = warming.updated(with: groups(["a": 0, "b": 0, "c": 7]), sort: .cpu)
        try check(measured.order.first == "c", "the first measured sample after warm-up ranks by value")
    }

    private static func memoryRanksByItsByteCount() throws {
        let gibibyte: UInt64 = 1 << 30
        let listed = groups(["a": 0, "b": 0], memory: ["a": gibibyte, "b": gibibyte / 2])
        try check(listed[0].overviewValue(sort: .memory) == 1_073_741_824, "a row's memory value is its byte count, not its bits as a Double")
        try check(listed[0].overviewValue(sort: .cpu) == 0, "the CPU measure stays the CPU percent")
        var ranking = OverviewRanking().updated(with: listed, sort: .memory)
        try check(ranking.smoothed["a"] == 1_073_741_824, "the ranking smooths the byte count")
        ranking = ranking.updated(with: groups(["a": 0, "b": 0], memory: ["a": gibibyte, "b": 8 * gibibyte]), sort: .memory)
        try check(ranking.order == ["b", "a"], "a row far past the one above moves up on memory, over the 16 MB floor")
    }

    /// One single-process background group per id, so its id is the key given here.
    private static func groups(_ cpu: [String: Float?], memory: [String: UInt64] = [:]) -> [AppGroup] {
        cpu.keys.sorted().enumerated().map { index, id in
            AppGroup(id: id, name: id, bundlePath: nil,
                     members: [row(UInt32(index + 1), name: id, cpu: cpu[id] ?? nil, memory: memory[id] ?? 1024)])
        }
    }

    private static func row(_ pid: UInt32, name: String, path: String? = nil, cpu: Float? = 20, memory: UInt64 = 1024) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "alice", isCurrentUser: true, parentPid: nil, startTime: 10,
                       cpuPercent: cpu, cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: path, refusal: nil)
    }
}
