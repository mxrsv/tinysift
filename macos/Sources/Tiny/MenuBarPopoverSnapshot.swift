#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Scenes for the popover's pages (plan T5), on sample data from the approved mock. Nothing reads the Mac.
extension Main {
    static let menuBarPopoverScenes: Set<SnapshotScene> = [
        .menuBarAgents, .menuBarNone, .menuBarCPU, .menuBarRAM, .menuBarNetwork, .menuBarDisk, .menuBarCPULow, .menuBarDiskLow, .menuBarWaiting,
        .menuBarCloseNotice, .menuBarAgentsLow, .menuBarAgentsOff,
        .menuBarBattery, .menuBarBatteryLow, .menuBarBatteryCharging, .menuBarBatteryPlugged, .menuBarBatteryFirst, .menuBarBatteryQuiet,
        .menuBarBatteryWaiting, .menuBarBatteryUnreadable, .menuBarBatteryNoList, .menuBarBatteryDiskLow, .menuBarNoBattery
    ]

    @MainActor static func renderMenuBarPopover(_ scene: SnapshotScene, to url: URL) async throws {
        if scene == .menuBarCloseNotice {
            // The line alone: macOS draws the popover around it, and a render has no status item to anchor to.
            try await render(MenuBarCloseNoticeView().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Look.page),
                             size: NSSize(width: 260, height: 64), to: url)
            return
        }
        for source in PopoverFixture.iconSources {
            _ = await ItemIconLoader.shared.load(source, points: CGSize(width: 20, height: 20), scale: 2)
        }
        let margin = Theme.Space.s4
        let size = NSSize(width: PopoverFrame.size.width + 2 * margin, height: PopoverFrame.size.height + 2 * margin)
        try await render(PopoverScene(scene: scene).padding(margin).frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Theme.Look.page), size: size, to: url)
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

    /// The battery of each Battery scene, as the shared layer words it; every other scene is a Mac on battery at 72%.
    static func battery(of scene: Main.SnapshotScene) -> BatteryHeadline? {
        switch scene {
        case .menuBarNoBattery: nil
        case .menuBarBatteryLow: BatteryHeadline(percent: 12, state: .low, minutes: 24)
        case .menuBarBatteryCharging: BatteryHeadline(percent: 58, state: .charging, minutes: 48)
        case .menuBarBatteryPlugged: BatteryHeadline(percent: 80, state: .pluggedNotCharging, minutes: nil)
        case .menuBarBatteryQuiet: BatteryHeadline(percent: 72, state: .onBattery, minutes: 540)
        case .menuBarBatteryUnreadable: BatteryHeadline(percent: nil, state: nil, minutes: nil)
        default: BatteryHeadline(percent: 72, state: .onBattery, minutes: 180)
        }
    }

    static func batteryApps(of scene: Main.SnapshotScene) -> BatteryApps {
        switch scene {
        case .menuBarBatteryFirst: .firstOpen
        case .menuBarBatteryQuiet: .quiet
        case .menuBarBatteryWaiting: .waiting
        case .menuBarBatteryNoList: .hidden
        default: .ranked(batteryRows)
        }
    }

    /// The mock's readings: 38% on twelve cores, 15.4 of 24 GB, 412 GB free; `low` leaves 18 GB.
    @MainActor static func readings(agents: PopoverAgents? = PopoverFixture.agents, low: Bool = false,
                                    scene: Main.SnapshotScene = .menuBarAgents) -> PopoverReadings {
        let gigabyte = 1_000_000_000.0, memoryUnit = 1_073_741_824.0
        var readings = PopoverReadings(usage: nil, groups: nil, sessions: nil, disk: nil, diskAlmostFull: false, lastScan: nil,
                                       battery: battery(of: scene), batteryApps: batteryApps(of: scene))
        readings.agents = agents
        switch scene {
        case .menuBarAgentsLow: readings.limits = limits(codex: true, low: true)
        case .menuBarAgentsOff: readings.limitsOff = [.claudeCode]
        default: readings.limits = limits()
        }
        readings.cpu = 38
        readings.cores = StatsBlocksFixture.coreLoads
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

private struct PopoverScene: View {
    let scene: Main.SnapshotScene
    @State private var page = PopoverPage.agents

    private var chosen: PopoverPage {
        switch scene {
        case .menuBarCPU, .menuBarCPULow: .cpu
        case .menuBarRAM: .ram
        case .menuBarNetwork: .network
        case .menuBarDisk, .menuBarDiskLow: .disk
        case .menuBarBattery, .menuBarBatteryLow, .menuBarBatteryCharging, .menuBarBatteryPlugged, .menuBarBatteryFirst, .menuBarBatteryQuiet,
             .menuBarBatteryWaiting, .menuBarBatteryUnreadable, .menuBarBatteryNoList, .menuBarBatteryDiskLow: .battery
        default: .agents
        }
    }

    private var readings: PopoverReadings {
        switch scene {
        case .menuBarNone: PopoverFixture.readings(agents: PopoverAgents(live: 0, working: 0, ended: 0, repos: []))
        case .menuBarCPULow, .menuBarDiskLow: PopoverFixture.readings(low: true)
        // The worst case: four limit lines, the limit warning and the disk warning together.
        case .menuBarAgentsLow: PopoverFixture.readings(low: true, scene: scene)
        case .menuBarBatteryDiskLow: PopoverFixture.readings(low: true, scene: scene)
        case .menuBarWaiting:
            // The first moments after opening: only the background record's readings, no sample of the popover's own yet.
            PopoverReadings(usage: nil, groups: nil, sessions: nil, disk: nil, diskAlmostFull: false, lastScan: nil,
                            battery: PopoverFixture.battery(of: scene))
        default: PopoverFixture.readings(scene: scene)
        }
    }

    var body: some View {
        PopoverFrame(readings: readings, record: scene == .menuBarNetwork ? ResourceFixture.record() : MachineRecord(), page: .constant(chosen),
                     actions: PopoverActions())
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.hairline))
    }
}
#endif
