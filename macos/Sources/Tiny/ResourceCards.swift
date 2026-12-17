import SwiftUI

/// Sizes from the approved mock ("Layout").
enum ResourceLayout {
    static let gap = Theme.Space.gap
    static let padding = Theme.Space.card
    /// One app row wherever apps are listed (Overview's ranking, the CPU and RAM lists): its height, a figure's bar
    /// and value, and the two together, so an app reads the same size on every screen.
    static let rowHeight: CGFloat = 44
    static let barHeight: CGFloat = 6
}

extension Theme {
    static let caption = Font.scaled(.caption)
}

/// Diagonal stripes rising to the right, clipped to their frame.
struct DiagonalHatch: View {
    let color: Color
    let lineWidth: CGFloat
    /// Between stripes, along the width.
    let step: CGFloat

    var body: some View {
        Canvas { context, size in
            var path = Path()
            var x: CGFloat = -size.height
            while x < size.width {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += step
            }
            context.stroke(path, with: .color(color), lineWidth: lineWidth)
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

