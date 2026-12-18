
import SwiftUI

private struct LookDetailCompactKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// A detail card in look v2's compact form (`LookDetailCard(compact:)`): its head, facts and notes draw the mock's `.ins` sizes.
    var lookDetailCompact: Bool {
        get { self[LookDetailCompactKey.self] }
        set { self[LookDetailCompactKey.self] = newValue }
    }
}
