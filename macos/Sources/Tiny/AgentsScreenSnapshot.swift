#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Scenes for the Agents screen (plan T7), at the narrowest the window allows, on the approved mock's sample data. Nothing reads the Mac.
extension Main {
    static let agentsScreenScenes: Set<SnapshotScene> = [.agentsLimits, .agentsSessions, .agentsEnded, .agentsEndedLimits, .agentsNone, .agentsWaiting, .agentsLimitStates, .agentsNoLimits]

    @MainActor static func renderAgentsScreen(_ scene: SnapshotScene, to url: URL) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-agents-scene-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: directory))
        let size = NSSize(width: ProcessesView.minimumWidth - AppState.defaultSidebarWidth, height: ProcessesView.minimumHeight)
        try await render(AgentsScene(scene: scene, actions: actions).padding(Theme.Space.s6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Look.page),
                         size: size, to: url)
    }
}

private enum AgentsFixture {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let gigabyte = 1_073_741_824.0

    private static func row(_ pid: UInt32, _ name: String, parent: UInt32, ranMinutes: Double, cpu: Float, gigabytes: Double, path: String) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: nil, isCurrentUser: true, parentPid: parent,
                       startTime: UInt64(now.timeIntervalSince1970 - ranMinutes * 60), cpuPercent: cpu, cpuMeasured: true,
                       memoryBytes: UInt64(gigabytes * gigabyte), executablePath: path, refusal: nil)
    }

    private static let shell = FfiProcessInfo(pid: 48_190, name: "zsh", user: nil, isCurrentUser: true, parentPid: 1, startTime: 1, cpuPercent: 0, cpuMeasured: true,
                                              memoryBytes: 1, executablePath: "/bin/zsh", refusal: nil)

    private static let home = NSHomeDirectory()
    private static let rows = [
        shell,
        row(48_213, "claude", parent: 48_190, ranMinutes: 134, cpu: 62, gigabytes: 1.3, path: "\(home)/.local/bin/claude"),
        row(48_240, "node", parent: 48_213, ranMinutes: 130, cpu: 21, gigabytes: 0.6, path: "/opt/homebrew/bin/node"),
        row(48_391, "rg", parent: 48_213, ranMinutes: 2, cpu: 15, gigabytes: 0.3, path: "/opt/homebrew/bin/rg"),
        row(49_102, "claude", parent: 48_190, ranMinutes: 42, cpu: 31, gigabytes: 0.7, path: "\(home)/.local/bin/claude"),
        row(49_120, "node", parent: 49_102, ranMinutes: 41, cpu: 13, gigabytes: 0.2, path: "/opt/homebrew/bin/node"),
        row(51_102, "codex", parent: 48_190, ranMinutes: 66, cpu: 52, gigabytes: 1.0, path: "/opt/homebrew/bin/codex"),
        row(51_177, "cargo", parent: 51_102, ranMinutes: 4, cpu: 16, gigabytes: 0.4, path: "\(home)/.cargo/bin/cargo")
    ]
    private static let folders: [UInt32: String] = [48_213: "\(home)/dev/tinysift", 49_102: "\(home)/dev/sample-api", 51_102: "\(home)/dev/tinysift-core"]

    static var sessions: [AgentSession] { AgentSessions.make(rows, workingDirectories: folders) }

    /// The same Mac with `sample-api` gone.
    static var afterOneEnded: [AgentSession] {
        AgentSessions.make(rows.filter { ![49_102, 49_120].contains($0.pid) }, workingDirectories: folders)
    }

    static func parent(_ pid: UInt32) -> FfiProcessInfo? { rows.first { $0.pid == pid } }
    static let ports: [ProcessIdentity: [UInt16]] = [rows[2].identity: [4317]]
}

private struct AgentsScene: View {
    let scene: Main.SnapshotScene
    let actions: ActionState
    private var isLimitsTab: Bool { [.agentsLimits, .agentsEndedLimits, .agentsNone, .agentsWaiting, .agentsLimitStates, .agentsNoLimits].contains(scene) }
    private var ends: Bool { [.agentsEnded, .agentsEndedLimits].contains(scene) }

    private var sessions: [AgentSession]? {
        switch scene {
        case .agentsNone: []
        case .agentsWaiting: nil
        case .agentsEnded, .agentsEndedLimits: AgentsFixture.afterOneEnded
        default: AgentsFixture.sessions
        }
    }

    private var limits: [AgentLimitTile] {
        switch scene {
        case .agentsNoLimits: []
        case .agentsLimitStates:
            [AgentLimitTile(tool: .claudeCode, windows: [AgentLimitWindow(label: "5-hour", percentLeft: 62, resetsIn: "1h 40m", age: "14m ago"),
                                                         AgentLimitWindow(label: "Weekly", percentLeft: 95, resetsIn: "5d 3h", age: "14m ago")]),
             AgentLimitTile(tool: .codex, outcome: .unrecognised, at: AgentsFixture.now)].compactMap { $0 }
        default: isLimitsTab ? StatsBlocksFixture.limits : []
        }
    }

    /// The model as a page reaches it: one sample, the choice, then the sample the scene shows.
    private var startingModel: AgentsPageModel {
        var model = AgentsPageModel()
        model.observe(AgentsFixture.sessions, at: AgentsFixture.now - 180)
        if ends, let session = AgentsFixture.sessions.first(where: { $0.root.pid == 49_102 }) {
            model.select(session: session.id, in: AgentsFixture.sessions, at: AgentsFixture.now - 180)
        }
        if sessions?.isEmpty != true { model.observe(sessions, at: AgentsFixture.now) }
        return sessions?.isEmpty == true ? AgentsPageModel() : model
    }

    var body: some View {
        AgentsPage(tab: .constant(isLimitsTab ? .limits : .sessions), model: .constant(startingModel), sessions: sessions,
                   limits: limits, actions: actions, now: AgentsFixture.now,
                   ports: AgentsFixture.ports, parent: AgentsFixture.parent)
    }
}
#endif
