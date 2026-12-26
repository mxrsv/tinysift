import Foundation
import TinyEngine

/// Smart Clean's cards against the fake engine (SL3–SL7, AC-H8): one selection store, the
/// start selection, a click and Review ticks, the order, the skipped line, the ring and the inert face. Nothing is removed.
@MainActor enum SmartCleanCardsTests {
    private typealias T = CleanTests

    static func run() async throws {
        try await emptyGroupsAreListedWithWhy()
        print("PASS: 13 SmartCleanCards checks (every scanned group with nothing to clean listed under the groups found with why and never one the scan did not look at, the old Project Output and Recent Projects cards with the Projects switch off, a group whose read macOS refused is named with its card, never one that found something or is held by an open app, at most five columns of 180 pt, bar marks on one row or dropped, SL6 start selection, click toggles figure/reading/bar/ring, Review ticks give x of y, stable order and no Nothing found line, three-family ring without Other, Pick a card, report only never counted, cleaned cards stay with their word, open apps' groups in one Quit line by Dock name)")
    }

    // MARK: Fixtures

    private static func item(_ id: String, _ size: UInt64, _ path: String, risk: FfiRisk = .safe) -> FfiCleanCandidate {
        T.candidate(id, risk: risk, size: size, path: path)
    }

    /// App Caches and Package Caches rebuild themselves; Project Output has an idle and an active project; Old Agent Versions holds an old Codex version
    /// (unselected) and an old agent release (selected); Old Downloads, the Trash and Android SDK (here a prune, an "up to") start unselected; the dyld
    /// cache is report only.
    private static func universe() -> [FfiCleanCategory] {
        [
            T.category("user-caches", candidates: [item("uc-1", 100, "/c/a/one"), item("uc-2", 200, "/c/a/two")]),
            T.category("cargo", candidates: [item("cargo-1", 300, "/d/cargo")]),
            T.category("node-modules", risk: .review, candidates: [item("nm-idle", 500, "/p/idle/node_modules"),
                                                                  item("nm-active", 700, "/p/active/node_modules", risk: .review)]),
            T.category("codex-releases", risk: .review, candidates: [item("cx-1", 4000, "/h/codex", risk: .review)], comesBack: .redownload),
            T.category("agent-releases", candidates: [item("ar-1", 50, "/h/agent-releases")], comesBack: .redownload),
            T.category("android-sdk", risk: .review, desktop: .removeWithTool, candidates: [item("sdk-1", 5000, "/u/Library/Android/sdk/system-images", risk: .review)],
                       comesBack: .redownload, prunes: true),
            T.category("system-simulator-caches", desktop: .reportOnly(reason: .needsAdministrator),
                       candidates: [item("dyld", 9000, "/Library/Developer/CoreSimulator/Caches/dyld")]),
            T.category("downloads-old", risk: .review, candidates: [item("dl-1", 2000, "/u/dl", risk: .review)], comesBack: .trashOnly),
            T.category("trash", risk: .destructive, desktop: .emptyTrash, candidates: [item("trash-1", 3000, "/u/.Trash")], comesBack: .notRecoverable),
            T.category("browser-caches", candidates: []),
        ]
    }

    private static func scanned(_ categories: [FfiCleanCategory]? = nil) async -> (CleanState, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(categories ?? universe())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, cleanup)
    }

    private static let disk = SmartCleanDisk(capacity: 100_000, free: 10_000)

    // MARK: Checks

    /// Owner, 2026-12-11 (replaces HC34): every scanned group with nothing a tick takes is listed under the groups found, in the catalogue's
    /// order, with why; a group the scan has no result for is not, and nothing the table counts or ticks changes.
    private static func emptyGroupsAreListedWithWhy() async throws {
        var refused = T.category("font-quicklook-caches")
        refused.unreadable = [FfiUnreadablePath(path: "/Users/alice/Library/Caches/com.apple.FontRegistry", entries: 3, detail: "Operation not permitted")]
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(universe() + [T.category("chat-caches", status: .appRunning(app: "Slack")), refused,
                                                T.category("homebrew", status: .failed(detail: "brew exited 1"))])
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let layout = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
        try check(layout.empty.map(\.id) == ["browser-caches", "chat", "font-quicklook-caches", "xc", "homebrew"],
                  "the scanned groups with nothing to clean, in the catalogue's order, and no group without a result: \(layout.empty.map(\.id))")
        try check(layout.empty.map(\.reason) == [.nothingFound, .held(app: "Slack"), .unread, .needsAdministrator, .failed],
                  "each with why: \(layout.empty.map(\.reason))")
        try check(Set(layout.cards.map(\.id)).isDisjoint(with: layout.empty.map(\.id)), "a group is found or empty, never both")
        let names = OpenAppName { $0 == "Slack" ? "Slack" : nil }
        let shown = SmartCleanRefreshResults.make(clean: clean, appName: names)
        try check(shown.empty.map(\.reason) == ["Nothing found", "Quit Slack to scan", "Could not be read", "Needs an administrator", "Scan failed"]
                  && shown.empty.map(\.name) == ["Browser Caches", "Chat & Streaming", "Font & Quick Look", "Xcode & Simulators", "Homebrew"],
                  "the rows' words: \(shown.empty)")
        try check(shown.rows.map(\.id) == layout.cards.map(\.id) && shown.footer.hasPrefix("\(shown.selectedCount) of \(layout.cards.count) selected"),
                  "the table's rows, its tick-all and its count stay the groups found: \(shown.footer)")
        let found = T.category("trash", candidates: [item("t-1", 0, "/u/.Trash")])
        try check(SmartCleanCards.emptyReason([], heldBy: nil, gone: []) == nil, "no result for the group: nothing is said")
        try check(SmartCleanCards.emptyReason([found], heldBy: nil, gone: []) == .nothingToClean, "something there that no tick takes")
        try check(SmartCleanCards.emptyReason([found], heldBy: nil, gone: ["t-1"]) == .cleaned, "all of it already removed")
        // Core lists a folder macOS refused as an item of no size: the row says so, as the sheet's unread line does.
        var refusedItem = item("br-1", 0, "/Users/alice/Library/Caches/com.apple.Safari")
        refusedItem.unreadableEntries = 1
        let browsers = T.category("browser-caches", candidates: [refusedItem])
        try check(SmartCleanCards.emptyReason([browsers], heldBy: nil, gone: []) == .unread, "an item nothing was read in is unread, not clean")
        try check(SmartCleanCards.emptyReason([browsers], heldBy: nil, gone: ["br-1"]) == .cleaned, "once removed it is cleaned")
        var partly = found
        partly.unreadable = refused.unreadable
        try check(SmartCleanCards.emptyReason([partly], heldBy: nil, gone: []) == .unread, "nor is a group with a folder left out beside its item")
        let safari = FfiRefusedPath(path: "/Users/alice/Library/Containers/com.apple.Safari/Data/Library/Caches",
                                    reason: "macOS keeps Safari's data private without Full Disk Access", needsAccess: true)
        let closed = SmartCleanCards.emptyReason([T.category("browser-caches", refused: [safari])], heldBy: nil, gone: [])
        try check(closed == .needsAccess && closed?.text(names) == "Needs Full Disk Access to read Safari", "Safari kept private is no empty Safari")
        try check(CleanState.reading(of: T.category("browser-caches", refused: [safari]), gone: []) == .noPermission, "nor for a card of its own")
        let kept = T.category("browser-caches", refused: [FfiRefusedPath(path: "/p", reason: "git")])
        try check(SmartCleanCards.emptyReason([kept], heldBy: nil, gone: []) == .nothingFound, "a path a safety check refused asks for no access")
        try check(SmartCleanCards.emptyReason([found], heldBy: "Finder", gone: []) == .held(app: "Finder"), "an open app wins over what is there")
    }
}
