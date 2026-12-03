import SwiftUI

// The pieces of Smart Clean's screen (SM2, VX1, VX2): the neutral buttons and the
// scanning bar; the cards are in `SmartCleanCardViews.swift`. Colour lives only in the data (tone bars and swatches); buttons are neutral.

/// The mock's 30 pt capsules: `soft` is the Review and Clean buttons, `ghost` the text button (Scan again). Hover and keyboard
/// focus share one fill (no ring); a disabled one dims and keeps the arrow.
struct SmartCleanButtonStyle: ButtonStyle {
    enum Kind { case soft, ghost }
    let kind: Kind

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, kind: kind) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let kind: Kind
        @Environment(\.isEnabled) private var enabled
        @Environment(\.isFocused) private var focused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovering = false

        var body: some View {
            lookFace
        }

        /// The new look's face: `soft` is the quiet button, `ghost` the one with no fill. Keyboard focus shows the hover step.
        private var lookFace: some View {
            let pressed = configuration.isPressed && enabled
            return LookButtonFace(bare: kind == .ghost, lively: true, pressed: configuration.isPressed, lit: focused) { configuration.label }
                .scaleEffect(pressed && !reduceMotion ? Theme.Motion.pressScale : 1)
                .stageAnimation(Theme.Motion.quick, value: pressed)
                .handCursor()
        }

        private func fill(lit: Bool, pressed: Bool) -> Color {
            switch kind {
            case .soft: pressed ? Theme.Selection.quietHover : lit ? Theme.Selection.quietHover : Theme.Track.quiet
            case .ghost: pressed || lit ? Theme.Track.quietHover : .clear
            }
        }
    }
}
