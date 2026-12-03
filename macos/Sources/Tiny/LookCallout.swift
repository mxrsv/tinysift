import SwiftUI

/// A note inside a card or a sheet: a `sunk` well when neutral, else a wash of the tone's colour; a `hairline` edge, a coloured state
/// icon before the text, which is `ink2`.
struct LookCallout<Content: View>: View {
    enum Tone { case neutral, info, warning, critical }

    let tone: Tone
    var symbol: String?
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            if let symbol = symbol ?? tone.symbol {
                Image(systemName: symbol).font(.icon(.small)).foregroundStyle(tone.color).accessibilityLabel(tone.spoken)
            }
            content.font(.scaled(.base)).foregroundStyle(Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(Theme.Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tone.fill, in: shape)
        .overlay(shape.strokeBorder(Theme.Look.hairline))
        .accessibilityElement(children: .combine)
    }
}

extension LookCallout.Tone {
    var color: Color {
        switch self {
        case .neutral: Theme.Look.ink3
        // Look v2 (LV-C3): blue is the action only, so information is neutral, as the mock's notes (`.note`, `ink2`).
        case .info: Theme.Look.ink2
        case .warning: Theme.Look.warning
        case .critical: Theme.Look.critical
        }
    }

    /// Information in look v2 sits on the neutral well, never a wash of `ink2`.
    var fill: Color {
        switch self {
        case .neutral: Theme.Look.sunk
        case .info: Theme.Look.sunk
        case .warning, .critical: color.opacity(StatusTone.lookWash)
        }
    }

    /// The icon when the caller gives none: warning and critical are the state icons of `LookStateIcon`.
    var symbol: String? {
        switch self {
        case .neutral: nil
        case .info: "info.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .critical: "exclamationmark.octagon.fill"
        }
    }

    var spoken: String {
        switch self {
        case .neutral: "Note"
        case .info: "Information"
        case .warning: "Warning"
        case .critical: "Critical"
        }
    }
}
