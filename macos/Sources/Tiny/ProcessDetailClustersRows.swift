import SwiftUI

/// The four-cluster panel's sizes (the mock's `.pn.nl`, `.g`, `.c4`), in points; spacing and radii come from `Theme.Space` and
/// `Theme.Radius`.
enum ProcessDetailClustersLayout {
    /// The header's logo and its ×.
    static let mark: CGFloat = 34
    static let close: CGFloat = 32
    /// A row and a process under an open row.
    static let row: CGFloat = 30
    static let childRow: CGFloat = 24
    /// The row's columns: chevron, icon, then the bar, the figure and the `⋯` at the right.
    static let chevron: CGFloat = 14
    static let icon: CGFloat = 18
    static let bar: CGFloat = 64
    static let barHeight: CGFloat = 4
    static let figure: CGFloat = 58
    static let more = Theme.LookSize.control
    /// How far a session's process tree indents a line, per level.
    static let indent: CGFloat = 14
    /// The CPU page's five-minute strip.
    static let strip: CGFloat = 44
    static let button: CGFloat = 32
    /// The panel's shadow, as the shipped frame casts it.
    static let shadowRadius: CGFloat = 25
    static let shadowOffset: CGFloat = -9
}

/// ② The list (PD-U02): one row per kind or process, an open group's processes under it. No title row; space, not a divider, above.
struct ProcessDetailClustersList: View {
    let rows: [ProcessDetailRow]
    let mark: StatsRowIcon
    let ended: Bool
    let open: Set<ProcessKindGroup.Key>
    let toggle: (ProcessKindGroup.Key) -> Void
    let perform: (StatsDetailLineAction, StatsDetailLine) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    let isOpen = open.contains(row.key)
                    ProcessDetailGroupRow(row: row, mark: mark, open: isOpen, ended: ended, toggle: { toggle(row.key) }, perform: perform)
                    if isOpen {
                        ForEach(row.children) { child in ProcessDetailChildRow(child: child, ended: ended, perform: perform) }
                    }
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// A kind with its count, or one process: chevron, icon (the app's logo on its own line), name with `×N` or `the app`, the bar on the
/// shared scale, the figure, and the `⋯` of a live single process on hover (SP88). The tooltip names the real processes (PD-U03).
private struct ProcessDetailGroupRow: View {
    let row: ProcessDetailRow
    let mark: StatsRowIcon
    let open: Bool
    let ended: Bool
    let toggle: () -> Void
    let perform: (StatsDetailLineAction, StatsDetailLine) -> Void
    @State private var hovering = false
    @State private var menuOpen = false

    var body: some View {
        let content = HStack(spacing: Theme.Space.s2) {
            Image(systemName: "chevron.right").font(.icon(.micro, weight: .semibold)).foregroundStyle(Theme.Look.ink3)
                .rotationEffect(.degrees(open ? 90 : 0)).frame(width: ProcessDetailClustersLayout.chevron)
                .opacity(row.count > 1 ? 1 : 0)
            ProcessDetailRowIcon(icon: row.icon, mark: mark)
            HStack(spacing: Theme.Space.s2) {
                Text(verbatim: row.title).lineLimit(1).truncationMode(.tail)
                if row.count > 1 {
                    Text(verbatim: "×\(row.count)").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).numerals().fixedSize()
                }
                if let note = row.note {
                    Text(verbatim: note).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).fixedSize()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ProcessDetailBar(share: row.share, ended: ended)
            MarkedFigureText(row.figure, mark: row.figureMark, quiet: Theme.Look.ink3).numerals().foregroundStyle(ended ? Theme.Look.ink3 : Theme.Look.ink).lineLimit(1)
                .frame(width: ProcessDetailClustersLayout.figure, alignment: .trailing)
            ProcessDetailLineMore(line: ended ? nil : row.line, shown: hovering || menuOpen, menuOpen: $menuOpen, perform: perform)
        }
        .font(.scaled(.body)).foregroundStyle(Theme.Look.ink)
        .padding(.leading, CGFloat(row.depth) * ProcessDetailClustersLayout.indent)
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: ProcessDetailClustersLayout.row)
        .background(hovering ? Theme.Look.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help(row.tooltip)
        .quitDraggable(row.line.flatMap { $0.isLive ? ($0.isApp ? .app($0.identity) : .line($0.identity)) : nil })
        if row.count > 1 {
            content.statsActivatable(cornerRadius: Theme.Radius.row, action: toggle)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.title), \(row.count) processes, \(row.figureSpoken)")
                .accessibilityValue(open ? "Expanded" : "Collapsed").accessibilityAddTraits(.isButton)
        } else {
            content.accessibilityElement(children: .contain)
                .accessibilityLabel([row.title, row.note, row.line.map { "PID \($0.pid)" }, row.figureSpoken].compactMap { $0 }.joined(separator: ", "))
        }
    }
}

/// A process under an open group: `PID n`, its figure, its `⋯` on hover; draggable onto `Drop to quit` while it lives.
private struct ProcessDetailChildRow: View {
    let child: ProcessDetailChild
    let ended: Bool
    let perform: (StatsDetailLineAction, StatsDetailLine) -> Void
    @State private var hovering = false
    @State private var menuOpen = false

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            Color.clear.frame(width: ProcessDetailClustersLayout.chevron + ProcessDetailClustersLayout.icon + Theme.Space.s2)
            Text(verbatim: "PID \(child.line.pid)").foregroundStyle(Theme.Look.ink3).monospacedDigit()
                .padding(.leading, Theme.Space.s2).frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: child.figure).numerals().foregroundStyle(ended ? Theme.Look.ink3 : Theme.Look.ink2).lineLimit(1)
                .frame(width: ProcessDetailClustersLayout.figure, alignment: .trailing)
            ProcessDetailLineMore(line: ended ? nil : child.line, shown: hovering || menuOpen, menuOpen: $menuOpen, perform: perform)
        }
        .font(.scaled(.caption))
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: ProcessDetailClustersLayout.childRow)
        .background(hovering ? Theme.Look.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help("\(child.line.name)\nPID \(child.line.pid)")
        .quitDraggable(child.line.isLive ? (child.line.isApp ? .app(child.line.identity) : .line(child.line.identity)) : nil)
        .accessibilityElement(children: .contain).accessibilityLabel("\(child.line.name), PID \(child.line.pid), \(child.figure)")
    }
}

/// The kind's symbol in the secondary ink (PD-U04), the app's logo or the session's tool on the root's line, a terminal for a process
/// outside an app.
private struct ProcessDetailRowIcon: View {
    let icon: ProcessDetailRow.Icon
    let mark: StatsRowIcon

    var body: some View {
        Group {
            switch icon {
            case .mark: StatsRowIconView(icon: mark, size: ProcessDetailClustersLayout.icon)
            case .kind(let kind): Image(systemName: kind.symbol).font(.icon(.small)).foregroundStyle(Theme.Look.ink2)
            case .process: Image(systemName: "apple.terminal").font(.icon(.small)).foregroundStyle(Theme.Look.ink2)
            }
        }
        .frame(width: ProcessDetailClustersLayout.icon, height: ProcessDetailClustersLayout.icon)
        .accessibilityHidden(true)
    }
}

/// The row's bar on the shared scale: `track` under, `data` over; an ended panel's bars go quiet.
private struct ProcessDetailBar: View {
    let share: Double
    let ended: Bool

    var body: some View {
        Capsule().fill(Theme.Look.track)
            .overlay(alignment: .leading) {
                Capsule().fill(ended ? Theme.Look.track : Theme.Look.data)
                    .frame(width: ProcessDetailClustersLayout.bar * min(1, max(0, share)))
            }
            .frame(width: ProcessDetailClustersLayout.bar, height: ProcessDetailClustersLayout.barHeight)
            .accessibilityHidden(true)
    }
}

/// The `⋯` of one live process (SP88): Quit, Force Quit, Copy PID; a process core refuses says why and offers Copy PID only. It shows
/// on hover and while its menu is open; it keeps its place either way, so the figures never move.
private struct ProcessDetailLineMore: View {
    let line: StatsDetailLine?
    let shown: Bool
    @Binding var menuOpen: Bool
    let perform: (StatsDetailLineAction, StatsDetailLine) -> Void

    var body: some View {
        Group {
            if let line, !line.actions.isEmpty {
                LookMenuButton(items: items(line), label: "Actions for \(line.name), PID \(line.pid)", opened: { menuOpen = $0 })
                    .opacity(shown ? 1 : 0)
            } else {
                Color.clear
            }
        }
        .frame(width: ProcessDetailClustersLayout.more)
    }

    private func items(_ line: StatsDetailLine) -> [LookMenuItem] {
        let reason = line.refusal.map { [LookMenuItem(title: $0, enabled: false, action: {})] } ?? []
        return reason + line.actions.map { action in LookMenuItem(title: action.title) { perform(action, line) } }
    }
}
