import SwiftUI

/// Search open on the board's field (D340): the field itself, in its place, with its count, and hanging from it, over the board, the grouped
/// results and beside them what the chosen one is, its facts and everything that can be done with it. It holds no data and starts nothing: `SearchPanel` feeds it the answer and the keys, a scene
/// a fixture. A click chooses and a double click runs, so the pointer can cross other rows on its way to the actions.
struct SearchPanelView: View {
    @Binding var query: String
    let results: SearchResults
    @Binding var selection: SearchSelection
    /// A Quit asked for here waits for its answer in a dialog; the field takes the keys back after it.
    var asking = false
    let run: (SearchAction, SearchItem) -> Void
    let dismiss: () -> Void
    @FocusState private var typing: Bool
    @Environment(\.boardTileSize) private var tiles
    /// The row the last click landed on. A double click runs only the row that took both: the first may have put another list under it.
    @State private var clicked: String?

    /// What ↑↓ moves through: the results, or the words an empty answer offers.
    static func rows(_ results: SearchResults) -> [SearchItem] { results.sections.isEmpty ? SearchCommands.tries : results.items }

    private var rows: [SearchItem] { Self.rows(results) }
    private var typed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var chosen: SearchItem? { selection.chosen(in: rows) }
    private var count: String? {
        guard !typed.isEmpty else { return nil }
        let count = results.items.count
        return count == 0 ? "No results" : count == 1 ? "1 result" : "\(count) results"
    }

    var body: some View {
        GeometryReader { area in
            let size = BoardLayout.Search.results(in: area.size, over: tiles)
            ZStack(alignment: .top) {
                // The board beside the results keeps its light; a click on it closes Search and does nothing else.
                Color.clear.contentShape(Rectangle()).onTapGesture(perform: dismiss).accessibilityHidden(true)
                VStack(spacing: BoardLayout.Search.drop) {
                    input.frame(width: size.width)
                    answer.frame(width: size.width, height: size.height)
                }
                .padding(.top, BoardLayout.Search.top)
                .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal).accessibilityLabel("Search")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .task { typing = true }
        .onChange(of: asking) { _, asks in if !asks { typing = true } }
        // Focus stays in the field, so VoiceOver hears neither the count nor the arrowed row unless they are spoken.
        .task(id: "\(typed)|\(results.items.count)") { await announceCount() }
        .onChange(of: selection.moved) { _, id in if id != nil, let chosen { AccessibilityNotification.Announcement(chosen.title).post() } }
        .onChange(of: selection.actionsOpen ? selection.actionIndex : nil) { _, index in
            if let index, let actions = chosen?.sideActions, actions.indices.contains(index) {
                AccessibilityNotification.Announcement(actions[index].title).post()
            }
        }
    }

    /// Spoken once typing pauses: a new keystroke cancels the wait.
    private func announceCount() async {
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled, let count else { return }
        AccessibilityNotification.Announcement(count).post()
    }

    private var answer: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous)
        return VStack(spacing: 0) {
            if results.sections.isEmpty {
                tries
            } else {
                HStack(spacing: 0) {
                    list.frame(width: BoardLayout.Search.list)
                    Rectangle().fill(Theme.Look.hairline).frame(width: 1)
                    if let chosen {
                        SearchDetailView(item: chosen, picked: selection.actionsOpen ? selection.actionIndex : nil, run: { run($0, chosen) })
                            .id(chosen.id)
                    } else {
                        Color.clear
                    }
                }
                .frame(maxHeight: .infinity)
            }
            SearchRule()
            foot
        }
        // Solid on Liquid Glass too (D368): it hangs over the board's tiles, and a blue one behind quiet words left them unreadable. A solid
        // face has no shadow of its glass, so it casts the strips' in both materials.
        .lookSurface(.floating(.panel), in: shape, clips: true)
        .overlay(shape.strokeBorder(Theme.Look.border).allowsHitTesting(false))
        .shadow(color: Theme.Look.Board.stripShadow, radius: Theme.Look.Board.stripShadowRadius, y: Theme.Look.Board.stripShadowY)
    }

    private var input: some View {
        SearchFieldPill(typing: true) {
            TextField("", text: $query, prompt: Text(verbatim: SearchBoardField.prompt).foregroundStyle(Theme.Look.ink3)).textFieldStyle(.plain).font(.scaled(.heading, by: tiles.growth))
                .foregroundStyle(Theme.Look.ink).focused($typing).accessibilityLabel(SearchBoardField.prompt)
            if let count {
                Text(verbatim: count).font(.scaled(.body, by: tiles.growth)).foregroundStyle(Theme.Look.ink3).fixedSize()
            } else {
                SearchFieldKeys().accessibilityHidden(true)
            }
        }
        // A click anywhere on the pill types in it, and never falls through to what closes Search.
        .contentShape(Capsule()).onTapGesture { typing = true }
        .lookCastShadow(radius: 13, y: 8)
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(results.sections, id: \.group) { section in
                SearchGroupHeader(title: section.group.title)
                ForEach(section.items) { row($0, emphasis: typed).id($0.id) }
            }
        }
        .padding(.top, Theme.Space.s1).padding(.bottom, Theme.Space.s2)
        .lookTableScroll(rows: rows.count, target: selection.selected, indicators: .never)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// An empty answer is not left empty: it offers words that find something.
    private var tries: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(verbatim: "Nothing for “\(typed)”").font(.scaled(.heading, weight: .semibold)).foregroundStyle(Theme.Look.ink).lineLimit(1).mayCutOff()
                Text("Try one of these").font(.scaled(.label)).foregroundStyle(Theme.Look.ink3)
            }
            .padding(.horizontal, Theme.Space.s5).padding(.top, Theme.Space.s6).padding(.bottom, Theme.Space.s3)
            ForEach(SearchCommands.tries) { row($0, emphasis: "", isTry: true) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ item: SearchItem, emphasis: String, isTry: Bool = false) -> some View {
        SearchPanelRow(item: item, query: emphasis, isTry: isTry, selected: item.id == chosen?.id, isSecond: {
                           let second = StatsClick.isSecond && clicked == item.id
                           clicked = second ? nil : item.id
                           return second
                       },
                       choose: {
                           selection.point(at: item.id)
                           selection.actionsOpen = false
                           typing = true
                       },
                       run: {
                           selection.point(at: item.id)
                           // A click on the row's switch took the keys.
                           typing = true
                           run(item.opens, item)
                       })
    }

    private var foot: some View {
        HStack(spacing: Theme.Space.s4) {
            hint(["↑", "↓"], "Move")
            if !results.sections.isEmpty, (chosen?.sideActions.count ?? 0) > 1 { hint(["→"], "More actions") }
            Spacer(minLength: 0)
            Button(action: dismiss) { hint(["esc"], "Close") }.buttonStyle(.handPlain).accessibilityLabel("Close")
        }
        .padding(.horizontal, Theme.Space.s4).frame(height: BoardLayout.Search.foot)
    }

    private func hint(_ keys: [String], _ words: String) -> some View {
        HStack(spacing: Theme.Space.s1) {
            ForEach(keys, id: \.self) { SearchKeyCap(key: $0) }
            Text(verbatim: words).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).padding(.leading, Theme.Space.s1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A result beside the detail: mark, title, line, and its figure or its switch.
private struct SearchPanelRow: View {
    let item: SearchItem
    let query: String
    /// A word an empty answer offers has no detail beside it: one click types it.
    let isTry: Bool
    let selected: Bool
    /// Whether this click is the second of a double click on this row.
    let isSecond: () -> Bool
    let choose: () -> Void
    let run: () -> Void
    @State private var hovering = false
    @Environment(\.lookMaterial) private var material

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous)
        HStack(spacing: Theme.Space.s3) {
            SearchPanelMark(mark: item.mark, size: Theme.LookSize.searchPanelMark, glyph: .medium, radius: Theme.Radius.control)
            VStack(alignment: .leading, spacing: 0) {
                // The name leads its line by size, weight and tone, also on the selection fill, where the muted grey still reads at 4.8:1.
                Text(SearchHighlight.attributed(item.title, query: query, step: .lead, weight: .value, base: Theme.Look.ink, matched: Theme.Look.ink))
                    .lineLimit(1).truncationMode(.tail).mayCutOff()
                if let detail = item.detail {
                    Text(verbatim: detail).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail).mayCutOff()
                }
            }
            Spacer(minLength: Theme.Space.s2)
            if let on = item.isOn {
                Toggle(item.title, isOn: Binding(get: { on }, set: { _ in run() })).labelsHidden().toggleStyle(SettingsSwitchStyle()).fixedSize()
            } else if let value = item.value {
                Text(verbatim: value).font(.scaled(.body)).monospacedDigit().foregroundStyle(Theme.Look.ink2).lineLimit(1).fixedSize()
            }
        }
        .padding(.horizontal, Theme.Space.s3).frame(height: Theme.LookSize.searchRow)
        .background(selected ? Theme.Selection.pickRow : hovering ? Theme.Look.hover(material) : .clear, in: shape)
        .padding(.horizontal, Theme.Space.s2)
        .contentShape(shape).handCursor()
        .onTapGesture {
            let second = isSecond()
            if isTry { if !second { run() } } else if !second { choose() } else if item.isOn == nil { run() }
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.title, item.detail, item.value].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(item.isOn.map { $0 ? "On" : "Off" } ?? "")
        .accessibilityHint(item.opens.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, run)
    }
}

/// The mark in front of a result, and at its detail's head: an app's or a tool's own logo, everything else its glyph on a flat grey tile, so
/// logos alone have colour.
private struct SearchPanelMark: View {
    let mark: SearchMark
    let size: CGFloat
    let glyph: TypeScale.Icon
    let radius: CGFloat

    var body: some View {
        switch mark {
        case .app(let path): StatsRowIconView(icon: .item(.app(bundlePath: path)), size: size).accessibilityHidden(true)
        case .tool(let tool): StatsRowIconView(icon: .tool(tool), size: size).accessibilityHidden(true)
        case .process: tile(.symbol("cpu"))
        case .port: tile(.symbol("arrow.up.arrow.down"))
        case .settings(let section): tile(.symbol(section.symbol))
        case .page(let screen): tile(screen.glyph)
        case .command(let glyph): tile(glyph)
        }
    }

    private func tile(_ mark: Glyph) -> some View {
        GlyphImage(mark, icon: glyph, weight: .medium).foregroundStyle(Theme.Look.ink)
            .frame(width: size, height: size)
            .background(Theme.Look.well, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// The chosen result: what it is, its facts, and at the foot what ↵ does over everything else that can be done with it.
private struct SearchDetailView: View {
    let item: SearchItem
    /// The action the arrow keys are on; nil while they are in the list.
    let picked: Int?
    let run: (SearchAction) -> Void
    @Environment(\.lookMaterial) private var material
    /// Once a scan has stopped, Scan Again stands where Stop Scanning was: a double-click on Stop must not press it.
    @State private var stopped = StopClickGuard()

    private func press(_ action: SearchAction) {
        guard stopped.takesStop(interval: NSEvent.doubleClickInterval) else { return }
        if case .run(.stopSmartClean, _) = action { stopped.started() }
        run(action)
    }

    var body: some View {
        let about = item.about ?? SearchDetail(title: item.title, status: item.detail)
        let actions = item.sideActions
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s3) {
                SearchPanelMark(mark: item.mark, size: Theme.LookSize.searchDetailMark, glyph: .large, radius: Theme.Radius.group)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: about.title).font(.scaled(.heading, .title)).foregroundStyle(Theme.Look.ink).lineLimit(2).mayCutOff()
                    if let status = about.status {
                        Text(verbatim: status).font(.scaled(.body)).foregroundStyle(Theme.Look.ink3).lineLimit(2).mayCutOff()
                    }
                }
            }
            .padding(.bottom, Theme.Space.s3)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader).layoutPriority(2)
            // In the smallest window the actions stay whole, and what is said of the result gives way.
            ViewThatFits(in: .vertical) {
                told(about, about.facts.count, note: about.note)
                told(about, about.facts.count, note: nil)
                told(about, Self.leastFacts + 2, note: nil)
                told(about, Self.leastFacts + 1, note: nil)
                told(about, Self.leastFacts, note: nil)
                Color.clear
            }
            .layoutPriority(1)
            Spacer(minLength: Theme.Space.s3)
            VStack(alignment: .leading, spacing: 0) {
                SearchPrimaryButton(title: actions[0].title, lit: picked == 0) { press(actions[0]) }
                    .padding(.bottom, Theme.Space.s1)
                ForEach(Array(actions.enumerated().dropFirst()), id: \.offset) { index, action in
                    SearchActionRow(action: action, picked: picked == index) { press(action) }
                }
            }
            .layoutPriority(2)
        }
        .padding(.horizontal, Theme.Space.s4).padding(.top, Theme.Space.s4).padding(.bottom, Theme.Space.s3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Named, or macOS rounds it as the panel around it.
        .background(Theme.Look.hover(material), in: Rectangle())
    }

    private static let leastFacts = 2

    private func told(_ about: SearchDetail, _ count: Int, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let meter = about.meter { SearchMeterView(meter: meter).padding(.bottom, Theme.Space.s3) }
            ForEach(Array(about.facts.prefix(count).enumerated()), id: \.offset) { fact($0.element) }
            if let note {
                Text(verbatim: note).font(.scaled(.body)).foregroundStyle(Theme.Look.ink3).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Theme.Space.s2)
            }
        }
    }

    private func fact(_ fact: SearchFact) -> some View {
        VStack(spacing: 0) {
            SearchRule()
            HStack(spacing: Theme.Space.s2) {
                if let symbol = fact.symbol {
                    Image(systemName: symbol).font(.icon(.small)).foregroundStyle(Theme.Look.ink2).frame(width: Theme.LookSize.logo).accessibilityHidden(true)
                }
                Text(verbatim: fact.label).foregroundStyle(Theme.Look.ink3).lineLimit(1).mayCutOff()
                Spacer(minLength: 0)
                Text(verbatim: fact.value).fontWeight(.medium).monospacedDigit().foregroundStyle(Theme.Look.ink).lineLimit(1).layoutPriority(1).mayCutOff()
            }
            .font(.scaled(.body)).frame(height: Theme.LookSize.searchFact)
        }
        .accessibilityElement(children: .combine)
    }
}

/// How far a clean gets to the free space asked for (D371): gray for what is free now, green for what would be freed, a tick at the goal.
private struct SearchMeterView: View {
    let meter: SearchMeter

    var body: some View {
        let words = HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            Text(verbatim: meter.from).foregroundStyle(Theme.Look.ink3)
            Spacer(minLength: 0)
            Text(verbatim: meter.to).fontWeight(.medium).foregroundStyle(Theme.Look.ink)
        }
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            GeometryReader { geometry in
                let width = geometry.size.width
                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        Rectangle().fill(Theme.Look.ink3).frame(width: width * meter.now)
                        Rectangle().fill(Theme.Look.Board.cleanable).frame(width: width * meter.gain)
                        Spacer(minLength: 0)
                    }
                    .frame(height: BoardLayout.sheetBar)
                    .background(Theme.Look.Board.free)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Look.Board.barRadius))
                    Rectangle().fill(Theme.Look.ink).frame(width: 2, height: geometry.size.height).offset(x: width * meter.goal - 1)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: BoardLayout.sheetBar * 2)
            words.font(.scaled(.body)).monospacedDigit().lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What ↵ does: the panel's one filled button.
private struct SearchPrimaryButton: View {
    let title: String
    let lit: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.s2) {
                Text(verbatim: title).font(.scaled(.label, .title)).foregroundStyle(Theme.forwardInk).lineLimit(1)
                Text(verbatim: "↵").font(.scaled(.caption)).foregroundStyle(Theme.forwardInk).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity).frame(height: Theme.LookSize.searchPrimary)
            .background(hovering || lit ? Theme.forwardHover : Theme.forwardFill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.handPlain).onHover { hovering = $0 }
        .accessibilityLabel(title)
    }
}

/// One of the other actions, Force Quit in the destructive tone.
private struct SearchActionRow: View {
    let action: SearchAction
    let picked: Bool
    let run: () -> Void
    @State private var hovering = false
    @Environment(\.lookMaterial) private var material

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
        Button(action: run) {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: action.symbol).font(.icon(.small)).frame(width: Theme.LookSize.logo)
                    .foregroundStyle(action.isDestructive ? Theme.critical.text : Theme.Look.ink3)
                Text(verbatim: action.title).font(.scaled(.label)).foregroundStyle(action.isDestructive ? Theme.critical.text : Theme.Look.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Space.s2).frame(height: Theme.LookSize.searchAction)
            .background(picked ? Theme.Selection.pickRow : hovering ? Theme.Look.hover(material) : .clear, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.handPlain).onHover { hovering = $0 }
        .accessibilityLabel(action.title)
    }
}

private struct SearchRule: View {
    var body: some View { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
}

extension SearchAction {
    /// One symbol per action, each with one meaning.
    var symbol: String {
        switch self {
        case .open, .openPage, .showIn, .openSettings: "arrow.up.right"
        case .quit: "power"
        case .forceQuit: "xmark.circle"
        case .copyPID: "doc.on.doc"
        case .revealInFinder: "folder"
        case .openRepo: "arrow.triangle.branch"
        case .run(let command, _):
            switch command {
            case .uninstall, .emptyTrash: "trash"
            case .updateApps, .updateApp: "arrow.down.circle"
            case .scanSmartClean, .scanEverything, .scan, .scanForGoal: "viewfinder"
            case .stopSmartClean: "stop.circle"
            case .turn, .turnLoginItem: "power"
            case .settings: "slider.horizontal.3"
            case .reviewSmartClean, .reviewGroup, .reviewForGoal, .editBoard, .type: "arrow.up.right"
            }
        }
    }
}
