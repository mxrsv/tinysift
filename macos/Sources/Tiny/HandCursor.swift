import SwiftUI

extension View {
    /// The hand over a control that answers a click (design language), and none while it is disabled. macOS 14 has no
    /// `pointerStyle` and keeps the arrow: a pushed cursor can stick when the view goes away under the pointer.
    func handCursor(_ clickable: Bool = true) -> some View { modifier(HandCursor(clickable: clickable)) }
}

private struct HandCursor: ViewModifier {
    let clickable: Bool
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.pointerStyle(clickable && enabled ? .link : nil)
        } else {
            content
        }
    }
}

/// A system button style with the hand. The style reads `isEnabled` inside the button, so `.disabled` may sit anywhere in the chain.
struct HandButtonStyle<Base: PrimitiveButtonStyle>: PrimitiveButtonStyle {
    let base: Base

    func makeBody(configuration: Configuration) -> some View { Button(configuration).buttonStyle(base).handCursor() }
}

extension PrimitiveButtonStyle where Self == HandButtonStyle<DefaultButtonStyle> {
    static var handDefault: Self { HandButtonStyle(base: .automatic) }
}

extension PrimitiveButtonStyle where Self == HandButtonStyle<PlainButtonStyle> {
    static var handPlain: Self { HandButtonStyle(base: .plain) }
}

extension PrimitiveButtonStyle where Self == HandButtonStyle<BorderlessButtonStyle> {
}

extension PrimitiveButtonStyle where Self == HandButtonStyle<BorderedButtonStyle> {
}

extension PrimitiveButtonStyle where Self == HandButtonStyle<BorderedProminentButtonStyle> {
    static var handProminent: Self { HandButtonStyle(base: .borderedProminent) }
}
