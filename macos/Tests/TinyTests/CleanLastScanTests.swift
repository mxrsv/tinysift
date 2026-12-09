import Foundation
import TinyEngine

/// The kept Clean result against the fake engine: what a scan keeps,
/// what a cancelled or failed one leaves alone, what a run takes off, and how the sidebar reads it. Nothing is removed.
@MainActor enum CleanLastScanTests {
    static func run() async throws {
        try await scanKeepsItsTotal()
        try await cancelledOrFailedScanKeepsThePrevious()
        try await moveTakesOffWhatSucceeded()
        try await keepsOnlyWhatSurelyGoesAndShrinksAfterAScopedRescan()
        try await aSessionThatScannedSomeCategoriesKeepsTheSavedFigure()
        try await theTrashSwitchMovesItAtOnce()
        try standingAndAge()
        try unreadableValueIsNoResult()
        print("PASS: 8 kept-scan checks (scan keeps its total, empty scan replaces, cancelled/failed keep, a run clears what it ticked, the button's figure follows ticks and a relaunch, a partial session keeps the saved figure, the Trash switch moves it, standing and age, unreadable value)")
    }

    typealias T = CleanTests

    static let domain = "tinysift-clean-last-scan-check"
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let gigabyte: UInt64 = 1_000_000_000

    /// `a-child` sits inside `a`, so the movable total counts it once: 3 + 2 + 4 GB.
    static func categories() -> [FfiCleanCategory] {
        [T.category("logs", candidates: [T.candidate("a", size: 3 * gigabyte, path: "/u/a"),
                                         T.candidate("a-child", size: 1 * gigabyte, path: "/u/a/child"),
                                         T.candidate("b", size: 2 * gigabyte, path: "/u/b"),
                                         T.candidate("c", size: 4 * gigabyte, path: "/u/c")])]
    }

    /// An emptied check domain, removed again by the returned cleanup; states made on it share it as a relaunch does.
    private static func emptiedStore() -> (UserDefaults, () -> Void) {
        let store = UserDefaults(suiteName: domain)!
        store.removePersistentDomain(forName: domain)
        return (store, { store.removePersistentDomain(forName: domain) })
    }

    private static func scanKeepsItsTotal() async throws {
        let (store, cleanupStore) = emptiedStore()
        defer { cleanupStore() }
        var clock = start
        let (clean, engine, _, cleanup) = T.make(now: { clock }, defaults: store)
        defer { cleanup() }
        try check(clean.lastScan == nil, "never scanned on this Mac: no kept result")
        await engine.useCategories(categories())
        await clean.scan()?.value
        // `logs` is no Smart Clean card (the Logs card holds `user-logs` and the others), so no card is kept beside the figure (D17).
        let first = CleanLastScan(bytes: 9 * gigabyte, isLowerBound: false, finishedAt: start, cards: [])
        try check(clean.movableBytes == 9 * gigabyte && clean.lastScan == first, "a scan keeps its movable total, each path once")
        try check(CleanLastScan.load(from: store) == first, "the kept result is on disk")
        let (relaunched, _, _, cleanupRelaunched) = T.make(defaults: store)
        defer { cleanupRelaunched() }
        try check(relaunched.lastScan == first, "a relaunch reads the kept result without scanning")

        clock = start.addingTimeInterval(3_600)
        await engine.useCategories([T.category("logs")])
        await clean.scan()?.value
        let empty = CleanLastScan(bytes: 0, isLowerBound: false, finishedAt: clock, cards: [])
        try check(clean.lastScan == empty && CleanLastScan.load(from: store) == empty, "a scan that finds nothing replaces a larger result")
    }

    private static func cancelledOrFailedScanKeepsThePrevious() async throws {
        let (store, cleanupStore) = emptiedStore()
        defer { cleanupStore() }
        var clock = start
        let (clean, engine, _, cleanup) = T.make(now: { clock }, defaults: store)
        defer { cleanup() }
        await engine.useCategories(categories())
        await clean.scan()?.value
        let kept = clean.lastScan
        clock = start.addingTimeInterval(3_600)
        await engine.useCategories([T.category("logs")])
        await engine.failDiscover(with: .Cancelled)
        await clean.scan()?.value
        try check(clean.error != nil && clean.lastScan == kept && CleanLastScan.load(from: store) == kept, "a cancelled scan keeps the previous result")
        await engine.failDiscover(with: .Busy)
        await clean.scan()?.value
        try check(clean.error != nil && clean.lastScan == kept && CleanLastScan.load(from: store) == kept, "a failed scan keeps the previous result")
    }

    /// `a` moves to the Trash (`a-child` with it), `b` is deleted and `c` fails. The run clears its ticks, so Last scan follows them
    /// to nothing (HC27); `c` stays tickable. Rust's freed (2 GB) and selected (10 GB) totals would both be wrong.
    private static func moveTakesOffWhatSucceeded() async throws {
        let (store, cleanupStore) = emptiedStore()
        defer { cleanupStore() }
        let (clean, engine, _, cleanup) = T.make(now: { start }, defaults: store)
        defer { cleanup() }
        await engine.useCategories(categories())
        await clean.scan()?.value
        let outcomes: [(String, FfiRemovalOutcome)] = [
            ("a", .movedToTrash), ("a-child", .movedToTrash), ("b", .deleted),
            ("c", .failed(reason: .trashFailed, detail: "Finder error -8013", sourceStillPresent: true))]
        let sizes = Dictionary(uniqueKeysWithValues: categories()[0].candidates.map { ($0.id, $0.sizeBytes) })
        let results = outcomes.map { id, outcome in
            FfiRemovalResult(candidateId: id, categoryId: "logs", path: "/u/\(id)", sizeBytes: sizes[id]!, outcome: outcome)
        }
        await engine.answerRemoval(with: FfiRemovalReport(
            results: results, bytesSelected: 10 * gigabyte, bytesFreed: 2 * gigabyte, bytesFreedIsUpperBound: false,
            bytesMovedToTrash: 4 * gigabyte, deletedCount: 1, movedCount: 2, failedCount: 1, skippedCount: 0, notAttemptedCount: 0,
            stopped: nil, bytesRequested: 0, authenticationCancelled: false))
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        // HC27: a run leaves none of its ticks (CL11), so Last scan says what the round button now says: nothing.
        let left = CleanLastScan(bytes: 0, isLowerBound: false, finishedAt: start, cards: [])
        try check(clean.phase == .ready && clean.report != nil && clean.lastScan == left,
                  "after a run Last scan follows the cleared ticks: \(String(describing: clean.lastScan))")
        try check(CleanLastScan.load(from: store) == left, "the reduced result is on disk")
    }

    /// HC27, HC32, AC-H2: Last scan says what the round button says for the current ticks: the selected cards added up (pnpm's prune
    /// as its "up to"), never the unselected Old Downloads or Trash. A scoped rescan leaves it alone, a tick moves it, a run takes off
    /// what it removed, a relaunch reads the result, and Trash-bound rebuilt caches count when the Settings switch sends them there.
    private static func keepsOnlyWhatSurelyGoesAndShrinksAfterAScopedRescan() async throws {
        let (store, cleanupStore) = emptiedStore()
        defer { cleanupStore() }
        let (clean, engine, _, cleanup) = T.make(now: { start }, defaults: store)
        defer { cleanup() }
        let found = categories() + [
            T.category("pnpm", candidates: [T.candidate("pnpm-1", size: 6 * gigabyte, path: "/u/pnpm")], prunes: true),
            T.category("downloads-old", risk: .review, candidates: [T.candidate("dl-1", risk: .review, size: 5 * gigabyte, path: "/u/dl")],
                       comesBack: .trashOnly),
            T.category("trash", risk: .destructive, desktop: .emptyTrash, candidates: [T.candidate("trash-1", size: 7 * gigabyte, path: "/u/.Trash")],
                       comesBack: .notRecoverable),
        ]
        await engine.useCategories(found)
        await clean.scan()?.value
        try check(clean.selection.contains("pnpm-1") && clean.lastScan?.bytes == 15 * gigabyte && clean.lastScan?.isUpperBound == true,
                  "the button's figure: 9 GB ticked and pnpm's up to 6 GB, no unselected bytes: \(String(describing: clean.lastScan))")
        await clean.scan(categoryIDs: ["downloads-old"])?.value
        try check(clean.lastScan?.bytes == 15 * gigabyte, "a scoped rescan leaves the machine's figure alone")
        await engine.answerRemoval(with: FfiRemovalReport(
            results: [FfiRemovalResult(candidateId: "b", categoryId: "logs", path: "/u/b", sizeBytes: 2 * gigabyte, outcome: .deleted,
                                       extent: .removed, bytesFreed: 2 * gigabyte)],
            bytesSelected: 2 * gigabyte, bytesFreed: 2 * gigabyte, bytesFreedIsUpperBound: false, bytesMovedToTrash: 0, deletedCount: 1,
            movedCount: 0, failedCount: 0, skippedCount: 0, notAttemptedCount: 0, stopped: nil, bytesRequested: 0, authenticationCancelled: false))
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: ["b"])
        try check(clean.lastScan?.bytes == 2 * gigabyte && clean.lastScan?.isUpperBound == nil, "HC27: it follows the ticks: \(String(describing: clean.lastScan))")
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        try check(clean.lastScan?.bytes == 0, "the run takes off what it removed: \(clean.lastScan?.bytes ?? 0)")
        let (relaunched, _, _, cleanupRelaunched) = T.make(defaults: store)
        defer { cleanupRelaunched() }
        try check(relaunched.lastScan?.bytes == 0, "a relaunch reads the shrunk figure")

        clean.setTrashesRebuilt(true)
        await clean.scan()?.value
        try check(clean.lastScan?.bytes == 15 * gigabyte && clean.lastScan?.isUpperBound == nil,
                  "HC32: with the switch on, the caches and pnpm's whole cache move to the Trash and count in the button: \(String(describing: clean.lastScan))")
    }

    /// HC27: a session whose discovery covers only some categories is not the Mac's figure, so neither a tick nor its scan replaces
    /// the saved one.
    private static func aSessionThatScannedSomeCategoriesKeepsTheSavedFigure() async throws {
        let (store, cleanupStore) = emptiedStore()
        defer { cleanupStore() }
        let (first, firstEngine, _, cleanupFirst) = T.make(now: { start }, defaults: store)
        defer { cleanupFirst() }
        await firstEngine.useCategories(categories())
        await first.scan()?.value
        let saved = first.lastScan
        let (relaunched, engine, _, cleanup) = T.make(now: { start.addingTimeInterval(3_600) }, defaults: store)
        defer { cleanup() }
        await engine.useCategories([T.category("user-caches", candidates: [T.candidate("uc-1", size: 2 * gigabyte, path: "/u/caches/one")])])
        await relaunched.scan(categoryIDs: ["user-caches"])?.value
        try check(saved?.bytes == 9 * gigabyte && relaunched.lastScan == saved, "a scoped scan keeps the saved figure: \(String(describing: relaunched.lastScan))")
        relaunched.setTicks(in: ["user-caches"], to: [])
        try check(relaunched.lastScan == saved && CleanLastScan.load(from: store) == saved,
                  "a tick in a partial session keeps it too: \(String(describing: relaunched.lastScan))")
    }

    /// HC27: the Settings switch changes where items go and what a tool prunes, so the button's figure, and Last scan, move at once.
    private static func theTrashSwitchMovesItAtOnce() async throws {
        let (store, cleanupStore) = emptiedStore()
        defer { cleanupStore() }
        let (clean, engine, _, cleanup) = T.make(now: { start }, defaults: store)
        defer { cleanup() }
        await engine.useCategories(categories() + [T.category("pnpm", candidates: [T.candidate("pnpm-1", size: 6 * gigabyte, path: "/u/pnpm")], prunes: true)])
        await clean.scan()?.value
        try check(clean.lastScan?.isUpperBound == true, "pnpm's prune is an up to: \(String(describing: clean.lastScan))")
        clean.setTrashesRebuilt(true)
        try check(clean.lastScan?.bytes == 15 * gigabyte && clean.lastScan?.isUpperBound == nil,
                  "with the switch on pnpm's cache moves whole, so Last scan follows before any scan: \(String(describing: clean.lastScan))")
    }

    private static func standingAndAge() throws {
        let reason = CleanLastScan(bytes: CleanLastScan.reasonBytes, isLowerBound: false, finishedAt: start)
        let small = CleanLastScan(bytes: CleanLastScan.reasonBytes - 1, isLowerBound: true, finishedAt: start)
        try check(reason.standing(at: start) == .reason && small.standing(at: start) == .small, "exactly 5 GB is a reason; a byte less is small")
        try check(reason.standing(at: start.addingTimeInterval(CleanLastScan.freshFor)) == .reason, "exactly 7 days old is still fresh")
        try check(reason.standing(at: start.addingTimeInterval(CleanLastScan.freshFor + 1)) == .stale
                  && small.standing(at: start.addingTimeInterval(CleanLastScan.freshFor + 1)) == .stale, "7 days and 1 second is stale")
        let ages: [(TimeInterval, String)] = [(59, "just now"), (3_600, "1 hour ago"), (86_400 + 3_600, "1 day ago"),
                                              (2 * 86_400, "2 days ago"), (9 * 86_400 + 3_600, "9 days ago")]
        for (elapsed, expected) in ages {
            let read: String = reason.age(at: start.addingTimeInterval(elapsed))
            try check(read == expected, "age after \(Int(elapsed)) s reads \(expected), never weeks (got \(read))")
        }
        let later = start.addingTimeInterval(2 * 86_400)
        let size: String = CleanCopy.bytes(small.bytes)
        let found: String = small.summary(at: later)
        let empty: String = CleanLastScan(bytes: 0, isLowerBound: true, finishedAt: start).summary(at: later)
        let expected = "Last scan: at least \(size) to free · 2 days ago"
        try check(found == expected, "the idle screen reads the kept total and its age")
        try check(empty == "Last scan: nothing to clean · 2 days ago", "the idle screen reads an empty result")
    }

    private static func unreadableValueIsNoResult() throws {
        let (store, cleanupStore) = emptiedStore()
        defer { cleanupStore() }
        store.set(Data("not json".utf8), forKey: CleanLastScan.defaultsKey)
        try check(CleanLastScan.load(from: store) == nil, "a corrupt value loads as no result")
        let (clean, _, _, cleanup) = T.make(defaults: store)
        defer { cleanup() }
        try check(clean.lastScan == nil, "a corrupt value is no result at launch, never an error")
        store.set("57 GB", forKey: CleanLastScan.defaultsKey)
        try check(CleanLastScan.load(from: store) == nil, "a value of another type loads as no result")
    }
}
