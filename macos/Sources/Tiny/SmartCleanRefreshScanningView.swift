
import SwiftUI

/// SC-M01's staggered rise (the mock's `fu`): 10 pt below and clear, then up and in over 0.5 s.
enum SmartCleanHeroRise {
    static let distance: CGFloat = 10
    static let time = 0.5
}

extension View {
    /// SC-M01's staggered rise: 10 pt below and clear while `entering`, then up and in over 0.5 s after `delay`.
    func heroRising(_ entering: Bool, after delay: Double, moves: Bool, arrived: Bool) -> some View {
        opacity(entering ? 0 : 1).offset(y: entering ? SmartCleanHeroRise.distance : 0)
            .animation(moves ? Theme.Motion.ease(SmartCleanHeroRise.time).delay(delay) : nil, value: arrived)
    }
}

