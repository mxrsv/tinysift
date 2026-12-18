
import SwiftUI
import TinyEngine

/// An uninstall outcome's colours; its label and symbol live with `ReportOutcome` in `CleanCopy.swift`.
extension ReportOutcome {
    /// The tone's text colour, behind `word` for every outcome but moved.
    var ink: Color {
        switch self {
        case .moved: Theme.normal.text
        case .failed: Theme.critical.text
        case .skipped: Theme.warning.text
        case .notAttempted: Theme.textSecondary
        }
    }

    /// The outcome's symbol: moved is data, so system Blue; severity keeps orange and red.
    var fill: Color {
        switch self {
        case .moved: Theme.data
        case .failed: Theme.critical.lit
        case .skipped: Theme.warning.lit
        case .notAttempted: Theme.textMuted
        }
    }

    /// The outcome's word on the Apps result rows: primary for moved, the tone's text otherwise.
    var word: Color { self == .moved ? Theme.text : ink }
}
