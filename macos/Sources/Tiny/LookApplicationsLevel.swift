
import AppKit
import SwiftUI
import TinyEngine

// MARK: Scene start

// MARK: Disabled press

extension View {
    /// "Buttons stay put": a press on a disabled control whose reason is a wait on other work runs `action` (the toast that names the
    /// wait); with no action the control explains itself by tooltip only. The press area keeps the control's tooltip.
    @ViewBuilder func pressWhileDisabled(_ action: (() -> Void)?, help: String) -> some View {
        if let action {
            overlay {
                Color.clear.contentShape(Rectangle()).onTapGesture(perform: action).help(help)
                    .accessibilityHidden(true)
            }
        } else {
            self
        }
    }
}
