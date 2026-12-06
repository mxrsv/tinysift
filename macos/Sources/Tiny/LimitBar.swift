import SwiftUI

/// A limit window's bar: the filled part is what is left, the hatched part is what is used, so a thick bar never reads as CPU. A
/// window nearly spent (`low`) fills red. The fill is the data blue and the hatch neutral: a tool shows only in its logo and name (SP79). Overview's Agents column draws the same bar at its own size.
struct LimitBar: View {
    struct Style: Equatable {
        let height: CGFloat
        let radius: CGFloat
        /// The hatch's line and the distance between lines, measured across the stripes: finer on a thin bar, so the used part still reads.
        var hatchLine: CGFloat = 1.5
        var hatchStep: CGFloat = 8.5

        /// A `LimitTile` row: the menu bar popover keeps it (open question 16).
        static let row = Style(height: 22, radius: 5)
        /// Overview's Agents column (OV8, BL12).
        static let board = Style(height: 6, radius: 3, hatchLine: 1, hatchStep: 4.5)
        /// One card of the Agents page (AG3, BL12): 8 pt, so the share left reads from across the row of cards.
        static let card = Style(height: 8, radius: Theme.Radius.small, hatchLine: 1, hatchStep: 4.5)
    }

    /// What is left, 0 to 1.
    let leftShare: Double
    let tool: AgentTool
    var low = false
    /// Look v2's Agents page (LV-C3, LV-C7; mock `.nbar.lim`): an allowance belongs to no data
    /// category, so the fill is neutral, and critical red at 10% left or less (`low`), as its figure. Off keeps today's fill,
    /// which the menu bar popover and Overview still draw.
    var neutral = false
    /// Where use is projected to run out (AG3), as a share of the bar; drawn over the clip so it reaches past both edges.
    var marker: Double?
    var style = Style.row
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let markerWidth: CGFloat = 2
    /// The mock's hatch: the text colour at 22%.
    private static let hatchOpacity = 0.22
    private static let markerOverhang: CGFloat = 4

    var body: some View {
        GeometryReader { geometry in
            let left = geometry.size.width * leftShare
            ZStack(alignment: .leading) {
                Theme.Soft.track
                DiagonalHatch(color: Theme.text.opacity(Self.hatchOpacity), lineWidth: style.hatchLine, step: style.hatchStep)
                    .frame(width: geometry.size.width - left).offset(x: left)
                Rectangle().fill(neutral ? (low ? Theme.Look.critical : Theme.Look.neutralMark) : (low ? Theme.critical.lit : ReadingHue.blue.color)).frame(width: left)
            }
            .animation(reduceMotion ? nil : Theme.Motion.base, value: left)
        }
        .frame(height: style.height)
        .clipShape(RoundedRectangle(cornerRadius: style.radius))
        .overlay { if let marker { markerLine(marker) } }
        .accessibilityHidden(true)
    }
}

extension LimitBar {
    private func markerLine(_ share: Double) -> some View {
        GeometryReader { geometry in
            Capsule().fill(Theme.Look.critical)
                .frame(width: Self.markerWidth, height: style.height + 2 * Self.markerOverhang)
                .offset(x: geometry.size.width * min(max(share, 0), 1) - Self.markerWidth / 2, y: -Self.markerOverhang)
        }
    }
}
