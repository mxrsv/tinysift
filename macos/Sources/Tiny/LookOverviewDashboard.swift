import SwiftUI
import TinyEngine

// Overview as a card dashboard (spec 2026-12-08-overview-dashboard).
// The page is the toolbar (no range control) over one scroll of: Monitor and Smart Clean, the disk map, then two columns holding Caches
// and tools, Your files, Startup disk and Agent sessions, each card going to the shorter column. Content narrower than 600 pt is one
// column with Smart Clean first.
//
// Each card has a small host view that reads only the state it draws, so a tick redraws only what reads it: Monitor reads the 2 s
// readings and history; the map, the lists and the disk card read Smart Clean and Storage (a scan ending, the disk reading); the agents
// card reads the sessions. `LookOverviewDiskTileHost` set the pattern.
//
// Public API
//   LookOverviewDashboard(state:openSession:openMonitorSettings:)   the page's frame and cards
//   OverviewColumnsLayout(one:spacing:)                            children placed each into the shorter of two columns

struct LookOverviewDashboard: View {
    let state: AppState
    /// An agent session's row opens the session's panel in place (the page owns the panel).
    let openSession: (AgentSession) -> Void
    let openMonitorSettings: () -> Void
    /// The cards' width, measured; two columns until it is known.
    @State private var width: CGFloat = OverviewDashboardLayout.oneColumnBelow

    var body: some View {
        LookOverviewScrollPage(state: state, showsRange: false,
                               maxWidth: OverviewDashboardLayout.contentCap(sidebarWidth: state.sidebarWidth) ?? LookFrame.contentCap + 2 * LookFrame.side,
                               openMonitorSettings: openMonitorSettings) {
            let one = OverviewDashboardLayout.isOneColumn(contentWidth: width)
            VStack(alignment: .leading, spacing: LookFrame.gap) {
                if one {
                    LookOverviewCleanHost(state: state, minHeight: OverviewDashboardLayout.leadMinimum)
                    LookOverviewMonitorHost(state: state, minHeight: OverviewDashboardLayout.leadMinimum)
                } else {
                    HStack(spacing: LookFrame.gap) {
                        LookOverviewMonitorHost(state: state, height: OverviewDashboardLayout.leadHeight)
                        LookOverviewCleanHost(state: state, height: OverviewDashboardLayout.leadHeight)
                    }
                }
                LookOverviewDiskMapClock(state: state, mapHeight: one ? LookOverviewDiskMap.oneColumnHeight : LookOverviewDiskMap.twoColumnHeight)
                OverviewColumnsLayout(one: one, spacing: LookFrame.gap) {
                    LookOverviewCleanListClock(state: state, kind: .tools)
                    LookOverviewCleanListClock(state: state, kind: .files)
                    LookOverviewStartupDiskHost(state: state)
                    LookOverviewAgentsHost(state: state, open: openSession)
                }
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        }
    }
}

/// Children placed in order, each into the shorter of two columns (the left one on a tie), or all in one column.
struct OverviewColumnsLayout: Layout {
    let one: Bool
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? OverviewDashboardLayout.oneColumnBelow
        return CGSize(width: width, height: plan(width: width, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let planned = plan(width: bounds.width, subviews: subviews)
        for (subview, frame) in zip(subviews, planned.frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    private func plan(width: CGFloat, subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
        let column = one ? width : max(0, (width - spacing) / 2)
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }
        let which = OverviewDashboardLayout.columns(heights: heights, spacing: spacing, one: one)
        var filled: [CGFloat] = [0, 0]
        var frames: [CGRect] = []
        for (height, index) in zip(heights, which) {
            frames.append(CGRect(x: CGFloat(index) * (column + spacing), y: filled[index], width: column, height: height))
            filled[index] += height + spacing
        }
        return (frames, max(0, max(filled[0], filled[1]) - spacing))
    }
}

// MARK: Hosts

/// Monitor: the only card that redraws on the 2 s readings and the history tick.
private struct LookOverviewMonitorHost: View {
    let state: AppState
    var height: CGFloat?
    var minHeight: CGFloat?

    var body: some View {
        let usage = state.systemUsage
        let totalBytes = usage?.memoryTotalBytes ?? 0
        let lanes = state.machine?.overviewLanes(range: .quarter, totalBytes: totalBytes) ?? (cpu: LookLine.empty, memory: LookLine.empty, axis: [])
        let busiest = OverviewBusiest(groups: state.groups)
        LookOverviewMonitorCard(span: OverviewBusiest.span(of: lanes.cpu), height: height, minHeight: minHeight) {
            VStack(spacing: 0) {
                OverviewMonitorRow(name: "CPU", reading: LookOverviewModel.cpu(usage, line: lanes.cpu), line: lanes.cpu, tone: Theme.Look.cpu,
                                   most: busiest.cpu.map { "Most: \($0)" }, format: { ResourceFormat.percent($0) }, open: { state.screen = .cpu })
                OverviewMonitorDivider()
                OverviewMonitorRow(name: "Memory", reading: LookOverviewModel.memory(usage, line: lanes.memory), line: lanes.memory,
                                   tone: Theme.Look.memory, most: busiest.memory.map { "Most: \($0)" }, format: { ResourceFormat.bytes($0) },
                                   open: { state.screen = .memory })
            }
            .frame(maxHeight: .infinity)
        }
    }
}

private struct OverviewMonitorDivider: View {
    var body: some View { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
}

/// The busiest app by CPU and by memory, from the sample's app groups (a group with a bundle is an app).
struct OverviewBusiest {
    let cpu: String?
    let memory: String?

    init(groups: [AppGroup]) {
        let apps = groups.contains { $0.isApplication } ? groups.filter(\.isApplication) : groups
        cpu = apps.filter { ($0.cpuPercent ?? 0) > 0 }.max { ($0.cpuPercent ?? 0) < ($1.cpuPercent ?? 0) }?.name
        memory = apps.filter { ($0.memoryBytes ?? 0) > 0 }.max { ($0.memoryBytes ?? 0) < ($1.memoryBytes ?? 0) }?.name
    }

    /// `Last 15 min`, or the time the history really covers while it is shorter.
    static func span(of line: LookLine) -> String {
        let full = LookRange.quarter.span
        guard let first = line.runs.first?.first?.at, let last = line.live?.at else { return "Last 15 min" }
        let covered = last.timeIntervalSince(first)
        return covered >= full - ResourceSeries.sampleInterval ? "Last 15 min" : "Last \(ResourceFormat.span(covered))"
    }
}

/// One of the two Clean lists: reads Smart Clean's results only, and the kept last scan against `now` (`LookOverviewCleanListClock`).
struct LookOverviewCleanListHost: View {
    let state: AppState
    let kind: OverviewCleanLists.Kind
    var now: Date

    var body: some View {
        let clean = state.clean
        let status = SmartCleanStatus.of(clean)
        let layout = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
        let catalogue = clean.smartCards.map {
            OverviewCleanLists.Entry(id: $0.card.id, name: CleanCatalog.cardNames[$0.card.id] ?? $0.card.title, family: $0.family)
        }
        let refused = Set(catalogue.filter { layout.refused.contains($0.name) }.map(\.id))
        // After a relaunch the last scan's kept cards stand in for results while they are fresh (D17).
        let source = OverviewCleanLists.source(mode: status.mode, layout: layout, refused: refused, lastScan: clean.lastScan, catalogue: catalogue,
                                               now: now)
        let lists = OverviewCleanLists.make(phase: source.phase, catalogue: catalogue, cards: source.cards, refused: source.refused)
        LookOverviewCleanListCard(list: kind == .tools ? lists.tools : lists.files, scale: OverviewCleanLists.scale(cards: source.cards),
                                  open: { state.openCleanReview() })
    }
}

/// Startup disk: reads Storage's capacity and Smart Clean's ticks only.
private struct LookOverviewStartupDiskHost: View {
    let state: AppState

    var body: some View {
        let capacity = state.storage.diskCapacity ?? state.machine?.disk
        let deleted = OverviewStartupDisk.cleanFrees(from: state.clean)
        let disk = capacity.flatMap { $0.totalBytes > 0 ? $0 : nil }.map {
            OverviewStartupDisk.make(name: $0.name, totalBytes: $0.totalBytes, availableBytes: $0.availableBytes, deletedBytes: deleted)
        }
        LookOverviewStartupDiskCard(disk: disk, collecting: state.awaitsDiskReading) { state.screen = .storage }
    }
}

/// Agent sessions: reads the sessions and the limits only.
private struct LookOverviewAgentsHost: View {
    let state: AppState
    let open: (AgentSession) -> Void

    var body: some View {
        let now = state.sampledAt.map { _ in Date() } ?? Date()
        let sessions = state.readsAgents ? state.agentSessions : []
        let tiles = state.agentLimits.tiles(at: now, offerCollapsed: state.claudeOfferCollapsed, note: state.claudeLimitsError)
        let agents = LookAgents(sessions: sessions, tiles: tiles, working: state.workingAgentIDs)
        let limits = Dictionary(agents.rows.compactMap { row in OverviewAgentCard.limit(of: row.figure).map { (row.tool, $0) } },
                                uniquingKeysWith: { first, _ in first })
        let ports = state.portsByProcess
        let inputs = sessions.map { session in
            OverviewAgentCard.Session(id: session.id, tool: session.tool, name: session.label, cpuPercent: session.usage.cpuPercent,
                                      memoryBytes: session.usage.memoryBytes,
                                      ports: Array(Set(session.members.flatMap { ports[$0.identity] ?? [] })))
        }
        let card = OverviewAgentCard.make(sessions: inputs, limits: limits, working: agents.working)
        LookOverviewAgentsCard(card: card) { id in
            if let session = sessions.first(where: { $0.id == id }) { open(session) }
        }
    }
}

extension AppState {
    /// Overview's Scan: Smart Clean's own scan, started where the person is (this reverses NL-F14, which had no Scan on Overview).
    /// A folder's Smart Clean page, a scan that must first ask for access, a folder scan still settling, or a scan that is blocked (an operation
    /// runs, or the review is open) goes through Smart Clean's own
    /// entry point, which opens its page for the ask.
    func scanSmartCleanFromOverview() {
        if smartCleanFolder != nil || smartCleanFolderLeaving?.phase == .scanning || (permissions.asksBeforeScan && clean.discovery == nil)
            || clean.scanBlocked || clean.reviewing {
            findSpaceToClean()
            return
        }
        clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
    }
}
