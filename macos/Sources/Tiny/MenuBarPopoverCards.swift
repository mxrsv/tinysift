import SwiftUI
import TinyEngine

/// The popover's cards (spec 2026-12-05-visual-axis-fixes, P1), in Overview B's language: a small grey label, a figure with its unit,
/// one thin bar, a warning card washed and edged in the warning colour. Each card has the fixed height `PopoverLayout` gives it.

/// The wide Disk card: `Disk` with `96% full` while it warns, the used figure, what is free, the disk's bar (its Files part orange when
/// nearly full), then what the last scan found and `Review cleanup`, white while the disk warns and quiet otherwise. Review cleanup
/// opens Smart Clean and starts nothing; the figure's line opens Storage.
struct PopoverDiskCard: View {
    let readings: PopoverReadings
    let review: () -> Void
    let open: () -> Void
    @State private var lit: String?
    @AppStorage(DiskFigureMode.key) private var figureMode = DiskFigureMode.used.rawValue

    var body: some View {
        let warns = readings.diskSeverity != .normal
        let mode = DiskFigureMode(rawValue: figureMode) ?? .used
        VStack(alignment: .leading, spacing: PopoverLayout.diskStep) {
            HStack(spacing: Theme.Space.s2) {
                Text("Disk").font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
                Spacer(minLength: 0)
                if let full = readings.diskFullWords { PopoverWarningPill(text: full, compact: true) }
                if readings.diskUsed != nil { DiskFigureToggle() }
            }
            .frame(height: PopoverLayout.labelLine)
            HStack(alignment: .lastTextBaseline, spacing: Theme.Space.s3) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                    if let figure = mode == .used ? readings.diskUsed : readings.diskFree {
                        Text("\(LookOverviewModel.decimalGB(figure)) GB").font(Theme.number(.total))
                            .foregroundStyle(warns ? Theme.Look.warning : Theme.Look.ink)
                        Text(mode.word).font(.scaled(.label)).foregroundStyle(Theme.Look.ink2)
                    } else {
                        Text(PopoverReadings.unavailable).font(Theme.number(.total)).foregroundStyle(Theme.Look.ink3)
                    }
                }
                .lineLimit(1).fixedSize()
                Spacer(minLength: 0)
                Text((mode == .used ? readings.diskFreeLine : readings.diskUsedLine) ?? "").font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).lineLimit(1).truncationMode(.head)
            }
            .frame(height: PopoverLayout.diskFigure)
            .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Radius.control, action: open))
            .accessibilityHint("Opens Storage")
            bar
            HStack(spacing: Theme.Space.s3) {
                cleanLine
                Spacer(minLength: 0)
                PopoverReviewButton(forward: warns, action: review)
            }
            .frame(height: PopoverLayout.diskAction)
        }
        .padding(PopoverLayout.cardPad)
        .frame(height: PopoverLayout.diskCard)
        // The wash under the content and over the card's own fill; the edge over both.
        .background(warns ? Theme.Look.warningWash : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        .lookCard()
        .overlay {
            if warns { RoundedRectangle(cornerRadius: Theme.Radius.group).strokeBorder(Theme.Look.warningEdge) }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Disk")
    }

    /// Apps, System, Files and Free once read, else used and free, as Overview's Storage card draws them; the part that grows
    /// (Files, or Used before the split) turns orange while the disk warns. Before a reading, the bare track.
    @ViewBuilder private var bar: some View {
        if let storage = readings.storage {
            let warns = readings.diskSeverity != .normal
            let segments = LookOverviewStorage.segments(storage).map { segment in
                guard warns, segment.name == LookStorage.Part.Kind.files.rawValue || segment.name == "Used" else { return segment }
                return LookStackedBar.Segment(name: segment.name, value: segment.value, share: segment.share, color: Theme.Look.warning,
                                              legend: segment.legend, hatched: segment.hatched)
            }
            LookStackedBar(segments: segments, swatch: .dot, lit: $lit, gap: LookSteppedBar.gap, minimum: LookSteppedBar.minimum)
                .frame(height: PopoverLayout.diskBar)
        } else {
            Capsule().fill(Theme.Look.track).frame(height: PopoverLayout.diskBar).accessibilityHidden(true)
        }
    }

    /// `24 GB to clean · last scan`; before a scan has found anything, a quiet line that still leaves Review cleanup its place.
    private var cleanLine: some View {
        Group {
            if let figure = readings.cleanFigure {
                (Text(figure).foregroundStyle(Theme.Look.ink).font(Theme.number(.body)) + Text(" to clean · last scan").foregroundStyle(Theme.Look.ink2))
                    .accessibilityLabel("\(readings.cleanSpoken ?? figure) to clean, last scan")
            } else {
                Text("No cleanup scan yet").foregroundStyle(Theme.Look.ink2)
            }
        }
        .font(.scaled(.body)).lineLimit(1).truncationMode(.tail)
    }
}

/// `Review cleanup ›`: the white forward button while the disk warns, the quiet one while it does not (DESIGN.md "Primary is neutral").
private struct PopoverReviewButton: View {
    let forward: Bool
    let action: () -> Void
    @State private var focusLit = false

    var body: some View {
        if forward {
            LookButtonFace(fill: Theme.Look.ink, pressedFill: Theme.Look.ink2, ink: Theme.Look.page, lively: true, lit: focusLit,
                           height: PopoverLayout.diskAction, font: .label) { label }
                .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Radius.controlFace, filledFace: true, focusLit: $focusLit,
                                              action: action))
                .accessibilityElement(children: .ignore).accessibilityLabel("Review cleanup").accessibilityAddTraits(.isButton)
                .help("Opens Smart Clean")
        } else {
            LookButton(title: "Review cleanup", symbol: "chevron.right", height: Theme.LookSize.smallControl, font: .body, action: action)
                .help("Opens Smart Clean")
        }
    }

    private var label: some View {
        HStack(spacing: Theme.Space.s2) {
            Text("Review cleanup").lineLimit(1)
            Image(systemName: "chevron.right").font(.icon(.small))
        }
    }
}

/// A warning pill: the line triangle and the words in the warning colour on its wash. `compact` is the Disk card's, 20 high.
struct PopoverWarningPill: View {
    let text: String
    var severity = Severity.warning
    var compact = false

    var body: some View {
        HStack(spacing: Theme.Space.s1 + Theme.Space.s1 / 2) {
            Image(systemName: "exclamationmark.triangle").font(.icon(.small)).foregroundStyle(severity.lookInk)
            Text(text).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.chipInk).lineLimit(1).truncationMode(.tail)
        }
        .padding(.horizontal, compact ? Theme.Space.s2 : Theme.Space.s2 + Theme.Space.s1 / 2)
        .frame(height: compact ? PopoverLayout.labelLine : Theme.Space.s6)
        .background(severity == .critical ? Theme.critical.fill : Theme.Look.warningWash, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// One strip card with CPU, Memory and Agents: each a label, a figure with its unit and a thin bar whose length is the figure
/// (CPU of the whole Mac, memory used of the Mac's, Agents the tightest limit used). A column that warns carries the warning triangle
/// beside its label, and Agents' bar turns orange while a limit is low. A column opens its page in the window.
struct PopoverReadingsStrip: View {
    let readings: PopoverReadings
    let open: (PopoverPage) -> Void

    var body: some View {
        let limit = readings.tightestLimit
        HStack(alignment: .top, spacing: PopoverLayout.gap) {
            column(.cpu, figure: readings.cpu.map { ResourceFormat.decimal($0, digits: 0) }, unit: "%",
                   share: readings.cpu.map { $0 / 100 }, color: Theme.Look.cpu,
                   spoken: readings.cpu.map { "\(ResourceFormat.percent($0)) of this Mac" })
            column(.ram, figure: readings.memoryFigure, unit: "GB", share: readings.memoryShare, color: Theme.Look.memory,
                   spoken: readings.memoryFigure.map { "\($0) GB used" })
            column(.agents, figure: readings.sessions.map(String.init), unit: readings.sessions == 1 ? "session" : "sessions",
                   share: limit.map { 1 - $0.share }, color: readings.lowLimit != nil ? Theme.Look.warning : Theme.Look.neutralMark,
                   spoken: limit.map { "\($0.title), \($0.percentLeft) percent left" })
        }
        .padding(PopoverLayout.cardPad)
        .frame(height: PopoverLayout.stripCard)
        .lookCard()
    }

    private func column(_ page: PopoverPage, figure: String?, unit: String, share: Double?, color: Color, spoken: String?) -> some View {
        let warns = readings.severity(page) != .normal
        return PopoverStripColumn(title: page.title, warns: warns, figure: figure, unit: unit, share: share, color: color,
                                  spoken: [page.title, figure.map { "\($0) \(unit)" } ?? "unavailable", spoken, warns ? "warning" : nil]
                                    .compactMap { $0 }.joined(separator: ", ")) { open(page) }
    }
}

private struct PopoverStripColumn: View {
    let title: String
    let warns: Bool
    let figure: String?
    let unit: String
    let share: Double?
    let color: Color
    let spoken: String
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s1 + Theme.Space.s1 / 2) {
                Text(title).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
                if warns { Image(systemName: "exclamationmark.triangle").font(.icon(.small)).foregroundStyle(Theme.Look.warning) }
            }
            .frame(height: PopoverLayout.labelLine)
            .padding(.bottom, Theme.Space.s1)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                if let figure {
                    Text(figure).font(Theme.number(.title)).foregroundStyle(Theme.Look.ink).contentTransition(.numericText())
                    Text(unit).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
                } else {
                    Text(PopoverReadings.unavailable).font(Theme.number(.title)).foregroundStyle(Theme.Look.ink3)
                }
            }
            .lineLimit(1).minimumScaleFactor(LookReadingFigure.shrink)
            .frame(height: PopoverLayout.stripFigure)
            .padding(.bottom, Theme.Space.s2)
            LookBar(share: share, color: color, height: PopoverLayout.stripBar)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel(spoken).accessibilityAddTraits(.isButton)
        .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Radius.control, action: open))
        .help("Open \(title)")
    }
}

/// Top Processes: the title with how many apps and processes the sample holds, the column names, then whole rows only, busiest first:
/// the app's icon, its name, its CPU as a share of the whole Mac with a bar against the busiest row, and its memory. `rows` is how many
/// fit (`PopoverFrameSize.rows`). A row opens the app on CPU in the window. Until the popover's own sample, the running mark holds the
/// rows' room.
struct PopoverProcessTable: View {
    let processes: [PopoverProcessRow]?
    let rows: Int
    let open: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: PopoverLayout.rowGap) {
            HStack(spacing: Theme.Space.s2) {
                Text("Top Processes").font(.scaled(.label, .title)).foregroundStyle(Theme.Look.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let processes {
                    Text(ResourceFormat.count(processes.count)).font(Theme.number(.body, .value)).foregroundStyle(Theme.Look.ink2)
                        .accessibilityLabel("\(processes.count) apps and processes")
                }
            }
            .padding(.horizontal, PopoverLayout.rowSide)
            .frame(height: PopoverLayout.tableTitle)
            PopoverProcessColumns { Color.clear } name: {
                Text("Process")
            } cpu: {
                Text("CPU")
            } bar: {
                Color.clear
            } memory: {
                Text("Memory")
            }
            .font(.scaled(.body)).foregroundStyle(Theme.Look.ink3)
            .frame(height: PopoverLayout.labelLine)
            .accessibilityHidden(true)
            if let processes {
                ForEach(processes.prefix(rows)) { row in PopoverProcessRowView(row: row) { open(row.id) } }
            } else {
                SidebarRunningMark()
                    .frame(maxWidth: .infinity)
                    .frame(height: max(0, PopoverLayout.table(rows: rows) - PopoverLayout.tableChrome))
                    .accessibilityElement(children: .ignore).accessibilityLabel("Measuring processes")
            }
        }
        .padding(.vertical, PopoverLayout.cardPad).padding(.horizontal, PopoverLayout.tableSide)
        .frame(height: PopoverLayout.table(rows: rows), alignment: .top)
        .lookCard()
        .accessibilityElement(children: .contain).accessibilityLabel("Top Processes")
    }
}

/// The table's one grid (mock `.tr`): logo 20, the name, CPU 48 right-aligned, its bar 40, Memory 64 right-aligned, 8 apart, so the
/// column names share the values' right edges.
private struct PopoverProcessColumns<Logo: View, Name: View, CPU: View, Bar: View, Memory: View>: View {
    @ViewBuilder let logo: Logo
    @ViewBuilder let name: Name
    @ViewBuilder let cpu: CPU
    @ViewBuilder let bar: Bar
    @ViewBuilder let memory: Memory

    var body: some View {
        HStack(spacing: PopoverLayout.columnGap) {
            logo.frame(width: PopoverLayout.logo, height: PopoverLayout.logo)
            name.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            cpu.lineLimit(1).frame(width: PopoverLayout.cpuColumn, alignment: .trailing)
            bar.frame(width: PopoverLayout.cpuBar)
            memory.lineLimit(1).frame(width: PopoverLayout.memoryColumn, alignment: .trailing)
        }
        .padding(.horizontal, PopoverLayout.rowSide)
    }
}

private struct PopoverProcessRowView: View {
    let row: PopoverProcessRow
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        PopoverProcessColumns {
            StatsRowIconView(icon: PopoverSearchLayout.icon(row.icon), size: PopoverLayout.logo)
        } name: {
            Text(row.name).font(.scaled(.label)).foregroundStyle(Theme.Look.ink).truncationMode(.tail)
        } cpu: {
            Text(row.cpu).font(Theme.number(.label, .value)).foregroundStyle(Theme.Look.ink)
        } bar: {
            LookBar(share: row.share, color: Theme.Look.cpu, height: PopoverLayout.stripBar)
        } memory: {
            Text(row.memory).font(Theme.number(.label, .value)).foregroundStyle(Theme.Look.ink)
        }
        .frame(height: PopoverLayout.row)
        .background(hovering ? Theme.Look.quietHover : Theme.Look.hover, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .onHover { hovering = $0 }
        .help(row.name)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(row.name), CPU \(row.cpu), memory \(row.memory)")
        .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Radius.control, action: open))
    }
}
