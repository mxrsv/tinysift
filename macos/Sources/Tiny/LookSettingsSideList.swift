import SwiftUI

// Settings' sections as a list beside the page (spec 2026-12-13-widget-board, D282): each section's symbol beside its name, in
// `SettingsSection` order, on the leading edge of the main window's Settings tab.
//
// Public API
//   LookSettingsSideList(sections:selected:focus:select:)
//       ↑ ↓ move between sections (the ends hold) and the section takes keyboard focus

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
    }
}
