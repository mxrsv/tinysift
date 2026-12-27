import Foundation

// How blue a tool's tile is: the more its scan found, the bluer, up to half of Smart Clean's own blue (spec 2026-12-13-widget-board,
// D292). Logic only: `BoardTools` sets the shares and `BoardTile` draws them.
//
// Public API
//   FoundFillSwitch        on in development and canary builds only
//   FoundFill.shares(of:)  each tile's share of the blue, from what each scan found

/// Whether the tools' tiles take a blue by the size they found: on in development and canary builds, where the Develop menu turns it off
/// and on; off in a release until the owner says it is on. Checks set `override`.
enum FoundFillSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.foundFill) }
}

enum FoundFill {
    /// The blue's share for the smallest find, still told from a gray tile, and for the largest, half of Smart Clean's blue.
    static let least = 0.10
    static let most = 0.50
    /// A tile takes the deepest blue only from this size on, so a board whose largest find is small stays pale.
    static let fullBytes: UInt64 = 5_000_000_000

    /// Each tile's share, by its id: its bytes against the largest find of any tool, one hidden from the board included, or `fullBytes`
    /// when that is more. A scan that found nothing takes none.
    static func shares(of found: [String: UInt64]) -> [String: Double] {
        let full = Double(max(found.values.max() ?? 0, fullBytes))
        return found.filter { $0.value > 0 }.mapValues { least + (most - least) * Double($0) / full }
    }
}
