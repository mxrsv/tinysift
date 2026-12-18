
import SwiftUI

/// A reading's figure and second line: `figure` type on the reading cards, `total` on a page's usage card.
struct LookReadingFigure: View {
    let reading: LookReading
    let step: TypeScale.Step
    /// The usage card's: the second line beside the figure, on its baseline, in `ink3` (owner, 2026-11-17); below it in `ink2` else.
    var inline = false

    var body: some View {
        let layout = inline ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Space.s2))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.s1))
        layout {
            Text(reading.figureText)
                .font(reading.unavailable ? .scaled(.lead, .title) : Theme.number(step, .title).monospacedDigit())
                .foregroundStyle(reading.unavailable ? Theme.Look.ink3 : reading.severity.lookInk)
                .lineLimit(1).minimumScaleFactor(Self.shrink)
                .contentTransition(.numericText())
            if let second = reading.second, !reading.unavailable {
                Text(second).font(.scaled(.caption)).foregroundStyle(inline ? Theme.Look.ink3 : Theme.Look.ink2).lineLimit(1)
            }
        }
        .padding(.top, Theme.Space.s1)
    }

    /// A long locale figure shrinks a little before it would clip (NL-F90).
    static let shrink: CGFloat = 0.8
}
