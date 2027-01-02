import SwiftUI

// The board's small movements (spec 2026-12-13-widget-board, D299; DESIGN.md "Motion"): hover and press on its buttons, bars that glide, a list
// that fades in when its level changes. None of it moves under reduced motion, where a press only dims.
//
// Public API
//   BoardMotion.quick(_:) / base(_:)   the token to animate with, nil when nothing should move; the argument is Reduce Motion
//   .boardButton                       a board button's style: the hand, and a press that scales it down
//   boardLevelFade(_:)                 fades a list in when the level it shows changes

enum BoardMotion {
    static func quick(_ reduceMotion: Bool) -> Animation? { reduceMotion ? nil : Theme.Motion.quick }
    static func base(_ reduceMotion: Bool) -> Animation? { reduceMotion ? nil : Theme.Motion.base }
}

struct BoardButtonStyle: PrimitiveButtonStyle {
    /// A press dims under reduced motion. Not the blue button's, whose shade changes anyway.
    var dims = true

    func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(BoardPressStyle(dims: dims)).handCursor()
    }
}

extension PrimitiveButtonStyle where Self == BoardButtonStyle {
    static var boardButton: Self { BoardButtonStyle() }
}

private struct BoardPressStyle: ButtonStyle {
    let dims: Bool

    func makeBody(configuration: Configuration) -> some View { BoardPressFace(configuration: configuration, dims: dims) }
}

private struct BoardPressFace: View {
    let configuration: ButtonStyleConfiguration
    let dims: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            // `.plain` dims a disabled label by itself; a style of one's own does not.
            // Under reduced motion nothing scales, so a press dims instead.
            .opacity(!enabled ? Theme.Look.Board.dimmed : dims && configuration.isPressed && reduceMotion ? Theme.Look.Board.dimmedFigure : 1)
            .environment(\.boardPressed, configuration.isPressed)
            .scaleEffect(configuration.isPressed && !reduceMotion ? Theme.Motion.pressScale : 1)
            .animation(BoardMotion.quick(reduceMotion), value: configuration.isPressed)
    }
}

private struct BoardPressedKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// The board button around this label is held down.
    var boardPressed: Bool {
        get { self[BoardPressedKey.self] }
        set { self[BoardPressedKey.self] = newValue }
    }
}

/// The blue button's face: a step darker under the pointer and darker again while pressed, so its white label only gains contrast.
struct BoardActionFace: View {
    let title: String
    let hovering: Bool
    var height = BoardLayout.sheetButton
    /// The least it is wide; its words alone when nil.
    var width: CGFloat?
    @Environment(\.isEnabled) private var enabled
    @Environment(\.boardPressed) private var pressed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shade: Color {
        guard enabled else { return .clear }
        return pressed ? Theme.Look.Board.actionPressedShade : hovering ? Theme.Look.Board.actionHoverShade : .clear
    }

    var body: some View {
        Text(title).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.onFill).lineLimit(1).fixedSize()
            .padding(.horizontal, Theme.Space.s4)
            .frame(minWidth: width)
            .frame(height: height)
            .background(shade, in: Capsule())
            .background(Theme.Look.Board.action.opacity(enabled ? 1 : Theme.Look.Board.dimmed), in: Capsule())
            .contentShape(Capsule())
            .animation(BoardMotion.quick(reduceMotion), value: hovering)
    }
}

private struct BoardLevelFade<Level: Equatable>: ViewModifier {
    let level: Level
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // Reduce Motion changes the trigger to one that never fires, so turning it on keeps the list and its scroll.
        let still = reduceMotion
        return content.keyframeAnimator(initialValue: 1.0, trigger: still ? nil : level) { view, opacity in
            view.opacity(opacity)
        } keyframes: { _ in
            MoveKeyframe(still ? 1.0 : 0.0)
            LinearKeyframe(1.0, duration: Theme.Motion.baseSeconds, timingCurve: Theme.Motion.curve)
        }
    }
}

extension View {
    func boardLevelFade(_ level: some Equatable) -> some View { modifier(BoardLevelFade(level: level)) }
}
