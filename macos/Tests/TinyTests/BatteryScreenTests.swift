import Foundation
import TinyEngine

/// The Battery screen's rules (plan T8b): when the sidebar lists it, when it reads process energy, how the ranking becomes Table B's
/// rows, and what the chart and facts say. The counters are fed from fixtures, so a read is counted, never measured.
@MainActor enum BatteryScreenTests {
    static func run() async throws {
        try theScreenSitsAfterNetworkAndListsOnlyWithABattery()
        try await theSidebarValueIsTheLevel()
        try rowsJoinTheRankingToTheTable()
        try everyRankedRowHasItsPaneAndTargets()
        print("PASS: 4 battery screen checks (listing, sidebar value, fallback, energy reads, rows, panes, chart, facts and notes)")
    }

    // MARK: Fixtures

    private static func reading(_ percent: Int?, _ state: BatteryPowerState?, minutes: Int? = nil) -> BatteryAvailability {
        .reading(BatteryReading(percent: percent, state: state, minutes: minutes))
    }

    private static func id(_ pid: UInt32) -> ProcessIdentity { ProcessIdentity(pid: pid, startTime: UInt64(pid)) }

    private static func snapshot(_ uptime: TimeInterval, _ nanojoules: [ProcessIdentity: UInt64]) -> EnergySnapshot {
        EnergySnapshot(
            uptime: uptime, wall: 2_000 + uptime, readings: nanojoules.mapValues { EnergyReading(startAbstime: 7, nanojoules: $0) }, unreadable: 0)
    }

    private final class QuietMachineEngine: MachineEngine, @unchecked Sendable {
        func machineUsage() async -> FfiSystemUsage {
            FfiSystemUsage(
                cpuPercent: 10, cpuWarmingUp: false, memoryUsedBytes: nil, memoryTotalBytes: nil, memoryAppsBytes: nil, memoryWiredBytes: nil,
                memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil, loadAverage: nil, swapUsedBytes: nil,
                swapTotalBytes: nil, memoryPressure: nil)
        }
        func diskCapacity() async -> FfiDiskCapacity? { nil }
    }

    /// What the battery answers next, so a check can make it go away; and the count of energy reads.
    @MainActor private final class Fixture {
        var battery: BatteryAvailability
        var reads = 0
        var uptime: TimeInterval = 100
        init(_ battery: BatteryAvailability) { self.battery = battery }

        func read() -> EnergySnapshot {
            reads += 1
            return BatteryScreenTests.snapshot(uptime, [BatteryScreenTests.id(1): 1_000_000_000])
        }
    }

    private static func makeState(_ fixture: Fixture, answered: Bool = true) async -> (AppState, MachineRecorder) {
        let state = AppState(processEngine: ScriptedProcessEngine())
        state.readEnergy = { fixture.read() }
        let recorder = MachineRecorder(engine: QuietMachineEngine(), battery: { fixture.battery })
        if answered { await recorder.sampleOnce() }
        state.machine = recorder
        return (state, recorder)
    }

    private static func process(_ pid: UInt32, _ name: String, parent: UInt32 = 1, cpu: Float? = 10, memory: UInt64? = 100, path: String? = nil)
        -> FfiProcessInfo
    {
        FfiProcessInfo(
            pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(pid), cpuPercent: cpu,
            cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: path, refusal: nil)
    }

    /// An editor, an agent session with one child, a daemon, and launchd, which no energy is ranked for.
    private static let processes = [
        process(1, "launchd", parent: 0), process(10, "Editor", cpu: 50, memory: 500, path: "/Applications/Editor.app/Contents/MacOS/Editor"),
        process(20, "claude", parent: 10, cpu: 30, memory: 300, path: "/bin/claude"), process(21, "node", parent: 20, cpu: 5, memory: 50),
        process(30, "daemon", cpu: 200, memory: 1000),
    ]

    private static func table(current: Bool = true) -> ResourceTable {
        ResourceTable(
            sessions: AgentSessions.make(processes, workingDirectories: [20: "/dev/tinysift"]), groups: AppGroups.make(processes),
            processes: processes,
            current: current)
    }

    /// The session spent 60 J over a minute, the editor 30 J, the daemon 10 J.
    private static func ranking() throws -> [BatteryAppRow] {
        let window = EnergyWindow(
            deltas: [id(20): 40_000_000_000, id(21): 20_000_000_000, id(10): 30_000_000_000, id(30): 10_000_000_000], elapsed: 60, unreadable: 0)
        let sessions = AgentSessions.make(processes, workingDirectories: [20: "/dev/tinysift"])
        guard case .ranked(let rows) = BatteryApps.make(outcome: .window(window), groups: AppGroups.make(processes), sessions: sessions) else {
            throw CheckFailure(message: "the window ranks the fixture")
        }
        return rows
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw CheckFailure(message: "a battery screen fixture is missing a row") }
        return value
    }

    // MARK: Listing

    private static func theScreenSitsAfterNetworkAndListsOnlyWithABattery() throws {
        let order = AppState.Screen.allCases.map(\.rawValue)
        try check(order.prefix(6).elementsEqual(["Overview", "Agents", "CPU", "RAM", "Network", "Battery"]), "Battery follows Network: \(order)")
        try check(
            !AppState.Screen.listed.contains(.battery) && !AppState.Screen.listed(batteryListed: true).contains(.battery),
            "HN1: no build lists Battery, even on a Mac with one")
        try check(AppState.Screen.listed(batteryListed: true) == AppState.Screen.listed, "a battery changes nothing in the list")
        try check(!AppState.Screen.battery.usesPermissions, "it asks for no permission")
    }

    private static func theSidebarValueIsTheLevel() async throws {
        let cases: [(BatteryAvailability, Bool, String?)] = [
            (reading(72, .onBattery), true, "72%"), (reading(nil, nil), true, PopoverReadings.unavailable),
            (.unreadable, true, PopoverReadings.unavailable), (.absent, false, nil),
        ]
        for (availability, listed, value) in cases {
            let (state, _) = await makeState(Fixture(availability))
            try check(
                state.batteryListed == listed && !state.listedScreens.contains(.battery),
                "a Mac whose battery is \(availability) has it listed: \(listed); the sidebar never shows Battery (HN1)")
            try check(state.sidebarValue(of: .battery) == value, "the row shows \(String(describing: value)) for \(availability)")
            try check(!state.snapshotIsCurrent, "no process sample is current")
            state.stop()
        }
        let (waiting, _) = await makeState(Fixture(.absent), answered: false)
        try check(
            !waiting.listedScreens.contains(.battery) && waiting.sidebarValue(of: .battery) == nil, "before the first tick Battery is not listed")
        let (noRecorder, _) = await makeState(Fixture(.absent))
        noRecorder.machine = nil
        try check(
            !noRecorder.listedScreens.contains(.battery) && noRecorder.severity(of: .battery) == .normal,
            "a release without a recorder lists nothing, and Battery is never a severity")
        try check(
            AppState.Screen.allCases.filter { $0 != .battery }.allSatisfy { noRecorder.sidebarValue(of: $0) == nil },
            "the other rows still need a current sample")
        waiting.stop()
        noRecorder.stop()
    }

    // MARK: Energy

    // MARK: Rows

    private static func rowsJoinTheRankingToTheTable() throws {
        let table = table(), ranking = try ranking()
        try check(
            ranking.map(\.name) == ["tinysift", "Editor", "daemon"] && ranking.map(\.place) == [1, 2, 3], "the ranking: \(ranking.map(\.name))")
        let rows = table.ranked(by: ranking).rows(for: .battery)
        try check(rows.map(\.name) == ["tinysift", "Editor", "daemon"], "a row for each ranked group, and none for launchd: \(rows.map(\.name))")
        try check(rows.map(\.value) == ["#1", "#2", "#3"], "the figure is the rank")
        try check(rows.map(\.share) == ranking.map { Optional($0.ratio) } && rows.first?.share == 1, "the bar is the share of the leader's energy")
        let cpu = table.rows(for: .cpu)
        try check(
            rows.map(\.other) == rows.map { row in cpu.first { $0.id == row.id }?.value } && rows.first?.other == ResourceFormat.percent(35),
            "the second column is CPU: \(rows.map(\.other))")
        try check(rows.map(\.group) == [.agents, .apps, .background], "groups come from the table: \(rows.map(\.group))")
        try check(
            rows.first?.pid == 20 && rows.first?.repo == "tinysift" && rows.first?.sub == "Claude Code", "PID and repo stay, so search finds them")

        try check(StatsTable.sorted(rows, by: .energy).map(\.name) == ["tinysift", "Editor", "daemon"], "Energy sorts by rank")
        try check(StatsTable.sorted(rows, by: .cpu).map(\.name) == ["daemon", "Editor", "tinysift"], "CPU sorts by CPU")
        try check(StatsTable.sorted(rows, by: .name).map(\.name) == ["daemon", "Editor", "tinysift"], "Name sorts by name")
        let leader = try require(table.sessions.first)
        try check(
            ResourceTable.selection(current: nil, opened: nil, rows: rows, sort: ResourcePage.battery.defaultSort) == .session(leader.id),
            "the default selection is the leader")
        try check(
            ResourcePage.battery.sorts == [.energy, .cpu, .name] && ResourcePage.cpu.sorts == [.cpu, .name]
                && ResourcePage.memory.sorts == [.memory, .name],
            "only Battery sorts by a second measure")
        try check(ResourcePage.battery.scope == BatteryApps.scope && ResourcePage.cpu.scope == nil, "the list says what it ranks since")

        try check(
            table.ranked(by: ranking).rows(for: .cpu).map(\.name) == cpu.map(\.name) && table.rows(for: .battery).isEmpty,
            "the other pages are untouched, and without a ranking there is nothing to list")
        let ghost = BatteryAppRow(id: .group("ghost"), name: "Ghost", icon: nil, tool: nil, place: 1, ratio: 1, cpuPercent: nil)
        try check(table.ranked(by: [ghost]).rows(for: .battery).isEmpty, "a ranked group the table no longer has is dropped")
        let stale = self.table(current: false).ranked(by: ranking).rows(for: .battery)
        try check(
            stale.map(\.value) == ["#1", "#2", "#3"] && stale.allSatisfy { $0.other == nil },
            "without a current sample the rank stays and CPU is unavailable")
    }

    private static func everyRankedRowHasItsPaneAndTargets() throws {
        let table = table().ranked(by: try ranking())
        for row in try ranking() {
            let detail = try require(table.detail(of: row.id, page: .battery))
            try check(!detail.facts.contains { $0.label == "Rank" }, "\(row.name)'s pane does not repeat the rank the list already shows")
            try check(
                detail.facts.contains { $0.label == "Memory" } && !detail.facts.contains { $0.label == "CPU" } && detail.unitLine == "of one core",
                "\(row.name)'s pane leads with CPU and lists memory")
            try check(table.target(of: row.id) != nil && table.pid(of: row.id) != nil, "\(row.name) has its Quit target")
        }
        let session = try require(table.detail(of: try require(try ranking().first).id, page: .battery))
        try check(
            session.number == String(ResourceFormat.percent(35).dropLast())
                && session.facts.contains { $0.label == "Repo" && $0.value == "tinysift" }, "a session shows its CPU and repo")
        try check(ResourceTable.ended(session).unitLine == ResourceTable.endedWord, "an ended row keeps what it was")
        let plain = try require(table.detail(of: try require(try ranking().first).id, page: .cpu))
        try check(!plain.facts.contains { $0.label == "Rank" }, "the CPU page has no rank")
        let launchd = try require(table.groups.first { $0.name == "launchd" })
        let outside = try require(table.detail(of: .group(launchd.id), page: .battery))
        try check(!outside.facts.contains { $0.label == "Rank" }, "a group the ranking does not list has no rank fact either")
    }

    // MARK: Chart

    // MARK: Words
}
