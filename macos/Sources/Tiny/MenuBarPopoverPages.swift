import SwiftUI
import TinyEngine

/// The chosen page's picture and list. Each page's picture follows the shape of its data, so no two look alike.
struct PopoverPageView: View {
    let page: PopoverPage
    let readings: PopoverReadings
    var record = MachineRecord()
    let actions: PopoverActions
    @Environment(\.appSettings) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(page.title).font(.scaled(.lead, weight: .semibold)).frame(height: 28, alignment: .leading)
                .padding(.bottom, Theme.Space.s2).accessibilityAddTraits(.isHeader)
            switch page {
            case .agents: agents
            case .cpu: cpu
            case .ram: ram
            case .network: network
            case .disk: disk
            case .battery: PopoverBatteryPage(readings: readings, actions: actions)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Agents

    /// Limits first, one line per window (MV-26), then the sessions counted and one row per repo, as many as fit (PG3, MV-28).
    @ViewBuilder private var agents: some View {
        ForEach(Array(readings.limits.enumerated()), id: \.element.id) { index, limit in
            PopoverLimitLine(limit: limit).overlay(alignment: .top) { if index > 0 { rule } }
        }
        ForEach(readings.limitsOff, id: \.self) { tool in
            HStack(spacing: 7) {
                ToolLogo(tool: tool, size: 13)
                Text("\(tool.displayName) limits are off")
            }
            .font(.scaled(.caption)).foregroundStyle(Theme.textMuted).frame(height: 26)
        }
        if let agents = readings.agents { sessions(agents) }
    }

    @ViewBuilder private func sessions(_ agents: PopoverAgents) -> some View {
        let afterLimits = !readings.limits.isEmpty || !readings.limitsOff.isEmpty
        if agents.live == 0 {
            Text(AgentsPresentation.noSessions(on: settings.agentToolsOn)).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(String(agents.live)).font(Theme.number(.title))
                Text(agents.summary).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
            }
            .padding(.top, afterLimits ? Theme.Space.s2 : 0).padding(.bottom, Theme.Space.s1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { if afterLimits { rule } }
            .accessibilityElement(children: .combine)
            HStack {
                Text("Repo")
                Spacer(minLength: 0)
                Text("CPU now · idle for")
            }
            .font(.scaled(.micro, lookV2: false)).foregroundStyle(Theme.textMuted).padding(.bottom, 2).accessibilityHidden(true)
            // Whole rows only, as many as the fixed height holds; the summary gives the total (MV-28).
            // Ahead of the disk warning's spacer, which would otherwise take half the room the rows fit in.
            GeometryReader { space in
                VStack(spacing: 0) {
                    ForEach(agents.repos.prefix(max(0, Int(space.size.height / PopoverRow<Text>.height)))) { repo in
                        PopoverRow(icon: .tools(repo.tools), name: repo.name, detail: repo.words, label: "\(repo.name), \(repo.words), \(repo.lastSpoken)",
                                   open: { actions.openRepo(repo.id) }) {
                            Text(repo.lastText).font(.scaled(.body, weight: .medium)).monospacedDigit()
                        }
                        .foregroundStyle(repo.dimmed ? Theme.textMuted : Theme.text)
                    }
                }
            }
            .layoutPriority(1)
        }
    }

    // MARK: CPU

    @ViewBuilder private var cpu: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(readings.cpu.map { String(Int($0.rounded())) } ?? PopoverReadings.unavailable).font(Theme.number(.title))
                if readings.cpu != nil { Text("%").font(.scaled(.body, weight: .medium)).foregroundStyle(Theme.textMuted) }
            }
            Text("of this Mac").font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
        }
        .padding(.bottom, Theme.Space.s2).accessibilityElement(children: .combine)
        CoreGrid.popover(readings.cores)
        separator
        appList(readings.topCPU, heading: ("Apps", "of one core"), page: .cpu)
    }

    // MARK: RAM

    @ViewBuilder private var ram: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Memory pressure").font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
            Text(readings.railValue(.ram)).font(Theme.number(.title)).foregroundStyle(Severity.memory(readings.pressure).tone?.text ?? Theme.text)
        }
        .accessibilityElement(children: .combine)
        RAMBar(parts: ramParts, total: readings.memoryTotal.map { Double($0) }).padding(.top, 10).padding(.bottom, Theme.Space.s2)
        figure("Used", readings.memoryUsedFigure)
        figure("Swap used", readings.swapFigure).padding(.top, 3)
        separator
        appList(readings.topMemory, heading: nil, page: .ram)
    }

    private var ramParts: [RAMBar.Part] {
        guard let apps = readings.memoryApps, let wired = readings.memoryWired, let compressed = readings.memoryCompressed else { return [] }
        return [(RAMBar.Part.Kind.apps, apps), (.wired, wired), (.compressed, compressed)].map {
            RAMBar.Part(kind: $0.0, bytes: Double($0.1), figure: ResourceFormat.bytes(Double($0.1)))
        }
    }

    private func figure(_ name: String, _ value: String?) -> some View {
        HStack {
            Text(name).foregroundStyle(Theme.Look.ink2)
            Spacer(minLength: 0)
            Text(value ?? PopoverReadings.unavailable).fontWeight(.semibold).monospacedDigit().foregroundStyle(Theme.text)
        }
        .font(.scaled(.caption)).accessibilityElement(children: .combine)
    }

    // MARK: Network

    /// The screen's ledger, stacked: each direction's label and figure over its own chart of the last five minutes.
    @ViewBuilder private var network: some View {
        NetworkLane(direction: .download, figure: readings.downloadFigure, record: record, range: .fiveMinutes, stacked: true, figureSize: .title,
                    showsPeak: false, clockTicks: 3, chartMinimumHeight: nil)
        NetworkLane(direction: .upload, figure: readings.uploadFigure, record: record, range: .fiveMinutes, stacked: true, figureSize: .title,
                    showsPeak: false, clockTicks: 3, chartMinimumHeight: nil)
    }

    // MARK: Disk

    @ViewBuilder private var disk: some View {
        let critical = readings.diskIsCritical
        let free = readings.diskFree.map { CleanCopy.byteParts($0) }
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
            Text(free?.number ?? PopoverReadings.unavailable).font(Theme.number(.title))
            if let free { Text(free.unit + " free").font(.scaled(.body, weight: .medium)).foregroundStyle(critical ? Theme.critical.text : Theme.textMuted) }
        }
        .foregroundStyle(critical ? Theme.critical.text : Theme.text).accessibilityElement(children: .combine)
        SegmentBar(parts: diskParts, total: readings.diskTotal.map { Double($0) }, height: 18, cornerRadius: 6, track: Theme.Look.track)
            .padding(.vertical, 10)
        HStack {
            if let total = readings.cleanTotal {
                Text(total).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).accessibilityLabel(readings.cleanTotalSpoken ?? total)
            }
            Spacer(minLength: 0)
            PopoverCapsule(title: "Review cleanup", trailingChevron: true, action: actions.reviewCleanup)
        }
        if readings.largestApps?.isEmpty == false {
            separator
            appList(readings.largestApps, heading: ("Largest apps", "without their data"), page: .disk)
        }
    }

    private var diskParts: [(color: Color, value: Double)] {
        guard let used = readings.diskUsed, let free = readings.diskFree else { return [] }
        let critical = readings.diskIsCritical
        return [(critical ? Theme.diskUsedCritical : Theme.diskUsed, Double(used)), (critical ? .clear : Theme.data, Double(free))]
    }

    // MARK: Shared

    private var rule: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }

    private var separator: some View {
        Rectangle().fill(Theme.hairline).frame(height: 1).padding(.top, 10).padding(.bottom, Theme.Space.s1)
    }

    /// Three apps and one figure each. Before a sample of the popover's own is current the list is empty, not zero.
    @ViewBuilder private func appList(_ apps: [PopoverApp]?, heading: (String, String)?, page: PopoverPage) -> some View {
        if let apps {
            if let heading {
                HStack {
                    Text(heading.0)
                    Spacer(minLength: 0)
                    Text(heading.1)
                }
                .font(.scaled(.caption)).foregroundStyle(Theme.textMuted).padding(.bottom, 2).accessibilityHidden(true)
            }
            ForEach(apps) { app in
                PopoverRow(icon: app.icon.map { .item($0) } ?? .none, name: app.name, label: "\(app.name), \(app.figure)",
                           open: { actions.openApp(app.id, page) }) {
                    Text(app.figure).font(.scaled(.body, weight: .medium)).monospacedDigit()
                }
            }
        }
    }
}

/// A row of an app or repo list: icon, name, one figure, and a chevron on hover. A click opens it in the window.
struct PopoverRow<Trailing: View>: View {
    let icon: StatsRowIcon
    let name: String
    /// Words after the name, quieter: a repo's `1 working · 2 idle`.
    var detail: String?
    let label: String
    let open: () -> Void
    @ViewBuilder let trailing: Trailing
    @State private var hovering = false
    static var height: CGFloat { 28 }
    private static var iconSize: CGFloat { 20 }
    /// Two tool logos, as `AgentLogoStack` overlaps them (30%) at the icon's size plus 2: every repo's name starts at the same place.
    private static var toolsSlot: CGFloat { (iconSize + 2) * 1.7 }

    var body: some View {
        HStack(spacing: 9) {
            StatsRowIconView(icon: icon, size: Self.iconSize)
                .frame(width: { if case .tools = icon { Self.toolsSlot } else { nil } }(), alignment: .leading)
            Text(name).font(.scaled(.body)).lineLimit(1).truncationMode(.middle)
            if let detail { Text(detail).font(.scaled(.caption)).foregroundStyle(.secondary).lineLimit(1).layoutPriority(-1) }
            Spacer(minLength: Theme.Space.s2)
            trailing
            Image(systemName: "chevron.right").font(.icon(.micro, weight: .semibold)).foregroundStyle(Theme.textMuted)
                .frame(width: 8).opacity(hovering ? 1 : 0)
        }
        .padding(.horizontal, 6).frame(height: Self.height)
        .background(hovering ? Theme.Selection.hover : .clear, in: RoundedRectangle(cornerRadius: 7))
        .padding(.horizontal, -6)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore).accessibilityLabel(label)
        .statsActivatable(cornerRadius: 7, focusTint: Theme.Selection.hover, action: open)
    }
}

/// One limit window on the Agents page (MV-26): the tool's logo, the window, what is left, when it resets, over the 6 pt bar (BL12).
private struct PopoverLimitLine: View {
    let limit: OverviewLimit

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                ToolLogo(tool: limit.tool, size: 13)
                Text(limit.window).foregroundStyle(Theme.Look.ink2)
                Text("\(limit.percentLeft)%").font(.scaled(.body, .title, today: .bold, lookV2: false)).monospacedDigit()
                    .foregroundStyle(limit.isLow ? Theme.Look.critical : Theme.text)
                Spacer(minLength: Theme.Space.s2)
                Text(limit.resets).monospacedDigit().foregroundStyle(Theme.Look.ink2)
            }
            .font(.scaled(.caption)).lineLimit(1)
            LimitBar(leftShare: limit.share, tool: limit.tool, low: limit.isLow, style: .board)
        }
        .padding(.vertical, 7)
        .accessibilityElement(children: .ignore).accessibilityLabel(limit.spoken)
    }
}

