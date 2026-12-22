import Foundation
import TinyEngine

/// The coding agents TinySift knows by their process. Detection uses only local process information (R6). An agent is an ordinary
/// process with a name (DS77): a tool is one line of `names`.
enum AgentTool: String, CaseIterable, Sendable {
    case claudeCode, codex, antigravity, openCode

    /// The table of names: each tool's display name and the command it runs as (the process name, or the file the process was started
    /// from). A new tool is a new line here. Antigravity is Google's Antigravity CLI, a native binary named `agy` (spec
    /// 2026-11-29-gemini-cli-agent, AG-D1); Gemini CLI runs as `node` and is not recognised.
    static let names: [(tool: AgentTool, name: String, command: String)] = [
        (.claudeCode, "Claude Code", "claude"),
        (.codex, "Codex", "codex"),
        (.antigravity, "Antigravity", "agy"),
        (.openCode, "OpenCode", "opencode"),
    ]

    /// The tools this build recognises; OpenCode joined with the new look, Antigravity on 2026-11-29.
    static var allCases: [AgentTool] { names.map(\.tool) }

    /// Every tool: what the sessions and limit reads cover until the user switches one off.
    static let all = Set(allCases)

    var displayName: String { Self.names.first { $0.tool == self }?.name ?? rawValue }

    /// The command the tool runs as: its process name.
    var command: String { Self.names.first { $0.tool == self }?.command ?? rawValue }

    /// The tool a process is, by the table of names; `among` limits it to the tools this build recognises. Three ways, the commonest
    /// first: the process name (core names a release-numbered file by the command it was launched as, so `claude` from the native
    /// installer's `2.1.337` too); the executable's file name; and the folder an installer that keeps each release side by side puts it
    /// in, `<command>/versions/<release>` (`~/.local/share/claude/versions/2.1.337`), for when core could not read how it was launched.
    static func detect(_ row: FfiProcessInfo, among tools: [AgentTool] = allCases) -> AgentTool? {
        let path = row.executablePath.map { ($0 as NSString).pathComponents } ?? []
        let file = path.last
        let installed = path.count >= 3 && path[path.count - 2] == "versions" ? path[path.count - 3] : nil
        return tools.first { row.name == $0.command || file == $0.command || installed == $0.command }
    }
}

/// One running agent: its process, the processes below it, and the folder it works in.
struct AgentSession: Identifiable {
    let id: String
    let tool: AgentTool
    let root: ProcessIdentity
    /// The working directory's own folder name. `nil` when it could not be read, which is shown as such and never guessed.
    let folder: String?
    /// The whole working directory the folder name came from; `nil` with it.
    let directory: String?
    /// The folder, told apart from another session in the same one by a number; or `Unknown folder`.
    let label: String
    /// Summed once, with the same partial-total rules as an app: the root and everything it started.
    let usage: AppGroup

    var members: [FfiProcessInfo] { usage.members }
    /// The session's own process in this sample: `Quit` on a session acts on it alone, by PID and start time.
    var rootProcess: FfiProcessInfo? { members.first { $0.identity == root } }
}

enum AgentSessions {
    static let unknownFolder = "Unknown folder"
    /// A `claude` below one of these is a browser extension's helper, not a coding session.
    private static let browsers = ["chrome", "chromium", "brave", "arc", "edge", "firefox", "safari", "vivaldi", "opera"]
    private static let maximumDepth = 64

    /// Agent processes that start a session: no agent above them, and not a browser's helper. These are the only
    /// processes whose working directory is read. `tools` is the one filter for a tool that is switched off (AT1): its processes
    /// start no session, are not looked at beyond their name, and stay ordinary processes in every list.
    static func roots(in rows: [FfiProcessInfo], tools: Set<AgentTool> = AgentTool.all) -> [(row: FfiProcessInfo, tool: AgentTool)] {
        let byPID = Dictionary(rows.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        return rows.compactMap { row in
            guard let tool = AgentTool.detect(row, among: AgentTool.names.map(\.tool)), tools.contains(tool), !startsFromBrowser(row, byPID),
                  !hasAgentAbove(row, byPID, tools: tools) else { return nil }
            return (row, tool)
        }
    }

    /// `workingDirectories` is keyed by PID, for the roots only; a missing key is an unreadable directory.
    static func make(_ rows: [FfiProcessInfo], workingDirectories: [UInt32: String], tools: Set<AgentTool> = AgentTool.all) -> [AgentSession] {
        var children: [UInt32: [FfiProcessInfo]] = [:]
        for row in rows { if let parent = row.parentPid { children[parent, default: []].append(row) } }
        let found = roots(in: rows, tools: tools).map { root -> (row: FfiProcessInfo, tool: AgentTool, folder: String?, directory: String?) in
            let directory = workingDirectories[root.row.pid]
            let folder = directory.flatMap { path -> String? in
                let name = (path as NSString).lastPathComponent
                return name.isEmpty || name == "/" ? nil : name
            }
            return (root.row, root.tool, folder, folder == nil ? nil : directory)
        }
        // Two sessions in one folder name are separate sessions, whatever their tools: the older keeps the plain name, the next are
        // numbered, so no two labels in the list read alike.
        let ordered = found.sorted { ($0.row.startTime, $0.row.pid) < ($1.row.startTime, $1.row.pid) }
        var seen: [String: Int] = [:]
        var taken: Set<String> = []
        let sessions = ordered.map { root -> AgentSession in
            let name = root.folder ?? unknownFolder
            var number = seen[name, default: 0] + 1
            var label = number == 1 ? name : "\(name) (\(number))"
            // A folder may itself be named like a numbered one (`app (2)`).
            while !taken.insert(label).inserted {
                number += 1
                label = "\(name) (\(number))"
            }
            seen[name] = number
            let members = [root.row] + descendants(of: root.row, children: children)
            let identity = root.row.identity
            return AgentSession(
                id: "\(root.tool.rawValue):\(identity.pid):\(identity.startTime)", tool: root.tool, root: identity,
                folder: root.folder, directory: root.directory, label: label,
                usage: AppGroup(id: "agent:\(identity.pid):\(identity.startTime)", name: label, bundlePath: nil, members: members))
        }
        return sessions.sorted { a, b in
            if a.usage.cpuPercent != b.usage.cpuPercent { return (a.usage.cpuPercent ?? -1) > (b.usage.cpuPercent ?? -1) }
            return a.id < b.id
        }
    }

    /// The session tiles' order, on the board and in the menu bar popover: the busiest first by the figure a tile shows (cores to one
    /// decimal), equal figures by id, so sessions that read the same never swap. An unmeasured session goes last.
    static func tileOrder<Session>(_ sessions: [Session], cpu: (Session) -> Double?, id: (Session) -> String) -> [Session] {
        let posix = Locale(identifier: "en_US_POSIX")
        let ranked = sessions.map { session -> (session: Session, shown: Double, id: String) in
            var shown = -1.0
            if let percent = cpu(session) { shown = Double(ResourceFormat.decimal(percent / 100, digits: 1, locale: posix)) ?? -1 }
            return (session, shown, id(session))
        }
        let ordered = ranked.sorted { a, b in
            if a.shown != b.shown { return a.shown > b.shown }
            return a.id < b.id
        }
        return ordered.map { $0.session }
    }

    /// Everything started below `root` that is still attached to it: a process whose parent exited moved to launchd and left
    /// the session on purpose, like a dev server that detaches. A child that started before its parent is a reused PID.
    private static func descendants(of root: FfiProcessInfo, children: [UInt32: [FfiProcessInfo]]) -> [FfiProcessInfo] {
        var result: [FfiProcessInfo] = []
        var frontier = [root]
        var visited: Set<UInt32> = [root.pid]
        for _ in 0..<maximumDepth where !frontier.isEmpty {
            var next: [FfiProcessInfo] = []
            for parent in frontier {
                for child in children[parent.pid] ?? [] where child.startTime >= parent.startTime && visited.insert(child.pid).inserted {
                    result.append(child)
                    next.append(child)
                }
            }
            frontier = next
        }
        return result
    }

    private static func startsFromBrowser(_ row: FfiProcessInfo, _ byPID: [UInt32: FfiProcessInfo]) -> Bool {
        guard let parent = row.parentPid.flatMap({ byPID[$0] }) else { return false }
        // The program's own name, word by word: a whole path would match `arc` in `/Users/marcus` and `edge` in `knowledge`.
        let program = ((parent.executablePath ?? parent.name) as NSString).lastPathComponent.lowercased()
        return program.split { !$0.isLetter }.contains { browsers.contains(String($0)) }
    }

    private static func hasAgentAbove(_ row: FfiProcessInfo, _ byPID: [UInt32: FfiProcessInfo], tools: Set<AgentTool>) -> Bool {
        var current = row
        for _ in 0..<maximumDepth {
            guard let parent = current.parentPid.flatMap({ byPID[$0] }), parent.pid != current.pid,
                  parent.startTime <= current.startTime else { return false }
            if let tool = AgentTool.detect(parent, among: AgentTool.names.map(\.tool)), tools.contains(tool) { return true }
            current = parent
        }
        return false
    }
}
