#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Scenes of the redrawn popover's pages (task 08), each the page alone in the frame's slot
/// with the frame's inset, on the approved mock's sample data (`MOCK?surface=pop2&ppage=all`). Nothing reads the Mac.
extension Main {
    static let popoverPageScenes: Set<SnapshotScene> = [
        .popoverPageCPU, .popoverPageRAM, .popoverPageAgents, .popoverPageNetwork, .popoverPageDisk, .popoverPageBattery,
        .popoverPageCPUScrolled, .popoverPageRAMHover, .popoverPageRAMHoverName, .popoverPageFirstOpen, .popoverPageDiskFirstOpen,
        .popoverPageAgentsNone, .popoverPageAgentsOff, .popoverPageAgentsNotify, .popoverPageBatteryFirst
    ]

    /// The slot `PopoverTabbedFrame` gives a page: the popover's 480 × 660 less its search field, tabs (57), Clean rail (59) and footer
    /// (34); the page draws inside the frame's inset.
    static let popoverPageBox = NSSize(width: PopoverFrameSize.width, height: 510 - PopoverSearchLayout.barHeight)

    @MainActor static func renderPopoverPage(_ scene: SnapshotScene, to url: URL) async throws {
        for source in PopoverPageFixture.iconSources {
            _ = await ItemIconLoader.shared.load(source, points: CGSize(width: PopoverMetrics.logo, height: PopoverMetrics.logo), scale: 2)
        }
        try await render(PopoverPageScene(scene: scene)
                            .padding(.horizontal, PopoverFrameLayout.pageSide).padding(.vertical, PopoverFrameLayout.pageTop)
                            .frame(width: popoverPageBox.width, height: popoverPageBox.height)
                            .background(Theme.Look.page).lookAppearance(), size: popoverPageBox, to: url)
    }
}

/// The mock's data set, one source for every page scene (W23).
enum PopoverPageFixture {
    private static let gigabyte = 1_000_000_000.0
    private static let gibibyte = LookOverviewModel.gibibyte

    private static func app(_ name: String) -> ItemIconSource {
        let path = switch name {
        case "Finder": "/System/Library/CoreServices/Finder.app"
        case "Safari": "/Applications/Safari.app"
        default: "/Applications/\(name).app"
        }
        return .app(URL(fileURLWithPath: path))
    }

    private static let cpuApps: [(String, Double)] = [("Xcode", 182), ("Docker", 96), ("Safari", 41), ("Slack", 18), ("Figma", 9), ("Spotify", 6),
        ("Google Chrome", 3), ("Finder", 2.6), ("Discord", 2.1), ("Telegram", 1.4), ("Raycast", 1.1), ("Obsidian", 0.8), ("Cursor", 0.5)]
    private static let memoryApps: [(String, Double)] = [("Xcode", 3.8), ("Docker", 2.6), ("Safari", 1.9), ("Slack", 0.9), ("Figma", 0.8),
        ("Spotify", 0.5), ("Google Chrome", 0.3), ("Discord", 0.28), ("Telegram", 0.22), ("Obsidian", 0.19), ("Finder", 0.12), ("Raycast", 0.09),
        ("Cursor", 0.07)]
    private static let largest: [(String, Double)] = [("Xcode", 11.8), ("Docker", 4.1), ("Visual Studio Code", 2.9), ("Figma", 0.6), ("Spotify", 0.4),
        ("Cursor", 0.38), ("Discord", 0.31), ("Obsidian", 0.26), ("Telegram", 0.22), ("Raycast", 0.09)]

    static var iconSources: [ItemIconSource] { Set((cpuApps + largest).map(\.0)).map(app) }

    /// The mock's limits in its default state (`fstate=will`): Claude Code's 5-hour window low.
    static func limits(now: Date = Date()) -> [OverviewLimit] {
        func window(_ tool: AgentTool, _ label: String, _ left: Double, hours: Double) -> OverviewLimit {
            var window = AgentLimitWindow(label: label, percentLeft: left, resetsIn: "—")
            window.resetsAt = now.addingTimeInterval(hours * 3600)
            return OverviewLimit(tool: tool, window: window, now: now)
        }
        return [window(.claudeCode, "5-hour", 8, hours: 2.8), window(.claudeCode, "Weekly", 41, hours: 66.8),
                window(.codex, "5-hour", 36, hours: 2), window(.codex, "Weekly", 63, hours: 137.8)]
    }

    static let agents = PopoverAgents(live: 19, working: 7, ended: 0, repos: [
        repo("tinysift", [.claudeCode], "1 working · 1 idle", "13%"), repo(".claude", [.claudeCode], "1 working · 2 idle", "8%"),
        repo("tinysift", [.claudeCode, .antigravity], "2 working · 3 idle", "6%"), repo("sample-deck", [.codex, .claudeCode], "2 working", "5%"),
        repo("tinysift-core", [.claudeCode, .codex], "1 working · 1 idle", "4%"),
        repo("weather-api", [.claudeCode], "2 idle", "idle 12m", dimmed: true), repo("notes-app", [.claudeCode], "1 idle", "idle 2h", dimmed: true),
        repo("sample-docs", [.claudeCode], "1 idle", "idle 5h", dimmed: true), repo("media-kit", [.codex], "1 idle", "idle 1d", dimmed: true)
    ])

    private static func repo(_ name: String, _ tools: [AgentTool], _ words: String, _ last: String, dimmed: Bool = false) -> PopoverRepo {
        PopoverRepo(id: name, name: name, tools: tools, words: words, last: last, dimmed: dimmed)
    }

    /// The mock's energy list: apps, and one Claude Code session third.
    static let energy: [BatteryAppRow] = {
        let names = ["Xcode", "Docker", "tinysift", "Safari", "Slack", "Figma", "Notion", "Discord", "Telegram", "Spotify", "Finder"]
        return names.enumerated().map { index, name in energyRow(name, place: index + 1, session: name == "tinysift") }
    }()

    private static func energyRow(_ name: String, place: Int, session: Bool) -> BatteryAppRow {
        let ratio = 1 / Double(place)
        guard session else {
            return BatteryAppRow(id: .group(name), name: name, icon: app(name), tool: nil, place: place, ratio: ratio, cpuPercent: nil)
        }
        return BatteryAppRow(id: .session(name), name: "Claude Code · \(name)", icon: nil, tool: .claudeCode, place: place, ratio: ratio, cpuPercent: nil)
    }

    private static func list(_ apps: [(String, Double)], floor: Double = 0, figure: (Double) -> String) -> [PopoverApp] {
        PopoverApp.shared(apps.map { (PopoverApp(id: $0.0, name: $0.0, icon: app($0.0), figure: figure($0.1)), $0.1) }, floor: floor)
    }

    /// The frame's scenes keep their own readings and take the page lists from here, so each tab shows its page.
    @MainActor static func lists(_ readings: PopoverReadings) -> PopoverReadings {
        var filled = readings
        let mock = Self.readings(scene: .popoverPageCPU)
        filled.logicalCores = mock.logicalCores
        filled.cpuList = mock.cpuList
        filled.memoryList = mock.memoryList
        filled.largestList = mock.largestList
        filled.memoryBreakdown = mock.memoryBreakdown
        return filled
    }

    /// Every reading of the mock: 34% on twelve cores, 13.1 of 16 GB at Warning, 18 of 494 GB free, 82% on battery.
    @MainActor static func readings(scene: Main.SnapshotScene) -> PopoverReadings {
        let first = scene == .popoverPageFirstOpen
        let batteryApps: BatteryApps = scene == .popoverPageBatteryFirst ? .firstOpen : .ranked(energy)
        var readings = PopoverReadings(usage: nil, groups: nil, sessions: nil, disk: nil, diskAlmostFull: false, lastScan: nil,
                                       battery: BatteryHeadline(percent: 82, state: .onBattery, minutes: 200), batteryApps: batteryApps)
        guard !first else { return readings }
        readings.cpu = 34
        readings.logicalCores = 12
        readings.cpuList = list(cpuApps, floor: PopoverReadings.oneCore) { ResourceFormat.percent($0) }
        readings.pressure = .warning
        readings.memoryUsed = UInt64(13.1 * gibibyte)
        readings.memoryTotal = UInt64(16 * gibibyte)
        readings.swapUsed = UInt64(2.4 * gibibyte)
        readings.memoryList = list(memoryApps) { "\(ResourceFormat.decimal($0, digits: $0 < 1 ? 2 : 1)) GB" }
        readings.memoryBreakdown = LookBreakdown.memory(StatsSplit(parts: [(.apps, 9.4), (.agents, 1.6)], total: 13.1, remainder: .macOS), totalGiB: 16)
        readings.networkReceived = 2_400_000
        readings.networkSent = 180_000
        readings.diskTotal = UInt64(494 * gigabyte)
        readings.diskFree = UInt64(18 * gigabyte)
        readings.diskAlmostFull = true
        readings.cleanTotal = "6.2 GB to clean"
        // Applications has not listed yet, and a disk scan runs: Largest apps waits and the scanning mark shows.
        readings.diskScanning = scene == .popoverPageDiskFirstOpen
        if scene != .popoverPageDiskFirstOpen {
            readings.largestList = list(largest) { "\(ResourceFormat.decimal($0, digits: $0 < 1 ? 2 : 1)) GB" }
        }
        readings.agents = scene == .popoverPageAgentsNone ? PopoverAgents(live: 0, working: 0, ended: 0, repos: []) : agents
        if scene == .popoverPageAgentsOff {
            readings.limits = Array(limits().prefix(2))
            readings.limitsOff = [.codex]
        } else {
            readings.limits = limits()
        }
        readings.worktreesToGo = 9
        readings.worktreesToGoBytes = UInt64(22.11 * gigabyte)
        readings.asksNotifications = scene == .popoverPageAgentsNotify
        return readings
    }
}

private struct PopoverPageScene: View {
    let scene: Main.SnapshotScene

    private var page: PopoverPage {
        switch scene {
        case .popoverPageCPU, .popoverPageCPUScrolled, .popoverPageFirstOpen: .cpu
        case .popoverPageRAM, .popoverPageRAMHover, .popoverPageRAMHoverName: .ram
        case .popoverPageNetwork: .network
        case .popoverPageDisk, .popoverPageDiskFirstOpen: .disk
        case .popoverPageBattery, .popoverPageBatteryFirst: .battery
        default: .agents
        }
    }

    var body: some View {
        let readings = PopoverPageFixture.readings(scene: scene)
        let record = ResourceFixture.record()
        switch scene {
        case .popoverPageCPUScrolled:
            // A long list scrolled to its end (AC-PO4): the card keeps its height and shows whole rows.
            VStack(spacing: PopoverMetrics.gap) {
                PopoverCPUPage(readings: readings, record: record, list: readings.cpuList, rows: PopoverRowActions(), scrolledToEnd: true) { EmptyView() }
            }
        case .popoverPageRAMHover, .popoverPageRAMHoverName:
            // A part lit from the ring, and from its name (AC-PO7).
            VStack(spacing: PopoverMetrics.gap) {
                PopoverRAMPage(readings: readings, list: readings.memoryList, rows: PopoverRowActions(),
                               hover: PopoverPartHover(id: "Agents", onRing: scene == .popoverPageRAMHover)) { EmptyView() }
            }
        default:
            PopoverPageContent(page: page, readings: readings, record: scene == .popoverPageFirstOpen ? MachineRecord() : record,
                               actions: PopoverPageActions())
        }
    }
}
#endif
