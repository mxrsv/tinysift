import Foundation

/// Which app was behind it: the picked moment on CPU's chart, what grew on Memory's, and what used the battery since it was unplugged
/// (spec 2026-12-13-widget-board, D372). Off for release until the maintainer says so; the Develop menu turns it off and on.
enum AppHistorySwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.appHistory) }
}
