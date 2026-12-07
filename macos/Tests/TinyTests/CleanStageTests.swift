import Foundation
import TinyEngine

/// Clean's waiting stage: when "nothing" shows, the place count and its absence, the disk pill and the scan outcomes the
/// stage tells apart. Fixtures only; no real scan runs.
@MainActor enum CleanStageTests {
    static func run() async throws {
        try nothingOnlyWhenEveryPlaceCameBackEmpty()
        try copyOmitsTheCountWhenUnknown()
        try progressReadsFromTheCore()
        try diskPillAppearsFromWarning()
        try await placeCountComesFromTheEngine()
        try await scanOutcomesAreTold()
        print("PASS: 6 clean stage checks (nothing condition, copy without a count, progress figures, disk pill cut-offs, place count seam, failed and cancelled scans)")
    }

    private typealias T = CleanTests

    private static func nothingOnlyWhenEveryPlaceCameBackEmpty() throws {
        let empty = T.category("a"), alsoEmpty = T.category("b")
        try check(CleanState.foundNothing([empty, alsoEmpty]), "empty found categories are nothing")
        try check(CleanState.foundNothing([]), "no categories is nothing")
        try check(!CleanState.foundNothing([empty, T.category("c", candidates: [T.candidate("c-1")])]), "a movable item is not nothing")
        try check(!CleanState.foundNothing([T.category("ollama-models", desktop: .reportOnly(reason: .notPerPathTrash), candidates: [T.candidate("o-1")])]),
                  "a report-only hit is not nothing")
        try check(!CleanState.foundNothing([empty, T.category("f", status: .failed(detail: "boom"))]), "a failed provider is not nothing")
        try check(!CleanState.foundNothing([T.category("u", status: .unavailable(reason: "no tool"))]), "an unavailable provider is not nothing")
        try check(!CleanState.foundNothing([T.category("r", status: .appRunning(app: "Xcode"))]), "a skipped provider is not nothing")
        try check(!CleanState.foundNothing([T.category("x", refused: [FfiRefusedPath(path: "/p", reason: "git")])]),
                  "a refused path is not nothing")
    }

    private static func copyOmitsTheCountWhenUnknown() throws {
        try check(CleanStageCopy.idleText(places: 29) == "29 places where caches, logs and leftovers pile up. Read-only: nothing moves until you confirm.",
                  "idle text with a count")
        try check(CleanStageCopy.idleText(places: nil) == "Places where caches, logs and leftovers pile up. Read-only: nothing moves until you confirm.",
                  "idle text without a count")
        try check(CleanStageCopy.nothingText(places: 29) == "All 29 places came back empty. Caches grow back as you build and browse.",
                  "nothing text with a count")
        try check(CleanStageCopy.nothingText(places: nil) == "Every place came back empty. Caches grow back as you build and browse.",
                  "nothing text without a count")
        try check(!CleanStageCopy.idleText(places: nil).contains(where: \.isNumber) && !CleanStageCopy.nothingText(places: nil).contains(where: \.isNumber),
                  "no number appears without a count")
    }

    private static func progressReadsFromTheCore() throws {
        let update = FfiProgress(operation: "scan", completed: 21, total: 29, message: "Old screenshots")
        try check(CleanStageCopy.percent(update) == 72 && CleanStageCopy.count(update) == "21 of 29", "21 of 29 is 72%")
        try check(CleanStageCopy.percent(FfiProgress(operation: "scan", completed: 29, total: 29, message: "")) == 100, "all places is 100%")
        let unknown = FfiProgress(operation: "scan", completed: 3, total: nil, message: "x")
        try check(CleanStageCopy.percent(unknown) == nil && CleanStageCopy.count(unknown) == nil, "no total, no percent and no count")
        try check(CleanStageCopy.percent(nil) == nil && CleanStageCopy.count(nil) == nil, "before the first update there is nothing to show")
    }

    private static func diskPillAppearsFromWarning() throws {
        func disk(used: UInt64, total: UInt64 = 1_000) -> FfiDiskCapacity {
            FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: total, availableBytes: total - used)
        }
        try check(CleanStageCopy.diskPill(disk(used: 849)) == nil, "below 85% there is no pill")
        try check(CleanStageCopy.diskPill(nil) == nil, "no reading, no pill")
        try check(CleanStageCopy.diskPill(FfiDiskCapacity(name: "x", mountPoint: "/", totalBytes: 10, availableBytes: 20)) == nil,
                  "an impossible reading is no pill")
        let warning = CleanStageCopy.diskPill(disk(used: 850))
        try check(warning?.severity == .warning && warning?.text == "Macintosh HD is 85% full", "85% is a warning with its percent")
        try check(CleanStageCopy.diskPill(disk(used: 949))?.severity == .warning, "94.9% is still a warning")
        let critical = CleanStageCopy.diskPill(disk(used: 950))
        try check(critical?.severity == .critical && critical?.text == "Macintosh HD is almost full (95%)", "95% is critical with a word")
        try check(CleanStageCopy.diskPill(disk(used: 9_996, total: 10_000))?.text == "Macintosh HD is almost full (99%)",
                  "the percent rounds down, so a nearly full disk never reads 100%")
    }

    private static func placeCountComesFromTheEngine() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await clean.loadPlaceCount()
        try check(clean.placeCount == nil, "an engine that cannot say leaves the count unknown")
        await engine.setPlaces(29)
        await clean.loadPlaceCount()
        try check(clean.placeCount == 29, "the engine's count is used")
        await engine.setPlaces(30)
        await clean.loadPlaceCount()
        try check(clean.placeCount == 29, "the count is asked for once it is known")
    }

    private static func scanOutcomesAreTold() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories([T.category("a"), T.category("b")])
        await clean.scan()?.value
        try check(clean.phase == .ready && CleanState.foundNothing(clean.categories) && clean.error == nil, "an empty scan is ready with nothing")
        await engine.useCategories([T.category("a", candidates: [T.candidate("a-1")])])
        await clean.scan()?.value
        try check(!CleanState.foundNothing(clean.categories), "a scan with an item is not nothing")
        await engine.failDiscover(with: .Busy)
        await clean.scan()?.value
        try check(clean.phase == .idle && clean.error != nil && !clean.scanCancelled, "a failed scan is idle with its message and not cancelled")
        await engine.failDiscover(with: .Cancelled)
        await clean.scan()?.value
        try check(clean.phase == .idle && clean.error != nil && clean.scanCancelled, "a cancelled scan says so")
        await engine.failDiscover(with: nil)
        await clean.scan()?.value
        try check(!clean.scanCancelled && clean.error == nil, "a new scan forgets the last outcome")
    }
}
