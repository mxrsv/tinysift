#if TINY_SNAPSHOTS
import SwiftUI
import TinyEngine

extension Main {
    static let agentsTabScenes: Set<SnapshotScene> = [
        .agentsTab, .agentsTabEmpty, .agentsTabOff, .agentsTabWaiting, .agentsTabOffer, .agentsTabLimit, .agentsTabUnavailable, .agentsTabWorst,
    ]

    @MainActor static func renderAgentsTab(_ scene: SnapshotScene, to url: URL) async throws {
        let model = AgentsTabModel(tabInputs(scene))
        let inline: BoardTileContent? = switch scene {
        case .agentsTabOffer, .agentsTabLimit, .agentsTabUnavailable: model.tiles.dropFirst().first
        default: nil
        }
        let reference = scene == .agentsTab
        let view = VStack(spacing: 0) {
            BoardTopBar(chip: nil, searchable: true, openChip: {}, openSearch: {}, openSettings: {}, tab: .agents, scanning: scene == .agentsTabWorst)
            BoardScroll(inlinePopover: inline?.limit.map { AnyView(AgentsLimitPopover(limit: $0)) }) { width, _ in
                AgentsTabView(model: model, width: width, collapsed: .constant(reference ? ["/dev/kyant.dev", "/dev/landing"] : []), inline: inline?.id)
            }
        }
        .background(Theme.Look.Board.window)
        .ignoresSafeArea(.container, edges: .top)
        .environment(\.colorScheme, .dark)
        let size = scene == .agentsTabWorst ? NSSize(width: 1024, height: 1200) : NSSize(width: 1440, height: 1024)
        try await renderInTitledWindow(view, size: size, to: url)
    }

    /// The approved tab's five sessions, measured together. The worst case adds a long name, a low limit and more than six ended.
    private static func tabInputs(_ scene: SnapshotScene) -> AgentsBoardInputs {
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 13)) ?? Date()
        let worst = scene == .agentsTabWorst
        let repo = worst ? String(repeating: "a-very-long-folder-name-", count: 6) : "tinysift"
        let specs: [(UInt32, String, String, Float, UInt64)] = [
            (11, "claude", repo, 110, 820), (12, "codex", repo, 0, 310),
            (13, "codex", "kyant.dev", 0, 810), (14, "claude", "kyant.dev", 0, 810), (15, "codex", "landing", 60, 540),
        ]
        let rows = specs.map { pid, name, _, cpu, memory in
            FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: 1, startTime: UInt64(pid),
                           cpuPercent: cpu, cpuMeasured: true, memoryBytes: memory << 20, executablePath: "/bin/\(name)", cpuTimeNs: nil, refusal: nil)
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
                             readingAge: worst || scene == .agentsTabLimit ? 840 : 0, at: now)
        }
        let claude = AgentLimitTile(tool: .claudeCode, content: .windows([window(300, left, 9000), window(10080, 72, 158400)]), removable: true)
        let codex = AgentLimitTile(tool: .codex, windows: [window(300, 87, 7800), window(10080, 64, 414000)])
        var inputs = AgentsBoardInputs(sessions: live, ended: ended, limits: [claude, codex], history: history, streaks: hot,
                                       idle: AgentIdleTracker(idle: Dictionary(uniqueKeysWithValues: idle)),
                                       heldOrder: AgentsHeldOrder(repos: ["/dev/\(repo)", "/dev/kyant.dev", "/dev/landing"]), now: now)
        switch scene {
        case .agentsTabOff: return AgentsBoardInputs(sessions: nil, tools: [])
        case .agentsTabEmpty: return AgentsBoardInputs(sessions: [])
        case .agentsTabWaiting: return AgentsBoardInputs(sessions: nil, limits: [.init(tool: .claudeCode, content: .waiting, removable: true)])
        case .agentsTabOffer: inputs.limits = [.init(tool: .claudeCode, content: .offer(collapsed: false, hidesHints: true)), codex]
        case .agentsTabUnavailable: inputs.limits = [.init(tool: .codex, content: .unavailable)]
        default: break
        }
        return inputs
    }
}
#endif
