import SwiftUI

// The card dashboard's cards (spec 2026-12-08-overview-dashboard; DESIGN.md "Cards" rules 1 to 9): the shell, Monitor, Smart Clean's lead,
// the two Clean lists, Startup disk and Agent sessions. These are drawing only: each takes the model `OverviewDashboardModel` built, and
// `LookOverviewDashboardHosts` reads the state each one needs, so a tick redraws only the card that reads it.
//
// Public API
//   View.overviewCard()                  the filled card (rule 1)
//   OverviewCardHead                     the title, an optional dot and quiet line, the total on the right (rule 2)
//   LookOverviewMonitorCard              CPU and Memory with a 15 minute sparkline each
//   LookOverviewCleanCard                the one big figure and the page's primary action
//   LookOverviewCleanListCard            `Caches and tools` or `Your files`
//   LookOverviewStartupDiskCard          used, what Clean frees now, free
//   LookOverviewAgentsCard               at most three sessions by folder

extension View {
    /// A card of the dashboard: the card fill top to foot, radius 14, an inner line of 8% white (the same shell as the disk map).
    func overviewCard(height: CGFloat? = nil, minHeight: CGFloat? = nil) -> some View {
        padding(.horizontal, Theme.Space.s4).padding(.vertical, Theme.Space.s4)
            .frame(maxWidth: .infinity, minHeight: minHeight ?? height, maxHeight: height, alignment: .topLeading)
            .background {
                let shape = RoundedRectangle(cornerRadius: Theme.Look.DiskMap.cardRadius, style: .continuous)
                shape.fill(LinearGradient(colors: [Theme.Look.cardTop, Theme.Look.cardBottom], startPoint: .top, endPoint: .bottom))
                    .overlay(shape.strokeBorder(Theme.Look.DiskMap.cardRim, lineWidth: 1))
            }
    }
}

/// A card's head: the title (with a coloured dot on the lead cards), an optional quiet line under it, and what sits on the right.
struct OverviewCardHead<Trailing: View>: View {
    let title: String
    var dot: Color?
    var quiet: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Theme.Space.s2) {
                    if let dot { Circle().fill(dot).frame(width: Theme.Look.Dashboard.dot, height: Theme.Look.Dashboard.dot) }
                    Text(title).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.ink).lineLimit(1)
                }
                if let quiet { Text(quiet).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail) }
            }
            Spacer(minLength: Theme.Space.s2)
            trailing
        }
        .accessibilityAddTraits(.isHeader)
    }
}

private struct OverviewHairline: View {
    var body: some View { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
}

// MARK: Monitor

/// One reading of the Monitor card: its name, the figure, the quiet line, `Most: <app>`, and its sparkline. The row opens its page.
struct OverviewMonitorRow: View {
    let name: String
    let reading: LookReading
    let line: LookLine
    let tone: Color
    let most: String?
    let format: (Double) -> String
    let open: () -> Void

    var body: some View {
        let split = reading.figure.map(LookOverviewFigure.split)
        let spark: Color = switch reading.severity {
        case .normal: tone
        case .warning: Theme.Look.warning
        case .critical: Theme.Look.critical
        }
        HStack(spacing: Theme.Space.s4) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(name).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3)
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                    Text(reading.unavailable ? "Unavailable" : split?.number ?? "—")
                        .font(reading.unavailable ? .scaled(.lead, .title) : Theme.number(.figure))
                        .foregroundStyle(reading.unavailable ? Theme.Look.ink3 : reading.severity.lookInk)
                        .lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
                    if let unit = split?.unit, !reading.unavailable { Text(unit).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink2).fixedSize() }
                }
                if let second = reading.second, !reading.unavailable {
                    Text(second).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail)
                }
                if let most { Text(most).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(1).mayCutOff().truncationMode(.tail) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LookOverviewSpark(line: reading.line.isEmpty ? line : reading.line, color: spark, format: format)
                .frame(maxWidth: .infinity).frame(height: LookOverviewTileLayout.chartHeight + Theme.Space.s1)
        }
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Radius.row, action: open))
        .accessibilityElement(children: .ignore).accessibilityLabel(reading.spoken(name)).accessibilityAddTraits(.isButton)
    }
}

struct LookOverviewMonitorCard<Rows: View>: View {
    let span: String
    var height: CGFloat?
    var minHeight: CGFloat?
    @ViewBuilder var rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            OverviewCardHead(title: "Monitor", dot: Theme.Look.cpu) {
                Text(span).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
            }
            rows
        }
        .overviewCard(height: height, minHeight: minHeight)
        .accessibilityElement(children: .contain)
    }
}

// MARK: Smart Clean

/// Smart Clean's lead: the one big figure (or the ask), its quiet line and the page's primary action.
struct LookOverviewCleanCard: View {
    let card: OverviewCleanCard
    /// Read only by the scan's progress child, so a progress update redraws that child and not the card or its host.
    let clean: CleanState
    var height: CGFloat?
    var minHeight: CGFloat?
    let act: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            OverviewCardHead(title: "Smart Clean", dot: Theme.Look.Dashboard.cleanDot) {
                if let note = card.headNote { Text(note).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(1) }
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                if let figure = card.figure {
                    MarkedFigureText(CleanCopy.bytes(figure.bytes), mark: figure.mark, quiet: Theme.Look.ink3)
                        .font(Theme.number(.display)).lineLimit(1).minimumScaleFactor(0.5)
                        .foregroundStyle(Theme.Look.ink)
                        .contentTransition(.numericText())
                } else if let ask = card.ask {
                    Text(ask).font(.scaled(.title, .title)).foregroundStyle(Theme.Look.ink).lineLimit(2)
                }
                if card.isScanning {
                    OverviewScanProgress(clean: clean)
                } else {
                    Text(card.quiet).font(.scaled(.body, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            button
        }
        .overviewCard(height: height, minHeight: minHeight)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var button: some View {
        switch card.button {
        case .pending(let words): LookButton(title: words, action: act).disabled(true)
        case .clean, .scan, .scanAgain: LookButton(title: card.button.title, kind: .filled, action: act)
        }
    }
}

/// The scan's quiet line and bar: the only view that reads `CleanState.progress` (`scanTracker` is not observed), so each of core's updates
/// redraws these two lines and not the card.
private struct OverviewScanProgress: View {
    let clean: CleanState

    var body: some View {
        let _ = clean.progress
        let tracker = clean.scanTracker
        Text(OverviewCleanCard.placesLine(done: tracker.completed, total: tracker.total))
            .font(.scaled(.body, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
        if let share = OverviewCleanCard.progressShare(done: tracker.completed, total: tracker.total) {
            LookBar(share: share, color: Theme.Look.ink2).frame(maxWidth: OverviewDashboardLayout.progressWidth)
        }
    }
}

// MARK: The two lists

/// A size bar: the found part of a category on one scale for the page, the ticked part of it in blue.
struct OverviewSizeBar: View {
    /// The row's found bytes as a share of the largest category, and the ticked share of those bytes.
    let share: Double
    let ticked: Double

    var body: some View {
        GeometryReader { proxy in
            let found = max(LookBar.sliver, min(1, share)) * proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.Look.Dashboard.barTrack)
                HStack(spacing: 0) {
                    Rectangle().fill(LinearGradient(colors: [Theme.Look.dataLight, Theme.Look.dataDeep], startPoint: .top, endPoint: .bottom))
                        .frame(width: found * max(0, min(1, ticked)))
                    Rectangle().fill(Theme.Look.Dashboard.barRest)
                }
                .frame(width: found).clipShape(Capsule())
            }
        }
        .frame(width: OverviewDashboardLayout.sizeBarWidth, height: Theme.LookSize.rowBar)
        .accessibilityHidden(true)
    }
}

struct OverviewCleanRowView: View {
    let row: OverviewCleanLists.Row
    let scale: UInt64
    let showsBar: Bool

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            LookCategoryMark(category: row.id, size: Theme.Look.Dashboard.tile)
            Text(row.name).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: Theme.Space.s2)
            switch row.figure {
            case .found(let figure, let bytes, let ticked):
                if showsBar {
                    OverviewSizeBar(share: scale > 0 ? Double(bytes) / Double(scale) : 0, ticked: bytes > 0 ? Double(ticked) / Double(bytes) : 0)
                }
                MarkedFigureText(figure.measure, mark: figure.mark, quiet: Theme.Look.ink3)
                    .font(Theme.number(.heading)).foregroundStyle(Theme.Look.ink).lineLimit(1).fixedSize()
            case .noAccess:
                Text("No access").font(.scaled(.heading, .value)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
            case .reading:
                Capsule().fill(Theme.Look.Dashboard.skeleton).frame(width: OverviewDashboardLayout.sizeBarWidth, height: Theme.LookSize.rowBar)
            case .none:
                EmptyView()
            }
        }
        .frame(height: OverviewDashboardLayout.rowHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct LookOverviewCleanListCard: View {
    let list: OverviewCleanLists.List
    let scale: UInt64
    let open: () -> Void
    /// The card's width, for dropping the size bars when it is narrow (spec: under 330 pt).
    @State private var width: CGFloat = .infinity

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OverviewCardHead(title: list.title) {
                if let total = list.total, !list.isEmpty {
                    MarkedFigureText(total.measure, mark: total.mark, quiet: Theme.Look.ink3)
                        .font(Theme.number(.heading)).foregroundStyle(Theme.Look.ink).lineLimit(1)
                }
            }
            .padding(.bottom, Theme.Space.s3)
            if list.isEmpty {
                OverviewHairline()
                Text("Nothing found").font(.scaled(.body, .text)).foregroundStyle(Theme.Look.ink3)
                    .frame(maxWidth: .infinity, minHeight: OverviewDashboardLayout.rowHeight, alignment: .leading)
            }
            ForEach(list.rows) { row in
                OverviewHairline()
                OverviewCleanRowView(row: row, scale: scale, showsBar: width >= OverviewDashboardLayout.dropsBarsBelow)
            }
            if let more = list.more {
                OverviewHairline()
                HStack {
                    Text("\(more.count) more")
                    Spacer(minLength: Theme.Space.s2)
                    if let bytes = more.bytes { Text(CleanCopy.bytes(bytes)).font(Theme.number(.caption, .text)) }
                }
                .font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3)
                .frame(height: OverviewDashboardLayout.moreHeight)
            }
        }
        .overviewCard()
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .contentShape(Rectangle())
        .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Look.DiskMap.cardRadius, action: open))
        .accessibilityElement(children: .contain)
    }
}

// MARK: Startup disk

struct LookOverviewStartupDiskCard: View {
    let disk: OverviewStartupDisk?
    let collecting: Bool
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            OverviewCardHead(title: "Startup disk", quiet: disk.map { [$0.name, CleanCopy.bytes($0.totalBytes)].compactMap { $0 }.joined(separator: ", ") }) {
                if let disk {
                    Text("\(CleanCopy.bytes(disk.freeBytes)) free").font(Theme.number(.heading)).lineLimit(1)
                        .foregroundStyle(disk.isCritical ? Theme.Look.critical : Theme.Look.ink)
                }
            }
            if let disk {
                bar(disk)
                legend(disk)
            } else {
                Text(collecting ? LookRegionStatus.collecting : "Unavailable").font(.scaled(.body, .text)).foregroundStyle(Theme.Look.ink3)
            }
        }
        .overviewCard()
        .contentShape(Rectangle())
        .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Look.DiskMap.cardRadius, action: open))
        .accessibilityElement(children: .contain)
    }

    private func bar(_ disk: OverviewStartupDisk) -> some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                Rectangle().fill(disk.isCritical ? Theme.Look.critical : Theme.Look.Dashboard.diskUsed).frame(width: proxy.size.width * disk.usedShare)
                Rectangle().fill(LinearGradient(colors: [Theme.Look.dataLight, Theme.Look.dataDeep], startPoint: .top, endPoint: .bottom))
                    .frame(width: proxy.size.width * disk.cleanShare)
                Spacer(minLength: 0)
            }
            .frame(width: proxy.size.width, alignment: .leading)
            .background(Theme.Look.track)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.row / 2, style: .continuous))
        }
        .frame(height: Theme.LookSize.storageBar)
        .accessibilityHidden(true)
    }

    private func legend(_ disk: OverviewStartupDisk) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.s4) {
            part("Used", CleanCopy.bytes(disk.usedBytes), disk.isCritical ? Theme.Look.critical : Theme.Look.Dashboard.diskUsed)
            // The longest name is sized first so it never truncates in a two-column card.
            part("Clean frees now", disk.cleanFreesBytes.map { CleanCopy.bytes($0) } ?? "Not scanned", Theme.Look.dataLight).layoutPriority(1)
            part("Free", CleanCopy.bytes(disk.freeBytes), Theme.Look.track)
        }
    }

    private func part(_ name: String, _ value: String, _ swatch: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s2) {
                RoundedRectangle(cornerRadius: Theme.Radius.row / 4, style: .continuous).fill(swatch)
                    .frame(width: Theme.Look.Dashboard.dot, height: Theme.Look.Dashboard.dot)
                Text(name).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(1).fixedSize()
            }
            Text(value).font(Theme.number(.body, .value)).foregroundStyle(Theme.Look.ink).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Agent sessions

struct LookOverviewAgentsCard: View {
    let card: OverviewAgentCard
    let open: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OverviewCardHead(title: "Agent sessions") {
                if let total = card.headTotal {
                    Text(total).font(Theme.number(.heading)).foregroundStyle(Theme.Look.ink).lineLimit(1)
                } else {
                    Text("None running").font(.scaled(.body, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                }
            }
            .padding(.bottom, Theme.Space.s3)
            OverviewHairline()
            if card.rows.isEmpty {
                VStack(spacing: Theme.Space.s1) {
                    Text(OverviewAgentCard.emptyLine).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.ink)
                    Text("Claude Code, Codex and others show here while they work, by folder.")
                        .font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: OverviewDashboardLayout.emptyHeight)
            }
            ForEach(Array(card.rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { OverviewHairline() }
                rowView(row)
            }
            if card.more > 0 {
                OverviewHairline()
                Text("\(card.more) more").font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3)
                    .frame(maxWidth: .infinity, minHeight: OverviewDashboardLayout.moreHeight, alignment: .leading)
            }
        }
        .overviewCard()
        .accessibilityElement(children: .contain)
    }

    private func rowView(_ row: OverviewAgentCard.Row) -> some View {
        HStack(spacing: Theme.Space.s3) {
            StatsRowIconView(icon: .agent(row.tool), size: Theme.Look.Dashboard.tile)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.middle)
                Text(row.line).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let limit = row.limit {
                VStack(alignment: .trailing, spacing: Theme.Space.s1) {
                    HStack(spacing: Theme.Space.s1) {
                        Text(limit.window).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3)
                        Text("\(limit.percentLeft)% left").font(Theme.number(.caption, .value)).foregroundStyle(limit.severity.lookInk)
                    }
                    .lineLimit(1)
                    LookBar(share: limit.share, color: Theme.Look.neutralMark).frame(width: OverviewDashboardLayout.sizeBarWidth)
                }
                .fixedSize()
            }
        }
        .frame(height: OverviewDashboardLayout.agentRowHeight)
        .contentShape(Rectangle())
        .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Radius.row, action: { open(row.id) }))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), \(row.line)")
        .accessibilityAddTraits(.isButton)
    }
}
