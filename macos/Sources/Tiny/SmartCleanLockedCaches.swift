import Foundation
import TinyEngine

// Every pnpm store, and what headless Chrome runs left (spec 2026-12-25-pnpm-stores-headless-chrome): the names and words of their items,
// and the line of one that nothing can clean safely now. Logic only; `SmartCleanLockedLineView` draws the line.
//
// Public API
//   ToolLeftoversSwitch         on in development and canary builds only
//   ToolLeftovers               an item's name and where it comes from, in place of its folder's name
//   SmartCleanLockedCaches      what a scan measured and does not offer, per group, with why

/// Whether a scan looks for every pnpm store and offers headless Chrome's leftovers on their own: on in development and canary builds, where
/// the Develop menu turns it off and on; off in a release until the owner says it is on. Checks and scenes set `override`.
enum ToolLeftoversSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.toolLeftovers) }
}

enum ToolLeftovers {
    static let headlessChrome = "Headless Chrome leftovers"
    static let headlessChromeOrigin = "From finished background runs"
    static let pnpmRemoves = "pnpm removes what no project uses"

    /// `pnpm store v11` for a store's folder, `Headless Chrome leftovers` for Chrome's; nil for any other item, and while the switch is off.
    static func name(categoryID: String, path: String) -> String? {
        guard ToolLeftoversSwitch.isOn else { return nil }
        switch categoryID {
        case "pnpm": return "pnpm store \((path as NSString).lastPathComponent)"
        case "user-caches" where isHeadlessChrome(path): return headlessChrome
        default: return nil
        }
    }

    /// The words of a pnpm store's row: `pnpm removes what no project uses · with pnpm 12.18`.
    static func pnpmFact(_ evidence: [FfiEvidence]) -> String {
        for case .prunedBy(let version) in evidence { return "\(pnpmRemoves) · with pnpm \(version)" }
        return pnpmRemoves
    }

    static func isHeadlessChrome(_ path: String) -> Bool { path.hasSuffix("/Library/Caches/Google/Chrome-headless") }
}

enum SmartCleanLockedCaches {
    /// One cache the scan measured and does not offer: its name, why, and its size, with nothing to press.
    struct Line: Equatable, Identifiable {
        let path: String
        let name: String
        let reason: String
        let bytes: UInt64
        var id: String { path }
    }

    /// Why a group's box is off when all it holds is locked.
    static let lockedOnlyReason = "Nothing in this group can be cleaned now"

    /// Per card, its locked caches, largest first. A card over the same categories as another (Recent Projects) lists none, as
    /// `SmartCleanHeldCaches.byCard` does.
    static func byCard(categories: [FfiCleanCategory], entries: [CleanCatalog.SmartEntry]) -> [String: [Line]] {
        let byID = Dictionary(categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var cards: [String: [Line]] = [:]
        for entry in entries where entry.part == .idle {
            let lines = entry.card.categoryIDs.compactMap { byID[$0] }.flatMap { category in
                category.locked.map { cache in
                    Line(path: cache.path,
                         name: ToolLeftovers.name(categoryID: category.id, path: cache.path)
                             ?? (category.id == FoundMore.npxID ? packagesName : nil) ?? (cache.path as NSString).lastPathComponent,
                         reason: words(cache.reason), bytes: cache.sizeBytes)
                }
            }
            if !lines.isEmpty { cards[entry.card.id] = lines.sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.path < $1.path } }
        }
        return cards
    }

    /// Its folder is named by a hash, which says nothing.
    static let packagesName = "npx packages"

    static func words(_ reason: FfiLockReason) -> String {
        switch reason {
        case .noMatchingPnpm: "No installed pnpm can clean it"
        case .driveDisconnected(let drive): "Connect \(drive) first: a project there uses it"
        case .headlessChromeRunning: "Headless Chrome is running"
        case .packageRunning: "A tool in it is running"
        case .usedRecently: "Used in the last 24 hours"
        case .unknown: "TinySift couldn’t check that it is safe to clean"
        }
    }
}
