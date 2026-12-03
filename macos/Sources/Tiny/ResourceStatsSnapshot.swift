#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Scenes for the Network screen, on sample data from the approved mock. Nothing reads the Mac.
extension Main {
    static let resourceScenes: Set<SnapshotScene> = [.resourceNetwork, .resourceNetworkWaiting]

    @MainActor static func renderResource(_ scene: SnapshotScene, to url: URL) async throws {
        for source in ResourceFixture.iconSources {
            _ = await ItemIconLoader.shared.load(source, points: CGSize(width: Theme.LookSize.rowMark, height: Theme.LookSize.rowMark), scale: 2)
        }
        // The narrowest the window allows beside a default sidebar, its header taken out.
        let size = NSSize(width: 1012, height: 636)
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: markers) }
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: markers))
        try await render(ResourceScene(scene: scene, actions: actions).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Look.page), size: size, to: url)
    }
}

enum ResourceFixture {
    private static let unit = 1_073_741_824.0
    static let now = Date(timeIntervalSinceReferenceDate: 783_000_000)
    private static let apps: [(name: String, cpu: Float, memory: Double, pid: UInt32)] = [
        ("Visual Studio Code", 96, 4.2, 41_210), ("Google Chrome", 41, 3.2, 41_877), ("Postman", 22, 1.8, 42_016), ("Safari", 14, 1.2, 42_301),
        ("Spotify", 6, 0.5, 42_712), ("Discord", 4, 0.9, 43_055), ("Cursor", 3, 1.1, 43_210), ("Linear", 2, 0.4, 43_388)
    ]

    static var iconSources: [ItemIconSource] { apps.map { .app(URL(fileURLWithPath: "/Applications/\($0.name).app")) } }

    private static func process(_ pid: UInt32, _ name: String, parent: UInt32 = 1, cpu: Float, memory: Double, path: String? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(pid), cpuPercent: cpu, cpuMeasured: true,
                       memoryBytes: UInt64(memory * unit), executablePath: path, refusal: nil)
    }

    private static func rows(sessions: Bool) -> [FfiProcessInfo] {
        let agents = sessions ? [
            process(48_190, "zsh", cpu: 0, memory: 0.01),
            process(48_213, "claude", parent: 48_190, cpu: 62, memory: 1.3, path: "/Users/you/.local/bin/claude"),
            process(48_240, "node", parent: 48_213, cpu: 21, memory: 0.6), process(48_391, "rg", parent: 48_213, cpu: 15, memory: 0.3),
            process(49_102, "claude", parent: 48_190, cpu: 44, memory: 0.9, path: "/Users/you/.local/bin/claude"),
            process(51_102, "codex", parent: 48_190, cpu: 68, memory: 1.4, path: "/opt/homebrew/bin/codex")
        ] : []
        return [process(1, "launchd", parent: 0, cpu: 0.1, memory: 0.02)] + agents
            + apps.map { process($0.pid, $0.name, cpu: $0.cpu, memory: $0.memory, path: "/Applications/\($0.name).app/Contents/MacOS/\($0.name)") }
            + [process(331, "WindowServer", cpu: 9, memory: 1.0, path: "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer"),
               process(512, "mds_stores", cpu: 7, memory: 0.3, path: "/System/Library/Frameworks/CoreServices.framework/mds_stores")]
    }

    /// The real grouping and attribution, over made-up processes.
    static func table(sessions: Bool = true) -> ResourceTable {
        let rows = rows(sessions: sessions)
        let folders: [UInt32: String] = [48_213: "/Users/you/dev/tinysift", 49_102: "/Users/you/dev/sample-api", 51_102: "/Users/you/dev/tinysift-core"]
        return ResourceTable(sessions: AgentSessions.make(rows, workingDirectories: folders), groups: AppGroups.make(rows), processes: rows, current: true)
    }

    /// An M4 Pro's order: efficiency cores first, so the mock's Performance row is the last eight here.
    static let coreKinds: [CoreKind] = Array(repeating: .efficiency, count: 4) + Array(repeating: .performance, count: 8)

    static func usage(pressure: FfiMemoryPressure = .normal) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: 38, cpuWarmingUp: false, memoryUsedBytes: UInt64(15.4 * unit), memoryTotalBytes: UInt64(24 * unit),
                       memoryAppsBytes: UInt64(9.8 * unit), memoryWiredBytes: UInt64(3.2 * unit), memoryCompressedBytes: UInt64(2.4 * unit),
                       cpuCores: (StatsBlocksFixture.coreLoads.suffix(4) + StatsBlocksFixture.coreLoads.prefix(8)).map(Float.init), cpuBrand: nil, logicalCores: 12,
                       loadAverage: FfiLoadAverage(one: 8.8, five: 5.4, fifteen: 4.1), swapUsedBytes: UInt64(1.2 * unit), swapTotalBytes: UInt64(2 * unit),
                       memoryPressure: pressure, network: FfiNetworkThroughput(receivedBytesPerSecond: 12_400_000, sentBytesPerSecond: 1_100_000))
    }

    /// Six hours at the record's own cadence; `gap` leaves out what a sleep would, 3.1 to 3.6 hours back.
    static func record(gap: Bool = false) -> MachineRecord {
        var record = MachineRecord()
        let count = Int(MachineRecord.window / MachineRecord.sampleInterval)
        for index in 0...count {
            let back = Double(count - index) * MachineRecord.sampleInterval
            if gap, back > 3.1 * 3600, back < 3.6 * 3600 { continue }
            let phase = Double(index)
            let cpu = 34 + 14 * sin(phase / 9) + 9 * sin(phase / 3.7) + 6 * sin(phase / 1.3)
            let memory = 15 + 0.7 * sin(phase / 40) + 0.2 * sin(phase / 7)
            // Download bursts over a quiet floor, upload a tenth of it with its own rhythm; both in bytes per second.
            let download = max(0, 2 + 11 * max(0, sin(phase / 23)) + 4 * sin(phase / 5.1) + 2 * sin(phase / 1.7)) * 1_000_000
            let upload = max(0, 0.3 + 0.9 * max(0, sin(phase / 17 + 1)) + 0.4 * sin(phase / 3.3)) * 1_000_000
            record.append(MachineSample(at: now.addingTimeInterval(-back), cpu: min(max(cpu, 2), 100), memoryUsed: UInt64(memory * unit),
                                        networkReceived: download, networkSent: upload))
        }
        return record
    }
}

private struct ResourceScene: View {
    let scene: Main.SnapshotScene
    let actions: ActionState

    var body: some View {
        Group {
            if scene == .resourceNetworkWaiting {
                NetworkStatsPage(usage: nil, record: MachineRecord())
            } else {
                NetworkStatsPage(usage: ResourceFixture.usage(), record: ResourceFixture.record())
            }
        }
    }
}
#endif
