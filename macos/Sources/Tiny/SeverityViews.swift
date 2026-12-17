import SwiftUI

/// The severity a `Tile` was given, for the number, chart and bar inside it.
private struct SeverityKey: EnvironmentKey { static let defaultValue = Severity.normal }

extension EnvironmentValues {
    var severity: Severity {
        get { self[SeverityKey.self] }
        set { self[SeverityKey.self] = newValue }
    }
}

extension Severity {
    /// Warning and critical carry a tone; normal stays neutral so the one tile that is not fine stands out.
    var tone: StatusTone? {
        switch self {
        case .normal: nil
        case .warning: Theme.warning
        case .critical: Theme.critical
        }
    }

    /// Chart line, bar fill and live dot: system Blue for data, the tone's mark when the reading is not normal.
    var dataColor: Color { tone?.lit ?? Theme.data }
    /// The hero number: primary text, or the tone's text step.
    var numberColor: Color { tone?.text ?? Theme.text }
    /// Captions and suffixes: muted on a plain tile, secondary on a tinted wash, where muted falls under 4.5:1.
    var quietTextColor: Color { tone == nil ? Theme.textMuted : Theme.textSecondary }

    var symbol: String {
        switch self {
        case .normal: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle"
        case .critical: "exclamationmark.octagon.fill"
        }
    }
}

