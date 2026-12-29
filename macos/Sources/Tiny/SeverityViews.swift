import SwiftUI

extension Severity {
    /// Warning and critical carry a tone; normal stays neutral so the one tile that is not fine stands out.
    var tone: StatusTone? {
        switch self {
        case .normal: nil
        case .warning: Theme.warning
        case .critical: Theme.critical
        }
    }

    var symbol: String {
        switch self {
        case .normal: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle"
        case .critical: "exclamationmark.octagon.fill"
        }
    }
}

