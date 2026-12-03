import Foundation
import TinyEngine

/// The one alert count (feature upgrades UG-P2, UG-PO3, UG-PO10, FU69, FU71; AC-P2, AC-PO3): one warning per condition, thermal on
/// CPU, each low limit counted, Agents amber during a fired run-out episode, the target on the most severe page, and Overview's badge,
/// the popover's rail and its `N alerts` reading the same list for the same inputs.
@MainActor enum ActiveWarningsTests {
    static func run() async throws {
        try nothingActiveCountsNothing()
        try thermalLightsCPU()
        try eachLowLimitCounts()
        try aRunOutEpisodeMakesAgentsAmber()
        try theTargetIsTheMostSeverePage()
        try await everySurfaceShowsTheSameCount()
        try switchedOffTheRailKeepsTodaysMarks()
        print("PASS: 7 alert count checks (none, thermal on CPU, each low limit, run-out amber, target, surfaces agree, switch off)")
    }

    private static func limit(_ window: String, _ left: Double, _ tool: AgentTool = .claudeCode) -> AttentionLimit {
        AttentionLimit(tool: tool, window: window, percentLeft: left)
    }

    private static func nothingActiveCountsNothing() throws {
        let calm = ActiveWarnings(AttentionInputs(thermal: .fair, limits: [limit("5-hour", 41)]), locked: false)
        try check(calm.count == 0 && calm.worst == nil && calm.target == nil, "a calm Mac, fair warmth and a limit with room count nothing")
        try check(PopoverPage.allCases.allSatisfy { calm.severity(of: $0) == .normal }, "every page is normal")
    }

    private static func thermalLightsCPU() throws {
        let hot = ActiveWarnings(AttentionInputs(thermal: .serious), locked: false)
        try check(hot.count == 1 && hot.severity(of: .cpu) == .warning && hot.target == .cpu, "a serious Mac is one warning, on CPU")
        let both = ActiveWarnings(AttentionInputs(cpu: .warning, thermal: .critical), locked: false)
        try check(both.count == 2 && both.severity(of: .cpu) == .critical, "thermal counts beside CPU, and its critical wins CPU's dot")
    }

    private static func eachLowLimitCounts() throws {
        let two = ActiveWarnings(AttentionInputs(limits: [limit("5-hour", 7), limit("Weekly", 9.5, .codex), limit("Weekly", 41)]), locked: false)
        try check(two.count == 2 && two.severity(of: .agents) == .warning, "two low limits count 2; one with room counts nothing")
        try check(ActiveWarnings(AttentionInputs(limits: [limit("5-hour", 10)]), locked: false).count == 1, "10% left is low")
        let spent = ActiveWarnings(AttentionInputs(limits: [limit("5-hour", 0.3), limit("5-hour", 6, .codex)]), locked: false)
        try check(spent.severity(of: .agents) == .critical && spent.all.first?.severity == .critical,
                  "a limit whose figure reads 0% is critical, and listed first")
    }

    private static func aRunOutEpisodeMakesAgentsAmber() throws {
        let inputs = AttentionInputs(limits: [limit("5-hour", 34), limit("Weekly", 62, .codex)],
                                     runOuts: [AttentionRunOut(tool: .claudeCode, window: "5-hour")])
        let fired = ActiveWarnings(inputs, locked: false)
        try check(fired.count == 1 && fired.severity(of: .agents) == .warning && fired.target == .agents,
                  "a fired run-out episode with every limit above 10% is one amber warning on Agents")
        try check(AttentionRules.lines(inputs).isEmpty, "it adds no Needs attention line")
    }

    private static func theTargetIsTheMostSeverePage() throws {
        let disk = ActiveWarnings(AttentionInputs(cpu: .warning, disk: .critical, limits: [limit("5-hour", 4)]), locked: false)
        try check(disk.count == 3 && disk.worst == .critical && disk.target == .disk, "the critical disk leads, past a warning on CPU")
        let tie = ActiveWarnings(AttentionInputs(memory: .warning, disk: .warning, runOuts: [AttentionRunOut(tool: .codex, window: "Weekly")]),
                                 locked: false)
        try check(tie.target == .ram, "among equals, the leftmost tab (CPU, RAM, Agents, Disk)")
        let limitFirst = ActiveWarnings(AttentionInputs(cpu: .warning, limits: [limit("5-hour", 0)]), locked: false)
        try check(limitFirst.target == .agents, "a spent limit outranks a CPU warning")
    }

    /// AC-P2, AC-PO3: one `AppState` feeds Overview's badge; the popover built from the same readings feeds its rail and `N alerts`.
    private static func everySurfaceShowsTheSameCount() async throws {
        let engine = ScriptedProcessEngine()
        let storage = FakeStorageEngine()
        let state = AppState(processEngine: engine, storageEngine: storage)
        let capacity = FfiDiskCapacity(name: "Fixture", mountPoint: "/", totalBytes: 1_000, availableBytes: 100)
        await storage.use(capacity: capacity)
        await state.storage.refreshCapacity().value
        let gib: UInt64 = 1 << 30
        state.apply(ResourceHistoryTests.snapshot(10, [], cpu: 95, used: 20 * gib, total: 24 * gib, pressure: .warning))
        let now = Date()
        let badge = state.activeWarnings(now: now, locked: false)
        try check(badge.count == 3 && badge.target == .cpu && badge.severity(of: .disk) == .warning,
                  "the badge counts critical CPU, memory pressure and the disk at 90%")

        let usage = state.systemUsage
        var popover = PopoverReadings(usage: usage, groups: nil, sessions: nil, disk: capacity, diskAlmostFull: false, lastScan: nil,
                                      thermal: state.statsFacts.thermal.level, warningLimits: state.overviewAttentionInputs(now: now).limits,
                                      runOuts: state.firedRunOuts, now: now)
        popover.alertCountOn = true
        let alerts = popover.alerts()
        try check(alerts == badge && alerts.count == badge.count && alerts.target == badge.target,
                  "the popover's N alerts, its target and the badge are one list")
        for page in [PopoverPage.cpu, .ram, .disk] {
            let mark: PopoverRailMark = badge.severity(of: page) == .critical ? .critical : .warning
            try check(popover.railMark(page) == mark, "the rail's \(page.title) mark is the badge's warning on that page")
        }
        try check(popover.railMark(.agents) == nil && popover.railMark(.network) == nil, "a page with no warning carries none")
        state.stop()

        // With limits, thermal and an episode: the tiles' windows give the popover the list the window's reading gives Overview.
        func window(_ label: String, _ left: Double) -> AgentLimitWindow { AgentLimitWindow(label: label, percentLeft: left, resetsIn: "2h") }
        let tiles = [AgentLimitTile(tool: .claudeCode, windows: [window("5-hour", 7), window("Weekly", 41)]),
                     AgentLimitTile(tool: .codex, windows: [window("5-hour", 9.5)])]
        let runOut = AttentionRunOut(tool: .claudeCode, window: "Weekly")
        let shared = AttentionInputs(cpu: .normal, memory: .normal, disk: .normal, thermal: .serious,
                                     limits: [limit("5-hour", 7), limit("Weekly", 41), limit("5-hour", 9.5, .codex)], runOuts: [runOut])
        var withLimits = PopoverReadings(usage: calmUsage, groups: nil, sessions: [], disk: nil, diskAlmostFull: false, lastScan: nil,
                                         limits: tiles, thermal: .serious, runOuts: [runOut])
        withLimits.alertCountOn = true
        try check(withLimits.attentionInputs == shared, "the popover reads the same inputs")
        try check(withLimits.alerts() == ActiveWarnings(shared, locked: false) && withLimits.alerts().count == 4,
                  "thermal, two low limits and the episode: 4 alerts on every surface")
        try check(withLimits.railMark(.cpu) == .warning && withLimits.railMark(.agents) == .warning, "thermal lights CPU's mark")
    }

    private static let calmUsage = FfiSystemUsage(cpuPercent: 20, cpuWarmingUp: false, memoryUsedBytes: nil, memoryTotalBytes: nil,
                                                  memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [],
                                                  cpuBrand: nil, logicalCores: nil, loadAverage: nil, swapUsedBytes: nil, swapTotalBytes: nil,
                                                  memoryPressure: .normal, network: nil, networkWarmingUp: false)

    /// With the switch off the rail keeps today's marks: thermal says nothing on CPU and a spent limit stays a warning.
    private static func switchedOffTheRailKeepsTodaysMarks() throws {
        func window(_ label: String, _ left: Double) -> AgentLimitWindow { AgentLimitWindow(label: label, percentLeft: left, resetsIn: "2h") }
        var readings = PopoverReadings(usage: calmUsage, groups: nil, sessions: [], disk: nil, diskAlmostFull: false, lastScan: nil,
                                       limits: [AgentLimitTile(tool: .claudeCode, windows: [window("5-hour", 0)])], thermal: .critical)
        readings.alertCountOn = false
        try check(readings.railMark(.cpu) == .fine && readings.railMark(.agents) == .warning, "off: today's marks")
        readings.alertCountOn = true
        try check(readings.railMark(.cpu) == .critical && readings.railMark(.agents) == .critical, "on: thermal and a spent limit")
    }
}
