import Foundation
import TinyEngine

/// The Monitor settings that act on the app (MO1 to MO3): the store reaches the sampling
/// loop's pace and the live history, a network rate shows the chosen unit, the sidebar and the search list the same pages, and a page
/// switched off while on screen yields to Overview. The 5-minute rules at each pace are in `ResourceHistoryTests`.
@MainActor enum MonitorSettingsTests {
    static func run() async throws {
        try await theStoreReachesThePaceAndTheHistory()
        try networkReadingsShowTheChosenUnit()
        try await sidebarSwitchesFilterTheSidebarAndTheSearch()
        try await aPageSwitchedOffWhileOnScreenYieldsToOverview()
        try sentencesStateTheRateChosen()
        print("PASS: 5 Monitor settings checks (the store paces the totals and leaves the history, the unit reaches the sidebar row, switches filter the sidebar and the search, Overview takes over from a hidden page, the sentences name the list's 25 s)")
    }

    /// MO1 with SP96: the sentences about the list state its fixed 25 s pace, whatever `Update readings every` says.
    private static func sentencesStateTheRateChosen() throws {
        let phrase = "every 25 seconds"
        try check(ResourceSeries.everyInterval == phrase, "the list's pace reads \"\(phrase)\"")
        let listener = FfiListener(port: 80, address: "*", pid: 1, process: nil, refusal: nil, actionable: false)
        try check(PortsDisplay.blockedReason(listener) == "Not in the current process sample, which updates \(phrase).", "the ports sentence")
        let row = FfiProcessInfo(pid: 9, name: "Safari", user: "me", isCurrentUser: true, parentPid: nil, startTime: 1, cpuPercent: nil,
                                 cpuMeasured: false, memoryBytes: nil, executablePath: nil, refusal: nil)
        let notice = ActionCopy.notice(.stillRunning, process: row, kind: .force)
        try check(notice.text.hasSuffix("The list updates \(phrase)."), "the Force Quit notice")
    }

    private static func make() -> (AppState, AppSettings, () -> Void) {
        let name = "tinysift-monitor-settings-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        let settings = AppSettings(defaults: defaults)
        let state = AppState(processEngine: ScriptedProcessEngine(), cleanDefaults: defaults, settings: settings)
        return (state, settings, { state.stop(); defaults.removePersistentDomain(forName: name) })
    }

    /// Waits for the observation to land; it hops to the main actor, so a check yields until the effect shows or gives up.
    private static func settle(_ done: () -> Bool) async {
        for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// MO1 with SP96: the store's pace sets the totals' tick only; the history and the culprits, which move with the 25 s process
    /// reads, keep their samples and their rules through every change.
    private static func theStoreReachesThePaceAndTheHistory() async throws {
        let (state, settings, cleanup) = make()
        defer { cleanup() }
        state.statsRegions = [.cpu]
        state.apply(ResourceHistoryTests.snapshot(10, [], cpu: 10, used: 100))
        try check(state.history.cpu.samples.count == 1 && state.culprits.samples.count == 1, "the history and the culprits hold the sample")
        for pace in [1, 5] {
            settings.refreshInterval = pace
            try? await Task.sleep(for: .milliseconds(50))
            try check(ResourceSeries.sampleInterval == 25 && ResourceSeries.gapThreshold == 75, "\(pace) s: the process pace and its gap rule stay")
            try check(state.history.cpu.samples.count == 1 && state.culprits.samples.count == 1, "\(pace) s: no sample is dropped")
        }
        settings.reset()
        settings.refreshInterval = 2
    }

    /// MO2: the sidebar's Network row is the one live figure the state formats itself; the popover and the pages carry the unit on
    /// their readings (`MenuBarPopoverTests`, `ResourceFormatTests`).
    private static func networkReadingsShowTheChosenUnit() throws {
        let (state, settings, cleanup) = make()
        defer { cleanup() }
        let usage = FfiSystemUsage(cpuPercent: 38, cpuWarmingUp: false, memoryUsedBytes: 500, memoryTotalBytes: 1_000, memoryAppsBytes: nil,
                                   memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil,
                                   loadAverage: nil, swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: .normal,
                                   network: FfiNetworkThroughput(receivedBytesPerSecond: 1_000_000, sentBytesPerSecond: 200_000), networkWarmingUp: false)
        state.apply(FfiProcessSnapshot(processes: [], sampledAt: 10, cpuMeasured: true, systemUsage: usage))
        try check(state.sidebarValue(of: .network) == ResourceFormat.rate(1_200_000, unit: .bytes), "MB/s by default")
        settings.networkUnit = .bits
        try check(state.sidebarValue(of: .network) == ResourceFormat.rate(1_200_000, unit: .bits), "Mbps once chosen, with no new sample")
        let popover = PopoverReadings(usage: usage, groups: nil, sessions: nil, disk: nil, diskAlmostFull: false, lastScan: nil, settings: settings)
        try check(popover.downloadFigure == ResourceFormat.rate(1_000_000, unit: .bits) && popover.railValue(.network) == ResourceFormat.rate(1_200_000, unit: .bits),
                  "the popover's figures and rail follow")
        let scale = MachineReadingText.rateScale(peak: 12_400_000, unit: .bits)
        try check(scale == 12_500_000 && MachineReadingText.rateLabels(top: scale, unit: .bits).last == ResourceFormat.rate(12_500_000, unit: .bits),
                  "a bit chart tops at 1, 2 or 5 of its own unit (100 Mbps), and its labels say so")
        try check(MachineReadingText.rateScale(peak: nil, unit: .bits) == 125_000 && MachineReadingText.rateScale(peak: 130_000, unit: .bits) == 250_000,
                  "the floor is 1 Mbps")
    }

    private final class BatteryEngine: MachineEngine, @unchecked Sendable {
        func machineUsage() async -> FfiSystemUsage {
            FfiSystemUsage(cpuPercent: 10, cpuWarmingUp: false, memoryUsedBytes: nil, memoryTotalBytes: nil, memoryAppsBytes: nil, memoryWiredBytes: nil,
                           memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil, loadAverage: nil, swapUsedBytes: nil,
                           swapTotalBytes: nil, memoryPressure: nil)
        }
        func diskCapacity() async -> FfiDiskCapacity? { nil }
    }

    private static func sidebarSwitchesFilterTheSidebarAndTheSearch() async throws {
        let (state, settings, cleanup) = make()
        defer { cleanup() }
        let recorder = MachineRecorder(engine: BatteryEngine(), battery: { .reading(BatteryReading(percent: 80, state: .onBattery, minutes: 120)) })
        await recorder.sampleOnce()
        state.machine = recorder
        // Browsers is listed since 0.10.0, where every build draws look v2's region `browsers`.
        let all: [AppState.Screen] = [.overview, .cpu, .memory, .agents, .smartClean, .largeFiles, .browsers, .storage]
        let switchable = NavigationSections.switchable(hasBattery: true)
        try check(state.listedScreens == all && switchable == [.cpu, .memory, .agents, .largeFiles, .browsers, .storage],
                  "untouched, the sidebar lists every page and Monitor has a switch for each that can go")
        try check(NavigationSections.switchable(hasBattery: false) == switchable
                  && switchable.map(\.title) == ["CPU", "RAM", "Agents", "Large Files", "Browsers", "Storage"],
                  "HN1: no Network or Battery switch, even on a Mac with a battery; the sidebar's own titles")
        for page in switchable {
            settings.hiddenSidebarPages = NavigationSections.hidden([], setting: page, listed: false)
            let expected = all.filter { $0 != page }
            try check(state.listedScreens == expected, "\(page.rawValue) off leaves the sidebar and nothing else")
            try check(state.searchSources(locked: false).pages.map(\.screen) == expected + (page == .storage ? [] : [.apps]), "\(page.rawValue) off updates search and its Applications entry")
        }
        settings.hiddenSidebarPages = Set(switchable).union([.apps])
        try check(state.listedScreens == [.overview, .smartClean], "with every switch off, Overview and Smart Clean stay")
        settings.hiddenSidebarPages = [.overview, .smartClean]
        try check(state.listedScreens == all, "Overview and Smart Clean cannot be switched off")
        settings.hiddenSidebarPages = []
        try check(state.searchSources(locked: false).pages.map(\.title) == (all + [.apps]).map { state.title(of: $0) }, "the search names pages as the sidebar does")
    }

    private static func aPageSwitchedOffWhileOnScreenYieldsToOverview() async throws {
        let (state, settings, cleanup) = make()
        defer { cleanup() }
        state.screen = .cpu
        settings.hiddenSidebarPages = [.network]
        state.settingsChanged()
        try check(state.screen == .cpu, "switching off another page leaves the one on screen")
        settings.hiddenSidebarPages = [.network, .cpu]
        await settle { state.screen == .overview }
        try check(state.screen == .overview, "the page on screen, switched off, gives way to Overview (through the store's own change)")
        state.openFromPopover("gone", on: .cpu)
        state.settingsChanged()
        try check(state.screen == .cpu, "the popover's Open still opens CPU while it is off in the sidebar")
        state.openAgents(.session("claude:1:2"))
        settings.hiddenSidebarPages = [.network, .cpu, .battery]
        state.settingsChanged()
        try check(state.screen == .agents, "a change to other pages does not move a page that was opened from elsewhere")
        settings.hiddenSidebarPages = [.network, .cpu, .battery, .agents]
        state.settingsChanged()
        try check(state.screen == .overview, "switching it off while it is on screen does")
        state.screen = .memory
        settings.reset()
        state.settingsChanged()
        try check(state.screen == .memory, "Reset all settings shows every page again and moves nothing")
    }
}
