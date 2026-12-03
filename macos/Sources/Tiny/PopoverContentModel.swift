import Foundation
import TinyEngine

/// Which measure leads a detail popover: the page that opened it decides (PO2, SP39). CPU and Search lead with CPU, RAM with memory.
enum PopoverLead: Equatable, Sendable {
    case cpu, memory
}

/// A labelled figure: beside the lead (`5-min peak 96%`), or the other measure's line (`Memory 4.0 GB · +180 MB in 5 min`).
struct PopoverStat: Equatable, Sendable {
    let label: String
    let value: String
}

/// A fact under the lead: plain text, a path in a monospaced face (never a process's arguments), or ports as chips.
struct PopoverFactItem: Equatable, Sendable {
    enum Value: Equatable, Sendable {
        case text(String), path(String), ports([UInt16])
    }

    let label: String
    let value: Value
}

/// A line of the popover's list: a child process or a session's process tree (`depth` indents it), or an idle session.
struct PopoverListItem: Equatable, Sendable {
    let name: String
    let value: String
    var depth = 0
    /// A repo popover's idle line carries its session's id when that session can be ended from the line (`End…`, PO4).
    var sessionID: String?
    /// A repo popover's working line carries its session's id when that session can be quit from the line (`Quit…`, PO4).
    var quitSessionID: String?
    /// A repo popover's session line carries its session's root, so the line's identity never depends on its position.
    var root: ProcessIdentity?
}

/// What a popover's action bar and `…` menu offer. Quit, Force Quit and End go through `ConfirmDialog` and stay bound to the PID
/// plus start time the popover was opened for (PO5).
enum PopoverAction: Hashable, Sendable {
    case quit, forceQuit, revealInFinder, copyPID, openFolder, copyPath, endSession
    case endAll(Int)

    var title: String {
        switch self {
        case .quit: "Quit…"
        case .forceQuit: "Force Quit…"
        case .revealInFinder: "Reveal in Finder"
        case .copyPID: "Copy PID"
        case .openFolder: "Open folder"
        case .copyPath: "Copy path"
        case .endSession: "End session…"
        case .endAll(let count): "End all \(count) idle…"
        }
    }

    var isDestructive: Bool { self == .forceQuit }
}

/// The bar at a popover's foot: one button and the `…` menu. An ended process offers nothing.
struct DetailPopoverActions: Equatable, Sendable {
    let primary: PopoverAction?
    let menu: [PopoverAction]

    static let none = DetailPopoverActions(primary: nil, menu: [])
}

/// A popover is opened for one process and stays bound to it (PO1, PO5): a renumbered or ended row never receives its actions.
enum PopoverBinding {
    /// The process still running as the one the popover was opened for, or `nil` once it ended or its PID was reused.
    static func live(_ identity: ProcessIdentity, in processes: [FfiProcessInfo]) -> FfiProcessInfo? {
        processes.first { $0.identity == identity }
    }
}

/// PO2: an app or a process, opened from CPU, RAM or Search.
struct ProcessPopoverModel: Equatable, Sendable {
    let title: String
    /// `App · 38 processes`, `App`, `Background process`.
    let kind: String
    let lead: PopoverLead
    /// The lead figure and its unit: `31` `% CPU`, `4.0` `GB`.
    let figure: String
    let unit: String
    let stats: [PopoverStat]
    /// The other measure in one line.
    let other: PopoverStat
    let facts: [PopoverFactItem]
    /// The top processes by the page's measure, three at most; an app of one process lists none.
    let children: [PopoverListItem]
    let moreChildren: Int
    let actions: DetailPopoverActions
    /// The process the popover is bound to: the group's oldest, which started the others.
    let identity: ProcessIdentity?

    static let childLimit = 3

    /// `cpu` and `memory` are the group's 5-minute series (`ResourceHistory`, window visible only); `ended` is a popover whose
    /// process is gone, which says so and offers no action.
    static func make(_ group: AppGroup, lead: PopoverLead, cpu: ResourceSeries?, memory: ResourceSeries?, totalMemory: UInt64?,
                     parent: String?, ports: [UInt16], ended: Bool = false) -> ProcessPopoverModel {
        let main = group.members.min { ($0.startTime, $0.pid) < ($1.startTime, $1.pid) }
        let kind = group.isApplication ? (group.members.count > 1 ? "App · \(ResourceFormat.processes(group.members.count))" : "App")
            : "Background process"
        let cpuNow = group.cpuPercent, memoryNow = group.memoryBytes
        let cpuLead = (figure: cpuNow.map(cpuFigure) ?? PopoverReadings.unavailable, unit: "% CPU")
        let memoryLead = split(memoryNow.map(AgentsFormat.memory) ?? PopoverReadings.unavailable)
        let peak = cpu?.peak.map { "\(cpuFigure($0))%" } ?? "—"
        let change = memory.flatMap(memoryChange)
        let stats: [PopoverStat], other: PopoverStat
        switch lead {
        case .cpu:
            stats = [PopoverStat(label: "5-min peak", value: peak)]
            other = PopoverStat(label: "Memory", value: [memoryNow.map(AgentsFormat.memory), change.map { "\($0) in 5 min" }]
                .compactMap { $0 }.joined(separator: " · "))
        case .memory:
            let share: Double? = if let memoryNow, let totalMemory, totalMemory > 0 { Double(memoryNow) / Double(totalMemory) } else { nil }
            stats = [PopoverStat(label: "5 min", value: change ?? "—"),
                     PopoverStat(label: "Of RAM", value: share.map { ResourceFormat.share($0) } ?? "—")]
            other = PopoverStat(label: "CPU", value: [cpuNow.map { "\(cpuFigure($0))%" }, cpu?.peak.map { "peak \(cpuFigure($0))% in 5 min" }]
                .compactMap { $0 }.joined(separator: " · "))
        }
        var facts: [PopoverFactItem] = []
        if let parent { facts.append(PopoverFactItem(label: "Parent", value: .text(parent))) }
        if let path = group.bundlePath ?? main?.executablePath { facts.append(PopoverFactItem(label: "Path", value: .path(path))) }
        if !ports.isEmpty { facts.append(PopoverFactItem(label: "Ports", value: .ports(ports.sorted()))) }
        let ranked = group.members.count > 1 ? group.members.sorted { rank($0, lead) > rank($1, lead) } : []
        let children = ranked.prefix(childLimit).map { PopoverListItem(name: $0.name, value: value($0, lead)) }
        return ProcessPopoverModel(title: group.name, kind: kind, lead: lead, figure: lead == .cpu ? cpuLead.figure : memoryLead.figure,
                                   unit: lead == .cpu ? cpuLead.unit : memoryLead.unit, stats: stats, other: other, facts: facts,
                                   children: Array(children), moreChildren: max(0, ranked.count - childLimit),
                                   actions: ended ? .none : actions(group, main: main), identity: main?.identity)
    }

    /// Quit acts on an app through `AppQuit`, on a process through core; both follow core's refusal, so a process core refuses
    /// shows neither Quit nor Force Quit.
    private static func actions(_ group: AppGroup, main: FfiProcessInfo?) -> DetailPopoverActions {
        let reveal: [PopoverAction] = group.bundlePath != nil || main?.executablePath != nil ? [.revealInFinder] : []
        guard let main else { return DetailPopoverActions(primary: nil, menu: reveal) }
        guard main.refusal == nil else { return DetailPopoverActions(primary: nil, menu: reveal + [.copyPID]) }
        return DetailPopoverActions(primary: .quit, menu: [.forceQuit] + reveal + [.copyPID])
    }

    /// "31", or "2.4" below ten, as the lists write CPU.
    static func cpuFigure(_ percent: Double) -> String {
        percent >= 10 ? String(Int(percent.rounded())) : ResourceFormat.decimal(percent, digits: 1)
    }

    /// "4.0 GB" as figure and unit; the detail panel's clusters split the same way.
    static func split(_ text: String) -> (figure: String, unit: String) {
        guard let space = text.lastIndex(of: " ") else { return (text, "") }
        return (String(text[..<space]), String(text[text.index(after: space)...]))
    }

    private static func memoryChange(_ series: ResourceSeries) -> String? {
        guard case .value(let change) = series.change else { return nil }
        return ResourceFormat.signedBytes(change.delta)
    }

    private static func rank(_ process: FfiProcessInfo, _ lead: PopoverLead) -> Double {
        lead == .cpu ? AgentsFormat.cpu(process) ?? -1 : process.memoryBytes.map(Double.init) ?? -1
    }

    private static func value(_ process: FfiProcessInfo, _ lead: PopoverLead) -> String {
        lead == .cpu ? AgentsFormat.cpu(process).map { "\(cpuFigure($0))%" } ?? PopoverReadings.unavailable
            : process.memoryBytes.map(AgentsFormat.memory) ?? PopoverReadings.unavailable
    }
}

/// The limit a session spends (PO3, PO4): `Claude Code 5-hour · 7% left`, red at 10% or less.
struct PopoverLimit: Equatable, Sendable {
    let name: String
    let percentLeft: Int

    var text: String { "\(name) · \(percentLeft)% left" }
    var isLow: Bool { percentLeft <= 10 }
}

/// PO3: one agent session, opened from Agents or Search.
struct SessionPopoverModel: Equatable, Sendable {
    let tool: AgentTool
    let title: String
    /// `Claude Code · tinysift · feature-x`: the branch only when it is not `main`.
    let subtitle: String
    let figure: String
    let stats: [PopoverStat]
    let limit: PopoverLimit?
    let facts: [PopoverFactItem]
    /// The whole process tree, root first, each with CPU and memory.
    let tree: [PopoverListItem]
    let actions: DetailPopoverActions
    let identity: ProcessIdentity

    /// `cpuTimeNs` is the session's members' cumulative CPU time from core (DA9); `nil` until it is read, shown as unavailable.
    static func make(_ session: AgentSession, branch: String?, now: Date, cpuTimeNs: UInt64?, limit: PopoverLimit?, parent: String?,
                     ports: [UInt16], ended: Bool = false, costIsPartial: Bool = false) -> SessionPopoverModel {
        let repo = session.folder ?? AgentSessions.unknownFolder
        let subtitle = [session.tool.displayName, repo, branch.flatMap { $0 == "main" ? nil : $0 }].compactMap { $0 }.joined(separator: " · ")
        let cost = AgentSession.costText(seconds: cpuTimeNs.map { Double($0) / 1_000_000_000 }, partial: costIsPartial)
        var facts = [PopoverFactItem(label: "PID", value: .text(String(session.root.pid)))]
        if let parent { facts.append(PopoverFactItem(label: "Parent", value: .text(parent))) }
        if let directory = session.directory { facts.append(PopoverFactItem(label: "Folder", value: .path(AgentsFormat.path(directory)))) }
        if !ports.isEmpty { facts.append(PopoverFactItem(label: "Ports", value: .ports(ports.sorted()))) }
        let folder: [PopoverAction] = session.directory == nil ? [] : [.openFolder, .copyPath]
        var actions = DetailPopoverActions(primary: nil, menu: folder)
        if ended {
            actions = .none
        } else if let root = session.rootProcess, root.refusal == nil {
            actions = DetailPopoverActions(primary: .quit, menu: [.forceQuit] + folder)
        }
        return SessionPopoverModel(tool: session.tool, title: session.label, subtitle: subtitle,
                                   figure: session.usage.cpuPercent.map(ProcessPopoverModel.cpuFigure) ?? PopoverReadings.unavailable,
                                   stats: [PopoverStat(label: "Ran", value: AgentsFormat.ran(session.root, at: now)), PopoverStat(label: "Cost", value: cost)],
                                   limit: limit, facts: facts, tree: tree(session), actions: actions, identity: session.root)
    }

    /// Root first, each child under its parent, depth from the root; CPU and memory per process.
    static func tree(_ session: AgentSession) -> [PopoverListItem] {
        processTree(session).map { process, depth in
            let cpu = AgentsFormat.cpu(process).map { "\(ProcessPopoverModel.cpuFigure($0))%" } ?? PopoverReadings.unavailable
            let memory = process.memoryBytes.map(AgentsFormat.memory) ?? PopoverReadings.unavailable
            return PopoverListItem(name: process.name, value: "\(cpu) · \(memory)", depth: depth)
        }
    }

    /// The session's processes in tree order with their depth from the root: what the popover and a working card both list.
    static func processTree(_ session: AgentSession) -> [(process: FfiProcessInfo, depth: Int)] {
        var children: [UInt32: [FfiProcessInfo]] = [:]
        for member in session.members { if let parent = member.parentPid { children[parent, default: []].append(member) } }
        var items: [(process: FfiProcessInfo, depth: Int)] = []
        var visited: Set<UInt32> = []
        func walk(_ process: FfiProcessInfo, depth: Int) {
            guard visited.insert(process.pid).inserted else { return }
            items.append((process, depth))
            for child in (children[process.pid] ?? []).sorted(by: { ($0.startTime, $0.pid) < ($1.startTime, $1.pid) }) {
                walk(child, depth: depth + 1)
            }
        }
        if let root = session.rootProcess { walk(root, depth: 0) }
        return items
    }
}

/// PO4: the sessions of one repo, opened from the Sessions panel: working first, then the idle ones.
struct RepoPopoverModel: Equatable, Sendable {
    let tools: [AgentTool]
    let title: String
    /// `3 idle sessions`, or `1 working · 4 idle` when some are working.
    let subtitle: String
    let figure: String
    let unit: String
    let stats: [PopoverStat]
    let limit: PopoverLimit?
    /// One line per session: a working one with its CPU now and `Quit…`, an idle one with its idle time, memory and `End…`.
    let sessions: [PopoverListItem]
    let actions: DetailPopoverActions

    /// `idle` says how long each idle session has been idle; a session it does not know is shown as unavailable, never guessed.
    /// `lowerBound` names the sessions whose idle time is only the least the window saw (`AgentIdleTracker`), written with a trailing `+`.
    /// `working` names the sessions that are working; every other session of `sessions` is idle.
    static func make(repo: String, sessions: [AgentSession], idle: [String: TimeInterval], limit: PopoverLimit?,
                     lowerBound: Set<String> = [], working: Set<String> = []) -> RepoPopoverModel {
        let busy = sessions.filter { working.contains($0.id) }, quiet = sessions.filter { !working.contains($0.id) }
        let tools = AgentTool.allCases.filter { tool in sessions.contains { $0.tool == tool } }
        let memory = sessions.compactMap(\.usage.memoryBytes).reduce(0, +)
        let total = memory > 0 ? AgentsFormat.memory(memory) : PopoverReadings.unavailable
        let parts = total.split(separator: " ", maxSplits: 1).map(String.init)
        let longestSession = quiet.filter { idle[$0.id] != nil }.max { (idle[$0.id] ?? 0) < (idle[$1.id] ?? 0) }
        let longest = longestSession.flatMap { idle[$0.id] }
        let longestID = longestSession?.id ?? ""
        let cpu = sessions.compactMap(\.usage.cpuPercent).reduce(0, +)
        let unavailable = PopoverReadings.unavailable
        let busyLines = busy.map { session in
            PopoverListItem(name: session.label, value: [session.usage.cpuPercent.map { "\(ProcessPopoverModel.cpuFigure($0))% CPU" } ?? unavailable,
                                                         session.usage.memoryBytes.map(AgentsFormat.memory) ?? unavailable].joined(separator: " · "),
                            quitSessionID: AgentsEnd.eligible([session]).isEmpty ? nil : session.id, root: session.root)
        }
        let quietLines = quiet.map { session in
            let idleText = idle[session.id].map { "Idle " + CleanSizeMark.floor(lowerBound.contains(session.id)).write(AgentsFormat.span($0)) }
            return PopoverListItem(name: session.label, value: [idleText ?? unavailable, session.usage.memoryBytes.map(AgentsFormat.memory) ?? unavailable]
                .joined(separator: " · "), sessionID: AgentsEnd.eligible([session]).isEmpty ? nil : session.id, root: session.root)
        }
        let folder: [PopoverAction] = sessions.contains { $0.directory != nil } ? [.openFolder, .copyPath] : []
        let subtitle: String
        if busy.isEmpty { subtitle = quiet.count == 1 ? "1 idle session" : "\(quiet.count) idle sessions" } else { subtitle = "\(busy.count) working · \(quiet.count) idle" }
        let primary: PopoverAction? = quiet.isEmpty ? nil : (quiet.count == 1 ? .endSession : .endAll(quiet.count))
        return RepoPopoverModel(tools: tools, title: repo, subtitle: subtitle,
                                figure: parts.first ?? total, unit: parts.count > 1 ? parts[1] : "",
                                stats: [PopoverStat(label: "Longest idle", value: longest.map { CleanSizeMark.floor(lowerBound.contains(longestID)).write(AgentsFormat.span($0)) } ?? "—"),
                                        PopoverStat(label: "CPU now", value: "\(ProcessPopoverModel.cpuFigure(cpu))%")],
                                limit: limit, sessions: busyLines + quietLines,
                                actions: sessions.isEmpty ? .none : DetailPopoverActions(primary: primary, menu: folder))
    }
}
