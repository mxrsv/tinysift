import Foundation
import TinyEngine

/// PO3 and PO4 on the detail panel (SP87): one agent session, or one repo's sessions, in the frame CPU and RAM use. The content comes from
/// the session and repo popover models, unchanged; what the panel adds is the lines (a session's processes with their `⋯`, a repo's
/// sessions with Quit or End) and the action bar of SP90. Pure rules: `AgentsDetailPanelView` draws them, `AgentsDetailActions` runs them.
@MainActor struct AgentsDetailPanelModel: Equatable, Sendable {
    /// Which session or repo the panel is about, by the ids the page uses.
    let subject: AgentsPopover
    /// A session's tool, or a repo's tools.
    let tools: [AgentTool]
    let title: String
    /// `Claude Code · tinysift · feature-x`, `1 working · 4 idle`.
    let kind: String
    let figure: String
    let unit: String
    let stats: [PopoverStat]
    let limit: PopoverLimit?
    let facts: [PopoverFactItem]
    /// `Processes` for a session, `Sessions` for a repo.
    let linesNoun: String
    let measureHeader: String
    let lines: [StatsDetailLine]
    let quiet: [StatsDetailAction]
    let strong: [StatsDetailAction]
    /// A session's root (PID plus start time), which every action on it is bound to; a repo is bound to no process.
    let bound: ProcessIdentity?
    /// The session's root has ended: the panel says so and offers no action (PO1).
    let ended: Bool
    /// A repo's sessions, and those of them that are idle (End reaches only these, still idle when it asks).
    let sessionIDs: [String]
    let idleIDs: [String]
    /// The repo panel's own content (the Agents page's Review); `nil` for a session's panel.
    var repo: AgentsRepoPanel?

    /// PO3. `session` is the session as read now, or its last live copy once it ended; `live` is the sampler's processes now.
    static func session(_ session: AgentSession, ports: [UInt16], ended: Bool, branch: String?, now: Date, limit: PopoverLimit?, parent: String?,
                        live: [FfiProcessInfo]) -> AgentsDetailPanelModel {
        let content = SessionPopoverModel.make(session, branch: branch, now: now, cpuTimeNs: session.cpuTimeNs, limit: limit, parent: parent,
                                               ports: ports, ended: ended, costIsPartial: session.cpuTimeIsPartial)
        let alive = Dictionary(live.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        let lines = SessionPopoverModel.processTree(session).map { process, depth in
            let isRoot = process.identity == session.root
            let reading = alive[process.identity] ?? process
            let figure = [AgentsFormat.cpu(reading).map { "\(ProcessPopoverModel.cpuFigure($0))%" } ?? PopoverReadings.unavailable,
                          reading.memoryBytes.map(AgentsFormat.memory) ?? PopoverReadings.unavailable].joined(separator: " · ")
            let refusal = reading.refusal.map(ActionCopy.refusal)
            let actions: [StatsDetailLineAction] = if alive[process.identity] == nil || ended || isRoot { [] }
                else if refusal != nil { [.copyPID] } else { [.quit, .forceQuit, .copyPID] }
            return StatsDetailLine(identity: process.identity, name: process.name, pid: process.pid, figure: figure, isHelper: false, isApp: isRoot,
                                   refusal: refusal, isLive: alive[process.identity] != nil, actions: actions, rootNote: "the session", depth: depth)
        }
        let folder = content.actions.menu.compactMap { action -> StatsDetailAction? in
            switch action {
            case .openFolder: .openFolder
            case .copyPath: .copyPath
            default: nil
            }
        }
        return AgentsDetailPanelModel(
            subject: .session(session.id), tools: [session.tool], title: content.title, kind: content.subtitle, figure: content.figure, unit: "% CPU",
            stats: content.stats, limit: content.limit, facts: content.facts, linesNoun: "Processes", measureHeader: "CPU · Memory", lines: lines,
            quiet: folder, strong: content.actions.primary == .quit ? [.forceQuit, .quit] : [], bound: session.root, ended: ended,
            sessionIDs: [session.id], idleIDs: [])
    }

    /// PO4. A working session's line offers Quit, an idle one End; the main button ends the idle ones.
    static func repo(_ row: AgentsSessionRow, limit: PopoverLimit?) -> AgentsDetailPanelModel {
        let working = Set(row.workingSessions.map(\.id))
        let content = RepoPopoverModel.make(repo: row.name, sessions: row.sessions, idle: row.idleSeconds, limit: limit, lowerBound: row.lowerBound,
                                            working: working)
        let lines = content.sessions.compactMap { item -> StatsDetailLine? in
            guard let root = item.root else { return nil }
            let actions: [StatsDetailLineAction] = item.quitSessionID != nil ? [.quit] : item.sessionID != nil ? [.end] : []
            return StatsDetailLine(identity: root, name: item.name, pid: root.pid, figure: item.value, isHelper: false, isApp: false,
                                   refusal: nil, isLive: true, actions: actions)
        }
        let folder: [StatsDetailAction] = content.actions.menu.isEmpty ? [] : [.openFolder, .copyPath]
        let end: [StatsDetailAction] = switch content.actions.primary {
        case .endSession?: [.endSession]
        case .endAll(let count)?: [.endAll(count)]
        default: []
        }
        return AgentsDetailPanelModel(
            subject: .repo(row.id), tools: content.tools, title: content.title, kind: content.subtitle, figure: content.figure, unit: content.unit,
            stats: content.stats, limit: content.limit, facts: [], linesNoun: "Sessions", measureHeader: "Now · Memory", lines: lines, quiet: folder,
            strong: end, bound: nil, ended: false, sessionIDs: row.sessions.map(\.id), idleIDs: row.idleSessions.map(\.id), repo: AgentsRepoPanel(row))
    }
}

/// The repo panel the Agents page's Review opens: the folder's name and path, three facts, one line per session with its `End…`, and
/// `End all N idle…` at its foot. Both buttons go through `AgentsEnd`'s requests and `ConfirmDialog`; a working session's `End…` stays in
/// place, disabled.
struct AgentsRepoPanel: Equatable, Sendable {
    let name: String
    /// The folder's path with the home as `~`; `nil` for the sessions whose folder could not be read.
    let path: String?
    /// `3 (1 working, 2 idle)`.
    let sessions: String
    let memory: String
    /// What ending the idle sessions frees; `nil` with none idle, so no figure is claimed.
    let frees: String?
    let lines: [Line]
    /// The idle sessions `End all N idle…` asks about; the button stays, disabled, at zero.
    let idleCount: Int

    struct Line: Identifiable, Equatable, Sendable {
        let id: String
        let tool: AgentTool
        let label: String
        /// `working 12%`, `idle 2h 05m`.
        let state: String
        let canEnd: Bool
    }

    init(_ row: AgentsSessionRow) {
        name = row.name
        path = row.id == AgentSessions.unknownFolder ? nil : (row.id as NSString).abbreviatingWithTildeInPath
        let busy = row.working + row.aboveOneCore
        let parts = [busy > 0 ? "\(busy) working" : nil, row.idle > 0 ? "\(row.idle) idle" : nil].compactMap { $0 }.joined(separator: ", ")
        sessions = parts.isEmpty ? "\(row.sessions.count)" : "\(row.sessions.count) (\(parts))"
        memory = row.memory.text
        frees = row.idleSessions.isEmpty ? nil : row.idleMemory.text
        lines = row.lines.map { line in
            Line(id: line.id, tool: line.tool, label: line.label,
                 state: line.working ? "working \(line.figure)" : line.figure == PopoverReadings.unavailable ? "idle" : line.figure,
                 canEnd: line.canEnd)
        }
        idleCount = row.idleSessions.count
    }

    var endAllTitle: String { "End all \(idleCount) idle…" }
}

/// Runs the Agents panel's actions. Each only asks: `ConfirmDialog` shows before anything runs (PO5), and every action on a session is bound
/// to its root's PID plus start time, found again in the newest sample, so a session that ended or was renumbered receives nothing.
@MainActor enum AgentsDetailActions {
    /// The bar's buttons.
    static func perform(_ action: StatsDetailAction, panel: AgentsDetailPanelModel, state: AppState) {
        if let root = panel.bound {
            switch action {
            case .quit: state.performAgents(.quit, on: root)
            case .forceQuit: state.performAgents(.forceQuit, on: root)
            case .openFolder: state.performAgents(.openFolder, on: root)
            case .copyPath: state.performAgents(.copyPath, on: root)
            default: break
            }
            return
        }
        switch action {
        case .openFolder: state.performAgents(.openFolder, repo: panel.sessionIDs)
        case .copyPath: state.performAgents(.copyPath, repo: panel.sessionIDs)
        case .endSession: state.endIdleSessions(panel.idleIDs, scope: .session)
        case .endAll: state.endIdleSessions(panel.idleIDs, scope: .repo(panel.title))
        default: break
        }
    }

    /// One line's menu. A session's processes go through the shared line actions (that PID only); a repo's lines are sessions, found by
    /// their root, so a Quit reaches the root and an End only a session that is still idle.
    static func perform(_ action: StatsDetailLineAction, line: StatsDetailLine, panel: AgentsDetailPanelModel, state: AppState) {
        guard case .repo = panel.subject else {
            StatsDetailActions.perform(action, line: line, state: state)
            return
        }
        switch action {
        case .quit: state.performAgents(.quit, on: line.identity)
        case .end: if let id = state.agentSessions.first(where: { $0.root == line.identity })?.id { state.endIdleSessions([id], scope: .session) }
        case .forceQuit, .copyPID: break
        }
    }
}
