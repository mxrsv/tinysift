#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Scenes for the stats pages by role's shared blocks (B1–B6), on the mocks' sample
/// data. Nothing reads the Mac. Each renders dark and light.
extension Main {
    static let statsPagesScenes: Set<SnapshotScene> = [.statsPagesVerdict, .statsPagesVerdictCalm, .statsPagesLogos,
                                                       .statsPagesCards, .statsPagesPopoverCPU, .statsPagesPopoverRAM, .statsPagesSidebar]

    @MainActor static func renderStatsPages(_ scene: SnapshotScene, to url: URL) async throws {
        try await render(StatsPagesGallery(scene: scene).padding(Theme.Space.s6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Theme.Look.page),
                         size: StatsPagesGallery.size(of: scene), to: url)
    }
}

/// One scene's blocks, at the width of the mocks' content panel.
private struct StatsPagesGallery: View {
    let scene: Main.SnapshotScene

    static func size(of scene: Main.SnapshotScene) -> NSSize {
        switch scene {
        case .statsPagesVerdict, .statsPagesVerdictCalm: NSSize(width: 1032, height: 440)
        case .statsPagesLogos: NSSize(width: 520, height: 220)
        case .statsPagesCards: NSSize(width: 1032, height: 300)
        case .statsPagesPopoverCPU, .statsPagesPopoverRAM: NSSize(width: 460, height: 560)
        case .statsPagesSidebar: NSSize(width: 640, height: 220)
        default: NSSize(width: 1032, height: 640)
        }
    }

    var body: some View {
        switch scene {
        case .statsPagesVerdict: verdicts(calm: false)
        case .statsPagesVerdictCalm: verdicts(calm: true)
        case .statsPagesLogos: logos
        case .statsPagesCards: cards
        case .statsPagesPopoverCPU: popover { StatsPagesPopoverFixture.process(lead: .cpu) }
        case .statsPagesPopoverRAM: popover { StatsPagesPopoverFixture.process(lead: .memory) }
        case .statsPagesSidebar: StatsPagesSidebarFixture()
        default: EmptyView()
        }
    }

    /// BL3 and BL4: the stacked logos on a card and in a dense row, one and two tools, and an agent row mark now drawn as its logo.
    private var logos: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            HStack(spacing: Theme.Space.s5) {
                AgentLogoStack(tools: [.claudeCode, .codex])
                AgentLogoStack(tools: [.claudeCode])
                AgentLogoStack(tools: [.codex])
                AgentLogoStack(tools: [.claudeCode, .codex], size: 20)
            }
            HStack(spacing: Theme.Space.s3) {
                StatsRowIconView(icon: .tools([.claudeCode, .codex]))
                Text(verbatim: ResourceTable.agentsName(count: 21)).font(.scaled(.body))
                Spacer(minLength: 0)
                StatsRowIconView(icon: .agent(.claudeCode))
                Text(verbatim: "claude").font(.scaled(.body))
                StatsRowIconView(icon: .agent(.codex))
                Text(verbatim: "codex").font(.scaled(.body))
            }
        }
        .padding(Theme.Space.s5).statsSurface()
    }

    /// PO1–PO4: the popover drawn inline on the panel surface, as `detailPopover` draws it for a scene.
    private func popover<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        return content().background(Theme.Look.sidebar, in: shape).overlay(shape.strokeBorder(Theme.hairline))
            .shadow(color: Theme.panelShadow, radius: 20, y: 10)
    }

    /// BL2: a hero card's label and rank marks.
    private var cards: some View {
        VStack(spacing: Theme.Space.s3) {
            HStack(spacing: Theme.Space.s3) {
                ForEach(1...2, id: \.self) { rank in
                    StatsCard {
                        HStack(spacing: 11) {
                            StatsRankMark(rank: rank)
                            AgentLogoStack(tools: rank == 1 ? [.claudeCode, .codex] : [.codex])
                            Text(verbatim: rank == 1 ? ResourceTable.agentsName(count: 21) : "Xcode").font(.scaled(.lead, .title))
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            .frame(height: 140)
            StatsLabelChip(text: "Suspects").frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func verdicts(calm: Bool) -> some View {
        VStack(spacing: Theme.Space.s3) {
            StatsVerdict(content: StatsPagesFixture.cpuVerdict(calm: calm))
            StatsVerdict(content: StatsPagesFixture.ramVerdict(calm: calm))
            StatsVerdict(content: StatsPagesFixture.agentsVerdict(calm: calm), style: .lean)
        }
    }
}

/// SB1 and SB2: the sidebar's search field-button and Agents row as a development build draws them, beside the `Nodes` candidates
/// and the mock's own SVG for the owner's pick (open question 8).
private struct StatsPagesSidebarFixture: View {
    @State private var state = AppState()

    /// The mock's `Nodes` (`shared/shell.js`), drawn the way the sidebar draws a symbol.
    private static let mockNodes: NSImage? = {
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 24 24" fill="none" stroke="black" stroke-width="1.7" \
            stroke-linecap="round" stroke-linejoin="round"><circle cx="6" cy="7" r="2.2"/><circle cx="18" cy="7" r="2.2"/>\
            <circle cx="12" cy="18" r="2.2"/><path d="M8.2 7h7.6M7.06 8.94l3.88 7.12M16.94 8.94l-3.88 7.12"/></svg>
            """
        let image = NSImage(data: Data(svg.utf8))
        image?.isTemplate = true
        return image
    }()

    private static let candidates = [StatsPagesSwitch.nodesSymbol, "point.3.filled.connected.trianglepath.dotted", "circle.hexagongrid"]

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s6) {
            VStack(alignment: .leading, spacing: 10) {
                SidebarSearchButton(state: state)
                SidebarRow(state: state, screen: .agents)
            }
            .frame(width: 220)
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                StatsSectionLabel(text: "Nodes candidates")
                HStack(spacing: Theme.Space.s5) {
                    candidate("Mock") {
                        if let image = Self.mockNodes { Image(nsImage: image).renderingMode(.template).resizable().frame(width: 18, height: 18) }
                    }
                    ForEach(Self.candidates, id: \.self) { name in
                        candidate(name) { Image(systemName: name).font(.icon(.medium)) }
                    }
                }
            }
        }
        .foregroundStyle(Theme.textSecondary)
        .onAppear { state.statsRegions = StatsPagesSwitch.built }
    }

    private func candidate<Mark: View>(_ name: String, @ViewBuilder mark: () -> Mark) -> some View {
        VStack(spacing: 6) {
            mark().frame(width: 28, height: 28).background(Theme.soft, in: RoundedRectangle(cornerRadius: 7))
            Text(verbatim: name).font(.scaled(.micro)).foregroundStyle(Theme.textMuted).lineLimit(2).multilineTextAlignment(.center)
                .frame(width: 96)
        }
    }
}

/// The popover's sample object: Chrome (38 processes in the mock, five here).
@MainActor enum StatsPagesPopoverFixture {
    private static let mebibyte: UInt64 = 1 << 20

    private static func process(_ pid: UInt32, _ name: String, parent: UInt32 = 1, cpu: Float, memory: UInt64, path: String? = nil,
                                start: UInt64? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: start ?? 1_762_400_000 + UInt64(pid),
                       cpuPercent: cpu, cpuMeasured: true, memoryBytes: memory, executablePath: path, refusal: nil)
    }

    private static var chrome: AppGroup {
        AppGroup(id: "chrome", name: "Google Chrome", bundlePath: "/Applications/Google Chrome.app", members: [
            process(812, "Google Chrome", cpu: 5, memory: 900 * mebibyte, path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"),
            process(820, "Google Chrome Helper (GPU)", parent: 812, cpu: 14, memory: 300 * mebibyte),
            process(830, "Google Chrome Helper (Renderer)", parent: 812, cpu: 9, memory: 1_400 * mebibyte),
            process(840, "Google Chrome Helper", parent: 812, cpu: 2, memory: 100 * mebibyte),
            process(850, "Google Chrome Helper (Renderer)", parent: 812, cpu: 1, memory: 1_420 * mebibyte),
        ])
    }

    /// Forty readings two seconds apart (the mock's strip), peaking at 96%.
    private static var cpuSeries: ResourceSeries {
        var series = ResourceSeries()
        let start = Date(timeIntervalSinceReferenceDate: 784_000_000)
        let values: [Double] = [24, 26, 22, 28, 31, 27, 25, 30, 34, 29, 26, 41, 72, 96, 81, 55, 38, 30, 28, 27,
                                25, 29, 33, 30, 26, 24, 27, 31, 35, 32, 28, 26, 29, 33, 36, 31, 29, 30, 32, 31]
        for (index, value) in values.enumerated() { series.append(value, at: start.addingTimeInterval(Double(index) * 2)) }
        return series
    }

    static func process(lead: PopoverLead) -> some View {
        let model = ProcessPopoverModel.make(chrome, lead: lead, cpu: cpuSeries, memory: nil, totalMemory: 64 << 30, parent: "launchd (1)",
                                             ports: [])
        return ProcessPopoverContent(model: model, icon: .item(.app(URL(fileURLWithPath: "/Applications/Google Chrome.app"))),
                                     cpuSeries: cpuSeries) { _ in }
    }
}

/// The mocks' sample figures, so a scene sits beside its mock with the same numbers.
enum StatsPagesFixture {
    private static func app(_ name: String) -> StatsRowIcon { .item(.app(URL(fileURLWithPath: "/Applications/\(name).app"))) }

    static func cpuVerdict(calm: Bool) -> VerdictContent {
        if calm {
            return VerdictContent(total: "9", unit: "%", second: VerdictLine([.strong("10 of 12 cores free")]),
                                  sentence: VerdictLine([.plain("The Mac is "), .strong("mostly idle"), .plain(". Nothing has been above one core.")]),
                                  side: .load(.easing, now: "1.8", fifteen: "2.4"))
        }
        return VerdictContent(total: "38", unit: "%", second: VerdictLine([.strong("7 of 12 cores free")]),
                              sentence: VerdictLine([.strong("Xcode"), .plain(" and "), .strong("your agents"), .plain(" account for "),
                                                     .strong("54%"), .plain(" of the load.")]),
                              side: .load(.rising, now: "6.1", fifteen: "4.8"))
    }

    static func ramVerdict(calm: Bool) -> VerdictContent {
        let swap = calm
            ? VerdictReading(label: "Swap", value: "1.2 GB", change: VerdictChange(arrow: nil, text: "no change in 1 h"))
            : VerdictReading(label: "Swap", value: "1.2 GB", change: VerdictChange(arrow: ChangeArrow(.swap, .rising), text: "0.4 GB in 1 h"))
        return VerdictContent(total: "41.2", unit: "of 64 GB", second: VerdictLine([.strong("22.8 GB free or cached")]),
                              sentence: VerdictLine([.plain("Your "), .strong("agents"), .plain(" and "), .strong("Chrome"), .plain(" hold "),
                                                     .strong("37%"), .plain(" of memory in use.")]),
                              badge: VerdictBadge(label: "Pressure", word: "Normal"), note: swap)
    }

    static func agentsVerdict(calm: Bool) -> VerdictContent {
        if calm {
            return VerdictContent(total: "21", unit: "live sessions", second: VerdictLine([.strong("0 working"), .plain(" · 21 idle")]))
        }
        return VerdictContent(total: "21", unit: "live sessions", second: VerdictLine([.strong("3 working"), .plain(" · 17 idle · 1 ended")]),
                              sentence: VerdictLine([.plain("Claude Code’s 5-hour limit runs out around "), .strong("14:10"), .plain(", "),
                                                     .strong("20 minutes"), .plain(" before it resets.")]))
    }
}
#endif
