import SwiftUI

// A name with a state beside it (the Agents row's `above one core` pill, Applications' `Running` chip) in a row too narrow for both:
// the name has the room first and keeps its full width while it fits, the state takes what is left and, in a `ViewThatFits`, falls back
// to its icon alone; only when even the icon does not fit does the name truncate at its tail.
// "Layout findings from the 1024 pt and state scenes".
//
// Public API
//   LookNameBeforeState(spacing:) { name; state }   two subviews: the name, then the state (a `ViewThatFits` ending in its icon)
//   LookNameBeforeStateColumn { name; state }       the same in a flexible, leading column: SwiftUI never asks a custom layout for its
//                                                   least width, so the column's width comes from the parent, not from the name

struct LookNameBeforeState: Layout {
    var spacing: CGFloat = Theme.Space.s2

    private struct Widths { var name: CGFloat; var state: CGSize }

    private func widths(_ width: CGFloat?, _ subviews: Subviews) -> Widths {
        let name = subviews[0].sizeThatFits(.unspecified).width
        guard subviews.count > 1 else { return Widths(name: name, state: .zero) }
        guard let width else { return Widths(name: name, state: subviews[1].sizeThatFits(.unspecified)) }
        // The state is offered what the full name leaves; a smaller offer makes it pick its icon (the last child of its `ViewThatFits`).
        let least = subviews[1].sizeThatFits(ProposedViewSize(width: 0, height: nil))
        let offer = max(least.width, width - spacing - name)
        let state = subviews[1].sizeThatFits(ProposedViewSize(width: offer, height: nil))
        return Widths(name: max(0, min(name, width - spacing - state.width)), state: state)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let sized = widths(proposal.width, subviews)
        let height = max(subviews[0].sizeThatFits(ProposedViewSize(width: sized.name, height: nil)).height, sized.state.height)
        return CGSize(width: sized.name + (subviews.count > 1 ? spacing + sized.state.width : 0), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let sized = widths(bounds.width, subviews)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
                          proposal: ProposedViewSize(width: sized.name, height: bounds.height))
        if subviews.count > 1 {
            subviews[1].place(at: CGPoint(x: bounds.minX + sized.name + spacing, y: bounds.midY), anchor: .leading,
                              proposal: ProposedViewSize(width: sized.state.width, height: bounds.height))
        }
    }
}

/// `LookNameBeforeState` in a column that takes the width its parent offers (and none of the name's), at the row's height.
struct LookNameBeforeStateColumn<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .leading) { LookNameBeforeState { content } }
    }
}
