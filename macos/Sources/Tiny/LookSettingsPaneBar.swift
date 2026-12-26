import SwiftUI

// Settings' pane bar (LV-N1; plan task 15;
// Settings, owner items 42 and 43). Mock, page
// `settings` (`.panes`: one tile per pane, its symbol above its name, the current one a card). Drawn above the pane; the panes' content
// and controls are the app's own.
//
// Public API
//   LookSettingsPaneBar(sections:selected:focus:select:)
//       one tile per listed pane in `SettingsSection` order, centred under the title bar; ← → move between panes (the ends hold) and
//       the pane takes keyboard focus. At a width the tiles do not fit (the 720 pt minimum with every pane listed
//       and a larger type factor) the same row scrolls sideways, keeping the picked pane in view.
//   LookSettingsSideList(sections:selected:focus:select:)
//       the same panes as a list, for Settings in the main window's tab (D282): its symbol beside its name, ↑ ↓ between panes
//   View.lookSettingsTitle(_:)   the window title names the pane (the mock's title bar)

/// The window's title is the pane's name (mock `.tl b`); the page does not repeat it above its groups.
private struct LookSettingsTitle: ViewModifier {
    let title: String

    func body(content: Content) -> some View {
        content.navigationTitle(title)
    }
}

extension View {
    func lookSettingsTitle(_ title: String) -> some View { modifier(LookSettingsTitle(title: title)) }
}

struct LookSettingsPaneBar: View {
    let sections: [SettingsSection]
    let selected: SettingsSection
    var focus: FocusState<SettingsSection?>.Binding
    let select: (SettingsSection) -> Void

    private var row: some View {
        HStack(spacing: Theme.Space.s1) {
            ForEach(sections, id: \.self) { section in
                LookSettingsPaneTile(section: section, selected: section == selected, focus: focus) { select(section) }
                    .id(section)
            }
        }
        .padding(.horizontal, Theme.Space.s3)
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row.frame(maxWidth: .infinity)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) { row }
                    .onAppear { proxy.scrollTo(selected, anchor: .center) }
                    .onChange(of: selected) { _, now in proxy.scrollTo(now, anchor: .center) }
            }
        }
        .padding(.top, Theme.Space.s1).padding(.bottom, Theme.Space.s3)
        .accessibilityElement(children: .contain).accessibilityLabel("Settings panes")
        .onMoveCommand(perform: move)
    }

    private func move(_ direction: MoveCommandDirection) {
        let forward: Bool
        switch direction {
        case .left: forward = false
        case .right: forward = true
        default: return
        }
        guard let next = SettingsSection.neighbour(of: focus.wrappedValue ?? selected, in: sections, forward: forward) else { return }
        select(next)
    }
}

/// One pane: its symbol over its name, the picked one a card with the brighter ink; the pointer tints any tile, and keyboard focus tints
/// it with the focus step, never a ring. It is a `statsActivatable` control bound to the bar's focus, so Tab reaches it and ← → move
/// between tiles without Full Keyboard Access, which a plain `Button` is not given. VoiceOver reads it as one selected or unselected button.
private struct LookSettingsPaneTile: View {
    let section: SettingsSection
    let selected: Bool
    var focus: FocusState<SettingsSection?>.Binding
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.lookMaterial) private var material

    /// The current pane: white 11% in Default (mock `.panes span.cur`, `#ffffff1c`); a card on Liquid Glass, which has its own rim.
    @ViewBuilder private func selectedFill(_ shape: RoundedRectangle) -> some View {
        if material == .glass { Color.clear.lookSurface(.card, in: shape) } else { shape.fill(Theme.Look.pickFill) }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        VStack(spacing: Theme.Space.s1) {
            // One box for every symbol, so the names sit on one line whatever each symbol's height.
            Image(systemName: section.symbol).font(.icon(.medium, .value))
                .frame(height: Theme.Space.s5)
            // Mock `.panes span` (index.html:433-435): 10.8 Regular, `ink3` (`ink2` on glass), the current one `ink` on white 11%.
            Text(section.title).font(.scaled(.caption, .text)).lineLimit(1).fixedSize()
        }
        .foregroundStyle(selected ? Theme.Look.ink : Theme.Look.stepInk(material))
        .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s2)
        .background { if selected { selectedFill(shape) } }
        .background { if !selected && hovering { shape.fill(Theme.Look.hover(material)) } }
        .contentShape(shape)
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: Theme.Radius.control, focusTint: Theme.Look.focus(material), focus: focus, id: section, action: action)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(section.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// The sections as a list beside the page, in the main window's Settings tab (D282): 34 pt rows, the picked one filled and semibold.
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

/// One row, activated and focused as a pane tile is (`LookSettingsPaneTile`).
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
    }
}
