import SwiftUI

/// Rows that stand where a list is about to appear: an icon, a name and a figure drawn as bars, fading down the list. Still, on
/// purpose: a moving skeleton keeps the window redrawing for the seconds it waits (the app pauses work it cannot show).
struct StatsListSkeleton: View {
    var rows = 5
    private static let nameWidths: [CGFloat] = [120, 92, 140, 80, 108]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { index in
                HStack(spacing: 9) {
                    RoundedRectangle(cornerRadius: 5).frame(width: 18, height: 18)
                    Capsule().frame(width: Self.nameWidths[index % Self.nameWidths.count], height: 8)
                    Spacer(minLength: 0)
                    Capsule().frame(width: 44, height: 8)
                }
                .foregroundStyle(Theme.Track.bar)
                .padding(.horizontal, StatsColumn.side).frame(height: StatsColumn.rowHeight)
                .opacity(1 - Double(index) * 0.17)
            }
        }
        .accessibilityHidden(true)
    }
}
