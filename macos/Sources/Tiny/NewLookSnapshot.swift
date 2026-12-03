#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Scenes for the new look (plan task 06 onward), on sample data fed to the same
/// models the window uses. Dark only: the new look is dark while it is behind its switch (NL-U66). A scene is a render, not the
/// running app.
extension Main {
    static let newLookScenes: Set<SnapshotScene> = [.newLookBlocks, .newLookBlocksWaiting, .newLookTable, .newLookToast]

    @MainActor static func renderNewLook(_ scene: SnapshotScene, to url: URL) async throws {
        try await render(NewLookGallery(scene: scene).lookAppearance(), size: NewLookGallery.size(of: scene), to: url)
    }
}

/// The shared blocks of plan task 06, one gallery per scene at the content width of the reference window (1180 − 200 pt sidebar).
private struct NewLookGallery: View {
    let scene: Main.SnapshotScene
    @State private var range = LookRange.hour

    static func size(of scene: Main.SnapshotScene) -> NSSize {
        switch scene {
        case .newLookTable: NSSize(width: 980, height: 520)
        case .newLookToast: NSSize(width: 980, height: 420)
        default: NSSize(width: 980, height: 1400)
        }
    }

    var body: some View {
        Group {
            switch scene {
            case .newLookTable: table
            case .newLookToast: toasts
            default: blocks(waiting: scene == .newLookBlocksWaiting)
            }
        }
        .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.Look.page)
    }

    /// `ActionToast` in each state: a Quit waiting, then a success, an info, a failure and an unknown outcome.
    private var toasts: some View {
        let banners: [ActionState.Banner] = [
            .running(RunningAction(id: UUID(), summary: "Quitting Google Chrome")),
            .notice(ActionNotice(tone: .success, text: "Google Chrome quit.")),
            .notice(ActionNotice(tone: .info, text: "Slack had already quit. Nothing was sent.")),
            .notice(ActionNotice(tone: .failure, text: "macOS refused to quit WindowServer. Nothing was sent.")),
            .notice(ActionNotice(tone: .unknown, text: "Tiny stopped during: Quit Xcode. Its result is unknown. Check the target before trying again.")),
        ]
        // Over a card, as a toast sits over a page's cards: the right half shows it against the page.
        return VStack(spacing: LookFrame.gap) {
            ForEach(banners.indices, id: \.self) { ActionToast(banner: banners[$0]) {} }
        }
        .padding(.vertical, LookFrame.gap)
        .frame(maxWidth: .infinity)
        .background(alignment: .leading) { Color.clear.lookCard().containerRelativeFrame(.horizontal) { width, _ in width / 2 } }
    }

    private func blocks(waiting: Bool) -> some View {
        let fixture = NewLookFixture(minutes: waiting ? 0 : 20)
        return VStack(alignment: .leading, spacing: LookFrame.gap) {
            LookPageHeader(title: "Overview") {
                Label("Nothing needs you", systemImage: "checkmark.circle.fill").font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
            } controls: {
                if let since = fixture.history.since(for: range) { LookSince(date: since) }
                LookRangeControl(range: $range, covered: fixture.history.covered)
                LookIconButton(symbol: "ellipsis", label: "More", boxed: true) {}
            }
            HStack(spacing: LookFrame.gap) {
                LookReadingCard(symbol: "cpu", label: "CPU", reading: waiting ? LookReading() : fixture.cpu, color: Theme.Look.data,
                                format: { ResourceFormat.percent($0) })
                LookReadingCard(symbol: "memorychip", label: "Memory", reading: waiting ? LookReading(unavailable: true) : fixture.memory,
                                color: Theme.Look.memory, format: { ResourceFormat.bytes($0) })
                LookReadingCard(symbol: "internaldrive", label: "Disk",
                                reading: LookReading(figure: "88%", second: "870 of 994 GB", severity: .warning,
                                                     line: LookLine.disk(DiskRecord(), span: 3600, now: fixture.now, current: 88)),
                                color: Theme.Look.disk, format: { ResourceFormat.percent($0) })
            }
            HStack(spacing: LookFrame.gap) {
                LookUsageCard(reading: waiting ? LookReading() : fixture.cpu, color: Theme.Look.data, format: { ResourceFormat.percent($0) },
                              spokenLabel: "CPU usage") {
                    Text("Usage").font(.scaled(.lead, .title))
                }
                .frame(maxWidth: .infinity)
                LookBreakdownCard(title: "Breakdown", whole: "(12 cores)", breakdown: waiting ? nil : fixture.cpuBreakdown,
                                  figure: { ResourceFormat.percent($0.value) }, showsShare: false)
                    .frame(width: 440)
            }
            LookBreakdownCard(title: "Breakdown", whole: "(24 GB)", breakdown: waiting ? nil : fixture.memoryBreakdown,
                              figure: { "\(ResourceFormat.decimal($0.value, digits: 1)) GB" })
            HStack(spacing: LookFrame.gap) {
                LookButton(title: "Review Details...") {}
                LookButton(title: "Clean 1.6 GB", kind: .filled) {}
                LookButton(title: "Clean", kind: .filled) {}.disabled(true)
                LookChip(text: "1.8 GB found")
                LookStateIcon(severity: .warning)
                LookStateIcon(severity: .critical)
            }
            missingBlocks
        }
    }

    @State private var searchText = ""
    @State private var typedText = "Downloads"
    @State private var switchOn = true
    @State private var switchOff = false

    /// Plan task 07: the fields, the switch, the callouts, the floating surfaces and the link the older screens need.
    private var missingBlocks: some View {
        VStack(alignment: .leading, spacing: LookFrame.gap) {
            specimen("LookField") {
                LookField(text: $searchText, prompt: "Search", symbol: "magnifyingglass") {
                    Text("⌘F").font(.scaled(.caption))
                }.frame(width: 200)
                LookField(text: $typedText, prompt: "Folder name").frame(width: 200)
                LookField(text: $searchText, prompt: "Disabled", symbol: "magnifyingglass").frame(width: 160).disabled(true)
            }
            specimen("LookSwitch and LookLink") {
                Toggle("On", isOn: $switchOn).labelsHidden().toggleStyle(LookSwitchStyle())
                Toggle("Off", isOn: $switchOff).labelsHidden().toggleStyle(LookSwitchStyle())
                Toggle("On, disabled", isOn: .constant(true)).labelsHidden().toggleStyle(LookSwitchStyle()).disabled(true)
                Toggle("Off, disabled", isOn: .constant(false)).labelsHidden().toggleStyle(LookSwitchStyle()).disabled(true)
                LookLink(title: "Learn more") {}
                LookLink(title: "Disabled link") {}.disabled(true)
            }
            specimen("LookCallout") {
                VStack(spacing: Theme.Space.s2) {
                    LookCallout(tone: .neutral) { Text("A neutral note inside a card.") }
                    LookCallout(tone: .info) { Text("Information: the scan reads your home folder only.") }
                    LookCallout(tone: .warning) { Text("Warning: the disk is almost full.") }
                    LookCallout(tone: .critical) { Text("Critical: the cleanup could not finish.") }
                }.frame(width: 420)
            }
            specimen("lookFloating, lookDialog, LookScrim") {
                Text("Floating card").padding(Theme.Space.s4).lookFloating()
                Text("Dialog card").padding(Theme.Space.s5).lookDialog()
                ZStack {
                    Theme.Look.page
                    LookScrim()
                    Text("Over the scrim").padding(Theme.Space.s4).lookFloating()
                }.frame(width: 220, height: 90).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.group))
            }
            specimen("LookTooltip") { tooltips }
        }
        .padding(.top, LookFrame.gap)
    }

    /// A part's, a line chart's and a seam's tooltip over a card, then a stacked bar with its legend while the pointer is on its
    /// left end (kept inside the bar) and while it is on a legend item (the bar's part lights and the other items dim).
    private var tooltips: some View {
        let names = ["ChatGPT", "Google Chrome", "UTM", "GitHub Desktop", "56 others"], sizes = ["1.86 GB", "1.54 GB", "1.39 GB", "1.17 GB", "14.26 GB"]
        let shares = [0.09, 0.075, 0.068, 0.057, 0.7]
        let segments = names.indices.map { index in
            LookStackedBar.Segment(name: names[index], value: sizes[index], share: shares[index],
                                   color: index < 4 ? Theme.Look.parts[index] : Theme.Look.well)
        }
        let legend = segments.map { LookLegend.Item(name: $0.name, value: $0.value, color: $0.color) }
        return VStack(alignment: .leading, spacing: Theme.Space.s6 * 2) {
            HStack(spacing: LookFrame.gap) {
                LookTooltip(swatch: Theme.Look.parts[2], name: "UTM", figure: "1.39 GB", detail: "7%")
                LookTooltip(swatch: Theme.Look.data, form: .dot, figure: "42%", detail: "14:32")
                LookTooltip(name: "Off 30 min", detail: "13:40–14:10")
            }
            ForEach(["ChatGPT", "UTM"], id: \.self) { lit in
                VStack(alignment: .leading, spacing: Theme.Space.s2) {
                    LookStackedBar(segments: segments, lit: .constant(lit)).frame(height: Theme.LookSize.storageBar)
                    LookLegend(items: legend, packed: true, lit: .constant(lit))
                }
            }
        }
        .frame(width: 620, alignment: .leading)
        .padding(Theme.Space.s4).padding(.top, Theme.Space.s6).lookCard()
    }

    private func specimen<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            Text(title).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.ink3)
            HStack(alignment: .center, spacing: LookFrame.gap) { content() }
        }
    }

    private var table: some View {
        let rows = NewLookFixture.rows
        return LookTable(title: "Top Processes", tabs: NewLookFixture.tabs, tab: nil, columns: LookTableColumns(main: "CPU", last: "Memory"),
                         rows: rows, maxRows: 8, selected: rows.first?.id, pickTab: { _ in }, search: {}, pick: { _ in }, more: {}) {
            LookTableFooter(processes: 182) {}
        }
        .frame(width: 600, height: 470)
        .padding(.top, LookFrame.gap)
    }
}

/// Sample readings: a 12-core Mac with 24 GB, `minutes` of history at the record's 10 s pace (`LookSample`, which the welcome page's
/// previews read too).
@MainActor struct NewLookFixture {
    let now = LookSample.now
    let record: MachineRecord
    let history: LookHistory

    init(minutes: Int) {
        record = LookSample.record(minutes: minutes)
        history = LookHistory(record)
    }

    static let gibibyte = LookSample.gibibyte

    var cpu: LookReading { LookSample.cpu(record, history: history) }

    var memory: LookReading { LookSample.memory(record, history: history) }

    var cpuBreakdown: LookBreakdown? {
        LookBreakdown.cpu(StatsSplit(parts: [(.apps, 22), (.agents, 9)], total: 36, remainder: .macOS))
    }

    var memoryBreakdown: LookBreakdown? {
        LookBreakdown.memory(StatsSplit(parts: [(.apps, 9.8), (.agents, 1.6), (.compressed, 1.2)], total: 14.8, remainder: .macOS), totalGiB: 24)
    }

    static let tabs: [LookSegmented<StatsCategory?>.Item] = [
        .init(id: nil, title: "All"), .init(id: .apps, title: "Apps"), .init(id: .agents, title: "Agents"), .init(id: .macOS, title: "macOS"),
    ]

    static let rows: [LookTableRow] = [
        ("Xcode", 7, "38.0%", 0.38, "6.1 GB"), ("Google Chrome", 17, "16.0%", 0.16, "2.7 GB"), ("Claude Code · tinysift", 4, "12.0%", 0.12, "1.9 GB"),
        ("Docker", 3, "7.0%", 0.07, "1.1 GB"), ("WindowServer", 1, "6.0%", 0.06, "920 MB"), ("Slack", 4, "3.0%", 0.03, "580 MB"),
        ("Codex · tinysift-core", 2, "3.0%", 0.03, "476 MB"), ("A very long application name that has to truncate at the tail", 1, "1.0%", 0.01, "228 MB"),
        ("Spotify", 1, "1.0%", 0.01, "198 MB"),
    ].map { name, count, figure, share, memory in
        LookTableRow(id: name, name: name, processes: count, icon: .none, category: .apps, figure: figure, share: share, last: .text(memory),
                     value: share)
    }
}
#endif
