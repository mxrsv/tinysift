import AppKit
import SwiftUI

// Overview's row of three readings (spec 2026-12-05-visual-axis-fixes, direction B): CPU, Memory and Disk, one card each, the same
// head, figure and quiet line, a chart or a bar at the foot. The Disk tile carries the warning when the disk is nearly full (the card's
// warning wash and edge, the figure and the bar's main part in the warning colour, no glow) and links to Storage. Drawn by
// `LookOverviewContent` on `LookOverviewGrid`'s three columns, which the process table below shares.
//
// Public API
//   LookOverviewGrid(spans:spacing:)       children on one three-column grid: a child spans one or two columns, gutters aligned
//   LookOverviewReadingTile(...)           CPU or Memory: figure, quiet line, a line chart over a faint fill; opens its page
//   LookOverviewDiskTile(...)              Disk: used figure, free line, the bar in the disk-space ramp, `Open Storage`
//   LookOverviewDiskRamp                   the disk-space blue ramp and the warning tone the main part turns to
//   LookOverviewSpark(line:color:format:)  the tile's line chart

/// Children placed on three equal columns with `spacing` between them; a child spans `spans[i]` columns, so a row of `[2, 1]` has its
/// wide child end exactly where two tiles above it end (the owner saw a 15 pt offset when the table and the tiles were separate grids).
struct LookOverviewGrid: Layout {
    let spans: [Int]
    let spacing: CGFloat
    static let columns = 3

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let widths = self.widths(proposal.width ?? 0, count: subviews.count)
        let height = zip(subviews, widths).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 0, height: proposal.height ?? height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths(bounds.width, count: subviews.count)) {
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }

    private func widths(_ total: CGFloat, count: Int) -> [CGFloat] {
        let column = max(0, total - spacing * CGFloat(Self.columns - 1)) / CGFloat(Self.columns)
        return spans.prefix(count).map { CGFloat($0) * column + CGFloat($0 - 1) * spacing }
    }
}

/// What every tile of the row shares: its padding, the head line's height and the chart's.
enum LookOverviewTileLayout {
    static let chartHeight: CGFloat = 40
    /// Before the row is measured: the Disk tile's head, figure, line, bar and button with their gaps.
    static let estimate: CGFloat = 148
}

/// The head of a tile: a quiet symbol and name, the state icon after them, and what a tile adds at the trailing end.
private struct LookOverviewTileHead<Trailing: View>: View {
    let symbol: String
    let name: String
    var severity = Severity.normal
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            Image(systemName: symbol).font(.icon(.small)).foregroundStyle(Theme.Look.ink3)
            Text(name).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
            LookStateIcon(severity: severity)
            Spacer(minLength: Theme.Space.s2)
            trailing
        }
        .frame(height: LookCardMetrics.titleLine)
    }
}

/// The figure, its unit and the quiet line under them, as a lane drew them (`LookLaneHead`).
private struct LookOverviewFigureLine: View {
    let figure: String
    var unit: String?
    var second: String?
    var tone: Color = Theme.Look.ink
    var unavailable = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                Text(figure)
                    .font(unavailable ? .scaled(.lead, .title) : Theme.number(.figure))
                    .foregroundStyle(unavailable ? Theme.Look.ink3 : tone)
                    .lineLimit(1).fixedSize().contentTransition(.numericText())
                if let unit, !unavailable { Text(unit).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).fixedSize() }
            }
            if let second, !unavailable {
                Text(second).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail).help(second)
            }
        }
    }
}

/// CPU or Memory as a tile: the reading's figure and quiet line over a line chart in its data tone. The tile opens the reading's page.
struct LookOverviewReadingTile: View {
    let name: String
    let symbol: String
    let reading: LookReading
    let tone: Color
    let format: (Double) -> String
    let open: () -> Void

    var body: some View {
        let split = reading.figure.map(LookOverviewFigure.split)
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            LookOverviewTileHead(symbol: symbol, name: name, severity: reading.unavailable ? .normal : reading.severity) { EmptyView() }
            LookOverviewFigureLine(figure: reading.unavailable ? "Unavailable" : split?.number ?? "—", unit: split?.unit, second: reading.second,
                                   tone: reading.severity.lookInk, unavailable: reading.unavailable)
            Spacer(minLength: Theme.Space.s2)
            LookOverviewSpark(line: reading.line, color: tone, format: format)
                .frame(height: LookOverviewTileLayout.chartHeight)
        }
        .padding(.horizontal, Theme.Space.s4).padding(.vertical, Theme.Space.s3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .lookCard()
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.group))
        .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Radius.group, action: open))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.spoken(name)).accessibilityAddTraits(.isButton)
    }
}

/// The line chart of a tile: a line in the tone over a faint fill (the mock's `spark`), the live dot at the newest sample and, under
/// the pointer, the nearest sample's value and time beside a guide. Hidden from VoiceOver: its tile speaks the value.
struct LookOverviewSpark: View {
    let line: LookLine
    let color: Color
    let format: (Double) -> String
    @State private var pointer: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack(alignment: .topLeading) {
                ForEach(Array(line.runs.enumerated()), id: \.offset) { _, run in
                    LookLineChart.area(run, in: size).fill(color.opacity(LookLinePaths.fillBottom))
                    LookLineChart.curve(run, in: size)
                        .stroke(color, style: StrokeStyle(lineWidth: LookLineChart.lineWidth, lineCap: .round, lineJoin: .round))
                }
                if let live = line.live {
                    LookLiveDot(color: color).position(LookLineChart.place(live, in: size)).animation(nil, value: line)
                }
                if let pointer, let point = line.nearest(to: Double(pointer / max(size.width, 1))) {
                    let spot = LookLineChart.place(point, in: size)
                    Rectangle().fill(Theme.Look.ink3.opacity(LookLineChart.guideOpacity)).frame(width: 1, height: size.height)
                        .position(x: spot.x, y: size.height / 2)
                    LookTooltipPlacement(x: spot.x) {
                        LookTooltip(swatch: color, form: .dot, figure: format(point.value), detail: ResourceFormat.clock(point.at))
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active(let location) = phase { pointer = location.x } else { pointer = nil }
            }
            .lookTooltipFade(pointer != nil, reduceMotion: reduceMotion)
        }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: line)
        .accessibilityHidden(true)
    }
}

/// The disk-space colours (spec 2026-12-05-visual-axis-fixes): the blue ramp `#1f8dfb`, `#5aa8fc`, `#94c4fd`, `#c4dcfe`, the main step
/// first, and the warning tone the main part turns to once the disk is nearly full. The bar's other parts are steps of the same ramp
/// and Free is the neutral remainder.
enum LookOverviewDiskRamp {
    static let steps: [Color] = Theme.Look.diskSpaceSteps
    static var main: Color { steps[0] }
    static var apps: Color { steps[1] }
    static var system: Color { steps[2] }

    /// The bar's parts: Apps, System, Files and Free once read, else used and free only. The main part (Files, or Used before the split)
    /// is the ramp's first step, and the warning colour while the disk is nearly full.
    static func segments(_ storage: LookStorage, nearlyFull: Bool) -> [LookStackedBar.Segment] {
        let mainTone = nearlyFull ? Theme.Look.warning : main
        guard let parts = storage.parts else {
            return [.init(name: "Used", value: storage.used, share: storage.usedShare, color: mainTone),
                    .init(name: "Free", value: storage.free, share: 1 - storage.usedShare, color: Theme.Look.idle, legend: Theme.Look.idle)]
        }
        // The main part is Files; where Apps and System read more than Files (the bar shrinks them together), the largest used part is.
        let largest = parts.filter { $0.kind != .free }.max { $0.drawn < $1.drawn }?.kind
        return parts.map { part in
            let share = Double(part.drawn) / Double(storage.totalBytes)
            let isMain = nearlyFull ? part.kind == largest : part.kind == .files
            switch part.kind {
            case .apps: return .init(name: part.name, value: part.text, share: share, color: isMain ? mainTone : apps)
            case .system: return .init(name: part.name, value: part.text, share: share, color: isMain ? mainTone : system)
            case .files: return .init(name: part.name, value: part.text, share: share, color: isMain ? mainTone : main)
            case .free: return .init(name: part.name, value: part.text, share: share, color: Theme.Look.idle, legend: Theme.Look.idle)
            }
        }
    }
}

/// The Disk tile: `Disk` with `91% full` while it warns, the used figure (orange then), the free line, the disk's bar and `Open Storage`.
/// While the disk is nearly full the card takes the warning wash and edge, with no glow.
struct LookOverviewDiskTile: View {
    let storage: LookStorage?
    let severity: Severity
    /// The disk's capacity has not been read yet (`AppState.awaitsDiskReading`), as opposed to: it could not be read.
    var collecting = false
    let open: () -> Void
    @State private var lit: String?
    @AppStorage(DiskFigureMode.key) private var figureMode = DiskFigureMode.used.rawValue

    var body: some View {
        let warns = severity != .normal
        let mode = DiskFigureMode(rawValue: figureMode) ?? .used
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.group)
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            LookOverviewTileHead(symbol: "internaldrive", name: "Disk", severity: severity) {
                if warns, let storage { PopoverWarningPill(text: "\(storage.percent) full", severity: severity, compact: true) }
                if storage != nil { DiskFigureToggle() }
            }
            if let storage {
                let split = LookOverviewFigure.split(mode == .used ? storage.used : storage.free)
                let second = mode == .used ? "\(storage.free) free of \(storage.total)" : "\(storage.used) used of \(storage.total)"
                LookOverviewFigureLine(figure: split.number, unit: split.unit.map { "\($0) \(mode.word)" }, second: second,
                                       tone: severity.lookInk)
                Spacer(minLength: Theme.Space.s2)
                LookStackedBar(segments: LookOverviewDiskRamp.segments(storage, nearlyFull: warns), swatch: .dot, lit: $lit,
                               gap: LookSteppedBar.gap, minimum: LookSteppedBar.minimum)
                    .frame(height: Theme.LookSize.storageBar)
                LookButton(title: "Open Storage", symbol: "chevron.right", height: Theme.LookSize.smallControl, action: open)
                    .padding(.top, Theme.Space.s2)
            } else {
                Text(collecting ? LookRegionStatus.collecting : "Unavailable").font(.scaled(.base)).foregroundStyle(Theme.Look.ink3)
                    .padding(.top, Theme.Space.s2)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, Theme.Space.s4).padding(.vertical, Theme.Space.s3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // The wash under the content and over the card's own fill; the edge over both.
        .background(warns ? Theme.Look.warningWash : .clear, in: shape)
        .lookCard()
        .overlay { if warns { shape.strokeBorder(Theme.Look.warningEdge) } }
        .accessibilityElement(children: .contain).accessibilityLabel("Disk")
    }
}
