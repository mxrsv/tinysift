import SwiftUI

// The board's CPU and Memory popovers (spec 2026-12-13-widget-board, step 3: D22, D27, D53; Stitch "Sift — CPU Popover" and
// "Sift — Memory Popover"). Dark only; drawn only.
//
// Public API
//   BoardCPUPopoverView(model:...)      CPU's popover: header, figure, the last hour's line, the load, the top five apps
//   BoardMemoryPopoverView(model:...)   Memory's: header with the pressure, figure, "Where it went", the top five apps
//   BoardPopoverActions                 what a popover's controls do: close, Show all processes, Open in Activity Monitor, a row's Quit

/// What a popover's controls do. The window closes the popover before it opens a page or asks to quit.
struct BoardPopoverActions {
    var close: () -> Void = {}
    var showAll: () -> Void = {}
    /// The page `⋯`'s Open in Activity Monitor, kept in the popovers' footer (D67, Kept).
    var activityMonitor: () -> Void = {}
    var quit: (BoardPopoverRow) -> Void = { _ in }
}

struct BoardCPUPopoverView: View {
    let model: BoardCPUPopover
    var actions = BoardPopoverActions()
    /// A scene shows one row as under the pointer, with its Quit.
    var pointedRow: String?

    var body: some View {
        BoardPopoverPanel(kind: .cpu, trailing: model.chip, tile: model.tile, caption: model.caption, rows: model.rows,
                          waiting: model.waiting, actions: actions, pointedRow: pointedRow) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                ZStack {
                    if MonitorGrainsSwitch.isOn {
                        GrainChart(line: model.line, tone: .cpu, pitch: BoardLayout.Grain.popoverPitch).equatable()
                    } else {
                        LookLineChart(line: model.line, color: Theme.Look.Board.cpu, format: { ResourceFormat.percent($0) })
                    }
                    if LoadingShapes.replaces(model.chartNote) {
                        LoadingShape(height: BoardLayout.Loading.chartLine)
                    } else if let note = model.chartNote {
                        Text(note).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
                    }
                }
                .frame(height: BoardLayout.Popover.chart)
                if model.axis.count == 2 {
                    HStack {
                        Text(model.axis[0])
                        Spacer(minLength: 0)
                        Text(model.axis[1])
                    }
                    .font(.scaled(.micro)).foregroundStyle(Theme.Look.Board.caption)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.chartNote.map { "CPU usage over the last hour, \($0)" } ?? "CPU usage over the last hour")
            if let load = model.load {
                Text(load).font(.scaled(.body)).monospacedDigit().foregroundStyle(Theme.Look.Board.caption)
                    .accessibilityLabel("Load average over 1, 5 and 15 minutes: \(load.dropFirst(5))")
            }
            if let heat = model.heat {
                (Text("Thermal state ").foregroundStyle(Theme.Look.Board.caption)
                    + Text(heat.word).fontWeight(.semibold).foregroundStyle(heat.severity.lookInk))
                    .font(.scaled(.body))
            }
        }
    }
}

struct BoardMemoryPopoverView: View {
    let model: BoardMemoryPopover
    var actions = BoardPopoverActions()
    var pointedRow: String?

    var body: some View {
        BoardPopoverPanel(kind: .memory, trailing: model.pressure, tile: model.tile, caption: model.caption, rows: model.rows,
                          waiting: model.waiting, actions: actions, pointedRow: pointedRow) {
            if !model.parts.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.s2) {
                    Text(BoardPopoverPanel<EmptyView>.whereItWent).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.caption)
                    BoardMemoryBar(parts: model.parts)
                    BoardMemoryLegend(parts: model.parts)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(BoardPopoverPanel<EmptyView>.whereItWent): \(model.spokenParts)")
            }
        }
    }
}

/// One popover (D27): a header with the reading's glyph, its name, a quiet trailing word and a close button; the figure and its caption;
/// one graphic; the top five apps; and "Show all processes".
private struct BoardPopoverPanel<Graphic: View>: View {
    let kind: BoardPopoverKind
    let trailing: String?
    let tile: BoardTileContent
    let caption: String?
    let rows: [BoardPopoverRow]
    let waiting: String?
    let actions: BoardPopoverActions
    let pointedRow: String?
    @ViewBuilder let graphic: () -> Graphic

    static var whereItWent: String { "Where it went" }
    static var topApps: String { "Top apps" }
    static var showAll: String { "Show all processes" }
    static var activityMonitor: String { "Open in Activity Monitor" }

    var body: some View {
        VStack(alignment: .leading, spacing: BoardLayout.Popover.gap) {
            header
            figure
            graphic()
            topApps
            // Controls take focus through `statsActivatable`: keyboard focus is a tint, never a ring (DESIGN.md).
            HStack(spacing: Theme.Space.s3) {
                footerLink(Self.showAll, action: actions.showAll)
                Spacer(minLength: 0)
                footerLink(Self.activityMonitor, action: actions.activityMonitor)
            }
        }
        .padding(BoardLayout.Popover.inset)
        .frame(width: BoardLayout.Popover.width, alignment: .leading)
        .monitorPopoverSurface()
        .environment(\.colorScheme, .dark)
    }

    private var title: String { kind == .cpu ? "CPU" : "Memory" }

    private func footerLink(_ title: String, action: @escaping () -> Void) -> some View {
        Text(title).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.actionInk).lineLimit(1)
            .statsActivatable(cornerRadius: Theme.Radius.control, action: action)
            .handCursor()
            .accessibilityAddTraits(.isButton)
    }

    private var header: some View {
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: kind == .cpu ? "cpu" : "memorychip").font(.icon(.medium)).foregroundStyle(Theme.Look.Board.label)
                .accessibilityHidden(true)
            Text(title).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.Board.value).accessibilityAddTraits(.isHeader)
            if let trailing {
                // The chip's name comes from macOS (`Apple M4 Pro`); its length is not the app's to choose (`CutText.swift`).
                Text(trailing).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).mayCutOff()
            }
            Spacer(minLength: Theme.Space.s2)
            // Esc closes a popover on its own; the round button is the render's.
            Image(systemName: "xmark").font(.icon(.small)).foregroundStyle(Theme.Look.Board.label)
                .frame(width: BoardLayout.Popover.close, height: BoardLayout.Popover.close)
                .background(Theme.Look.Board.closeFill, in: Circle())
                .contentShape(Circle())
                .statsActivatable(cornerRadius: BoardLayout.Popover.close / 2, action: actions.close)
                .handCursor()
                .help("Close")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Close \(title) details")
                .accessibilityAddTraits(.isButton)
        }
    }

    private var figure: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            if let figure = tile.figure {
                Text(figure).font(.scaled(.figure, .title)).numerals().foregroundStyle(Theme.Look.Board.value)
            } else if tile.loads {
                LoadingFigure(step: .figure, width: BoardLayout.Loading.tallFigure)
                    .accessibilityElement(children: .ignore).accessibilityLabel(LookRegionStatus.collecting)
                // The hour kept from before this launch already has its peak to say.
                if caption == nil { LoadingFigure(step: .body, width: BoardLayout.Loading.name) }
            } else if let words = tile.captionText {
                Text(words).font(.scaled(.lead, .value)).foregroundStyle(Theme.Look.Board.caption)
            }
            if let caption {
                Text(caption).font(.scaled(.body)).monospacedDigit().foregroundStyle(Theme.Look.Board.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var topApps: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            Text(Self.topApps).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.caption).accessibilityAddTraits(.isHeader)
            if rows.isEmpty, LoadingShapes.replaces(waiting) {
                VStack(spacing: Theme.Space.s1) {
                    ForEach(0..<LoadingShapes.rows, id: \.self) { LoadingRow(index: $0, picture: BoardLayout.Popover.rowIcon, height: BoardLayout.Popover.row) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(LookRegionStatus.collecting)
            } else if rows.isEmpty {
                Text(waiting ?? "No apps running").font(.scaled(.body))
                    .foregroundStyle(Theme.Look.Board.caption)
                    .frame(height: BoardLayout.Popover.row)
            } else {
                ForEach(rows) { row in
                    BoardPopoverRowView(row: row, pointed: pointedRow == row.id) { actions.quit(row) }
                }
            }
        }
    }
}

/// One app: its icon, its name, then on hover (or keyboard focus) its Quit, and its figure. Quit asks through the window's confirmation;
/// VoiceOver offers it as an action on the row.
struct BoardPopoverRowView: View {
    let row: BoardPopoverRow
    var pointed = false
    let quit: () -> Void
    @State private var hovering = false
    @State private var quitFocused = false

    private var lit: Bool { hovering || pointed }

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            StatsRowIconView(icon: row.icon, size: BoardLayout.Popover.rowIcon)
            // An app's or a session's name is not the app's to choose (`CutText.swift`).
            Text(row.name).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).mayCutOff()
            Spacer(minLength: Theme.Space.s2)
            if row.quits {
                Text(AppQuitLabel.bare).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.value)
                    .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1)
                    .background(quitFocused ? Theme.Look.Board.quitFillHover : Theme.Look.Board.quitFill, in: Capsule())
                    .contentShape(Capsule())
                    // Keyboard focus shows it as the pointer does (DESIGN.md "Interaction recipes"), on its focus tint.
                    .statsActivatable(cornerRadius: BoardLayout.Popover.row / 2, focusShown: { quitFocused = $0 }, action: quit)
                    .handCursor()
                    .help(AppQuitLabel.spoken(for: row.name))
                .opacity(lit || quitFocused ? 1 : 0)
                .accessibilityHidden(true)
            }
            Text(row.figure).font(.scaled(.label, .value)).numerals().foregroundStyle(Theme.Look.Board.value).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: BoardLayout.Popover.row)
        .background(lit ? Theme.Look.Board.popoverRowHover : Color.clear, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        // The hover fill reaches 8 pt into the popover's inset, so the icon and the figure stand on the popover's content edges with
        // `Top apps`, the bar and the chart.
        .padding(.horizontal, -Theme.Space.s2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.spoken)
        .accessibilityActions {
            if row.quits { Button(AppQuitLabel.spoken(for: row.name), action: quit) }
        }
    }
}

/// "Where it went" (D53): one bar, apps then compressed then macOS, each part as long as its share of the used figure, 2 pt apart.
private struct BoardMemoryBar: View {
    let parts: [BoardMemoryPopover.Part]

    var body: some View {
        GeometryReader { geometry in
            let shown = parts.enumerated().filter { $0.element.bytes > 0 }
            let total = Double(shown.reduce(UInt64(0)) { $0 + $1.element.bytes })
            let room = max(0, geometry.size.width - BoardLayout.Popover.partsGap * CGFloat(max(shown.count - 1, 0)))
            HStack(spacing: BoardLayout.Popover.partsGap) {
                ForEach(shown, id: \.element.id) { index, part in
                    BoardMemoryBar.color(index)
                        .frame(width: total > 0 ? room * Double(part.bytes) / total : 0)
                }
            }
        }
        .frame(height: BoardLayout.Popover.partsBar)
        .clipShape(Capsule())
    }

    static func color(_ index: Int) -> Color {
        let colors = Theme.Look.Board.memoryParts
        return colors[min(index, colors.count - 1)]
    }
}

/// The bar's legend, two to a line: a swatch, the part's name and its size.
private struct BoardMemoryLegend: View {
    let parts: [BoardMemoryPopover.Part]

    var body: some View {
        let lines = stride(from: 0, to: parts.count, by: 2).map { Array(parts.enumerated())[$0..<min($0 + 2, parts.count)] }
        Grid(alignment: .leading, horizontalSpacing: Theme.Space.s4, verticalSpacing: Theme.Space.s2) {
            ForEach(lines.indices, id: \.self) { line in
                GridRow {
                    ForEach(Array(lines[line]), id: \.element.id) { index, part in
                        HStack(spacing: Theme.Space.s2) {
                            Circle().fill(BoardMemoryBar.color(index)).frame(width: BoardLayout.Popover.swatch, height: BoardLayout.Popover.swatch)
                            Text(part.title).foregroundStyle(Theme.Look.Board.caption)
                                + Text(" \(part.size)").foregroundStyle(Theme.Look.Board.value)
                        }
                        .font(.scaled(.caption)).monospacedDigit()
                    }
                }
            }
        }
    }
}
