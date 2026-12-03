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

/// A status pill: tone fill, tone text, a symbol and a word; colour never carries the state alone.
struct StatusPill: View {
    /// A pill's size. `standard` is every pill the app drew before 2026-11-10; `chip` is the stats pages' label chip (BL10): 22 pt
    /// high, a `caption` regular label, a `small` symbol, no edge (2026-11-11).
    struct Metrics: Equatable {
        let font: TypeScale.Step, symbol: TypeScale.Icon, symbolWeight: Font.Weight, spacing: CGFloat
        let leading: CGFloat, trailing: CGFloat, vertical: CGFloat
        var height: CGFloat?
        var tracking: CGFloat = 0
        var weight = Font.Weight.semibold

        static let standard = Metrics(font: .caption, symbol: .small, symbolWeight: TypeScale.weight(.title), spacing: Theme.Space.s1, leading: 10, trailing: 10, vertical: 3)
        static let chip = Metrics(font: .caption, symbol: .small, symbolWeight: .regular, spacing: 5, leading: 8, trailing: 10, vertical: 0, height: 22,
                                  tracking: 0.12, weight: .regular)
    }

    let text: String
    /// `nil` leaves the word alone: only a neutral pill or a label chip may, since a tone must never carry the state without a symbol.
    let symbol: String?
    /// `nil` is a neutral pill: a quiet fill and secondary text.
    let tone: StatusTone?
    var metrics = Metrics.standard
    /// The severity this pill was made from, so the new look draws its state icon.
    private var severity: Severity?

    init(_ text: String, symbol: String?, tone: StatusTone?, metrics: Metrics = .standard) {
        self.text = text; self.symbol = symbol; self.tone = tone; self.metrics = metrics
    }

    /// A neutral pill with the word alone: the verdict's pressure chip while the pressure is normal, and a section's label chip.
    init(neutral text: String, metrics: Metrics = .standard) {
        self.text = text; self.symbol = nil; self.tone = nil; self.metrics = metrics
    }

    init(_ text: String, severity: Severity) {
        self.init(text, symbol: severity.symbol, tone: severity.tone ?? Theme.normal)
        self.severity = severity
    }

    @ViewBuilder var body: some View {
        // The native checks compile this file without the screens' blocks.
        #if TINY_LOGIC_CHECKS
        older
        #else
        lookBody
        #endif
    }

    #if !TINY_LOGIC_CHECKS
    /// The new look has no filled badge: a neutral pill is a `LookChip`; a pill that carries a state is its icon and its words in the
    /// state's colour, with no fill. The tone is already the look's colour.
    @ViewBuilder private var lookBody: some View {
        if let tone {
            HStack(spacing: Theme.Space.s1) {
                if severity == .warning || severity == .critical, let severity {
                    LookStateIcon(severity: severity)
                } else if let symbol {
                    Image(systemName: symbol).font(.icon(.small)).foregroundStyle(tone.text)
                }
                Text(text).font(.scaled(.caption, weight: .semibold)).lineLimit(1).foregroundStyle(tone.text)
            }
            .accessibilityElement(children: .combine)
        } else {
            LookChip(text: text, symbol: symbol).accessibilityElement(children: .combine)
        }
    }
    #endif

    private var older: some View {
        HStack(spacing: metrics.spacing) {
            if let symbol {
                Image(systemName: symbol).font(.icon(metrics.symbol, weight: metrics.symbolWeight)).accessibilityHidden(true)
            }
            Text(text).tracking(metrics.tracking).lineLimit(1)
        }
        .font(.scaled(metrics.font, weight: metrics.weight)).foregroundStyle(tone?.text ?? Theme.textSecondary)
        .padding(.leading, metrics.leading).padding(.trailing, metrics.trailing).padding(.vertical, metrics.vertical)
        .frame(height: metrics.height)
        .background(tone?.fill ?? Theme.Soft.quiet, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}
