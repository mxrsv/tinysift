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
            var row = PopoverSearchApp(id: app.0, name: app.0, icon: app.3.map { .app(URL(fileURLWithPath: $0)) },
                                       cpuPercent: app.1 * Double(cores), memoryBytes: UInt64(app.2 * gibibyte),
                                       key: PopoverProcessKey(pid: UInt32(500 + index), startTime: 1))
            row.quits = row.isApp
            return row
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

#endif
