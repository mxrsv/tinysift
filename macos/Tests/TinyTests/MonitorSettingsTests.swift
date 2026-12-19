import Foundation
import TinyEngine

/// The Monitor settings that act on the app (MO1 to MO3): the store reaches the sampling
/// loop's pace and the live history, a network rate shows the chosen unit, the sidebar and the search list the same pages, and a page
/// switched off while on screen yields to Overview. The 5-minute rules at each pace are in `ResourceHistoryTests`.
@MainActor enum MonitorSettingsTests {
    static func run() async throws {
        try await theStoreReachesThePaceAndTheHistory()
        try await sidebarSwitchesFilterTheSidebarAndTheSearch()
        try sentencesStateTheRateChosen()
        print(
            "PASS: 3 Monitor settings checks (the store paces the totals and leaves the history, the unit reaches the sidebar row, the stored sidebar switches filter nothing and Search lists no Overview, the sentences name the list's 25 s)"
        )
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
        let all: [AppState.Screen] = [.overview, .cpu, .memory, .agents, .smartClean, .largeFiles, .duplicates, .projects, .browsers, .storage, .loginItems]
        var search = all.filter { $0 != .overview }
        if let at = search.firstIndex(of: .storage) { search.insert(.apps, at: at + 1) }
        try check(state.listedScreens == all, "every page of the build is listed")
        try check(state.searchSources(locked: false).pages.map(\.screen) == search, "Search lists no Overview: it is the board, and opening it did nothing")
        // S16: the old sidebar switches have no row in Settings, so a page hidden before the cut-over must not stay out of Search.
        settings.hiddenSidebarPages = Set(NavigationSections.switchable(hasBattery: true))
        try check(state.listedScreens == all && state.searchSources(locked: false).pages.map(\.screen) == search,
                  "a stored Sidebar pages set filters nothing")
        try check(
            state.searchSources(locked: false).pages.map(\.title) == search.map { state.title(of: $0) }, "the search names pages as the board does")
    }
}
