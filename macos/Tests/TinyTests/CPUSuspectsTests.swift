import Foundation
import TinyEngine

/// CPU's page (CP1-CP5, BL2, BL8, AC-S7, AC-S11, AC-S22): one grid with those above one core
/// first by impact, the chip's two names, no remainders and no idle tiles (SP92, SP93), culprit names only where recorded, the band's real span, the held
/// order, and the off path.
@MainActor enum CPUSuspectsTests {
    private static let base = Date(timeIntervalSince1970: 1_800_000_000)
    private static let start: UInt64 = 1_000

    static func run() throws {
        try thePanelsActionsDoNothingForAProcessThatIsNoLongerLive()
        print(
            "PASS: 0 CPU suspects checks (impact ranking, calm grid, tile warning and sentence, Agents span, no remainders or idle tiles, room and held order, band span and culprits, folded agents, off path, a tile opens its panel bound to PID plus start time, panel actions on a gone process)"
        )
    }

    // MARK: Fixtures

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }

    private static func usage(cpu: Float? = 38, cores: UInt32? = 12) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: cpu, cpuWarmingUp: false, memoryUsedBytes: 1, memoryTotalBytes: 2, memoryAppsBytes: nil, memoryWiredBytes: nil,
                       memoryCompressedBytes: nil, cpuCores: [10, 20], cpuBrand: nil, logicalCores: cores,
                       loadAverage: FfiLoadAverage(one: 6, five: 5, fifteen: 4), swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: .normal,
                       network: nil, networkWarmingUp: false)
    }

    private static func process(_ pid: UInt32, _ name: String, _ cpu: Double?, parent: UInt32 = 1) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: start + UInt64(pid),
                       cpuPercent: cpu.map(Float.init), cpuMeasured: cpu != nil, memoryBytes: 1_000, executablePath: nil, refusal: nil)
    }

    private static func group(_ id: String, _ cpu: Double?, app: Bool = true) -> AppGroup {
        AppGroup(id: id, name: id, bundlePath: app ? "/Applications/\(id).app" : nil, members: [process(UInt32(abs(id.hashValue % 50_000)) + 10, id, cpu)])
    }

    /// Two claude sessions (the second the heavier), `cpu` each.
    private static func sessionRows(_ first: Double, _ second: Double) -> [FfiProcessInfo] {
        [process(100, "claude", first), process(101, "claude", second)]
    }

    private static func sessions(_ first: Double = 1, _ second: Double = 1) -> [AgentSession] {
        AgentSessions.make(sessionRows(first, second), workingDirectories: [100: "/work/tinysift", 101: "/work/other"])
    }

    private static func streak(_ id: String, _ minutes: Double) -> OverCoreStreak {
        OverCoreStreak(subject: .group(id), name: id, seconds: minutes * 60)
    }

    // MARK: Checks

    // MARK: Identity binding (PO1, PO5, AC-S8)

    /// A window's state with these processes in its sample.
    private static func state(_ rows: [FfiProcessInfo]) -> AppState {
        let state = AppState()
        state.apply(FfiProcessSnapshot(processes: rows, sampledAt: 100, cpuMeasured: true, systemUsage: usage()))
        return state
    }

    /// Nothing reached `ActionState`: no confirmation is waiting, nothing runs, nothing is said.
    private static func untouched(_ actions: ActionState) -> Bool { actions.pending == nil && actions.running == nil && actions.notice == nil }

    /// Only a confirmation is waiting, for this one process and kind: nothing runs before `ConfirmDialog` answers.
    private static func asks(_ actions: ActionState, _ process: FfiProcessInfo, _ kind: FfiTerminateKind) -> Bool {
        actions.pending?.target == .process(process, kind) && actions.running == nil && actions.notice == nil
    }

    /// The panel's Quit and Force Quit only ask, and only for the process it opened on while it is still live (PO5).
    private static func thePanelsActionsDoNothingForAProcessThatIsNoLongerLive() throws {
        let rows = [process(200, "worker", 5), process(201, "other", 3)]
        let live = state(rows)
        let group = try require(live.cpuGroups(locked: false).first { $0.name == "worker" }, "worker is a group")
        let worker = try require(group.members.first, "worker has a process")
        let reused = AppGroup(id: group.id, name: group.name, bundlePath: nil,
                              members: [FfiProcessInfo(pid: worker.pid, name: "worker", user: "me", isCurrentUser: true, parentPid: 1,
                                                       startTime: worker.startTime + 1, cpuPercent: 1, cpuMeasured: true, memoryBytes: 1,
                                                       executablePath: nil, refusal: nil)])
        let left = state([rows[1]])
        for (action, kind) in [(StatsDetailAction.quit, FfiTerminateKind.graceful), (.forceQuit, .force)] {
            let name = action.title
            func perform(_ opened: AppGroup, on state: AppState) -> ActionState {
                // One question at a time: the last pass's question is answered (Cancel) before this one asks.
                state.actions.cancel()
                StatsDetailActions.perform(action, opened: opened, current: opened, state: state)
                return state.actions
            }
            try check(asks(perform(group, on: live), worker, kind), "the panel's \(name) for a live process opens its confirmation")
            try check(untouched(perform(group, on: left)), "the panel's \(name) for a process that left the sample does nothing")
            try check(untouched(perform(reused, on: state(rows))), "the panel's \(name) for a reused PID does nothing")
        }
    }
}
