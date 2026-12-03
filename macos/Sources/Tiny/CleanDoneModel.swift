import Foundation
import TinyEngine

// What Smart Clean's done screen says after a run (SM5, AC14; amended by
// FG2, FG3, RM2, SL8, AC-H9). Logic only.
//
// Public API
//   CleanDoneModel.make(clean:screens:afterRun:)   nil when no run finished, or it neither removed anything nor left a cause to name
//   CleanDoneModel.ranSince(_:clean:)              true when a run since `before` returned a report (a failed run leaves the record as it was)
//   freedBytes / freedMark                         measured by core for the latest run (FG2), never the planned amount or the scan's sizes
//   freedParts                                     the freed part of the disk bar per screen, in the screen's tone (VX1)
//   trashBytes                                     moved to the Trash (FG3): not freed; its line, with Empty Trash, exists only when non-zero
//   failures / couldntBytes                        what the run left, by cause (RM2); never what Stop left (RD8)
//   holdsSpaceLine                                 when the disk's free space rose by less than half of what was freed (FG2)
//   reading                                        the disk reading taken after the run, for the free line and the bar

struct CleanDoneModel: Equatable {
    struct ScreenShare: Equatable {
        let screen: CleanCatalog.Screen
        let bytes: UInt64
    }

    /// Deleted for good, as the run's report counts it (each path once, a tool-pruned cache by what the prune measured).
    let freedBytes: UInt64
    /// `up to` when the volume could not tell which blocks were shared (core's upper bound).
    let freedMark: CleanSizeMark
    let trashBytes: UInt64
    /// Handed to a tool (simulator runtimes): macOS frees it later, so it is neither freed nor in the Trash.
    let requestedBytes: UInt64
    /// What the run left, by cause, largest first (RM2); what the person's Stop left behind is in none.
    let failures: [CleanFailureGroup]
    /// How much the disk's free space rose since the run began, the larger of the readings after it (FG2, open question 4).
    let freeRise: Int64?
    let reading: HeadroomReading?
    /// What each screen's categories contributed to `freedBytes`, in screen order, empty parts left out. Sums are taken per screen, so
    /// they can pass `freedBytes` by a path two screens share; the bar only uses their proportions.
    let freedByScreen: [ScreenShare]

    init(freedBytes: UInt64, trashBytes: UInt64 = 0, requestedBytes: UInt64 = 0, failures: [CleanFailureGroup] = [], upperBound: Bool = false,
         freeRise: Int64? = nil, reading: HeadroomReading? = nil, freedByScreen: [ScreenShare] = []) {
        self.freedBytes = freedBytes
        self.freedByScreen = freedByScreen.filter { $0.bytes > 0 }
        self.trashBytes = trashBytes
        self.requestedBytes = requestedBytes
        self.failures = failures
        self.freeRise = freeRise
        freedMark = upperBound ? .upTo : .exact
        self.reading = reading
    }

    /// The same figures with the run report's latest free-space rise: the second reading comes about 30 s after the first.
    func rising(_ rise: Int64?) -> CleanDoneModel {
        CleanDoneModel(freedBytes: freedBytes, trashBytes: trashBytes, requestedBytes: requestedBytes, failures: failures,
                       upperBound: freedMark == .upTo, freeRise: rise, reading: reading, freedByScreen: freedByScreen)
    }

    /// What the run could not remove, every cause but "already gone".
    var couldntBytes: UInt64 { failures.filter(\.isFailure).reduce(0) { $0.saturatingAdd($1.bytes) } }

    /// FG2: the free space rose by less than half of what was measured as freed, so macOS still holds part of it.
    var holdsSpaceLine: String? {
        guard let freeRise, freedBytes > 0, freeRise < Int64(clamping: freedBytes / 2) else { return nil }
        return "macOS still holds part of this space, in snapshots or purgeable space."
    }

    /// The freed part of the bar split by screen, in bytes that add up to `freedOnBar`. Without a per-screen breakdown, one unnamed part.
    var freedParts: [(screen: CleanCatalog.Screen?, bytes: Int64)] {
        let width = freedOnBar
        guard width > 0 else { return [] }
        let weights = freedByScreen.map { Double($0.bytes) }
        let total = weights.reduce(0, +)
        guard total > 0 else { return [(nil, width)] }
        var left = width
        return freedByScreen.enumerated().map { index, part in
            // The last part takes the rounding remainder, so the parts add up to the width exactly.
            let bytes = index == freedByScreen.count - 1 ? left : min(left, Int64((Double(width) * weights[index] / total).rounded()))
            left -= bytes
            return (part.screen, bytes)
        }
    }

    var freed: CleanFigure { CleanFigure(bytes: freedBytes, mark: freedMark) }

    /// "1.2 GB moved to the Trash"; nil when nothing went there.
    var trashLine: String? { trashBytes > 0 ? "\(CleanCopy.bytes(trashBytes)) moved to the Trash" : nil }

    /// "20.8 GB removal requested; macOS frees it later"; nil when no tool was asked.
    var requestedLine: String? { requestedBytes > 0 ? "\(CleanCopy.bytes(requestedBytes)) removal requested; macOS frees it later" : nil }

    /// "85.51 GB free on this Mac"; nil without a reading.
    var freeLine: String? { reading.map { "\(CleanCopy.bytes(UInt64(max(0, $0.freeNow)))) free on this Mac" } }

    /// The part of the free space the run made, as the bar marks it. It cannot be wider than the free space itself.
    var freedOnBar: Int64 { reading.map { min(Int64(clamping: freedBytes), $0.freeNow) } ?? 0 }

    /// True when a run that started with `before` as the record has since returned a report. A run that threw (core busy, a stale
    /// preview) leaves the record untouched, and `make` would then describe the run before it.
    @MainActor static func ranSince(_ before: CleanRunOutcomes?, clean: CleanState) -> Bool {
        clean.runOutcomes != nil && clean.runOutcomes != before
    }

    /// `screens`: the card screens this done screen speaks for (Smart Clean passes all three); other categories are left out. Every
    /// figure is the latest report's: when all of its items sit in `screens`, its own totals (blocks shared between items counted once);
    /// otherwise the sum of the measured bytes of the items that do. Never a scan size (FG2).
    @MainActor static func make(clean: CleanState, screens: [CleanCatalog.Screen], afterRun: HeadroomReading?) -> CleanDoneModel? {
        guard let report = clean.report, clean.runOutcomes != nil else { return nil }
        let inScope = report.results.filter { CleanCatalog.screen(of: $0.categoryId).map(screens.contains) == true }
        let whole = inScope.count == report.results.count
        var shown = report
        shown.results = inScope
        let failures = CleanFailureGroup.groups(shown, trashRows: CleanCopy.trashRows(clean.categories))
        guard inScope.contains(where: { CleanOutcome($0.outcome).isDone }) || !failures.isEmpty else { return nil }
        var byScreen: [CleanCatalog.Screen: UInt64] = [:]
        for result in inScope {
            guard let screen = CleanCatalog.screen(of: result.categoryId) else { continue }
            byScreen[screen] = byScreen[screen, default: 0].saturatingAdd(result.bytesFreed)
        }
        func sum(_ outcome: CleanOutcome) -> UInt64 {
            inScope.filter { CleanOutcome($0.outcome) == outcome }.reduce(0) { $0.saturatingAdd($1.sizeBytes) }
        }
        return CleanDoneModel(
            freedBytes: whole ? report.bytesFreed : inScope.reduce(0) { $0.saturatingAdd($1.bytesFreed) },
            trashBytes: whole ? report.bytesMovedToTrash : sum(.moved),
            requestedBytes: whole ? report.bytesRequested : sum(.requested),
            failures: failures,
            upperBound: whole ? report.bytesFreedIsUpperBound : inScope.contains(where: \.bytesFreedIsUpperBound),
            freeRise: clean.runRecorder.current?.freeRise, reading: afterRun,
            freedByScreen: CleanCatalog.Screen.allCases.map { ScreenShare(screen: $0, bytes: byScreen[$0] ?? 0) })
    }
}
