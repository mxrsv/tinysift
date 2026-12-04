import AppKit
import SwiftUI

extension View {
    /// A card of the stats pages: the new look's card.
    func statsSurface() -> some View { modifier(StatsSurface()) }

    /// Click, Tab with Return or Space, and VoiceOver all do `action`. Keyboard focus tints the control, never a ring: focus a
    /// click gave stays untinted until focus leaves or a key is pressed, even after the pointer has moved away.
    /// `focusTint` is for a control whose face is too light or dark for the usual tint to show. `focusShown` hears when the keyboard
    /// tint shows or goes, for a control that adds a second cue of its own (a heavier label), since a tint alone can be faint.
    /// `onDoubleClick`: the second click of a double click does this instead of `action` (the first click has done `action` already).
    func statsActivatable(cornerRadius: CGFloat, focusTint: Color = Theme.Look.focus(.solid), focusShown: ((Bool) -> Void)? = nil,
                          onReturn: (() -> Void)? = nil, onDoubleClick: (() -> Void)? = nil, action: @escaping () -> Void) -> some View {
        modifier(StatsActivatable<Int>(cornerRadius: cornerRadius, focusTint: focusTint, focusShown: focusShown, action: action,
                                       onReturn: onReturn, onDoubleClick: onDoubleClick))
    }

    /// The same control, its focus bound to `focus` as `id`, so the arrow keys can move focus from one control of a group to the next
    /// (a list's rows, a segmented control's steps), as `StatsList` moves its `focusedRow`.
    func statsActivatable<ID: Hashable>(cornerRadius: CGFloat, focusTint: Color = Theme.Look.focus(.solid), focus: FocusState<ID?>.Binding, id: ID,
                                        focusShown: ((Bool) -> Void)? = nil, onReturn: (() -> Void)? = nil,
                                        onDoubleClick: (() -> Void)? = nil, action: @escaping () -> Void) -> some View {
        modifier(StatsActivatable(cornerRadius: cornerRadius, focusTint: focusTint, focusShown: focusShown, action: action, keyed: (focus, id),
                                  onReturn: onReturn, onDoubleClick: onDoubleClick))
    }
}

private struct StatsActivatable<ID: Hashable>: ViewModifier {
    let cornerRadius: CGFloat
    let focusTint: Color
    var focusShown: ((Bool) -> Void)?
    let action: () -> Void
    /// A focus shared with the control's group; nil keeps the control's own.
    var keyed: (binding: FocusState<ID?>.Binding, id: ID)?
    /// Return does this instead of `action` (Storage: a click picks a folder, Return opens it, NL-U51); nil: Return is `action`.
    var onReturn: (() -> Void)?
    /// The second click of a double click does this instead of `action`.
    var onDoubleClick: (() -> Void)?
    @State private var hovering = false
    @State private var clicked = false
    @FocusState private var own: Bool

    private var focused: Bool { keyed.map { $0.binding.wrappedValue == $0.id } ?? own }

    /// The click under way is the second of a double click. It is read from the event, so a single click acts at once: a
    /// `TapGesture(count: 2)` beside the single tap, even a simultaneous one, held every single click about 350 ms for a second click
    /// that never came (measured 2026-11-28). A key press or VoiceOver is never a second click.
    private static var secondClick: Bool {
        guard let event = NSApp.currentEvent, event.type == .leftMouseDown || event.type == .leftMouseUp else { return false }
        return event.clickCount >= 2
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        content.contentShape(shape).handCursor()
            .onTapGesture {
                clicked = true
                if let onDoubleClick, Self.secondClick { onDoubleClick() } else { action() }
            }
            .onHover { hovering = $0 }
            .focusable().focusEffectDisabled()
            .modifier(StatsFocusBinding(keyed: keyed, own: $own))
            .onChange(of: focused) { _, now in if !now { clicked = false } }
            .onKeyPress(keys: [.return, .space]) { press in
                clicked = false
                if press.key == .return, let onReturn { onReturn() } else { action() }
                return .handled
            }
            .overlay { if focused && !hovering && !clicked { shape.fill(focusTint).allowsHitTesting(false) } }
            .onChange(of: focused && !hovering && !clicked) { _, shown in focusShown?(shown) }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
    }
}

/// Binds a focusable control to its group's focus, or to its own.
private struct StatsFocusBinding<ID: Hashable>: ViewModifier {
    let keyed: (binding: FocusState<ID?>.Binding, id: ID)?
    let own: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        if let keyed { content.focused(keyed.binding, equals: keyed.id) } else { content.focused(own) }
    }
}

/// Mutually exclusive words on a soft track: the list's sort, and the `Limits` and `Sessions` tabs.
struct StatsChipGroup<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let title: String
        var id: Value { value }
    }

    let label: String
    let options: [Option]
    @Binding var selection: Value
    var horizontalPadding: CGFloat = 10
    var verticalPadding: CGFloat = 3
    var cornerRadius: CGFloat = 5
    /// The new look's range control draws a step at this height and width, as `LookRangeControl` does; false is a chip group's own.
    var lookRange = false
    /// The new look's range control's height: look v2's toolbar passes `LookToolbarLayout.control`.
    var lookRangeHeight = Theme.LookSize.control

    @ViewBuilder var body: some View {
        if lookRange {
            LookSegmented(items: options.map { .init(id: $0.value, title: $0.title) }, picked: selection, label: label,
                          height: lookRangeHeight, minWidth: LookRangeControl.stepWidth, font: .body) { selection = $0 }
        } else {
            LookSegmented(items: options.map { .init(id: $0.value, title: $0.title) }, picked: selection, label: label) { selection = $0 }
        }
    }
}

/// The chart's range, top right on every chart.
struct StatsRangeControl: View {
    @Binding var selection: StatsRange
    /// The step's height in the new look (`LookToolbarLayout.control` on look v2's toolbar).
    var height = Theme.LookSize.control

    var body: some View {
        StatsChipGroup(label: "Chart range",
                       options: StatsRange.allCases.map { .init(value: $0, title: $0.rawValue) },
                       selection: $selection, horizontalPadding: 11, verticalPadding: 4, cornerRadius: 6, lookRange: true, lookRangeHeight: height)
    }
}

/// Filters the list beside it. ⌘F reaches it from anywhere in the window; Escape clears it.
struct StatsSearchField: View {
    @Binding var text: String
    var prompt = "Name, PID, repo"
    @FocusState private var focused: Bool
    private static let width: CGFloat = 128

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7)
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass").font(.icon(.small)).accessibilityHidden(true)
            TextField(prompt, text: $text).textFieldStyle(.plain).font(.scaled(.caption)).foregroundStyle(Theme.text)
                .focused($focused).accessibilityLabel("Filter this list")
                .onExitCommand { text = "" }
            if text.isEmpty {
                Text("⌘F").font(.scaled(.micro, weight: .medium)).accessibilityHidden(true)
            } else {
                Button { text = "" } label: { Image(systemName: "xmark").font(.icon(.micro, weight: .semibold)) }
                    .buttonStyle(.handPlain).accessibilityLabel("Clear")
            }
        }
        .foregroundStyle(Theme.textMuted)
        .padding(.horizontal, Theme.Space.s2).frame(width: Self.width, height: 26)
        .background(focused ? Theme.Selection.hover : Theme.Soft.field, in: shape)
        .background(MenuShortcut(key: "f", disabled: false) { focused = true })
    }
}

/// `⋯` keeps its glyph and takes a fill only on hover or focus. Its items are the page's, with the existing guards.
struct StatsMoreMenu<Items: View>: View {
    let label: String
    @ViewBuilder var items: Items
    @State private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        let lit = hovering || focused
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        Menu { items } label: {
            // The new look's round icon face; a hover or focus fills it with the look's hover tint.
            LookIconFace(symbol: "ellipsis")
                .background { if lit { shape.fill(Theme.Look.hover) } }
                .contentShape(shape)
        }
        .moreMenuStyle()
        .focused($focused)
        .onHover { hovering = $0 }
        .accessibilityLabel(label)
    }
}

private struct StatsSurface: ViewModifier {
    func body(content: Content) -> some View { content.lookCard() }
}
