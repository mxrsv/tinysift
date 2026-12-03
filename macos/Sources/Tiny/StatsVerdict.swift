import SwiftUI

/// The tile CPU, RAM and Agents open with (BL1): the lead total as the largest figure, the headroom or count line under it,
/// one sentence from the data with an optional glyph row (CPU's core pips), and CPU's right column or RAM's chip and swap line.
struct StatsVerdict<Glyphs: View>: View {
    let content: VerdictContent
    var style = VerdictStyle.standard
    /// Two rows instead of one: `VerdictStyle.stacks`, decided by the page that knows the tile's width and its own minimum height.
    var stacked = false
    @ViewBuilder var glyphs: Glyphs

    var body: some View {
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: Theme.Space.s3) {
                    HStack(alignment: .center, spacing: style.gap) {
                        figure
                        Spacer(minLength: 0)
                        side
                    }
                    middle
                }
            } else {
                HStack(alignment: .center, spacing: style.gap) {
                    if content.widensFigure { figure.fixedSize(horizontal: true, vertical: false) } else { figure.frame(width: style.figureWidth, alignment: .leading) }
                    middle.frame(maxWidth: .infinity, alignment: .leading)
                    side
                }
            }
        }
        .padding(.vertical, style.verticalPadding).padding(.horizontal, style.horizontalPadding)
        .frame(maxWidth: .infinity, minHeight: style.height)
        .statsSurface()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.spoken)
    }

    /// The sentence with the glyph row under it.
    private var middle: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            if let sentence = content.sentence {
                sentence.text(VerdictStyle.sentence).frame(maxWidth: style.sentenceWidth, alignment: .leading)
                    .lineSpacing(VerdictStyle.sentence.points * 0.25).fixedSize(horizontal: false, vertical: true)
            }
            glyphs
        }
    }

    private var figure: some View {
        VStack(alignment: .leading, spacing: style.secondGap) {
            HStack(alignment: .center, spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: VerdictStyle.total.unit.points * 0.3) {
                    Text(verbatim: content.total).font(.scaled(VerdictStyle.total, .title)).numerals()
                        .tracking(-VerdictStyle.total.points * 0.03)
                    Text(verbatim: content.unit).font(.scaled(VerdictStyle.total.unit, weight: .semibold))
                        .foregroundStyle(Theme.Look.ink2)
                }
                .lineLimit(1)
                if let badge = content.badge, !content.badgeOnSecondLine { chip(badge).padding(.top, 6) }
            }
            HStack(spacing: 14) {
                content.second.text(.body, strongWeight: .semibold).lineLimit(1)
                if let badge = content.badge, content.badgeOnSecondLine { chip(badge) }
                if let note = content.note { readingLine(note) }
            }
        }
    }

    @ViewBuilder private func chip(_ badge: VerdictBadge) -> some View {
        if badge.severity == .normal { StatusPill(neutral: badge.word) } else { StatusPill(badge.word, severity: badge.severity) }
    }

    /// `Swap 1.2 GB ↑ 0.4 GB in 1 h`: the label quiet, the size in the text colour, the change in its arrow's colour.
    private func readingLine(_ reading: VerdictReading) -> some View {
        HStack(spacing: 5) {
            Text(verbatim: reading.label).foregroundStyle(Theme.Look.ink2)
            Text(verbatim: reading.value).fontWeight(.semibold).foregroundStyle(Theme.text)
            if let change = reading.change {
                if let arrow = change.arrow { arrow.line(change.text) } else { Text(verbatim: change.text).foregroundColor(Theme.textMuted) }
            }
        }
        .font(.scaled(.caption)).monospacedDigit().lineLimit(1)
    }

    @ViewBuilder private var side: some View {
        switch content.side {
        case .none: EmptyView()
        case let .load(trend, now, fifteen):
            VStack(alignment: .trailing, spacing: 2) {
                (trend.arrow.text + Text(verbatim: trend.arrow.symbol.isEmpty ? trend.word : " \(trend.word)"))
                (Text(verbatim: now).numerals().foregroundColor(Theme.text)
                    + Text(verbatim: " now · \(fifteen) over 15 min"))
            }
            .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
            .frame(width: VerdictStyle.sideWidth, alignment: .trailing)
            .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 2)
        }
    }
}

extension StatsVerdict where Glyphs == EmptyView {
    init(content: VerdictContent, style: VerdictStyle = .standard, stacked: Bool = false) {
        self.init(content: content, style: style, stacked: stacked) { EmptyView() }
    }
}
