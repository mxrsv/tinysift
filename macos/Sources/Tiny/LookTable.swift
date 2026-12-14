import AppKit
import SwiftUI

/// A new-look app table (NL-F30 to NL-F36, NL-U20 to NL-U23): the title, the kind tabs and a search icon on one row; quiet column
/// titles; whole rows only (30.7 pt, no separator, a 20 pt mark, the picked row in `pick-row`, `hover` under the pointer); the
/// sorted figure and its bar centred between the name's column and the last; every row on the shared scroll (`scrolls: true`), or whole
/// rows and `N more` for a call site listed in scripts/scroll-view-sites.txt; the footer. The order
/// shown holds while the pointer is inside the table, a row has keyboard focus or the `⋯` menu is open (NL-F59, `LookRowHold`). A click
/// picks a row, a double-click or Return opens it, and a right-click shows the row's menu, as Storage's rows do; Up and Down move the
/// pick from row to row with focus (NL-U51).
struct LookTable<Footer: View>: View {
    let title: String
    let tabs: [LookSegmented<StatsCategory?>.Item]
    let tab: StatsCategory?
    let columns: LookTableColumns
    /// Ranked rows, already filtered by the tab.
    let rows: [LookTableRow]
    let maxRows: Int
    /// The picked row (NL-F34): drawn in `pick-row`; the first row when nothing is picked yet, as the mock draws it. It is the same id
    /// the detail panel was opened on (`LookTableActions`).
    let selected: String?
    /// The page's detail panel is open: only its own row may be drawn picked (`LookRowHold.picked`).
    var panelOpen = false
    /// Empty-tab text (NL-F83).
    var empty = "No apps"
    /// Said in place of `empty` while the first sample has not arrived: nothing is known yet, which is not "none".
    var waiting: String?
    /// A row's height: 30.7, or Applications' 34 (NL-U62).
    var rowHeight = Theme.LookSize.tableRow
    /// Every row, scrolling inside the card (NL-U42), in place of whole rows and `N more`. No default: each call site says it, and
    /// scripts/check-scroll-views.py lets `false` stand only at a site listed with its reason. Why: a silent `false` kept Overview's table
    /// from scrolling while every scroll fix landed behind `true` (2026-12-06).
    let scrolls: Bool
    /// Mock `.ar2.rw`: the name over its second line, as Applications draws it; every other table has one line, the second line quiet
    /// after the name (mock `.tr .nm .q`).
    var stacked = false
    /// A `Sort by …` control on the title row in place of sortable column titles (Applications, `[I 41]`): each choice's key and name.
    /// Empty: plain column titles and no control (Updates, NL-F44).
    var sorts: [(key: LookTableSort.Key, title: String)]?
    /// The table's `⋯` (NL-F38): its items for the row drawn as picked (nil when none is); nil draws no `⋯`.
    var menu: ((LookTableRow?) -> [LookMenuItem])?
    /// A row's right-click menu, for a table that draws no `⋯`; nil falls back to `menu`'s items for the row.
    var rowMenu: ((LookTableRow) -> [LookMenuItem])?
    var pickTab: (StatsCategory?) -> Void
    /// The search icon opens the global search; nil draws none (Search is the sidebar's field and ⌘F, owner batch item 4).
    var search: (() -> Void)?
    /// How many rows the table holds, quiet after the title (mock `.gh .q`: `182`); nil draws none.
    var count: String?
    /// A filter field that narrows the rows by name as the user types (UR-C2); nil draws none.
    var filter: LookTableFilterOptions?
    /// A double-click, Return or the row menu's `View Details` opens this row.
    var pick: (LookTableRow) -> Void
    /// A click, Up or Down moved the pick to this row (the page keeps its pick, and moves an open panel with it); nil: a click opens.
    var select: ((LookTableRow) -> Void)?
    var more: (() -> Void)?
    /// What dragging a row onto `Drop to quit` carries (SP89); nil, or a row it returns nil for, does not drag.
    var quitPayload: ((LookTableRow) -> QuitDragPayload?)?
    /// The page keeps the sort, to know which row the table shows first (Applications: the detail card's default pick); nil: the table's own.
    var sortState: Binding<LookTableSort>?
    @ViewBuilder var footer: Footer
    @State private var hold = LookRowHold()
    /// The rows whose keyboard tint shows (`statsActivatable`'s `focusShown`).
    @State private var focusedRows: Set<String> = []
    @FocusState private var focusedRow: String?
    @State private var ownSort = LookTableSort.main
    /// Tracks which scrolling rows are currently mounted without triggering view invalidations on every scroll frame.
    private final class DrawnTracker {
        var ids: Set<String> = []
    }
    @State private var drawn = DrawnTracker()
    /// True only while the currently picked row is mounted in a scrolling table.
    @State private var pickedDrawn = false
    /// The row Up or Down moved to, which a list that scrolls brings into view: a row not drawn yet cannot take focus.
    @State private var scrollTarget: String?
    /// The rows' frames, for the one pick block that travels between them (`LookPickFill`).
    @Namespace private var pickSpace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.windowVisible) private var windowVisible
    @Environment(\.controlActiveState) private var activeState

    private var sort: LookTableSort {
        get { sortState?.wrappedValue ?? ownSort }
        nonmutating set { if let sortState { sortState.wrappedValue = newValue } else { ownSort = newValue } }
    }

    /// What the filter field holds; empty without one.
    private var query: String { filter?.text.wrappedValue ?? "" }

    /// The rows the filter leaves, in the rank's order; every row without a typed query.
    private var shownRows: [LookTableRow] { LookTableFilter.matching(rows, query: query) }

    var body: some View {
        let rows = shownRows
        let order = LookRowOrder.shown(sort.apply(to: rows), hold: hold)
        let picked = hold.picked(selected, in: order.map(\.id), panelOpen: panelOpen)
        let pointerCounts = LookRowHold.pointerCounts(visible: windowVisible, active: activeState != .inactive)
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.s3) {
                if let filter, filter.placement == .inPlaceOfName {
                    LookFilterField(text: filter.text, prompt: filter.prompt)
                } else {
                    Text(title).font(.scaled(.groupTitle, .title)).lineLimit(1)
                }
                if let count {
                    Text(count).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).numerals().lineLimit(1).fixedSize()
                }
                Spacer(minLength: 0)
                if !tabs.isEmpty {
                    // The mock narrows the tabs in a narrow table instead of cutting their names.
                    ViewThatFits(in: .horizontal) {
                        LookSegmented(items: tabs, picked: tab, minWidth: LookTableLayout.tabWidth, pick: pickTab)
                        LookSegmented(items: tabs, picked: tab, pick: pickTab)
                    }
                    .layoutPriority(1)
                }
                if let sorts, !sorts.isEmpty {
                    let current = sorts.first { $0.key == sort.key }?.title ?? ""
                    LookMenuButton(items: sorts.map { choice in LookMenuItem(title: choice.title) { sort = LookTableSort(key: choice.key, ascending: choice.key == .name) } },
                                   label: "Sort \(title)", title: "Sort by \(current)") { open in
                        hold = open ? hold.adding(.menu, shown: shownIDs) : hold.removing(.menu)
                    }
                }
                if let search { LookIconButton(symbol: "magnifyingglass", label: "Search \(title)", action: search) }
                if let filter, filter.placement == .trailing { LookFilterField(text: filter.text, prompt: filter.prompt) }
                if let menu {
                    LookMenuButton(items: menu(order.first { $0.id == picked }), label: "\(title) actions") { open in
                        hold = open ? hold.adding(.menu, shown: shownIDs) : hold.removing(.menu)
                    }
                }
            }
            .padding(.horizontal, Theme.Space.s4).frame(height: LookTableLayout.titleHeight)
            GeometryReader { geometry in
                let layout = LookTableLayout(width: geometry.size.width, columns: columns)
                // NL-F36: whole rows only, as many as the card's height holds, at most `maxRows`; the rest sit behind `N more`. A list
                // that scrolls shows them all.
                let fit = scrolls ? order.count : LookTableLayout.rowsThatFit(height: geometry.size.height, total: rows.count, cap: maxRows)
                let unmatched = LookTableFilter.isActive(query) && !self.rows.isEmpty
                let shown = Array(order.prefix(fit))
                // NL-U42: under 480 pt of list the `Running` chip leaves the row; `Last used` already says `Now`.
                let chips = geometry.size.width >= Theme.LookSize.rowChipsFrom
                VStack(spacing: 0) {
                    header(layout).padding(.horizontal, LookTableLayout.inset)
                    LookTableStack(lazy: scrolls) {
                        if shown.isEmpty {
                            Text(unmatched ? "No matches" : waiting ?? (rows.isEmpty && tab != nil ? "\(empty) in \(tab?.title ?? "")" : empty))
                                .font(.scaled(.base)).foregroundStyle(Theme.Look.ink3)
                                .frame(maxWidth: .infinity, minHeight: rowHeight * 2)
                        }
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, row in
                            LookTableRowView(row: row, layout: layout, columns: columns, height: rowHeight, chips: chips, selected: row.id == picked,
                                             pickSpace: pickSpace,
                                             striped: index.isMultiple(of: 2), stacked: stacked,
                                             pointerCounts: pointerCounts, focus: $focusedRow, pick: pick, select: select ?? pick,
                                             menu: rowMenu.map { $0(row) } ?? menu?(row) ?? [], focusShown: { focus(row.id, shown: $0) })
                                .quitDraggable(quitPayload?(row))
                                .transition(.opacity.animation(reduceMotion ? nil : Theme.Motion.quick))
                                .onAppear {
                                    guard scrolls else { return }
                                    drawn.ids.insert(row.id)
                                    if row.id == picked, !pickedDrawn { pickedDrawn = true }
                                }
                                .onDisappear {
                                    guard scrolls else { return }
                                    drawn.ids.remove(row.id)
                                    if row.id == picked, pickedDrawn { pickedDrawn = false }
                                }
                        }
                    }
                    // The pick is one block under the rows: it slides from the row that was picked to the row that is, over `quick`, and
                    // stays on its row when the list reorders. Reduce Motion moves it at once.
                    .background {
                        ZStack {
                            if let picked, shown.contains(where: { $0.id == picked }), !scrolls || pickedDrawn || drawn.ids.contains(picked) {
                                LookPickFill().matchedGeometryEffect(id: picked, in: pickSpace, isSource: false)
                            }
                        }
                        .animation(reduceMotion ? nil : Theme.Motion.quick, value: picked)
                    }
                    .onChange(of: picked) { _, next in
                        guard scrolls else { return }
                        let isDrawn = next.map { drawn.ids.contains($0) } ?? false
                        if pickedDrawn != isDrawn { pickedDrawn = isDrawn }
                    }
                    .padding(.horizontal, LookTableLayout.inset).padding(.top, Theme.Space.s1)
                    .modifier(LookTableScroll(on: scrolls, rows: shown.count, target: scrollTarget))
                    .animation(reduceMotion ? nil : Theme.Motion.base, value: shown.map(\.id))
                    // NL-U51: Up and Down move the pick among the rows shown, focus with it; the ends hold.
                    .onMoveCommand { direction in
                        guard direction == .up || direction == .down,
                              let next = LookKeyboard.row(from: picked, in: shown.map(\.id), down: direction == .down),
                              let row = shown.first(where: { $0.id == next }) else { return }
                        select?(row)
                        scrollTarget = next
                        focusedRow = next
                    }
                    if rows.count > shown.count {
                        LookMoreLine(count: rows.count - shown.count, action: more).padding(.horizontal, LookTableLayout.inset)
                    }
                    Spacer(minLength: 0)
                }
            }
            footer
        }
        .lookCard()
        // NL-F59: the order shown holds while the pointer is inside the table, a row has keyboard focus or the `⋯` menu is open (the
        // menu says so itself, however it was opened), and catches up when the last of them ends.
        .onHover { inside in hold = inside && pointerCounts ? hold.adding(.pointer, shown: shownIDs) : hold.removing(.pointer) }
        // The app resigned active or the window stopped showing: `onHover` may never report the exit, so the pointer lets go here.
        .onChange(of: pointerCounts) { _, counts in if !counts { hold = hold.windowLetGo() } }
        // A sort or a tab the user picks shows at once, and holds from there.
        .onChange(of: sort) { hold = hold.retaking(sortedIDs) }
        .onChange(of: tab) { hold = hold.retaking(sortedIDs) }
        .onChange(of: query) { hold = hold.retaking(sortedIDs) }
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }

    private var sortedIDs: [String] { sort.apply(to: shownRows).map(\.id) }

    private var shownIDs: [String] { hold.shown(sortedIDs) }

    /// A row's keyboard tint showed or went. Each row reports its own change, in either order, so an empty set lets go only on the next
    /// run loop turn, and only if no row has taken focus by then (`LookRowHold.focusing`).
    private func focus(_ id: String, shown: Bool) {
        focusedRows = shown ? focusedRows.union([id]) : focusedRows.subtracting([id])
        hold = hold.focusing(focusedRows, settled: false, shown: shownIDs)
        guard focusedRows.isEmpty else { return }
        Task { @MainActor in hold = hold.focusing(focusedRows, settled: true, shown: shownIDs) }
    }

    private func header(_ layout: LookTableLayout) -> some View {
        HStack(spacing: LookTableLayout.columnGap) {
            columnTitle(columns.name, key: .name).frame(width: layout.nameWidth + LookTableLayout.logo + LookTableLayout.columnGap, alignment: .leading)
            columnTitle(columns.main, key: .main).frame(width: layout.mainWidth, alignment: columns.fixedMain ? .leading : .center)
            if let last = columns.last {
                columnTitle(last, key: columns.sortsLast ? .last : nil).frame(width: columns.lastWidth, alignment: .trailing)
            }
        }
        // Look v2 (mock `.trh`, index.html:306-307): Regular, quiet, no rule under it.
        .font(.scaled(.caption, .text))
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: LookTableLayout.headerHeight, alignment: .bottom).padding(.bottom, Theme.Space.s2)
    }

    /// A column title (`[I 21]`): a click sorts by it, descending first (a name ascending first), and a second click turns it round;
    /// only the sorted column shows its arrow. A column that cannot sort (`Last 5 min`) has no arrow.
    @ViewBuilder private func columnTitle(_ text: String, key: LookTableSort.Key?) -> some View {
        if let key, sorts == nil {
            let on = sort.key == key
            // Look v2 (mock `.trh span.srt`): the sorted column is `ink2` with its arrow, the others `ink3` with none.
            HStack(spacing: Theme.Space.s1) {
                Text(text).foregroundStyle(on ? Theme.Look.ink2 : Theme.Look.ink3)
                if on {
                    Image(systemName: sort.ascending ? "chevron.up" : "chevron.down").font(.icon(.micro, weight: .semibold))
                        .foregroundStyle(Theme.Look.ink2)
                }
            }
            .statsActivatable(cornerRadius: Theme.Radius.small) { sort = sort.picking(key) }
            .accessibilityLabel("Sort by \(text)").accessibilityAddTraits(on ? .isSelected : [])
        } else {
            Text(text).foregroundStyle(Theme.Look.ink3)
        }
    }
}

/// A borderless `⋯` beside a table's search icon (NL-F38), and the page's boxed `⋯` (`LookPageMenu`). It is a `statsActivatable` control,
/// so Tab reaches it without Full Keyboard Access and focus shows as the tint, never a ring (NL-U50); a click, Return or Space opens its
/// items as a menu under it. `opened` hears when the menu opens and closes, however it was opened, so a table can hold its order.
struct LookMenuButton: View {
    let items: [LookMenuItem]
    let label: String
    var boxed = false
    /// A `Sort by Size` control: the small quiet button with this title and a chevron, in place of the `⋯` (`[I 41]`).
    var title: String?
    /// The `⋯`'s height: the toolbar's controls are `LookToolbarLayout.control`.
    var height = LookIconButton.defaultHeight
    var opened: (Bool) -> Void = { _ in }
    @State private var anchor = LookMenuAnchor()
    @State private var hovering = false

    var body: some View {
        if let title {
            LookButton(title: title, symbol: "chevron.down", height: Theme.LookSize.smallControl, action: show)
                .background(LookMenuAnchorView(anchor: anchor))
                .accessibilityLabel(label)
        } else {
            LookIconFace(symbol: "ellipsis", boxed: boxed, height: height, lit: hovering)
                .onHover { hovering = $0 }
                .background(LookMenuAnchorView(anchor: anchor))
                .statsActivatable(cornerRadius: Theme.Radius.control, focusTint: Theme.Look.focus(.solid), action: show)
                .accessibilityLabel(label)
        }
    }

    /// The menu opens on the next turn of the run loop, out of the click or key handler; `popUp` returns once it has closed.
    private func show() {
        guard let view = anchor.view, view.window != nil else { return }
        let menu = LookPopUpMenu(items: items)
        opened(true)
        Task { @MainActor in
            menu.popUp(under: view)
            opened(false)
        }
    }
}

/// The NSView under a `⋯`, for its menu to open beside.
@MainActor final class LookMenuAnchor {
    weak var view: NSView?
}

struct LookMenuAnchorView: NSViewRepresentable {
    let anchor: LookMenuAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) { anchor.view = nsView }
}

private struct LookTableRowView: View {
    let row: LookTableRow
    let layout: LookTableLayout
    let columns: LookTableColumns
    let height: CGFloat
    /// The list is wide enough for a `Running` chip (NL-U42).
    let chips: Bool
    let selected: Bool
    /// Where the table reads this row's frame to place the pick block.
    let pickSpace: Namespace.ID
    /// An odd row of the list, drawn one step lighter (mock `.tr:nth-child(odd)`, `Theme.Look.stripe`).
    let striped: Bool
    /// The name over its second line (Applications); else the second line follows the name.
    let stacked: Bool
    /// The window reads the pointer: off once the app resigns active or the window stops showing, which drops the hover fill even when
    /// no exit was reported.
    let pointerCounts: Bool
    let focus: FocusState<String?>.Binding
    /// A double-click or Return: opens the row.
    let pick: (LookTableRow) -> Void
    /// A click: picks the row without opening it.
    let select: (LookTableRow) -> Void
    /// The right-click menu's items; empty shows none.
    let menu: [LookMenuItem]
    /// The keyboard tint shows or goes; a row that leaves the table counts as gone, so its focus never holds the order for ever.
    let focusShown: (Bool) -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The name, and `Running` beside it: the name has the room first and the chip falls back to its dot, the name in full in the row's
    /// help, when the column is too narrow for both (1024 pt window).
    @ViewBuilder private var nameLine: some View {
        // A row's name is a process's, an app's or a file's: its length is not the app's to choose (`CutText.swift`).
        let name = Text(row.name).font(.scaled(.base, .text)).lineLimit(1).truncationMode(.tail).mayCutOff()
        if !stacked {
            // Look v2 (mock `.tr .nm`, index.html:309-310): one line, the count quiet beside the name.
            HStack(spacing: Theme.Space.s2) {
                name
                if let line = row.secondLine { Text(line).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).lineLimit(1).fixedSize() }
            }
        } else if row.running, chips {
            LookNameBeforeState(spacing: Theme.Space.s2) {
                name
                ViewThatFits(in: .horizontal) {
                    LookRunningChip()
                    LookRunningDot()
                }
            }
            .frame(height: LookTableLayout.logo)
            .help(row.name)
        } else {
            HStack(spacing: Theme.Space.s2) {
                name
            }
        }
    }

    var body: some View {
        HStack(spacing: LookTableLayout.columnGap) {
            StatsRowIconView(icon: row.icon, size: LookTableLayout.logo)
            VStack(alignment: .leading, spacing: 0) {
                nameLine
                if stacked, let line = row.secondLine { Text(line).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).lineLimit(1) }
            }
            .frame(width: layout.nameWidth, alignment: .leading)
            HStack(spacing: Theme.Space.s3) {
                MarkedFigureText(row.figure ?? "—", mark: row.figureMark, quiet: Theme.Look.ink3).font(.scaled(.base, .value)).numerals().lineLimit(1).truncationMode(.middle)
                    // The figure is never cut in the middle; a figure wider than its column (`114,93 GB` against 62 pt) grows
                    // leftward out of it.
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(width: columns.figureWidth, alignment: .trailing)
                    // NL-U32: a table figure crossfades over `quick` on every read and never rolls its digits: a rolling figure on a row
                    // that travels moves twice, and the per-glyph effect costs CPU (docs/internals/traps.md). Reduce Motion: at once.
                    .contentTransition(.opacity)
                    .animation(reduceMotion ? nil : Theme.Motion.quick, value: row.figure)
                if columns.hasBar { LookBar(share: row.share, color: columns.barColor).frame(width: columns.barWidth) }
            }
            .frame(width: layout.mainWidth, alignment: columns.fixedMain ? .leading : .center)
            if columns.last != nil { lastColumn.frame(width: columns.lastWidth, alignment: .trailing) }
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: height)
        .matchedGeometryEffect(id: row.id, in: pickSpace)
        .background {
            // The picked row draws no fill of its own: the table's pick block sits under it.
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.listRow)
            if selected {
                EmptyView()
            } else if hovering && pointerCounts {
                shape.fill(Theme.Look.hover)
            } else if striped {
                shape.fill(Theme.Look.stripe)
            }
        }
        .onHover { hovering = $0 && pointerCounts }
        .onChange(of: pointerCounts) { _, counts in if !counts { hovering = false } }
        .statsActivatable(cornerRadius: Theme.Radius.listRow, focus: focus, id: row.id, focusShown: focusShown,
                          onReturn: { pick(row) }, onDoubleClick: { pick(row) }) { select(row) }
        .contextMenu {
            ForEach(menu.indices, id: \.self) { index in
                Button(menu[index].title, action: menu[index].action).disabled(!menu[index].enabled)
            }
        }
        .keepsDetailPanelOpen()
        .onDisappear { focusShown(false) }
        .accessibilityElement(children: .ignore).accessibilityLabel(row.spoken).accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(named: "View Details") { pick(row) }
    }

    @ViewBuilder private var lastColumn: some View {
        switch row.last {
        case .text(let text): MarkedFigureText(text ?? "—", mark: row.lastMark, quiet: Theme.Look.ink3).font(.scaled(.base, .value)).numerals().lineLimit(1)
        case .trend(let values): LookTrend(values: values, color: columns.barColor).frame(width: columns.lastWidth, height: Theme.Space.s5)
        case .chevron: Image(systemName: "chevron.right").font(.icon(.micro, weight: .semibold)).foregroundStyle(Theme.Look.ink3)
        }
    }
}

/// A list that scrolls inside its card (NL-U42), or whole rows as they are. Up and Down bring the row they move to into view. The one
/// scroll every list of rows uses (`.lookTableScroll`, enforced by scripts/check-scroll-views.py).
struct LookTableScroll: ViewModifier {
    let on: Bool
    /// How many rows the list holds; a scene render reports the longest (`LookTableCensus`).
    let rows: Int
    let target: String?
    var anchor: UnitPoint? = nil
    /// The list's heights, for scene renders (`LookTableCensus`).
    @State private var probe = LookTableCensus.Probe()

    func body(content: Content) -> some View {
        #if TINY_SNAPSHOTS
        let _ = LookTableCensus.saw(rows: on ? rows : 0)
        #endif
        if on {
            ScrollViewReader { proxy in
                ScrollView(.vertical) { content.modifier(Censused(probe: probe, part: \.content)) }
                    .scrollIndicators(.automatic).layoutPriority(1)
                    .onChange(of: target) { _, id in if let id { proxy.scrollTo(id, anchor: anchor) } }
                    .modifier(Censused(probe: probe, part: \.viewport))
            }
        } else {
            content
        }
    }
}

/// Scene renders only: reports a scrolling list's height or its viewport's to `LookTableCensus`; draws nothing and measures nothing in
/// the app.
private struct Censused: ViewModifier {
    let probe: LookTableCensus.Probe
    let part: ReferenceWritableKeyPath<LookTableCensus.Probe, CGFloat>

    func body(content: Content) -> some View {
        #if TINY_SNAPSHOTS
        content.onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
            probe[keyPath: part] = height
            LookTableCensus.measured(probe)
        }
        #else
        content
        #endif
    }
}

/// The rows' stack. A list that scrolls holds every row (CPU and Memory list some 500 processes, refreshed every few seconds), so it
/// draws only the rows near its viewport; whole rows that fit the card are few and stay eager.
private struct LookTableStack<Content: View>: View {
    let lazy: Bool
    @ViewBuilder let content: Content

    var body: some View {
        if lazy {
            LazyVStack(spacing: 0) { content }
        } else {
            VStack(spacing: 0) { content }
        }
    }
}

/// The picked row's fill and its leading bar. A table draws one, under its rows, and moves it from row to row.
struct LookPickFill: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.listRow)
            .fill(LinearGradient(colors: [Theme.Look.pickRowLeading, Theme.Look.pickRowTrailing], startPoint: .leading, endPoint: .trailing))
            .overlay(alignment: .leading) { LookPickBar() }
    }
}

/// The picked row's second cue (BM8): a short bar at its leading edge in `Theme.Look.pickBar`, so the pick is not told by the fill's step
/// alone.
struct LookPickBar: View {
    var body: some View {
        Capsule().fill(Theme.Look.pickBar).frame(width: Theme.LookSize.pickBar).padding(.vertical, Theme.Space.s2).accessibilityHidden(true)
    }
}

/// A bar in a row (5.5 pt, `track` behind `data`), its length the row's share; never shorter than a sliver while there is a figure.
struct LookBar: View {
    let share: Double?
    /// A bar whose figure belongs to no category: `neutralMark` (`ink2`, LV-C3).
    var color = Theme.Look.neutralMark
    var height = Theme.LookSize.rowBar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let filled = share.map { max(Self.sliver, min(1, $0)) } ?? 0
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.Look.track)
                Capsule().fill(color).frame(width: geometry.size.width * filled)
            }
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : Theme.Motion.base, value: share)
        .accessibilityHidden(true)
    }

    static let sliver = 0.04
}

/// A row's last five minutes as a small line, every row on one scale (`[I 37]`).
private struct LookTrend: View {
    let values: [Double]
    let color: Color
    /// The line's width.
    static let lineWidth: CGFloat = 1.4

    var body: some View {
        GeometryReader { geometry in
            let points = values.enumerated().map { index, value in
                CGPoint(x: values.count > 1 ? CGFloat(index) / CGFloat(values.count - 1) * geometry.size.width : geometry.size.width,
                        y: geometry.size.height - CGFloat(min(max(value, 0), 1)) * geometry.size.height)
            }
            Path { path in
                guard let first = points.first else { return }
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
            }
            .stroke(color, style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// `N more` under a table whose rows do not all fit (NL-F36, DS24).
private struct LookMoreLine: View {
    let count: Int
    let action: (() -> Void)?

    var body: some View {
        let text = Text("\(count) more").font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.ink3)
        Group {
            if let action { text.statsActivatable(cornerRadius: Theme.Radius.row, action: action) } else { text }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, Theme.Space.s3).frame(height: Theme.LookSize.smallControl)
    }
}

extension View {
    /// Scrolls a list of rows the way `LookTable(scrolls: true)` does, for a list that draws its own rows; `rows` is how many it holds
    /// (the scene check reads it), `target` the row id to bring into view (Up and Down).
    /// `anchor`: where the target lands (`.top` puts it at the viewport's top edge); nil scrolls the least that shows it.
    func lookTableScroll(rows: Int, target: String? = nil, anchor: UnitPoint? = nil) -> some View {
        modifier(LookTableScroll(on: true, rows: rows, target: target, anchor: anchor))
    }
}

/// What a scene drew on the shared scroll, printed after the render: the longest list's rows, and whether a list was taller than its
/// viewport. `scripts/test-native.sh` fails a scene listed in scripts/table-scenes.txt with fewer rows than it lists (60 by default) or
/// no list taller than its card: such a list fits and never shows the scroll working. Counted in scene renders only.
@MainActor enum LookTableCensus {
    /// One scrolling list's two heights.
    final class Probe {
        var content: CGFloat = 0
        var viewport: CGFloat = 0
    }

    static private(set) var longest = 0
    static private(set) var overflows = false
    static func saw(rows: Int) { longest = max(longest, rows) }
    static func measured(_ probe: Probe) { overflows = overflows || (probe.viewport > 0 && probe.content > probe.viewport + 1) }
}
