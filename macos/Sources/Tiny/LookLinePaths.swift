import SwiftUI

/// The one drawing of the app's small line chart (SE-55): where a point sits, the smooth line through a run, and the area under it. The
/// chart in the window (`LookLineChart`) and the line in the menu bar item (`MenuBarItemImage`) both call these, so the two cannot
/// drift apart. A logic type: it makes paths and strokes nothing.
enum LookLinePaths {
    /// The fill under the line fades downward from this share of the line's colour to that one.
    static let fillTop: CGFloat = 0.46, fillBottom: CGFloat = 0.14

    /// A point on a chart of `size`; `inset` keeps a hair inside the top and bottom so the stroke is never clipped (the stroke's width).
    static func place(_ point: LookLine.Point, in size: CGSize, inset: CGFloat) -> CGPoint {
        CGPoint(x: point.x * size.width, y: inset + (1 - point.y) * (size.height - 2 * inset))
    }

    /// A smooth line through the points: each segment a cubic whose handles sit midway across, as the mock draws it.
    static func curve(_ run: [LookLine.Point], in size: CGSize, inset: CGFloat) -> Path {
        Path { path in
            let points = run.map { place($0, in: size, inset: inset) }
            guard let first = points.first else { return }
            path.move(to: first)
            for (previous, point) in zip(points, points.dropFirst()) {
                let middle = (previous.x + point.x) / 2
                path.addCurve(to: point, control1: CGPoint(x: middle, y: previous.y), control2: CGPoint(x: middle, y: point.y))
            }
        }
    }

    /// The curve closed down to the chart's floor.
    static func area(_ run: [LookLine.Point], in size: CGSize, inset: CGFloat) -> Path {
        var path = curve(run, in: size, inset: inset)
        guard let first = run.first, let last = run.last else { return path }
        path.addLine(to: CGPoint(x: last.x * size.width, y: size.height))
        path.addLine(to: CGPoint(x: first.x * size.width, y: size.height))
        path.closeSubpath()
        return path
    }
}
