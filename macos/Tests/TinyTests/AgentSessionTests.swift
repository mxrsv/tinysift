import Foundation
import TinyEngine

@MainActor enum AgentSessionTests {
    static func run() throws {
        try sessionsFollowTheProcessTreeAndNameTheFolder()
        try browserHelpersAndDetachedProcessesAreNotSessions()
        try twoSessionsInOneFolderStayApart()
        try unreadableFolderIsSaidNotGuessed()
        try reusedPidsAndPartialTotals()
        try sessionCostSumsCumulativeCpuTime()
        try releaseNumberedInstallsAreSessions()
        try unseenClaudeWarnsOnlyOnTwoFreshReads()
        try AgentLimitTests.run()
        try AgentsPageTests.run()
        print("PASS: 8 agent session checks (tree and folder, browser helper and detached, same folder, unknown folder, PID reuse and partial totals, CPU time cost, release-numbered installs, unseen Claude Code)")
    }

    private static func row(_ pid: UInt32, _ name: String, parent: UInt32?, start: UInt64 = 100, cpu: Float? = 1,
                            memory: UInt64? = 1_000, path: String? = nil, cpuTimeNs: UInt64? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: nil, isCurrentUser: true, parentPid: parent, startTime: start,
                       cpuPercent: cpu, cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: path,
                       cpuTimeNs: cpuTimeNs, refusal: nil)
    }

    /// Claude Code's native installer runs `~/.local/share/claude/versions/2.1.337`: a session whether core named it by its launch
    /// name or could only give the file's own.
    private static func releaseNumberedInstallsAreSessions() throws {
        let native = "/Users/me/.local/share/claude/versions/2.1.337"
        let rows = [
            row(10, "zsh", parent: 1, start: 50),
            row(20, "claude", parent: 10, start: 100, path: native),
            row(30, "2.1.337", parent: 10, start: 110, path: native),
            row(40, "2.1.337", parent: 10, start: 120, path: "/opt/tools/versions/2.1.337"),
            row(50, "node", parent: 10, start: 130, path: "/Users/me/.nvm/versions/node/v22.1.0/bin/node"),
        ]
        try check(AgentSessions.roots(in: rows).map(\.row.pid) == [20, 30], "a release-numbered claude is a session; another tool's versions folder is not")
        try check(AgentSessions.roots(in: rows, tools: [.codex]).isEmpty, "a tool switched off starts no session")
    }

    private static func unseenClaudeWarnsOnlyOnTwoFreshReads() throws {
        let fm = FileManager.default
        let projects = fm.temporaryDirectory.appending(path: "unseen-claude-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: projects) }
        let project = projects.appending(path: "-Users-me-app")
        try fm.createDirectory(at: project, withIntermediateDirectories: true)
        let transcript = project.appending(path: "session.jsonl")
        try Data("{}".utf8).write(to: transcript)
        let now = Date()
        try fm.setAttributes([.modificationDate: now.addingTimeInterval(-10)], ofItemAtPath: transcript.path)
        try check(UnseenClaudeCheck.recentlyWritten(projects: projects, now: now), "a transcript written 10 s ago is a running session")
        try fm.setAttributes([.modificationDate: now.addingTimeInterval(-300)], ofItemAtPath: transcript.path)
        try check(!UnseenClaudeCheck.recentlyWritten(projects: projects, now: now), "a transcript left 5 min ago is no running session")
        try check(!UnseenClaudeCheck.recentlyWritten(projects: projects.appending(path: "missing"), now: now), "no folder is no write")

        var unseen = UnseenClaudeCheck()
        try check(unseen.due(at: now), "the first read is due at once")
        unseen.record(written: true, at: now)
        try check(!unseen.warns && !unseen.due(at: now.addingTimeInterval(30)), "one fresh read does not warn; the next waits a minute")
        unseen.record(written: true, at: now.addingTimeInterval(60))
        try check(unseen.warns, "two fresh reads a minute apart warn")
        unseen.record(written: false, at: now.addingTimeInterval(120))
        try check(!unseen.warns, "a quiet read ends the warning")
        unseen.record(written: true, at: now.addingTimeInterval(180))
        unseen.clear()
        try check(!unseen.warns && unseen.due(at: now), "a seen session clears it")
    }

    private static func sessionsFollowTheProcessTreeAndNameTheFolder() throws {
        let rows = [
            row(1, "launchd", parent: nil, start: 1), row(10, "zsh", parent: 1, start: 50),
            row(20, "claude", parent: 10, start: 100, cpu: 20, memory: 4_000),
            row(21, "node", parent: 20, start: 101, cpu: 30, memory: 2_000),
            row(22, "git", parent: 21, start: 102, cpu: 5, memory: 500),
            row(30, "codex", parent: 10, start: 110, cpu: 10, memory: 3_000),
            row(40, "Safari", parent: 1, start: 60, path: "/Applications/Safari.app/Contents/MacOS/Safari"),
        ]
        let sessions = AgentSessions.make(rows, workingDirectories: [20: "/Users/me/Projects/model-lab", 30: "/Users/me/Projects/model-lab"])
        try check(sessions.map(\.tool) == [.claudeCode, .codex], "one session per agent, busiest first")
        let claude = sessions[0]
        try check(claude.label == "model-lab" && claude.folder == "model-lab", "named by the working directory's own folder")
        try check(claude.members.map(\.pid) == [20, 21, 22], "the root and everything below it")
        try check(claude.usage.cpuPercent == 55 && claude.usage.memoryBytes == 6_500, "totals are summed over the tree")
        try check(sessions[1].members.map(\.pid) == [30], "an unrelated process is not a member")
        let ask = AgentSessions.roots(in: rows).map(\.row.pid).sorted()
        try check(ask == [20, 30], "only roots need a working directory read")
    }

    private static func browserHelpersAndDetachedProcessesAreNotSessions() throws {
        let rows = [
            row(15, "Google Chrome", parent: 1, start: 50, path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"),
            row(16, "claude", parent: 15, start: 100),
            row(20, "claude", parent: 10, start: 100), row(10, "zsh", parent: 1, start: 50),
            row(23, "vite", parent: 1, start: 105),
        ]
        let sessions = AgentSessions.make(rows, workingDirectories: [16: "/Users/me/.claude/chrome", 20: "/Users/me/app"])
        try check(sessions.map(\.root.pid) == [20], "a claude below the browser is an extension helper, not a coding session")
        try check(sessions[0].members.map(\.pid) == [20], "a server that detached to launchd left the session")

        let helper = "/Applications/Arc.app/Contents/Frameworks/Arc Framework.framework/Helpers/Arc Helper.app/Contents/MacOS/Arc Helper"
        let shells = [
            row(40, "fish", parent: 1, start: 50, path: "/Users/marcus/.local/bin/fish"), row(41, "claude", parent: 40, start: 100),
            row(42, "zsh", parent: 1, start: 50, path: "/Users/me/research/knowledge/zsh"), row(43, "codex", parent: 42, start: 100),
            row(44, "Arc Helper", parent: 1, start: 50, path: helper), row(45, "claude", parent: 44, start: 100),
        ]
        let found = AgentSessions.make(shells, workingDirectories: [41: "/Users/marcus/a", 43: "/Users/me/b", 45: "/Users/me/.claude/chrome"])
        try check(found.map(\.root.pid).sorted() == [41, 43], "a browser is named by its program, not by any part of its path")
    }

    private static func twoSessionsInOneFolderStayApart() throws {
        let rows = [row(10, "zsh", parent: nil, start: 10),
                    row(20, "claude", parent: 10, start: 100, cpu: 5), row(21, "claude", parent: 10, start: 200, cpu: 9)]
        let sessions = AgentSessions.make(rows, workingDirectories: [20: "/p/model-lab", 21: "/p/model-lab"])
        try check(Set(sessions.map(\.label)) == ["model-lab", "model-lab (2)"], "the older keeps the plain name")
        try check(sessions.first { $0.root.pid == 21 }?.label == "model-lab (2)", "the newer one is numbered")

        // Two tools share one count per folder name, so no two sessions read alike; a folder named like a numbered one steps on.
        let mixed = [row(20, "claude", parent: nil, start: 100), row(21, "claude", parent: nil, start: 200),
                     row(22, "codex", parent: nil, start: 300), row(23, "codex", parent: nil, start: 400),
                     row(24, "claude", parent: nil, start: 500)]
        let labels = AgentSessions.make(mixed, workingDirectories: [20: "/p/.claude", 21: "/p/.claude", 22: "/q/.claude",
                                                                    23: "/p/.claude", 24: "/p/.claude (2)"])
            .sorted { $0.root.pid < $1.root.pid }.map(\.label)
        try check(labels == [".claude", ".claude (2)", ".claude (3)", ".claude (4)", ".claude (2) (2)"],
                  "every label is unique, the older session keeps the plain name: \(labels)")
    }

    private static func unreadableFolderIsSaidNotGuessed() throws {
        let rows = [row(20, "claude", parent: nil)]
        let sessions = AgentSessions.make(rows, workingDirectories: [:])
        try check(sessions.first?.folder == nil && sessions.first?.label == AgentSessions.unknownFolder, "no directory: Unknown folder")
        let root = AgentSessions.make(rows, workingDirectories: [20: "/"])
        try check(root.first?.folder == nil, "the filesystem root names nothing")
    }

    private static func reusedPidsAndPartialTotals() throws {
        let rows = [
            row(20, "claude", parent: nil, start: 100, cpu: 10),
            row(21, "node", parent: 20, start: 50, cpu: 99),
            row(22, "rg", parent: 20, start: 120, cpu: nil, memory: nil),
        ]
        let session = AgentSessions.make(rows, workingDirectories: [20: "/p/a"])[0]
        try check(session.members.map(\.pid) == [20, 22], "a child older than its parent is a reused PID")
        try check(session.usage.cpuPercent == 10 && session.usage.cpuIsPartial, "an unmeasured member makes the total a floor")
    }

    /// C2: a session's cost is its members' cumulative CPU time, partial when a member could not be read, `nil` when none could.
    private static func sessionCostSumsCumulativeCpuTime() throws {
        let second: UInt64 = 1_000_000_000
        let rows = [
            row(20, "claude", parent: nil, start: 100, cpuTimeNs: 90 * second),
            row(21, "node", parent: 20, start: 120, cpuTimeNs: 30 * second),
        ]
        let whole = AgentSessions.make(rows, workingDirectories: [20: "/p/a"])[0]
        try check(whole.cpuTimeNs == 120 * second && whole.cpuSeconds == 120 && !whole.cpuTimeIsPartial, "the root and its children add up")
        let refused = AgentSessions.make(rows + [row(22, "rg", parent: 20, start: 130)], workingDirectories: [20: "/p/a"])[0]
        try check(refused.cpuTimeNs == 120 * second && refused.cpuTimeIsPartial, "an unreadable member makes the cost a floor")
        let none = AgentSessions.make([row(20, "claude", parent: nil, start: 100)], workingDirectories: [20: "/p/a"])[0]
        try check(none.cpuTimeNs == nil && none.cpuSeconds == nil && !none.cpuTimeIsPartial, "nothing read is unavailable, not zero")
        let huge = AgentSessions.make([row(20, "claude", parent: nil, start: 100, cpuTimeNs: .max),
                                       row(21, "node", parent: 20, start: 120, cpuTimeNs: 1)], workingDirectories: [:])[0]
        try check(huge.cpuTimeNs == nil, "an overflowing sum is unavailable")
        var ended = EndedSessions()
        ended.observe([whole], at: Date(timeIntervalSince1970: 1_000), cost: \.cpuSeconds)
        ended.observe([], at: Date(timeIntervalSince1970: 1_002), cost: \.cpuSeconds)
        try check(ended.entries.first?.lastCostSeconds == 120, "an ended session keeps the cost of its last sample")
    }
}
