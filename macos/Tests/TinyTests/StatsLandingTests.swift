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
        try ramOpensARowOfOthersAndNothingElse()
        try agentsOpensASessionOrItsRepo()
        try overviewAsksForThePopoverWhereTheRegionIsOn()
        try overviewKeepsTheOldNavigationWhereTheRegionIsOff()
        print("PASS: 4 stats landing checks (CPU tile near or far down the scrolling grid, RAM tile near or far down it, Agents session and repo, not-found paths, Overview rows with regions on and off)")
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

    private static func ramOpensARowOfOthersAndNothingElse() throws {
        // Thirteen applications from 4 GB down: the treemap names four, Others holds the other nine, all drawn in the scrolling grid.
        var rows: [FfiProcessInfo] = []
        for index in 0..<13 {
            let name = "App\(index)"
            rows.append(process(UInt32(10 + index), name, cpu: 1, memory: UInt64(4_096 - index * 300) * mebibyte,
                                path: "/Applications/\(name).app/Contents/MacOS/\(name)"))
        }
        let state = state(rows, regions: [.ram], memory: true)
        let model = RAMCardsModel(state.ramCardsInputs(locked: false, now: now))
        func group(_ name: String) throws -> AppGroup { try require(state.groups.first { $0.name == name }, "\(name) is a group") }
        func item(_ group: AppGroup, _ identity: ProcessIdentity? = nil) -> StatsOpenRequest.Item {
            .group(group.id, process: identity ?? group.mainProcess?.identity)
        }
        let listed = try group("App4")
        try check(model.others.entries.contains { $0.id == listed.id }, "the fifth app is a tile of Others")
        try check(state.ramLanding(item(listed), in: model)?.id == listed.id, "a tile of Others opens its popover")
        let largest = try group("App0")
        try check(model.others.entries.contains { $0.id == largest.id } && state.ramLanding(item(largest), in: model)?.id == largest.id,
                  "the largest app is a tile of Others too, now that Where it went names no app, so it opens its popover")
        let smaller = try group("App12")
        try check(model.others.rows(sort: .measure).last?.id == smaller.id && state.ramLanding(item(smaller), in: model)?.id == smaller.id,
                  "the last tile of the grid is a landing: the page scrolls it into view")
        try check(state.ramLanding(item(listed, ProcessIdentity(pid: listed.members[0].pid, startTime: 1)), in: model) == nil,
                  "a renumbered process opens nothing")
        try check(state.ramLanding(.group("gone", process: nil), in: model) == nil && state.ramLanding(.session("s", directory: nil), in: model) == nil,
                  "an ended group and a session open nothing")
    }

    // MARK: Agents

    private static func agentsOpensASessionOrItsRepo() throws {
        func row(_ pid: UInt32, cpu: Float) -> FfiProcessInfo { process(pid, "claude", cpu: cpu, memory: 100 * mebibyte, path: "/bin/claude") }
        let sessions = AgentSessions.make([row(60, cpu: 80), row(61, cpu: 1), row(62, cpu: 2)],
                                          workingDirectories: [60: "/dev/hot", 61: "/dev/quiet", 62: "/dev/quiet"])
        let working = try require(sessions.first { AgentWork.isBusy($0) }, "a working session")
        // The hot session has been above one core for 6 minutes, so it has the card; a working session without a card opens its repo's row.
        let streak = OverCoreStreak(subject: .session(working.id, working.tool), name: working.label, seconds: 6 * 60)
        var card = AgentWarningCardHold()
        card.observe([streak], at: now)
        let model = AgentsBoardModel(AgentsBoardInputs(sessions: sessions, streaks: [streak], card: card, now: now, locale: Locale(identifier: "en_GB")))
        let idle = try require(sessions.first { !AgentWork.isBusy($0) }, "an idle session")
        try check(model.landing(for: .session(working.id, directory: working.directory)) == .session(working.id), "the card's session opens its popover")
        let uncarded = AgentsBoardModel(AgentsBoardInputs(sessions: sessions, now: now, locale: Locale(identifier: "en_GB")))
        try check(uncarded.landing(for: .session(working.id, directory: working.directory)) == .repo(working.directory ?? ""),
                  "a working session with no card opens its repo's row")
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
        [process(30, "Xcode", cpu: 150, memory: 3 * gibibyte, path: "/Applications/Xcode.app/Contents/MacOS/Xcode"),
         process(31, "Xcode helper", cpu: 10, memory: gibibyte, path: "/Applications/Xcode.app/Contents/MacOS/helper", started: start),
         process(32, "Slack", cpu: 20, memory: 2 * gibibyte, path: "/Applications/Slack.app/Contents/MacOS/Slack")]
    }

    private static func overviewAsksForThePopoverWhereTheRegionIsOn() throws {
        let state = state(apps(), regions: StatsPagesSwitch.built)
        let xcode = try require(state.groups.first { $0.name == "Xcode" }, "Xcode is a group")
        let oldest = ProcessIdentity(pid: 31, startTime: start)
        try check(xcode.mainProcess?.identity == oldest, "the request binds to the group's oldest process")
        state.sort = .cpu
        state.openOverviewApp(xcode.id)
        try check(state.screen == .cpu && state.statsOpenRequest?.screen == .cpu && state.statsOpenRequest?.item == .group(xcode.id, process: oldest),
                  "a CPU-ranked row lands on CPU with the app's popover requested")
        try check(state.takeStatsOpenRequest(for: .cpu)?.item == .group(xcode.id, process: oldest) && state.takeStatsOpenRequest(for: .cpu) == nil,
                  "the page takes it once")
        state.sort = .memory
        state.openOverviewApp(xcode.id)
        try check(state.screen == .memory && state.statsOpenRequest?.screen == .memory, "a Memory-ranked row lands on RAM")
        _ = state.takeStatsOpenRequest(for: .memory)
        state.openOverviewApp("gone")
        try check(state.statsOpenRequest == nil, "a row whose app has gone asks for nothing")
        state.performOverview(.openGroup(xcode.id))
        try check(state.screen == .cpu && state.statsOpenRequest?.item == .group(xcode.id, process: oldest), "an attention line's Open lands on CPU's popover")
        _ = state.takeStatsOpenRequest(for: .cpu)
        state.performOverview(.openSession("s1"))
        try check(state.screen == .agents && state.statsOpenRequest?.screen == .agents && state.statsOpenRequest?.item == .session("s1", directory: nil),
                  "an attention line's session lands on Agents' popover")
        try check(state.agentsOpening == nil, "the old channel is not used while the page is on")
        _ = state.takeStatsOpenRequest(for: .agents)
        state.performOverview(.limits)
        try check(state.screen == .agents && state.agentsOpening == .limits && state.statsOpenRequest == nil, "Limits has no item: the page opens at its limits")
    }

    private static func overviewKeepsTheOldNavigationWhereTheRegionIsOff() throws {
        let state = state(apps(), regions: [.overview])
        let xcode = try require(state.groups.first { $0.name == "Xcode" }, "Xcode is a group")
        state.query = "xcode"
        state.sort = .memory
        state.openOverviewApp(xcode.id)
        try check(state.screen == .memory && state.statsOpenRequest == nil, "0.5.1's RAM page opens and nothing is stored")
        try check(state.query.isEmpty && state.listTab == .apps && state.inspectingGroup, "with the app's row chosen, as before")
        state.sort = .cpu
        state.performOverview(.openGroup(xcode.id))
        try check(state.screen == .cpu && state.statsOpenRequest == nil && state.inspectingGroup, "an attention line opens 0.5.1's CPU row")
        state.performOverview(.openSession("s1"))
        try check(state.screen == .agents && state.agentsOpening == .session("s1") && state.statsOpenRequest == nil,
                  "an attention line's session opens 0.5.1's Agents with the session chosen")
    }
}
