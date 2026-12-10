#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Scenes for the Agents page (R4; the Sessions panel and warning card),
/// on the mock's sample data
/// fed to the same derivation the window uses. Nothing reads the Mac.
/// Each renders dark and light, at the size of the mock's content panel.
extension Main {
    static let agentsBoardScenes: Set<SnapshotScene> = [
        .agentsBoardDefault, .agentsBoardOne, .agentsBoardCalm, .agentsBoardPanelSession, .agentsBoardPanelRepo, .agentsBoardNone,
        .agentsBoardLimitsOff, .agentsBoardWaiting, .agentsBoardToolsOff,
        .agentWorktrees, .agentWorktreesMeasuring, .agentWorktreesNone, .agentWorktreesNoGit,
        .agentWorktreesConfirm, .agentWorktreesMoving, .agentWorktreesPartial,
        .agentsBoardWorst, .agentsBoardPartial, .agentsBoardEnded, .agentWorktreesFailed, .agentsBoardCollapsed, .agentsBoardNoLimits,
    ]

    @MainActor static func renderAgentsBoard(_ scene: SnapshotScene, to url: URL) async throws {
        let size = AgentsBoardScene.worktrees(scene) == nil && scene != .agentsBoardWorst ? AgentsBoardScene.size : AgentsBoardScene.worktreesSize
        // `-1024`: the page in the room a 1024 × 640 window leaves it beside the sidebar.
        try await render(AgentsBoardScene(scene: scene), size: snapshotPage(size), to: url)
    }
}

private struct AgentsBoardScene: View {
    let scene: Main.SnapshotScene

    /// The mock's panel: 1032 × 804 pt with the page's own 24 pt padding.
    static let size = NSSize(width: 1032, height: 804)
    /// Agent worktrees' scenes (plan task 05) are taller, so the card's sixteen rows and footer show whole under the board.
    static let worktreesSize = NSSize(width: 1032, height: 1180)

    /// The worktrees card a scene draws beside Sessions, or `nil` for the page as it is without the switch.
    static func worktrees(_ scene: Main.SnapshotScene) -> AgentWorktreesModel? {
        switch scene {
        case .agentWorktrees: AgentWorktreesFixture.listed
        case .agentWorktreesMeasuring: AgentWorktreesFixture.measuring
        case .agentWorktreesNone: AgentWorktreesFixture.none
        case .agentWorktreesNoGit: AgentWorktreesFixture.noGit
        case .agentWorktreesConfirm: AgentWorktreesFixture.listed
        case .agentWorktreesMoving: AgentWorktreesFixture.moving
        case .agentWorktreesPartial: AgentWorktreesFixture.partial
        case .agentWorktreesFailed: AgentWorktreesFixture.failedList
        default: nil
        }
    }

    /// The Move to Trash confirmation over the page, as `ConfirmDialog` covers the window (a child panel cannot be captured offscreen).
    static func dialog(_ scene: Main.SnapshotScene) -> ConfirmationCopy? {
        scene == .agentWorktreesConfirm ? AgentWorktreesFixture.confirmation : nil
    }

    /// End Idle Sessions' result (map cell Agents / Success): every one of the four left, as `ActionCopy.endAllNotice` words it, on the toast
    /// the window floats at the foot of the page.
    static func banner(_ scene: Main.SnapshotScene) -> ActionState.Banner? {
        scene == .agentsBoardEnded
            ? .notice(ActionCopy.endAllNotice([.outcome(.exited), .outcome(.exited), .outcome(.exited), .outcome(.exited)])) : nil
    }

    var body: some View {
        let fixture = AgentsBoardFixture(scene: scene)
        let model = AgentsBoardModel(fixture.inputs)
        let panel = fixture.panel(model)
        // The page draws its own toolbar and margins (task 12).
        LookAgentsPage(board: scene == .agentsBoardToolsOff ? nil : model, toolsOff: scene == .agentsBoardToolsOff,
                       open: fixture.open(model), actions: AgentsBoardActions(limitAction: { _ in }), worktrees: Self.worktrees(scene),
                       collapsed: scene == .agentsBoardCollapsed ? Set(model.sessions.repos.map(\.id)) : [])
            .detailPanel(isOpen: panel != nil, width: AgentsPanelWidth.of(panel)) {
                if let panel { AgentsDetailPanelView(model: panel, perform: { _ in }, performLine: { _, _ in }, onClose: {}) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // The window's shell behind the page, as the window has it: Liquid Glass tints the panel over it.
            .background { WindowShell() }
        .overlay { if let copy = Self.dialog(scene) { ConfirmDialogScene(copy: copy, covers: true, respond: { _ in }) } }
        .overlay(alignment: .bottom) {
            if let banner = Self.banner(scene) { ActionToast(banner: banner) {}.padding(Theme.Space.s5) }
        }
    }
}

/// The fixture Mac: 21 live sessions, one ended, four limit windows, the Claude 5-hour one at 7% left and projected to run out at 14:10,
/// twenty minutes before it resets. Three cases: `one` (tinysift above one core for 6 min,
/// the Codex session in sample-deck working under a core), `many` (the default: sample-deck above one core
/// for 9 min and sample-docs for 5 join it, and the card goes to the longest) and `calm` (nobody above one core).
@MainActor private struct AgentsBoardFixture {
    let scene: Main.SnapshotScene

    static let now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 14, minute: 2)) ?? Date()
    private static let mebibyte: UInt64 = 1 << 20
    private static let nanosecondsPerMinute = 60_000_000_000.0
    private static let home = "/Users/me"

    /// One agent session of the mock's data: where it runs, how busy it is, how long it has run and what it has cost.
    private struct Spec {
        let pid: UInt32
        let tool: AgentTool
        let folder: String
        let cpu: Float
        let memory: UInt64
        let ranMinutes: Double
        let costMinutes: Double
        /// How long it has been idle; `nil` for a working one.
        var idleMinutes: Double?
    }

    private static let specs: [Spec] = [
        Spec(pid: 59_953, tool: .claudeCode, folder: "Documents/Development/Personal/tinysift", cpu: 61, memory: 2_150, ranMinutes: 46, costMinutes: 30),
        Spec(pid: 64_410, tool: .codex, folder: "Documents/Development/sample-deck", cpu: 4, memory: 515, ranMinutes: 74, costMinutes: 8),
        Spec(pid: 61_204, tool: .claudeCode, folder: "Documents/Development/weather-api", cpu: 4, memory: 976, ranMinutes: 312, costMinutes: 21, idleMinutes: 40),
        Spec(pid: 62_011, tool: .claudeCode, folder: "Documents/Development/sample-docs", cpu: 3, memory: 407, ranMinutes: 128, costMinutes: 6, idleMinutes: 12),
        Spec(pid: 63_340, tool: .claudeCode, folder: "Documents/Development/sample-deck", cpu: 2, memory: 363, ranMinutes: 95, costMinutes: 4, idleMinutes: 31),
        Spec(pid: 58_112, tool: .claudeCode, folder: "Documents/Development/Personal/tinysift", cpu: 2, memory: 952, ranMinutes: 410, costMinutes: 17, idleMinutes: 300),
        Spec(pid: 79_240, tool: .claudeCode, folder: "Documents/Development/sample-app", cpu: 0, memory: 390, ranMinutes: 3_300, costMinutes: 12, idleMinutes: 2_900),
        Spec(pid: 65_120, tool: .claudeCode, folder: ".claude", cpu: 1, memory: 412, ranMinutes: 58, costMinutes: 2, idleMinutes: 14),
        Spec(pid: 66_001, tool: .claudeCode, folder: "Documents/Development/tinysift", cpu: 1, memory: 365, ranMinutes: 141, costMinutes: 3, idleMinutes: 52),
        Spec(pid: 67_777, tool: .codex, folder: "Documents/Development/acme-web", cpu: 0, memory: 410, ranMinutes: 22, costMinutes: 1, idleMinutes: 9),
        Spec(pid: 70_001, tool: .claudeCode, folder: ".claude", cpu: 1, memory: 380, ranMinutes: 205, costMinutes: 8, idleMinutes: 61),
        Spec(pid: 70_002, tool: .claudeCode, folder: ".claude", cpu: 0, memory: 361, ranMinutes: 88, costMinutes: 4, idleMinutes: 70),
        Spec(pid: 70_003, tool: .claudeCode, folder: ".claude", cpu: 2, memory: 372, ranMinutes: 36, costMinutes: 2, idleMinutes: 12),
        Spec(pid: 70_004, tool: .antigravity, folder: "Documents/Development/weather-api", cpu: 1, memory: 402, ranMinutes: 190, costMinutes: 7, idleMinutes: 25),
        Spec(pid: 70_005, tool: .claudeCode, folder: "Documents/Development/sample-deck", cpu: 2, memory: 441, ranMinutes: 260, costMinutes: 10, idleMinutes: 95),
        Spec(pid: 70_006, tool: .claudeCode, folder: "Documents/Development/sample-docs", cpu: 1, memory: 398, ranMinutes: 64, costMinutes: 3, idleMinutes: 38),
        Spec(pid: 70_007, tool: .claudeCode, folder: "Documents/Development/sample-app", cpu: 0, memory: 388, ranMinutes: 720, costMinutes: 15, idleMinutes: 640),
        Spec(pid: 70_008, tool: .claudeCode, folder: "Documents/Development/tinysift", cpu: 3, memory: 420, ranMinutes: 170, costMinutes: 6, idleMinutes: 41),
        Spec(pid: 70_009, tool: .claudeCode, folder: "Documents/Development/notes-app", cpu: 0, memory: 371, ranMinutes: 540, costMinutes: 9, idleMinutes: 500),
        Spec(pid: 70_010, tool: .antigravity, folder: "Documents/Development/tinysift-core", cpu: 2, memory: 409, ranMinutes: 300, costMinutes: 11, idleMinutes: 150),
        Spec(pid: 70_011, tool: .codex, folder: "Documents/Development/media-kit", cpu: 1, memory: 352, ranMinutes: 47, costMinutes: 2, idleMinutes: 22),
    ]

    private var calm: Bool { scene == .agentsBoardCalm || AgentsBoardScene.worktrees(scene) != nil }
    /// The worst case of the mock (`WORST`): names past every column, more ended sessions than the panel lists,
    /// a window at 4% and a reading that failed.
    private var worst: Bool { scene == .agentsBoardWorst }
    private var one: Bool { scene == .agentsBoardOne }
    /// Map cell Agents / Partial: the busiest session's swift-frontend process could not be measured, so its CPU ends in `+`, and so does the warning card's session.
    private var partial: Bool { scene == .agentsBoardPartial }

    /// The sessions the mock has above one core, and for how many minutes; the roots of `many` take the CPU the mock gives them.
    private var streakMinutes: [UInt32: Double] {
        if calm { return [:] }
        return one ? [59_953: 6] : [59_953: 6, 64_410: 9, 62_011: 5]
    }

    /// The panel a scene lays over the page: the warning card's session, or the first repo's sessions (PO3, PO4).
    func panel(_ model: AgentsBoardModel) -> AgentsDetailPanelModel? {
        switch scene {
        case .agentsBoardPanelSession:
            guard let card = model.card else { return nil }
            let session = card.session
            // No branch: the sample's folders do not exist on this Mac, and a scene reads nothing from it.
            return .session(session, ports: card.ports, ended: false, branch: nil, now: Self.now, limit: model.limit(for: session.tool),
                            parent: session.rootProcess.map { AgentsPresentation.parentText($0, parent: parent) }, live: Self.processes(calm: calm, many: many))
        case .agentsBoardPanelRepo:
            return model.sessions.repos.first.map { .repo($0, limit: $0.tools.first.flatMap(model.limit(for:))) }
        default:
            return nil
        }
    }

    /// The row or card the open panel belongs to stays highlighted.
    func open(_ model: AgentsBoardModel) -> AgentsPopover? {
        switch scene {
        case .agentsBoardPanelSession: model.card.map { .session($0.id) }
        case .agentsBoardPanelRepo: model.sessions.repos.first.map { .repo($0.id) }
        default: nil
        }
    }

    func parent(_ pid: UInt32) -> FfiProcessInfo? { Self.processes(calm: calm, many: many).first { $0.pid == pid } }
    private var many: Bool { !calm && !one }

    var inputs: AgentsBoardInputs {
        let sessions = Self.sessions(calm: calm, many: many, worst: worst, partial: partial)
        let streaks = streakMinutes.compactMap { pid, minutes in
            sessions.first { $0.root.pid == pid }.map { OverCoreStreak(subject: .session($0.id, $0.tool), name: $0.label, seconds: minutes * 60) }
        }
        var card = AgentWarningCardHold()
        card.observe(streaks, at: Self.now)
        var inputs = AgentsBoardInputs(
            sessions: sessions, ended: worst ? Self.endedWorst : [Self.ended], limits: Self.tiles(calm: calm, worst: worst), history: calm ? LimitHistory() : Self.history,
            streaks: streaks, card: card, idle: Self.tracker(sessions), ports: Self.ports(sessions), now: Self.now, locale: .autoupdatingCurrent)
        switch scene {
        case .agentsBoardNone:
            inputs.sessions = []
            inputs.ended = []
        case .agentsBoardNoLimits:
            inputs.limits = []
            inputs.history = LimitHistory()
        case .agentsBoardWaiting:
            inputs.sessions = nil
            inputs.limits = [AgentLimitTile(tool: .claudeCode, content: .waiting, removable: true), Self.tiles(calm: false)[1]]
            inputs.history = LimitHistory()
        case .agentsBoardLimitsOff:
            inputs.limits = [AgentLimitTile(tool: .claudeCode, content: .offer(collapsed: false, hidesHints: true)), Self.tiles(calm: false)[1]]
            inputs.history = LimitHistory()
        default: break
        }
        return inputs
    }

    // MARK: Processes

    private static func process(_ pid: UInt32, _ name: String, parent: UInt32, cpu: Float, memory: UInt64, ran: Double, cost: Double, path: String,
                                measured: Bool = true) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent,
                       startTime: UInt64(now.timeIntervalSince1970 - ran * 60), cpuPercent: cpu, cpuMeasured: measured, memoryBytes: memory * mebibyte,
                       executablePath: path, cpuTimeNs: UInt64(cost * nanosecondsPerMinute), refusal: nil)
    }

    /// The root of each session, the processes the two working ones started, and the shell the heaviest one runs in.
    private static func processes(calm: Bool, many: Bool, partial: Bool = false) -> [FfiProcessInfo] {
        let shell = process(59_584, "zsh", parent: 1, cpu: 0, memory: 8, ran: 3_000, cost: 1, path: "/bin/zsh")
        var rows = [shell]
        for spec in specs {
            let command = spec.tool.command
            // The mock's heaviest session at 22% when calm: its processes keep their shares.
            var cpu = spec.pid == 59_953 && calm ? 12 : spec.cpu
            // The `many` case: the Codex session in sample-deck at 138% (its helper has 2 of them) and sample-docs at 104%.
            if many { cpu = [64_410: 136, 62_011: 104][spec.pid] ?? cpu }
            rows.append(process(spec.pid, command, parent: spec.pid == 59_953 ? 59_584 : 1, cpu: cpu, memory: spec.memory, ran: spec.ranMinutes,
                                cost: spec.costMinutes, path: "\(home)/.local/bin/\(command)"))
        }
        let busy = calm
        rows += [
            process(60_110, "node (mcp: playwright)", parent: 59_953, cpu: busy ? 4 : 22, memory: 210, ran: 45, cost: 4, path: "/opt/homebrew/bin/node"),
            process(60_412, "swift-build", parent: 59_953, cpu: busy ? 2 : 12, memory: 160, ran: 40, cost: 3, path: "/usr/bin/swift-build"),
            process(60_488, "swift-frontend", parent: 60_412, cpu: busy ? 4 : 17, memory: 40, ran: 39, cost: 1, path: "/usr/bin/swift-frontend",
                    measured: !partial),
            // The warning card's session has a helper nobody measured too, so its figure ends in `+` (SM1).
            process(64_411, "node (vite dev)", parent: 64_410, cpu: 2, memory: 90, ran: 70, cost: 1, path: "/opt/homebrew/bin/node", measured: !partial),
        ]
        return rows
    }

    private static func sessions(calm: Bool, many: Bool, worst: Bool = false, partial: Bool = false) -> [AgentSession] {
        var directories = Dictionary(uniqueKeysWithValues: specs.map { ($0.pid, "\(home)/\($0.folder)") })
        if worst {
            // The card's session and one idle repo take names no column holds.
            directories[59_953] = "\(home)/Documents/Development/an-extremely-long-project-name-that-runs-past-every-column-of-this-window"
            directories[70_009] = "\(home)/Documents/Development/another-very-long-repository-name-with-no-spaces-at-all-in-it"
        }
        return AgentSessions.make(processes(calm: calm, many: many, partial: partial), workingDirectories: directories)
    }

    private static func ports(_ sessions: [AgentSession]) -> [ProcessIdentity: [UInt16]] {
        var result: [ProcessIdentity: [UInt16]] = [:]
        for session in sessions {
            if session.root.pid == 59_953, let node = session.members.first(where: { $0.pid == 60_110 }) { result[node.identity] = [3_001, 52_993] }
            if session.root.pid == 64_410, let node = session.members.first(where: { $0.pid == 64_411 }) { result[node.identity] = [5_173] }
        }
        return result
    }

    private static func tracker(_ sessions: [AgentSession]) -> AgentIdleTracker {
        var spans: [String: AgentIdleTracker.Span] = [:]
        for spec in specs {
            guard let minutes = spec.idleMinutes, let session = sessions.first(where: { $0.root.pid == spec.pid }) else { continue }
            spans[session.id] = AgentIdleTracker.Span(since: now.addingTimeInterval(-minutes * 60), exact: true)
        }
        return AgentIdleTracker(idle: spans)
    }

    private static let ended = EndedSession(id: "claudeCode:68210:0", label: "sample-board", tool: .claudeCode, folder: "sample-board",
                                            startedAt: now.addingTimeInterval(-25 * 60), endedAt: now.addingTimeInterval(-7 * 60), lastCostSeconds: 24)

    // MARK: Limits

    private static func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute)) ?? now
    }

    private static func window(_ label: String, left: Double, resets: Date) -> AgentLimitWindow {
        var window = AgentLimitWindow(label: label, percentLeft: left, resetsIn: AgentLimitWindow.resetText(resets.timeIntervalSince(now)))
        window.resetsAt = resets
        return window
    }

    /// The Claude 5-hour window is at 7% left in the busy states and at 62% in the calm one, as the mock has it.
    private static func tiles(calm: Bool, worst: Bool = false) -> [AgentLimitTile] {
        if worst {
            // 4% left, a Codex reading nobody can read, and a note under Claude's tile: every state a limit card has.
            var claude = AgentLimitTile(tool: .claudeCode, windows: [window("5-hour", left: 4, resets: at(7, 14, 30)), window("Weekly", left: 59, resets: at(9, 9, 0))])
            claude.removable = true
            claude.note = "Claude Code's settings.json could not be written: permission denied. Nothing was changed."
            return [claude, AgentLimitTile(tool: .codex, content: .unavailable), AgentLimitTile(tool: .openCode, content: .waiting)]
        }
        return [AgentLimitTile(tool: .claudeCode, windows: [window("5-hour", left: calm ? 62 : 7, resets: at(7, 14, 30)), window("Weekly", left: 59, resets: at(9, 9, 0))]),
                AgentLimitTile(tool: .codex, windows: [window("5-hour", left: 96, resets: at(7, 14, 40)), window("Weekly", left: 82, resets: at(12, 21, 0))])]
    }

    /// Eight sessions that ended in the last hour, the longest name no row holds: the panel lists six and counts two more.
    private static var endedWorst: [EndedSession] {
        (0..<8).map { index in
            let name = index == 0 ? "a-session-folder-with-a-name-longer-than-the-list-has-room-for" : "sample-board-\(index)"
            return EndedSession(id: "claudeCode:\(68_210 + index):0", label: name, tool: index.isMultiple(of: 2) ? .claudeCode : .codex, folder: name,
                                startedAt: now.addingTimeInterval(-Double(25 + index * 7) * 60), endedAt: now.addingTimeInterval(-Double(7 + index * 6) * 60),
                                lastCostSeconds: 24)
        }
    }

    /// Two readings an hour apart, 40.5% then 93% used: at 52.5% an hour the window runs out at 14:10, before it resets at 14:30.
    private static var history: LimitHistory {
        var history = LimitHistory()
        for (age, used) in [(3_600.0, 40.5), (0.0, 93.0)] {
            history.record(AgentLimitReading(tool: .claudeCode, windows: [.init(minutes: 300, usedPercent: used, resetsAt: at(7, 14, 30))],
                                             readAt: now.addingTimeInterval(-age)))
        }
        return history
    }
}
#endif
