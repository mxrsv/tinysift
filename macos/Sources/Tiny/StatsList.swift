import SwiftUI

/// Column widths of Table B: icon, name, number, bar, second number, `⋯`.
enum StatsColumn {
    static let icon = Theme.LookSize.rowMark, value: CGFloat = 50, bar: CGFloat = 96, other: CGFloat = 50, more: CGFloat = 24
    static let gap = Theme.Space.s2, rowHeight: CGFloat = 29, side = Theme.Space.s1
}

/// A row's icon, from what the page says it is. Every mark is one size (the owner's call on 2026-11-22): a tool's logo and a symbol's
/// ink fill the box an app icon's artwork fills in the same square (`IconArtwork.share`), so no row's mark reads larger than the next.
struct StatsRowIconView: View {
    let icon: StatsRowIcon
    var size = Theme.LookSize.rowMark

    var body: some View {
        let art = size * IconArtwork.share
        switch icon {
        // A process with no icon of its own (a macOS service, a command-line tool, `Other`): the glyph alone, no tile.
        case .item(.symbol(let name)): RowSymbolMark(name: name, art: art).frame(width: size, height: size)
        case .item(let source): ItemIcon(source: source, size: CGSize(width: size, height: size), rowMark: true)
        case .tool(let tool): ToolLogo(tool: tool, size: art).frame(width: size, height: size)
        case .agent(let tool):
            if StatsPagesSwitch.replacesAgentGlyph {
                ToolLogo(tool: tool, size: art).frame(width: size, height: size)
            } else {
                StatsGlyphView(glyph: .agents, size: art).foregroundStyle(tool.tone.mark).frame(width: size, height: size)
            }
        case .tools(let tools): AgentLogoStack(tools: tools, size: size + 2).frame(height: size)
        case .none: Color.clear.frame(width: size, height: size)
        }
    }
}

/// A symbol standing in a row of app icons: the glyph alone, its ink as wide as an app icon's artwork.
struct RowSymbolMark: View {
    let name: String
    /// The side of an app icon's artwork in this row.
    let art: CGFloat

    var body: some View {
        Group {
            if let image = IconArtwork.symbol(name, ink: art) {
                Image(nsImage: image).renderingMode(.template)
            } else {
                Image(systemName: name).resizable().scaledToFit().frame(width: art, height: art)
            }
        }
        .foregroundStyle(Theme.Look.ink2).accessibilityHidden(true)
    }
}

/// One line of Table B. A click or Return selects and fills the pane; `⋯` and a right-click open the page's menu.
private struct StatsListRow<ID: Hashable, Items: View>: View {
    @Environment(\.readingHue) private var hue
    let row: StatsRow<ID>
    let selected: Bool
    let focus: FocusState<ID?>.Binding
    let select: () -> Void
    let items: Items
    @State private var hovering = false

    private var barFill: Color {
        switch row.barRole(selected: selected) {
        case .data: hue.data
        case .neutral: Theme.textMuted
        case .tool: hue.data // SP79: a tool shows in its logo, never in a bar
        }
    }

    /// Muted text misses 4.5:1 on the selected and hover washes.
    private var quietText: Color { selected || hovering ? Theme.Look.ink2 : Theme.textMuted }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
        HStack(spacing: StatsColumn.gap) {
            StatsRowIconView(icon: row.icon)
            nameCell.frame(maxWidth: .infinity, alignment: .leading)
            Text(row.value ?? "—").font(.scaled(.body, weight: .semibold)).numerals().lineLimit(1).minimumScaleFactor(0.85)
                .frame(width: StatsColumn.value, alignment: .trailing)
            MeterBar(fraction: row.share, height: 5, fill: barFill, track: Theme.Look.track).frame(width: StatsColumn.bar)
            Text(row.other ?? "—").font(.scaled(.caption)).monospacedDigit().foregroundStyle(quietText).lineLimit(1)
                .frame(width: StatsColumn.other, alignment: .trailing)
            StatsMoreMenu(label: "Actions for \(row.name)") { items }.frame(width: StatsColumn.more)
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, StatsColumn.side).frame(height: StatsColumn.rowHeight)
        .background(selected ? Theme.Selection.pickRow : hovering || focus.wrappedValue == row.id ? Theme.Soft.hover : .clear, in: shape)
        .contentShape(shape).handCursor()
        .onTapGesture(perform: select)
        .onHover { hovering = $0 }
        .focusable().focusEffectDisabled().focused(focus, equals: row.id)
        .onKeyPress(keys: [.return, .space]) { _ in
            select()
            return .handled
        }
        .contextMenu { items }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.spoken)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .accessibilityAction(.default, select)
        .accessibilityActions { items }
    }

    @ViewBuilder private var nameCell: some View {
        if row.isChild {
            Text(row.name).font(.scaled(.body)).lineLimit(1).truncationMode(.middle).padding(.leading, Theme.Space.s4)
                .overlay(alignment: .topLeading) { StatsTreeElbow().stroke(Theme.Look.hairline).frame(width: 8, height: 14).offset(x: 3, y: -6) }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(row.name).font(.scaled(.body)).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                if let sub = row.sub { Text(sub).font(.scaled(.caption)).foregroundStyle(quietText).lineLimit(1) }
            }
        }
    }
}

/// The line from a parent's row down to a child's name.
private struct StatsTreeElbow: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY), radius: Theme.Space.s1)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return path
    }
}

/// A group's heading: a chevron, its name and how many rows it holds. It stays pinned while its rows scroll.
private struct StatsGroupHeader: View {
    let group: StatsGroup
    let count: Int
    let collapsed: Bool
    let toggle: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "chevron.down").font(.icon(.micro, weight: .semibold)).frame(width: 10)
                .rotationEffect(.degrees(collapsed ? -90 : 0))
                .animation(reduceMotion ? nil : Theme.Motion.quick, value: collapsed)
            Text(group.rawValue).font(.scaled(.caption, weight: .semibold))
            Text(String(count)).font(.scaled(.micro, weight: .medium)).numerals().foregroundStyle(Theme.textMuted)
            Spacer(minLength: 0)
        }
        .foregroundStyle(hovering ? Theme.text : Theme.Look.ink2)
        .padding(.horizontal, StatsColumn.side).frame(height: 24)
        .lookSurface(.panel(.sticky))
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(group.rawValue), \(count)")
        .statsActivatable(cornerRadius: Theme.Radius.control, action: toggle)
        .accessibilityValue(collapsed ? "Collapsed" : "Expanded")
    }
}

/// Column headings for a list without groups: "Session", "CPU", "Memory".
struct StatsColumnTitles {
    let name: String, value: String, other: String
}

/// Table B's list as one tile: a title, optional sort and search, then rows the page feeds. It owns no data: pages pass
/// rows and bind the selection, the sort and the query, so CPU, RAM, Agents and Battery share it. Up and Down move the
/// selection with focus.
struct StatsList<ID: Hashable, Items: View>: View {
    let title: String
    /// The title as a neutral chip (BL10): Battery's `Using the most energy` on the stats pages.
    var titleChip = false
    /// Muted, after the title: a session's receipt.
    var note: String?
    let rows: [StatsRow<ID>]
    var sortOptions: [StatsSortKey] = []
    var sort: Binding<StatsSortKey>?
    var query: Binding<String>?
    var columns: StatsColumnTitles?
    @Binding var selection: ID?
    @ViewBuilder let menu: (StatsRow<ID>) -> Items
    @State var collapsed: Set<StatsGroup> = []
    @FocusState private var focusedRow: ID?
    /// The order on screen when a menu opened: while it is open the list keeps it, so a click cannot land on another row
    /// after a sample re-sorts the list. Figures still update.
    @State private var frozenOrder: [ID]?

    private var sections: [StatsSection<ID>] {
        let fresh = StatsTable.sections(rows, query: query?.wrappedValue ?? "", sort: sort?.wrappedValue)
        guard let frozenOrder else { return fresh }
        return fresh.map { StatsSection(group: $0.group, rows: StatsTable.reorder($0.rows, following: frozenOrder)) }
    }

    var body: some View {
        let sections = sections
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            header
            if let columns { columnTitles(columns) }
            if sections.isEmpty {
                empty
            } else {
                ScrollView {
                    LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                        ForEach(sections) { section in
                            Section {
                                if !isCollapsed(section) { ForEach(section.rows) { rowView($0) } }
                            } header: {
                                if let group = section.group {
                                    StatsGroupHeader(group: group, count: section.rows.count, collapsed: isCollapsed(section)) { toggle(group) }
                                }
                            }
                        }
                    }
                    .padding(.trailing, 2)
                }
                .onMoveCommand(perform: move)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
            if frozenOrder == nil { frozenOrder = self.sections.flatMap(\.rows).map(\.id) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in frozenOrder = nil }
        .foregroundStyle(Theme.text)
        .padding(Theme.Space.card)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .statsSurface()
    }

    private func isCollapsed(_ section: StatsSection<ID>) -> Bool {
        section.group.map(collapsed.contains) ?? false
    }

    private func toggle(_ group: StatsGroup) {
        if collapsed.contains(group) { collapsed.remove(group) } else { collapsed.insert(group) }
    }

    private func rowView(_ row: StatsRow<ID>) -> some View {
        StatsListRow(row: row, selected: selection == row.id, focus: $focusedRow, select: {
            selection = row.id
        }, items: menu(row))
    }

    private func move(_ direction: MoveCommandDirection) {
        guard direction == .up || direction == .down else { return }
        let visible = sections.filter { !isCollapsed($0) }.flatMap(\.rows).map(\.id)
        let next = StatsTable.neighbour(of: selection, in: visible, movingDown: direction == .down)
        selection = next
        focusedRow = next
    }

    private var header: some View {
        HStack(spacing: 10) {
            if titleChip { StatsLabelChip(text: title) } else { Text(title).font(.scaled(.lead, weight: .semibold)).lineLimit(1) }
            if let note { Text(note).font(.scaled(.caption)).monospacedDigit().foregroundStyle(Theme.Look.ink2).lineLimit(1) }
            Spacer(minLength: 0)
            if let sort, !sortOptions.isEmpty {
                StatsChipGroup(label: "Sort by", options: sortOptions.map { .init(value: $0, title: $0.rawValue) }, selection: sort)
            }
            if let query { StatsSearchField(text: query) }
        }
        .padding(.horizontal, StatsColumn.side).frame(height: 30)
    }

    private func columnTitles(_ titles: StatsColumnTitles) -> some View {
        HStack(spacing: StatsColumn.gap) {
            Color.clear.frame(width: StatsColumn.icon, height: 1)
            Text(titles.name).frame(maxWidth: .infinity, alignment: .leading)
            Text(titles.value).frame(width: StatsColumn.value, alignment: .trailing)
            Color.clear.frame(width: StatsColumn.bar, height: 1)
            Text(titles.other).frame(width: StatsColumn.other, alignment: .trailing)
            Color.clear.frame(width: StatsColumn.more, height: 1)
        }
        .font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
        .padding(.horizontal, StatsColumn.side).frame(height: 18)
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Text("No matches").foregroundStyle(Theme.textMuted)
            StatsClearButton { query?.wrappedValue = "" }
        }
        .font(.scaled(.body)).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct StatsClearButton: View {
    let action: () -> Void

    var body: some View {
        LookButtonFace(lively: true) { Text("Clear") }
            .modifier(LookActivation<Int>(enabled: true, action: action))
            .accessibilityElement(children: .ignore).accessibilityLabel("Clear")
    }
}

/// The list beside its pane, on every page that has Table B.
struct StatsListDetailSplit<List: View, Pane: View>: View {
    /// A search that keeps nothing has no row to describe: the list fills the width, staying the same view so its search
    /// field keeps focus.
    var showsPane = true
    @Environment(\.statsCompact) private var compact
    @ViewBuilder let list: List
    @ViewBuilder let pane: Pane
    private static var listShare: CGFloat { 1.45 / 2.45 }
    private static var gap: CGFloat { Theme.Space.s3 }

    var body: some View {
        GeometryReader { geometry in
            let room = geometry.size.width - Self.gap
            let layout = compact ? AnyLayout(VStackLayout(spacing: Self.gap)) : AnyLayout(HStackLayout(spacing: Self.gap))
            layout {
                list.frame(width: compact || !showsPane ? geometry.size.width : room * Self.listShare,
                           height: compact ? WindowLayout.compactListHeight : nil)
                if showsPane {
                    pane.frame(width: compact ? geometry.size.width : room * (1 - Self.listShare),
                               height: compact ? WindowLayout.compactDetailHeight : nil)
                }
            }
        }
        .frame(height: compact ? WindowLayout.compactListHeight + (showsPane ? Self.gap + WindowLayout.compactDetailHeight : 0) : nil)
    }
}

private struct StatsCompactKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var statsCompact: Bool {
        get { self[StatsCompactKey.self] }
        set { self[StatsCompactKey.self] = newValue }
    }
}

/// One page scrolls when compact; its bounded list and detail keep their own scroll positions and identity while resizing.
struct StatsPageViewport<Content: View>: View {
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < WindowLayout.compactWidth
            ScrollView(compact ? .vertical : []) {
                content(compact)
                    .frame(maxWidth: .infinity)
                    .frame(height: compact ? nil : geometry.size.height)
                    .frame(minHeight: geometry.size.height, alignment: .top)
            }
            .environment(\.statsCompact, compact)
        }
    }
}
