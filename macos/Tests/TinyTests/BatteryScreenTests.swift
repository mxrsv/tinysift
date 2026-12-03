import Foundation
import TinyEngine

/// The Battery screen's rules (plan T8b): when the sidebar lists it, when it reads process energy, how the ranking becomes Table B's
/// rows, and what the chart and facts say. The counters are fed from fixtures, so a read is counted, never measured.
@MainActor enum BatteryScreenTests {
    static func run() async throws {
        try theScreenSitsAfterNetworkAndListsOnlyWithABattery()
        try await theSidebarValueIsTheLevel()
        try await theScreenLeavesWhenTheBatteryGoes()
        try await energyReadsFollowTheScreenTheWindowAndSleep()
        try rowsJoinTheRankingToTheTable()
        try everyRankedRowHasItsPaneAndTargets()
        try theChartReadsTheLevelWithGaps()
        try factsAndNotesUseTheSharedWords()
        print("PASS: 8 battery screen checks (listing, sidebar value, fallback, energy reads, rows, panes, chart, facts and notes)")
    }

    // MARK: Fixtures

    private static func reading(_ percent: Int?, _ state: BatteryPowerState?, minutes: Int? = nil) -> BatteryAvailability {
        .reading(BatteryReading(percent: percent, state: state, minutes: minutes))
    }

    private static func id(_ pid: UInt32) -> ProcessIdentity { ProcessIdentity(pid: pid, startTime: UInt64(pid)) }

    private static func snapshot(_ uptime: TimeInterval, _ nanojoules: [ProcessIdentity: UInt64]) -> EnergySnapshot {
        EnergySnapshot(uptime: uptime, wall: 2_000 + uptime, readings: nanojoules.mapValues { EnergyReading(startAbstime: 7, nanojoules: $0) }, unreadable: 0)
    }

    private final class QuietMachineEngine: MachineEngine, @unchecked Sendable {
        func machineUsage() async -> FfiSystemUsage {
            FfiSystemUsage(cpuPercent: 10, cpuWarmingUp: false, memoryUsedBytes: nil, memoryTotalBytes: nil, memoryAppsBytes: nil, memoryWiredBytes: nil,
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

    private static func process(_ pid: UInt32, _ name: String, parent: UInt32 = 1, cpu: Float? = 10, memory: UInt64? = 100, path: String? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(pid), cpuPercent: cpu,
                       cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: path, refusal: nil)
    }

    /// An editor, an agent session with one child, a daemon, and launchd, which no energy is ranked for.
    private static let processes = [process(1, "launchd", parent: 0), process(10, "Editor", cpu: 50, memory: 500, path: "/Applications/Editor.app/Contents/MacOS/Editor"),
                                    process(20, "claude", parent: 10, cpu: 30, memory: 300, path: "/bin/claude"), process(21, "node", parent: 20, cpu: 5, memory: 50),
                                    process(30, "daemon", cpu: 200, memory: 1000)]

    private static func table(current: Bool = true) -> ResourceTable {
        ResourceTable(sessions: AgentSessions.make(processes, workingDirectories: [20: "/dev/tinysift"]), groups: AppGroups.make(processes), processes: processes,
                      current: current)
    }

    /// The session spent 60 J over a minute, the editor 30 J, the daemon 10 J.
    private static func ranking() throws -> [BatteryAppRow] {
        let window = EnergyWindow(deltas: [id(20): 40_000_000_000, id(21): 20_000_000_000, id(10): 30_000_000_000, id(30): 10_000_000_000], elapsed: 60, unreadable: 0)
        let sessions = AgentSessions.make(processes, workingDirectories: [20: "/dev/tinysift"])
        guard case .ranked(let rows) = BatteryApps.make(.window, outcome: .window(window), groups: AppGroups.make(processes), sessions: sessions) else {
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
        try check(!AppState.Screen.listed.contains(.battery) && !AppState.Screen.listed(batteryListed: true).contains(.battery),
                  "HN1: no build lists Battery, even on a Mac with one")
        try check(AppState.Screen.listed(batteryListed: true) == AppState.Screen.listed, "a battery changes nothing in the list")
        try check(!AppState.Screen.battery.usesPermissions, "it asks for no permission")
    }

    private static func theSidebarValueIsTheLevel() async throws {
        let cases: [(BatteryAvailability, Bool, String?)] = [(reading(72, .onBattery), true, "72%"), (reading(nil, nil), true, PopoverReadings.unavailable),
                                                             (.unreadable, true, PopoverReadings.unavailable), (.absent, false, nil)]
        for (availability, listed, value) in cases {
            let (state, _) = await makeState(Fixture(availability))
            try check(state.batteryListed == listed && !state.listedScreens.contains(.battery),
                      "a Mac whose battery is \(availability) has it listed: \(listed); the sidebar never shows Battery (HN1)")
            try check(state.sidebarValue(of: .battery) == value, "the row shows \(String(describing: value)) for \(availability)")
            try check(!state.snapshotIsCurrent, "no process sample is current")
            state.stop()
        }
        let (waiting, _) = await makeState(Fixture(.absent), answered: false)
        try check(!waiting.listedScreens.contains(.battery) && waiting.sidebarValue(of: .battery) == nil, "before the first tick Battery is not listed")
        let (noRecorder, _) = await makeState(Fixture(.absent))
        noRecorder.machine = nil
        try check(!noRecorder.listedScreens.contains(.battery) && noRecorder.severity(of: .battery) == .normal, "a release without a recorder lists nothing, and Battery is never a severity")
        try check(AppState.Screen.allCases.filter { $0 != .battery }.allSatisfy { noRecorder.sidebarValue(of: $0) == nil }, "the other rows still need a current sample")
        waiting.stop()
        noRecorder.stop()
    }

    private static func theScreenLeavesWhenTheBatteryGoes() async throws {
        let fixture = Fixture(reading(60, .onBattery))
        let (state, recorder) = await makeState(fixture)
        state.screen = .battery
        state.leaveBatteryIfUnlisted()
        try check(state.screen == .battery && !state.batteryScreenStranded, "a listed battery keeps its screen")
        fixture.battery = .absent
        await recorder.sampleOnce()
        try check(!state.batteryListed && state.batteryScreenStranded, "the battery stopped answering")
        state.leaveBatteryIfUnlisted()
        try check(state.screen == .overview, "its screen falls back to Overview")
        state.screen = .cpu
        state.leaveBatteryIfUnlisted()
        try check(state.screen == .cpu, "another screen is left alone")
        state.stop()
    }

    // MARK: Energy

    private static func energyReadsFollowTheScreenTheWindowAndSleep() async throws {
        let fixture = Fixture(reading(60, .onBattery))
        let (state, recorder) = await makeState(fixture)
        state.syncBatteryWindow()
        try check(fixture.reads == 0 && state.batteryWindowEnergy == nil && !state.batteryWindowWanted, "off the Battery screen nothing reads")

        state.screen = .battery
        state.syncBatteryWindow()
        state.syncBatteryWindow()
        try check(fixture.reads == 1 && state.batteryWindowEnergy?.baseline?.uptime == 100, "entering reads the baseline once, however often it syncs")
        fixture.uptime = 110
        state.refreshBatteryWindow()
        try check(fixture.reads == 2, "each sample tick reads once")

        state.screen = .cpu
        state.syncBatteryWindow()
        state.refreshBatteryWindow()
        try check(fixture.reads == 2 && state.batteryWindowEnergy == nil, "leaving drops the baseline and reads nothing more")
        state.screen = .battery
        state.syncBatteryWindow()
        try check(fixture.reads == 3 && state.batteryWindowEnergy?.baseline?.uptime == 110, "coming back takes a new baseline, so the span is not carried over")

        state.visible = false
        state.syncBatteryWindow()
        state.refreshBatteryWindow()
        try check(fixture.reads == 3 && state.batteryWindowEnergy == nil, "a hidden window drops it and reads nothing")
        state.visible = true
        state.syncBatteryWindow()
        try check(fixture.reads == 4, "showing it again starts one")
        state.asleep = true
        state.syncBatteryWindow()
        state.refreshBatteryWindow()
        try check(fixture.reads == 4 && state.batteryWindowEnergy == nil, "a sleeping Mac drops it and reads nothing")
        state.asleep = false
        state.syncBatteryWindow()
        try check(fixture.reads == 5, "waking starts one")

        fixture.battery = .absent
        await recorder.sampleOnce()
        state.syncBatteryWindow()
        state.refreshBatteryWindow()
        try check(fixture.reads == 5 && state.batteryWindowEnergy == nil, "a battery that is gone reads nothing")
        state.stop()
    }

    // MARK: Rows

    private static func rowsJoinTheRankingToTheTable() throws {
        let table = table(), ranking = try ranking()
        try check(ranking.map(\.name) == ["tinysift", "Editor", "daemon"] && ranking.map(\.place) == [1, 2, 3], "the ranking: \(ranking.map(\.name))")
        let rows = table.ranked(by: ranking).rows(for: .battery)
        try check(rows.map(\.name) == ["tinysift", "Editor", "daemon"], "a row for each ranked group, and none for launchd: \(rows.map(\.name))")
        try check(rows.map(\.value) == ["#1", "#2", "#3"], "the figure is the rank")
        try check(rows.map(\.share) == ranking.map { Optional($0.ratio) } && rows.first?.share == 1, "the bar is the share of the leader's energy")
        let cpu = table.rows(for: .cpu)
        try check(rows.map(\.other) == rows.map { row in cpu.first { $0.id == row.id }?.value } && rows.first?.other == ResourceFormat.percent(35),
                  "the second column is CPU: \(rows.map(\.other))")
        try check(rows.map(\.group) == [.agents, .apps, .background], "groups come from the table: \(rows.map(\.group))")
        try check(rows.first?.pid == 20 && rows.first?.repo == "tinysift" && rows.first?.sub == "Claude Code", "PID and repo stay, so search finds them")

        try check(StatsTable.sorted(rows, by: .energy).map(\.name) == ["tinysift", "Editor", "daemon"], "Energy sorts by rank")
        try check(StatsTable.sorted(rows, by: .cpu).map(\.name) == ["daemon", "Editor", "tinysift"], "CPU sorts by CPU")
        try check(StatsTable.sorted(rows, by: .name).map(\.name) == ["daemon", "Editor", "tinysift"], "Name sorts by name")
        let leader = try require(table.sessions.first)
        try check(ResourceTable.selection(current: nil, opened: nil, rows: rows, sort: ResourcePage.battery.defaultSort) == .session(leader.id),
                  "the default selection is the leader")
        try check(ResourcePage.battery.sorts == [.energy, .cpu, .name] && ResourcePage.cpu.sorts == [.cpu, .name] && ResourcePage.memory.sorts == [.memory, .name],
                  "only Battery sorts by a second measure")
        try check(ResourcePage.battery.scope == BatteryApps.Surface.window.scope && ResourcePage.cpu.scope == nil, "the list says what it ranks since")

        try check(table.ranked(by: ranking).rows(for: .cpu).map(\.name) == cpu.map(\.name) && table.rows(for: .battery).isEmpty,
                  "the other pages are untouched, and without a ranking there is nothing to list")
        let ghost = BatteryAppRow(id: .group("ghost"), name: "Ghost", icon: nil, tool: nil, place: 1, ratio: 1, cpuPercent: nil)
        try check(table.ranked(by: [ghost]).rows(for: .battery).isEmpty, "a ranked group the table no longer has is dropped")
        let stale = self.table(current: false).ranked(by: ranking).rows(for: .battery)
        try check(stale.map(\.value) == ["#1", "#2", "#3"] && stale.allSatisfy { $0.other == nil }, "without a current sample the rank stays and CPU is unavailable")
    }

    private static func everyRankedRowHasItsPaneAndTargets() throws {
        let table = table().ranked(by: try ranking())
        for row in try ranking() {
            let detail = try require(table.detail(of: row.id, page: .battery))
            try check(!detail.facts.contains { $0.label == "Rank" }, "\(row.name)'s pane does not repeat the rank the list already shows")
            try check(detail.facts.contains { $0.label == "Memory" } && !detail.facts.contains { $0.label == "CPU" } && detail.unitLine == "of one core",
                      "\(row.name)'s pane leads with CPU and lists memory")
            try check(table.target(of: row.id) != nil && table.pid(of: row.id) != nil, "\(row.name) has its Quit target")
        }
        let session = try require(table.detail(of: try require(try ranking().first).id, page: .battery))
        try check(session.number == String(ResourceFormat.percent(35).dropLast()) && session.facts.contains { $0.label == "Repo" && $0.value == "tinysift" }, "a session shows its CPU and repo")
        try check(ResourceTable.ended(session).unitLine == ResourceTable.endedWord, "an ended row keeps what it was")
        let plain = try require(table.detail(of: try require(try ranking().first).id, page: .cpu))
        try check(!plain.facts.contains { $0.label == "Rank" }, "the CPU page has no rank")
        let launchd = try require(table.groups.first { $0.name == "launchd" })
        let outside = try require(table.detail(of: .group(launchd.id), page: .battery))
        try check(!outside.facts.contains { $0.label == "Rank" }, "a group the ranking does not list has no rank fact either")
    }

    // MARK: Chart

    private static func theChartReadsTheLevelWithGaps() throws {
        let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
        var record = MachineRecord()
        for (seconds, percent) in [(0.0, Optional(80.0)), (10, 79), (20, nil), (30, 77), (1000, 70), (1010, 69)] {
            record.append(MachineSample(at: start.addingTimeInterval(seconds), cpu: nil, memoryUsed: nil, batteryPercent: percent, onBattery: true))
        }
        let model = MachineChartModel(record: record, range: .oneHour, measure: .battery)
        try check(model.runs.count == 3, "a missing level and a sleep each split the line: \(model.runs.count)")
        try check(model.gaps == [start.addingTimeInterval(10)...start.addingTimeInterval(30), start.addingTimeInterval(30)...start.addingTimeInterval(1000)],
                  "gaps run between the readings around them")
        try check(model.peak == 80 && model.latest == 69 && model.runs.joined().allSatisfy { $0.value > 0 }, "the line carries the recorded level, never a zero")
        let cpu = MachineChartModel(record: record, range: .oneHour, measure: .cpu)
        try check(cpu.runs.isEmpty && cpu.peak == nil, "the measure is what picks the reading")
        let none = MachineChartModel(record: MachineRecord(), range: .oneHour, measure: .battery)
        try check(none.runs.isEmpty && none.domain == nil, "no record, no line")
    }

    // MARK: Words

    private static func factsAndNotesUseTheSharedWords() throws {
        let onBattery = BatteryFacts(headline: BatteryPage.headline(reading(72, .onBattery, minutes: 180)), drain: .rate(14))
        try check(onBattery.timeKey == "Time left" && onBattery.timeText == "3 h" && onBattery.drain == "14% per hour" && !onBattery.isLow, "on battery")
        let low = BatteryFacts(headline: BatteryPage.headline(reading(12, .low, minutes: 24)), drain: .rate(30))
        try check(low.timeText == "24 min" && low.isLow, "low")
        let charging = BatteryFacts(headline: BatteryPage.headline(reading(58, .charging, minutes: 48)), drain: .hidden)
        try check(charging.timeKey == "Full in" && charging.timeText == "48 min" && charging.drain == nil, "charging leaves Drain out")
        let held = BatteryFacts(headline: BatteryPage.headline(reading(80, .pluggedNotCharging, minutes: 99)), drain: .hidden)
        try check(held.timeText == PopoverReadings.unavailable && held.drain == nil, "plugged in has no time and no drain")
        let unread = BatteryFacts(headline: BatteryPage.headline(.unreadable), drain: .hidden)
        try check(unread.timeText == PopoverReadings.unavailable && unread.drain == nil && BatteryFacts(headline: nil, drain: .hidden).timeText == PopoverReadings.unavailable,
                  "an unreadable battery shows dashes")
        try check(BatteryFacts(headline: BatteryPage.headline(reading(60, .onBattery)), drain: .unavailable).drain == PopoverReadings.unavailable,
                  "Drain is a dash until enough is recorded")

        let rows = try ranking()
        try check(BatteryApps.ranked(rows).rows == rows && BatteryApps.quiet.rows.isEmpty && BatteryApps.ranked(rows).drawsList, "ranked rows")
        try check(BatteryApps.collecting.listNote == "Apps show after 6 seconds." && BatteryApps.quiet.listNote == BatteryPage.quietCopy
                    && BatteryApps.unavailable.listNote == BatteryPage.unavailableCopy && BatteryApps.firstOpen.listNote == BatteryPage.firstOpenCopy,
                  "empty states use the shared copy, and the first open keeps the popover's words")
        try check(BatteryApps.waiting.listNote == nil && BatteryApps.ranked(rows).listNote == nil, "waiting and rows have no note")
        try check(!BatteryApps.hidden.drawsList && BatteryApps.hidden.listNote == nil && BatteryApps.waiting.drawsList, "a hidden list draws nothing")
    }
}
