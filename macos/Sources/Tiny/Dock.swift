
import SwiftUI
import TinyEngine

extension Theme {
    /// Clean's stage tone (`Theme.cleanStage` runs mint to cyan) as a status tone: an opportunity, never the warning tone.
    static let cleanTone = StatusTone(.systemCyan, darkText: 0.55, lightText: 0.55, darkFill: 0.18, lightFill: 0.14, lightLit: 0.35)
}
