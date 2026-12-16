#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The popover's sample data and the machine record the CPU and Memory scenes draw. Nothing reads the Mac.
extension Main {
    static let menuBarCloseNoticeScenes: Set<SnapshotScene> = [.menuBarCloseNotice]

    /// The line alone: macOS draws the popover around it, and a render has no status item to anchor to.
    @MainActor static func renderMenuBarCloseNotice(to url: URL) async throws {
        try await render(MenuBarCloseNoticeView().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Look.page),
                         size: NSSize(width: 260, height: 64), to: url)
    }

    /// Every alert's toast (spec menubar-toasts AC4), each as the render's panel: the disk at 96.6% of 494.4 GB, CPU at 97%, memory at
    /// 21.4 of 24 GB, a Serious Mac, Claude Code's 5-hour at 6% and its weekly running out, a scan that found 14.32 GB. The toast alone:
    /// macOS draws the popover's arrow, and a render has no status item.
    @MainActor static func renderMenuBarToasts(to url: URL) async throws {
        let now = Date()
        func toast(_ kind: AlertKind, _ readings: AlertReadings, _ limit: AlertReadings.Limit? = nil) -> MenuBarToast {
            MenuBarToastCopy.toast((kind.rawValue, kind), readings: readings, limit: limit, at: now)
        }
        let low = AlertReadings.Limit(tool: .claudeCode, minutes: 300, usedPercent: 94, resetsAt: now.addingTimeInterval(2 * 3600))
        let calendar = Calendar.current
        let monday = calendar.nextDate(after: now, matching: DateComponents(hour: 9, minute: 0, weekday: 2), matchingPolicy: .nextTime) ?? now
        let sunday = calendar.date(byAdding: .hour, value: -15, to: monday) ?? now
        let weekly = AlertReadings.Limit(tool: .claudeCode, minutes: 10080, usedPercent: 69, resetsAt: monday,
                                         forecast: .runsOut(LimitRunOut(runsOutAt: sunday, resetsAt: monday)))
        let toasts = [
            toast(.diskFull, AlertReadings(diskUsed: 477_800_000_000, diskTotal: 494_400_000_000)),
            toast(.cpuMaxed, AlertReadings(cpu: 97)),
            toast(.memoryCritical, AlertReadings(memoryPressure: .critical, memoryUsed: 22_978_000_000, memoryTotal: 25_769_803_776)),
            toast(.hot, AlertReadings(thermal: .serious)),
            toast(.limitLow, AlertReadings(limits: [low]), low),
            toast(.limitRunOut, AlertReadings(limits: [weekly]), weekly),
            MenuBarToastCopy.scanToast(id: "scheduledScan", bytes: 14_320_000_000, isLowerBound: false),
        ]
        let page = VStack(alignment: .leading, spacing: Theme.Space.s4) {
            ForEach(toasts) { MenuBarToastView(toast: $0) }
        }
        .padding(Theme.Space.s6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Theme.Look.page)
        try await render(page, size: NSSize(width: 460, height: 560), to: url)
    }
}

/// The popover's sample data, the picked mock's (`popover-ov-mock`, P1): a 494 GB disk, 38% on twelve cores, 11.2 of 24 GB, five agent
/// sessions, and the mock's process list; `worst` has long names and large figures.
enum PopoverFixture {
    enum Disk { case full, calm }

    private static let gigabyte = 1_000_000_000.0
    private static let gibibyte = 1_073_741_824.0

    /// Name, CPU as a share of the whole Mac (the mock's figures), memory in GB, the app's bundle (`nil`: a lone process).
    private static let real: [(String, Double, Double, String?)] = [
        ("Xcode", 15.2, 3.4, "/Applications/Xcode.app"), ("Google Chrome", 8, 4.92, "/Applications/Google Chrome.app"),
        ("WindowServer", 3.4, 0.614, nil), ("TinySift", 1.5, 0.205, "/Applications/TinySift.app"),
        ("Activity Monitor", 0.8, 0.102, "/System/Applications/Utilities/Activity Monitor.app"), ("mds_stores", 0.3, 0.082, nil),
        ("Slack", 0.3, 0.388, "/Applications/Slack.app"), ("Finder", 0.1, 0.096, "/System/Library/CoreServices/Finder.app"),
        ("Dock", 0.1, 0.061, "/System/Library/CoreServices/Dock.app")
    ]
    private static let worst: [(String, Double, Double, String?)] = [
        ("Google Chrome Helper (Renderer) for the work profile with a long name", 61, 9.8, "/Applications/Google Chrome.app"),
        ("com.apple.WebKit.WebContent.xpc.service", 23, 6.2, nil), ("Xcode", 8, 4.6, "/Applications/Xcode.app"),
        ("Docker Desktop Virtual Machine Service", 2.8, 3.1, "/Applications/Docker.app"), ("WindowServer", 0.8, 1.4, nil),
        ("Slack Helper (GPU)", 0.3, 0.812, "/Applications/Slack.app"), ("Finder", 0.1, 0.09, "/System/Library/CoreServices/Finder.app"),
        ("Dock", 0.1, 0.06, "/System/Library/CoreServices/Dock.app"), ("mds_stores", 0.1, 0.04, nil)
    ]

    static var iconSources: [ItemIconSource] { (real + worst).compactMap { $0.3.map { .app(URL(fileURLWithPath: $0)) } } }

    /// The list the table and the search read, in % of one core on `cores`.
    static func processes(worst: Bool, cores: Int) -> [PopoverSearchApp] {
        (worst ? Self.worst : real).enumerated().map { index, app in
            PopoverSearchApp(id: app.0, name: app.0, icon: app.3.map { .app(URL(fileURLWithPath: $0)) }, cpuPercent: app.1 * Double(cores),
                             memoryBytes: UInt64(app.2 * gibibyte), key: PopoverProcessKey(pid: UInt32(500 + index), startTime: 1))
        }
    }

    /// Claude Code's two windows; `low` leaves 6% of the 5-hour window, else 28% of the weekly one is the tightest.
    static func limits(low: Bool = false) -> [OverviewLimit] {
        let now = Date()
        func window(_ tool: AgentTool, _ label: String, _ left: Double, hours: Double) -> OverviewLimit {
            var window = AgentLimitWindow(label: label, percentLeft: left, resetsIn: "—")
            window.resetsAt = now.addingTimeInterval(hours * 3600)
            return OverviewLimit(tool: tool, window: window, now: now)
        }
        return [window(.claudeCode, "5-hour", low ? 6 : 64, hours: 2), window(.claudeCode, "Weekly", 28, hours: 50)]
    }

    /// The mock's readings. `disk`: 476 GB used (nearly full) or 306; `limit`: the Claude limit low; `worst`: the mock's worst data.
    @MainActor static func readings(disk: Disk = .full, limit: Bool = false, worst: Bool = false) -> PopoverReadings {
        let total = 494 * gigabyte, used = (disk == .full ? 476 : 306) * gigabyte
        let capacity = FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/System/Volumes/Data", totalBytes: UInt64(total),
                                       availableBytes: UInt64(total - used))
        var readings = PopoverReadings()
        readings.diskTotal = capacity.totalBytes
        readings.diskFree = capacity.availableBytes
        readings.diskAlmostFull = disk == .full
        readings.storage = LookStorage(capacity, apps: UInt64(22 * gigabyte), system: UInt64(28 * gigabyte))
        let clean = UInt64((worst ? 412 : 24) * gigabyte)
        readings.cleanFigure = CleanCopy.bytes(clean)
        readings.cleanSpoken = CleanCopy.bytes(clean)
        readings.logicalCores = 12
        readings.cpu = worst ? 96 : 38
        readings.memoryTotal = UInt64(24 * gibibyte)
        readings.memoryUsed = UInt64((worst ? 23.8 : 11.2) * gibibyte)
        readings.pressure = .normal
        readings.sessions = worst ? 12 : 5
        readings.limits = limits(low: limit)
        readings.warningLimits = readings.limits.map { AttentionLimit(tool: $0.tool, window: $0.window, percentLeft: Double($0.percentLeft)) }
        readings.searchList = processes(worst: worst, cores: 12)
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
