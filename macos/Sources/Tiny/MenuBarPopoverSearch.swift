import AppKit
import SwiftUI
import TinyEngine

/// Search in the menu bar popover (mock beside it): the field over the tabs, and in the page's
/// slot the picked app's card over the matches. `PopoverTabbedFrame` places both; `PopoverSearchHold` and `PopoverSearchCard` decide
/// what they show.

/// The search's own sizes, on the popover's tokens.
enum PopoverSearchLayout {
    /// Over the field; the tabs' own inset is the room under it.
    static let barTop = Theme.Space.s2
    static let barSide = Theme.Space.s2
    /// The field and the room over it: what the page's list gives up (QS-U02).
    static var barHeight: CGFloat { Theme.LookSize.control + barTop }
    /// The card's logo: the window's detail card's at half.
    static let logo = Theme.LookSize.detailLogo / 2
    /// A row's memory column: wider than a percentage, for `112.4 GB`.
    static let memoryWidth = LookTableLayout.figureWidth + Theme.Space.s4
    /// The clear button's face inside the field.
    static let clear = Theme.Space.s5
    /// What VoiceOver says where the screen shows `—`.
    static let unmeasured = "not measured"

    /// An app's own icon; a lone process takes the lists' neutral mark (`AppGroup.neutralSymbol`).
    static func icon(_ source: ItemIconSource?) -> StatsRowIcon { .item(source ?? .symbol(AppGroup.neutralSymbol)) }
}

/// The field over the tabs (QS-U02): always there, with a clear button while it holds text. `focusToken` gives it the keyboard focus
/// on every open of the popover (QS-U10); `pending` draws the app's running mark while the text waits for a sample (QS-U09).
struct PopoverSearchBar: View {
    @Binding var text: String
    var focusToken = 0
    var pending = false
    /// The clear button goes with the text it cleared, and the keyboard focus with it: the field takes it back.
    @State private var cleared = 0

    var body: some View {
        // No edge: the field holds the focus whenever the popover is open, so a focus ring here would always be on and make the
        // field the brightest thing in the popover. It reads as a fill step, like the picked tab under it.
        LookField(text: $text, prompt: "Search apps", symbol: "magnifyingglass", focusToken: focusToken &+ cleared, drawsEdge: false) {
            if pending { SidebarRunningMark() }
            if !text.isEmpty {
                Image(systemName: "xmark").font(.icon(.micro, weight: .semibold))
                    .frame(width: PopoverSearchLayout.clear, height: PopoverSearchLayout.clear)
                    .statsActivatable(cornerRadius: Theme.Radius.row, focusTint: Theme.Look.hover) {
                        text = ""
                        cleared &+= 1
                    }
                    .accessibilityLabel("Clear").help("Clear")
            }
        }
        .padding(.top, PopoverSearchLayout.barTop).padding(.horizontal, PopoverSearchLayout.barSide)
    }
}

/// The results in the page's slot (QS-U03 to QS-U09): the picked app's card, then the matches with the popover's action row under them.
/// The first row is picked until a click or ↑ ↓ picks another; Return opens the pick in the window and Esc clears the text (QS-U10).
/// `actionRow` draws the row for the pick, as a page's list has it (`PopoverPickActions`).
struct PopoverSearchPage<ActionRow: View>: View {
    let query: String
    let readings: PopoverReadings
    /// A double-click, or Return: the app in the window.
    let open: (PopoverSearchApp) -> Void
    /// Esc: the text goes, and the tab comes back.
    let clear: () -> Void
    /// A click picked a row, and took the keyboard focus with it.
    let picked: () -> Void
    @ViewBuilder var actionRow: (PopoverPick?) -> ActionRow
    @State private var hold: PopoverSearchHold
    /// The rows as last listed, for the keys: they arrive between redraws.
    @State private var shown: [PopoverSearchApp] = []
    @State private var reveal: String?
    @State private var keys = SearchKeyMonitor()

    /// `hold` starts a scene with a pick taken or cleared.
    init(query: String, readings: PopoverReadings, hold: PopoverSearchHold = PopoverSearchHold(), open: @escaping (PopoverSearchApp) -> Void = { _ in },
         clear: @escaping () -> Void = {}, picked: @escaping () -> Void = {}, @ViewBuilder actionRow: @escaping (PopoverPick?) -> ActionRow) {
        self.query = query
        self.readings = readings
        self.open = open
        self.clear = clear
        self.picked = picked
        self.actionRow = actionRow
        _hold = State(initialValue: hold)
    }

    var body: some View {
        // `nil` until a sample of the popover's own is current (QS-U09). Matched once per redraw.
        let matches = readings.searchList.map { PopoverSearch.matches($0, query: query) }
        let text = PopoverSearch.text(query)
        let rows = matches.map { hold.rows($0, query: query) }
        let picked = rows.flatMap { hold.pick(in: $0) }
        VStack(spacing: PopoverMetrics.gap) {
            if let rows, rows.isEmpty {
                PopoverSearchNone(query: query)
            } else {
                PopoverSearchCardView(card: picked.map { PopoverSearchCard($0, cores: readings.logicalCores, memoryTotal: readings.memoryTotal) })
                PopoverListCard(title: rows.map { PopoverSearch.title($0.count) } ?? "", count: rows?.count ?? 0,
                                columns: rows == nil ? [] : [PopoverListColumn(title: "CPU", width: LookTableLayout.figureWidth),
                                                             PopoverListColumn(title: "Memory", width: PopoverSearchLayout.memoryWidth)],
                                reveal: reveal.map(AnyHashable.init)) {
                    // Lazy: one letter can match hundreds of processes, and only the rows in view are built.
                    LazyVStack(spacing: 0) {
                        ForEach(rows ?? []) { app in
                            PopoverSearchRow(app: app, query: query, picked: app.id == picked?.id, open: { open(app) }) {
                                hold = hold.picking(app)
                                self.picked()
                            }
                            .id(app.id)
                        }
                    }
                } action: { actionRow(picked?.pick) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // The order and the pick follow the text and which apps match it. Figures are not in it: a new sample moves nothing.
        .onChange(of: Listed(query: text, rows: matches?.map(\.held)), initial: true) { list(matches) }
        .onAppear { keys.start { handle($0) } }
        .onDisappear { keys.stop() }
        // Focus stays in the field, so VoiceOver hears the count only when it is spoken: once per text and count, not per sample.
        .task(id: Counted(query: text, count: matches?.count)) { await announce(matches?.count) }
    }

    private struct Listed: Equatable {
        let query: String
        let rows: [PopoverSearchHeld]?
    }

    private struct Counted: Equatable {
        let query: String
        let count: Int?
    }

    /// Without a current sample nothing is listed, so no key acts on a row that is not drawn.
    private func list(_ matches: [PopoverSearchApp]?) {
        guard let matches else {
            shown = []
            return
        }
        let next = hold.updated(query: query, matches: matches)
        if next != hold { hold = next }
        shown = next.rows(matches, query: query)
    }

    /// The field is being typed in: its editor is the window's first responder. Return then belongs to the search; on any other
    /// control it is that control's own.
    private var typing: Bool { NSApp.keyWindow?.firstResponder is NSTextView }

    /// Whether the key was the search's: ↑ ↓ move the pick, Return in the field opens it, Esc clears the text.
    private func handle(_ key: SearchKey) -> Bool {
        switch key {
        case .up, .down:
            hold = hold.moved(key == .down ? 1 : -1, in: shown)
            guard let app = hold.pick(in: shown) else { return true }
            reveal = app.id
            // Focus stays in the field, so the row the key reached is spoken.
            AccessibilityNotification.Announcement(PopoverSearchRow.spoken(app)).post()
        case .enter:
            guard typing else { return false }
            if let app = hold.pick(in: shown) { open(app) }
        case .escape:
            clear()
        case .commandK:
            return false
        }
        return true
    }

    /// Spoken once typing pauses: a new keystroke cancels the wait.
    private func announce(_ count: Int?) async {
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled, let count else { return }
        AccessibilityNotification.Announcement(count == 0 ? PopoverSearch.noResults(query) : PopoverSearch.title(count)).post()
    }
}

extension PopoverSearchCard {
    /// What holds the card's room while there is no card to show; never drawn.
    static let room = PopoverSearchCard(PopoverSearchApp(id: "", name: " ", cpuPercent: 0, memoryBytes: 0), cores: 1, memoryTotal: 1)
}

/// The picked app as a card (QS-U04), in the hero card's three types: logo, name and process count, then CPU and Memory against the
/// whole Mac. Without a card (no sample yet, or the picked app left) it is an empty frame of the same size, so nothing under it moves.
struct PopoverSearchCardView: View {
    let card: PopoverSearchCard?

    var body: some View {
        let shown = card ?? PopoverSearchCard.room
        VStack(alignment: .leading, spacing: PopoverMetrics.gap) {
            HStack(spacing: Theme.Space.s3) {
                StatsRowIconView(icon: PopoverSearchLayout.icon(shown.icon), size: PopoverSearchLayout.logo)
                VStack(alignment: .leading, spacing: 0) {
                    Text(shown.name).font(.scaled(.label, weight: .medium)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
                        .help(shown.name)
                    Text(shown.processes).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: Theme.Space.s5) {
                PopoverSearchMeasureView(symbol: "cpu", label: "CPU", measure: shown.cpu)
                PopoverSearchMeasureView(symbol: "memorychip", label: "Memory", measure: shown.memory)
                    .help(ResourceFormat.shareMeaning)
            }
        }
        .opacity(card == nil ? 0 : 1)
        .padding(.vertical, PopoverMetrics.heroVertical).padding(.horizontal, PopoverMetrics.heroSide)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .lookCard()
        .accessibilityElement(children: .contain).accessibilityHidden(card == nil)
    }
}

/// One measure of the card: its symbol and name, the figure, the bar of its share of the Mac and the line that says the share.
private struct PopoverSearchMeasureView: View {
    let symbol: String
    let label: String
    let measure: PopoverSearchMeasure

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: symbol).font(.icon(.small)).accessibilityHidden(true)
                Text(label).font(.scaled(.body)).lineLimit(1)
            }
            .foregroundStyle(Theme.Look.ink2)
            // The room of a read figure, held while unread.
            ZStack(alignment: .leading) {
                Text("0").font(.scaled(.figure, weight: .medium)).hidden()
                if let figure = measure.figure {
                    Text(figure).font(.scaled(.figure, weight: .medium).monospacedDigit()).foregroundStyle(Theme.Look.ink)
                        .lineLimit(1).minimumScaleFactor(LookReadingFigure.shrink).contentTransition(.numericText())
                } else {
                    Text(PopoverReadings.unavailable).font(.scaled(.lead, weight: .medium)).foregroundStyle(Theme.Look.ink3)
                }
            }
            // A share of nothing draws no mark: the bar's least sliver would say "a little".
            // No bar at all where the Mac's total is not known: an empty one would read as "takes nothing".
            LookBar(share: measure.share.flatMap { $0 > 0 ? $0 : nil }, color: Theme.Look.data, height: PopoverMetrics.bar)
                .frame(height: PopoverMetrics.bar).opacity(measure.hasBar ? 1 : 0)
            // The line's room stays when the Mac's total is not known.
            Text(measure.line ?? " ").font(.scaled(.body)).monospacedDigit().foregroundStyle(Theme.Look.ink2).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([label, measure.figure ?? PopoverSearchLayout.unmeasured, measure.line].compactMap { $0 }.joined(separator: ", "))
    }
}

/// One match (QS-U05): the popover's row with the matched part of the name bold and both figures; `—` for one not measured.
private struct PopoverSearchRow: View {
    let app: PopoverSearchApp
    let query: String
    let picked: Bool
    let open: () -> Void
    let click: () -> Void

    var body: some View {
        let cpu = app.cpuFigure ?? PopoverReadings.unavailable, memory = app.memoryFigure ?? PopoverReadings.unavailable
        PopoverAppRow(icon: PopoverSearchLayout.icon(app.icon), name: app.name, match: PopoverSearch.text(query), figure: cpu,
                      second: PopoverRowFigure(text: memory, width: PopoverSearchLayout.memoryWidth), picked: picked,
                      label: Self.spoken(app), open: open, click: click)
            .help(app.name)
    }

    /// What VoiceOver says for a row; a figure not measured is said so, as the card says it.
    static func spoken(_ app: PopoverSearchApp) -> String {
        "\(app.name), CPU \(app.cpuFigure ?? PopoverSearchLayout.unmeasured), memory \(app.memoryFigure ?? PopoverSearchLayout.unmeasured)"
    }
}

/// Nothing matches (QS-U09): the window search's line, in the slot's whole card.
private struct PopoverSearchNone: View {
    let query: String

    var body: some View {
        Text(PopoverSearch.noResults(query)).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
            .multilineTextAlignment(.center).lineLimit(3).truncationMode(.middle)
            .padding(Theme.Space.s5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .lookCard()
    }
}
