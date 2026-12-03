import SwiftUI

/// A thin used/total bar. Data blue, or the tone of the `Tile` it sits in when that reading is not normal.
struct MeterBar: View {
    let fraction: Double?
    var height: CGFloat = 6
    /// Replaces the severity's data colour, e.g. to dim a bar that is not among the leaders.
    var fill: Color?
    var track: Color = Theme.Track.bar
    @Environment(\.severity) private var severity

    var body: some View {
        Capsule().fill(track).frame(height: height)
            .overlay(alignment: .leading) {
                if let fraction, fraction > 0 {
                    GeometryReader { Capsule().fill(fill ?? severity.dataColor).frame(width: max(height, $0.size.width * min(1, fraction))) }
                }
            }
            .accessibilityHidden(true)
    }
}
