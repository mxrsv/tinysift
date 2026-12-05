import SwiftUI
import TinyEngine

/// What a redrawn popover page can ask of the app (§3.5). Each only asks: nothing here
/// cleans, moves or quits; the frame wires them.
struct PopoverPageActions {
    /// A row: its page in the window, with the app's row chosen (today's click; task 09 adds picking).
    var openApp: (String, PopoverPage) -> Void = { _, _ in }
    /// A session row (Battery's agent row): Agents, on that session.
    var openSession: (String) -> Void = { _ in }
    /// A repo row: Agents, with that repo's row open.
    var openRepo: (String) -> Void = { _ in }
    /// Disk's `Review cleanup`: Smart Clean, without scanning.
    var reviewCleanup: () -> Void = {}
    /// The worktrees line's `Review`: the Agents page, where the worktrees card is.
    var openWorktrees: () -> Void = {}
    /// `Turn on notifications` (FU73): macOS asks, nothing else.
    var turnOnNotifications: () -> Void = {}
    /// Opens a popover page in the main window.
    var open: (PopoverPage) -> Void = { _ in }
}

extension PopoverPageActions {
    /// The frame's actions, with the two this round adds.
    init(_ actions: PopoverActions, openWorktrees: @escaping () -> Void, turnOnNotifications: @escaping () -> Void) {
        self.init(openApp: actions.openApp, openSession: actions.openSession, openRepo: actions.openRepo, reviewCleanup: actions.reviewCleanup,
                  openWorktrees: openWorktrees, turnOnNotifications: turnOnNotifications, open: actions.open)
    }
}

/// The window's blocks in small (FU55): spacing and heights at the frame's 0.88 (`PopoverFrameLayout.scale`), type on its own tokens.
/// The frame insets the page; between the hero and the list, the window's 16 at 0.88 (the mock's 13.6).
@MainActor enum PopoverMetrics {
    static let scale = PopoverFrameLayout.scale
    static let gap = Theme.Space.s4 * scale
    /// Inside a hero card: the usage card's 16 × 20.
    static let heroVertical = Theme.Space.s4 * scale
    static let heroSide = Theme.Space.s5 * scale
    /// The reading card's line chart.
    static let chart = LookReadingCard<EmptyView>.chartHeight * scale
    /// A list's title row, a row, its logo, its bar, the bar's width, the action row.
    static let listTitle = LookTableLayout.titleHeight * scale
    static let row = Theme.LookSize.tableRow * scale
    static let logo = (Theme.LookSize.rowMark * scale).rounded()
    static let bar = Theme.LookSize.rowBar * scale
    static let barWidth = Theme.LookSize.tableBarWidth * scale
    /// A limit's bar on Agents: the mock's 110 pt column, a row bar's width and `s6`.
    static let limitBar = barWidth + Theme.Space.s6
    /// Two tool logos side by side, as `AgentLogoStack` overlaps them: every repo's name starts at the same place.
    static let toolsSlot = (logo + 2) * 1.7
    static let actionRow = LookTableFooter.height * scale
    static let inset = LookTableLayout.inset * scale
    static let columnGap = LookTableLayout.columnGap * scale
    /// The quiet and filled buttons.
    static let control = Theme.LookSize.control * scale
    /// Storage's stacked bar, and the battery's.
    static let stackedBar = Theme.LookSize.storageBar * scale
    /// RAM's ring beside its figure.
    static let ring = LookBreakdownCard.ringMax * scale * scale
}

/// The redrawn popover's page, read total → list → action (FU49), as the content of `PopoverTabbedFrame`'s slot, which insets it: it
/// fills the size it is given, the hero keeps its height and the list card takes the rest and scrolls inside (UG-PO6, FU57). With
/// `picksRows` (plan task 09) a click on a CPU, RAM or Battery row picks it, the top row is picked when the page opens, a double-click
/// opens it in the window, and `actionRow` names the pick under the list (UG-PO7); without it a click opens the row as before.
struct PopoverPageContent<ActionRow: View>: View {
    let page: PopoverPage
    let readings: PopoverReadings
    var record = MachineRecord()
    let actions: PopoverPageActions
    var picksRows = false
    @ViewBuilder var actionRow: (PopoverPage, PopoverPick?) -> ActionRow
    @State private var held: PopoverPageHold

    /// `picking` starts a scene with a pick taken.
    init(page: PopoverPage, readings: PopoverReadings, record: MachineRecord = MachineRecord(), actions: PopoverPageActions,
         picksRows: Bool = false, picking: PopoverPicking = PopoverPicking(),
         @ViewBuilder actionRow: @escaping (PopoverPage, PopoverPick?) -> ActionRow) {
        self.page = page
        self.readings = readings
        self.record = record
        self.actions = actions
        self.picksRows = picksRows
        self.actionRow = actionRow
        _held = State(initialValue: PopoverPageHold(picking: picking))
    }

    var body: some View {
        let pick = picks ? held.picking.pick : nil
        VStack(spacing: PopoverMetrics.gap) {
            switch page {
            case .cpu: PopoverCPUPage(readings: readings, record: record, list: list(.cpu), rows: rows(.cpu)) { actionRow(.cpu, pick) }
            case .ram: PopoverRAMPage(readings: readings, list: list(.memory), rows: rows(.ram)) { actionRow(.ram, pick) }
            case .agents: PopoverAgentsPage(readings: readings, actions: actions)
            case .network: PopoverNetworkPage(readings: readings, record: record)
            case .disk: PopoverDiskPage(readings: readings, list: list(.largest), rows: rows(.disk), actions: actions)
            case .battery:
                PopoverBatteryContent(readings: readings, actions: actions, picked: pick?.row, pick: picks ? { take($0.id) } : nil) {
                    actionRow(.battery, pick)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // A new open starts over from the rows shown now, even when they are the last open's (the window kept the sample current).
        .onChange(of: readings.visit) { hold(held.opened(page: page, readings: readings, picks: picks)) }
        .onChange(of: readings.cpuList?.map(\.id), initial: true) { _, ids in hold(held.listed(ids, kind: .cpu, visit: readings.visit)) }
        .onChange(of: readings.memoryList?.map(\.id), initial: true) { _, ids in hold(held.listed(ids, kind: .memory, visit: readings.visit)) }
        .onChange(of: readings.largestList?.map(\.id), initial: true) { _, ids in hold(held.listed(ids, kind: .largest, visit: readings.visit)) }
        .onChange(of: pickRows, initial: true) { if picks { hold(held.repicked(page: page, readings: readings)) } }
    }

    /// This page picks rows.
    private var picks: Bool { picksRows && page.picksRows }

    /// The rows a pick is taken from and checked against, in the order shown.
    private var pickRows: [PopoverPick]? {
        picks ? held.pickRows(page, readings: readings) : nil
    }

    private func hold(_ next: PopoverPageHold) {
        if next != held { held = next }
    }

    private func list(_ kind: PopoverListKind) -> [PopoverApp]? { held.list(kind, readings: readings) }

    /// A click picks the row as `pickRows` holds it, so the click and the next sample agree on its process.
    private func take(_ row: ResourceRowID) {
        guard let pick = pickRows?.first(where: { $0.row == row }) else { return }
        held = held.picked(pick, page: page, visit: readings.visit)
    }

    private func rows(_ page: PopoverPage) -> PopoverRowActions {
        guard picks else { return PopoverRowActions { app in actions.openApp(app.id, page) } }
        return PopoverRowActions(picked: held.picking.pick?.row, click: { app in take(.group(app.id)) },
                                 open: { app in actions.openApp(app.id, page) })
    }
}

extension PopoverPageContent where ActionRow == EmptyView {
    init(page: PopoverPage, readings: PopoverReadings, record: MachineRecord = MachineRecord(), actions: PopoverPageActions) {
        self.init(page: page, readings: readings, record: record, actions: actions) { _, _ in EmptyView() }
    }
}

extension PopoverPageActions {
    /// Opens a row in the window: an app on its page with its row chosen; a Battery session on Agents; the folded agents row on Battery.
    func open(_ row: ResourceRowID, on page: PopoverPage) {
        switch row {
        case .group(let id): openApp(id, page)
        case .session(let id): openSession(id)
        case .agents: open(.battery)
        }
    }
}

/// A row's click, its double-click, and the row drawn picked.
struct PopoverRowActions {
    var picked: ResourceRowID?
    /// The picked row's id as `PopoverAppRows` tags it, for `PopoverListCard.reveal`.
    var reveal: AnyHashable? { picked.map(AnyHashable.init) }
    var click: (PopoverApp) -> Void = { _ in }
    /// A double-click opens the row in the window `[I 9]`; `nil` when a click already does.
    var open: ((PopoverApp) -> Void)?
}

// MARK: Blocks in small

/// A page's total (FU55): the reading card's title line (symbol, label, the state word in its colour), then what the page reads,
/// inside the window's card at 0.88.
struct PopoverHeroCard<Content: View>: View {
    let symbol: String
    let label: String
    /// The state word beside the label (`Warning`, `Almost full`), in its colour; nil shows none.
    var word: (text: String, color: Color)?
    /// Disk's card leads with the startup disk's own icon in place of `symbol`; the
    /// meters keep their symbol.
    var disk = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s2) {
                if disk { LookCategoryMark(disk: "/") } else { Image(systemName: symbol).font(.icon(.medium)).accessibilityHidden(true) }
                Text(label).font(.scaled(.label, weight: .medium)).lineLimit(1)
                if let word { Text(word.text).font(.scaled(.caption, weight: .medium)).foregroundStyle(word.color).lineLimit(1) }
                Spacer(minLength: 0)
            }
            .frame(height: LookCardMetrics.titleLine)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            content
        }
        .padding(.vertical, PopoverMetrics.heroVertical).padding(.horizontal, PopoverMetrics.heroSide)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .lookCard()
    }
}

/// A figure with its unit word after it (`18 GB` `free`, `7` `working`) and one line under it, in the reading figure's types; `—`
/// while unread (UG-PO12).
struct PopoverFigure: View {
    let figure: String?
    var unit: String?
    var second: String?
    var color = Theme.Look.ink

    var body: some View {
        // The room of a read figure and its line, held while unread, so nothing under the figure moves when the first sample lands.
        ZStack(alignment: .topLeading) {
            PopoverFigure.lines(figure: "0", unit: nil, second: " ", color: color).hidden()
            PopoverFigure.lines(figure: figure, unit: unit, second: second, color: color)
        }
        .padding(.top, Theme.Space.s1)
        .accessibilityElement(children: .combine)
    }

    private static func lines(figure: String?, unit: String?, second: String?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                if let figure {
                    Text(figure).font(.scaled(.figure, weight: .medium).monospacedDigit()).foregroundStyle(color)
                        .contentTransition(.numericText())
                    if let unit { Text(unit).font(.scaled(.lead, weight: .medium)).foregroundStyle(Theme.Look.ink2) }
                } else {
                    Text(PopoverReadings.unavailable).font(.scaled(.lead, weight: .medium)).foregroundStyle(Theme.Look.ink3)
                }
            }
            .lineLimit(1).minimumScaleFactor(LookReadingFigure.shrink)
            if let second, figure != nil { Text(second).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).lineLimit(1) }
        }
    }
}

/// The window's reading figure (`LookReadingFigure`, `figure` type) holding the room of a read figure and line while unread.
struct PopoverReadingFigure: View {
    let reading: LookReading

    var body: some View {
        ZStack(alignment: .topLeading) {
            LookReadingFigure(reading: LookReading(figure: "0", second: " "), step: .figure).hidden()
            LookReadingFigure(reading: reading, step: .figure)
        }
    }
}

/// A page's list (UG-PO6, FU57): the title and what the figures are, then whole rows that scroll inside the card, which keeps the
/// height the hero leaves; the action row, when there is one, stays under them.
struct PopoverListCard<Rows: View, Action: View>: View {
    let title: String
    var caption: String?
    /// How many rows the list holds: the scroll area shows as many whole rows as fit.
    let count: Int
    /// Starts scrolled to the end (a scene of a scrolled list).
    var scrolledToEnd = false
    /// Names over the rows' figure columns, each as wide as its column (the search's `CPU` and `Memory`, QS-U05).
    var columns: [PopoverListColumn] = []
    /// The row to bring into view, by the id its row carries: the search's pick the keys moved, a page's picked row. It is brought
    /// into view again whenever fewer whole rows fit, so the action row that names a pick never hides that pick's row.
    var reveal: AnyHashable?
    /// What VoiceOver says while the rows wait for their first reading; the list shows the running mark in their place, so an empty
    /// card never reads as an empty list (`nil`: not waiting).
    var waiting: String?
    @ViewBuilder var rows: Rows
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.s3) {
                Text(title).font(.scaled(.heading, weight: .medium)).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let caption { Text(caption).font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.Look.ink3).lineLimit(1) }
                if !columns.isEmpty {
                    HStack(spacing: PopoverMetrics.columnGap) {
                        ForEach(columns, id: \.title) { column in
                            Text(column.title).font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                                .frame(width: column.width, alignment: .trailing)
                        }
                    }
                    // The rows' own trailing edge, so each name ends where its figures do.
                    .padding(.trailing, -Theme.Space.s1)
                }
            }
            .padding(.horizontal, Theme.Space.s3 + PopoverMetrics.inset).frame(height: PopoverMetrics.listTitle)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.Look.hairline).frame(height: 1).padding(.horizontal, PopoverMetrics.inset) }
            GeometryReader { space in
                let whole = max(1, (space.size.height / PopoverMetrics.row).rounded(.down))
                let height = min(CGFloat(count), whole) * PopoverMetrics.row
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) { rows }.padding(.horizontal, PopoverMetrics.inset)
                    }
                    .scrollIndicators(.automatic)
                    .defaultScrollAnchor(scrolledToEnd ? .bottom : .top)
                    .frame(height: count > 0 ? height : space.size.height, alignment: .top)
                    .onChange(of: PopoverReveal(id: reveal, rows: whole), initial: true) { _, now in
                        if let id = now.id { proxy.scrollTo(id) }
                    }
                }
            }
            .overlay {
                if let waiting {
                    SidebarRunningMark().frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityElement(children: .ignore).accessibilityLabel(waiting)
                }
            }
            .padding(.top, Theme.Space.s1)
            action
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .lookCard()
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

/// What brings `PopoverListCard.reveal` into view: a new row to reveal, or a new count of whole rows that fit.
private struct PopoverReveal: Equatable {
    let id: AnyHashable?
    let rows: CGFloat
}

/// What VoiceOver says while a list card waits for its rows (`PopoverListCard.waiting`).
enum PopoverListWaiting {
    /// CPU, RAM and Battery: the popover's own sample, taken as it opens.
    static let measuring = "Measuring apps"
    /// Disk: Applications listing the installed apps.
    static let listing = "Listing apps"
}

/// A line in a list card in place of its rows: why there are none (Battery's first open, Disk's apps that could not be read).
struct PopoverListNote: View {
    let text: String

    var body: some View {
        Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Space.s2).padding(.top, Theme.Space.s2)
    }
}

/// A name over a figure column of a list (`PopoverListCard.columns`).
struct PopoverListColumn: Equatable {
    let title: String
    let width: CGFloat
}

/// The window's table row in small (UG-PO4): the app's real icon, its name, the bar and the figure; `pick-row` when picked, `hover`
/// under the pointer.
struct PopoverAppRow: View {
    let icon: StatsRowIcon
    let name: String
    /// The text a search matched: that part of the name is drawn bold (QS-U05).
    var match = ""
    /// Quieter words before the figure: a repo's `1 working · 2 idle`.
    var detail: String?
    /// The bar's length, 0 to 1; nil draws no bar.
    var share: Double?
    var figure: String?
    /// A second figure after the first, in its own column: a search result's memory beside its CPU (QS-U05).
    var second: PopoverRowFigure?
    var picked = false
    var dimmed = false
    let label: String
    /// A double-click: the row in the window, as the window's table opens a row `[I 9]`.
    var open: (() -> Void)?
    let click: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: PopoverMetrics.columnGap) {
            StatsRowIconView(icon: icon, size: PopoverMetrics.logo)
                .frame(width: { if case .tools = icon { PopoverMetrics.toolsSlot } else { nil } }(), alignment: .leading)
            Text(Self.title(name, match: match)).font(.scaled(.body, weight: .medium)).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(dimmed ? Theme.Look.ink3 : Theme.Look.ink)
            Spacer(minLength: Theme.Space.s2)
            if let detail { Text(detail).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).layoutPriority(-1) }
            if let share { LookBar(share: share, color: Theme.Look.data, height: PopoverMetrics.bar).frame(width: PopoverMetrics.barWidth) }
            if let figure {
                Text(figure).font(.scaled(.body, weight: .medium)).monospacedDigit().lineLimit(1)
                    .foregroundStyle(dimmed ? Theme.Look.ink3 : Theme.Look.ink)
                    .frame(minWidth: LookTableLayout.figureWidth, alignment: .trailing)
                    .contentTransition(.numericText())
            }
            if let second {
                Text(second.text).font(.scaled(.body, weight: .medium)).monospacedDigit().lineLimit(1)
                    .foregroundStyle(dimmed ? Theme.Look.ink3 : Theme.Look.ink)
                    .frame(minWidth: second.width, alignment: .trailing)
                    .contentTransition(.numericText())
            }
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: PopoverMetrics.row)
        .background {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
            if picked {
                shape.fill(LinearGradient(colors: Theme.Look.popoverPickRow, startPoint: .leading, endPoint: .trailing))
            } else if hovering {
                shape.fill(Theme.Look.hover)
            }
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityAddTraits(picked ? [.isSelected] : [])
        .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Radius.row, onDoubleClick: open, action: click))
    }

    /// The name, with the first stretch `match` finds in it bold, as the window's search draws a result.
    static func title(_ name: String, match: String) -> AttributedString {
        var title = AttributedString(name)
        guard let range = SearchIndex.matchRange(in: name, query: match) else { return title }
        let start = title.index(title.startIndex, offsetByCharacters: name.distance(from: name.startIndex, to: range.lowerBound))
        let end = title.index(start, offsetByCharacters: name.distance(from: range.lowerBound, to: range.upperBound))
        title[start..<end].font = .scaled(.body, .title)
        return title
    }
}

/// A row's second figure and the least width of its column.
struct PopoverRowFigure: Equatable {
    let text: String
    let width: CGFloat
}

/// The line under a list (the mock's action row): a hairline over it, the window footer's height at 0.88.
struct PopoverActionLine<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: Theme.Space.s2) { content }
            .padding(.horizontal, Theme.Space.s3)
            .frame(height: PopoverMetrics.actionRow)
            .overlay(alignment: .top) { Rectangle().fill(Theme.Look.hairline).frame(height: 1).padding(.horizontal, PopoverMetrics.inset) }
    }
}

/// A list's rows from its apps, or nothing while it waits for the popover's own sample (UG-PO12).
struct PopoverAppRows: View {
    let apps: [PopoverApp]
    let rows: PopoverRowActions

    var body: some View {
        ForEach(apps) { app in
            PopoverAppRow(icon: app.icon.map { .item($0) } ?? .none, name: app.name, share: app.share, figure: app.figure,
                          picked: rows.picked == .group(app.id), label: "\(app.name), \(app.figure)",
                          open: rows.open.map { open in { open(app) } }) { rows.click(app) }
                .id(AnyHashable(ResourceRowID.group(app.id)))
        }
    }
}
