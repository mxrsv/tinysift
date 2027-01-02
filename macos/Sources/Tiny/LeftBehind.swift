import Foundation
import TinyEngine

// What agent sessions left running after they ended: dev servers, test browsers, anything TinySift saw run inside a session (spec
// 2027-01-02-left-behind-processes). Logic only; `LeftBehindView` draws it and `AppStateLeftBehind` feeds it.
//
// Public API
//   LeftBehindSwitch.isOn        on in development and canary builds only, until the maintainer turns it on for release
//   LeftBehindTracker            which process was seen in which session, and when that session ended
//   LeftBehindFinder             the tracker against the newest list: one row per process tree that may be quit
//   LeftBehindModel              the Agents sheet's group: its rows, total and words
//   LeftBehindQuit               the question before a Quit, and the notice after it

/// Off for release until the maintainer says so; the Develop menu turns it off and on.
enum LeftBehindSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.leftBehind) }
}

/// Every process seen inside a live session, by PID plus start time, kept while it lives. Nothing is guessed from a parent that is gone: a
/// process never seen in a session is never listed. In memory only, so sessions that ended before TinySift started are unknown.
struct LeftBehindTracker: Equatable, Sendable {
    struct Session: Equatable, Sendable {
        let id: String
        let tool: AgentTool
        /// The folder's own name; nil when it could not be read.
        let folder: String?
    }

    struct Seen: Equatable, Sendable {
        let session: Session
        /// The last sample that held the session; nil while it runs.
        var endedAt: Date?
        /// The first sample without it. A session's own processes take a moment to close after it.
        var missedAt: Date?
    }

    /// How long a process must outlive its session before it counts as left behind.
    static let settle: TimeInterval = 20

    private(set) var seen: [ProcessIdentity: Seen] = [:]
    private(set) var newest: Date?

    /// `sessions` and `rows` are of one sample taken at `date`; one at or before the newest is ignored. A tool switched off is forgotten.
    mutating func observe(_ sessions: [AgentSession], rows: [FfiProcessInfo], at date: Date, tools: Set<AgentTool> = AgentTool.all) {
        if let newest, date <= newest { return }
        let before = newest
        newest = date
        let byIdentity = Dictionary(rows.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        var next = seen.filter { identity, entry in
            tools.contains(entry.session.tool) && byIdentity[identity].map { !LeftBehindFinder.isShared($0) } ?? false
        }
        var inside = Set<ProcessIdentity>()
        for session in sessions where tools.contains(session.tool) {
            inside.formUnion(session.members.map(\.identity))
            // `members` lists a parent before its children, so a shared service takes everything below it out. What runs in an installed app is
            // that app's, whoever opened it.
            var apart = Set<UInt32>()
            for member in session.members where member.identity != session.root {
                if LeftBehindFinder.isShared(member) || member.parentPid.map(apart.contains) ?? false {
                    apart.insert(member.pid)
                    next[member.identity] = nil
                    continue
                }
                if LeftBehindFinder.isInstalledApp(member) { apart.insert(member.pid) }
                let folder = session.folder ?? next[member.identity].flatMap { $0.session.id == session.id ? $0.session.folder : nil }
                next[member.identity] = Seen(session: Session(id: session.id, tool: session.tool, folder: folder))
            }
            next[session.root] = nil
        }
        let live = Set(sessions.map(\.id))
        for (identity, entry) in next where entry.missedAt == nil && !live.contains(entry.session.id) {
            next[identity]?.endedAt = before ?? date
            next[identity]?.missedAt = date
        }
        // What a seen process starts later is the session's too, and stays so when that process exits first.
        let children = LeftBehindFinder.children(rows)
        var frontier = next.keys.compactMap { byIdentity[$0] }
        while let parent = frontier.popLast() {
            guard let entry = next[parent.identity], !LeftBehindFinder.isInstalledApp(parent) else { continue }
            for child in children[parent.pid] ?? [] where child.startTime >= parent.startTime && next[child.identity] == nil
                && !inside.contains(child.identity) && !LeftBehindFinder.isShared(child) {
                next[child.identity] = entry
                frontier.append(child)
            }
        }
        seen = next
    }

    /// The processes whose session ended long enough ago.
    var left: [ProcessIdentity: Seen] {
        guard let newest else { return [:] }
        return seen.filter { $0.value.missedAt.map { newest.timeIntervalSince($0) >= Self.settle } ?? false }
    }
}

/// A process and everything below it, left by one session.
struct LeftBehindTree: Equatable, Identifiable {
    let session: LeftBehindTracker.Session
    let endedAt: Date
    /// The top process first, then each parent before its children.
    let members: [FfiProcessInfo]

    var top: FfiProcessInfo { members[0] }
    var id: ProcessIdentity { top.identity }
}

enum LeftBehindFinder {
    /// Services one person's whole login shares, whoever started them first: a terminal multiplexer holds other work, the agents hold keys,
    /// and the build caches serve every project. Git that outlives a session is its file monitor, or is writing to a repository.
    private static let shared: Set<String> = ["tmux", "screen", "zellij", "ssh-agent", "gpg-agent", "keyboxd", "scdaemon", "dirmngr", "sccache", "watchman",
                                              "watchmand", "git"]

    static func isShared(_ row: FfiProcessInfo) -> Bool {
        shared.contains(row.name) || shared.contains(row.executablePath.map { ($0 as NSString).lastPathComponent } ?? "")
    }

    /// The process runs from an app the person installed, which they open and quit as an app, whoever started it. Test browsers live elsewhere.
    static func isInstalledApp(_ row: FfiProcessInfo, home: String = NSHomeDirectory()) -> Bool {
        guard let path = row.executablePath, path.contains(".app/") else { return false }
        // `make` and `python3` run from inside Xcode when it is installed: tools an agent ran, not the app.
        if ["usr/", "Library/Frameworks/", "Toolchains/"].contains(where: { path.contains(".app/Contents/Developer/" + $0) }) { return false }
        return ["/Applications/", "/System/", home + "/Applications/"].contains { path.hasPrefix($0) }
    }

    /// The outermost app a process runs from: `/Applications/Google Chrome.app`.
    private static func bundle(_ row: FfiProcessInfo) -> String? {
        row.executablePath.flatMap { path in path.range(of: ".app/").map { String(path[..<$0.lowerBound]) } }
    }

    static func children(_ rows: [FfiProcessInfo]) -> [UInt32: [FfiProcessInfo]] {
        var children: [UInt32: [FfiProcessInfo]] = [:]
        for row in rows { if let parent = row.parentPid, parent != row.pid { children[parent, default: []].append(row) } }
        return children
    }

    /// The trees that may be quit, the session that ended last first. Left out, with what runs below them: a process core refuses, one of a
    /// session that runs now (of any tool, watched or not) or above such a session, a shared service, and an installed app unless a program drives it (a browser
    /// started headless); until `tasks` has read it, an installed app stays out.
    static func trees(_ left: [ProcessIdentity: LeftBehindTracker.Seen], rows: [FfiProcessInfo], sessions: [AgentSession],
                      tasks: [ProcessIdentity: FfiProcessTask]) -> [LeftBehindTree] {
        guard !left.isEmpty else { return [] }
        let byPID = Dictionary(rows.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        func parent(_ row: FfiProcessInfo) -> FfiProcessInfo? {
            row.parentPid.flatMap { $0 == row.pid ? nil : byPID[$0] }.flatMap { $0.startTime <= row.startTime ? $0 : nil }
        }
        var held = Set(sessions.flatMap(\.members).map(\.identity))
        for session in sessions {
            var above = session.rootProcess.flatMap(parent)
            while let row = above, held.insert(row.identity).inserted { above = parent(row) }
        }
        // A driven browser's helpers are in its own bundle and do not all carry the flag.
        func allowed(_ row: FfiProcessInfo, under above: FfiProcessInfo? = nil) -> Bool {
            row.refusal == nil && !held.contains(row.identity) && !isShared(row)
                && (!isInstalledApp(row) || tasks[row.identity]?.isAutomatedBrowser == true || above.map { bundle($0) == bundle(row) } ?? false)
        }
        // Everything up to launchd may be quit too, or what stands between belongs to something that stays.
        func free(_ row: FfiProcessInfo) -> Bool {
            var line = [row]
            while let above = parent(line[line.count - 1]), above.pid > 1 { line.append(above) }
            var above: FfiProcessInfo?
            for row in line.reversed() {
                guard allowed(row, under: above) else { return false }
                above = row
            }
            return true
        }
        let children = children(rows)
        var found: [LeftBehindTree] = []
        for row in rows {
            guard let entry = left[row.identity], let endedAt = entry.endedAt, free(row) else { continue }
            // One tree, one row: a process under another that is listed is part of that one.
            if let above = parent(row), left[above.identity] != nil { continue }
            var members = [row], at = 0, taken: Set<UInt32> = [row.pid]
            while at < members.count {
                let parent = members[at]
                members += (children[parent.pid] ?? []).filter { $0.startTime >= parent.startTime && allowed($0, under: parent) && taken.insert($0.pid).inserted }
                at += 1
            }
            found.append(LeftBehindTree(session: entry.session, endedAt: endedAt, members: members))
        }
        return found.sorted { a, b in
            if a.endedAt != b.endedAt { return a.endedAt > b.endedAt }
            return (a.top.startTime, a.top.pid) < (b.top.startTime, b.top.pid)
        }
    }

    private static let shells: Set<String> = ["sh", "bash", "zsh", "fish", "dash", "env", "login", "node", "Python", "python", "python3", "ruby", "bun", "deno",
                                              "npm", "npx", "pnpm", "yarn"]
    private static let browsers = ["Google Chrome for Testing": "Chrome for Testing", "chrome-headless-shell": "Headless Chrome",
                                   "headless_shell": "Headless Chrome"]

    /// What the tree is, in the words a person knows: the first process that says more than `node` or `zsh`, else the command that started it
    /// (`npm run dev`), else the top process's own name.
    static func name(_ tree: LeftBehindTree, tasks: [ProcessIdentity: FfiProcessTask]) -> String {
        for member in tree.members {
            let task = tasks[member.identity]
            if let name = task?.name, task?.isRunner != true { return name }
            if task?.isRunner != true, !shells.contains(member.name), !member.name.lowercased().hasPrefix("python") {
                return browsers[member.name] ?? member.name
            }
        }
        return tree.members.lazy.compactMap { tasks[$0.identity]?.name }.first ?? tree.top.name
    }
}

/// One line of the group: `next dev`, `landing · port 3000 · ended 2 h ago`, `812 MB`.
struct LeftBehindRow: Equatable, Identifiable {
    let id: ProcessIdentity
    let tool: AgentTool
    let name: String
    /// `landing`; nil when the session's folder could not be read.
    let folder: String?
    let ports: [UInt16]
    let ended: String
    let memory: String
    let tree: LeftBehindTree

    var caption: String { [folder, portWords, ended].compactMap { $0 }.joined(separator: " · ") }

    /// `port 3000`, `ports 3000, 24678`, `ports 3000, 24678 +2`.
    private var portWords: String? { portList.map { (ports.count == 1 ? "port " : "ports ") + $0 } }

    private var portList: String? {
        guard !ports.isEmpty else { return nil }
        return ports.prefix(2).map(String.init).joined(separator: ", ") + (ports.count > 2 ? " +\(ports.count - 2)" : "")
    }

    /// The question's line: `landing · 3000`.
    var place: String? {
        let words = [folder, portList].compactMap { $0 }
        return words.isEmpty ? nil : words.joined(separator: " · ")
    }

    var spoken: String { "\(name), left by \(tool.displayName), \(caption.replacingOccurrences(of: " · ", with: ", ")), \(memory)" }

    static func ended(_ date: Date, now: Date) -> String {
        let minutes = Int(max(now.timeIntervalSince(date), 0) / 60)
        if minutes < 1 { return "ended just now" }
        if minutes < 60 { return "ended \(minutes) min ago" }
        let hours = minutes / 60
        if hours < 24 { return "ended \(hours) h ago" }
        return hours < 48 ? "ended yesterday" : "ended \(hours / 24) days ago"
    }
}

struct LeftBehindModel: Equatable {
    let rows: [LeftBehindRow]
    /// `1.5 GB`, `1.5 GB+` when a process could not be read.
    let total: String

    init(_ trees: [LeftBehindTree] = [], tasks: [ProcessIdentity: FfiProcessTask] = [:], ports: [ProcessIdentity: [UInt16]] = [:], now: Date = Date()) {
        rows = trees.map { tree in
            LeftBehindRow(id: tree.id, tool: tree.session.tool, name: LeftBehindFinder.name(tree, tasks: tasks), folder: tree.session.folder,
                          ports: Set(tree.members.flatMap { ports[$0.identity] ?? [] }).sorted(), ended: LeftBehindRow.ended(tree.endedAt, now: now),
                          memory: Self.memory(tree.members), tree: tree)
        }
        total = Self.memory(trees.flatMap(\.members))
    }

    private static func memory(_ members: [FfiProcessInfo]) -> String {
        let group = AppGroup(id: "left-behind", name: "", bundlePath: nil, members: members)
        guard let bytes = group.memoryBytes else { return PopoverReadings.unavailable }
        return CleanSizeMark.floor(group.memoryIsPartial).write(AgentsMemory.sheetSize(bytes))
    }

    static let title = "Left running after their session ended"
    static let evidence = "TinySift saw each one run in its session."

    /// The sheet header's share: `3 processes left behind`.
    var caption: String? { rows.isEmpty ? nil : "\(ResourceFormat.processes(rows.count)) left behind" }
    /// Nil for one line, whose own Quit… says it.
    var quitAll: String? { rows.count > 1 ? "Quit All \(rows.count)…" : nil }
}

/// One tree as the question copied it: what the notice calls it, and its processes, the top one first.
struct LeftBehindTarget: Equatable {
    let name: String
    let processes: [FfiProcessInfo]
}

enum LeftBehindQuit {
    static let changed = ActionNotice(tone: .info, text: "What is left running changed. Nothing was quit. Check the list and try again.")
    static let gone = ActionNotice(tone: .info, text: "It is no longer left running. Nothing was quit.")

    static func request(_ rows: [LeftBehindRow]) -> ActionRequest? {
        guard let first = rows.first else { return nil }
        let count = rows.count
        let targets = rows.map { LeftBehindTarget(name: $0.name, processes: $0.tree.members) }
        let pids = rows.map { String($0.id.pid) }.joined(separator: ", ")
        var request = count == 1
            ? ActionRequest(target: .leftBehind(targets), title: "Quit “\(first.name)”?", message: "Its session has ended. Anything unsaved in it may be lost.",
                            confirmLabel: "Quit", isDestructive: false, summary: "Quit “\(first.name)” (PID \(pids))")
            : ActionRequest(target: .leftBehind(targets), title: "Quit \(count) processes?",
                            message: "Their sessions have ended. Anything unsaved in them may be lost.",
                            confirmLabel: "Quit \(count)", isDestructive: false, summary: "Quit \(count) processes (PIDs \(pids))")
        request.rows = rows.map { row in
            ConfirmationCopy.Row(id: "\(row.id.pid)-\(row.id.startTime)", title: row.name, caption: row.place, trailing: row.memory, symbol: "terminal")
        }
        return request
    }

    /// The copied processes still stand as they were asked about: each has exited, or is still in a tree that may be quit.
    static func stands(_ targets: [LeftBehindTarget], trees: [LeftBehindTree], rows: [FfiProcessInfo]) -> Bool {
        let alive = Set(rows.map(\.identity)), allowed = Set(trees.flatMap(\.members).map(\.identity))
        return targets.flatMap(\.processes).allSatisfy { !alive.contains($0.identity) || allowed.contains($0.identity) }
    }

    /// What one tree came to, from its processes' own outcomes.
    enum Outcome: CaseIterable { case quit, gone, running, failed, unknown }

    static func outcome(_ results: [EndOutcome]) -> Outcome {
        var quit = false, running = false, failed = false
        for result in results {
            switch result {
            case .unknown: return .unknown
            case .outcome(.exited): quit = true
            case .outcome(.alreadyExited): break
            case .outcome(.stillRunning): running = true
            case .outcome, .failed: failed = true
            }
        }
        return failed ? .failed : running ? .running : quit ? .quit : .gone
    }

    static func notice(_ results: [(name: String, outcome: Outcome)]) -> ActionNotice {
        func count(_ outcome: Outcome) -> Int { results.filter { $0.outcome == outcome }.count }
        let tone: ActionNotice.Tone = count(.unknown) > 0 ? .unknown : count(.failed) > 0 ? .failure : count(.running) > 0 ? .warning
            : count(.quit) > 0 ? .success : .info
        if results.count == 1, let only = results.first {
            let name = "“\(only.name)”"
            let text = switch only.outcome {
            case .quit: "\(name) quit."
            case .gone: "\(name) had already exited. Nothing was quit."
            case .running: "\(name) or a process it started is still running 2 seconds after Quit. It may be saving or ignoring the request."
            case .failed: "\(name) or a process it started could not be quit."
            case .unknown: "TinySift could not confirm that \(name) quit. Check the list before trying again."
            }
            return ActionNotice(tone: tone, text: text)
        }
        var parts = ["Quit \(count(.quit)) of \(results.count) processes."]
        if count(.gone) > 0 { parts.append("\(count(.gone)) had already exited.") }
        if count(.running) > 0 { parts.append("\(count(.running)) still running.") }
        if count(.failed) > 0 { parts.append("\(count(.failed)) could not be quit.") }
        if count(.unknown) > 0 { parts.append("TinySift could not confirm some results; check before trying again.") }
        return ActionNotice(tone: tone, text: parts.joined(separator: " "))
    }
}
