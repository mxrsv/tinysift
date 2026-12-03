import SwiftUI

// Look v2's stepped bar (LV-C2, LV-C3, LV-C5, LV-S3; item 12),
// mock, `.pbar` (Smart Clean's hero, Overview's Storage,
// CPU's and Memory's breakdowns, Storage Explorer). It is `LookStackedBar` with gaps: one block per part, largest first, in the steps
// `LookSteps` gives, the remainder as track; hovering a part, or its legend item through `lit`, shows name · figure · percent.
//
// Public API
//   LookSteppedBar(steps:format:)       the bar; `lit` shares the hover with a `LookLegend`, `spoken` makes it one VoiceOver element
//   LookSteppedBar.legend(_:format:)    the legend items for the same parts, so the legend and the bar read one set

struct LookSteppedBar: View {
    let steps: LookSteps
    /// A part's figure in the whole's unit: "1.2 GB".
    let format: (Double) -> String
    var height = Theme.LookSize.storageBar
    /// The part under the pointer, shared with a legend.
    var lit: Binding<String?>?
    /// What the bar stands for ("Selected for cleaning"): makes the bar one VoiceOver element that reads each part. nil leaves it to
    /// the legend or the rows beside it, which already speak the parts.
    var spoken: String?

    var body: some View {
        Group {
            if steps.isEmpty {
                RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.Look.track)
            } else {
                LookStackedBar(segments: Self.bar(steps, format: format), swatch: .dot, lit: lit, gap: Self.gap, minimum: Self.minimum)
            }
        }
        .frame(height: height)
        .modifier(LookSteppedBarSpeech(spoken: spoken, value: Self.spokenValue(steps, format: format)))
    }

    /// Between two parts: the capacity bar's hair (mock 2 px, snapped to `segmentGap`).
    static let gap = Theme.LookSize.segmentGap
    /// A part with any share is at least two gaps wide (the mock's 3 px), so the smallest category still shows.
    static let minimum = Theme.LookSize.segmentGap * 2

    /// The parts as `LookStackedBar` draws them.
    static func bar(_ steps: LookSteps, format: (Double) -> String) -> [LookStackedBar.Segment] {
        steps.shown.map { LookStackedBar.Segment(name: $0.name, value: format($0.value), share: $0.share, color: $0.tone) }
    }

    /// The legend for the same parts: name, figure and tone, in bar order.
    static func legend(_ steps: LookSteps, format: (Double) -> String) -> [LookLegend.Item] {
        steps.shown.map { LookLegend.Item(name: $0.name, value: format($0.value), color: $0.tone) }
    }

    /// "Package Caches 1.2 GB 37%, Homebrew 800 MB 24%, Not selected 1.3 GB 39%".
    static func spokenValue(_ steps: LookSteps, format: (Double) -> String) -> String {
        steps.shown.map { "\($0.name) \(format($0.value)) \(ResourceFormat.percent($0.share * 100))" }.joined(separator: ", ")
    }
}

/// The bar as one VoiceOver element when it has a name; hidden otherwise (`LookStackedBar` is).
private struct LookSteppedBarSpeech: ViewModifier {
    let spoken: String?
    let value: String

    @ViewBuilder func body(content: Content) -> some View {
        if let spoken {
            content.accessibilityElement(children: .ignore).accessibilityLabel(spoken).accessibilityValue(value)
        } else {
            content.accessibilityHidden(true)
        }
    }
}
