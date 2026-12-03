import SwiftUI

/// The battery picture of the Battery screen: a cell filled to the level with the number across it, and the power state under it.
/// The low state takes the existing critical tones, with a symbol, since a colour alone must not carry a state.
struct BatteryPictureTile: View {
    let headline: BatteryHeadline?

    var body: some View {
        VStack(spacing: Theme.Space.s3) {
            BatteryCell(headline: headline)
            BatteryStateLine(headline: headline, words: headline?.stateWords)
        }
        .padding(Theme.Space.card)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .statsSurface()
    }
}

/// The cell and its level, drawn by the window's tile and the popover's page alike.
struct BatteryCell: View {
    let headline: BatteryHeadline?
    var size = CGSize(width: 212, height: 92)
    var outerRadius: CGFloat = 21
    private static let inset: CGFloat = 6
    /// Battery's blue on its page (BT1); the popover keeps `batteryLevel`.
    @Environment(\.readingHue) private var hue

    private var low: Bool { headline?.isLow == true }

    var body: some View {
        let level = (headline?.percent).map { Double(min(max($0, 0), 100)) / 100 } ?? 0
        let innerWidth = size.width - 2 * Self.inset
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: outerRadius).strokeBorder(Theme.Look.border, lineWidth: 2)
            RoundedRectangle(cornerRadius: outerRadius - Self.inset).fill(hue?.color ?? (low ? Theme.diskUsedCritical : Theme.Look.data))
                .frame(width: innerWidth * level, height: size.height - 2 * Self.inset)
                .padding(.leading, Self.inset)
            figure(Theme.text).frame(maxWidth: .infinity)
            // Over the full-strength hue the figure takes the ink for it (open question 18), only where the fill passes under it.
            if hue != nil && !low {
                figure(ReadingHue.onMark).frame(maxWidth: .infinity)
                    .mask(alignment: .leading) { Rectangle().frame(width: Self.inset + innerWidth * level) }
            }
        }
        .frame(width: size.width, height: size.height)
        // The terminal sits clear of the outline, as in the mock.
        .overlay(alignment: .trailing) {
            UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4).fill(Theme.Look.well)
                .frame(width: 5, height: 28).offset(x: 9)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(headline?.percent.map { "Battery \($0) percent" } ?? "Battery level unavailable")
    }

    /// The percent sign is large text too, so it keeps 3:1 where it crosses the fill in light.
    private func figure(_ ink: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(headline?.percent.map(String.init) ?? PopoverReadings.unavailable).font(Theme.number(.total))
            if headline?.percent != nil { Text("%").font(.scaled(.title, weight: .semibold, design: .rounded)) }
        }
        .foregroundStyle(ink)
        .lineLimit(1)
    }
}

/// The power state under the cell: the window says the state alone, the popover adds the time (`BatteryHeadline.line`). The
/// low state is red with a symbol, and a charging battery has a bolt.
struct BatteryStateLine: View {
    let headline: BatteryHeadline?
    let words: String?

    private var low: Bool { headline?.isLow == true }

    @ViewBuilder var body: some View {
        if let words {
            HStack(spacing: 5) {
                if headline?.isCharging == true { Image(systemName: "bolt.fill").font(.icon(.small)).accessibilityHidden(true) }
                if low { Image(systemName: Severity.critical.symbol).font(.icon(.small)).accessibilityHidden(true) }
                Text(words).font(.scaled(.body, weight: low ? .medium : .regular))
            }
            .foregroundStyle(low ? Theme.critical.text : Theme.Look.ink2)
            .lineLimit(1).minimumScaleFactor(0.85)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(low ? "\(words), battery low" : words)
        } else {
            Text(PopoverReadings.unavailable).font(.scaled(.body)).foregroundStyle(Theme.textMuted)
        }
    }
}

/// A label over a figure in the chart tile's strip. The figure takes the critical tone while the battery is low.
struct BatteryFact: View {
    let label: String
    let value: String
    var low = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            Text(label).font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
            Text(value).font(Theme.number(.lead)).foregroundStyle(low ? Theme.critical.text : Theme.text)
        }
        .lineLimit(1).fixedSize()
        .accessibilityElement(children: .combine)
    }
}
