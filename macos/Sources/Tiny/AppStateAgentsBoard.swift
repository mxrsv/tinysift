import AppKit
import Foundation
import TinyEngine

extension AppState {
    /// The ports each process listens on, by PID plus start time.
    var portsByProcess: [ProcessIdentity: [UInt16]] {
        guard case .rows(let rows, _) = ports else { return [:] }
        return Dictionary(grouping: rows.compactMap { row in row.process.map { ($0.identity, row.port) } }, by: \.0).mapValues { $0.map(\.1) }
    }

    /// The page's inputs from the live state. Nothing here reads the Mac: it takes what the sample, the limits reads and the facts stores
    /// already hold. `sessions` is `nil` while the sample is not current, so the page waits and concludes nothing.
    func agentsBoardInputs(held: AgentsHeldOrder?, locked: Bool, now: Date) -> AgentsBoardInputs {
        let tools = settings.agentToolsOn
        return AgentsBoardInputs(
            sessions: snapshotIsCurrent && readsAgents ? agentSessions : nil, ended: endedOfToolsOn,
            limits: agentLimits.tiles(at: now, offerCollapsed: claudeOfferCollapsed, note: claudeLimitsError),
            history: statsFacts.limits.history, streaks: overCoreStreaks, idle: statsFacts.idle, tools: tools, left: leftBehindModel(now: now),
            heldOrder: held, locked: locked, now: now)
    }

    /// The ended sessions of the tools that are on (AT1).
    var endedOfToolsOn: [EndedSession] {
        let tools = settings.agentToolsOn
        return statsFacts.ended.entries.filter { tools.contains($0.tool) }
    }

    /// The streaks of the apps and of the sessions of the tools that are on (AT1).
    var overCoreStreaks: [OverCoreStreak] {
        let tools = settings.agentToolsOn
        return statsFacts.overCore.streaks.filter { $0.isShown(tools: tools) }
    }

    /// A panel's or a card's action on one session, found again by its root's PID plus start time in the newest sample: one that
    /// ended or was renumbered since the panel opened is not there, so nothing reaches another process (PO1, PO5).
    func performAgents(_ action: PopoverAction, on root: ProcessIdentity) {
        guard let session = agentSessions.first(where: { $0.root == root }) else {
            switch action {
            case .quit, .forceQuit, .endSession: actions.post(AgentsEnd.nothingSent(asked: 1, found: 0, idle: 0))
            default: break
            }
            return
        }
        switch action {
        case .quit: ask(AgentsEnd.quitRequest(session, kind: .graceful))
        case .forceQuit: ask(AgentsEnd.quitRequest(session, kind: .force))
        case .endSession: end([session], scope: .session, asked: 1)
        case .openFolder: if let directory = session.directory { NSWorkspace.shared.open(URL(fileURLWithPath: directory, isDirectory: true)) }
        case .copyPath: if let directory = session.directory { copyToPasteboard(directory) }
        case .copyPID: copyToPasteboard(String(session.root.pid))
        case .revealInFinder, .endAll: break
        }
    }

    /// A session's panel on the pages that open one. `opened` is its last live copy: one no longer listed says it ended. `nil` while
    /// the board waits or is locked, or the session's tool is switched off.
    func agentsSessionPanel(_ board: AgentsBoardModel, opened: AgentSession, now: Date) -> AgentsDetailPanelModel? {
        guard !board.waiting, !board.locked, settings.agentToolsOn.contains(opened.tool) else { return nil }
        let live = agentSessions.first { $0.id == opened.id }
        let session = withDetailReads(live ?? opened)
        let byProcess = portsByProcess
        let ports = Array(Set(session.members.flatMap { byProcess[$0.identity] ?? [] })).sorted()
        let parent = session.rootProcess.map { AgentsPresentation.parentText($0, parent: { pid in processes.first { $0.pid == pid } }) }
        return .session(session, ports: ports, ended: live == nil, branch: session.branch, now: now,
                        limit: board.limit(for: session.tool), parent: parent, live: detailProcesses)
    }

    /// The session with the open panel's own PID readings in place of its members' list-read figures (SP96).
    func withDetailReads(_ session: AgentSession) -> AgentSession {
        AgentSession(id: session.id, tool: session.tool, root: session.root, folder: session.folder, directory: session.directory,
                     label: session.label, usage: withDetailReads(session.usage))
    }

    /// What an End may take (SP44): idle by the minute's average **and** under 5% in the newest sample, so a session that has just
    /// started working is never ended in the minute before its average catches up.
    func isEndable(_ session: AgentSession) -> Bool {
        !statsFacts.idle.isWorking(session) && !AgentWork.isBusy(session)
    }

    /// `End all N idle` of a repo's panel, `End` on one of its lines, and the Sessions header's `End idle sessions…`: only the sessions still
    /// live and still idle, because one that began working since the panel opened is not what the user chose to end.
    func endIdleSessions(_ ids: [String], scope: AgentsEndScope) {
        let wanted = Set(ids)
        let found = agentSessions.filter { wanted.contains($0.id) }
        end(found.filter(isEndable), scope: scope, asked: ids.count, found: found.count, leftOut: ids.count - found.filter(isEndable).count)
    }

    /// Every idle session now (the Sessions header).
    func endAllIdleSessions() {
        end(agentSessions.filter(isEndable), scope: .idle, asked: agentSessions.count, found: agentSessions.count)
    }

    /// A repo panel's `Open folder` and `Copy path`, bound to the repo's sessions.
    func performAgents(_ action: PopoverAction, repo ids: [String]) {
        let wanted = Set(ids)
        guard let directory = agentSessions.first(where: { wanted.contains($0.id) && $0.directory != nil })?.directory else { return }
        switch action {
        case .openFolder: NSWorkspace.shared.open(URL(fileURLWithPath: directory, isDirectory: true))
        case .copyPath: copyToPasteboard(directory)
        default: break
        }
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// `idle` are the sessions to end; `found` (default: as many) is how many of the `asked` were still live. A request that resolves to
    /// nothing says so, since the user pressed a button that would otherwise do nothing.
    private func end(_ idle: [AgentSession], scope: AgentsEndScope, asked: Int, found: Int? = nil, leftOut: Int = 0) {
        guard let request = AgentsEnd.request(idle, scope: scope, leftOut: leftOut) else {
            actions.post(AgentsEnd.nothingSent(asked: asked, found: found ?? idle.count, idle: idle.count))
            return
        }
        guard case .processes(let roots) = request.target else {
            actions.request(request)
            return
        }
        // The user can leave the question open across samples. Refuse the whole End if its copied targets no longer qualify.
        let identities = Set(roots.map(\.identity))
        actions.request(request) { [weak self] in
            guard let self, agentSampleReady,
                  identities.isSubset(of: Set(AgentsEnd.eligible(agentSessions.filter(isEndable)).map(\.root))) else {
                return ActionNotice(tone: .info, text: "The idle sessions changed. Nothing was sent. Check the list and try again.")
            }
            return nil
        }
    }

    /// A Quit the core refuses has no request: say so instead of doing nothing.
    private func ask(_ request: ActionRequest?) {
        guard let request else {
            actions.post(ActionNotice(tone: .info, text: "That session cannot be quit. Nothing was sent."))
            return
        }
        actions.request(request)
    }
}
