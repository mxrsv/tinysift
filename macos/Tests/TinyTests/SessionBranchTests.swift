import Foundation
import TinyEngine

/// The branch or worktree name of a session's folder (DA7): read from `.git/HEAD` or a
/// worktree's `gitdir` file, with no `git` process; unknown when unreadable.
@MainActor enum SessionBranchTests {
    static func run() throws {
        try aRepositoryNamesItsBranch()
        try aSubfolderFindsTheRepositoryAbove()
        try aLinkedWorktreeReadsItsOwnHead()
        try unknownStaysUnknown()
        try aSessionKnowsItsBranch()
        print("PASS: 5 session branch checks (branch from HEAD, subfolder, linked worktree absolute and relative, detached, unreadable, session)")
    }

    private static func scratch() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-branch-\(UUID().uuidString)", isDirectory: true)
    }

    private static func write(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private static func aRepositoryNamesItsBranch() throws {
        let root = scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        try write("ref: refs/heads/feature/stats-pages\n", to: root.appendingPathComponent("repo/.git/HEAD"))
        try check(SessionBranch.name(inDirectory: root.appendingPathComponent("repo").path) == "feature/stats-pages", "the branch keeps its slashes")
        try write("ref: refs/heads/main\n", to: root.appendingPathComponent("plain/.git/HEAD"))
        try check(SessionBranch.name(inDirectory: root.appendingPathComponent("plain").path) == "main", "main is a name too; the page decides to hide it")
        try write("3f4c9e0a1b2c3d4e5f60718293a4b5c6d7e8f901\n", to: root.appendingPathComponent("detached/.git/HEAD"))
        try check(SessionBranch.name(inDirectory: root.appendingPathComponent("detached").path) == nil, "a detached HEAD has no branch name")
    }

    private static func aSubfolderFindsTheRepositoryAbove() throws {
        let root = scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        try write("ref: refs/heads/dev\n", to: root.appendingPathComponent("repo/.git/HEAD"))
        let deep = root.appendingPathComponent("repo/packages/app/src", isDirectory: true)
        try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
        try check(SessionBranch.name(inDirectory: deep.path) == "dev", "an agent started in a package reads the repository's branch")
    }

    private static func aLinkedWorktreeReadsItsOwnHead() throws {
        let root = scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let admin = root.appendingPathComponent("main/.git/worktrees/stats-pages", isDirectory: true)
        try write("ref: refs/heads/stats-pages-roles\n", to: admin.appendingPathComponent("HEAD"))
        try write("gitdir: \(admin.path)\n", to: root.appendingPathComponent("wt-absolute/.git"))
        try check(SessionBranch.name(inDirectory: root.appendingPathComponent("wt-absolute").path) == "stats-pages-roles", "an absolute gitdir pointer")
        try write("gitdir: ../main/.git/worktrees/stats-pages\n", to: root.appendingPathComponent("wt-relative/.git"))
        try check(SessionBranch.name(inDirectory: root.appendingPathComponent("wt-relative").path) == "stats-pages-roles", "a relative gitdir pointer")
        try write("9f8e7d6c5b4a39281706f5e4d3c2b1a098765432\n", to: admin.appendingPathComponent("HEAD"))
        try check(SessionBranch.name(inDirectory: root.appendingPathComponent("wt-absolute").path) == "stats-pages", "a detached worktree is known by its folder name")
    }

    private static func unknownStaysUnknown() throws {
        let root = scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("empty"), withIntermediateDirectories: true)
        try check(SessionBranch.name(inDirectory: root.appendingPathComponent("empty").path) == nil, "a folder in no repository has no branch")
        try check(SessionBranch.name(inDirectory: root.appendingPathComponent("missing/nowhere").path) == nil, "a folder that is gone has none")
        try write("not a pointer\n", to: root.appendingPathComponent("garbage/.git"))
        try check(SessionBranch.name(inDirectory: root.appendingPathComponent("garbage").path) == nil, "a .git file that is no pointer reads nothing")
        try write("gitdir: /nowhere/at/all\n", to: root.appendingPathComponent("dangling/.git"))
        try check(SessionBranch.name(inDirectory: root.appendingPathComponent("dangling").path) == nil, "a pointer to a folder that is gone (a pruned worktree) is unknown")
        try write("", to: root.appendingPathComponent("blank/.git/HEAD"))
        try check(SessionBranch.name(inDirectory: root.appendingPathComponent("blank").path) == nil, "an empty HEAD reads nothing")
    }

    private static func aSessionKnowsItsBranch() throws {
        let root = scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        try write("ref: refs/heads/fix/cpu\n", to: root.appendingPathComponent("tiny/.git/HEAD"))
        let claude = FfiProcessInfo(pid: 20, name: "claude", user: nil, isCurrentUser: true, parentPid: 1, startTime: 10, cpuPercent: 5,
                                    cpuMeasured: true, memoryBytes: 1, executablePath: "/bin/claude", refusal: nil)
        let sessions = AgentSessions.make([claude], workingDirectories: [20: root.appendingPathComponent("tiny").path])
        try check(sessions.first?.branch == "fix/cpu", "AgentSession.branch reads its directory")
        try check(AgentSessions.make([claude], workingDirectories: [:]).first?.branch == nil, "an unknown directory has no branch")
    }
}
