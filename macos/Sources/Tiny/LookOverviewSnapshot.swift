#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The look v2 Overview in the window's shape (task 08, A11), with two fixtures the data scenes do not
/// cover. `overview-empty`: the first moment of a run, nothing read yet (`Collecting data…`, `—` and an empty Storage, Cleanup
/// not scanned, no agents). `overview-worst`: every state at once on the worst data the page can be fed (names past every
/// column, 100% CPU, memory pressure critical, a full disk, rates past the unit, a scan with many ticked categories, a limit nearly
/// spent). Test-only sample values fed through the app's read paths; nothing reads this Mac. A scene is a render, not the running app.
extension Main {
    static let lookOverviewScenes: Set<SnapshotScene> = Set([.lookOverviewEmpty, .lookOverviewWorst, .lookOverviewPartial]).union(overviewDashboardScenes)

    /// The card dashboard's scenes: results, never scanned (the map's preview), scanning, the worst data, one column (740 pt wide), no agents
    /// with a folder macOS refused, a relaunch with yesterday's figure kept from before per-card figures were (`overview-dashboard-last-scan`:
    /// the Smart Clean card and the sidebar's Smart Clean row read it, the map is the preview), and a relaunch three days after a scan with its
    /// cards kept (`overview-dashboard-relaunch`: the kept map and lists, spec D17). Renders, not the running app.
    static let overviewDashboardScenes: Set<SnapshotScene> = [.overviewDashboard, .overviewDashboardNever, .overviewDashboardScanning,
                                                              .overviewDashboardWorst, .overviewDashboardOneColumn, .overviewDashboardBare,
                                                              .overviewDashboardLastScan, .overviewDashboardRelaunch]

    /// `overview-partial`: Storage's split with the disk's used and free parts only (neither the Apps nor the System read is in) and
    /// Memory refused, `Unavailable` in its lane, on the fixture Mac (map cell Overview / Partial).
    @MainActor static func renderLookOverview(_ scene: SnapshotScene, to url: URL) async throws {
        if overviewDashboardScenes.contains(scene) { try await renderOverviewDashboard(scene, to: url); return }
        let state: AppState
        switch scene {
        case .lookOverviewEmpty: state = try LookOverviewFixture.empty()
        case .lookOverviewPartial: state = try await NewLookPageFixture.state(hot: false, fault: .memoryRefused, splitRead: false)
        default: state = try await LookOverviewFixture.worst()
        }
        state.screen = .overview
        try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false), size: NSSize(width: 1180, height: 760), to: url,
                                       pageScrolls: true)
        print("Rendered \(scene.rawValue) to \(url.path)")
    }
}

extension Main {
    /// The card dashboard at the window's default size (`WindowLayout.default*`, 1440 × 850 while the size policy is off; `TINY_SNAPSHOT_SIZE`
    /// renders another), the one-column scene at 740 wide.
    @MainActor static func renderOverviewDashboard(_ scene: SnapshotScene, to url: URL) async throws {
        let state: AppState
        switch scene {
        case .overviewDashboardNever: state = try await LookOverviewFixture.worst(scan: .never)
        case .overviewDashboardScanning: state = try await LookOverviewFixture.worst(scan: .scanning)
        case .overviewDashboardWorst: state = try await LookOverviewFixture.worst()
        case .overviewDashboardBare: state = try await LookOverviewFixture.worst(scan: .refused, agents: false)
        case .overviewDashboardLastScan:
            // What a launch finds on disk: yesterday's full scan, kept by `CleanLastScan`; the state reads it as the app does at launch.
            CleanLastScan(bytes: 16_600_000_000, isLowerBound: true, finishedAt: Date().addingTimeInterval(-26 * 60 * 60)).save(to: Main.cleanDefaults)
            state = try await NewLookPageFixture.state(hot: false, scansClean: false)
        case .overviewDashboardRelaunch: state = try await LookOverviewFixture.relaunched()
        default: state = try await NewLookPageFixture.state(hot: false)
        }
        state.screen = .overview
        let width: CGFloat = scene == .overviewDashboardOneColumn ? 740 : CGFloat(WindowLayout.defaultWidth)
        // The dashboard is longer than the window and scrolls under the toolbar (spec D10).
        try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false),
                                       size: NSSize(width: width, height: WindowLayout.defaultHeight), to: url, pageScrolls: true)
        print("Rendered \(scene.rawValue) to \(url.path)")
    }
}

enum LookOverviewFixture {
    /// What the dashboard scenes ask of Smart Clean: not scanned, a scan that stalls mid-way, every card ticked, or a scan that macOS
    /// refused two folders of.
    enum DashboardScan { case never, scanning, ticked, refused }

    private static let gibibyte = Double(1 << 30)
    private static let cores: UInt32 = 12
    private static let now = Date()
    /// Eight minutes at the record's 10 s pace: under the 15 minute step, so `Since` shows and the axis reads 8 minutes.
    static let machineSamples = 8 * 6

    @MainActor private static func baseState(disk: FfiDiskCapacity?, engine: any ProcessEngine, limits: AgentLimitReads,
                                             clean: any CleanEngine = DisplayCleanEngine(data: .matrix, protection: .rules(ReviewFixture.rules()))) throws -> AppState {
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-overview-v2-\(ProcessInfo.processInfo.processIdentifier)")
        try FileManager.default.createDirectory(at: markers, withIntermediateDirectories: true)
        let state = AppState(processEngine: engine, cleanEngine: clean,
                             storageEngine: DisplayStorageEngine(capacity: disk), uninstallEngine: DisplayUninstallEngine(listing: .stalls),
                             markerDirectory: markers, cleanDefaults: Main.cleanDefaults, limitReader: { tools in
                                 var reads = limits
                                 reads.tools = tools
                                 return reads
                             })
        state.readsAgents = true
        state.sidebarWidth = AppState.clampSidebar(ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SIDEBAR_WIDTH"].flatMap(Double.init) ?? 200)
        return state
    }

    /// Nothing read: no sample, no machine record, no disk, no scan, no limits.
    @MainActor static func empty() throws -> AppState {
        try baseState(disk: nil, engine: LookOverviewWorstEngine(), limits: AgentLimitReads())
    }

    /// The worst data: see the file's note. Six hours of machine record are not needed, eight minutes show the lines at their peaks, and `Since`.
    @MainActor static func worst(scan: DashboardScan = .ticked, agents: Bool = true) async throws -> AppState {
        let disk = FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/System/Volumes/Data", totalBytes: 494_000_000_000, availableBytes: 2_100_000_000)
        let limits = AgentLimitReads(claudeCode: .reading(AgentLimitReading(tool: .claudeCode, windows: [
            .init(minutes: 300, usedPercent: 96, resetsAt: now.addingTimeInterval(1800)),
            .init(minutes: 10080, usedPercent: 99, resetsAt: now.addingTimeInterval(3 * 86_400))], readAt: now)),
                                     codex: .reading(AgentLimitReading(tool: .codex, windows: [
            .init(minutes: 300, usedPercent: 23, resetsAt: now.addingTimeInterval(9000))], readAt: now)))
        let cleanEngine: any CleanEngine = switch scan {
        case .scanning: DisplayCleanEngine(data: .matrix, protection: .rules(ReviewFixture.rules()), stallsScan: true)
        case .refused: CleanCardsLiveEngine(found: LookSmartCleanShot.all[.lookSmartCleanResultsRefused]?.scene(SmartCleanFixture.busy) ?? [])
        case .never, .ticked: DisplayCleanEngine(data: .matrix, protection: .rules(ReviewFixture.rules()))
        }
        let state = try baseState(disk: disk, engine: LookOverviewWorstEngine(populated: true), limits: limits, clean: cleanEngine)
        state.readsAgents = agents
        for _ in 0..<LookOverviewWorstEngine.reads {
            state.requestRefresh()
            await state.waitForRefresh()
        }
        await state.refreshLimits()
        await state.storage.refreshCapacity().value
        switch scan {
        case .never: break
        case .scanning:
            // The scan reports its first category and waits: the render catches it mid-way.
            _ = state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
            try await Task.sleep(for: .seconds(1))
        case .refused:
            await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        case .ticked:
            await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
            // Every card ticked: more categories than the page names, so Cleanup ends in `+N more` (a fixture's ticks, nothing is cleaned).
            let basis = state.clean.cachedHeadroomBasis
            for card in SmartCleanCards.make(clean: state.clean, basis: basis).cards where !card.isSelected { state.clean.toggle(card: card.id) }
        }
        let clock = FixtureClock(start: now.addingTimeInterval(-Double(machineSamples - 1) * MachineRecord.sampleInterval))
        let recorder = MachineRecorder(engine: LookOverviewWorstMachine(clock: clock, disk: disk, start: now), now: { clock.now },
                                       battery: { .absent }, regions: [], diskStore: nil, dayStore: nil)
        for _ in 0..<machineSamples {
            await recorder.sampleOnce()
            clock.advance(MachineRecord.sampleInterval)
        }
        state.machine = recorder
        // The split's two reads, with System bigger than the disk's used space once Apps are added (the bar shrinks them together).
        state.lookStorage.remember(apps: 300_000_000_000)
        state.lookStorage.use(system: 260_000_000_000, at: Date())
        return state
    }

    /// A relaunch three days after a scan that kept Smart Clean's start ticks (some cards blue, some in their tone): a first state scans and
    /// keeps its result in the scene's defaults, the kept result is dated three days back, and a second state reads it as a relaunch does,
    /// with no scan this session (spec D17).
    @MainActor static func relaunched() async throws -> AppState {
        let scanned = try await worst(scan: .never)
        await scanned.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        guard let kept = scanned.clean.lastScan else { throw NoKeptScan() }
        CleanLastScan(bytes: kept.bytes, isLowerBound: kept.isLowerBound, finishedAt: Date().addingTimeInterval(-3 * 86_400),
                      isUpperBound: kept.isUpperBound, cards: kept.cards).save(to: Main.cleanDefaults)
        return try await worst(scan: .never)
    }

    struct NoKeptScan: Error {}

    /// The Mac's reads at their worst: 100% CPU, 23.9 of 24 GB with critical pressure, 987 MB/s down and 456 KB/s up.
    static func usage() -> FfiSystemUsage {
        var usage = NewLookProcessEngine.usage(cpu: 100, memoryGiB: 23.9, downMB: 987.654, hot: true)
        usage.memoryPressure = .critical
        usage.network = FfiNetworkThroughput(receivedBytesPerSecond: 987_654_321, sentBytesPerSecond: 456_789)
        return usage
    }
}

/// The process reads of the two fixtures: none for `empty` (it is never asked), twelve of the same long names for `worst`.
actor LookOverviewWorstEngine: ProcessEngine {
    static let reads = 3
    private let populated: Bool
    private var served = 0

    init(populated: Bool = false) { self.populated = populated }

    private static let names = [
        "Visual Studio Code – Insiders Extension Host (Renderer) with a name that goes on", "Google Chrome Helper (GPU) (Renderer) (Alerts)",
        "claude", "Discord", "com.apple.WebKit.GPU.xpc.service.with.a.very.long.bundle.identifier", "W", "Xcode", "codex", "Spotify", "Notion",
    ]

    func list() async throws -> FfiProcessSnapshot {
        guard populated else { throw FfiError.Io(detail: "Nothing is read in this fixture.") }
        served += 1
        var rows: [FfiProcessInfo] = []
        var pid: UInt32 = 1000
        for (index, name) in Self.names.enumerated() {
            rows.append(FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: 1, startTime: 1_763_000_000 + UInt64(pid),
                                       cpuPercent: Float(400 - index * 37), cpuMeasured: true, memoryBytes: UInt64((12 - Double(index)) * 1.1 * 1_073_741_824),
                                       executablePath: index == 2 ? NSHomeDirectory() + "/.local/bin/claude" : "/Applications/\(name).app/Contents/MacOS/\(name)",
                                       refusal: nil))
            pid += 1
        }
        // Thousands of background processes: the count past three digits.
        while rows.count < 12_345 {
            rows.append(FfiProcessInfo(pid: pid, name: "daemon\(pid)", user: "root", isCurrentUser: false, parentPid: 1, startTime: 1_763_000_000,
                                       cpuPercent: 0.05, cpuMeasured: true, memoryBytes: 8_000_000, executablePath: "/usr/libexec/daemon\(pid)", refusal: nil))
            pid += 1
        }
        return FfiProcessSnapshot(processes: rows, sampledAt: UInt64(Date().timeIntervalSince1970), cpuMeasured: true, systemUsage: LookOverviewFixture.usage())
    }

    func detail(_ identity: ProcessIdentity) async throws -> FfiProcessDetail { throw FfiError.Io(detail: "Not part of the fixture.") }
    func listeners() async throws -> FfiListeners { throw FfiError.Io(detail: "Not part of the fixture.") }
    func workingDirectories(_ pids: [UInt32]) async -> [UInt32: String] { pids.contains(1002) ? [1002: NSHomeDirectory() + "/Developer/tinysift"] : [:] }
}

/// Eight minutes at their peaks: CPU pinned near 100, memory near the top, download in the hundreds of MB/s.
private struct LookOverviewWorstMachine: MachineEngine {
    let clock: FixtureClock
    let disk: FfiDiskCapacity
    let start: Date

    func machineUsage() async -> FfiSystemUsage {
        let index = await MainActor.run { Int((clock.now.timeIntervalSince(start) / MachineRecord.sampleInterval).rounded()) + LookOverviewFixture.machineSamples - 1 }
        var usage = LookOverviewFixture.usage()
        usage.cpuPercent = Float(min(100, 88 + 12 * abs(sin(Double(index) * 0.4))))
        usage.memoryUsedBytes = UInt64((21 + 2.9 * abs(sin(Double(index) * 0.2))) * Double(1 << 30))
        let down = 600_000_000 + 387_000_000 * abs(sin(Double(index) * 0.5))
        usage.network = FfiNetworkThroughput(receivedBytesPerSecond: UInt64(down), sentBytesPerSecond: UInt64(300_000 + 150_000 * abs(sin(Double(index)))))
        return usage
    }

    func diskCapacity() async -> FfiDiskCapacity? { disk }
}
#endif
