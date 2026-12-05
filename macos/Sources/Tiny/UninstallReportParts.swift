import SwiftUI
import TinyEngine

/// Why an Uninstall run stopped early, with Finder's recovery step when Automation was denied.
struct StoppedNotice: View {
    let text: String
    let automationDenied: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(text, systemImage: automationDenied ? "lock.shield" : "stop.circle")
                .font(.scaled(.caption)).foregroundStyle(Theme.warning.text).fixedSize(horizontal: false, vertical: true)
            if automationDenied { FinderRecoveryAction() }
        }
        .padding(Theme.Space.s3).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warning.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
    }
}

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
