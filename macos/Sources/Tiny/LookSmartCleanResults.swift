import SwiftUI

// Smart Clean's Results (LV-S2, LV-S3, LV-C3, LV-I3; owner items 21 to 23). Look v2 mock
// `page=smart`, `nSmart`: the hero (`.sum.mk`: the
// broom on its faint tile, `Ready to clean`, what Clean takes with `n of m categories`, the stepped bar, its legend and `Free now`), the
// table (`.scr`: tick, the category's tile (MT10), Category, Kind, Size with a bar in its segment's tone, a chevron; the footer `N of M
// selected · figure` with `Review Selected…`) and the held line (`.note`). The bar, the legend's dots and the row bars read one ticked set
// (`LookSmartCleanHero`, A5). A click anywhere on a row does what its tick box does (RM2, which
// replaces SC-F30); its `›` and Return open Review as a modal (RM3), Space ticks. All through the model's intents.

struct LookSmartCleanResults: View {
    let results: SmartCleanRefreshResults
    let clean: CleanState
    var scanBlockedReason: String?
    let actions: SmartCleanActions
    var reviewing: String?
    var reviewSelected: () -> Void = {}
    /// Results just arrived from the hub's scan (SC-M05): the figure counts up.
    var enters = false
    /// The disk's free space now (`Free now`), nil without a reading.
    var freeNow: Int64?
    /// The page's notice (a failed scan, the Finder consent note): the line right under the table (mock `.note`).
    var notice: LookFloatingNotice?
    /// The hero's label: `Ready to clean`, or on a folder `Build output to clean` (folder-scope FS9).
    var heroLabel = SmartCleanBand.label
    @State private var arrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let hero = LookSmartCleanHero(results)
        let counts = enters && !reduceMotion
        VStack(alignment: .leading, spacing: LookFrame.gap) {
            heroBlock(hero, counting: counts && !arrived)
                .animation(counts ? SmartCleanRefreshEntrance.countCurve : nil, value: arrived)
            if !results.rows.isEmpty {
                LookSmartCleanTable(results: results, hero: hero, clean: clean, reviewing: reviewing, review: actions.review,
                                    openPage: actions.openPage, reviewSelected: reviewSelected)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .layoutPriority(-1)
            }
            if let notice { LookSmartCleanInlineNotice(notice: notice) }
            if let held = results.heldLine {
                LookSmartCleanNoteLine(text: held, action: LookSmartCleanPage<EmptyView>.scanAgain, blockedReason: scanBlockedReason, run: actions.scan,
                                       quit: SmartCleanHeldQuitButton(processes: results.layout.skipped.map(\.app), names: results.heldApps,
                                                                      blockedReason: scanBlockedReason, rescan: actions.scan))
                    .padding(.horizontal, Theme.Space.s2)
            }
            if results.rows.isEmpty { Spacer(minLength: 0) }
        }
        .onAppear { arrived = true }
    }

    private func heroBlock(_ hero: LookSmartCleanHero, counting: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(spacing: Theme.Space.s3) {
                // The one boxed icon of the app (LV-S2): the broom on a faint tile.
                heroTile
                VStack(alignment: .leading, spacing: 0) {
                    Text(heroLabel).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                        LookSmartCleanCountUp(bytes: counting ? 0 : Double(hero.bytes), mark: hero.figure.mark)
                        Text(hero.count).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(heroLabel), \(hero.figure.spoken), \(hero.count)")
            }
            LookSteppedBar(steps: hero.steps, format: Self.bytes, height: Theme.LookSize.storageBar, spoken: "Selected for cleaning")
            legend(hero)
        }
        .padding(.leading, Theme.Space.s2)
    }

    /// Mock `.sum.mk .idm.bx` (index.html:491): 52 pt, radius 14, white 7%.
    private var heroTile: some View {
        BroomGlyph(text: .total, weight: TypeScale.weight(.title))
            .frame(width: Theme.LookSize.heroTile, height: Theme.LookSize.heroTile)
            .background(Theme.Look.tile, in: RoundedRectangle(cornerRadius: Theme.Radius.heroTile)).accessibilityHidden(true)
    }

    private func legend(_ hero: LookSmartCleanHero) -> some View {
        HStack(spacing: Theme.Space.s4) {
            if let grouped = hero.grouped { item(grouped.name, Self.bytes(grouped.value), tone: grouped.tone).help(grouped.members.joined(separator: ", ")) }
            if hero.notSelected > 0 { item(LookSmartCleanHero.notSelectedName, CleanCopy.bytes(hero.notSelected), tone: Theme.Look.track) }
            Spacer(minLength: 0)
            if let freeNow { item("Free now", CleanCopy.bytes(UInt64(max(0, freeNow))), tone: nil) }
        }
        .font(.scaled(.caption)).lineLimit(1)
    }

    private func item(_ name: String, _ value: String, tone: Color?) -> some View {
        HStack(spacing: Theme.Space.s1) {
            if let tone { LookSwatch(color: tone, form: .dot) }
            Text(name).foregroundStyle(Theme.Look.ink3)
            Text(value).foregroundStyle(Theme.Look.ink2).numerals()
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    static func bytes(_ value: Double) -> String { CleanCopy.bytes(UInt64(max(0, value).rounded())) }
}

/// A notice as a line under the table (mock `.note`, index.html:391: an icon, the sentence in `ink2` and its quiet buttons, 30 tall).
struct LookSmartCleanInlineNotice: View {
    let notice: LookFloatingNotice

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            if notice.mark != .none {
                Image(systemName: notice.mark.symbol).font(.icon(.small)).foregroundStyle(notice.mark.color).accessibilityLabel(notice.mark.spoken)
            }
            Text(notice.title).font(.scaled(.base)).foregroundStyle(Theme.Look.ink2).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            ForEach(notice.actions) { item in
                LookButton(title: item.title, height: Theme.LookSize.smallControl, action: item.action).disabled(!item.enabled).fixedSize()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.s2).frame(minHeight: Theme.LookSize.control)
        .accessibilityElement(children: .contain)
        .task(id: notice.title) {
            AccessibilityNotification.Announcement(notice.title).post()
        }
    }
}

/// The hero's figure counting up as Results arrives (SC-M05), at hero size with its unit smaller.
struct LookSmartCleanCountUp: View, Animatable {
    var bytes: Double
    let mark: CleanSizeMark

    nonisolated var animatableData: Double {
        get { bytes }
        set { bytes = newValue }
    }

    var body: some View { LookSmartCleanFigure(figure: CleanFigure(bytes: UInt64(max(0, bytes).rounded()), mark: mark), step: .hero) }
}

// MARK: Table

/// The table's sizes (mock `.scrh.dt`, `.scr.dt`): the category's tile, Kind's and Size's columns, the row bar, the chevron.
enum LookSmartCleanTableLayout {
    static let kindWidth: CGFloat = 84
    /// Bar and figure columns together (the `Size` header's width). The figure column is what is left after the bar and its gap.
    static let sizeWidth: CGFloat = 168
    static let barWidth: CGFloat = 44
    static var figureWidth: CGFloat { sizeWidth - barWidth - Theme.Space.s2 }
    /// Narrow: the figure column holds a figure and no `of <total>` (the widest, `1.284,9 GB`, fits), so the names keep more room.
    static let narrowFigureWidth: CGFloat = 88
    static func sizeWidth(narrow: Bool) -> CGFloat { narrow ? barWidth + Theme.Space.s2 + narrowFigureWidth : sizeWidth }
    /// The names keep at least this much room; a table narrower than the columns and this moves Kind under the name (the Review panel
    /// beside the table in the 1024 pt window), so a name is never cut to dots and Kind is never cut.
    static let minimumNameWidth: CGFloat = 120
    /// The table's width below which Kind moves under the name: the card's and the rows' padding, the tick, the tile, the columns and their gaps.
    static var narrowBelow: CGFloat {
        let gaps = LookTableLayout.columnGap * 6
        return Theme.Space.s2 * 4 + LookTickBox.side + Theme.LookSize.rowMark + kindWidth + sizeWidth + chevronWidth + gaps + minimumNameWidth
    }
    static let chevronWidth: CGFloat = 28
    /// 38 (mock `.scr`, index.html:386).
    static var rowHeight: CGFloat { Theme.LookSize.resultRow }
    static let headerHeight = SmartCleanRefreshTableLayout.headerHeight
    static let footerHeight = SmartCleanRefreshTableLayout.footerHeight
}

/// The categories as one card (SC-U31 in look v2): tick-all, the column titles that sort (owner item 22), the rows, the footer.
struct LookSmartCleanTable: View {
    let results: SmartCleanRefreshResults
    let hero: LookSmartCleanHero
    let clean: CleanState
    var reviewing: String?
    let review: (String) -> Void
    /// A group's own page (B7), opened by its click in place of Review.
    var openPage: (AppState.Screen) -> Void = { _ in }
    var reviewSelected: () -> Void = {}
    @State private var sort = LookSmartCleanSort()
    @State private var width = CGFloat.infinity
    /// The rows' natural height, which caps the scroll so a short table does not stretch the card.
    @State private var listHeight = CGFloat.infinity
    /// The row with keyboard focus and the row the modal opened from: closing the modal puts focus back on that row (RM1).
    @FocusState private var focusedRow: String?
    @State private var openedFrom: String?

    static let categoryTitle = "Category", kindTitle = "Kind", sizeTitle = "Size"

    var body: some View {
        let locked = CleanReviewPanelModel.lockReason(clean) != nil
        let rows = sort.apply(to: results.rows)
        let narrow = width < LookSmartCleanTableLayout.narrowBelow
        VStack(spacing: 0) {
            header(locked: locked, narrow: narrow)
            // Built once, so each row id has one focusable view (RM1 focus return). The scroll is held to the rows' own height:
            // a short table sits at its size with no scroller, a long one scrolls inside the card.
            list(rows, locked: locked, narrow: narrow)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { listHeight = $0 }
                .lookTableScroll(target: focusedRow)
                .frame(maxHeight: listHeight)
            LookSmartCleanFooter(text: results.footer, canReview: results.canReviewSelected) {
                // Review Selected has no row to give focus back to.
                openedFrom = nil
                reviewSelected()
            }
        }
        .padding(.horizontal, Theme.Space.s2)
        .lookCard()
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .onChange(of: reviewing) { old, now in
            guard old != nil, now == nil, let id = openedFrom else { return }
            openedFrom = nil
            Task { @MainActor in focusedRow = id }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(SmartCleanRefreshResults.title)
    }

    private func header(locked: Bool, narrow: Bool) -> some View {
        HStack(spacing: LookTableLayout.columnGap) {
            SmartCleanRefreshTick(check: results.allCheck, label: "Select all categories", locked: locked || results.rows.isEmpty) {
                results.tickAll(in: clean)
            }
            Color.clear.frame(width: Theme.LookSize.rowMark, height: 0)
            title(Self.categoryTitle, .name).frame(maxWidth: .infinity, alignment: .leading)
            if !narrow { Text(Self.kindTitle).frame(width: LookSmartCleanTableLayout.kindWidth, alignment: .leading) }
            title(Self.sizeTitle, .size).frame(width: LookSmartCleanTableLayout.sizeWidth(narrow: narrow), alignment: .trailing)
            Color.clear.frame(width: LookSmartCleanTableLayout.chevronWidth, height: 0)
        }
        // Mock `.scrh`: Regular and quiet.
        .font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: LookSmartCleanTableLayout.headerHeight)
    }

    /// A column title that sorts (as `LookTable`'s): the sorted one bright with its arrow.
    private func title(_ text: String, _ key: LookSmartCleanSort.Key) -> some View {
        let on = sort.key == key
        return HStack(spacing: Theme.Space.s1) {
            Text(text).foregroundStyle(on ? Theme.Look.ink2 : Theme.Look.ink3)
            Image(systemName: (on ? sort.ascending : key == .name) ? "chevron.up" : "chevron.down").font(.icon(.micro, .value))
                .foregroundStyle(on ? Theme.Look.ink2 : Theme.Look.ink3).opacity(on ? 1 : 0)
        }
        .statsActivatable(cornerRadius: Theme.Radius.small) { sort = sort.picking(key) }
        .accessibilityLabel("Sort by \(text)").accessibilityAddTraits(on ? .isSelected : [])
    }

    private func list(_ rows: [SmartCleanResultRow], locked: Bool, narrow: Bool) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                LookSmartCleanRow(row: row, tone: hero.tone(ofRow: row.id), share: hero.share(ofRow: row.id), picked: row.id == reviewing,
                                  striped: index.isMultiple(of: 2), locked: locked, narrow: narrow, focus: $focusedRow,
                                  review: {
                                      openedFrom = row.id
                                      SmartCleanRefreshResults.perform(row.click, in: clean, openPage: openPage, openReview: review)
                                  },
                                  tick: { SmartCleanRefreshResults.perform(row.tickBox, in: clean, openReview: review) })
            }
        }
    }
}

/// `N of M selected · figure` and `Review Selected…` (owner item 23, Results and Done).
struct LookSmartCleanFooter: View {
    let text: String
    let canReview: Bool
    let reviewSelected: () -> Void

    var body: some View {
        // On one line where it fits; in a narrow card (Done's column beside a 1024 pt window) the button goes under the words.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.s3) {
                words.fixedSize()
                Spacer(minLength: 0)
                button
            }
            .frame(height: LookSmartCleanTableLayout.footerHeight)
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                words
                button
            }
            .padding(.vertical, Theme.Space.s2)
        }
        .padding(.horizontal, Theme.Space.s2)
    }

    private var words: some View {
        Text(text).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).monospacedDigit().lineLimit(1).truncationMode(.tail).help(text)
    }

    private var button: some View {
        LookButton(title: SmartCleanRefreshTable.reviewSelectedTitle, action: reviewSelected).fixedSize().disabled(!canReview)
    }
}

/// One category (owner item 21): tick, its tile, its name with the amber `in use by <app>` line under
/// it when a run left part of it, Kind, its bar in its segment's tone (`idle` when unticked) and figure (`x of y` when part-ticked), and
/// a `›` button. A click anywhere on the row is `tick`, as its tick box (RM2); `›` and Return are
/// `review` (the modal, or Browsers' page), Space is `tick` (RM3). The bar's tone ties the row to its segment of the summary bar. `N items`
/// and the catalogue's caption are its tooltip. `compact` (Done's `Not cleaned` card): Kind under the name, no bar.
struct LookSmartCleanRow: View {
    let row: SmartCleanResultRow
    var tone: Color?
    var share: Double = 0
    var picked = false
    /// Look v2: an odd row, one step lighter (mock `.scr:nth-child(odd)`, `Theme.Look.stripe`).
    var striped = false
    var locked = false
    var compact = false
    /// The table is too narrow for a Kind column: Kind sits under the name, as in `compact`, with the bar kept.
    var narrow = false
    /// The table's keyboard focus, one row at a time; nil: the row keeps its own.
    var focus: FocusState<String?>.Binding?
    /// `›` and Return: show the category's items (Review), or open its own page (Browser Caches).
    let review: () -> Void
    /// The tick box, and a click anywhere else on the row.
    let tick: () -> Void
    @State private var hovering = false

    private typealias Layout = LookSmartCleanTableLayout

    var body: some View {
        HStack(spacing: LookTableLayout.columnGap) {
            SmartCleanRefreshTick(check: row.check, label: "Include \(row.name)", locked: locked, action: tick)
            LookCategoryMark(category: row.id)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name).font(.scaled(.base)).lineLimit(1).truncationMode(.tail)
                if case .inUse(let text) = row.line {
                    HStack(spacing: Theme.Space.s1) {
                        LookStateIcon(severity: .warning)
                        Text(text).font(.scaled(.caption)).foregroundStyle(Theme.Look.chipInk).lineLimit(1).truncationMode(.tail)
                    }
                } else if compact || narrow {
                    Text(row.family.title).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !compact, !narrow {
                Text(row.family.title).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                    .frame(width: Layout.kindWidth, alignment: .leading)
            }
            if compact {
                figure(withTotal: true)
            } else {
                // UR-M5: the bar sits in one fixed column and the figure is right-aligned in its own, so the bars line up down the table
                // whatever the figure's width. `of <total>` gives way as a whole before a figure is ever cut.
                HStack(spacing: Theme.Space.s2) {
                    LookBar(share: share > 0 ? share : nil, color: tone ?? Theme.Look.idle).frame(width: Layout.barWidth)
                    ViewThatFits(in: .horizontal) {
                        figure(withTotal: true)
                        figure(withTotal: false)
                    }
                    .frame(width: narrow ? Layout.narrowFigureWidth : Layout.figureWidth, alignment: .trailing)
                }
                .frame(width: Layout.sizeWidth(narrow: narrow), alignment: .trailing)
            }
            LookSmartCleanRowMore(rowHovering: hovering, help: row.itemsAction, action: review)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Layout.rowHeight)
        .background {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.listRow)
            if picked {
                shape.fill(LinearGradient(colors: [Theme.Look.pickRowLeading, Theme.Look.pickRowTrailing], startPoint: .leading, endPoint: .trailing))
                    .overlay(alignment: .leading) { LookPickBar() }
            } else if hovering {
                shape.fill(Theme.Look.hover)
            } else if striped {
                shape.fill(Theme.Look.stripe)
            }
        }
        .onHover { hovering = $0 }
        .help(tooltip)
        .modifier(LookSmartCleanRowPress(focus: focus, id: row.id, tick: tick, show: review))
        // One VoiceOver element per row (BM8): its words, whether it is included, a default action that ticks (a locked row's does nothing,
        // as its box does not act) and `Show items` (or `Open Browsers`) as a named action; the tick box and `›` inside it are no elements
        // of their own (RM2).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([row.name, row.family.title, row.line.text, row.of.map { "\(row.figureSpoken) \($0)" } ?? row.figureSpoken, row.items]
            .joined(separator: ", "))
        .accessibilityValue(row.check.spoken)
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: row.itemsAction, review)
    }

    /// The size words: the figure, and `of <total>` after it when the row keeps part of a category and `withTotal` allows it. One line, never cut.
    private func figure(withTotal: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
            // The bound hangs after the figure (`4,38 GB+`) when no `of <total>` follows it (main's #75).
            MarkedFigureText(row.value, mark: row.mark, quiet: Theme.Look.ink3, hangs: !withTotal || row.of == nil)
                .font(.scaled(.base, .value)).numerals()
            if withTotal, let of = row.of { Text(of).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3) }
        }
        .lineLimit(1).fixedSize()
    }

    /// `App Caches · 12 items · App caches, logs and crash reports` (owner item 21: the item count moves to the tooltip); the name and the
    /// `in use` line too, so a name or line cut short in a narrow column is still reachable whole.
    private var tooltip: String {
        [row.name, row.items, row.line.text].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// A row's press (RM2, RM3): a click or Space does `tick`, Return does `show`. With a shared `focus` the arrow keys and the modal's close
/// can put focus on a row by its id.
private struct LookSmartCleanRowPress: ViewModifier {
    let focus: FocusState<String?>.Binding?
    let id: String
    let tick: () -> Void
    let show: () -> Void

    @ViewBuilder func body(content: Content) -> some View {
        if let focus {
            content.statsActivatable(cornerRadius: Theme.Radius.listRow, focus: focus, id: id, onReturn: show, action: tick)
        } else {
            content.statsActivatable(cornerRadius: Theme.Radius.listRow, onReturn: show, action: tick)
        }
    }
}

/// A row's `›` (RM3): muted, brighter while the row is hovered, a soft fill on its own hover. Its tooltip names what it does.
struct LookSmartCleanRowMore: View {
    let rowHovering: Bool
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Image(systemName: "chevron.right").font(.icon(.small)).foregroundStyle(hovering || rowHovering ? Theme.Look.ink : Theme.Look.ink3)
            .frame(width: LookSmartCleanTableLayout.chevronWidth, height: Theme.LookSize.smallControl)
            .background(hovering ? Theme.Look.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture(perform: action)
            .handCursor()
            .help(help)
            .accessibilityHidden(true)
    }
}
