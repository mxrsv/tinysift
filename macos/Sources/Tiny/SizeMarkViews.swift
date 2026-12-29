
import SwiftUI

extension TypeScale.Step {
    /// The step one larger than `self`: a floor's `+` after a big figure is drawn one step above the unit it follows, in the quiet ink,
    /// as the approved mock draws it on the hero.
    var plus: TypeScale.Step {
        let all = TypeScale.Step.allCases
        return all[min(all.count - 1, (all.firstIndex(of: self) ?? 0) + 1)]
    }
}

