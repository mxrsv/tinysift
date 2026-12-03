import Foundation
import TinyEngine

/// What a clean run has done so far, for the round button (RD3, RD4, RD8).
/// Built from the preview the person confirmed, then folded one engine progress event at a time; it reads no clock of its own, so
/// every figure a view draws comes from `now` passed in. Logic only.
///
/// Core reports a removal step just before it acts on an item and names the item by path, in its own run order (administrator
/// items, other deletions, tools, emptying the Trash, moves), so the meter works by path and never by position:
///   - an item is processed once a later event names another item, or the final `Done` event arrives;
///   - administrator items are named while they are only being checked, before the dialog, so they count as processed only from the
///     first event past them (`completed` at or above their number) or `Done`;
///   - an event naming nothing in the preview is ignored.
/// The level counts bytes (RD4: sizes come from the preview); with nothing to size it counts items.
///
/// Public API
///   init(preview:startedAt:), folding(_:), settled(by:)
///   level(at:)               0...1, the share processed, paced so a run never fills faster than `minimumDuration` allows
///   shownBytes(at:)          the centre count, level times the total
///   remainingShare(of:at:)   a screen's arc: 1 at the start, shorter as its items are processed
///   settleDelay(at:)         how long the level still needs to reach where the run ended
///   couldntRemoveBytes       after the report: what failed or was skipped, never what the person's Stop left
///   processedIDs, currentID  the items processed so far and the one core is acting on, by candidate ID (a row's status)

struct CleanRunMeter: Equatable {
    struct Item: Equatable {
        let candidateID: String
        let path: String
        let bytes: UInt64
        /// Nil for a category no card screen owns.
        let screen: CleanCatalog.Screen?
        let admin: Bool
    }

    /// What the report said: the items removed (or handed to their tool), and those left because the person pressed Stop.
    struct Settlement: Equatable {
        let removed: Set<String>
        let leftByStop: Set<String>
    }

    /// A run that ends sooner still takes about this long to fill (RD3).
    static let minimumDuration: TimeInterval = 1.2
    /// Core's name for removal progress, and its last message when the run was not stopped.
    private static let operation = "trash"
    private static let doneMessage = "Done"

    let items: [Item]
    let startedAt: Date
    private(set) var settlement: Settlement?
    private let index: [String: Int]
    private let adminCount: Int
    let totalBytes: UInt64
    /// The preview's bytes per screen: the ring's arcs for this run (RD2).
    let totalByScreen: [CleanCatalog.Screen: UInt64]
    let arcs: [CleanRoundRing.Arc]
    private var current: Int?
    private var processed = Set<Int>()
    private var adminOver = false
    private var finished = false
    private(set) var processedBytes: UInt64 = 0
    private var processedByScreen: [CleanCatalog.Screen: UInt64] = [:]

    init(preview: FfiPreview, startedAt: Date) {
        items = preview.items.map {
            Item(candidateID: $0.candidateId, path: $0.path, bytes: $0.sizeBytes, screen: CleanCatalog.screen(of: $0.categoryId), admin: $0.needsAdmin)
        }
        self.startedAt = startedAt
        index = Dictionary(items.enumerated().map { ($1.path, $0) }, uniquingKeysWith: { first, _ in first })
        adminCount = items.filter(\.admin).count
        totalBytes = items.reduce(0) { $0.saturatingAdd($1.bytes) }
        let byScreen: [CleanCatalog.Screen: UInt64] = items.reduce(into: [:]) { sums, item in
            if let screen = item.screen { sums[screen, default: 0] = sums[screen, default: 0].saturatingAdd(item.bytes) }
        }
        totalByScreen = byScreen
        arcs = CleanRoundRing.arcs(roundBytes: byScreen)
        adminOver = adminCount == 0
    }

    // MARK: Folding

    func folding(_ event: FfiProgress) -> CleanRunMeter {
        var next = self
        next.fold(event)
        return next
    }

    private mutating func fold(_ event: FfiProgress) {
        guard event.operation == Self.operation, !finished, settlement == nil else { return }
        if event.message == Self.doneMessage, event.completed >= UInt64(items.count) {
            finished = true
            for position in items.indices { process(position) }
            return
        }
        if let named = index[event.message], !items[named].admin {
            if let before = current, before != named { process(before) }
            current = named
        }
        if !adminOver, event.completed >= UInt64(adminCount) {
            adminOver = true
            for position in items.indices where items[position].admin { process(position) }
        }
    }

    private mutating func process(_ position: Int) {
        guard processed.insert(position).inserted else { return }
        let item = items[position]
        processedBytes = processedBytes.saturatingAdd(item.bytes)
        if let screen = item.screen { processedByScreen[screen, default: 0] = processedByScreen[screen, default: 0].saturatingAdd(item.bytes) }
    }

    /// The report arrived: the level now stops at what was removed (RD8), and what Stop left is told apart from what failed.
    func settled(by report: FfiRemovalReport) -> CleanRunMeter {
        var next = self
        var removed = Set<String>(), left = Set<String>()
        for result in report.results {
            if CleanOutcome(result.outcome).isDone { removed.insert(result.candidateId) }
            else if case .notAttempted = result.outcome, report.stopped == .cancelled { left.insert(result.candidateId) }
        }
        next.settlement = Settlement(removed: removed, leftByStop: left)
        next.finished = true
        return next
    }

    // MARK: Reading

    /// What counts as done: the items removed once the report is in, otherwise the items processed so far.
    private var doneItems: [Item] {
        if let settlement { return items.filter { settlement.removed.contains($0.candidateID) } }
        return processed.sorted().map { items[$0] }
    }

    /// The share processed, never past 1.
    var fraction: Double {
        let total = totalBytes
        if settlement != nil {
            let done = doneItems
            return total > 0 ? Self.share(done.reduce(0) { $0.saturatingAdd($1.bytes) }, of: total) : Self.share(UInt64(done.count), of: UInt64(items.count))
        }
        return total > 0 ? Self.share(processedBytes, of: total) : Self.share(UInt64(processed.count), of: UInt64(items.count))
    }

    private static func share(_ part: UInt64, of whole: UInt64) -> Double { whole == 0 ? 0 : min(1, Double(part) / Double(whole)) }

    /// The level to draw: the share processed, held back so the whole fill takes at least `minimumDuration` (RD3).
    func level(at now: Date) -> Double {
        let paced = max(0, now.timeIntervalSince(startedAt)) / Self.minimumDuration
        return min(fraction, paced, 1)
    }

    /// The centre count (`449 MB`): the level times the total, so the count and the level never disagree.
    func shownBytes(at now: Date) -> UInt64 { UInt64(level(at: now) * Double(totalBytes)) }

    /// Seconds until the level reaches where the run ended; zero once it has. The screen waits this long before the done view.
    func settleDelay(at now: Date) -> TimeInterval {
        max(0, fraction * Self.minimumDuration - now.timeIntervalSince(startedAt))
    }

    /// A screen's arc, 1 whole to 0 gone: its items not yet processed. After the report it is what was not removed, which the view
    /// draws dimmed (RD8). Screens with nothing in the run read 0.
    func remainingShare(of screen: CleanCatalog.Screen, at now: Date) -> Double {
        guard let mine = totalByScreen[screen], mine > 0 else { return 0 }
        let gone: UInt64
        if settlement != nil {
            gone = doneItems.filter { $0.screen == screen }.reduce(0) { $0.saturatingAdd($1.bytes) }
        } else {
            gone = processedByScreen[screen] ?? 0
        }
        // The pace holds the level back, and the arcs keep in step with it.
        let actual = fraction
        let scale = actual > 0 ? min(1, level(at: now) / actual) : 0
        return max(0, 1 - Double(gone) / Double(mine) * scale)
    }

    /// The candidate IDs processed so far, as the level counts them before the report.
    var processedIDs: Set<String> { Set(processed.map { items[$0].candidateID }) }

    /// The item core named last and is acting on now; nil before the first event, while only administrator items were named, and once
    /// the run has ended (the final `Done` event or the report).
    var currentID: String? { finished ? nil : current.map { items[$0].candidateID } }

    /// True once the report is in and something was not removed: the arcs of that part stay, dimmed.
    var isPartial: Bool { settlement != nil && doneItems.count < items.count }

    /// After the report: bytes that failed or were skipped. What Stop left behind is not counted, since the person chose that.
    var couldntRemoveBytes: UInt64 {
        guard let settlement else { return 0 }
        return items.filter { !settlement.removed.contains($0.candidateID) && !settlement.leftByStop.contains($0.candidateID) }
            .reduce(0) { $0.saturatingAdd($1.bytes) }
    }
}
