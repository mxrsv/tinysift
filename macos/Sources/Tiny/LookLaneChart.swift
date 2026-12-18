
import Accessibility
import SwiftUI

/// The axis labels, each at its tick: the first at the leading edge, the last at the trailing edge, the ones between centred on their
/// share of the width. `10` sits a third of the way along a 15 minute axis whatever the labels' widths; spread by the room left
/// between them, it sat 40 s of the axis to the right of its time.
struct LookAxisLabels: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return CGSize(width: proposal.width ?? sizes.reduce(0) { $0 + $1.width }, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let last = subviews.count - 1
        for (index, subview) in subviews.enumerated() {
            let share = last > 0 ? CGFloat(index) / CGFloat(last) : 0
            let anchor: UnitPoint = index == 0 ? .leading : index == last ? .trailing : .center
            subview.place(at: CGPoint(x: bounds.minX + bounds.width * share, y: bounds.midY), anchor: anchor, proposal: .unspecified)
        }
    }
}

