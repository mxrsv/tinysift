#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The agent session popover at its worst (track C item 5; D127, D133), on an invented session: nothing reads this Mac and nothing quits. A
/// render, not the running app. `board-session-popover-worst`: the popover alone, a long folder and branch, long process names, a CPU
/// figure that is a floor, six ports, fourteen processes, and Quit… held by another action, which says why.
/// `agents-sheet-session-popover` (in `AgentsSheetSnapshot`): the Agents sheet with the popover under a session line, where it opens (D261).
extension Main {
    static let boardSessionPopoverScenes: Set<SnapshotScene> = [.boardSessionPopoverWorst]

    @MainActor static func renderBoardSessionPopover(_ scene: SnapshotScene, to url: URL) async throws {
        try await render(BoardSessionPopoverView(model: SessionPopoverFixture.worst())
                            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Look.Board.window),
                         size: NSSize(width: BoardLayout.Popover.width + 2 * BoardLayout.stripGap, height: SessionPopoverFixture.room), to: url)
        print("Rendered \(scene.rawValue) on an invented session to \(url.path)")
    }
}

/// Invented agent sessions for the popover's scenes, through the app's own derivations: `AgentSessions.make` groups the rows,
/// `AgentsDetailPanelModel.session` reads Ran, Cost, PID, Parent and Ports, `BoardSessionPopover.make` picks the top five.
@MainActor enum SessionPopoverFixture {
    /// The height the popover needs in a scene's window.
    static let room: CGFloat = 520
    static let now = Date(timeIntervalSince1970: 1_797_000_000)

    /// One process of a fixture. `cpu` nil is unmeasured; `start` is seconds before `now`.
    static func process(_ pid: UInt32, _ name: String, parent: UInt32, cpu: Float?, memoryMB: UInt64, start: Double, cpuMinutes: Double) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(now.timeIntervalSince1970 - start),
                       cpuPercent: cpu ?? 0, cpuMeasured: cpu != nil, memoryBytes: memoryMB << 20, executablePath: "/usr/local/bin/\(name)",
                       cpuTimeNs: UInt64(cpuMinutes * 60_000_000_000), refusal: nil)
    }

    /// A Claude Code session started 1h 12m ago from a shell, in a long folder, with long names, one process unmeasured and fourteen processes.
    static func worst() -> BoardSessionPopover {
        var rows = [process(900, "zsh", parent: 1, cpu: 0, memoryMB: 4, start: 90_000, cpuMinutes: 0.1),
                    process(4242, "claude", parent: 900, cpu: 96, memoryMB: 520, start: 4320, cpuMinutes: 31)]
        for index in 0..<13 {
            let cpu: Float? = index == 0 ? nil : Float(90 - 6 * index)
            rows.append(process(4300 + UInt32(index), "com.example.language-server-helper-with-a-long-name-\(index)", parent: 4242,
                                cpu: cpu, memoryMB: 240, start: 4000, cpuMinutes: 4))
        }
        let sessions = AgentSessions.make(rows, workingDirectories: [4242: "/Users/me/dev/an-agent-project-with-a-very-long-folder-name"])
        guard let session = sessions.first else { fatalError("the fixture's claude row starts a session") }
        return popover(session, rows: rows, ports: [3000, 5173, 8080, 9229, 24678, 61234],
                       branch: "feature/an-agent-branch-name-that-goes-on-and-on", label: nil, held: ActionCopy.busy.text)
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
