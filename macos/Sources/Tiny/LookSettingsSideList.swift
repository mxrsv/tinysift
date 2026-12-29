import SwiftUI

// Settings' sections as a list beside the page (spec 2026-12-13-widget-board, D282): each section's symbol beside its name, in
// `SettingsSection` order, on the leading edge of the main window's Settings tab.
//
// Public API
//   LookSettingsSideList(sections:selected:focus:select:)
//       ↑ ↓ move between sections (the ends hold) and the section takes keyboard focus
//   LookSettingsSearch(query:results:chosen:choose:) { list }
//       a field over the list, which its matching rows replace while something is typed (settings-redesign S5)

/// 34 pt rows, the picked one filled and semibold.
struct LookSettingsSideList: View {
    let sections: [SettingsSection]
    let selected: SettingsSection
    var focus: FocusState<SettingsSection?>.Binding
    let select: (SettingsSection) -> Void

    var body: some View {
        VStack(spacing: SettingsStyle.noteGap) {
            ForEach(sections, id: \.self) { section in
                LookSettingsSideRow(section: section, selected: section == selected, focus: focus) { select(section) }
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Settings sections")
        .onMoveCommand(perform: move)
    }

    private func move(_ direction: MoveCommandDirection) {
        guard direction == .up || direction == .down,
              let next = SettingsSection.neighbour(of: focus.wrappedValue ?? selected, in: sections, forward: direction == .down) else { return }
        select(next)
    }
}

/// One row: the pointer tints it, and keyboard focus tints it with the focus step, never a ring. It is a `statsActivatable` control bound to
/// the list's focus, so Tab reaches it and ↑ ↓ move between rows without Full Keyboard Access, which a plain `Button` is not given.
private struct LookSettingsSideRow: View {
    let section: SettingsSection
    let selected: Bool
    var focus: FocusState<SettingsSection?>.Binding
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.lookMaterial) private var material

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: section.symbol).font(.icon(.medium, .value)).frame(width: SettingsStyle.rowIcon)
            Text(section.title).font(.scaled(.label, selected ? .title : .text)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .foregroundStyle(selected ? Theme.Look.ink : Theme.Look.stepInk(material))
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Theme.LookSize.sidebarRow)
        .background { if selected { shape.fill(Theme.Look.pickFill) } }
        .background { if !selected && hovering { shape.fill(Theme.Look.hover(material)) } }
        .contentShape(shape)
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: Theme.Radius.control, focusTint: Theme.Look.focus(material), focus: focus, id: section, action: action)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(section.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        // `children: .ignore` drops the control's own press.
        .accessibilityAction(.default, action)
    }
}

/// S5: Return opens the first match, ↑ ↓ move between the matches, Esc clears the field and brings the sections back.
struct LookSettingsSearch<Sections: View>: View {
    @Binding var query: String
    let results: [SearchWords.Setting]
    let chosen: SearchWords.Setting?
    let choose: (SearchWords.Setting) -> Void
    @ViewBuilder let sections: Sections
    @FocusState private var focused: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            LookField(text: $query, prompt: SettingsSearch.prompt, symbol: "magnifyingglass") {
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").font(.icon(.small)) }
                        .buttonStyle(.handPlain).accessibilityLabel("Clear search")
                }
            }
                .onSubmit { if let first = results.first { choose(first) } }
                .onKeyPress(.downArrow) {
                    guard !results.isEmpty else { return .ignored }
                    focused = 0
                    return .handled
                }
                .onExitCommand(perform: query.isEmpty ? nil : { query = "" })
            if query.trimmingCharacters(in: .whitespaces).isEmpty { sections } else { matches }
        }
    }

    @ViewBuilder private var matches: some View {
        if results.isEmpty {
            Text(SettingsSearch.none).font(.scaled(.label)).foregroundStyle(Theme.Look.ink3).padding(.horizontal, Theme.Space.s2)
        } else {
            ScrollView {
                VStack(spacing: SettingsStyle.noteGap) {
                    ForEach(Array(results.enumerated()), id: \.offset) { index, result in
                        LookSettingsMatch(result: result, selected: result == chosen, focus: $focused, index: index) { choose(result) }
                    }
                }
            }
            .scrollIndicators(.never)
            .accessibilityElement(children: .contain).accessibilityLabel("Matching settings")
            .onMoveCommand(perform: move)
            .onExitCommand { query = "" }
        }
    }

    private func move(_ direction: MoveCommandDirection) {
        guard direction == .up || direction == .down, let now = focused else { return }
        focused = min(max(now + (direction == .down ? 1 : -1), 0), results.count - 1)
    }
}

/// One match: the row's title, whole, over the section it is in.
private struct LookSettingsMatch: View {
    let result: SearchWords.Setting
    let selected: Bool
    var focus: FocusState<Int?>.Binding
    let index: Int
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.lookMaterial) private var material

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        VStack(alignment: .leading, spacing: SettingsStyle.noteGap) {
            Text(result.title).font(.scaled(.label)).foregroundStyle(Theme.Look.ink).fixedSize(horizontal: false, vertical: true)
            if result.title != result.section.title {
                Text(result.section.title).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1)
        .background { if selected { shape.fill(Theme.Look.pickFill) } }
        .background { if !selected && hovering { shape.fill(Theme.Look.hover(material)) } }
        .contentShape(shape)
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: Theme.Radius.control, focusTint: Theme.Look.focus(material), focus: focus, id: index, action: action)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(result.title), \(result.section.title)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        // `children: .ignore` drops the control's own press.
        .accessibilityAction(.default, action)
    }
}
