import Foundation
import TinyEngine

extension AppState {
    /// What the trees are made from: the newest list, against what was seen in the sessions.
    var leftBehindTrees: [LeftBehindTree] {
        guard LeftBehindSwitch.isOn else { return [] }
        let left = statsFacts.left.left
        guard !left.isEmpty else { return [] }
        // Every tool's sessions, those Settings turned off too: a running agent is never a leftover.
        let running = AgentSessions.make(processes, workingDirectories: [:])
        return LeftBehindFinder.trees(left, rows: processes, sessions: running, tasks: statsFacts.leftTasks)
    }

    /// The Agents sheet's group; empty while the sample is not current, so nothing old is offered.
    func leftBehindModel(now: Date) -> LeftBehindModel {
        guard agentSampleReady else { return LeftBehindModel() }
        // A tree waits for its top process's own words, so no line changes its name after it shows.
        let trees = leftBehindTrees.filter { statsFacts.leftTasks[$0.id] != nil }
        return LeftBehindModel(trees, tasks: statsFacts.leftTasks, ports: portsByProcess, now: now)
    }

    /// One sample's sessions and processes join what was seen. Off, it forgets everything.
    func observeLeftBehind(_ sessions: [AgentSession], rows: [FfiProcessInfo], at date: Date) {
        guard LeftBehindSwitch.isOn, readsAgents else { statsFacts.forgetLeft(); return }
        statsFacts.observeLeft(sessions, rows: rows, at: date, tools: settings.agentToolsOn)
    }

    /// Reads what the left processes run, once each: a command line never changes.
    func readLeftBehindTasks() async {
        guard LeftBehindSwitch.isOn else { return }
        // An installed app is asked about too: only its command line says whether a program drives it.
        let left = statsFacts.left.left
        guard !left.isEmpty else { statsFacts.keepLeftTasks([:]); return }
        let wanted = Set(left.keys).union(leftBehindTrees.flatMap(\.members).map(\.identity))
        var known = statsFacts.leftTasks.filter { wanted.contains($0.key) }
        let unread = wanted.filter { known[$0] == nil }
        if !unread.isEmpty {
            for task in await processEngine.tasks(unread.map(\.pid)) {
                let identity = ProcessIdentity(pid: task.pid, startTime: task.startTime)
                if unread.contains(identity) { known[identity] = task }
            }
        }
        guard LeftBehindSwitch.isOn else { return }
        statsFacts.keepLeftTasks(known)
    }

    /// On each reading of the background record: while nothing is open, a list a minute sees what the sessions run, or a session that came and
    /// went in between would leave processes nobody saw in it. The app history's own minute serves while it is on.
    func leftBehindTick(now: Date = Date()) {
        guard LeftBehindSwitch.isOn else { statsFacts.forgetLeft(); return }
        guard readsAgents, !settings.agentToolsOn.isEmpty, appHistory == nil, !reading, !asleep,
              statsFacts.leftReadDue(at: now) else { return }
        statsFacts.leftRead = Task { [weak self] in
            await self?.readAppsInBackground()
            self?.statsFacts.leftRead = nil
        }
    }

    /// Quit… on a line, or on all: asks first, and again checks the newest list when the question is answered.
    func quitLeftBehind(_ ids: [ProcessIdentity]) {
        guard agentSampleReady else {
            actions.post(ActionNotice(tone: .info, text: LookAgentsStatus.waiting))
            return
        }
        let wanted = Set(ids)
        guard let request = LeftBehindQuit.request(leftBehindModel(now: Date()).rows.filter { wanted.contains($0.id) }),
              case .leftBehind(let targets) = request.target else {
            actions.post(LeftBehindQuit.gone)
            return
        }
        actions.request(request) { [weak self] in
            guard let self, agentSampleReady, LeftBehindQuit.stands(targets, trees: leftBehindTrees, rows: processes) else { return LeftBehindQuit.changed }
            return nil
        }
    }
}
