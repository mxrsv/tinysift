#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The new look's pages in the real window (`ProcessesView`) on a fixture Mac, so a render can sit beside the mock at the same size
/// (`TINY_SNAPSHOT_SIZE=1024x640`, `1180x760`, `1440x850`; 1180 × 760 by default). Test-only: the processes, the 20 minutes of
/// machine history, the agent limits, the disk and the Storage split are sample values fed through the app's own read paths
/// (`requestRefresh`, `MachineRecorder.sampleOnce`, `refreshLimits`); nothing reads this Mac and nothing is written to its stores.
/// A scene is a render, not the running app.
extension Main {
    static let newLookPageScenes: Set<SnapshotScene> = [.newLookOverview, .newLookOverviewHot, .newLookMemory, .newLookCPU, .newLookCleanup,
                                                        .newLookOverviewReal, .newLookMemoryReal, .newLookCPUReal]

    @MainActor static func renderNewLookPage(_ scene: SnapshotScene, to url: URL) async throws {
        if [.newLookOverviewReal, .newLookMemoryReal, .newLookCPUReal].contains(scene) {
            let state = try await NewLookRealFixture.state()
            state.screen = scene == .newLookMemoryReal ? .memory : scene == .newLookCPUReal ? .cpu : .overview
            try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false), size: NSSize(width: 1180, height: 760), to: url)
            print("Rendered \(scene.rawValue) on the real-shaped Mac to \(url.path)")
            return
        }
        if scene == .newLookCleanup {
            try await render(LookCleanupGallery().lookAppearance(), size: NSSize(width: 1060, height: 560), to: url)
            return
        }
        let hot = scene == .newLookOverviewHot
        let state = try await NewLookPageFixture.state(hot: hot)
        state.screen = switch scene {
        case .newLookMemory: .memory
        case .newLookCPU: .cpu
        default: .overview
        }
        try await render(ProcessesView(state: state, startsPolling: false), size: NSSize(width: 1180, height: 760), to: url)
        print("Rendered \(scene.rawValue) on the fixture Mac to \(url.path)")
    }
}

/// Renders like `render(_:size:to:)`, but in a window with the app's titlebar (`.hiddenTitleBar`: full-size content under a transparent
/// titlebar, 32 pt of safe area at its top), so the page gets the height the running app gives it, not the whole window a borderless
/// scene gives. Fails when a page scrolls at 1180 × 760 or larger: Overview, Memory and CPU fit their window there (NL-F12, NL-U41).
@MainActor func renderInTitledWindow(_ view: some View, size: NSSize, to url: URL) async throws {
    let parts = ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SIZE"]?.split(separator: "x").compactMap { Double($0) }
    let size = if let parts, parts.count == 2, parts.allSatisfy({ $0.isFinite && (320...3000).contains($0) }) {
        NSSize(width: parts[0], height: parts[1])
    } else { Main.snapshotWindow(size) }
    // The view fills the window; the hosting view must not grow the window by the titlebar's safe area (the window is `size`, as the
    // owner's 1180 × 760 is the whole window).
    let host = NSHostingView(rootView: view.frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.windowCompact, size.width < WindowLayout.compactWidth).environment(\.playsEntryMotion, false))
    host.sizingOptions = []
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = host
    window.setContentSize(size)
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .seconds(1))
    try withExtendedLifetime(window) {
        host.layoutSubtreeIfNeeded()
        print("Window \(Int(window.frame.width)) × \(Int(window.frame.height)) pt")
        var scrollers: [NSScrollView] = [], pending: [NSView] = [host]
        while let view = pending.popLast() {
            if let scroll = view as? NSScrollView { scrollers.append(scroll) }
            pending += view.subviews
        }
        let wide = scrollers.filter { ($0.documentView?.frame.width ?? 0) > $0.contentSize.width + 1 }
        // A list that scrolls inside its card (`LookTable.scrolls`) overflows by design; the page's own scroll view is the one that must not.
        let tall = scrollers.filter { ($0.documentView?.frame.height ?? 0) > $0.contentSize.height + 1 && $0.enclosingScrollView == nil }
        for scroll in tall {
            print("Vertical overflow: content \(Int(scroll.documentView?.frame.height ?? 0)) pt in \(Int(scroll.contentSize.height)) pt")
        }
        print("Titlebar \(Int(window.frame.height - window.contentLayoutRect.height)) pt. Scroll views: \(scrollers.count), with horizontal overflow: \(wide.count)")
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileWriteUnknown) }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: url, options: .atomic)
        if size.height >= 760, !tall.isEmpty { throw NewLookRealFixture.Failure.scrolls }
    }
}

/// Cleanup's six states side by side (NL-F61, AC-O4), each as `LookCleanupCard` draws it.
private struct LookCleanupGallery: View {
    var body: some View {
        // Real card ids: the card draws each row's tile from its id (`LookCategoryMark`).
        let samples = [("user-caches", "App Caches", 892_000_000), ("browser-caches", "Browser Caches", 428_000_000),
                       ("logs", "Logs & Crash Reports", 312_000_000), ("trash", "Trash", 196_000_000)]
        let rows = samples.map { LookCleanup.Row(id: $0.0, name: $0.1, figure: CleanFigure(bytes: UInt64($0.2)), symbol: SmartCleanGroupSymbol.of($0.0)) }
        let states: [LookCleanup] = [
            LookCleanup(fixture: .found, rows: rows, found: "1.8 GB"),
            LookCleanup(fixture: .notScanned(lastScan: "Last scan found 1.8 GB, 3 days ago."), rows: [], found: nil),
            LookCleanup(fixture: .notScanned(lastScan: nil), rows: [], found: nil),
            LookCleanup(fixture: .scanning(soFar: "1.2 GB"), rows: [], found: nil),
            LookCleanup(fixture: .failed, rows: [], found: nil),
            LookCleanup(fixture: .nothing, rows: [], found: nil),
        ]
        // Three a row, at the right column's width in a 1180 × 760 window.
        Grid(alignment: .topLeading, horizontalSpacing: LookFrame.gap, verticalSpacing: LookFrame.gap) {
            ForEach([0, 3], id: \.self) { start in
                GridRow { ForEach(start..<start + 3, id: \.self) { LookCleanupCard(cleanup: states[$0]) {}.frame(width: 330) } }
            }
        }
        .padding(LookFrame.side)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.Look.page)
    }
}

extension LookCleanup {
    /// A state as the gallery draws it; the window derives it from Smart Clean (`init(layout:…)`).
    init(fixture state: State, rows: [Row], found: String?) {
        self.state = state
        self.rows = rows
        self.found = found
    }
}

/// The fixture Mac: 12 cores, 24 GB, a 494 GB disk; its apps add up under the Mac's 36% (the reference image's figures do not add up,
/// so the table reads a third of them); the reference image's apps where this Mac has them installed (their logos are
/// read from /Applications), one Claude Code, two Codex, one Antigravity and one OpenCode session.
enum NewLookPageFixture {
    struct Process: Sendable {
        let name: String
        let path: String?
        /// Processes in the group; the first is the parent of the rest.
        let count: Int
        /// The group's CPU in percent of one core, and its memory in GiB.
        let cpu: Double
        let memory: Double
        var folder: String?
    }

    static let gibibyte = Double(1 << 30)
    static let cores: UInt32 = 12
    /// The newest sample's time; history runs back from it.
    static let now = Date()

    static func apps(hot: Bool, worst: Bool = false) -> [Process] {
        // Look v2 region cpu-memory-network: names that never fit, one-letter names and a Mac with a thousand gigabytes of memory in use.
        if worst { return worstApps }
        let heat = hot ? 2.5 : 1
        return [
            Process(name: "Code", path: "/Applications/Visual Studio Code.app/Contents/MacOS/Electron", count: 7, cpu: 150 * heat, memory: 6.1),
            Process(name: "Google Chrome", path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", count: 17, cpu: 64 * heat, memory: 2.7),
            Process(name: "claude", path: NSHomeDirectory() + "/.local/bin/claude", count: 4, cpu: 48, memory: 1.9, folder: "tinysift"),
            Process(name: "Discord", path: "/Applications/Discord.app/Contents/MacOS/Discord", count: 3, cpu: 28, memory: 1.1),
            Process(name: "WindowServer", path: "/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer", count: 1,
                    cpu: 24, memory: 0.92),
            Process(name: "Telegram", path: "/Applications/Telegram.app/Contents/MacOS/Telegram", count: 4, cpu: 12, memory: 0.58),
            Process(name: "codex", path: "/opt/homebrew/bin/codex", count: 2, cpu: 12, memory: 0.476, folder: "tinysift-core"),
            Process(name: "codex", path: "/opt/homebrew/bin/codex", count: 2, cpu: 12, memory: 0.468, folder: "notes-app"),
            Process(name: "agy", path: NSHomeDirectory() + "/.local/bin/agy", count: 1, cpu: 6, memory: 0.35, folder: "weather-api"),
            Process(name: "Notion", path: "/Applications/Notion.app/Contents/MacOS/Notion", count: 1, cpu: 4, memory: 0.228),
            Process(name: "Spotify", path: "/Applications/Spotify.app/Contents/MacOS/Spotify", count: 1, cpu: 4, memory: 0.198),
            Process(name: "opencode", path: NSHomeDirectory() + "/.opencode/bin/opencode", count: 1, cpu: 2, memory: 0.31, folder: "tinysift"),
            Process(name: "Ghostty", path: "/Applications/Ghostty.app/Contents/MacOS/ghostty", count: 2, cpu: 4, memory: 0.18),
        ]
    }

    // Look v2 region cpu-memory-network
    /// The worst case for the tables and areas: long names, a one-letter name, a figure with a thousands separator, and a 140-core Mac's
    /// worth of CPU on one app.
    static let worstApps: [Process] = [
        Process(name: "Code", path: "/Applications/Visual Studio Code.app/Contents/MacOS/Electron", count: 7, cpu: 1_284.6, memory: 1_025.06),
        Process(name: "Google Chrome", path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", count: 17, cpu: 64, memory: 2.7),
        Process(name: "claude", path: NSHomeDirectory() + "/.local/bin/claude", count: 4, cpu: 48, memory: 1.9,
                folder: "a-repository-name-that-keeps-going-and-going-until-it-reaches-the-edge"),
        Process(name: "X", path: "/Applications/X.app/Contents/MacOS/X", count: 1, cpu: 28, memory: 0.0012),
        Process(name: "Telegram", path: "/Applications/Telegram.app/Contents/MacOS/Telegram", count: 4, cpu: 0.04, memory: 0.0004),
    ]
    // End of look v2 region cpu-memory-network

    /// What a read refuses or leaves out (the page × state checklist's Error and Partial cells): the Mac's CPU, its memory, only macOS's
    /// pressure, or one process of an app whose CPU could not be measured (so the app's figure ends in `+`).
    enum Fault: Equatable {
        case none, cpuRefused, memoryRefused, pressureUnread, cpuUnmeasured

        /// `usage` as this fault leaves it.
        func apply(to usage: FfiSystemUsage) -> FfiSystemUsage {
            var usage = usage
            switch self {
            case .cpuRefused: usage.cpuPercent = nil
            case .memoryRefused: usage.memoryUsedBytes = nil
            case .pressureUnread: usage.memoryPressure = nil
            case .none, .cpuUnmeasured: break
            }
            return usage
        }
    }

    /// The whole fixture state, read through the app's paths. `splitRead` false leaves Storage's split at the disk's used and free parts only
    /// (neither the Apps nor the System read has come in).
    /// `sealed` is for a stage recording (`StageTour.swift`): every engine is a fixture, Quit and Force Quit refuse, Claude Code's settings
    /// live in a temporary folder and the permission checks answer granted.
    @MainActor static func state(hot: Bool, worst: Bool = false, fault: Fault = .none, splitRead: Bool = true, crowded: Bool = false,
                                 sealed: Bool = false) async throws -> AppState {
        let defaults = Main.cleanDefaults
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-new-look-\(ProcessInfo.processInfo.processIdentifier)")
        try FileManager.default.createDirectory(at: markers, withIntermediateDirectories: true)
        // A stage recording measures the disk too, so the whole app shows the measured disk's figures.
        let measured = sealed ? DisplayDiskEngine.report(access: true) : nil
        let disk = FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/System/Volumes/Data", totalBytes: measured?.containerBytes ?? 494_000_000_000,
                                   availableBytes: measured?.availableBytes ?? (hot ? 19_000_000_000 : 248_000_000_000))
        let engine = NewLookProcessEngine(hot: hot, worst: worst, fault: fault, crowded: crowded)
        let limits = AgentLimitReads(claudeCode: .reading(AgentLimitReading(tool: .claudeCode, windows: [
            .init(minutes: 300, usedPercent: hot ? 88 : 50, resetsAt: now.addingTimeInterval(7200)),
            .init(minutes: 10080, usedPercent: hot ? 91 : 30, resetsAt: now.addingTimeInterval(3 * 86_400))], readAt: now)),
                                     codex: .reading(AgentLimitReading(tool: .codex, windows: [
            .init(minutes: 300, usedPercent: 23, resetsAt: now.addingTimeInterval(9000))], readAt: now)))
        let seal = sealed ? Main.stageSeal(defaults: defaults, folder: markers) : nil
        let state = AppState(processEngine: engine, cleanEngine: DisplayCleanEngine(data: .matrix, protection: .rules(ReviewFixture.rules())),
                             storageEngine: measured.map { Main.stageStorage(disk: disk, report: $0) } ?? DisplayStorageEngine(capacity: disk),
                             largeFilesEngine: seal?.largeFiles, duplicatesEngine: seal?.duplicates,
                             uninstallEngine: DisplayUninstallEngine(listing: sealed ? .apps : .stalls),
                             caskEngine: seal?.cask, worktreeEngine: seal?.worktrees, browsersEngine: seal?.browsers,
                             browserTabSource: seal?.tabs, loginItemsEngine: seal?.loginItems,
                             markerDirectory: markers, permissions: seal?.permissions, cleanDefaults: defaults,
                             limitReader: { tools in
                                 var reads = limits
                                 reads.tools = tools
                                 return reads
                             }, limitsHome: seal?.home ?? FileManager.default.homeDirectoryForCurrentUser,
                             terminate: seal?.terminate, quitApp: seal?.quitApp)
        state.readsAgents = true
        state.sidebarWidth = AppState.clampSidebar(ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SIDEBAR_WIDTH"].flatMap(Double.init) ?? 200)
        // Five minutes of list reads at the 25 s pace, for the tables' order and `Last 5 min`.
        for _ in 0..<NewLookProcessEngine.reads {
            state.requestRefresh()
            await state.waitForRefresh()
        }
        await state.refreshLimits()
        await state.storage.refreshCapacity().value
        await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        // Twenty minutes of the machine record at its 10 s pace (test-only history, so the lines have something to draw).
        let clock = FixtureClock(start: now.addingTimeInterval(-Double(machineSamples - 1) * MachineRecord.sampleInterval))
        let recorder = MachineRecorder(engine: NewLookMachineEngine(hot: hot, worst: worst, fault: fault, clock: clock, disk: disk), now: { clock.now },
                                       battery: { .absent }, regions: [], diskStore: nil, dayStore: nil)
        for _ in 0..<machineSamples {
            await recorder.sampleOnce()
            clock.advance(MachineRecord.sampleInterval)
        }
        state.machine = recorder
        if splitRead {
            state.lookStorage.remember(apps: 122_000_000_000)
            state.lookStorage.use(system: 48_000_000_000, at: Date())
        }
        return state
    }

    static let machineSamples = 20 * 6

    /// The machine's CPU (percent of the Mac) at step `index` of `count`, climbing in waves to its figure as the reference's do.
    static func cpu(at index: Int, of count: Int, hot: Bool) -> Double {
        let end = hot ? 94.0 : 36.0
        let t = Double(index) / Double(max(count - 1, 1))
        return max(1, end * (0.72 + 0.28 * t) + (hot ? 3 : 5) * sin(Double(index) * 0.35) * (index == count - 1 ? 0 : 1))
    }
}

/// A clock the recorder reads, moved by the fixture.
@MainActor final class FixtureClock {
    private(set) var now: Date
    init(start: Date) { now = start }
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

/// The whole-Mac reads behind the fixture's lines.
private struct NewLookMachineEngine: MachineEngine {
    let hot: Bool
    let worst: Bool
    let fault: NewLookPageFixture.Fault
    let clock: FixtureClock
    let disk: FfiDiskCapacity

    func machineUsage() async -> FfiSystemUsage {
        let index = await MainActor.run { Int((clock.now.timeIntervalSince(NewLookPageFixture.now) / MachineRecord.sampleInterval).rounded()) }
        let count = NewLookPageFixture.machineSamples
        let step = index + count - 1
        let cpu = NewLookPageFixture.cpu(at: step, of: count, hot: hot)
        let memory = 14.8 * (0.9 + 0.1 * Double(step) / Double(count)) + 0.25 * sin(Double(step) * 0.5)
        let down = 12.4 * (0.6 + 0.4 * Double(step) / Double(count)) + 2.5 * sin(Double(step) * 0.8)
        // Look v2: the worst case's Network, four-digit figures near a gigabyte a second, for the page at its narrowest.
        var usage = NewLookProcessEngine.usage(cpu: cpu, memoryGiB: memory, downMB: max(0.2, down), hot: hot)
        if worst {
            let wave = abs(sin(Double(step) * 0.5))
            usage.network = FfiNetworkThroughput(receivedBytesPerSecond: UInt64(1_284_600_000 * (0.6 + 0.4 * wave)),
                                                 sentBytesPerSecond: UInt64(986_200_000 * (0.5 + 0.5 * wave)))
        }
        return fault.apply(to: usage)
    }

    func diskCapacity() async -> FfiDiskCapacity? { disk }
}

/// The fixture's list reads: the same apps each time, drifting around their figures and landing on them at the newest read.
actor NewLookProcessEngine: ProcessEngine {
    static let reads = 12
    private let hot: Bool
    private let worst: Bool
    private let fault: NewLookPageFixture.Fault
    private var served = 0
    /// A busy Mac for the processes table: a process whose name never fits, and thousands of daemons, so the list scrolls a long way.
    private let crowded: Bool

    init(hot: Bool, worst: Bool = false, fault: NewLookPageFixture.Fault = .none, crowded: Bool = false) {
        self.crowded = crowded
        self.hot = hot
        self.worst = worst
        self.fault = fault
    }

    func list() async throws -> FfiProcessSnapshot {
        let index = min(served, Self.reads - 1)
        served += 1
        let last = index == Self.reads - 1
        let at = NewLookPageFixture.now.addingTimeInterval(-Double(Self.reads - 1 - index) * ResourceSeries.processPace)
        var rows: [FfiProcessInfo] = []
        var pid: UInt32 = 1000
        let apps = NewLookPageFixture.apps(hot: hot, worst: worst)
        for (number, app) in apps.enumerated() {
            let drift = last ? 1 : 1 + 0.3 * sin(Double(index) * 0.9 + Double(number))
            let parent = pid
            for member in 0..<app.count {
                // One helper of the first app, whose CPU the read could not take: the app's figure is a lower bound (it ends in `+`).
                let measured = !(fault == .cpuUnmeasured && number == 0 && member == 1)
                rows.append(FfiProcessInfo(pid: pid, name: member == 0 ? app.name : "\(app.name) Helper", user: "me", isCurrentUser: true,
                                           parentPid: member == 0 ? 1 : parent, startTime: 1_763_000_000 + UInt64(pid), cpuPercent: Float(app.cpu * drift / Double(app.count)),
                                           cpuMeasured: measured, memoryBytes: UInt64(app.memory * NewLookPageFixture.gibibyte / Double(app.count)),
                                           executablePath: member == 0 ? app.path : app.path.map { ($0 as NSString).deletingLastPathComponent + "/\(app.name) Helper" },
                                           refusal: nil))
                pid += 1
            }
        }
        // Background processes nobody owns, up to the reference's 182.
        if crowded {
            rows.append(FfiProcessInfo(pid: pid, name: "com.apple.WebKit.GPU.a-process-name-that-keeps-going-and-going-until-the-table-ends", user: "me",
                                       isCurrentUser: true, parentPid: 1, startTime: 1_763_000_000, cpuPercent: 3, cpuMeasured: true, memoryBytes: 300_000_000,
                                       executablePath: "/System/Library/com.apple.WebKit.GPU", refusal: nil))
            pid += 1
        }
        while rows.count < (crowded ? 3_000 : 182) {
            rows.append(FfiProcessInfo(pid: pid, name: "daemon\(pid)", user: "root", isCurrentUser: false, parentPid: 1, startTime: 1_763_000_000,
                                       cpuPercent: 0.05, cpuMeasured: true, memoryBytes: 8_000_000, executablePath: "/usr/libexec/daemon\(pid)", refusal: nil))
            pid += 1
        }
        let cpu = NewLookPageFixture.cpu(at: index, of: Self.reads, hot: hot)
        return FfiProcessSnapshot(processes: rows, sampledAt: UInt64(at.timeIntervalSince1970), cpuMeasured: true,
                                  systemUsage: fault.apply(to: Self.usage(cpu: cpu, memoryGiB: 14.8, downMB: 12.4, hot: hot)))
    }

    func detail(_ identity: ProcessIdentity) async throws -> FfiProcessDetail {
        throw FfiError.Io(detail: "Process details are not part of the fixture.")
    }

    func listeners() async throws -> FfiListeners {
        throw FfiError.Io(detail: "Listening ports are not part of the fixture.")
    }

    func workingDirectories(_ pids: [UInt32]) async -> [UInt32: String] {
        // Each session's root is the first process of its app, in the order `apps` lists them.
        var pid: UInt32 = 1000
        var folders: [UInt32: String] = [:]
        for app in NewLookPageFixture.apps(hot: hot, worst: worst) {
            if let folder = app.folder, pids.contains(pid) { folders[pid] = NSHomeDirectory() + "/Developer/" + folder }
            pid += UInt32(app.count)
        }
        return folders
    }

    static func usage(cpu: Double, memoryGiB: Double, downMB: Double, hot: Bool) -> FfiSystemUsage {
        let gib = NewLookPageFixture.gibibyte
        return FfiSystemUsage(cpuPercent: Float(cpu), cpuWarmingUp: false, memoryUsedBytes: UInt64(memoryGiB * gib), memoryTotalBytes: 24 << 30,
                              memoryAppsBytes: UInt64(10.6 * gib), memoryWiredBytes: UInt64(2.9 * gib), memoryCompressedBytes: UInt64(1.3 * gib),
                              cpuCores: [], cpuBrand: "Apple M4 Pro", logicalCores: NewLookPageFixture.cores,
                              loadAverage: FfiLoadAverage(one: 4, five: 3.5, fifteen: 3), swapUsedBytes: 0, swapTotalBytes: 0,
                              memoryPressure: hot ? .warning : .normal,
                              network: FfiNetworkThroughput(receivedBytesPerSecond: UInt64(downMB * 1_000_000), sentBytesPerSecond: 2_100_000),
                              networkWarmingUp: false)
    }
}
#endif
