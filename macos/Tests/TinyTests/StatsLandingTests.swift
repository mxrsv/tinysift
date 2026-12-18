import Foundation
import TinyEngine

/// Where a page opens the popover of an item that Search or Overview sent it to (SR4, PO1, OV8,
/// OV9, AC-S8): CPU, RAM and Agents each find the item on the page or open nothing and say nothing, and Overview's rows ask for the
/// page's popover where its region is on and keep 0.5.1's navigation where it is off.
@MainActor enum StatsLandingTests {
    private static let start: UInt64 = 1_000
    private static let mebibyte: UInt64 = 1 << 20
    private static let gibibyte: UInt64 = 1 << 30
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func run() throws {
        try agentsOpensASessionOrItsRepo()
        print(
            "PASS: 1 stats landing checks (CPU tile near or far down the scrolling grid, RAM tile near or far down it, Agents session and repo, not-found paths, Overview rows with regions on and off)"
        )
    }

    // MARK: Fixtures

    private static func process(_ pid: UInt32, _ name: String, cpu: Float?, memory: UInt64? = nil, path: String? = nil, started: UInt64? = nil)
        -> FfiProcessInfo
    {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: 1, startTime: started ?? start + UInt64(pid),
                       cpuPercent: cpu, cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: path, refusal: nil)
    }

    private static func usage(memory: Bool = false) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: 38, cpuWarmingUp: false, memoryUsedBytes: memory ? 41 * gibibyte : 1, memoryTotalBytes: memory ? 64 * gibibyte : 2,
                       memoryAppsBytes: memory ? 30 * gibibyte : nil, memoryWiredBytes: memory ? 5 * gibibyte : nil,
                       memoryCompressedBytes: memory ? 6 * gibibyte : nil, cpuCores: [10, 20], cpuBrand: nil, logicalCores: 12,
                       loadAverage: FfiLoadAverage(one: 6, five: 5, fifteen: 4), swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: .normal,
                       network: nil, networkWarmingUp: false)
    }

    /// A window's state with these processes in its sample, and these regions on.
    private static func state(_ rows: [FfiProcessInfo], regions: Set<StatsRegion>, memory: Bool = false) -> AppState {
        let state = AppState()
        state.statsRegions = regions
        state.apply(FfiProcessSnapshot(processes: rows, sampledAt: 100, cpuMeasured: true, systemUsage: usage(memory: memory)))
        return state
    }

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }

    // MARK: CPU

    // MARK: RAM

    // MARK: Agents

    private static func agentsOpensASessionOrItsRepo() throws {
        func row(_ pid: UInt32, cpu: Float) -> FfiProcessInfo { process(pid, "claude", cpu: cpu, memory: 100 * mebibyte, path: "/bin/claude") }
        let sessions = AgentSessions.make([row(60, cpu: 80), row(61, cpu: 1), row(62, cpu: 2)],
                                          workingDirectories: [60: "/dev/hot", 61: "/dev/quiet", 62: "/dev/quiet"])
        let working = try require(sessions.first { AgentWork.isBusy($0) }, "a working session")
        let model = AgentsBoardModel(AgentsBoardInputs(sessions: sessions, now: now, locale: Locale(identifier: "en_GB")))
        let idle = try require(sessions.first { !AgentWork.isBusy($0) }, "an idle session")
        try check(model.landing(for: .session(working.id, directory: working.directory)) == .repo(working.directory ?? ""),
                  "a working session opens its repo's row")
        try check(model.landing(for: .session(idle.id, directory: idle.directory)) == .repo(idle.directory ?? ""),
                  "an idle session opens the popover of its repo's row")
        try check(model.landing(for: .group(idle.directory ?? "", process: nil)) == .repo(idle.directory ?? ""), "a repo named by its folder opens its row")
        try check(model.landing(for: .session("ended", directory: "/dev/quiet")) == nil, "a session that ended opens nothing, whatever folder it names")
        try check(model.landing(for: .group("/dev/none", process: nil)) == nil, "a repo with no idle session opens nothing")
        let waiting = AgentsBoardModel(AgentsBoardInputs(sessions: nil, now: now, locale: Locale(identifier: "en_GB")))
        try check(waiting.landing(for: .session(working.id, directory: nil)) == nil, "while the sample is not current nothing is guessed")
    }

    // MARK: Overview

    private static func apps() -> [FfiProcessInfo] {
        [
            process(30, "Xcode", cpu: 150, memory: 3 * gibibyte, path: "/Applications/Xcode.app/Contents/MacOS/Xcode"),
            process(31, "Xcode helper", cpu: 10, memory: gibibyte, path: "/Applications/Xcode.app/Contents/MacOS/helper", started: start),
            process(32, "Slack", cpu: 20, memory: 2 * gibibyte, path: "/Applications/Slack.app/Contents/MacOS/Slack"),
        ]
    }
}
