import Foundation
import TinyEngine

/// What a card says about one category (CR4, SN2). Pure data: the ledger
/// below records which categories have a result, `CleanState` reads the rest from its current discovery.

/// Size, item count and whether the size is a floor, taken from a category's items without what a run already cleaned.
struct CleanCategorySummary: Equatable {
    var bytes: UInt64
    var itemCount: Int
    /// Unreadable entries were left out, so `bytes` is "at least".
    var isLowerBound: Bool
}

enum CleanCategoryReading: Equatable {
    /// Never scanned, or only scanned by a scan that was stopped or failed before it finished.
    case notScanned
    case scanning
    case results(CleanCategorySummary)
    /// Scanned and nothing was found, or the engine had no such category on this Mac.
    case nothingFound
    /// Found nothing because macOS refused to let the app read it (unreadable paths, no items).
    case noPermission
    /// Not scanned because the owning app is open.
    case skipped(app: String)
    /// A tool the category needs is missing, or a safety probe could not answer; `reason` is core's own text ("docker was not found").
    /// A card still reads it as nothing found (T0); the row and the page say why.
    case unavailable(reason: String)
    /// The provider ran and failed; `reason` is core's own text. Unlike an absent tool, this is a scan that did not finish.
    case failed(reason: String)
    case reportOnly(CleanCategorySummary)
}

/// Which categories the accumulated results speak for, which are being scanned, and which wait for the running operation
/// (SN2, SN5, SN6).
struct CleanScopeLedger: Equatable {
    /// Every category some completed scan asked for and nothing replaced since. One the discovery does not hold was scanned
    /// and had nothing (T0: core skips a provider whose folder or tool is absent).
    private(set) var covered: Set<String> = []
    private(set) var scanning: Set<String> = []
    /// Asked for while a scan or a clean ran; they run together as one scan when it ends (SN6).
    private(set) var queued: Set<String> = []
    /// The current discovery answered a list of IDs, so a card screen is showing it: the catalogue's report-only
    /// categories (SC3) cannot be ticked in it, with or without a scope set.
    private(set) var fromIDList = false

    /// A scan starts. A scan of some categories leaves every other result as it is (SN2); the all-categories scan of the old
    /// Clean screen drops them all, as it always did.
    mutating func begin(scanning ids: Set<String>, keepingResults: Bool) {
        if !keepingResults { covered = [] }
        scanning = ids
    }

    /// The scan ended with a discovery: `ids` are current again.
    mutating func finish(covering ids: Set<String>, fromIDList: Bool) {
        self.fromIDList = fromIDList
        covered.formUnion(ids)
        scanning = []
    }

    /// The scan failed or was stopped: every result stays as it was (SN2).
    mutating func fail() { scanning = [] }

    mutating func enqueue(_ ids: [String]) { queued.formUnion(ids) }

    /// What waited, now taken to run; the queue is empty afterwards. Stop calls it and drops the answer.
    @discardableResult
    mutating func dequeue() -> Set<String> {
        defer { queued = [] }
        return queued
    }
}

/// What a run did to one item, for the badge where its size was (CS5).
enum CleanItemOutcome: Equatable {
    case deleted
    case moved
    case requested
    case notCleaned(reason: String)
    /// Gone through another category's item: the same path, or a folder above it.
    case alreadyRemoved
}

/// Ticked or available items of a set of categories, each path once (CS3).
struct CleanScopeTotals: Equatable {
    var count = 0
    /// Without the tool-pruned caches (uv, pnpm in permanent mode), as the other Clean figures: a prune keeps what projects
    /// still use and frees far less than the cache's size.
    var bytes: UInt64 = 0
    /// What those caches would free at most, counted apart.
    var pruneBytes: UInt64 = 0
    /// Paths shared or nested between items were counted once, so the rows would add up to more.
    var lostOverlap = false
    /// Unreadable entries or an app's folders left out (a running browser): the figure is "at least".
    var isFloor = false
    /// The same flags as the other Clean figures, for their copy (a shared-block upper bound has no mark here).
    var uncertainty = CleanSizeUncertainty()
}

struct CleanScopeFigures: Equatable {
    /// What the ticks in the scope would clean.
    var selected = CleanScopeTotals()
    /// Everything in the scope that could be ticked.
    var available = CleanScopeTotals()
}
