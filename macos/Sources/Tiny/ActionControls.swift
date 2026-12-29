import AppKit
import SwiftUI
import TinyEngine

/// A 28 pt, 8 pt-radius button for text actions: neutral by default, `primary` is the near-white / near-black face,
/// `secondary` an outline, `destructive` red (Force Quit and final confirmations only). A disabled one dims instead of disappearing.
struct PillButtonStyle: ButtonStyle {
    enum Tone { case neutral, primary, secondary, destructive }
    var tone: Tone = .neutral

    func makeBody(configuration: Configuration) -> some View { PillLabel(configuration: configuration, tone: tone) }

    private struct PillLabel: View {
        let configuration: ButtonStyleConfiguration
        let tone: Tone

        /// The new look's face: primary is the filled one, destructive keeps its red, the rest are quiet.
        var body: some View {
            LookButtonFace(filled: tone == .primary, fill: tone == .destructive ? Theme.destructiveFill : nil,
                           pressedFill: Theme.destructivePressed, lively: true, pressed: configuration.isPressed) { configuration.label }
                .handCursor()
        }
    }
}

/// The one forward action on a screen (Capsule): a 36 pt pill with the neutral face (near-white on dark, near-black on
/// light), a semibold label and a leading `symbol`. Hover lifts the face; a press scales and darkens it. Disabled is a flat
/// outlined face with a muted label. Reduced motion drops the scale and keeps only the `quick` fill crossfade. With a `tone`
/// (Clean's, so the button matches its sidebar card) the enabled face is the tone's tinted fill with a tone outline and a
/// tone-coloured label and symbol. Disabled stays flat and outlined.
struct ForwardButtonStyle: ButtonStyle {
    let symbol: String
    var tone: StatusTone?

    func makeBody(configuration: Configuration) -> some View { ForwardLabel(configuration: configuration, symbol: symbol, tone: tone) }

    private struct ForwardLabel: View {
        let configuration: ButtonStyleConfiguration
        let symbol: String
        let tone: StatusTone?
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        /// The new look's filled face at the forward action's height; a tone (Clean's) gives the face its tinted fill.
        var body: some View {
            let pressed = configuration.isPressed && enabled
            let tinted = enabled ? tone : nil
            return LookButtonFace(filled: tinted == nil, fill: tinted?.fill, ink: tinted?.text, lively: true, pressed: configuration.isPressed,
                                  height: LookButtonFace<EmptyView>.forwardHeight) {
                HStack(spacing: Theme.Space.s2) {
                    Image(systemName: symbol).font(.icon(.small, weight: .semibold)).accessibilityHidden(true)
                    configuration.label.lineLimit(1)
                }
            }
            .scaleEffect(pressed && !reduceMotion ? Theme.Motion.pressScale : 1)
            .animation(Theme.Motion.quick, value: pressed)
            .handCursor()
        }
    }
}

/// The shortcut of an action whose visible control is a `⋯` menu item: a menu item answers its key only while the menu
/// is open, so this invisible button holds the key all the time, enabled exactly when the item is.
struct MenuShortcut: View {
    let key: KeyEquivalent
    var modifiers: EventModifiers = .command
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button("", action: action).keyboardShortcut(key, modifiers: modifiers).disabled(disabled)
            .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
    }
}

extension View {
    /// The `⋯` menus: a plain button that opens the menu, without the pop-up arrow.
    func moreMenuStyle() -> some View { menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().handCursor() }
}
