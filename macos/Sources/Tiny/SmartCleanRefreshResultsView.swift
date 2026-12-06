import SwiftUI

// MARK: Entrance

/// SC-M05 (the mock's `enter`): the band rises, its figure counts up in 0.7 s easing out, the table follows, its rows 45 ms apart. Only
/// when the router says the state just arrived, which it never does with Reduce Motion (SC-M06) or in a scene.
enum SmartCleanRefreshEntrance {
    static let countTime = 0.7
    static let countCurve = Animation.timingCurve(0.33, 1, 0.68, 1, duration: countTime)
    static let tableDelay = 0.08
    static let firstRowDelay = 0.18
    static let rowStagger = 0.045

    static func rowDelay(_ index: Int) -> Double { firstRowDelay + rowStagger * Double(index) }
}

// MARK: Band

/// SC-U30, SC-U80: a band (Results' and Done's) is its lead (the tile, then its words: figure and label, or title and freed) and its
/// actions on one line; when the figure, the label, an open panel or a 1024 pt window leave no room, the actions drop to a second row,
/// right-aligned. Narrower still (a 1024 pt window with the sidebar at its widest and Review open) the tile goes, so the words keep their
/// width. A title never runs under a button; what still does not fit ends in `…`.
struct SmartCleanRefreshBand<Tile: View, Words: View, Actions: View>: View {
    var minHeight = SmartCleanRefreshBandLayout.minHeight
    /// Done's: a soft green light behind the tile (`SmartCleanRefreshBandGlow`).
    var lit = false
    @ViewBuilder var tile: Tile
    @ViewBuilder var words: Words
    @ViewBuilder var actions: Actions

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.s4) {
                lead
                Spacer(minLength: Theme.Space.s4)
                actions
            }
            VStack(alignment: .trailing, spacing: Theme.Space.s3) {
                lead.frame(maxWidth: .infinity, alignment: .leading)
                actions
            }
            VStack(alignment: .trailing, spacing: Theme.Space.s3) {
                words.frame(maxWidth: .infinity, alignment: .leading)
                actions
            }
        }
        .smartCleanRefreshBandFrame(minHeight: minHeight, lit: lit)
    }

    private var lead: some View {
        HStack(spacing: Theme.Space.s4) {
            tile
            words
        }
    }
}

extension View {
    /// A band's insets and card (the mock's `.band`): Results', the run's and Done's, Done's `lit`.
    func smartCleanRefreshBandFrame(minHeight: CGFloat = SmartCleanRefreshBandLayout.minHeight, lit: Bool = false) -> some View {
        padding(.horizontal, Theme.Space.s4).padding(.vertical, Theme.Space.s3)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            .background { if lit { SmartCleanRefreshBandGlow() } }
            .lookCard()
    }
}

/// The mock's `.band.dn`: a soft green light, 340 × 260, centred on the tile 50 pt in, under the band's words and inside its card.
private struct SmartCleanRefreshBandGlow: View {
    var body: some View {
        GeometryReader { geometry in
            EllipticalGradient(colors: [Theme.Look.ok.opacity(Self.opacity), .clear])
                .frame(width: Self.size.width, height: Self.size.height)
                .position(x: Self.centre, y: geometry.size.height / 2)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.group))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static let size = CGSize(width: 340, height: 260)
    private static let centre: CGFloat = 50
    private static let opacity = 0.14
}

/// The band's sizes and the tile's colours (the mock's `.band`, `.bico`); its buttons are `SmartCleanRefreshButton`.
enum SmartCleanRefreshBandLayout {
    static let minHeight: CGFloat = 95
    static let tile: CGFloat = 65
    static let tileRadius: CGFloat = 14
    static let glyph: CGFloat = 26
    static let tileTop = Color(hex: 0x2C63C0)
    static let tileBottom = Color(hex: 0x1A3F86)
    static let tileGlyph = Color(hex: 0xA9CDFC)
    /// Done's green tile (the mock's `.bico.ok`): larger, its edge lit in the success green.
    static let okTile: CGFloat = 69
    static let okTileRadius: CGFloat = 15
    static let okGlyph: CGFloat = 34
    static let okTileTop = Color(hex: 0x1E5A36)
    static let okTileBottom = Color(hex: 0x143D25)
    static let okTileGlyph = Color(hex: 0x5FD896)
    static let okTileEdge = 0.4
}

/// The band's icon tile: a deep blue square with its glyph (the mock's `.bico`), or Done's green one with a check (`.bico.ok`).
struct SmartCleanRefreshBandTile: View {
    let symbol: String
    var done = false

    private typealias Layout = SmartCleanRefreshBandLayout

    var body: some View {
        let side = done ? Layout.okTile : Layout.tile
        let glyph = done ? Layout.okGlyph : Layout.glyph
        let shape = RoundedRectangle(cornerRadius: done ? Layout.okTileRadius : Layout.tileRadius)
        Image(systemName: symbol).resizable().scaledToFit()
            .frame(width: glyph, height: glyph)
            .foregroundStyle(done ? Layout.okTileGlyph : Layout.tileGlyph)
            .frame(width: side, height: side)
            .background(LinearGradient(colors: done ? [Layout.okTileTop, Layout.okTileBottom] : [Layout.tileTop, Layout.tileBottom],
                                       startPoint: .top, endPoint: .bottom), in: shape)
            .overlay {
                if done { shape.strokeBorder(Theme.Look.ok.opacity(Layout.okTileEdge)) } else { shape.strokeBorder(SmartCleanRefreshButton.innerLight) }
            }
            .accessibilityHidden(true)
    }
}

/// One line under a band (the mock's `.note`): a warning in amber with its icon (the held line, a cause a run left), or a plain fact on
/// a quiet fill (Done's Trash and holds-space lines); its one action as a link at the end.
struct SmartCleanRefreshNoteLine: View {
    let text: String
    var warning = false
    var action: String?
    /// Why the action cannot run now; it is dimmed and says why.
    var blockedReason: String?
    var run: () -> Void = {}
    var quit: SmartCleanHeldQuitButton?

    private static let fill = 0.08
    private static let edge = 0.2
    private static let minHeight: CGFloat = 28

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        let canRun = blockedReason == nil
        HStack(spacing: Theme.Space.s2) {
            if warning { LookStateIcon(severity: .warning) }
            Text(text).font(.scaled(.body)).foregroundStyle(warning ? Theme.Look.chipInk : Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
            if let quit { quit }
            if let action {
                Text(action).font(.scaled(.body, weight: .semibold)).foregroundStyle(canRun ? Theme.Look.dataLight : Theme.Look.ink3)
                    .fixedSize()
                    .modifier(SmartCleanRefreshActivation(enabled: canRun, cornerRadius: Theme.Radius.small, action: run))
                    .help(blockedReason ?? "")
            }
        }
        .padding(.horizontal, Theme.Space.s3).padding(.vertical, Theme.Space.s1)
        .frame(minHeight: Self.minHeight)
        .background(warning ? Theme.Look.warning.opacity(Self.fill) : Theme.Look.sunk, in: shape)
        .overlay(shape.strokeBorder(warning ? Theme.Look.warning.opacity(Self.edge) : Theme.Look.hairline))
    }
}

// MARK: Table

/// The table's sizes (the mock's `.tbl`, `.hd`, `.row`, `.tf`): whole rows, no separators (DS42); the new look's gaps and insets.
enum SmartCleanRefreshTableLayout {
    static let rowHeight: CGFloat = 42
    static let headerHeight: CGFloat = 30
    static let footerHeight: CGFloat = 46
    /// The Items and Size columns' least widths; a wider figure (`248 MB of 1.86 GB`) widens its own row's column, as the mock's rows do.
    static let itemsWidth: CGFloat = 64
    static let sizeWidth: CGFloat = 66
    static let chevronWidth: CGFloat = 22
    /// How far a tick box takes clicks beyond its 15 pt square: the mock's 29 × 30 target.
    static let tickReach: CGFloat = 7
    /// SC-U33: below this width the Items column hides, so names keep their width.
    static let narrowWidth: CGFloat = 480
    /// SC-U80: below this width (Review open beside a 1024 pt window's page) a part-ticked figure shows its part alone, the rows lose
    /// their chevron and the sort control its `Sort by`, so names stay readable.
    static let compactWidth: CGFloat = 360
    static let lockedOpacity = 0.45
    /// SC-M04: a group's row flashes green once when the run is done with it (the mock's `rowpop`: up at 30 % of 0.9 s, then gone).
    static let flash = 0.12
    static let flashIn = 0.27
    static let flashOut = 0.63
}

/// What a table of `width` points leaves out so its names keep their width (SC-U33, SC-U80): the Items column below 480 pt; below 360 pt
/// also the `of y` of a part-ticked figure (it moves to the figure's help), the rows' chevron (a hint only) and the sort control's
/// `Sort by`.
struct SmartCleanRefreshTableFit: Equatable {
    let showsItems: Bool
    let compact: Bool

    static let wide = Self(width: nil)

    /// `nil`: not measured yet, drawn wide.
    init(width: CGFloat?) {
        showsItems = (width ?? .infinity) >= SmartCleanRefreshTableLayout.narrowWidth
        compact = (width ?? .infinity) < SmartCleanRefreshTableLayout.compactWidth
    }
}

/// The table while a run goes (SC-U60): each group's status where `Items` was, the ticks locked and the rows inert, the run's own footer;
/// once the run ended, the groups it emptied collapse out (SC-F62).
struct SmartCleanRefreshTableRun: Equatable {
    /// Per group with something in the run; a group with nothing in it keeps its item count.
    let statuses: [String: SmartCleanRefreshRun.Status]
    let footer: String
    var leaving: Set<String> = []
}

/// SC-U31, SC-F30: `Scan Results` (and Done's `Left to clean`): the title with `Sort by Size`, the column titles with tick-all, the rows,
/// then `N of M selected · <figure>` and `Review Selected…`. While a run goes it is the same table with each group's status
/// (`running`, SC-U60). The card hugs its rows and scrolls them when they outgrow the page.
struct SmartCleanRefreshTable: View {
    let title: String
    let results: SmartCleanRefreshResults
    let clean: CleanState
    var reviewing: String?
    let review: (String) -> Void
    /// A group's own page (B7), opened by its click in place of Review.
    var openPage: (AppState.Screen) -> Void = { _ in }
    var reviewSelected: () -> Void = {}
    /// Set while a run goes: statuses in place of the item counts, nothing to click.
    var running: SmartCleanRefreshTableRun?
    /// The rows rise one after another as the table appears (SC-M05).
    var enters = false
    @State private var sort = SmartCleanSort.size
    @State private var width: CGFloat?
    @State private var arrived = false

    static let groupTitle = "Group"
    static let itemsTitle = "Items"
    static let statusTitle = "Status"
    static let sizeTitle = "Size"
    static let reviewSelectedTitle = "Review Selected…"

    private typealias Layout = SmartCleanRefreshTableLayout

    var body: some View {
        let locked = running != nil || CleanReviewPanelModel.lockReason(clean) != nil
        let fit = SmartCleanRefreshTableFit(width: width)
        let rows = results.rows(sortedBy: running == nil ? sort : .size)
        VStack(spacing: 0) {
            titleRow(fit: fit)
            header(locked: locked, fit: fit)
            ViewThatFits(in: .vertical) {
                list(rows, locked: locked, fit: fit)
                ScrollView { list(rows, locked: locked, fit: fit) }
            }
            footer
        }
        .lookCard()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onAppear { arrived = true }
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }

    private func titleRow(fit: SmartCleanRefreshTableFit) -> some View {
        HStack(spacing: Theme.Space.s3) {
            Text(title).font(.scaled(.groupTitle, .title)).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if running == nil { sortMenu(fit: fit) }
        }
        .padding(.horizontal, Theme.Space.s4)
        .frame(height: LookTableLayout.titleHeight)
    }

    /// `Sort by Size` (Size, Name), `Size` alone in a compact table; not while a run goes, whose rows keep their places.
    private func sortMenu(fit: SmartCleanRefreshTableFit) -> some View {
        Menu {
            Picker("Sort by", selection: $sort) {
                ForEach(SmartCleanSort.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: Theme.Space.s2) {
                Text(fit.compact ? sort.rawValue : sort.title).font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.Look.ink)
                Image(systemName: "chevron.down").font(.icon(.small)).foregroundStyle(Theme.Look.ink3)
            }
            .padding(.leading, Theme.Space.s3).padding(.trailing, Theme.Space.s2)
            .frame(height: Theme.LookSize.control)
            .background(Theme.Look.field, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.Look.hairline))
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.control))
        }
        .moreMenuStyle()
        .help(sort.title)
        .accessibilityLabel("Sort \(title)").accessibilityValue(sort.rawValue)
    }

    private func header(locked: Bool, fit: SmartCleanRefreshTableFit) -> some View {
        HStack(spacing: LookTableLayout.columnGap) {
            SmartCleanRefreshTick(check: results.allCheck, label: "Select all groups", locked: locked || results.rows.isEmpty) {
                results.tickAll(in: clean)
            }
            Text(Self.groupTitle).frame(maxWidth: .infinity, alignment: .leading)
            if fit.showsItems { Text(running == nil ? Self.itemsTitle : Self.statusTitle).frame(minWidth: Layout.itemsWidth, alignment: .trailing) }
            Text(Self.sizeTitle).frame(minWidth: Layout.sizeWidth, alignment: .trailing)
            if !fit.compact { Color.clear.frame(width: Layout.chevronWidth, height: 0) }
        }
        .font(.scaled(.caption, weight: .medium)).lineLimit(1)
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Layout.headerHeight)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
        .padding(.horizontal, LookTableLayout.inset)
    }

    private func list(_ rows: [SmartCleanResultRow], locked: Bool, fit: SmartCleanRefreshTableFit) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                SmartCleanRefreshGroupRow(row: row, picked: running == nil && row.id == reviewing,
                                          review: { SmartCleanRefreshResults.perform(row.click, in: clean, openPage: openPage, openReview: review) },
                                          tick: { SmartCleanRefreshResults.perform(row.tickBox, in: clean, openReview: review) },
                                          locked: locked, fit: fit,
                                          run: running.map { SmartCleanRefreshGroupRow.Run(status: $0.statuses[row.id], leaving: $0.leaving.contains(row.id)) })
                    .keepsDetailPanelOpen()
                    .heroRising(enters && !arrived, after: SmartCleanRefreshEntrance.rowDelay(index), moves: enters, arrived: arrived)
            }
        }
        .padding(.horizontal, LookTableLayout.inset).padding(.vertical, Theme.Space.s1)
    }

    private var footer: some View {
        HStack(spacing: Theme.Space.s3) {
            Text(running?.footer ?? results.footer).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).monospacedDigit().lineLimit(1)
            Spacer(minLength: 0)
            if running == nil {
                LookButton(title: Self.reviewSelectedTitle, action: reviewSelected).fixedSize().disabled(!results.canReviewSelected)
                    .keepsDetailPanelOpen()
            }
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Layout.footerHeight)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
        .padding(.horizontal, LookTableLayout.inset)
    }
}

/// One group of the table (SC-U31): tick box, the group's icon, its name and one line (the caption, or amber `<size> in use by <app>`
/// with the warning icon), its items, its figure (`x of y`, `up to`) and a chevron as a hint. A click anywhere on it is `review`; only the tick
/// box is `tick`. An unticked row is not dimmed (HC26); the row whose Review is open is picked. While a run goes (`run`) it shows its
/// status, takes no click, flashes green once when done (SC-M04) and collapses when the run emptied it (SC-F62).
struct SmartCleanRefreshGroupRow: View {
    struct Run: Equatable {
        /// Nil for a group with nothing in the run: it keeps its item count.
        let status: SmartCleanRefreshRun.Status?
        let leaving: Bool
    }

    let row: SmartCleanResultRow
    var picked = false
    let review: () -> Void
    /// The tick box's click; nil draws no tick box.
    var tick: (() -> Void)?
    /// A scan or a clean runs: the tick box is dimmed and does nothing (RP12, SC-F41).
    var locked = false
    var fit = SmartCleanRefreshTableFit.wide
    var run: Run?
    @State private var hovering = false
    @State private var flashing = false
    @State private var gone = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playsEntryMotion) private var playsEntryMotion

    private typealias Layout = SmartCleanRefreshTableLayout

    var body: some View {
        HStack(spacing: LookTableLayout.columnGap) {
            if let tick { SmartCleanRefreshTick(check: row.check, label: "Include \(row.name)", locked: locked, action: tick) }
            Image(systemName: SmartCleanGroupSymbol.of(row.id)).font(.icon(.medium)).foregroundStyle(Theme.Look.ink2)
                .frame(width: Theme.LookSize.logo)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name).font(.scaled(.body, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                line
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if fit.showsItems {
                Group {
                    if let status = run?.status { SmartCleanRefreshStatusCell(status: status) } else {
                        Text(row.items).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).monospacedDigit().lineLimit(1)
                    }
                }
                .fixedSize().frame(minWidth: Layout.itemsWidth, alignment: .trailing)
            }
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                MarkedFigureText(row.value, mark: row.mark, quiet: Theme.Look.ink3, hangs: row.of == nil).font(.scaled(.label, .title)).numerals()
                if let of = row.of, !fit.compact { Text(of).font(.scaled(.label)).foregroundStyle(Theme.Look.ink3) }
            }
            .monospacedDigit().lineLimit(1).fixedSize()
            .frame(minWidth: Layout.sizeWidth, alignment: .trailing)
            .help(fit.compact ? row.of.map { "\(row.figure) \($0)" } ?? "" : "")
            if !fit.compact {
                Image(systemName: "chevron.right").font(.icon(.small)).foregroundStyle(hovering ? Theme.Look.ink : Theme.Look.ink3)
                    .frame(width: Layout.chevronWidth)
                    .opacity(run == nil ? 1 : 0)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Layout.rowHeight)
        .background {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
            if picked {
                shape.fill(LinearGradient(colors: [Theme.Look.pickRowLeading, Theme.Look.pickRowTrailing], startPoint: .leading, endPoint: .trailing))
            } else if hovering, run == nil {
                shape.fill(Theme.Look.hover)
            }
            shape.fill(Theme.Look.ok.opacity(flashing ? Layout.flash : 0))
        }
        .onHover { hovering = $0 }
        .modifier(SmartCleanRefreshActivation(enabled: run == nil, cornerRadius: Theme.Radius.row, action: review))
        .accessibilityElement(children: .contain)
        .accessibilityLabel([row.name, run?.status?.text ?? row.line.text, row.of.map { "\(row.figureSpoken) \($0)" } ?? row.figureSpoken].joined(separator: ", "))
        .accessibilityHint(run == nil ? row.clickHint : "")
        .accessibilityAddTraits(picked ? .isSelected : [])
        // SC-F62: a group the run emptied collapses out; SC-M04: a group the run is done with flashes green once.
        .frame(height: gone ? 0 : Layout.rowHeight, alignment: .top).opacity(gone ? 0 : 1).clipped()
        .onChange(of: run?.status == .done) { _, done in
            guard done, playsEntryMotion, !reduceMotion else { return }
            withAnimation(.easeOut(duration: Layout.flashIn)) { flashing = true } completion: {
                withAnimation(.easeIn(duration: Layout.flashOut)) { flashing = false }
            }
        }
        .onChange(of: run?.leaving == true, initial: true) { _, leaving in
            guard leaving, !gone else { return }
            // Reduce Motion: the row is gone at once, no collapse.
            withAnimation(reduceMotion ? nil : Theme.Motion.ease(SmartCleanRefreshRunEnd.collapseTime).delay(SmartCleanRefreshRunEnd.collapseDelay)) { gone = true }
        }
    }

    @ViewBuilder private var line: some View {
        switch row.line {
        case .caption(let text):
            Text(text).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail)
        case .inUse(let text):
            HStack(spacing: Theme.Space.s1) {
                LookStateIcon(severity: .warning)
                Text(text).font(.scaled(.caption)).foregroundStyle(Theme.Look.chipInk).lineLimit(1).truncationMode(.tail)
            }
        }
    }
}

/// A group's status while a run goes (SC-U60): a grey ring and `Waiting`, the system spinner and `2 of 5`, a green check and `Done`.
struct SmartCleanRefreshStatusCell: View {
    let status: SmartCleanRefreshRun.Status

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            SmartCleanRefreshStatusMark(status: status.mark)
            Text(status.text).font(.scaled(.body)).monospacedDigit().lineLimit(1)
                .foregroundStyle(status == .waiting ? Theme.Look.ink3 : Theme.Look.ink2)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A row's or the header's tick box (`LookTickBox`), taking clicks a little beyond its square; dimmed and inert while ticks are locked.
/// The page (`LookSmartCleanTable`) draws it too.
struct SmartCleanRefreshTick: View {
    let check: ListCheck
    let label: String
    let locked: Bool
    let action: () -> Void

    var body: some View {
        // Mock match, 2026-11-22; mock diff S11: the page draws the mock's pick circle.
        SmartCleanRefreshTickFace(mark: check.tickMark)
            .opacity(locked ? SmartCleanRefreshTableLayout.lockedOpacity : 1)
            .padding(SmartCleanRefreshTableLayout.tickReach)
            .contentShape(Rectangle())
            .statsActivatable(cornerRadius: Theme.Radius.small) { if !locked { action() } }
            .padding(-SmartCleanRefreshTableLayout.tickReach)
            .help(locked ? CleanReviewPanelModel.lockedReason : "")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(check.spoken)
            .accessibilityHint(locked ? CleanReviewPanelModel.lockedReason : "")
    }
}

extension ListCheck {
    var tickMark: SmartCleanCard.Mark {
        switch self {
        case .on: .on
        case .off: .off
        case .mixed: .mixed
        }
    }

    var spoken: String {
        switch self {
        case .on: "ticked"
        case .off: "not ticked"
        case .mixed: "partly ticked"
        }
    }
}

/// The pick circle with the neutral fill (near-white on dark, near-black on light), not the data blue: a tick is a choice, not a reading.
struct SmartCleanRefreshTickFace: View {
    let mark: SmartCleanCard.Mark

    var body: some View {
        ZStack {
            if mark == .off {
                Circle().strokeBorder(Theme.Look.pickCircleEdge, lineWidth: LookTickBox.edge)
            } else {
                Circle().fill(Theme.accentFill)
                Image(systemName: mark == .on ? "checkmark" : "minus").font(.icon(.micro, .title)).foregroundStyle(Theme.accentInk)
            }
        }
        .frame(width: Theme.LookSize.pickCircle, height: Theme.LookSize.pickCircle)
        .accessibilityHidden(true)
    }
}
