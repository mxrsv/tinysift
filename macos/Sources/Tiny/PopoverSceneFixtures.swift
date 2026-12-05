#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The popover's sample data and the machine record the popover and the CPU and Memory scenes draw. Nothing reads the Mac.
extension Main {
    static let menuBarCloseNoticeScenes: Set<SnapshotScene> = [.menuBarCloseNotice]

    /// The line alone: macOS draws the popover around it, and a render has no status item to anchor to.
    @MainActor static func renderMenuBarCloseNotice(to url: URL) async throws {
        try await render(MenuBarCloseNoticeView().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Look.page),
                         size: NSSize(width: 260, height: 64), to: url)
    }
}

enum PopoverFixture {
    private static let apps: [(name: String, bundle: String, cpu: String, memory: String)] = [
        ("Visual Studio Code", "/Applications/Visual Studio Code.app", "96%", "4.2 GB"),
        ("Google Chrome", "/Applications/Google Chrome.app", "41%", "3.2 GB"),
        ("Postman", "/Applications/Postman.app", "22%", "1.8 GB"),
        ("Slack", "/Applications/Slack.app", "9%", "1.1 GB"),
        ("Figma", "/Applications/Figma.app", "6%", "0.9 GB"),
        ("Finder", "/System/Library/CoreServices/Finder.app", "2%", "0.4 GB"),
        ("Music", "/System/Applications/Music.app", "1%", "0.3 GB")
    ]

    static var iconSources: [ItemIconSource] { apps.map { .app(URL(fileURLWithPath: $0.bundle)) } }

    private static func list(_ figure: KeyPath<(name: String, bundle: String, cpu: String, memory: String), String>) -> [PopoverApp] {
        apps.map { PopoverApp(id: $0.name, name: $0.name, icon: .app(URL(fileURLWithPath: $0.bundle)), figure: $0[keyPath: figure]) }
    }

    /// Sample repos: working ones by CPU now, then idle ones.
    static let agents = PopoverAgents(live: 18, working: 5, ended: 1, repos: [
        repo("tinysift", [.claudeCode], "1 working · 1 idle", "13%"), repo(".claude", [.claudeCode], "1 working · 2 idle", "8%"),
        repo("tinysift", [.claudeCode], "2 working · 3 idle", "6%"), repo("sample-deck", [.codex], "1 working", "4%"),
        repo("weather-api", [.claudeCode], "2 idle", "12 min", dimmed: true),
        repo("tinysift-core", [.claudeCode, .codex], "2 idle", "40 min", dimmed: true),
        repo("notes-app", [.claudeCode], "1 idle", "2 h", dimmed: true), repo("sample-docs", [.claudeCode], "1 idle", "5 h", dimmed: true),
        repo("media-kit", [.claudeCode], "1 idle", "1 d", dimmed: true)
    ])

    private static func repo(_ name: String, _ tools: [AgentTool], _ words: String, _ last: String, dimmed: Bool = false) -> PopoverRepo {
        PopoverRepo(id: name, name: name, tools: tools, words: words, last: last, dimmed: dimmed)
    }

    /// Claude Code's two windows; `codex` adds Codex's two, `low` leaves 7% of the 5-hour window.
    static func limits(codex: Bool = false, low: Bool = false) -> [OverviewLimit] {
        let now = Date()
        func window(_ tool: AgentTool, _ label: String, _ left: Double, hours: Double) -> OverviewLimit {
            var window = AgentLimitWindow(label: label, percentLeft: left, resetsIn: "—")
            window.resetsAt = now.addingTimeInterval(hours * 3600)
            return OverviewLimit(tool: tool, window: window, now: now)
        }
        return [window(.claudeCode, "5-hour", low ? 7 : 72, hours: 2), window(.claudeCode, "Weekly", 41, hours: 50)]
            + (codex ? [window(.codex, "5-hour", 88, hours: 3), window(.codex, "Weekly", 63, hours: 110)] : [])
    }

    /// The Battery page's apps: the busiest agent session, then two apps with the bundles above.
    static let batteryRows = [
        BatteryAppRow(id: .session("a"), name: "tinysift", icon: nil, tool: .claudeCode, place: 1, ratio: 1, cpuPercent: 98),
        BatteryAppRow(id: .group("Google Chrome"), name: "Google Chrome", icon: source(apps[1].bundle), tool: nil, place: 2, ratio: 0.46, cpuPercent: 41),
        BatteryAppRow(id: .group("Visual Studio Code"), name: "Visual Studio Code", icon: source(apps[0].bundle), tool: nil, place: 3, ratio: 0.11,
                      cpuPercent: 96)
    ]

    private static func source(_ bundle: String) -> ItemIconSource { .app(URL(fileURLWithPath: bundle)) }

    /// The mock's readings: 38% on twelve cores, 15.4 of 24 GB, 412 GB free; `low` leaves 18 GB.
    @MainActor static func readings(agents: PopoverAgents? = PopoverFixture.agents, low: Bool = false) -> PopoverReadings {
        let gigabyte = 1_000_000_000.0, memoryUnit = 1_073_741_824.0
        var readings = PopoverReadings(usage: nil, groups: nil, sessions: nil, disk: nil, diskAlmostFull: false, lastScan: nil,
                                       battery: BatteryHeadline(percent: 72, state: .onBattery, minutes: 180),
                                       batteryApps: .ranked(batteryRows))
        readings.agents = agents
        readings.limits = limits()
        readings.cpu = 38
        readings.cores = ResourceFixture.coreLoads
        readings.pressure = .normal
        readings.memoryUsed = UInt64(15.4 * memoryUnit)
        readings.memoryTotal = UInt64(24 * memoryUnit)
        readings.memoryApps = UInt64(9.8 * memoryUnit)
        readings.memoryWired = UInt64(3.2 * memoryUnit)
        readings.memoryCompressed = UInt64(2.4 * memoryUnit)
        readings.swapUsed = UInt64(0.64 * memoryUnit)
        readings.networkReceived = 12_400_000
        readings.networkSent = 1_100_000
        readings.diskTotal = UInt64(494 * gigabyte)
        readings.diskFree = UInt64((low ? 18 : 412) * gigabyte)
        readings.diskAlmostFull = low
        readings.cleanTotal = "24 GB to clean"
        readings.topCPU = list(\.cpu)
        readings.topMemory = list(\.memory)
        readings.largestApps = [("Xcode", 12.1), ("Docker", 2.3), ("Figma", 0.92), ("Slack", 0.54), ("Arc", 0.48), ("Notion", 0.41), ("Zoom", 0.33)]
            .map { PopoverApp(id: $0.0, name: $0.0, icon: .app(URL(fileURLWithPath: "/Applications/\($0.0).app")),
                              figure: CleanCopy.bytes(UInt64($0.1 * gigabyte))) }
        return readings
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

    /// Each core's load in the mock, performance cores first.
    static let coreLoads: [Double] = [82, 64, 71, 38, 55, 22, 47, 31, 12, 9, 18, 6]

    /// An M4 Pro's order: efficiency cores first, so the mock's Performance row is the last eight here.
    static let coreKinds: [CoreKind] = Array(repeating: .efficiency, count: 4) + Array(repeating: .performance, count: 8)

    static func usage(pressure: FfiMemoryPressure = .normal) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: 38, cpuWarmingUp: false, memoryUsedBytes: UInt64(15.4 * unit), memoryTotalBytes: UInt64(24 * unit),
                       memoryAppsBytes: UInt64(9.8 * unit), memoryWiredBytes: UInt64(3.2 * unit), memoryCompressedBytes: UInt64(2.4 * unit),
                       cpuCores: (coreLoads.suffix(4) + coreLoads.prefix(8)).map(Float.init), cpuBrand: nil, logicalCores: 12,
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

#endif
