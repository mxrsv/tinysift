
import SwiftUI

/// A plain key, not `@Entry`: the command-line toolchain has no SwiftUI macro plugin.
private struct LookToolbarLeadingKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Room the window keeps at the toolbar's leading edge. 0 everywhere today, scenes included.
    var lookToolbarLeading: CGFloat {
        get { self[LookToolbarLeadingKey.self] }
        set { self[LookToolbarLeadingKey.self] = newValue }
    }
}

