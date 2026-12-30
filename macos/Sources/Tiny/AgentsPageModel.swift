
import Foundation
import TinyEngine

/// What stays of the chosen session once it exits: enough to say so, and nothing to act on.
struct EndedAgentSession: Equatable {
    let id: String
    let label: String
    let tool: AgentTool
    let root: ProcessIdentity
    let lastSeen: Date

    /// "Ended 3 min ago · ran 42 min". The time is the last sample that held it, so an exit behind a hidden window looks older.
    func line(at now: Date) -> String {
        let since = now.timeIntervalSince(lastSeen)
        let ended = since < 60 ? "Ended just now" : "Ended \(AgentsFormat.span(since)) ago"
        return "\(ended) · ran \(AgentsFormat.ran(root, at: lastSeen))"
    }
}

/// A row of the session lists: a running session, or the chosen one after it ended.
enum AgentsPageEntry: Identifiable {
    case live(AgentSession)
    case ended(EndedAgentSession)

    var id: String {
        switch self {
        case .live(let session): session.id
        case .ended(let session): session.id
        }
    }

    var root: ProcessIdentity {
        switch self {
        case .live(let session): session.root
        case .ended(let session): session.root
        }
    }
}

enum AgentsFormat {
    /// "42 min", "2h 14m", "5d 3h".
    static func span(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(seconds, 0) / 60)
        if minutes < 1 { return "<1 min" }
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        if hours < 24 { return String(format: "%dh %02dm", hours, minutes % 60) }
        return "\(hours / 24)d \(hours % 24)h"
    }

    static func ran(_ root: ProcessIdentity, at now: Date) -> String {
        span(now.timeIntervalSince1970 - TimeInterval(root.startTime))
    }

    /// A process's CPU only when it was truly measured: `nil` shows as unavailable, never as zero.
    static func cpu(_ process: FfiProcessInfo) -> Double? {
        guard process.cpuMeasured, let value = process.cpuPercent, value.isFinite, value >= 0 else { return nil }
        return Double(value)
    }

    /// The CPU total and its mark: a floor when some of the session's processes could not be added to.
    static func cpuReading(_ session: AppGroup) -> (figure: String, mark: CleanSizeMark)? {
        session.cpuPercent.map { (ResourceFormat.percent($0), .floor(session.cpuIsPartial)) }
    }

    static func memoryReading(_ session: AppGroup) -> (figure: String, mark: CleanSizeMark)? {
        session.memoryBytes.map { (memory($0), .floor(session.memoryIsPartial)) }
    }

    /// `cpuReading` written as one string: `34%+` for a floor.
    static func cpuText(_ session: AppGroup) -> String? { cpuReading(session).map { $0.mark.write($0.figure) } }

    static func memoryText(_ session: AppGroup) -> String? { memoryReading(session).map { $0.mark.write($0.figure) } }

    /// Short enough for Table B's column: "0.6 GB" rather than "614.4 MB", and whole megabytes below a tenth of a gigabyte.
    static func memory(_ bytes: UInt64) -> String {
        let megabytes = Double(bytes) / 1_048_576
        return megabytes < 102.4 ? "\(ResourceFormat.decimal(megabytes, digits: 0)) \(ResourceFormat.mb)" : "\(ResourceFormat.decimal(megabytes / 1024, digits: 1)) \(ResourceFormat.gb)"
    }

    /// A bar is a share of one core until a row passes that, then of the busiest row.
    static func shares(of sessions: [AgentSession]) -> (AgentSession) -> Double? {
        let ceiling = max(100, sessions.compactMap(\.usage.cpuPercent).max() ?? 0)
        return { session in session.usage.cpuPercent.map { $0 / ceiling } }
    }

    static func path(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }
}

/// Turns sessions into Table B's rows and pane.
enum AgentsPresentation {
    /// What the popover and the Agents screen say when a current sample finds nothing running.
    static var noSessions: String { noSessions(on: AgentTool.all) }

    /// The same sentence naming only the tools that are on (AT1), in the tools' fixed order, commas between and `or` before the last:
    /// `No Claude Code, Codex, Antigravity or OpenCode session running`.
    static func noSessions(on tools: Set<AgentTool>) -> String {
        let names = AgentTool.allCases.filter(tools.contains).map(\.displayName)
        let list = names.count > 1 ? names.dropLast().joined(separator: ", ") + " or " + names[names.count - 1] : names.first ?? "agent"
        return "No \(list) session running"
    }

    static func sessionRows(_ entries: [AgentsPageEntry], live: [AgentSession]) -> [StatsRow<String>] {
        let share = AgentsFormat.shares(of: live)
        return entries.map { entry in
            switch entry {
            case .live(let session):
                StatsRow(id: session.id, name: session.label, sub: session.tool.displayName, icon: .tool(session.tool),
                         value: AgentsFormat.cpuText(session.usage), share: share(session), other: AgentsFormat.memoryText(session.usage),
                         tool: session.tool, pid: Int(session.root.pid), repo: session.folder)
            case .ended(let session):
                StatsRow(id: session.id, name: session.label, sub: ResourceTable.endedWord, icon: .tool(session.tool), tool: session.tool,
                         pid: Int(session.root.pid))
            }
        }
    }

    /// The root, then what it started, busiest first. A row's bar is its share of the session.
    static func processRows(_ session: AgentSession) -> [StatsRow<ProcessIdentity>] {
        let total = session.usage.cpuPercent ?? 0
        func row(_ process: FfiProcessInfo) -> StatsRow<ProcessIdentity> {
            let cpu = AgentsFormat.cpu(process)
            let isRoot = process.identity == session.root
            return StatsRow(id: process.identity, name: process.name, icon: isRoot ? .agent(session.tool) : .none,
                            value: cpu.map(ResourceFormat.percent), share: cpu.map { total > 0 ? $0 / total : 0 },
                            other: process.memoryBytes.map(AgentsFormat.memory), tool: session.tool,
                            pid: Int(process.pid), repo: session.folder, isChild: !isRoot,
                            metrics: cpu.map { [.cpu: $0] } ?? [:])
        }
        let rows = session.members.map(row)
        return rows.filter { !$0.isChild } + StatsTable.sorted(rows.filter(\.isChild), by: .cpu)
    }

    /// `parent` looks a process up by PID in the current sample; `ports` are the ones it listens on.
    static func detail(_ session: AgentSession, parent: (UInt32) -> FfiProcessInfo?, now: Date) -> StatsDetail {
        let root = session.rootProcess
        return StatsDetail(title: session.label, icon: .agent(session.tool),
                           number: session.usage.cpuPercent.map { ResourceFormat.decimal($0, digits: 0) },
                           unit: "%", mark: session.usage.cpuPercent == nil ? .exact : .floor(session.usage.cpuIsPartial), unitLine: "of one core", facts: [
            .init(label: "Memory", value: AgentsFormat.memoryText(session.usage) ?? unavailable),
            .init(label: "PID", value: String(session.root.pid)),
            .init(label: "Parent", value: root.map { parentText($0, parent: parent) } ?? unavailable),
            repoFact(session),
            .init(label: "Ran", value: AgentsFormat.ran(session.root, at: now)),
            .init(label: "Runs from", value: root?.executablePath.map(AgentsFormat.path) ?? unavailable, isPath: true)
        ])
    }

    static func detail(_ process: FfiProcessInfo, session: AgentSession, parent: (UInt32) -> FfiProcessInfo?, ports: [UInt16]) -> StatsDetail {
        let port = ports.isEmpty ? [] : [StatsDetail.Fact(label: "Port", value: ports.map { ":\($0)" }.joined(separator: ", "))]
        return StatsDetail(title: process.name, icon: .agent(session.tool),
                           number: AgentsFormat.cpu(process).map { ResourceFormat.decimal($0, digits: 0) }, unit: "%", unitLine: "of one core", facts: [
            .init(label: "Memory", value: process.memoryBytes.map(AgentsFormat.memory) ?? unavailable),
            .init(label: "PID", value: String(process.pid)),
            .init(label: "Parent", value: parentText(process, parent: parent))
        ] + port + [
            repoFact(session),
            .init(label: "Runs from", value: process.executablePath.map(AgentsFormat.path) ?? unavailable, isPath: true)
        ])
    }

    /// The pane for a process that has exited while its session runs on: its name and PID, nothing to act on.
    static func exited(_ process: FfiProcessInfo, tool: AgentTool) -> StatsDetail {
        StatsDetail(title: process.name, icon: .agent(tool), unitLine: ResourceTable.endedWord, facts: [.init(label: "PID", value: String(process.pid))])
    }

    static func ended(_ session: EndedAgentSession, at now: Date) -> StatsDetail {
        StatsDetail(title: session.label, icon: .agent(session.tool), unitLine: session.line(at: now),
                    facts: [.init(label: "PID", value: String(session.root.pid))])
    }

    /// "zsh (48190)". A parent that started after its child is a reused PID, so it gets no name.
    static func parentText(_ process: FfiProcessInfo, parent: (UInt32) -> FfiProcessInfo?) -> String {
        guard let pid = process.parentPid else { return unavailable }
        guard let found = parent(pid), found.startTime <= process.startTime else { return "PID \(pid)" }
        return "\(found.name) (\(pid))"
    }

    private static func repoFact(_ session: AgentSession) -> StatsDetail.Fact {
        .init(label: "Repo", value: session.directory.map(AgentsFormat.path) ?? AgentSessions.unknownFolder, isPath: session.directory != nil)
    }

    private static let unavailable = "Unavailable"
}
