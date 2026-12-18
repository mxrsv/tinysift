
import SwiftUI

extension TypeScale.Step {
    /// The step one larger than `self`: a floor's `+` after a big figure is drawn one step above the unit it follows, in the quiet ink,
    /// as the approved mock draws it on the hero.
    var plus: TypeScale.Step {
        let all = TypeScale.Step.allCases
        return all[min(all.count - 1, (all.firstIndex(of: self) ?? 0) + 1)]
    }
}

extension View {
    /// The mark's `trail` hangs past this view's trailing edge without taking room, in `color` and the surrounding font unless `font` says
    /// otherwise. Nothing is drawn for a mark with no trail.
    func hangingTrail(_ mark: CleanSizeMark, color: Color, font: Font? = nil) -> some View {
        // Hung on the view, not laid out beside it: the `+` starts at the view's trailing edge, on its baseline, and overflows to the
        // right, so the view's own width, and the digits, stay put. No `if` around it: the overlay does not see an alignment guide set
        // under a conditional, and the `+` then lands on the figure's last letter. An empty trail draws nothing.
        let trail = Text(mark.trail).foregroundStyle(color)
        return overlay(alignment: Alignment(horizontal: .trailing, vertical: .firstTextBaseline)) {
            (font.map { trail.font($0) } ?? trail).fixedSize().alignmentGuide(.trailing) { $0[.leading] }
        }
    }
}
