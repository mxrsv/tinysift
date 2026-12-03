#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// A Mac shaped like the one the 2026-11-16 real-window captures came from, for `new-look-*-real`: about forty rows in no particular
/// order, with ties and zeros; six Claude Code sessions, two of them in one folder; this app busy in the launch read and quiet after;
/// an app that arrives only in the newest read; a run that began 40 s ago, its first 10 s sample without CPU or network (warming up),
/// after earlier runs whose minutes on disk lack CPU at each launch; and a window whose sample is no longer current (covered after the
/// reads). Test-only sample values fed through the app's read paths; nothing reads this Mac and nothing is written to its stores. A
/// scene is a render, not the running app.
enum NewLookRealFixture {
    enum Failure: Error { case scrolls }

    struct Row: Sendable {
        let name: String
        let path: String?
        let count: Int
        /// Percent of one core in the newest read.
        let cpu: Double
        let memory: Double
        var folder: String?
        /// Percent of one core in the launch read, when it differs.
        var launchCPU: Double?
        /// Absent from the reads before the newest.
        var late = false
    }

    static let gibibyte = Double(1 << 30)
    static let now = Date()
    static let reads = 3
    static let runStart = now.addingTimeInterval(-40)

    static func rows() -> [Row] {
        let home = NSHomeDirectory()
        let claude = home + "/.local/bin/claude"
        let system = "/System/Library/CoreServices/"
        return [
            Row(name: "Rex Server", path: "/Applications/Rex Server.app/Contents/MacOS/Rex Server", count: 13, cpu: 0.4, memory: 0.11),
            Row(name: "BiomeAgent", path: "/System/Library/PrivateFrameworks/BiomeStreams.framework/Support/BiomeAgent", count: 1, cpu: 3.6, memory: 0.03),
            Row(name: "VTDecoderXPCService", path: "/System/Library/Frameworks/VideoToolbox.framework/XPCServices/VTDecoderXPCService", count: 6, cpu: 0,
                memory: 0.56),
            Row(name: "claude", path: claude, count: 8, cpu: 2.4, memory: 0.66, folder: "tinysift"),
            Row(name: "Google Chrome", path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", count: 52, cpu: 36, memory: 4.92,
                launchCPU: 26),
            Row(name: "TinySift Dev", path: "/Applications/TinySift Dev.app/Contents/MacOS/Tiny", count: 2, cpu: 10.8, memory: 0.2, launchCPU: 118),
            Row(name: "proactived", path: "/usr/libexec/proactived", count: 1, cpu: 0, memory: 0.05),
            Row(name: "claude", path: claude, count: 5, cpu: 1.2, memory: 0.55, folder: "weather-api"),
            Row(name: "ContextStoreAgent", path: "/usr/libexec/ContextStoreAgent", count: 1, cpu: 1.2, memory: 0.04),
            Row(name: "WindowManager", path: system + "WindowManager.app/Contents/MacOS/WindowManager", count: 1, cpu: 2.4, memory: 0.09),
            Row(name: "ControlCenter", path: system + "ControlCenter.app/Contents/MacOS/ControlCenter", count: 3, cpu: 3.6, memory: 0.12),
            Row(name: "replayd", path: "/usr/libexec/replayd", count: 1, cpu: 2.4, memory: 0.02),
            Row(name: "claude", path: claude, count: 6, cpu: 2.4, memory: 0.62, folder: "tinysift"),
            Row(name: "Rex Beta", path: "/Applications/Rex Beta.app/Contents/MacOS/Rex Beta", count: 3, cpu: 1.2, memory: 0.43),
            Row(name: "TokenTracker", path: "/Applications/TokenTracker.app/Contents/MacOS/TokenTracker", count: 7, cpu: 4.8, memory: 0.4),
            Row(name: "Code", path: "/Applications/Visual Studio Code.app/Contents/MacOS/Electron", count: 10, cpu: 2.4, memory: 0.37),
            Row(name: "claude", path: claude, count: 5, cpu: 0, memory: 0.56, folder: "weather-api"),
            Row(name: "loginwindow", path: system + "loginwindow.app/Contents/MacOS/loginwindow", count: 1, cpu: 2.4, memory: 0.17),
            Row(name: "UniversalControl", path: system + "UniversalControl.app/Contents/MacOS/UniversalControl", count: 1, cpu: 1.2, memory: 0.006),
            Row(name: "iconservicesagent", path: system + "iconservicesagent", count: 2, cpu: 3.6, memory: 0.04, launchCPU: 40),
            Row(name: "tccd", path: "/System/Library/PrivateFrameworks/TCC.framework/Support/tccd", count: 2, cpu: 0, memory: 0.006),
            Row(name: "duetexpertd", path: "/usr/libexec/duetexpertd", count: 1, cpu: 19.2, memory: 0.02),
            Row(name: "claude", path: claude, count: 5, cpu: 0, memory: 0.45, folder: "weather-api"),
            Row(name: "Activity Monitor", path: "/System/Applications/Utilities/Activity Monitor.app/Contents/MacOS/Activity Monitor", count: 3, cpu: 2.4,
                memory: 0.1),
            Row(name: "cfprefsd", path: "/usr/sbin/cfprefsd", count: 16, cpu: 0, memory: 0.011),
            Row(name: "trustd", path: "/usr/libexec/trustd", count: 7, cpu: 0, memory: 0.008),
            Row(name: "mds_stores", path: "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Support/mds_stores", count: 1,
                cpu: 6, memory: 0.08),
            Row(name: "Finder", path: system + "Finder.app/Contents/MacOS/Finder", count: 1, cpu: 0.6, memory: 0.15),
            Row(name: "claude", path: claude, count: 4, cpu: 1.2, memory: 0.47, folder: "tinysift"),
            Row(name: "Dock", path: system + "Dock.app/Contents/MacOS/Dock", count: 1, cpu: 0.6, memory: 0.09),
            Row(name: "WindowServer", path: "/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer", count: 1, cpu: 18,
                memory: 0.6),
            Row(name: "Slack", path: "/Applications/Slack.app/Contents/MacOS/Slack", count: 4, cpu: 0, memory: 0.3),
            Row(name: "Xcode", path: "/Applications/Xcode.app/Contents/MacOS/Xcode", count: 1, cpu: 60, memory: 1.2, late: true),
        ] + (0..<14).map { Row(name: "agentd\($0)", path: "/usr/libexec/agentd\($0)", count: 1, cpu: $0 % 3 == 0 ? 1.2 : 0, memory: 0.01) }
    }

    /// The whole state, read through the app's paths, left with a sample that is no longer current.
    @MainActor static func state() async throws -> AppState {
        let defaults = Main.cleanDefaults
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-new-look-real-\(ProcessInfo.processInfo.processIdentifier)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let disk = FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/System/Volumes/Data", totalBytes: 494_000_000_000, availableBytes: 44_000_000_000)
        let limits = AgentLimitReads(claudeCode: .reading(AgentLimitReading(tool: .claudeCode, windows: [
            .init(minutes: 300, usedPercent: 40, resetsAt: now.addingTimeInterval(7200)),
            .init(minutes: 10080, usedPercent: 67, resetsAt: now.addingTimeInterval(3 * 86_400))], readAt: now)), codex: .noReading)
        let state = AppState(processEngine: NewLookRealEngine(), cleanEngine: DisplayCleanEngine(data: .matrix, protection: .rules(ReviewFixture.rules())),
                             storageEngine: DisplayStorageEngine(capacity: disk), uninstallEngine: DisplayUninstallEngine(listing: .stalls),
                             markerDirectory: scratch, cleanDefaults: defaults, limitReader: { tools in
                                 var reads = limits
                                 reads.tools = tools
                                 return reads
                             })
        state.readsAgents = true
        state.sidebarWidth = AppState.clampSidebar(ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SIDEBAR_WIDTH"].flatMap(Double.init) ?? 200)
        for _ in 0..<reads {
            state.requestRefresh()
            await state.waitForRefresh()
        }
        await state.refreshLimits()
        await state.storage.refreshCapacity().value
        // Earlier runs' minutes on disk: each launch's first minute without CPU or network, as the day file on the test Mac had them.
        let dayStore = LookDayRecordStore(file: scratch.appendingPathComponent(LookDayRecordStore.fileName))
        dayStore.save(LookDayRecord(samples: [13, 12, 11, 9, 8, 7, 5, 4, 3, 2].map { minutes in
            let launch = [13, 9, 5].contains(minutes)
            return LookDaySample(at: runStart.addingTimeInterval(-Double(minutes) * 60), cpu: launch ? nil : 14 + Double(minutes % 4),
                                 memoryUsed: (16.4 + Double(minutes % 3) * 0.3) * gibibyte, networkReceived: launch ? nil : 200_000)
        }))
        let clock = FixtureClock(start: runStart)
        let recorder = MachineRecorder(engine: NewLookRealMachineEngine(clock: clock, disk: disk), now: { clock.now }, battery: { .absent },
                                       regions: [], diskStore: nil, dayStore: dayStore)
        for _ in 0...4 {
            await recorder.sampleOnce()
            clock.advance(MachineRecord.sampleInterval)
        }
        state.machine = recorder
        state.lookStorage.remember(apps: 22_000_000_000)
        state.lookStorage.use(system: 28_000_000_000, at: Date())
        // The window was covered after the reads: the sample is no longer current, as in the captures (no sidebar figures).
        state.visible = false
        return state
    }
}

/// The run's whole-Mac reads: the first warms up (no CPU, no network), as a launch does.
private struct NewLookRealMachineEngine: MachineEngine {
    let clock: FixtureClock
    let disk: FfiDiskCapacity

    func machineUsage() async -> FfiSystemUsage {
        let first = await MainActor.run { clock.now <= NewLookRealFixture.runStart }
        var usage = NewLookRealEngine.usage(cpu: 15)
        usage.cpuWarmingUp = first
        usage.networkWarmingUp = first
        return usage
    }

    func diskCapacity() async -> FfiDiskCapacity? { disk }
}

/// The list reads: the launch read, a second one, then the newest, 25 s apart; Xcode only in the newest.
actor NewLookRealEngine: ProcessEngine {
    private var served = 0

    func list() async throws -> FfiProcessSnapshot {
        let index = min(served, NewLookRealFixture.reads - 1)
        served += 1
        let newest = index == NewLookRealFixture.reads - 1
        var processes: [FfiProcessInfo] = []
        var pid: UInt32 = 2000
        for row in NewLookRealFixture.rows() {
            defer { pid += UInt32(row.count) }
            guard newest || !row.late else { continue }
            let cpu = index == 0 ? row.launchCPU ?? row.cpu : row.cpu
            let parent = pid
            for member in 0..<row.count {
                let memberPID = pid + UInt32(member)
                processes.append(FfiProcessInfo(pid: memberPID, name: member == 0 ? row.name : "\(row.name) Helper", user: "me", isCurrentUser: true,
                                                parentPid: member == 0 ? 1 : parent, startTime: 1_763_000_000 + UInt64(memberPID),
                                                cpuPercent: Float(cpu / Double(row.count)), cpuMeasured: true,
                                                memoryBytes: UInt64(row.memory * NewLookRealFixture.gibibyte / Double(row.count)),
                                                executablePath: member == 0 ? row.path : row.path.map { ($0 as NSString).deletingLastPathComponent + "/\(row.name) Helper" },
                                                refusal: nil))
            }
        }
        let at = NewLookRealFixture.now.addingTimeInterval(-Double(NewLookRealFixture.reads - 1 - index) * ResourceSeries.processPace)
        return FfiProcessSnapshot(processes: processes, sampledAt: UInt64(at.timeIntervalSince1970), cpuMeasured: true, systemUsage: Self.usage(cpu: 23))
    }

    func detail(_ identity: ProcessIdentity) async throws -> FfiProcessDetail {
        throw FfiError.Io(detail: "Process details are not part of the fixture.")
    }

    func listeners() async throws -> FfiListeners {
        throw FfiError.Io(detail: "Listening ports are not part of the fixture.")
    }

    func workingDirectories(_ pids: [UInt32]) async -> [UInt32: String] {
        var pid: UInt32 = 2000
        var folders: [UInt32: String] = [:]
        for row in NewLookRealFixture.rows() {
            if let folder = row.folder, pids.contains(pid) { folders[pid] = NSHomeDirectory() + "/Developer/" + folder }
            pid += UInt32(row.count)
        }
        return folders
    }

    static func usage(cpu: Double) -> FfiSystemUsage {
        let gib = NewLookRealFixture.gibibyte
        return FfiSystemUsage(cpuPercent: Float(cpu), cpuWarmingUp: false, memoryUsedBytes: UInt64(16.6 * gib), memoryTotalBytes: 24 << 30,
                              memoryAppsBytes: UInt64(9.2 * gib), memoryWiredBytes: UInt64(2.6 * gib), memoryCompressedBytes: UInt64(3.1 * gib),
                              cpuCores: [], cpuBrand: "Apple M4 Pro", logicalCores: 12, loadAverage: FfiLoadAverage(one: 3, five: 3, fifteen: 3),
                              swapUsedBytes: 0, swapTotalBytes: 0, memoryPressure: .normal,
                              network: FfiNetworkThroughput(receivedBytesPerSecond: 4000, sentBytesPerSecond: 4000), networkWarmingUp: false)
    }
}
#endif
