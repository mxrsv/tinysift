import Foundation

/// Which logical cores are Performance and which Efficiency. Core's per-core list is in logical CPU order, so the kinds line up with
/// it by index.
enum CoreKind: Equatable, Sendable {
    case performance, efficiency
}

