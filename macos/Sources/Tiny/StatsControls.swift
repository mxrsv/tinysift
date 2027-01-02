import AppKit
import SwiftUI

extension View {
    /// A card of the stats pages: the new look's card.
    func statsSurface() -> some View { modifier(StatsSurface()) }

    /// Click, Tab with Return or Space, and VoiceOver all do `action`. Keyboard focus tints the control, never a ring: focus a
    /// click gave stays untinted until a key moves focus or is pressed on the control, even after the pointer has moved away or a
    /// popover took the focus and gave it back (`ClickFocus`).
    /// `focusTint` is for a control whose face is too light or dark for the usual tint to show. `focusShown` hears when the keyboard
    /// tint shows or goes, for a control that adds a second cue of its own (a heavier label), since a tint alone can be faint.
    /// `onDoubleClick`: the second click of a double click does this instead of `action` (the first click has done `action` already).
    /// `onSpace`: Space does this instead of `action` (a row with a tick box: a click opens it, Space ticks it).
    func statsActivatable(cornerRadius: CGFloat, focusTint: Color = Theme.Look.focus(.solid), focusShown: ((Bool) -> Void)? = nil,
                          onSpace: (() -> Void)? = nil, onReturn: (() -> Void)? = nil, onDoubleClick: (() -> Void)? = nil, clickArea: AnyShape? = nil,
                          action: @escaping () -> Void) -> some View {
        modifier(StatsActivatable<Int>(cornerRadius: cornerRadius, focusTint: focusTint, focusShown: focusShown, action: action,
                                       onSpace: onSpace, onReturn: onReturn, onDoubleClick: onDoubleClick, clickArea: clickArea))
    }

    /// The same control, its focus bound to `focus` as `id`, so the arrow keys can move focus from one control of a group to the next
    /// (a list's rows, a segmented control's steps), as a list moves its focused row.
    func statsActivatable<ID: Hashable>(cornerRadius: CGFloat, focusTint: Color = Theme.Look.focus(.solid), focus: FocusState<ID?>.Binding, id: ID,
                                        focusShown: ((Bool) -> Void)? = nil, onSpace: (() -> Void)? = nil, onReturn: (() -> Void)? = nil,
                                        onDoubleClick: (() -> Void)? = nil, clickArea: AnyShape? = nil, action: @escaping () -> Void) -> some View {
        modifier(StatsActivatable(cornerRadius: cornerRadius, focusTint: focusTint, focusShown: focusShown, action: action, keyed: (focus, id),
                                  onSpace: onSpace, onReturn: onReturn, onDoubleClick: onDoubleClick, clickArea: clickArea))
    }

    /// One VoiceOver element that `press` works, for a control whose label says more, or less, than its texts do. An
    /// `accessibilityElement(children: .ignore)` after `statsActivatable` makes a new element and drops the control's own press, so
    /// VO+Space and Voice Control had nothing to run; `check-voiceover-press.py` fails that spelling. Pass what a click does, with the
    /// guards it has; a control disabled from outside is never pressed.
    func accessibilityPress(children: AccessibilityChildBehavior = .ignore, _ press: @escaping () -> Void) -> some View {
        modifier(AccessibilityPress(children: children, press: press))
    }
}

/// The click under way is the second of a double click. It is read from the event, so a single click acts at once: a
/// `TapGesture(count: 2)` beside the single tap, even a simultaneous one, held every single click about 350 ms for a second click
/// that never came (measured 2026-11-28). A key press or VoiceOver is never a second click.
@MainActor enum StatsClick {
    static var isSecond: Bool {
        guard let event = NSApp.currentEvent, event.type == .leftMouseDown || event.type == .leftMouseUp else { return false }
        return event.clickCount >= 2
    }

    /// The press under way repeats the one before it: the second of a double click, or a key held down.
    static var isRepeat: Bool {
        if let event = NSApp.currentEvent, event.type == .keyDown { return event.isARepeat }
        return isSecond
    }
}

private struct StatsActivatable<ID: Hashable>: ViewModifier {
    let cornerRadius: CGFloat
    let focusTint: Color
    var focusShown: ((Bool) -> Void)?
    let action: () -> Void
    /// A focus shared with the control's group; nil keeps the control's own.
    var keyed: (binding: FocusState<ID?>.Binding, id: ID)?
    var onSpace: (() -> Void)?
    /// Return does this instead of `action` (Storage: a click picks a folder, Return opens it, NL-U51); nil: Return is `action`.
    var onReturn: (() -> Void)?
    /// The second click of a double click does this instead of `action`.
    var onDoubleClick: (() -> Void)?
    /// Where a click counts, when that is less than the whole control (a running Smart Clean tile's Stop); the keys and VoiceOver keep the
    /// whole control.
    var clickArea: AnyShape?
    @State private var hovering = false
    @State private var click = ClickFocus()
    @FocusState private var own: Bool

    private var focused: Bool { keyed.map { $0.binding.wrappedValue == $0.id } ?? own }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        content.contentShape(clickArea ?? AnyShape(shape)).handCursor()
            .onTapGesture {
                click.clicked()
                if let onDoubleClick, StatsClick.isSecond { onDoubleClick() } else { action() }
            }
            .onHover { hovering = $0 }
            .focusable().focusEffectDisabled()
            .modifier(StatsFocusBinding(keyed: keyed, own: $own))
            .onChange(of: focused) { _, now in if now { click.focusGained(by: .init(NSApp.currentEvent)) } }
            .onKeyPress(keys: [.return, .space]) { press in
                click.keyPressed()
                if press.key == .return, let onReturn { onReturn() }
                else if press.key == .space, let onSpace { onSpace() }
                else { action() }
                return .handled
            }
            .overlay { if focused && !hovering && !click.fromClick { shape.fill(focusTint).allowsHitTesting(false) } }
            .onChange(of: focused && !hovering && !click.fromClick) { _, shown in focusShown?(shown) }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
    }
}

private struct AccessibilityPress: ViewModifier {
    let children: AccessibilityChildBehavior
    let press: () -> Void
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        content.accessibilityElement(children: children).accessibilityAction(.default) { if enabled { press() } }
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
