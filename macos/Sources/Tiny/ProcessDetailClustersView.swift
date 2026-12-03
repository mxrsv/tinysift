import SwiftUI

/// The detail panel in four clusters (PD-U01 to PD-U06), in the new look's tokens:
/// ① the header, the lead figure and one outlined card of four stats; ② the list by kind; ③ the port chips; ④ the drop zone and the
/// action bar. No state of its own but the list's open groups and held order, so a snapshot scene can draw it on sample data.
struct ProcessDetailClustersView: View {
    let model: ProcessDetailClustersModel
    /// The group's 5-minute CPU series; drawn only when CPU leads.
    var cpuSeries: ResourceSeries?
    /// The groups open when the panel first draws (a scene's).
    var initiallyOpen: Set<ProcessKindGroup.Key> = []
    let perform: (StatsDetailAction) -> Void
    let performLine: (StatsDetailLineAction, StatsDetailLine) -> Void
    let onClose: () -> Void
    @State private var open: Set<ProcessKindGroup.Key>?
    /// `[I 4]`: the rows' order when the pointer entered the panel; `nil` while it is outside.
    @State private var held: ProcessDetailHeldOrder?
    @FocusState private var focused: Bool

    var body: some View {
        let rows = ProcessDetailHeldOrder.apply(held, to: model.rows)
        let expanded = ProcessKindGroups.expanded(open ?? initiallyOpen, in: rows, key: \.key, count: \.count)
        VStack(alignment: .leading, spacing: 0) {
            summary.padding(.horizontal, Theme.Space.s4).padding(.top, Theme.Space.s4)
            ProcessDetailClustersList(rows: rows, mark: model.mark, ended: model.ended, open: expanded,
                                      toggle: { key in open = expanded.symmetricDifference([key]) }, perform: performLine)
                .padding(.horizontal, Theme.Space.s2).padding(.top, Theme.Space.s5)
            if !model.ports.isEmpty && !model.ended {
                HStack(spacing: Theme.Space.s2) { ForEach(model.ports, id: \.self) { PortChip(port: $0) } }
                    .padding(.horizontal, Theme.Space.s4).padding(.top, Theme.Space.s3)
            }
            DropToQuitZone().padding(.horizontal, Theme.Space.s4).padding(.top, Theme.Space.s3)
            ProcessDetailClustersActions(model: model, perform: perform).padding(Theme.Space.s4)
        }
        .frame(width: StatsDetailPanelLayout.width).frame(maxHeight: .infinity, alignment: .top)
        .lookSurface(.floating(.panel), in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        .shadow(color: Theme.panelShadow, radius: ProcessDetailClustersLayout.shadowRadius, x: ProcessDetailClustersLayout.shadowOffset)
        .lookAppearance()
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.group))
        .onHover { inside in held = inside ? ProcessDetailHeldOrder(rows) : nil }
        // [I 5]: a group that shrank to one process, or left, closes for good; it does not reopen when it fills again.
        .onChange(of: model.rows.filter { $0.count > 1 }.map(\.key)) { _, openable in
            if let current = open { open = current.intersection(openable) }
        }
        .onChange(of: model.bound) {
            open = []
            held = nil
            focused = true
        }
        .focusable().focusEffectDisabled().focused($focused)
        .onAppear { focused = true }
        .onExitCommand(perform: onClose)
        .detailPanelSurface(close: onClose)
        .accessibilityElement(children: .contain).accessibilityLabel("\(model.title), details")
    }

    /// ① What it is, how heavy, and whether it is growing.
    private var summary: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                Text(verbatim: model.figure).font(.scaled(.total, weight: .medium)).numerals().lineLimit(1).fixedSize()
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: model.unit).foregroundStyle(Theme.Look.ink2)
                    if !model.figureMark.trail.isEmpty { Text(verbatim: model.figureMark.trail).foregroundStyle(Theme.Look.ink3) }
                }
                .font(.scaled(.label, weight: .medium)).lineLimit(1).fixedSize()
                // UR-C5: the other scale, quiet; it gives way (tail) before the figure or its unit does.
                if let scale = model.scale {
                    Text(verbatim: scale).font(.scaled(.label)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail)
                        .padding(.leading, Theme.Space.s1)
                }
            }
            .foregroundStyle(model.ended ? Theme.Look.ink3 : Theme.Look.ink)
            .padding(.vertical, Theme.Space.s3)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([model.figureMark.spokenLead, model.figure, model.unit].filter { !$0.isEmpty }.joined(separator: " "))
            ProcessDetailStatsCard(stats: model.stats, ended: model.ended)
            if model.page == .cpu, !model.ended, let cpuSeries {
                // The captions sit under the strip, as the mock draws them, so no line runs under a label.
                VStack(spacing: Theme.Space.s1) {
                    FiveMinuteStrip(series: cpuSeries, oneCore: true, height: ProcessDetailClustersLayout.strip, insideCaptions: false)
                    HStack {
                        Text(verbatim: "5 min ago")
                        Spacer(minLength: Theme.Space.s2)
                        Text(verbatim: "now")
                    }
                    .font(.scaled(.micro)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
                }
                .padding(.top, Theme.Space.s3)
            }
            if let spends = model.spends {
                HStack {
                    Text(verbatim: "Spends").foregroundStyle(Theme.Look.ink3)
                    Spacer(minLength: Theme.Space.s2)
                    Text(verbatim: spends.text).foregroundStyle(spends.isLow ? Theme.Look.critical : Theme.Look.ink)
                }
                .font(.scaled(.body)).padding(.top, Theme.Space.s3)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var header: some View {
        HStack(spacing: Theme.Space.s3) {
            StatsRowIconView(icon: model.mark, size: ProcessDetailClustersLayout.mark)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Theme.Space.s2) {
                    Text(verbatim: model.title).font(.scaled(.heading, weight: .medium)).lineLimit(1).truncationMode(.tail).help(model.title)
                    if let badge = model.badge {
                        Text(verbatim: badge).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).fixedSize()
                    }
                }
                Text(verbatim: model.kind).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: Theme.Space.s2)
            Image(systemName: "xmark").font(.icon(.medium)).foregroundStyle(Theme.Look.ink2)
                .frame(width: ProcessDetailClustersLayout.close, height: ProcessDetailClustersLayout.close)
                .background(Theme.Look.quiet, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                .statsActivatable(cornerRadius: Theme.Radius.control, action: onClose)
                .accessibilityLabel("Close details")
        }
        .accessibilityElement(children: .contain)
    }
}

/// PD-U05: one outlined card, no fill, four figures under their labels; `5 min` takes the critical colour at SP95's line.
private struct ProcessDetailStatsCard: View {
    let stats: [ProcessDetailStat]
    let ended: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s3) {
            ForEach(stats.indices, id: \.self) { index in
                let stat = stats[index]
                VStack(alignment: .leading, spacing: Theme.Space.s1) {
                    Text(verbatim: stat.label).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                    Text(verbatim: stat.value).font(.scaled(.lead, weight: .medium)).numerals().lineLimit(1)
                        .foregroundStyle(ended ? Theme.Look.ink3 : stat.critical ? Theme.Look.critical : Theme.Look.ink)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(Theme.Space.s3)
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.group).strokeBorder(Theme.Look.border))
    }
}

/// ④ The bar (SP90, SP91): the quiet action, Force Quit, then Quit taking the rest of the row; a protected process says why above it
/// and offers only the quiet one; an ended one says so and offers nothing.
private struct ProcessDetailClustersActions: View {
    let model: ProcessDetailClustersModel
    let perform: (StatsDetailAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            if model.ended {
                note(StatsDetailPanelModel.endedNote)
            } else {
                if let refusal = model.refusal { note(refusal) }
                HStack(spacing: Theme.Space.s2) {
                    ForEach(model.quiet + model.strong, id: \.self) { action in
                        let tone = ProcessDetailClustersButton.Tone(action)
                        ProcessDetailClustersButton(title: action.title, tone: tone, label: "\(action.title) \(model.title)") { perform(action) }
                            .frame(maxWidth: tone == .quit ? .infinity : nil)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text).font(.scaled(.body)).foregroundStyle(Theme.Look.ink3).fixedSize(horizontal: false, vertical: true)
    }
}

/// The bar's button in the new look: quiet on `quiet` with a `border` edge, Force Quit on the shipped force fill, Quit on `action`.
private struct ProcessDetailClustersButton: View {
    enum Tone {
        case quiet, force, quit

        init(_ action: StatsDetailAction) {
            switch action {
            case .quit, .quitAll, .endSession, .endAll: self = .quit
            case .forceQuit, .forceQuitAll: self = .force
            case .revealInFinder, .openFolder, .copyPath: self = .quiet
            }
        }
    }

    let title: String
    let tone: Tone
    let label: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        let fill: Color = switch tone {
        case .quiet: hovering ? Theme.Look.quietHover : Theme.Look.quiet
        case .force: Theme.forceQuitFill
        case .quit: Theme.Look.action
        }
        Text(verbatim: title).font(.scaled(.label, weight: .medium)).foregroundStyle(Theme.Look.ink).lineLimit(1).fixedSize()
            .padding(.horizontal, Theme.Space.s3)
            .frame(maxWidth: tone == .quit ? .infinity : nil).frame(height: ProcessDetailClustersLayout.button)
            .background(fill, in: shape)
            .overlay { if tone == .quiet { shape.strokeBorder(Theme.Look.border) } else if hovering { shape.fill(Theme.Look.hover) } }
            .onHover { hovering = $0 }
            .statsActivatable(cornerRadius: Theme.Radius.control, action: action)
            .accessibilityLabel(label)
    }
}
