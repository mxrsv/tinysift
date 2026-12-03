import SwiftUI

/// One of Overview's four reading cards (NL-F11): symbol and label, the figure in `figure` type, one second line, and the line chart
/// at its foot with the live dot. 129.5 pt tall in the mock (NL-U10); its padding 10 × 19 snaps to 8 × 20.
struct LookReadingCard<Figure: View>: View {
    let symbol: String
    let label: String
    let reading: LookReading
    let color: Color
    let format: (Double) -> String
    /// Network draws its two rates in place of the figure and second line.
    @ViewBuilder var figure: Figure

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: symbol).font(.icon(.medium))
                Text(label).font(.scaled(.label, .title))
                Spacer(minLength: 0)
                LookStateIcon(severity: reading.unavailable ? .normal : reading.severity)
            }
            .frame(height: LookCardMetrics.titleLine)
            figure
            Spacer(minLength: 0)
            LookLineChart(line: reading.line, color: color, format: format)
                .frame(height: Self.chartHeight).padding(.horizontal, -Theme.Space.s2)
        }
        .padding(.vertical, Theme.Space.s2).padding(.horizontal, Theme.Space.s5)
        .frame(height: Self.height).frame(maxWidth: .infinity)
        .lookCard()
        .accessibilityElement(children: .ignore).accessibilityLabel(reading.spoken(label))
    }

    static var height: CGFloat { 129.5 }
    static var chartHeight: CGFloat { 34 }
}

extension LookReadingCard where Figure == LookReadingFigure {
    init(symbol: String, label: String, reading: LookReading, color: Color, format: @escaping (Double) -> String) {
        self.init(symbol: symbol, label: label, reading: reading, color: color, format: format) {
            LookReadingFigure(reading: reading, step: .figure)
        }
    }
}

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

/// Memory's and CPU's usage card (NL-F20, NL-F25): the title (with the pressure word on Memory), the figure in `total` type and its
/// second line at the left, the line chart with the live dot at the right. 150 pt tall; padding 14 × 19 snaps to 16 × 20.
struct LookUsageCard<Title: View>: View {
    let reading: LookReading
    let color: Color
    let format: (Double) -> String
    let spokenLabel: String
    @ViewBuilder var title: Title

    var body: some View {
        // The title, the figure, then the chart across the card's full width at its foot, as Overview's reading cards draw it: a
        // chart beside the figure left a hole under the title or the second line (owner, 2026-11-17). It only has to show the peaks.
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            title.frame(height: LookCardMetrics.titleLine)
            LookReadingFigure(reading: reading, step: .total, inline: true)
            LookLineChart(line: reading.line, color: color, format: format)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.vertical, Theme.Space.s4).padding(.horizontal, Theme.Space.s5)
        .frame(height: LookUsageCard.height).frame(maxWidth: .infinity)
        .lookCard()
        .accessibilityElement(children: .ignore).accessibilityLabel(reading.spoken(spokenLabel))
    }

    static var height: CGFloat { 150 }
}
