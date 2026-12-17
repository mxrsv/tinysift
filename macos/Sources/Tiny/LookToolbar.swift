
import SwiftUI

/// A plain key, not `@Entry`: the command-line toolchain has no SwiftUI macro plugin.
private struct LookToolbarLeadingKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Room the window keeps at the toolbar's leading edge: the window buttons and Show Sidebar while the sidebar is hidden
    /// (`LookWindowChrome.swift`). 0 everywhere else, scenes included.
    var lookToolbarLeading: CGFloat {
        get { self[LookToolbarLeadingKey.self] }
        set { self[LookToolbarLeadingKey.self] = newValue }
    }
}

