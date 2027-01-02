import AppKit
import SwiftUI
import TinyEngine

// The board's Startup disk sheet (spec 2026-12-13-widget-board, D31, D102, D103; DESIGN.md "Board › Interaction recipes"), drawn over
// the dimmed board. `BoardDiskSheet` (logic) says what it shows; this file draws it.
//
// Public API
//   BoardSheetMotion                       how a board sheet enters and leaves (D74)
//   BoardSheetFrame(close:content:)        a board sheet: the dimmed board, 85% of the window's height, the grab handle; Esc closes
//   BoardDiskSheetView(sheet:...)          the sheet's header, summary, crumb, filter/sort and list, from one `BoardDiskSheet`
//   BoardDiskSheetHost(state:)             the sheet on the window's live state: opening it measures nothing (AC11)

/// How a board sheet enters and leaves (DESIGN.md "Motion"; spec D74): it enters as a panel does, the dimmed board fading in while the
/// card fades in and rises `Motion.distance`, within `slow`; it leaves as one crossfade within `base`. Reduced motion keeps only the
/// fades (`base`), and a scene render shows the settled sheet from the first frame (`playsEntryMotion`).
enum BoardSheetMotion {
    static func entry(reduceMotion: Bool) -> Animation { Theme.Motion.panel(reduceMotion: reduceMotion) }
    static let exit = Theme.Motion.base
    /// A sheet that leaves fades out whole; one that enters draws its own entry, scrim and card apart (`BoardSheetFrame`).
    static var transition: AnyTransition { .asymmetric(insertion: .identity, removal: .opacity) }
}

/// A sheet over the board: the board dimmed behind it, a 760 pt card rising from the bottom edge with a grab handle, 85% of the
/// window's height. A click on the dimmed board closes it, as Esc does (the sheet's close button holds the key).
struct BoardSheetFrame<Content: View>: View {
    let close: () -> Void
    /// The sheet is as tall as its content, up to the sheets' share of the window (the Result sheet, widget-board D75); otherwise it
    /// always takes that share, as a list's sheet does.
    var hugsContent = false
    @ViewBuilder let content: () -> Content
    @State private var shown = false
    @State private var lines = CountedLines()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playsEntryMotion) private var playsEntryMotion
    @Environment(\.lookMaterial) private var material

    var body: some View {
        // On Liquid Glass a sheet floats clear of the window's foot, round on every corner (D336).
        let floats = material == .glass
        let foot = floats ? Theme.Look.Board.stripRadius : 0
        let settled = shown || !playsEntryMotion
        GeometryReader { geometry in
            let shape = UnevenRoundedRectangle(topLeadingRadius: Theme.Look.Board.stripRadius, bottomLeadingRadius: foot,
                                               bottomTrailingRadius: foot, topTrailingRadius: Theme.Look.Board.stripRadius)
            ZStack(alignment: .bottom) {
                Theme.Look.Board.sheetScrim
                    .opacity(settled ? 1 : 0)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: close)
                    // The window's top edge still drags the window; a click there does not close the sheet.
                    .overlay(alignment: .top) { LookWindowDragArea().frame(height: BoardLayout.topBar) }
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    Capsule().fill(Theme.Look.Board.grabHandle)
                        .frame(width: BoardLayout.handleWidth, height: BoardLayout.handleHeight)
                        .padding(.top, BoardLayout.handleTop)
                        .accessibilityHidden(true)
                    content()
                }
                .frame(width: min(BoardLayout.sheetWidth, geometry.size.width - 2 * BoardLayout.sheetInset),
                       height: hugsContent ? nil : geometry.size.height * BoardLayout.sheetHeightShare, alignment: .top)
                .modifier(BoardSheetSurface(shape: shape))
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .opacity(settled ? 1 : 0)
                .offset(y: settled ? 0 : BoardLayout.sheetRise(reduceMotion: reduceMotion))
                // A flexible frame would take its whole room: the gap above a hugging sheet keeps it to its share and lets it be shorter.
                .padding(.top, hugsContent ? geometry.size.height * (1 - BoardLayout.sheetHeightShare) : 0)
                .padding(.bottom, floats ? Theme.Space.s2 : 0)
            }
        }
        .environment(\.colorScheme, .dark)
        .environment(\.countedLines, lines)
        .onAppear { withAnimation(BoardSheetMotion.entry(reduceMotion: reduceMotion)) { shown = true } }
    }
}

/// A board sheet's own surface: the sheet's fill with its rim and the shadow cast upward, or the system's glass, which draws its own edge
/// and shadow (D336). The look changes only what is behind and over the content, never its place in the view tree: a sheet stays open under
/// Settings, and a new identity there would lose its scroll and its opened rows (D282).
private struct BoardSheetSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.lookMaterial) private var material

    func body(content: Content) -> some View {
        content
            .clipShape(shape)
            .background {
                if material == .glass {
                    Color.clear.lookSurface(.board(.sheet), in: shape)
                } else {
                    shape.fill(Theme.Look.Board.sheetFill)
                        .background(.ultraThinMaterial, in: shape)
                        .shadow(color: Theme.Look.Board.sheetShadow, radius: Theme.Look.Board.sheetShadowRadius, y: Theme.Look.Board.sheetShadowY)
                }
            }
            .overlay { if material != .glass { shape.strokeBorder(Theme.Look.Board.sheetRim, lineWidth: 1).allowsHitTesting(false) } }
    }
}

/// The Startup disk sheet (D31): the disk's name and how old its measurement is, Find Large Files, the measure button and Close; the
/// summary (free of the whole, the bar, the last day's change, the days to full, Smart Clean's found figure with Review); then the
/// crumb and the list of the level shown. A row's hover lights its part of the bar, and the bar's hover lights its row.
struct BoardDiskSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        var measure: () -> Void = {}
        var stop: () -> Void = {}
        var findLargeFiles: () -> Void = {}
        var review: () -> Void = {}
        var open: (BoardDiskSheet.Level) -> Void = { _ in }
        /// Back to the sheet `steps` back in the trail (D154).
        var trailBack: (Int) -> Void = { _ in }
        var grantAccess: () -> Void = {}
        var dismissNotice: () -> Void = {}
        var chooseFolder: () -> Void = {}
        var cleanInside: (String) -> Void = { _ in }
        var findLargeFilesHere: (String) -> Void = { _ in }
        var openTool: (BoardDiskSheet.Tool) -> Void = { _ in }
        var uninstall: (BoardUninstallAsk) -> Void = { _ in }
        var list: (BoardDiskSheet.List) -> Void = { _ in }
        var span: (DiskGrowthSpan) -> Void = { _ in }
        /// A changed row's Review: the tool that can clean it, which starts nothing.
        var reviewChange: (DiskGrowth.Tool) -> Void = { _ in }
    }

    let sheet: BoardDiskSheet
    /// The sheets this one was opened from (D154): its crumb names them first.
    var trail: [BoardCrumbStep] = []
    /// What holds the measure or scan button (another scan or a write); nil when it can act.
    var measureHeld: String?
    /// What holds Choose Folder… (a write elsewhere); nil when it can act.
    var chooseFolderHeld: String?
    /// A Measure Again that failed over an earlier result: the result stays, this line says why (WF13).
    var notice: String?
    var sort: Binding<BoardDiskSheet.Sort> = .constant(.largest)
    var searching: Binding<Bool> = .constant(false)
    var query: Binding<String> = .constant("")
    var actions = Actions()
    /// A scene's row drawn as under the pointer (its path); the running app never sets it.
    var pointed: String?
    @State private var lit: String?
    @FocusState private var focusedRow: String?
    @Environment(\.boardHold) private var hold

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let notice { noticeLine(notice) }
            if let rescan = sheet.rescan { BoardToolRescan(rescan: rescan) }
            // The summary scrolls away with the list, on the shared scroll of a list of rows (`LookTable.swift`). A body with no rows has
            // nothing to scroll: its words stand in the middle of the room under the summary.
            if centred {
                VStack(alignment: .leading, spacing: 0) {
                    aboveList
                    BoardSheetCentred { content }
                }
                .padding(.horizontal, BoardLayout.sheetInset)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    aboveList
                    // One view to fade: the rows are new ones after a level change, so each alone would never see it.
                    VStack(alignment: .leading, spacing: 0) { content }.boardLevelFade(sheet.level)
                }
                .padding(.horizontal, BoardLayout.sheetInset)
                .padding(.bottom, BoardLayout.sheetInset)
                .lookTableScroll(rows: rowCount, barInInset: true)
                .boardKept(sheet.rescan != nil)
            }
        }
        // A row left by a click (a level opened) never gets its hover's end: its part goes dark with the list it was in.
        .onChange(of: sheet.level) {
            lit = nil
            focusedRow = nil
        }
        .onChange(of: focusedRow) { _, id in
            if case .rows(let rows) = sheet.body {
                QuickLookPanel.shared.follow(id.flatMap { target in (rows + sheet.shrank).first { $0.id == target }?.reveal })
            } else {
                QuickLookPanel.shared.follow(nil)
            }
        }
    }

    /// The summary, the crumb and the filter line, over the list or the words in its place.
    @ViewBuilder private var aboveList: some View {
        if sheet.showsDiskSummary {
            summary
        } else if let folderSummary = sheet.folderSummary {
            folderSummaryCard(folderSummary)
        }
        // The one crumb line, under the summary (D158): where the person came from and the level shown, never the title alone.
        if !crumbSteps.isEmpty {
            BoardSheetCrumb(steps: crumbSteps, back: back)
                .padding(.top, sheet.showsDiskSummary || sheet.folderSummary != nil ? Theme.Space.s3 : 0)
                .padding(.bottom, Theme.Space.s2)
        } else if sheet.showsDiskSummary {
            // The summary's gap to the list, where the crumb would stand.
            Color.clear.frame(height: Theme.Space.s3).accessibilityHidden(true)
        }
        if let list = sheet.list { lists(list).padding(.bottom, Theme.Space.s2) }
        if let line = sheet.toolLine {
            BoardDiskToolLine(line: line, open: actions.openTool).padding(.bottom, Theme.Space.s2)
        }
        if showsToolbar {
            toolbar.padding(.bottom, Theme.Space.s2)
        }
    }

    /// Never measured, measuring, failed or an empty folder. With the filter line shown the list keeps its scroll, so a filter that
    /// matches nothing does not rebuild the field being typed in.
    private var centred: Bool {
        switch sheet.body {
        case .intro, .measuring, .failed, .empty: !showsToolbar
        case .rows, .noMatch: false
        }
    }

    private var rowCount: Int {
        if case .rows(let rows) = sheet.body { rows.count + sheet.shrank.count } else { 0 }
    }

    private var showsToolbar: Bool {
        searching.wrappedValue || !query.wrappedValue.isEmpty || sheet.offersSort
    }

    /// `Space Used | What Changed` (D345), and across from it the measurement What Changed is set against. The pills are the app's neutral
    /// ones, as in the approved picture: blue here would read as the sheet's action.
    private func lists(_ list: BoardDiskSheet.List) -> some View {
        HStack(spacing: Theme.Space.s3) {
            LookSegmented(items: BoardDiskSheet.List.allCases.map { LookSegmented<BoardDiskSheet.List>.Item(id: $0, title: $0.title) },
                          picked: list, label: "List", compact: true, pick: actions.list)
                .fixedSize()
            Spacer(minLength: 0)
            if !sheet.spans.isEmpty {
                LookSegmented(items: sheet.spans.map { LookSegmented<DiskGrowthSpan>.Item(id: $0.id, title: $0.title) },
                              picked: sheet.span, label: "Compared over", compact: true, pick: actions.span)
                    .fixedSize()
            } else if let over = sheet.over {
                Text(over).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
            }
        }
    }

    // MARK: Header

    private var header: some View {
        // No symbol beside a sheet's title (D157).
        BoardSheetHeading(title: sheet.title, titleMayCut: true) {
            // A held Measure's reason follows the status (D152): it wraps, never cuts.
            Text(WaitingCopy.caption(sheet.status, queued: hold?.queued == true)).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
        } buttons: {
            BoardSheetButton(title: "Find Large Files", action: actions.findLargeFiles)
            switch sheet.measure {
            case .stop:
                BoardSheetButton(title: sheet.measure.title, action: actions.stop)
                    .help(sheet.showsDiskSummary ? "Stop measuring. Nothing partial is kept" : "Stop scanning")
            case .measure, .again, .scanAgain:
                BoardScanAgainButton(title: sheet.measure.title, held: measureHeld, help: measureHelp, shortcut: false, scan: actions.measure)
            }
            LookMenuButton(items: headerMenu, label: "More", boxed: true, height: BoardLayout.sheetButton).help("More")
            BoardSheetButton(symbol: "xmark", label: "Close", action: actions.close)
                .keyboardShortcut(.cancelAction)
                .help("Close")
        }
    }

    private var measureHelp: String {
        switch sheet.measure {
        case .again: "Measure the disk again"
        case .scanAgain: "Scan this folder again"
        case .measure, .stop: "See what holds the space in use"
        }
    }

    /// D102: `Choose Folder…` and `Search Folders` in the header's `⋯`.
    private var headerMenu: [LookMenuItem] {
        [LookMenuItem(title: "Choose Folder…", enabled: chooseFolderHeld == nil, action: actions.chooseFolder),
         LookMenuItem(title: "Search Folders", checked: searching.wrappedValue) {
             let next = !searching.wrappedValue
             searching.wrappedValue = next
             if !next { query.wrappedValue = "" }
         }]
    }

    /// Filter field (when Search Folders is active) and Sort menu (on group items and folder entries, D31, D102).
    private var toolbar: some View {
        HStack(spacing: Theme.Space.s3) {
            if searching.wrappedValue || !query.wrappedValue.isEmpty {
                LookFilterField(text: query, prompt: "Filter folders")
            }
            Spacer(minLength: 0)
            if sheet.offersSort {
                LookMenuButton(items: BoardDiskSheet.Sort.allCases.map { choice in
                    LookMenuItem(title: choice.title, checked: sort.wrappedValue == choice) { sort.wrappedValue = choice }
                }, label: "Sort", title: "Sort: \(sort.wrappedValue.title)")
            }
        }
    }

    private func noticeLine(_ text: String) -> some View {
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                .accessibilityHidden(true)
            Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s2)
            BoardSheetButton(symbol: "xmark", label: "Dismiss", size: BoardLayout.rowButton, action: actions.dismissNotice)
                .help("Dismiss")
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.bottom, Theme.Space.s3)
    }

    // MARK: Summary

    private var summary: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                if sheet.free == nil, LoadingShapes.replaces(sheet.missing) {
                    LoadingFigure(step: .title, width: BoardLayout.Loading.tallFigure)
                        .accessibilityElement(children: .ignore).accessibilityLabel(LookRegionStatus.collecting)
                } else {
                    Text(sheet.free ?? sheet.missing).font(Theme.number(.title)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                }
                if let total = sheet.total {
                    Text(total).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            if !sheet.parts.isEmpty { bar }
            if sheet.change != nil || sheet.fullIn != nil {
                HStack(spacing: Theme.Space.s3) {
                    if let change = sheet.change { Text(change).foregroundStyle(sheet.changeLeads ? Theme.Look.Board.value : Theme.Look.Board.caption) }
                    Spacer(minLength: 0)
                    if let fullIn = sheet.fullIn { Text(fullIn) }
                }
                .font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
            }
            if let smartClean = sheet.smartClean {
                HStack(spacing: Theme.Space.s2) {
                    Circle().fill(Theme.Look.Board.cleanable).frame(width: BoardLayout.captionDot, height: BoardLayout.captionDot)
                        .accessibilityHidden(true)
                    Text(smartClean).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                    Spacer(minLength: Theme.Space.s2)
                    Button(action: actions.review) {
                        Text("Review").font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.actionInk)
                    }
                    .buttonStyle(.handPlain)
                    .accessibilityLabel("Review Smart Clean")
                }
            }
        }
        // The rows' inset at the sides, so the figure, the bar and Review start and end where the rows' swatches and sizes do.
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, BoardLayout.sheetCard)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
    }

    private func folderSummaryCard(_ folderSummary: BoardDiskSheet.FolderSummary) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(folderSummary.size).font(Theme.number(.title)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                Text(folderSummary.label).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
                    .truncationMode(.middle).mayCutOff()
            }
            .accessibilityElement(children: .combine)
            if !folderSummary.parts.isEmpty { bar(for: folderSummary.parts) }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, BoardLayout.sheetCard)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
    }

    private var bar: some View { bar(for: sheet.parts) }

    private func bar(for parts: [BoardDiskSheet.Part]) -> some View {
        let whole = Double(parts.reduce(UInt64(0)) { $0 + $1.bytes })
        return LookStackedBar(segments: parts.map { part in
            LookStackedBar.Segment(name: part.name, value: part.size, share: whole > 0 ? Double(part.bytes) / whole : 0,
                                   color: Self.color(part.fill), hatched: part.fill == .hatched)
        }, lit: $lit, gap: BoardLayout.sheetBarGap)
        .frame(height: BoardLayout.sheetBar)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Look.Board.barRadius))
    }

    static func color(_ fill: BoardDiskSheet.Part.Fill) -> Color {
        switch fill {
        case .shade(let rank): Theme.Look.Board.diskShades[min(max(rank, 0), Theme.Look.Board.diskShades.count - 1)]
        case .group(let group): color(group)
        case .hatched: Theme.Look.Board.hatch
        case .free: Theme.Look.Board.free
        }
    }

    private static func color(_ group: FfiDiskGroup) -> Color {
        switch group {
        case .applications: Theme.Look.Board.diskApplications
        case .documents: Theme.Look.Board.diskDocuments
        case .developer: Theme.Look.Board.diskDeveloper
        case .iCloudDrive: Theme.Look.Board.diskICloud
        case .otherUsers: Theme.Look.Board.diskOtherUsers
        case .macOs: Theme.Look.Board.diskMacOS
        case .systemData: Theme.Look.Board.diskSystemData
        }
    }

    // MARK: Crumb and list

    /// The sheets it came from, then, below the disk's level, the disk and the level shown. Nothing at the disk's level with no trail:
    /// it would only repeat the title (D158).
    private var crumbSteps: [BoardSheetCrumb.Step] {
        var steps = BoardSheetCrumb.trail(trail, back: actions.trailBack)
        for (name, level) in sheet.crumbs {
            let current = level == sheet.level
            steps.append(BoardSheetCrumb.Step(id: steps.count, name: name, open: current ? nil : { actions.open(level) }))
        }
        return steps
    }

    /// One step back: up one crumb level first, then the sheet it came from (D102, D158).
    private func back() {
        if sheet.crumbs.count >= 2 {
            actions.open(sheet.crumbs[sheet.crumbs.count - 2].level)
        } else if sheet.level != .disk {
            actions.open(.disk)
        } else {
            actions.trailBack(1)
        }
    }

    private func moveFocus(_ step: Int, in rows: [BoardDiskSheet.Row]) -> KeyPress.Result {
        let focusable = rows.filter { $0.opens != nil || $0.reveal != nil }.map(\.id)
        guard !focusable.isEmpty else { return .ignored }
        let index = focusedRow.flatMap(focusable.firstIndex(of:)).map { $0 + step } ?? (step > 0 ? 0 : focusable.count - 1)
        focusedRow = focusable[min(max(index, 0), focusable.count - 1)]
        return .handled
    }

    private func block(_ rows: [BoardDiskSheet.Row]) -> some View {
        BoardRows(rows) { row in
            BoardDiskRowView(row: row, leadsWithMark: sheet.leadsWithMarks, roomy: sheet.level == .disk && sheet.list != .changed, lit: $lit, focus: $focusedRow,
                             pointed: pointed != nil && row.reveal == pointed, open: { actions.open($0) }, cleanInside: actions.cleanInside,
                             findLargeFilesHere: actions.findLargeFilesHere, uninstall: actions.uninstall, review: actions.reviewChange)
        }
    }

    @ViewBuilder private var content: some View {
        switch sheet.body {
        case .rows(let rows):
            VStack(spacing: 0) {
                block(rows)
                if !sheet.shrank.isEmpty {
                    Text("Shrank").font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).accessibilityAddTraits(.isHeader)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, BoardLayout.sheetRowInset)
                        .padding(.top, rows.isEmpty ? 0 : Theme.Space.s3).padding(.bottom, Theme.Space.s1)
                    block(sheet.shrank)
                }
            }
            .onKeyPress(.downArrow) { moveFocus(1, in: rows + sheet.shrank) }
            .onKeyPress(.upArrow) { moveFocus(-1, in: rows + sheet.shrank) }
            if let footnote = sheet.footnote {
                Text(footnote).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Theme.Space.s3)
            }
            if let action = sheet.action, action == .measureAgain, let hold, hold.waits {
                BoardHeldScanButton(hold: hold).padding(.top, Theme.Space.s3)
            } else if let action = sheet.action {
                BoardActionButton(title: action.title) {
                    switch action {
                    case .grantAccess: actions.grantAccess()
                    case .measureAgain: actions.measure()
                    }
                }
                .disabled(action == .measureAgain && measureHeld != nil)
                .padding(.top, Theme.Space.s3)
            }
        case .intro(let title, let text):
            VStack(spacing: Theme.Space.s3) {
                Text(title).font(.scaled(.heading, .title)).foregroundStyle(Theme.Look.Board.value)
                Text(text).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                BoardActionButton(title: BoardDiskSheet.Measure.measure.title, action: actions.measure)
                    .disabled(measureHeld != nil).help(measureHeld ?? "See what holds the space in use")
                    .padding(.top, Theme.Space.s1)
            }
            .frame(maxWidth: LookMessageCard<EmptyView>.textWidth)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Space.s6)
        case .measuring(let words, let share):
            // D153: the walk's words and count, then its white bar where core knows the volume's count; a small spinner beside the words
            // where it does not, never a bar the code cannot fill.
            VStack(spacing: Theme.Space.s2) {
                HStack(spacing: Theme.Space.s2) {
                    if share == nil { ProgressView().progressViewStyle(.circular).controlSize(.small) }
                    Text(words).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label).lineLimit(1).mayCutOff()
                }
                if let share { BoardBar(share: share).frame(width: BoardLayout.sheetScanBar) }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Space.s6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(words)
        case .failed(let detail):
            VStack(spacing: Theme.Space.s2) {
                Text(sheet.showsDiskSummary ? "The measurement couldn’t finish" : "The scan couldn’t finish")
                    .font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value)
                Text(detail).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: LookMessageCard<EmptyView>.textWidth)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Space.s6)
        case .empty(let detail):
            Text(detail).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: LookMessageCard<EmptyView>.textWidth)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Space.s6)
        case .noMatch(let text):
            VStack(spacing: Theme.Space.s3) {
                Text("No matches for “\(text)”").font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label)
                    .lineLimit(1).truncationMode(.middle).mayCutOff()
                BoardSheetButton(title: "Clear Filter") { query.wrappedValue = "" }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Space.s6)
        }
    }
}

/// The way on from a group (D300): what to do about it, over one quiet line, then the tools' buttons on the action blue's tint. With no
/// tool, one sentence on a row's fill.
private struct BoardDiskToolLine: View {
    let line: BoardDiskSheet.ToolLine
    let open: (BoardDiskSheet.Tool) -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius)
        let plain = line.tools.isEmpty
        HStack(spacing: Theme.Space.s2) {
            VStack(alignment: .leading, spacing: BoardLayout.sheetRowLine) {
                Text(line.title).font(.scaled(.body, plain ? .text : .value))
                    .foregroundStyle(plain ? Theme.Look.Board.caption : Theme.Look.Board.value)
                if let detail = line.detail { Text(detail).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Spacer(minLength: Theme.Space.s2)
            ForEach(line.tools, id: \.self) { tool in
                BoardSheetButton(title: tool.title) { open(tool) }
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, Theme.Space.s2)
        .frame(minHeight: BoardLayout.sheetRow)
        .background(plain ? Theme.Look.Board.row : Theme.Look.Board.toolLine, in: shape)
        .overlay { if !plain { shape.strokeBorder(Theme.Look.Board.toolLineRim, lineWidth: 1) } }
        .accessibilityElement(children: .contain)
    }
}

/// What an item of the disk is, on the gray tile macOS 27's Storage gives a group (D331): the corner of an app's icon, a large white
/// symbol, no shade at the foot. The app's coloured tiles are `LookCategoryTile`.
private struct BoardItemTile: View {
    let symbol: String

    var body: some View {
        let side = BoardLayout.sheetRowMark
        let shape = IconTileRim.tile(art: side, grownBy: 0)
        Image(systemName: symbol).font(.icon(.small)).foregroundStyle(Theme.Look.onFill)
            .frame(width: side, height: side)
            .background(LinearGradient(colors: Theme.Look.Board.itemTile, startPoint: .top, endPoint: .bottom), in: shape)
            .overlay { shape.strokeBorder(Theme.Look.Board.itemTileRim, lineWidth: IconArtwork.rim) }
    }
}

/// One row of the sheet's list (render "Sift — Startup Disk Sheet"): the swatch of its bar part and its symbol, or an
/// item's tile (D293), the name and its detail on one line, Quick Look, Show in Finder and `⋯` on hover or keyboard focus, the size, and
/// `›` on a row that opens a level.
private struct BoardDiskRowView: View {
    let row: BoardDiskSheet.Row
    /// The level's rows lead with a tile and draw no swatch (`BoardDiskSheet.leadsWithMarks`).
    let leadsWithMark: Bool
    /// One of the disk's own groups, a list that never grows (D330).
    let roomy: Bool
    @Binding var lit: String?
    var focus: FocusState<String?>.Binding
    let pointed: Bool
    let open: (BoardDiskSheet.Level) -> Void
    let cleanInside: (String) -> Void
    let findLargeFilesHere: (String) -> Void
    let uninstall: (BoardUninstallAsk) -> Void
    let review: (DiskGrowth.Tool) -> Void
    @State private var hovering = false
    /// The row that opens a level or reveals an item has the keyboard's focus tint (`statsActivatable`): hover controls show then too
    /// (DESIGN.md, Board: a control that appears on hover also appears on keyboard focus).
    @State private var focused = false
    @State private var menuOpen = false

    private var showsActions: Bool { hovering || focused || menuOpen || pointed }

    var body: some View {
        let lights = hovering || menuOpen || pointed || (row.part != nil && lit == row.part)
        HStack(spacing: BoardLayout.sheetRowSpace) {
            interactiveLabel
            if let reveal = row.reveal, showsActions {
                HStack(spacing: Theme.Space.s1) {
                    BoardFilePeek(quickLook: { quickLook(reveal) }) { Finder.existing(reveal).map(Finder.reveal) }
                        .accessibilityHidden(true)
                    LookMenuButton(items: menuItems(for: reveal), label: "More actions", boxed: true, height: BoardLayout.rowButton, icon: .micro,
                                   opened: { menuOpen = $0 })
                        .help("More actions")
                    if let app = row.uninstall {
                        // As on the Applications sheet: an app that cannot be uninstalled has the reason in the button's place.
                        if let held = app.held {
                            Text(verbatim: held).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).mayCutOff().help(held)
                                .accessibilityHidden(true)
                        } else {
                            BoardRowButton(title: Self.uninstallTitle, ink: Theme.Look.Board.danger) { uninstall(app.ask) }
                                .help(AppsTableCopy.review(app.ask.name))
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
            if let size = row.size {
                Text(size).font(.scaled(roomy ? .label : .body, .value)).numerals().lineLimit(1).fixedSize()
                    .foregroundStyle(row.quietSize ? Theme.Look.Board.caption : Theme.Look.Board.value)
            }
            if let change = row.change {
                changeColumns(change)
            } else {
                Image(systemName: "chevron.right").font(.icon(.small)).foregroundStyle(Theme.Look.Board.caption)
                    .opacity(row.opens == nil ? 0 : 1).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: roomy ? BoardLayout.sheetGroupRow : BoardLayout.sheetRow)
        .boardRowFace(lights ? Theme.Look.Board.rowHover : Theme.Look.Board.row)
        .contentShape(Rectangle())
        // The whole lit row opens its level: its size, `›` and edges too. The name and the hover buttons take their own clicks first.
        .onTapGesture { if let level = row.opens, !StatsClick.isSecond { open(level) } }
        .handCursor(row.opens != nil)
        .onHover { inside in
            hovering = inside
            if let part = row.part { lit = inside ? part : (lit == part ? nil : lit) }
        }
        .contextMenu {
            if let path = row.reveal {
                Button("Open in Finder") { openInFinder(path) }
                Button("Quick Look") { quickLook(path) }
                Button(Self.showInFinder) { Finder.existing(path).map(Finder.reveal) }
                Button("Copy Path") { Finder.copy(path) }
                if let folder = row.folderActions {
                    Divider()
                    Button(Self.cleanInsideTitle) { cleanInside(folder.path) }.disabled(!folder.canCleanInside)
                    Button(FolderScopeCopy.findLargeFilesHere) { findLargeFilesHere(folder.path) }.disabled(!folder.canFindLargeFiles)
                }
                if let app = row.uninstall, app.held == nil {
                    Divider()
                    Button(Self.uninstallTitle) { uninstall(app.ask) }
                }
            }
        }
    }

    /// What Changed's columns: the bar, the change, the size now and Review, each in one place down the list. The label says them.
    @ViewBuilder private func changeColumns(_ change: BoardDiskSheet.Row.Change) -> some View {
        let ink = change.grew ? Theme.Look.Board.value : Theme.Look.Board.cleanable
        Capsule().fill(ink).frame(width: max(BoardLayout.bar, BoardLayout.sheetChangeBar * change.share), height: BoardLayout.bar)
            .frame(width: BoardLayout.sheetChangeBar, alignment: .leading)
            .accessibilityHidden(true)
        Text(change.text).font(.scaled(.body, .value)).numerals().foregroundStyle(ink).lineLimit(1)
            .frame(width: BoardLayout.sheetChangeColumn, alignment: .trailing)
            .accessibilityHidden(true)
        Text(change.now ?? "").font(.scaled(.body)).numerals().foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
            .frame(width: BoardLayout.sheetChangeColumn, alignment: .trailing)
            .accessibilityHidden(true)
        Group {
            if let tool = change.tool {
                BoardRowButton(title: "Review") { review(tool) }.accessibilityLabel("Review \(row.name)")
            } else {
                Color.clear.frame(height: 0).accessibilityHidden(true)
            }
        }
        .frame(width: BoardLayout.sheetReviewColumn, alignment: .trailing)
    }

    @ViewBuilder private var interactiveLabel: some View {
        let label = HStack(spacing: BoardLayout.sheetRowSpace) {
            if !leadsWithMark { swatch }
            picture
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                name
                if let detail = row.detail { detailText(detail) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())

        if row.opens != nil || row.reveal != nil {
            let press = { if let level = row.opens { open(level) } else { focus.wrappedValue = row.id } }
            let activatable = label.statsActivatable(cornerRadius: Theme.Look.Board.rowRadius, focusTint: Theme.Look.Board.rowHover,
                                                     focus: focus, id: row.id, focusShown: { focused = $0 },
                                                     onSpace: row.reveal.map { path in { quickLook(path) } },
                                                     // A double-click opens one level: its second click lands on the new level's row.
                                                     onDoubleClick: row.opens.map { _ in {} }, action: press)
            Group {
                if row.opens != nil {
                    activatable.handCursor()
                        .accessibilityAddTraits(.isButton)
                        .accessibilityHint("Opens \(row.name)")
                } else {
                    activatable
                }
            }
            .accessibilityPress(press)
            .accessibilityLabel([row.name, row.detail, row.size, row.change?.spoken, row.uninstall?.held].compactMap { $0 }.joined(separator: ", "))
            .accessibilityActions {
                if let path = row.reveal {
                    Button("Open in Finder") { openInFinder(path) }
                    Button("Quick Look") { quickLook(path) }
                    Button(Self.showInFinder) { Finder.existing(path).map(Finder.reveal) }
                    Button("Copy Path") { Finder.copy(path) }
                    if let folder = row.folderActions {
                        if folder.canCleanInside { Button(Self.cleanInsideTitle) { cleanInside(folder.path) } }
                        if folder.canFindLargeFiles { Button(FolderScopeCopy.findLargeFilesHere) { findLargeFilesHere(folder.path) } }
                    }
                    if let app = row.uninstall, app.held == nil { Button(Self.uninstallTitle) { uninstall(app.ask) } }
                }
            }
        } else if let change = row.change {
            label.accessibilityElement(children: .ignore)
                .accessibilityLabel([row.name, row.detail, change.spoken].compactMap { $0 }.joined(separator: ", "))
        } else {
            label.accessibilityElement(children: .combine)
        }
    }

    /// The board's one word for Finder's action (owner, 2026-12-17), as the Review sheet's items say it.
    static let showInFinder = BoardFinderButton.title
    static let uninstallTitle = "Uninstall…"
    static let cleanInsideTitle = "Clean Inside This Folder"

    private func openInFinder(_ path: String) {
        guard let existing = Finder.existing(path) else { return }
        if row.isFolder {
            Finder.open(folder: existing)
        } else {
            Finder.open(folder: (existing as NSString).deletingLastPathComponent)
        }
    }

    private func quickLook(_ path: String) {
        guard let existing = Finder.existing(path) else { return }
        QuickLookPanel.shared.show(existing)
    }

    private func menuItems(for path: String) -> [LookMenuItem] {
        var items = [
            LookMenuItem(title: "Open in Finder") { openInFinder(path) },
            LookMenuItem(title: "Quick Look") { quickLook(path) },
            LookMenuItem(title: Self.showInFinder) { Finder.existing(path).map(Finder.reveal) },
            LookMenuItem(title: "Copy Path") { Finder.copy(path) },
        ]
        if let folder = row.folderActions {
            items.append(LookMenuItem(title: Self.cleanInsideTitle, enabled: folder.canCleanInside,
                                      section: FolderScopeCopy.insideLabel) { cleanInside(folder.path) })
            items.append(LookMenuItem(title: FolderScopeCopy.findLargeFilesHere, enabled: folder.canFindLargeFiles,
                                      section: FolderScopeCopy.insideLabel) { findLargeFilesHere(folder.path) })
        }
        if let app = row.uninstall, app.held == nil {
            items.append(LookMenuItem(title: Self.uninstallTitle) { uninstall(app.ask) })
        }
        return items
    }

    @ViewBuilder private var name: some View {
        let text = Text(row.name).font(.scaled(roomy ? .label : .body, .value)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
        if row.mayCut { text.truncationMode(.middle).mayCutOff().help(row.name) } else { text }
    }

    @ViewBuilder private func detailText(_ detail: String) -> some View {
        let text = Text(detail).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
        if row.mayCut { text.truncationMode(.middle).mayCutOff().help(detail) } else { text }
    }

    @ViewBuilder private var swatch: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.swatchRadius)
        Group {
            switch row.fill {
            case .hatched?:
                shape.fill(Theme.Look.well).overlay {
                    DiagonalHatch(color: Theme.Look.Board.hatch, lineWidth: Theme.LookSize.hatchLine, step: Theme.LookSize.hatchStep).clipShape(shape)
                }
            case let fill?:
                shape.fill(BoardDiskSheetView.color(fill))
            case nil:
                Color.clear
            }
        }
        .frame(width: BoardLayout.swatch, height: BoardLayout.swatch)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var picture: some View {
        Group {
            switch row.picture {
            case .symbol(let name):
                Image(systemName: name).font(.icon(roomy ? .medium : .small, .value))
                    .foregroundStyle(row.warning ? Theme.Look.Board.warning : Theme.Look.Board.value)
            case .app(let path):
                // An app's artwork is `IconArtwork.share` of its icon, so the icon is drawn past the box and the artwork fills it as a tile does.
                let side = BoardLayout.sheetRowMark / IconArtwork.share
                ItemIcon(source: .app(URL(fileURLWithPath: path)), size: CGSize(width: side, height: side), rowMark: true)
            case .file(let path):
                FilePictureView(source: FilePicture.source(path))
            case .mark(.missingApp):
                Image(systemName: BoardDiskSheet.Mark.missingApp.symbol).font(.icon(.medium)).foregroundStyle(Theme.Look.Board.label)
            case .mark(let mark):
                BoardItemTile(symbol: mark.symbol)
            case .none:
                // The column stays: `12,847 smaller items` starts where the names above it do.
                Color.clear
            }
        }
        // A tile stands in the middle of the files' wider column, so every name starts on one edge.
        .frame(width: leadsWithMark ? BoardLayout.sheetFilePicture.width : roomy ? BoardLayout.sheetRowMark : BoardLayout.glyph,
               height: leadsWithMark ? BoardLayout.sheetFilePicture.height : roomy ? BoardLayout.sheetRowMark : BoardLayout.glyph)
        .accessibilityHidden(true)
    }
}

/// A sheet's quiet round button: a 10% white capsule with its title (and an app's own icon before it: Login Items' System Settings), or
/// a circle with a symbol (Close).
struct BoardSheetButton: View {
    var title: String?
    /// An app's icon before the title, `sheetGroupIcon` square.
    var icon: NSImage?
    /// A symbol before the title, and a chevron after it on a button that opens a menu.
    var leading: String?
    var opensMenu = false
    var symbol: String?
    var label: String?
    var size = BoardLayout.sheetButton
    /// False for a row's chevron, which stands on the row with no circle until the pointer is on it.
    var filled = true
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(title: String, icon: NSImage? = nil, size: CGFloat = BoardLayout.sheetButton, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.size = size
        self.action = action
    }

    init(title: String, leading: String, opensMenu: Bool, action: @escaping () -> Void) {
        self.title = title
        self.leading = leading
        self.opensMenu = opensMenu
        self.action = action
    }

    init(symbol: String, label: String, size: CGFloat = BoardLayout.sheetButton, filled: Bool = true, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.size = size
        self.filled = filled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Group {
                if let title {
                    HStack(spacing: Theme.Space.s2) {
                        if let icon {
                            Image(nsImage: icon).resizable().interpolation(.high)
                                .frame(width: BoardLayout.sheetGroupIcon, height: BoardLayout.sheetGroupIcon).accessibilityHidden(true)
                        }
                        if let leading { Image(systemName: leading).font(.icon(.small)).accessibilityHidden(true) }
                        Text(title).font(.scaled(.body, .value)).lineLimit(1).fixedSize()
                        if opensMenu {
                            Image(systemName: "chevron.down").font(.icon(.micro, .value)).foregroundStyle(Theme.Look.Board.caption)
                                .accessibilityHidden(true)
                        }
                    }
                        .padding(.horizontal, Theme.Space.s3)
                        .frame(height: size)
                } else if let symbol {
                    Image(systemName: symbol).font(.icon(size < BoardLayout.sheetButton ? .micro : .small, .value))
                        .frame(width: size, height: size)
                }
            }
            .foregroundStyle(enabled ? Theme.Look.Board.value : Theme.Look.Board.caption)
            .background(hovering && enabled ? Theme.Look.Board.buttonHover : filled ? Theme.Look.Board.button : .clear, in: Capsule())
            .contentShape(Capsule())
            .animation(BoardMotion.quick(reduceMotion), value: hovering)
        }
        .buttonStyle(.boardButton)
        .onHover { hovering = $0 }
        .accessibilityLabel(label ?? title ?? "")
    }
}

/// `Auto: Weekly` on the Smart Clean sheet's header, beside Scan Again (release 0.17 B14, the owner's pick): the schedule's steps in a menu,
/// then the way to the rest of it in Settings › Clean.
struct BoardScheduleButton: View {
    let schedule: ScanSchedule
    let pick: (ScanSchedule) -> Void
    let settings: () -> Void
    @State private var anchor = LookMenuAnchor()

    var body: some View {
        BoardSheetButton(title: ScanScheduleCopy.button(schedule), leading: "calendar", opensMenu: true, action: show)
            .background(LookMenuAnchorView(anchor: anchor))
            .help(ScanScheduleCopy.buttonHelp)
            .accessibilityLabel(ScanScheduleCopy.title)
            .accessibilityValue(schedule.title)
    }

    /// As `LookMenuButton` opens its menu: on the next turn of the run loop, out of the click.
    private func show() {
        guard let view = anchor.view, view.window != nil else { return }
        let menu = LookPopUpMenu(items: ScanScheduleCopy.menu(schedule, pick: pick, settings: settings))
        Task { @MainActor in menu.popUp(under: view) }
    }
}

/// The board's blue push button (D296): the app's action blue with a white label.
struct BoardActionButton: View {
    let title: String
    var height = BoardLayout.sheetButton
    var width: CGFloat?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) { BoardActionFace(title: title, hovering: hovering, height: height, width: width) }
            .buttonStyle(BoardButtonStyle(dims: false))
            .onHover { hovering = $0 }
    }
}

/// The sheet on the window's state. It reads what is already held (the last measurement, the live disk reading, the samples kept
/// across Quit, Smart Clean's found figure) and measures only when its Measure button or a folder is pressed (AC11, D102).
struct BoardDiskSheetHost: View {
    let state: AppState
    @State private var level: BoardDiskSheet.Level = .disk
    @State private var parentGroup: FfiDiskGroup?
    @State private var sort: BoardDiskSheet.Sort = .largest
    @State private var searching = false
    @State private var query = ""
    @State private var list: BoardDiskSheet.List = .used
    @State private var span: DiskGrowthSpan = .week
    /// Stop stands where Measure was: a double-click on Measure must not stop what it started.
    @State private var stopGuard = StopClickGuard()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let breakdown = state.breakdown
            let sheet = BoardDiskSheet(
                inputs: state.boardDiskInputs(now: context.date, parentGroup: parentGroup, sort: sort, query: query, list: list, span: span),
                level: level
            )
            let isFolder: Bool = if case .folder = sheet.level { true } else { false }
            let held = isFolder ? state.storage.scanHeldReason : breakdown.heldReason
            BoardSheetFrame(close: close) {
                BoardDiskSheetView(sheet: sheet, trail: state.boardCrumb(now: context.date), measureHeld: held,
                                   chooseFolderHeld: state.storage.scanHeldReason, notice: isFolder ? nil : breakdown.toast,
                                   sort: $sort, searching: $searching, query: $query, actions: actions(isFolder: isFolder))
                    // Only the disk's measurement queues: a folder's scan is picked again once the job ends.
                    .boardHold(isFolder ? nil : state.boardHold(for: .storage))
            }
        }
    }

    private func close() { state.closeDiskSheet() }

    private func open(_ next: BoardDiskSheet.Level) {
        query = ""
        switch next {
        case .disk:
            if state.storage.isScanning { state.storage.cancel() }
            parentGroup = nil
            level = .disk
        case .group(let group):
            if state.storage.isScanning { state.storage.cancel() }
            parentGroup = group
            level = .group(group)
        case .notMeasured:
            if state.storage.isScanning { state.storage.cancel() }
            parentGroup = nil
            level = .notMeasured
        case .folder(let path):
            switch level {
            case .group(let group):
                parentGroup = group
                level = .folder(path)
                state.storage.openFolder(path)
            case .folder:
                level = .folder(path)
                if state.storage.crumbs.contains(where: { $0.path == path }) {
                    state.storage.reopen(path)
                } else if let node = state.storage.children.first(where: { $0.path == path }) {
                    state.storage.drillDown(into: node)
                } else {
                    state.storage.openFolder(path)
                }
            case .disk, .notMeasured:
                parentGroup = nil
                level = .folder(path)
                state.storage.openFolder(path)
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        panel.prompt = "Scan"
        panel.message = "Choose a folder to measure its size."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let path = url.resolvingSymlinksInPath().path
        parentGroup = nil
        query = ""
        level = .folder(path)
        state.storage.openFolder(path)
    }

    private func actions(isFolder: Bool) -> BoardDiskSheetView.Actions {
        let breakdown = state.breakdown
        return BoardDiskSheetView.Actions(
            close: close,
            measure: {
                if isFolder {
                    if state.storage.scanAgain() != nil { stopGuard.started() }
                } else {
                    // The kept measurement stays at the level it was read at (D291).
                    if breakdown.measure() != nil { stopGuard.started() }
                }
            },
            stop: {
                guard stopGuard.takesStop(interval: NSEvent.doubleClickInterval) else { return }
                if isFolder { state.storage.cancel() } else { breakdown.cancel() }
            },
            findLargeFiles: {
                // The Large Files sheet in this one's place, which waits behind it for Back (D154). A result that waited behind the
                // sheet stays on the Review sheet's head (D84). Scans nothing (D94).
                state.boardFollow(.largeFiles)
            },
            // The summary's Review opens the whole-home Review sheet in this one's place, which waits behind it for Back (D31, D30, D154).
            review: {
                state.leaveSmartCleanFolder()
                state.boardFollow(.review(.top))
            },
            open: open,
            trailBack: { state.boardBack(steps: $0) },
            grantAccess: { state.permissions.showGuide(.fullDiskAccess) },
            dismissNotice: { breakdown.dismissToast() },
            chooseFolder: chooseFolder,
            cleanInside: { state.openSmartClean(folder: $0, fromStorage: true) },
            findLargeFilesHere: { state.openLargeFiles(folder: $0, fromStorage: true) },
            openTool: { state.boardOpenTool($0) },
            uninstall: { state.boardUninstall($0) },
            list: { list = $0 },
            span: { span = $0 },
            reviewChange: { state.boardReviewChange($0) }
        )
    }
}
