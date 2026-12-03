#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// Scenes for the menu bar release's shared blocks (plan T3), on sample data from the approved mocks. Nothing reads the Mac.
extension Main {
    static let statsBlockScenes: Set<SnapshotScene> = [
        .statsSessionBar, .statsCoreGrid, .statsRAMBar, .statsRail, .statsLimitTile, .statsTable, .statsTableAgents, .statsTableStates, .statsControls
    ]

    @MainActor static func renderStatsBlocks(_ scene: SnapshotScene, to url: URL) async throws {
        let size = StatsBlocksGallery.size(of: scene)
        for source in StatsBlocksFixture.iconSources {
            _ = await ItemIconLoader.shared.load(source, points: CGSize(width: Theme.LookSize.rowMark, height: Theme.LookSize.rowMark), scale: 2)
        }
        try await render(StatsBlocksGallery(scene: scene).padding(Theme.Space.s4)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Theme.Look.page),
                         size: size, to: url)
    }
}

enum StatsBlocksFixture {
    private static let apps: [(name: String, bundle: String, cpu: Double, memory: Double, pid: Int)] = [
        ("Visual Studio Code", "/Applications/Visual Studio Code.app", 96, 4.2, 41_210), ("Google Chrome", "/Applications/Google Chrome.app", 41, 3.2, 41_877),
        ("Postman", "/Applications/Postman.app", 22, 1.8, 42_016), ("Safari", "/Applications/Safari.app", 14, 1.2, 42_301),
        ("Spotify", "/Applications/Spotify.app", 6, 0.5, 42_712), ("Discord", "/Applications/Discord.app", 4, 0.9, 43_055)
    ]
    private static let sessions: [(repo: String, tool: AgentTool, cpu: Double, memory: Double, pid: Int)] = [
        ("tinysift", .claudeCode, 98, 2.2, 48_213), ("sample-api", .claudeCode, 44, 0.9, 49_102), ("tinysift-core", .codex, 68, 1.4, 51_102)
    ]

    static var iconSources: [ItemIconSource] { apps.map { .app(URL(fileURLWithPath: $0.bundle)) } }

    static func gigabytes(_ value: Double) -> String { String(format: "%.1f GB", value) }

    /// The CPU page's rows: number and bar for CPU, memory second; or the other way round on RAM.
    static func tableRows(memoryFirst: Bool = false) -> [StatsRow<String>] {
        let largestMemory = 4.2, ceiling = 100.0
        func make(id: String, name: String, sub: String?, icon: StatsRowIcon, cpu: Double, memory: Double, pid: Int, tool: AgentTool?,
                  group: StatsGroup, repo: String?) -> StatsRow<String> {
            StatsRow(id: id, name: name, sub: sub, icon: icon, value: memoryFirst ? gigabytes(memory) : "\(Int(cpu))%",
                     share: memoryFirst ? memory / largestMemory : cpu / ceiling, other: memoryFirst ? "\(Int(cpu))%" : gigabytes(memory),
                     tool: tool, group: group, pid: pid, repo: repo, metrics: [.cpu: cpu, .memory: memory])
        }
        return sessions.map { make(id: $0.repo, name: $0.repo, sub: $0.tool.displayName, icon: .agent($0.tool), cpu: $0.cpu, memory: $0.memory, pid: $0.pid,
                                   tool: $0.tool, group: .agents, repo: $0.repo) }
            + apps.map { make(id: $0.name, name: $0.name, sub: nil, icon: .item(.app(URL(fileURLWithPath: $0.bundle))), cpu: $0.cpu, memory: $0.memory,
                              pid: $0.pid, tool: nil, group: .apps, repo: nil) }
    }

    /// `Running now` on Agents: no groups, the tool's logo, column titles above.
    static func sessionRows() -> [StatsRow<String>] {
        sessions.map { StatsRow(id: $0.repo, name: $0.repo, sub: $0.tool.displayName, icon: .tool($0.tool), value: "\(Int($0.cpu))%", share: $0.cpu / 100,
                                other: gigabytes($0.memory), tool: $0.tool, pid: $0.pid, repo: $0.repo) }
    }

    /// One session's process tree: children lose their icon.
    static func processRows() -> [StatsRow<String>] {
        [StatsRow(id: "48213", name: "claude", icon: .agent(.claudeCode), value: "62%", share: 62.0 / 98, other: "1.3 GB", tool: .claudeCode, pid: 48_213),
         StatsRow(id: "48240", name: "node", value: "21%", share: 21.0 / 98, other: "0.6 GB", tool: .claudeCode, pid: 48_240, isChild: true),
         StatsRow(id: "48391", name: "rg", value: "15%", share: 15.0 / 98, other: "0.3 GB", tool: .claudeCode, pid: 48_391, isChild: true)]
    }

    static let sessionDetail = StatsDetail(title: "tinysift", icon: .agent(.claudeCode), number: "98", unit: "%", unitLine: "of one core", facts: [
        .init(label: "Memory", value: "2.2 GB"), .init(label: "PID", value: "48213"), .init(label: "Parent", value: "zsh (48190)"),
        .init(label: "Repo", value: "~/dev/tinysift", isPath: true), .init(label: "Ran", value: "2h 14m · 38 CPU-min"),
        .init(label: "Runs from", value: "~/.local/bin/claude", isPath: true)
    ])

    static let appDetail = StatsDetail(title: "Visual Studio Code", icon: .item(.app(URL(fileURLWithPath: "/Applications/Visual Studio Code.app"))),
                                       number: "4.2 GB", unitLine: "memory", facts: [
        .init(label: "CPU", value: "96%"), .init(label: "PID", value: "41210"), .init(label: "Parent", value: "launchd (1)"),
        .init(label: "Runs from", value: "/Applications/Visual Studio Code.app", isPath: true)
    ])

    static let limits: [AgentLimitTile] = [
        AgentLimitTile(tool: .claudeCode, windows: [AgentLimitWindow(label: "5-hour", percentLeft: 62, resetsIn: "1h 40m"), AgentLimitWindow(label: "Weekly", percentLeft: 95, resetsIn: "5d 3h")]),
        AgentLimitTile(tool: .codex, windows: [AgentLimitWindow(label: "Weekly", percentLeft: 91, resetsIn: "2d 23h")])
    ]

    static let coreLoads: [Double] = [82, 64, 71, 38, 55, 22, 47, 31, 12, 9, 18, 6]

    static let ramParts = [RAMBar.Part(kind: .apps, bytes: 9.8, figure: "9.8 GB"), RAMBar.Part(kind: .wired, bytes: 3.2, figure: "3.2 GB"),
                           RAMBar.Part(kind: .compressed, bytes: 2.4, figure: "2.4 GB")]
}

/// A table with its own selection, sort and query, as a page would hold them.
private struct StatsTableFixture: View {
    let title: String
    var note: String?
    let rows: [StatsRow<String>]
    var sortOptions: [StatsSortKey] = []
    @State var sort: StatsSortKey = .cpu
    var searches = false
    @State var query = ""
    var columns: StatsColumnTitles?
    @State var selection: String?
    var collapsed: Set<StatsGroup> = []
    /// `nil` is a search that kept nothing: the list fills the width, as in the mock.
    let detail: StatsDetail?

    private var list: some View {
            StatsList(title: title, note: note, rows: rows, sortOptions: sortOptions, sort: sortOptions.isEmpty ? nil : $sort,
                      query: searches ? $query : nil, columns: columns, selection: $selection, menu: { _ in
                Button("Get Info") {}
                Button("Copy PID") {}
                Divider()
                Button("Quit…") {}
                Button("Force Quit…") {}
            }, collapsed: collapsed)
    }

    var body: some View {
        if let detail {
            StatsListDetailSplit { list } pane: { StatsDetailPane(detail: detail, requestQuit: {}, requestForceQuit: {}) }
        } else {
            list
        }
    }
}

private struct StatsBlocksGallery: View {
    let scene: Main.SnapshotScene
    @State private var range = StatsRange.oneHour
    @State private var sort = StatsSortKey.cpu
    @State private var tab = "Limits"
    @State private var emptySearch = ""
    @State private var filledSearch = "chrome"

    static func size(of scene: Main.SnapshotScene) -> NSSize {
        switch scene {
        case .statsSessionBar: NSSize(width: 660, height: 280)
        case .statsCoreGrid: NSSize(width: 620, height: 250)
        case .statsRAMBar: NSSize(width: 960, height: 120)
        case .statsRail: NSSize(width: 170, height: 280)
        case .statsLimitTile: NSSize(width: 1072, height: 500)
        case .statsTable: NSSize(width: 1072, height: 420)
        case .statsTableAgents: NSSize(width: 1072, height: 760)
        case .statsTableStates: NSSize(width: 1072, height: 1130)
        default: NSSize(width: 560, height: 180)
        }
    }

    var body: some View {
        switch scene {
        case .statsSessionBar: sessionBars
        case .statsCoreGrid: coreGrids
        case .statsRAMBar: ramBars
        case .statsRail: rails
        case .statsLimitTile: limitTiles
        case .statsTable: table
        case .statsTableAgents: agentTables
        case .statsTableStates: tableStates
        default: controls
        }
    }

    /// Popover width, at the three cases a page can hold; the second column shows the light fill's edge cases.
    private var sessionBars: some View {
        HStack(alignment: .top, spacing: Theme.Space.s4) {
            VStack(spacing: 6) {
                LargeSessionBar(name: "tinysift", detail: "Claude Code · 2.2 GB", value: "98", share: 98.0 / 100, tool: .claudeCode, open: {})
                LargeSessionBar(name: "sample-api", detail: "Claude Code · 0.9 GB", value: "44", share: 44.0 / 100, tool: .claudeCode, open: {})
                LargeSessionBar(name: "tinysift-core", detail: "Codex · 1.4 GB", value: "68", share: 68.0 / 100, tool: .codex, open: {})
            }.frame(width: 300)
            VStack(spacing: 6) {
                LargeSessionBar(name: "CPU", detail: "12 cores", value: "38", share: 0.38)
                LargeSessionBar(name: "tinysift", detail: "Claude Code", value: nil, share: nil, tool: .claudeCode)
                LargeSessionBar(name: "tinysift-core", detail: "Codex · 3.1 GB", value: "212", share: 1, tool: .codex)
            }.frame(width: 300)
        }
    }

    private var coreGrids: some View {
        HStack(alignment: .top, spacing: Theme.Space.s4) {
            CoreGrid.popover(StatsBlocksFixture.coreLoads).padding(Theme.Space.s3).frame(width: 300).statsSurface()
            CoreGrid(groups: [.init(title: "Performance", loads: StatsBlocksFixture.coreLoads.prefix(8).map { $0 }),
                              .init(title: "Efficiency", loads: StatsBlocksFixture.coreLoads.suffix(3).map { $0 } + [nil])])
                .padding(10).frame(width: 236).statsSurface()
        }
    }

    private var ramBars: some View {
        HStack(alignment: .top, spacing: Theme.Space.s4) {
            RAMBar(parts: StatsBlocksFixture.ramParts, total: 24).frame(width: 280).padding(Theme.Space.s3).statsSurface()
            RAMBar(parts: StatsBlocksFixture.ramParts, total: 24, rest: (name: "Cached and free", figure: "8.6 GB"), showsLegend: true)
                .frame(maxWidth: .infinity).padding(Theme.Space.s3).statsSurface()
        }
    }

    private func rail(page: PopoverPage, diskLow: Bool) -> some View {
        VStack(spacing: 2) {
            StatsRailItem(name: "3 sessions", label: "Agents", value: "3", symbol: PopoverPage.agents.screen.icon, selected: page == .agents, mark: .fine) {}
            StatsRailItem(name: "CPU", label: "CPU", value: "38%", symbol: PopoverPage.cpu.screen.icon, selected: page == .cpu, mark: .fine) {}
            StatsRailItem(name: "Memory pressure", label: "RAM", value: "Normal", symbol: PopoverPage.ram.screen.icon, selected: page == .ram, mark: .fine) {}
            StatsRailItem(name: "Disk", label: "Disk", value: diskLow ? "18 GB" : "412 GB", symbol: PopoverPage.disk.screen.icon, selected: page == .disk,
                          mark: diskLow ? .critical : .fine) {}
            StatsRailItem(name: "Battery", label: "Battery", value: "—", symbol: "battery.75percent") {}
        }
        .padding(.horizontal, 5).padding(.vertical, Theme.Space.s2).frame(width: 64).background(Theme.soft)
    }

    private var rails: some View {
        HStack(alignment: .top, spacing: Theme.Space.s3) {
            rail(page: .agents, diskLow: false)
            rail(page: .cpu, diskLow: true)
        }
    }

    private var limitTiles: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            LimitTileRow(limits: StatsBlocksFixture.limits)
            LimitTileRow(limits: [AgentLimitTile(tool: .claudeCode, windows: [AgentLimitWindow(label: "5-hour", percentLeft: 4, resetsIn: "12m"),
                                                                              AgentLimitWindow(label: "Weekly", percentLeft: 0, resetsIn: "5d 3h")]),
                                  AgentLimitTile(tool: .codex, windows: [AgentLimitWindow(label: "Weekly", percentLeft: 100, resetsIn: "6d 23h")])], open: {})
            // A reading that has gone old, and a shape this build cannot read.
            LimitTileRow(limits: [AgentLimitTile(tool: .claudeCode, windows: [AgentLimitWindow(label: "5-hour", percentLeft: 62, resetsIn: "1h 40m", age: "14m ago"),
                                                                              AgentLimitWindow(label: "Weekly", percentLeft: 95, resetsIn: "5d 23h", age: "14m ago")]),
                                  AgentLimitTile(tool: .codex, outcome: .unrecognised, at: .now)].compactMap { $0 })
        }
    }

    private var table: some View {
        StatsTableFixture(title: "Using the most", rows: StatsBlocksFixture.tableRows(), sortOptions: [.cpu, .memory, .name], searches: true,
                          selection: "tinysift", detail: StatsBlocksFixture.sessionDetail)
    }

    /// `Running now`, and one session's process tree with its receipt.
    private var agentTables: some View {
        VStack(spacing: Theme.Space.s3) {
            StatsTableFixture(title: "Running now", rows: StatsBlocksFixture.sessionRows(), columns: StatsColumnTitles(name: "Session", value: "CPU", other: "Memory"),
                              selection: "tinysift", detail: StatsBlocksFixture.sessionDetail)
            StatsTableFixture(title: "tinysift", note: "ran 2h 14m · 38 CPU-min", rows: StatsBlocksFixture.processRows(),
                              columns: StatsColumnTitles(name: "Process", value: "CPU", other: "Memory"), selection: "48240",
                              detail: StatsBlocksFixture.sessionDetail)
        }
    }

    /// RAM's order with the Agents group closed and a non-agent row selected; a search that keeps one row; a search that keeps none.
    private var tableStates: some View {
        VStack(spacing: Theme.Space.s3) {
            StatsTableFixture(title: "Holding the most", rows: StatsBlocksFixture.tableRows(memoryFirst: true), sortOptions: [.cpu, .memory, .name], sort: .memory,
                              searches: true, selection: "Google Chrome", collapsed: [.agents], detail: StatsBlocksFixture.appDetail)
            StatsTableFixture(title: "Using the most", rows: StatsBlocksFixture.tableRows(), sortOptions: [.cpu, .memory, .name], searches: true, query: "core",
                              selection: "tinysift-core", detail: StatsBlocksFixture.sessionDetail)
            StatsTableFixture(title: "Using the most", rows: StatsBlocksFixture.tableRows(), sortOptions: [.cpu, .memory, .name], searches: true, query: "nothing",
                              selection: nil, detail: nil)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            HStack(spacing: Theme.Space.s3) {
                StatsChipGroup(label: "Sort by", options: [StatsSortKey.cpu, .memory, .name].map { .init(value: $0, title: $0.rawValue) }, selection: $sort)
                StatsChipGroup(label: "Show", options: ["Limits", "Sessions"].map { .init(value: $0, title: $0) }, selection: $tab)
            }
            HStack(spacing: Theme.Space.s3) {
                StatsRangeControl(selection: $range)
            }
            HStack(spacing: Theme.Space.s3) {
                StatsSearchField(text: $emptySearch)
                StatsSearchField(text: $filledSearch)
                StatsMoreMenu(label: "Actions") { Button("Quit…") {} }
            }
        }
        .padding(Theme.Space.s3).statsSurface()
    }
}
#endif
