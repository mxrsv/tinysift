import Foundation
import TinyEngine

/// Every pnpm store and headless Chrome's leftovers on the Smart Clean sheet (spec 2026-12-25-pnpm-stores-headless-chrome, AC5 to AC7).
/// Fakes only: no pnpm runs and nothing is cleaned.
@MainActor enum SmartCleanLockedCachesTests {
    static func run() async throws {
        ToolLeftoversSwitch.override = true
        SmartCleanSummarySwitch.override = true
        // The locked lines stand without the held caches' switch.
        HeldCachesSwitch.override = false
        defer {
            ToolLeftoversSwitch.override = nil
            SmartCleanSummarySwitch.override = nil
            HeldCachesSwitch.override = nil
        }
        try await theScanAsksOnlyWithTheSwitch()
        try await aStoreAndTheLeftoversSayWhatTheyAre()
        try await aLockedCacheIsListedAndNeverCounted()
        try await onlyLockedCachesFoundStillShowTheirGroups()
        try aKeptFolderHasNoLine()
        try everyReasonHasWords()
        print("PASS: 6 locked cache checks (asked for only with the switch and by Smart Clean, the rows' names and words, a locked cache listed "
              + "outside the total, a scan with nothing else, a Kept folder left out, each reason's words)")
    }

    private typealias T = CleanTests
    private struct CheckFailure: Error { let message: String; init(_ message: String) { self.message = message } }

    private static let stores = "/u/Library/pnpm/store"
    private static let headless = "/u/Library/Caches/Google/Chrome-headless"

    /// Store v11 with its pnpm, v3 with none; headless Chrome's leftovers offered, or locked while `running`.
    private static func found(running: Bool = false) -> [FfiCleanCategory] {
        var pnpm = T.category("pnpm", risk: .review, desktop: .removeWithTool, candidates: [
            T.candidate("pnpm-1", risk: .review, size: 3_000, path: "\(stores)/v11", evidence: [.prunedBy(version: "12.18")], upperBound: true),
        ], comesBack: .redownload, prunes: true)
        pnpm.locked = [FfiLockedCache(path: "\(stores)/v3", reason: .noMatchingPnpm, sizeBytes: 1_000)]
        var caches = T.category("user-caches", candidates: [T.candidate("uc-1", size: 100, path: "/u/Library/Caches/a")])
        if running {
            caches.locked = [FfiLockedCache(path: headless, reason: .headlessChromeRunning, sizeBytes: 800)]
        } else {
            caches.candidates.append(T.candidate("uc-2", size: 800, path: headless))
        }
        return [caches, pnpm]
    }

    private static func scanned(_ categories: [FfiCleanCategory]) async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(categories)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, engine, cleanup)
    }

    private static func review(_ clean: CleanState) -> BoardReview {
        BoardReview.make(clean: clean, busy: false, now: Date(), appName: OpenAppName { _ in nil }, xcode: .absent)
    }

    private static func theScanAsksOnlyWithTheSwitch() async throws {
        defer { ToolLeftoversSwitch.override = true }
        for on in [true, false] {
            ToolLeftoversSwitch.override = on
            let (_, engine, cleanup) = await scanned(found())
            defer { cleanup() }
            let asked = await engine.requestedOptions
            try check(!asked.isEmpty && asked.allSatisfy { $0.everyPnpmStore == on && $0.headlessChrome == on }, "switch \(on)")
        }
        try check(ToolLeftovers.name(categoryID: "pnpm", path: "\(stores)/v11") == nil, "off, a row keeps the name it had")
    }

    private static func aStoreAndTheLeftoversSayWhatTheyAre() async throws {
        let (clean, _, cleanup) = await scanned(found())
        defer { cleanup() }
        guard let packages = BoardReviewItems(clean: clean, cardID: "pkg", home: "/u")?.items.first,
              let leftovers = BoardReviewItems(clean: clean, cardID: "user-caches", home: "/u")?.items.first else {
            throw CheckFailure("no items")
        }
        try check(packages.row.name == "pnpm store v11" && packages.tickable, packages.row.name)
        try check(packages.row.line(head: true) == "pnpm removes what no project uses · with pnpm 12.18", packages.row.line(head: true))
        try check(ToolLeftovers.pnpmFact([]) == "pnpm removes what no project uses", "a version that was not read is left out")
        try check(leftovers.row.name == "Headless Chrome leftovers", leftovers.row.name)
        try check(leftovers.row.line(head: true).hasPrefix("From finished background runs"), leftovers.row.line(head: true))
        try check(clean.selection.isSuperset(of: ["pnpm-1", "uc-2"]), "both start ticked: \(clean.selection)")
    }

    private static func aLockedCacheIsListedAndNeverCounted() async throws {
        let (clean, _, cleanup) = await scanned(found(running: true))
        defer { cleanup() }
        let sheet = review(clean)
        guard let packages = sheet.rows.first(where: { $0.id == "pkg" }), let caches = sheet.rows.first(where: { $0.id == "user-caches" }) else {
            throw CheckFailure("rows: \(sheet.rows.map(\.id))")
        }
        try check(packages.locked.map(\.name) == ["pnpm store v3"] && packages.locked.map(\.reason) == ["No installed pnpm can clean it"],
                  "\(packages.locked)")
        try check(caches.locked.map(\.name) == ["Headless Chrome leftovers"] && caches.locked.map(\.bytes) == [800], "\(caches.locked)")
        try check(!packages.heldOnly && packages.discloses && sheet.openApps.isEmpty, "the group stays as it is, with nothing to quit for")
        try check(caches.figure == CleanCopy.bytes(100), "a locked size is in no figure: \(caches.figure)")
    }

    private static func onlyLockedCachesFoundStillShowTheirGroups() async throws {
        var categories = found(running: true)
        for index in categories.indices { categories[index].candidates = []; categories[index].totalBytes = 0 }
        let (clean, _, cleanup) = await scanned(categories)
        defer { cleanup() }
        let sheet = review(clean)
        try check(sheet.body == .groups && Set(sheet.rows.map(\.id)) == ["pkg", "user-caches"], "\(sheet.body) \(sheet.rows.map(\.id))")
        try check(sheet.rows.allSatisfy { $0.heldOnly && $0.check == .off && !$0.discloses && $0.heldOnlyReason == SmartCleanLockedCaches.lockedOnlyReason },
                  "their boxes are off, and no app is named")
        try check(!sheet.canClean && !sheet.emptySections.flatMap(\.groups).contains { ["pkg", "user-caches"].contains($0.id) }
                  && !sheet.empty.contains { ["pkg", "user-caches"].contains($0.id) }, "not said to hold nothing as well")
    }

    private static func aKeptFolderHasNoLine() throws {
        let rule = FfiProtectionRule(id: "r", path: stores, scope: .directory, pathExists: true)
        let left = SmartCleanHeldCaches.withoutKept(found(running: true), rules: [rule])
        try check(left[1].locked.isEmpty && left[0].locked.count == 1, "\(left.map(\.locked))")
    }

    private static func everyReasonHasWords() throws {
        let words = [FfiLockReason.noMatchingPnpm, .driveDisconnected(drive: "Work Disk"), .headlessChromeRunning, .packageRunning, .usedRecently,
                     .unknown(detail: "x")]
            .map(SmartCleanLockedCaches.words)
        try check(words == ["No installed pnpm can clean it", "Connect Work Disk first: a project there uses it", "Headless Chrome is running",
                            "A tool in it is running", "Used in the last 24 hours", "TinySift couldn’t check that it is safe to clean"], "\(words)")
    }
}
