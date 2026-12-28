import SwiftUI

/// The search modal (SR1, mock `search.html`): a scrim over the window and a centred card of 640 pt with its own input, grouped
/// results, an action bar naming the chosen result, and ⌘K's list over the bar. It holds no data and starts nothing: `SearchModal`
/// feeds it the ranked results and the keys; a scene feeds it a fixture. Layout only; every surface and tone is a shared token.
struct SearchModalView: View {
    @Binding var query: String
    let results: SearchResults
    @Binding var selection: SearchSelection
    let run: (SearchAction, SearchItem) -> Void
    let dismiss: () -> Void
    @FocusState private var inputFocused: Bool
    @State private var listHeight = SearchModalView.listHeights.lowerBound

    static let width: CGFloat = 640
    /// The card hangs this far below the window's top edge.
    static let topInset: CGFloat = 92
    static let inputHeight: CGFloat = 44
    static let barHeight: CGFloat = 40
    static let listHeights: ClosedRange<CGFloat> = 220...408
    private static let emptyHeight: CGFloat = 200

    private var ids: [String] { results.items.map(\.id) }

    private var chosen: SearchItem? {
        selection.index(in: ids).map { results.items[$0] }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.scrim.contentShape(Rectangle()).onTapGesture(perform: dismiss).accessibilityHidden(true)
            card.padding(.top, Self.topInset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: query) { selection.queryChanged() }
        .task { inputFocused = true }
        // Focus stays in the field, so VoiceOver hears neither the count nor the arrowed row unless they are spoken.
        .task(id: "\(query)|\(results.items.count)") { await announceCount() }
        .onChange(of: selection.selected) { _, id in if id != nil, let chosen { AccessibilityNotification.Announcement(chosen.title).post() } }
    }

    /// Spoken once typing pauses: a new keystroke cancels the wait.
    private func announceCount() async {
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled, !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let count = results.items.count
        AccessibilityNotification.Announcement(count == 0 ? "No results" : count == 1 ? "1 result" : "\(count) results").post()
    }

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.group)
        return VStack(spacing: 0) {
            input
            rule
            list
            rule
            bar
        }
        .frame(width: Self.width)
        .lookSurface(.floating(.deep), in: shape, clips: true)
        .overlay(alignment: .bottomTrailing) {
            if selection.actionsOpen, let chosen {
                SearchActionsPanel(item: chosen, chosen: selection.actionIndex, choose: { run($0, chosen) },
                                   point: { selection.actionIndex = $0 })
                    .padding(.trailing, 10).padding(.bottom, Self.barHeight + 6)
            }
        }
        .lookCastShadow(radius: 24, y: 12)
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal).accessibilityLabel("Search")
    }

    private var rule: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }

    private var input: some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: "magnifyingglass").font(.icon(.medium, weight: .medium)).frame(width: 18)
                .foregroundStyle(Theme.textMuted).accessibilityHidden(true)
            TextField(SearchWordsSwitch.isOn ? "Search apps, sessions, pages, settings" : "Search apps, sessions, ports, pages", text: $query).textFieldStyle(.plain).font(.scaled(.lead))
                .foregroundStyle(Theme.text).focused($inputFocused)
                .accessibilityLabel(SearchWordsSwitch.isOn ? "Search apps, sessions, pages and settings" : "Search apps, sessions, ports and pages")
        }
        .padding(.horizontal, Theme.Space.s4).frame(height: Self.inputHeight)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    if results.sections.isEmpty {
                        Text("No results for “\(query.trimmingCharacters(in: .whitespaces))”").font(.scaled(.body))
                            .foregroundStyle(Theme.textMuted).frame(maxWidth: .infinity, minHeight: Self.emptyHeight)
                    } else {
                        ForEach(results.sections, id: \.group) { section in
                            SearchGroupHeader(title: section.group.title)
                            ForEach(section.items) { item in row(item).id(item.id) }
                        }
                    }
                }
                .padding(.top, Theme.Space.s1).padding(.bottom, Theme.Space.s2)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { listHeight = $0 }
            }
            .scrollIndicators(.never)
            .frame(height: min(max(listHeight, Self.listHeights.lowerBound), Self.listHeights.upperBound))
            .onChange(of: selection.selected) { if let id = selection.selected { proxy.scrollTo(id) } }
        }
    }

    private func row(_ item: SearchItem) -> some View {
        SearchResultRow(item: item, query: query, selected: item.id == chosen?.id,
                        choose: { selection.point(at: item.id); run(item.opens, item) }, point: { selection.point(at: item.id) })
    }

    private var bar: some View {
        HStack(spacing: Theme.Space.s2) {
            Spacer(minLength: 0)
            if let chosen {
                SearchBarButton(title: chosen.opens.title, keys: ["↵"]) { run(chosen.opens, chosen) }
                if chosen.offersActions {
                    Rectangle().fill(Theme.hairline).frame(width: 1, height: 16)
                    SearchBarButton(title: "Actions", keys: ["⌘", "K"]) { selection.toggleActions(hasResult: true) }
                }
            }
        }
        .padding(.leading, Theme.Space.s4).padding(.trailing, 10).frame(height: Self.barHeight)
    }
}

/// A button of the action bar: its words, then the keys that do the same.
private struct SearchBarButton: View {
    let title: String
    let keys: [String]
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        Button(action: action) {
            HStack(spacing: Theme.Space.s2) {
                Text(verbatim: title).font(.scaled(.caption)).foregroundStyle(Theme.text)
                HStack(spacing: Theme.Space.s1) { ForEach(keys, id: \.self) { SearchKeyCap(key: $0) } }
            }
            .padding(.horizontal, Theme.Space.s2).frame(height: 28)
            .background(hovering ? Theme.Soft.hover : .clear, in: shape).contentShape(shape)
        }
        .buttonStyle(.handPlain).onHover { hovering = $0 }
        .accessibilityLabel(title)
    }
}
