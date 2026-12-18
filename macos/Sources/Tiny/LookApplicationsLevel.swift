
import AppKit
import SwiftUI
import TinyEngine

// MARK: Scene start

/// Where a scene opens the level: its picked row (a bundle path) and a press on a button held by a wait. The running app never sets it.
struct AppsLevelStart: Equatable {
    var pick: String?
    var waitPressed = false
}

private struct AppsLevelStartKey: EnvironmentKey { static let defaultValue: AppsLevelStart? = nil }

extension EnvironmentValues {
    var appsLevelStart: AppsLevelStart? {
        get { self[AppsLevelStartKey.self] }
        set { self[AppsLevelStartKey.self] = newValue }
    }
}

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
