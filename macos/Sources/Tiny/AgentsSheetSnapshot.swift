#if TINY_SNAPSHOTS
import SwiftUI
import TinyEngine

extension Main {
    static let agentsSheetScenes: Set<SnapshotScene> = [
        .agentsSheet, .agentsSheetEmpty, .agentsSheetOff, .agentsSheetWaiting, .agentsSheetOffer, .agentsSheetLimit, .agentsSheetUnavailable, .agentsSheetWorst,
        .agentsSheetSessionPopover, .agentsSheetLeftBehind,
    ]

    /// The sheet over the `board` scene's board, on invented sessions and limits: nothing reads this Mac and nothing is ended. A render,
    /// not the running app. `agents-sheet-worst` is the minimum window with a long repo name, a low limit and more than six ended.
    /// `agents-sheet-session-popover`: the working `tinysift` session's popover open under its line (D127, D133), the session started
    /// 1h 12m ago with four processes; the window is taller so the popover's foot shows. `agents-sheet-left-behind`: a dev server, a test
    /// browser and a Python server whose sessions ended, the first as under the pointer.
    @MainActor static func renderAgentsSheet(_ scene: SnapshotScene, to url: URL) async throws {
        let inputs = sheetInputs(scene)
        let model = AgentsSheetModel(inputs)
        let inline: BoardTileContent? = switch scene {
        case .agentsSheetOffer, .agentsSheetLimit, .agentsSheetUnavailable: model.limitTiles.first
        default: nil
        }
        let reference = scene == .agentsSheet
        let hug = BoardLayout.defaultWindow
        let size = scene == .agentsSheetWorst ? NSSize(width: WindowLayout.minimumWidth, height: BoardLayout.height(rows: 4))
            : NSSize(width: hug.width, height: hug.height + (scene == .agentsSheetSessionPopover ? SessionPopoverFixture.room : 0))
        let session = sessionPopover(scene, inputs: inputs)
        let sheet = VStack(spacing: 0) {
            AgentsSheetHeader(caption: model.caption, close: {})
            BoardScroll(inlinePopover: inline?.limit.map { AnyView(AgentsLimitPopover(limit: $0)) }
                ?? session.map { AnyView(BoardSessionPopoverView(model: $0.model)) }, padding: BoardLayout.sheetInset) { width, _ in
                AgentsSheetView(model: model, width: width, collapsed: .constant(reference ? ["/dev/kyant.dev", "/dev/landing"] : []), inline: inline?.id,
                                sessionPopover: session == nil ? nil : { _, _, _ in AnyView(EmptyView()) }, inlineSession: session?.id,
                                inlineLeft: scene == .agentsSheetLeftBehind ? model.left?.rows.first?.id : nil)
            }
        }
        try await renderInTitledWindow(
            BoardView(content: BoardFixture.busy(), openSearch: {})
                .overlay { BoardSheetFrame(close: {}) { sheet } }
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
            size: size, to: url, pageScrolls: true)
        print("Rendered \(scene.rawValue) to \(url.path)")
    }

    /// The popover of the `tinysift` session in `agents-sheet-session-popover`, built as the window builds it; nil in the other scenes.
    @MainActor private static func sessionPopover(_ scene: SnapshotScene, inputs: AgentsBoardInputs) -> (id: String, model: BoardSessionPopover)? {
        guard scene == .agentsSheetSessionPopover, let live = inputs.sessions, let session = live.first(where: { $0.root.pid == 11 }) else { return nil }
        let rows = live.flatMap(\.members)
        let repo = AgentsBoardModel(inputs).sessions.repos.first { row in row.sessions.contains { $0.id == session.id } }
        let labels = AgentsSheetModel.labels(repo?.sessions ?? [session])
        let model = SessionPopoverFixture.popover(session, rows: rows, ports: [3000], branch: "main", label: labels[session.id], held: nil,
                                                  board: AgentsBoardModel(inputs), at: inputs.now)
        return (session.id, model)
    }

    /// The approved tab's five sessions, measured together. The worst case adds a long name, a low limit and more than six ended.
    private static func sheetInputs(_ scene: SnapshotScene) -> AgentsBoardInputs {
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 13)) ?? Date()
        let worst = scene == .agentsSheetWorst
        let repo = worst ? String(repeating: "a-very-long-folder-name-", count: 6) : "tinysift"
        let specs: [(UInt32, String, String, Float, UInt64)] = [
            (11, "claude", repo, 110, 820), (12, "codex", repo, 0, 310),
            (13, "codex", "kyant.dev", 0, 810), (14, "claude", "kyant.dev", 0, 810), (15, "codex", "landing", 60, 540),
        ]
        var rows = specs.map { pid, name, _, cpu, memory in
            FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: 1, startTime: UInt64(pid),
                           cpuPercent: cpu, cpuMeasured: true, memoryBytes: memory << 20, executablePath: "/bin/\(name)", cpuTimeNs: nil, refusal: nil)
        }
        if scene == .agentsSheetSessionPopover {
            // The popover's session: started 1h 12m before the sheet's clock, with three children; its line sums them (110% of one core).
            let start = now.timeIntervalSince1970 - 4320
            rows = rows.map { row in
                guard row.pid == 11 else { return row }
                return FfiProcessInfo(pid: 11, name: "claude", user: "me", isCurrentUser: true, parentPid: 1, startTime: UInt64(start), cpuPercent: 80,
                                      cpuMeasured: true, memoryBytes: 600 << 20, executablePath: "/bin/claude", cpuTimeNs: 26 * 60_000_000_000, refusal: nil)
            }
            rows += [(21, "node", 18, 140), (22, "vitest", 10, 60), (23, "git", 2, 20)].map { pid, name, cpu, memory in
                FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: 11, startTime: UInt64(start + 60), cpuPercent: cpu,
                               cpuMeasured: true, memoryBytes: memory << 20, executablePath: "/bin/\(name)", cpuTimeNs: 2 * 60_000_000_000, refusal: nil)
            }
        }
        let live = AgentSessions.make(rows, workingDirectories: Dictionary(uniqueKeysWithValues: specs.map { ($0.0, "/dev/\($0.2)") }))
        let idle = live.filter { !AgentWork.isBusy($0) }.map { session in
            (session.id, AgentIdleTracker.Span(since: now.addingTimeInterval(session.root.pid == 12 ? -2520 : -3900), exact: true))
        }
        let hot = live.filter { $0.root.pid == 11 }.map { OverCoreStreak(subject: .session($0.id, $0.tool), name: $0.label, seconds: 360) }
        let ended = (0..<(worst ? 10 : 2)).map { index in
            EndedSession(id: "ended-\(index)", label: index == 0 ? "notes" : worst ? repo : "dotfiles", tool: .codex, folder: nil,
                         startedAt: now.addingTimeInterval(-10000), endedAt: now.addingTimeInterval(-720 * Double(index)), lastCostSeconds: nil)
        }
        let left = worst ? 10.0 : 41.0
        let reset = now.addingTimeInterval(9000)
        var history = LimitHistory()
        for (age, used) in [(3600.0, 100 - left * 2.2), (0.0, 100 - left)] {
            history.record(AgentLimitReading(tool: .claudeCode, windows: [.init(minutes: 300, usedPercent: used, resetsAt: reset)],
                                             readAt: now.addingTimeInterval(-age)))
        }
        func window(_ minutes: Int, _ left: Double, _ seconds: Double) -> AgentLimitWindow {
            AgentLimitWindow(.init(minutes: minutes, usedPercent: 100 - left, resetsAt: now.addingTimeInterval(seconds)),
                             readingAge: worst || scene == .agentsSheetLimit ? 840 : 0, at: now)
        }
        let claude = AgentLimitTile(tool: .claudeCode, content: .windows([window(300, left, 9000), window(10080, 72, 158400)]), removable: true)
        let codex = AgentLimitTile(tool: .codex, windows: [window(300, 87, 7800), window(10080, 64, 414000)])
        var inputs = AgentsBoardInputs(sessions: live, ended: ended, limits: [claude, codex], history: history, streaks: hot,
                                       idle: AgentIdleTracker(idle: Dictionary(uniqueKeysWithValues: idle)),
                                       heldOrder: AgentsHeldOrder(repos: ["/dev/\(repo)", "/dev/kyant.dev", "/dev/landing"]), now: now)
        switch scene {
        case .agentsSheetOff: return AgentsBoardInputs(sessions: nil, tools: [])
        case .agentsSheetEmpty: return AgentsBoardInputs(sessions: [])
        case .agentsSheetWaiting: return AgentsBoardInputs(sessions: nil, limits: [.init(tool: .claudeCode, content: .waiting, removable: true)])
        case .agentsSheetOffer: inputs.limits = [.init(tool: .claudeCode, content: .offer(collapsed: false, hidesHints: true)), codex]
        case .agentsSheetLeftBehind: inputs.left = leftBehind(now)
        case .agentsSheetUnavailable: inputs.limits = [.init(tool: .codex, content: .unavailable)]
        default: break
        }
        return inputs
    }

    /// The approved picture's three, through the app's own finder.
    private static func leftBehind(_ now: Date) -> LeftBehindModel {
        let specs: [(pid: UInt32, name: String, task: String?, tool: AgentTool, folder: String, ago: Double, memory: UInt64, port: UInt16?)] = [
            (71, "node", "next dev", .claudeCode, "landing", 7500, 812, 3000),
            (72, "Google Chrome for Testing", nil, .codex, "tinysift", 2400, 640, nil),
            (73, "python3.13", "http.server", .claudeCode, "notes", 90000, 38, 8000),
        ]
        let rows = specs.map {
            FfiProcessInfo(pid: $0.pid, name: $0.name, user: "me", isCurrentUser: true, parentPid: 1, startTime: UInt64($0.pid), cpuPercent: 0, cpuMeasured: true,
                           memoryBytes: $0.memory << 20, executablePath: "/opt/\($0.name)", cpuTimeNs: nil, refusal: nil)
        }
        let seen = specs.map { spec in
            let ended = now.addingTimeInterval(-spec.ago)
            return (ProcessIdentity(pid: spec.pid, startTime: UInt64(spec.pid)),
                    LeftBehindTracker.Seen(session: .init(id: "left-\(spec.pid)", tool: spec.tool, folder: spec.folder), endedAt: ended, missedAt: ended))
        }
        let tasks = specs.map { spec in
            (ProcessIdentity(pid: spec.pid, startTime: UInt64(spec.pid)),
             FfiProcessTask(pid: spec.pid, startTime: UInt64(spec.pid), name: spec.task, isRunner: false, isAutomatedBrowser: spec.pid == 72))
        }
        let ports = specs.compactMap { spec in spec.port.map { (ProcessIdentity(pid: spec.pid, startTime: UInt64(spec.pid)), [$0]) } }
        let known = Dictionary(uniqueKeysWithValues: tasks)
        return LeftBehindModel(LeftBehindFinder.trees(Dictionary(uniqueKeysWithValues: seen), rows: rows, sessions: [], tasks: known), tasks: known,
                               ports: Dictionary(uniqueKeysWithValues: ports), now: now)
    }
}
#endif
