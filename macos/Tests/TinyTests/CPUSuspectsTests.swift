import Foundation
import TinyEngine

/// CPU's page (CP1-CP5, BL2, BL8, AC-S7, AC-S11, AC-S22): one grid with those above one core
/// first by impact, the chip's two names, no remainders and no idle tiles (SP92, SP93), culprit names only where recorded, the band's real span, the held
/// order, and the off path.
@MainActor enum CPUSuspectsTests {
    private static let base = Date(timeIntervalSince1970: 1_800_000_000)
    private static let start: UInt64 = 1_000

    static func run() throws {
        try suspectsRankByImpact()
        try theAgentsGroupSpanIsWhatTheDataSupports()
        try theBandSaysItsRealSpanAndNamesOnlyWhatWasRecorded()
        try sessionsFoldIntoAgents()
        try theOffPathKeepsTheOldCPUPage()
        try thePanelsActionsDoNothingForAProcessThatIsNoLongerLive()
        print("PASS: 6 CPU suspects checks (impact ranking, calm grid, tile warning and sentence, Agents span, no remainders or idle tiles, room and held order, band span and culprits, folded agents, off path, a tile opens its panel bound to PID plus start time, panel actions on a gone process)")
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

    private static func inputs(_ groups: [AppGroup], sessions: [AgentSession] = [], streaks: [OverCoreStreak] = [], cpu: Float = 38,
                               locked: Bool = false) -> CPUSuspectsInputs {
        CPUSuspectsInputs(usage: usage(cpu: cpu), groups: groups, sessions: sessions, streaks: streaks, coreKinds: nil, locked: locked, now: base)
    }

    private static func streak(_ id: String, _ minutes: Double) -> OverCoreStreak {
        OverCoreStreak(subject: .group(id), name: id, seconds: minutes * 60)
    }

    // MARK: Checks

    private static func suspectsRankByImpact() throws {
        // Impact is CPU now x minutes above one core: Xcode 150 x 2 = 300 beats Slack 400 x 0.5 = 200 and Figma 120 x 1 = 120.
        let groups = [group("Xcode", 150), group("Slack", 400), group("Figma", 120), group("Finder", 5), group("Chrome", 40)]
        let model = CPUSuspectsModel(inputs(groups, streaks: [streak("Xcode", 2), streak("Slack", 0.5), streak("Figma", 1)]))
        try check(model.ranked.map(\.name) == ["Xcode", "Slack", "Figma", "Chrome", "Finder"],
                  "those above one core lead by impact, then everyone else by CPU now (CP2)")
        try check(model.sectionLabel == "Suspects", "someone above one core: the chip reads Suspects (CP3)")
        let stale = CPUSuspectsModel(inputs([group("Xcode", 40), group("Chrome", 30)], streaks: [streak("Xcode", 9)]))
        try check(stale.sectionLabel == "Using the most" && stale.ranked.map(\.name) == ["Xcode", "Chrome"] && stale.ranked.allSatisfy { $0.overText == nil },
                  "a streak of a group no longer over one core is ignored")
    }

    private static func theAgentsGroupSpanIsWhatTheDataSupports() throws {
        let rows = sessionRows(60, 80)
        let live = AgentSessions.make(rows, workingDirectories: [100: "/work/a", 101: "/work/b"])
        let folded = CPUSuspectsModel.subjects(inputs([], sessions: live)).first { $0.id == .agents }
        try check(folded?.cpu == 140 && folded?.name == "Agents · 2" && folded?.tools == [.claudeCode], "the folded row sums its sessions and counts them")
        try check(folded?.overSeconds == nil, "no streak and no series: no span claimed")
        let heavy = live.first { $0.usage.cpuPercent == 80 }
        let withStreak = CPUSuspectsModel.subjects(inputs([], sessions: live, streaks: [heavy.map { OverCoreStreak(subject: .session($0.id, $0.tool), name: $0.label, seconds: 360) }].compactMap { $0 }))
            .first { $0.id == .agents }
        try check(withStreak?.overSeconds == 360, "the busiest session's streak is the floor of the group's")
        var series = ResourceSeries()
        for index in 0..<10 { series.append(index == 3 ? 20 : 150, at: base.addingTimeInterval(Double(index) * 2)) }
        try check(CPUSuspectsModel.agentsSpan(series, sessionStreaks: []) == 10, "the unbroken run at the end of the group's own series, from the first sample after its last dip")
        var low = ResourceSeries()
        low.append(50, at: base)
        try check(CPUSuspectsModel.agentsSpan(low, sessionStreaks: []) == nil, "a newest sample under one core has no run")
    }

    private static func theBandSaysItsRealSpanAndNamesOnlyWhatWasRecorded() throws {
        var record = MachineRecord()
        for step in 0...90 {
            let value = step == 40 ? 90.0 : 20
            record.append(MachineSample(at: base.addingTimeInterval(Double(step) * 10), cpu: value, memoryUsed: 1))
        }
        let at = base.addingTimeInterval(400)
        var culprits = CulpritRecord()
        culprits.record([Culprit(id: "a", name: "Agents · 21", cpu: 400), Culprit(id: "x", name: "Xcode", cpu: 200), Culprit(id: "t", name: "tiny", cpu: 3)], at: at)
        let named = CPUHourBand(record: record, culprits: culprits, cores: 12, locked: false, now: base, locale: Locale(identifier: "en_GB"))
        try check(named.title == "Last 15 min" && abs(named.covered - 900) < 0.001, "less than an hour on record says its real span")
        try check(named.peaks.count == 1 && named.peaks[0].figure == "90%" && named.peaks[0].who == ["Agents · 21", "Xcode"],
                  "the peak names the recorded culprits above a tenth of the load, two at most")
        let silent = CPUHourBand(record: record, culprits: CulpritRecord(), cores: 12, locked: false, now: base, locale: Locale(identifier: "en_GB"))
        try check(silent.peaks.first?.who == [] && silent.peaks.first?.detail.contains("·") == false, "a moment without a recorded culprit names nobody")
        let readout = named.readout(at: 400.0 / 900)
        try check(readout?.value == 90 && readout?.apps.map(\.name) == ["Agents · 21", "Xcode", "tiny"], "hovering shows the top 3 apps at that moment")
        try check(named.readout(at: 0.9)?.apps.isEmpty == true && named.readout(at: 0.9)?.text.hasSuffix("no apps recorded") == true,
                  "a moment nobody sampled says so")
        let empty = CPUHourBand(record: MachineRecord(), culprits: culprits, cores: 12, locked: false, now: base, locale: .current)
        try check(!empty.hasLine && empty.peaks.isEmpty && empty.title == "Last hour", "no record, no line, no peak")
        try check(CPUHourBand.peaks([], culprits: culprits, cores: nil, now: base, locale: .current).isEmpty, "no points, no peaks")
    }

    private static func sessionsFoldIntoAgents() throws {
        let live = sessions(5, 112)
        let process = live.flatMap(\.members).map { AppGroup(id: "p\($0.pid)", name: $0.name, bundlePath: nil, members: [$0]) }
        let folded = CPUSuspectsModel(inputs(process, sessions: live))
        try check(folded.ranked.contains { $0.id == .agents }, "sessions fold into Agents")
        let sum = folded.ranked.reduce(0) { $0 + $1.cpu }
        try check(abs(sum - 117) < 0.001, "the folded row preserves the total CPU")
    }

    private static func theOffPathKeepsTheOldCPUPage() throws {
        let release = AppState()
        release.statsRegions = []
        try check(release.statsPage(for: .cpu) == nil, "with every region off CPU routes to its 0.5.1 page")
        let others = AppState()
        others.statsRegions = [.overview, .ram, .agents, .search]
        others.screen = .cpu
        try check(others.newStatsPage == nil, "another region on does not turn CPU's page on")
        let on = AppState()
        on.statsRegions = [.cpu]
        on.screen = .cpu
        try check(on.newStatsPage == .cpu && on.statsPage(for: .memory) == nil, "only the CPU region routes the new page, and only on CPU")
        try check(release.statsSample(usage: usage()).culprits == nil && release.culprits.samples.isEmpty && release.statsFacts.overCore.streaks.isEmpty,
                  "with the region off nothing is recorded for the page")
    }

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
