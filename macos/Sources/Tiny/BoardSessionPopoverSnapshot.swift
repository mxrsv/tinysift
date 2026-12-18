#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The agent session popover's scenes (track C item 5; D127, D133), on invented sessions: nothing reads this Mac and nothing quits. Each
/// is a render, not the running app, drawn in place since an in-process render draws no popover window. `board-session-popover`: the
/// busy board with the busiest session tile's popover open, a working Claude Code session on a branch with seven processes, two ports,
/// one row under the pointer. `board-session-popover-worst`: the worst board at the minimum width, a long folder and branch, long process
/// names, a CPU figure that is a floor, six ports, fourteen processes, and Quit… held by another action, which says why.
/// `agents-sheet-session-popover` (in `AgentsSheetSnapshot`): the Agents sheet with the popover under a session line.
extension Main {
    static let boardSessionPopoverScenes: Set<SnapshotScene> = [.boardSessionPopover, .boardSessionPopoverWorst]

    @MainActor static func renderBoardSessionPopover(_ scene: SnapshotScene, to url: URL) async throws {
        let worst = scene == .boardSessionPopoverWorst
        let fixture = SessionPopoverFixture.board(worst: worst)
        var content = worst ? BoardFixture.worst() : BoardFixture.busy()
        // The tile reads the session the popover reads: one measurement (the busy board's first session, `tinysift` at 1.3 cores).
        let others = worst ? [] : BoardFixture.sessions.dropFirst()
        let tile = BoardAgents.Session(id: fixture.session.id, tool: fixture.session.tool, label: fixture.session.label,
                                       cpu: fixture.session.usage.cpuPercent)
        content.agents = BoardAgents(limits: worst ? [BoardAgents.Limit(tool: .codex, window: nil, percentLeft: 0, share: 0)] : BoardFixture.limits,
                                     sessions: [tile] + others)
        content.shown = BoardShownPopover(tile: "session-\(fixture.session.id)", content: .session(fixture.model),
                                          pointedRow: worst ? nil : fixture.model.rows.dropFirst().first?.id)
        let listed = NavigationSections.listed
        let hug = BoardLayout.defaultWindow(listed: listed)
        // The window leaves room under AGENTS, the last strip, for the popover macOS would draw in its own window.
        let size = worst ? NSSize(width: WindowLayout.minimumWidth, height: BoardLayout.height(rows: 5) + SessionPopoverFixture.room)
            : NSSize(width: hug.width, height: hug.height + SessionPopoverFixture.room)
        try await renderInTitledWindow(BoardView(content: content, openSearch: {}, openSettings: {})
                                            .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
                                       size: size, to: url)
        print("Rendered \(scene.rawValue) on invented sessions to \(url.path)")
    }
}

/// Invented agent sessions for the popover's scenes, through the app's own derivations: `AgentSessions.make` groups the rows,
/// `AgentsDetailPanelModel.session` reads Ran, Cost, PID, Parent and Ports, `BoardSessionPopover.make` picks the top five.
@MainActor enum SessionPopoverFixture {
    /// What the popover needs below the AGENTS strip in a scene's window.
    static let room: CGFloat = 520
    static let now = Date(timeIntervalSince1970: 1_797_000_000)

    /// One process of a fixture. `cpu` nil is unmeasured; `start` is seconds before `now`.
    static func process(_ pid: UInt32, _ name: String, parent: UInt32, cpu: Float?, memoryMB: UInt64, start: Double, cpuMinutes: Double) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(now.timeIntervalSince1970 - start),
                       cpuPercent: cpu ?? 0, cpuMeasured: cpu != nil, memoryBytes: memoryMB << 20, executablePath: "/usr/local/bin/\(name)",
                       cpuTimeNs: UInt64(cpuMinutes * 60_000_000_000), refusal: nil)
    }

    /// A Claude Code session at 1.3 cores in `tinysift`, started 1h 12m ago from a shell, with seven processes; the worst one has a long
    /// folder, long names, one process unmeasured and fourteen processes.
    static func board(worst: Bool) -> (session: AgentSession, model: BoardSessionPopover) {
        let folder = worst ? "an-agent-project-with-a-very-long-folder-name" : "tinysift"
        let shell = process(900, "zsh", parent: 1, cpu: 0, memoryMB: 4, start: 90_000, cpuMinutes: 0.1)
        var rows = [shell, process(4242, "claude", parent: 900, cpu: 96, memoryMB: 520, start: 4320, cpuMinutes: 31)]
        if worst {
            for index in 0..<13 {
                let cpu: Float? = index == 0 ? nil : Float(90 - 6 * index)
                rows.append(process(4300 + UInt32(index), "com.example.language-server-helper-with-a-long-name-\(index)", parent: 4242,
                                    cpu: cpu, memoryMB: 240, start: 4000, cpuMinutes: 4))
            }
        } else {
            rows += [process(4250, "node", parent: 4242, cpu: 22, memoryMB: 180, start: 4200, cpuMinutes: 5),
                     process(4251, "npm", parent: 4250, cpu: 6, memoryMB: 60, start: 4100, cpuMinutes: 1),
                     process(4252, "vite", parent: 4251, cpu: 4, memoryMB: 90, start: 4090, cpuMinutes: 0.6),
                     process(4253, "esbuild", parent: 4252, cpu: 2, memoryMB: 30, start: 4080, cpuMinutes: 0.3),
                     process(4260, "git", parent: 4242, cpu: 0, memoryMB: 8, start: 30, cpuMinutes: 0),
                     process(4261, "zsh", parent: 4242, cpu: 0, memoryMB: 4, start: 600, cpuMinutes: 0)]
        }
        let sessions = AgentSessions.make(rows, workingDirectories: [4242: "/Users/me/dev/\(folder)"])
        guard let session = sessions.first else { fatalError("the fixture's claude row starts a session") }
        let ports: [UInt16] = worst ? [3000, 5173, 8080, 9229, 24678, 61234] : [3000, 5173]
        let branch = worst ? "feature/an-agent-branch-name-that-goes-on-and-on" : "feature/session-popover"
        let model = popover(session, rows: rows, ports: ports, branch: branch, label: nil, held: worst ? ActionCopy.busy.text : nil)
        return (session, model)
    }

    /// The popover of `session` among `rows`, as `BoardSessionPopoverHost` builds it from the window's state.
    static func popover(_ session: AgentSession, rows: [FfiProcessInfo], ports: [UInt16], branch: String?, label: String?, held: String?,
                        board: AgentsBoardModel? = nil, at now: Date = now) -> BoardSessionPopover {
        let parent = session.rootProcess.map { root in AgentsPresentation.parentText(root, parent: { pid in rows.first { $0.pid == pid } }) }
        let panel = AgentsDetailPanelModel.session(session, ports: ports, ended: false, branch: branch, now: now, limit: nil, parent: parent, live: rows)
        let board = board ?? AgentsBoardModel(AgentsBoardInputs(sessions: [session], now: now))
        return .make(panel: panel, session: session, live: rows, line: BoardSessionPopover.line(in: board, session: session), label: label, held: held)
    }
}
#endif
