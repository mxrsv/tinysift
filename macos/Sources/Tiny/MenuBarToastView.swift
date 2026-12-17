import SwiftUI

/// The toast's face (spec menubar-toasts T4, T5; render "TinySift — Menu Bar — Toasts"): the reading's icon in the alert's tone, the
/// alert's name, and one line whose figure takes the tone, on the board popover's dark fill. The whole toast is the control: no button,
/// no action word, and the hand over it. Always dark, whatever the menu bar.
struct MenuBarToastView: View {
    let toast: MenuBarToast
    /// What a click opens, for VoiceOver (`AlertTarget.place`).
    var place = ""
    var open: () -> Void = {}
    /// The pointer came onto the toast (`true`) or left it: its timer pauses meanwhile (T5).
    var hover: (Bool) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.s2) {
            icon
            VStack(alignment: .leading, spacing: MenuBarToastLayout.lineGap) {
                Text(toast.title).font(.scaled(.body, .title)).foregroundStyle(Theme.Look.Board.value)
                line
            }
            .fixedSize()
        }
        .padding(Theme.Space.s3)
        .background(Theme.Look.Board.popover)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .firstClickOpens()
        .onHover(perform: hover)
        .handCursor()
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(toast.spoken)
        .accessibilityHint(place.isEmpty ? "" : "Opens \(place)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
    }

    /// The icon in the tone; a scan's is quiet, since a scan that found space is no warning (DESIGN.md: green marks only the total).
    @ViewBuilder private var icon: some View {
        let tint = toast.severity?.lookInk ?? Theme.Look.Board.label
        switch toast.icon {
        case .symbol(let name): Image(systemName: name).font(.icon(.medium)).foregroundStyle(tint).accessibilityHidden(true)
        case .tool(let tool): ToolMark(tool: tool, size: MenuBarToastLayout.logo).foregroundStyle(tint)
        case .broom: BroomGlyph(icon: .medium).foregroundStyle(tint).accessibilityHidden(true)
        }
    }

    /// `before`, the figure in the tone, `after`. A long tool or account name is the only part that may cut (`mayCutOff`), never a figure.
    private var line: some View {
        let figureTone = toast.severity?.lookInk ?? Theme.Look.Board.cleanable
        return (Text(toast.before) + Text(toast.figure).font(Theme.number(.caption)).foregroundStyle(figureTone) + Text(toast.after))
            .font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
            .lineLimit(1)
    }
}

/// The toast's few sizes that no token names.
enum MenuBarToastLayout {
    /// Between the title and the line.
    static let lineGap: CGFloat = 2
    /// The agent's logo, as tall as a medium symbol.
    static var logo: CGFloat { TypeScale.size(.body) }
    /// How long a toast stays on screen while the pointer is not on it (T5).
    static let duration: Duration = .seconds(6)
}

extension View {
    /// The toast's first click acts while another app is in front, so one click opens the alert's place (AC4). macOS 14 has no way to
    /// say so from SwiftUI: there the first click brings TinySift forward and a second opens.
    @ViewBuilder fileprivate func firstClickOpens() -> some View {
        if #available(macOS 15, *) { allowsWindowActivationEvents(true) } else { self }
    }
}
