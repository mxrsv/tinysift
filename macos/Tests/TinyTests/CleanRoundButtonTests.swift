import AppKit
import Foundation
import TinyEngine

/// The round button's models (RD2–RD4, RD8, RD9, AC16, AC18): the ring's arcs, the
/// five hues, and the meter that turns the engine's per-item progress into a level, a count and shrinking arcs. No view.
@MainActor enum CleanRoundButtonTests {
    static func run() throws {
        try arcsEqualEachScreensBytes()
        try aCardScreenHasOneArcAndAnEmptyScreenNone()
        try theMinimumSweepChangesNoFigure()
        try screensWithoutAHueShareOneGreyArc()
        try fiveHuesStayInTheBandWithContrastVariants()
        try theLevelIsProcessedOverTotalAndNeverPastOne()
        try administratorItemsCountOnlyOncePastTheirBatch()
        try eventsThatNameNothingAreIgnored()
        try aFastRunStillTakesTheMinimumDuration()
        try arcsShortenWithTheirScreensProcessedItems()
        try theReportSettlesTheLevelAtWhatWasRemoved()
        try stopIsNotCountedAsCouldntBeRemoved()
        print("PASS: 12 CleanRoundButton checks (arcs equal bytes, one arc and none, 8° minimum, grey Other arc, five hues in the band, level over total, administrator batch, ignored events, 1.2 s minimum, arcs shorten, settled level, Stop)")
    }

    private typealias C = CleanCatalog
    private static let start = Date(timeIntervalSince1970: 1_000)
    /// Long after any run, so the pace never holds the level back.
    private static let later = Date(timeIntervalSince1970: 2_000)
    /// A `Date` keeps its seconds from 2001, so an interval of tenths of a second is good to about 1e-7.
    private static let timeSlack = 1e-5

    // MARK: Ring (RD2, RD9, AC16, AC18)

    private static func arcsEqualEachScreensBytes() throws {
        let arcs = CleanRoundRing.arcs(roundBytes: [.cachesLogs: 600, .developer: 300, .filesTrash: 100])
        try check(arcs.map(\.ids) == [["cachesLogs"], ["developer"], ["filesTrash"]], "arcs run in catalogue order")
        try check(arcs.map(\.bytes) == [600, 300, 100], "each arc carries its screen's round-button bytes")
        for (arc, share) in zip(arcs, [0.6, 0.3, 0.1]) { try check(abs(arc.sweep - share * 360) < 1e-9, "\(arc.ids) is \(share) of the ring") }
        try check(arcs.map(\.start) == [0, 216, 324], "each arc starts where the one before it ended, from the top")
        try check(abs(arcs.reduce(0) { $0 + $1.sweep } - 360) < 1e-9, "the ring closes")
        try check(arcs.map(\.hue) == [0, 1, 2], "a screen wears the hue of its place in the catalogue")
    }

    private static func aCardScreenHasOneArcAndAnEmptyScreenNone() throws {
        let one = CleanRoundRing.arcs(roundBytes: [.developer: 5])
        try check(one.count == 1 && one[0].sweep == 360 && one[0].hue == 1, "a card screen draws one whole arc in its tone")
        try check(CleanRoundRing.arcs(roundBytes: [.cachesLogs: 0, .filesTrash: 0]).isEmpty, "nothing to remove draws no arc")
        let skipped = CleanRoundRing.arcs(roundBytes: [.cachesLogs: 10, .developer: 0, .filesTrash: 10])
        try check(skipped.map(\.ids) == [["cachesLogs"], ["filesTrash"]], "a screen with nothing has no sliver")
    }

    private static func theMinimumSweepChangesNoFigure() throws {
        let arcs = CleanRoundRing.arcs(roundBytes: [.cachesLogs: 1_000_000, .developer: 3, .filesTrash: 1_000])
        try check(arcs.map(\.bytes) == [1_000_000, 3, 1_000], "the bytes are the screens' own")
        try check(arcs.allSatisfy { $0.sweep >= CleanRoundRing.minimumSweep - 1e-9 }, "no arc is under 8°")
        try check(arcs[1].sweep == CleanRoundRing.minimumSweep, "the tiny arc is drawn at 8°")
        try check(abs(arcs.reduce(0) { $0 + $1.sweep } - 360) < 1e-9, "the ring still closes after raising")
        // Raising one can push the next under the minimum: both end at 8°.
        let chain = CleanRoundRing.arcs([.init(id: "a", bytes: 1_000_000, hue: 0), .init(id: "b", bytes: 23_017, hue: 1), .init(id: "c", bytes: 1, hue: 2)])
        try check(chain[1].sweep == CleanRoundRing.minimumSweep && chain[2].sweep == CleanRoundRing.minimumSweep && abs(chain.reduce(0) { $0 + $1.sweep } - 360) < 1e-9,
                  "an arc pushed under the minimum by raising another is raised too")
    }

    private static func screensWithoutAHueShareOneGreyArc() throws {
        // Six screens: the sixth (and any after it) has no hue and joins the Other arc, which is last and grey.
        let sources = (0..<7).map { CleanRoundRing.Source(id: "s\($0)", bytes: UInt64(700 - $0 * 100), hue: $0 < CleanRoundRing.hueSlots ? $0 : nil) }
        let arcs = CleanRoundRing.arcs(sources)
        try check(arcs.count == 6, "five hued arcs and one Other")
        let other = arcs.last!
        try check(other.isOther && other.ids == ["s5", "s6"] && other.bytes == 300, "the smallest screens share the grey arc")
        try check(arcs.dropLast().allSatisfy { !$0.isOther && $0.hue != nil }, "only the grey arc has no hue")
        try check(Set(arcs.compactMap(\.hue)).count == 5, "each hue is used once")
        // A hue never moves: a screen keeps its slot whatever its size.
        let swapped = CleanRoundRing.arcs([.init(id: "a", bytes: 1, hue: 0), .init(id: "b", bytes: 900, hue: 1)])
        try check(swapped.map(\.hue) == [0, 1], "a hue follows its screen, not its rank")
        try check(C.Screen.allCases.map(\.hueSlot) == [0, 1, 2], "the three card screens take the first three hues")
    }

    /// Lightness and chroma in OKLCH, from an sRGB hex.
    private static func oklch(_ hex: UInt32) -> (l: Double, c: Double, h: Double) {
        func linear(_ shift: UInt32) -> Double {
            let v = Double((hex >> shift) & 0xFF) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        let (r, g, b) = (linear(16), linear(8), linear(0))
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        return (lightness, (a * a + bb * bb).squareRoot(), atan2(bb, a) * 180 / .pi + (bb < 0 ? 360 : 0))
    }

    private static func fiveHuesStayInTheBandWithContrastVariants() throws {
        let hues = Theme.cleanHueHex
        try check(hues.count == CleanRoundRing.hueSlots, "the palette holds as many hues as the ring has slots")
        // VX1's band, read to two decimals as the spec writes it: lightness 0.61–0.68, chroma 0.13–0.18 (dark base values).
        for (slot, hex) in hues.enumerated() {
            let value = oklch(hex.dark)
            let lightness = (value.l * 100).rounded() / 100, chroma = (value.c * 100).rounded() / 100
            try check((0.61...0.68).contains(lightness) && (0.13...0.18).contains(chroma),
                      "hue \(slot) #\(String(hex.dark, radix: 16)) is L \(lightness) C \(chroma), inside the band")
        }
        let angles = hues.map { oklch($0.dark).h }.sorted()
        let gaps = zip(angles, angles.dropFirst() + [angles[0] + 360]).map { $1 - $0 }
        try check(gaps.allSatisfy { $0 >= 30 }, "the five hues are told apart by hue, at least 30° apart")
        // Increase Contrast: every hue, and the grey, reaches 4.5:1 on its panel.
        for dark in [true, false] {
            let surface = dark ? Theme.charcoalPanel : Theme.canvasLight
            for slot in [0, 1, 2, 3, 4, nil] as [Int?] {
                let colour = Theme.cleanHueValue(slot, .full, dark: dark, increased: true)
                try check(Theme.contrast(colour, surface) >= 4.5, "hue \(slot.map(String.init) ?? "Other") reaches 4.5:1 under Increase Contrast, \(dark ? "dark" : "light")")
            }
        }
    }

    // MARK: Meter (RD3, RD4, RD8, AC16)

    private static func item(_ id: String, _ category: String, _ size: UInt64, admin: Bool = false) -> FfiPreviewItem {
        FfiPreviewItem(candidateId: id, categoryId: category, path: "/u/\(id)", sizeBytes: size, risk: .safe, covers: [], permanent: true, needsAdmin: admin)
    }

    private static func preview(_ items: [FfiPreviewItem]) -> FfiPreview {
        FfiPreview(previewId: "p1", items: items, excluded: [], bytesSelected: items.reduce(0) { $0 + $1.sizeBytes }, expiresInSeconds: 900,
                   bytesToFree: 0, bytesToFreeIsUpperBound: false, bytesToTrash: 0, bytesRequested: 0, bytesNeedingAdmin: 0)
    }

    private static func step(_ completed: UInt64, _ total: UInt64, _ path: String) -> FfiProgress {
        FfiProgress(operation: "trash", completed: completed, total: total, message: path)
    }

    /// Items a (100) and b (200) are in Caches & Logs, c (300) in Developer, d (400) in Files & Trash: total 1,000.
    private static func fourItems() -> FfiPreview {
        preview([item("a", "user-caches", 100), item("b", "user-caches", 200), item("c", "cargo", 300), item("d", "trash", 400)])
    }

    private static func theLevelIsProcessedOverTotalAndNeverPastOne() throws {
        var meter = CleanRunMeter(preview: fourItems(), startedAt: start)
        try check(meter.level(at: later) == 0 && meter.shownBytes(at: later) == 0, "nothing processed before the first event")
        // The first event names the item about to be removed, so nothing is processed yet; the second finishes the first.
        meter = meter.folding(step(0, 4, "/u/a"))
        try check(meter.level(at: later) == 0, "the item an event names is not processed yet")
        meter = meter.folding(step(1, 4, "/u/b"))
        try check(abs(meter.level(at: later) - 0.1) < 1e-9 && meter.shownBytes(at: later) == 100, "the next event finishes the one before: 100 of 1,000")
        meter = meter.folding(step(2, 4, "/u/c"))
        try check(abs(meter.level(at: later) - 0.3) < 1e-9, "300 of 1,000")
        meter = meter.folding(step(3, 4, "/u/d"))
        try check(abs(meter.level(at: later) - 0.6) < 1e-9 && meter.shownBytes(at: later) == 600, "600 of 1,000")
        meter = meter.folding(step(4, 4, "Done"))
        try check(meter.level(at: later) == 1 && meter.shownBytes(at: later) == 1_000, "the last event finishes everything")
        let past = meter.folding(step(5, 4, "/u/a")).folding(step(9, 4, "Done"))
        try check(past.level(at: later) == 1 && past.processedBytes == 1_000, "the level never runs past 1, nor counts a path twice")
        // A repeated event for the item in progress changes nothing.
        let again = CleanRunMeter(preview: fourItems(), startedAt: start).folding(step(0, 4, "/u/a")).folding(step(0, 4, "/u/a")).folding(step(1, 4, "/u/b"))
        try check(again.processedBytes == 100, "a repeated event processes nothing twice")
        // Nothing to size: items are counted.
        let empty = CleanRunMeter(preview: preview([item("z1", "user-caches", 0), item("z2", "user-caches", 0)]), startedAt: start)
            .folding(step(0, 2, "/u/z1")).folding(step(1, 2, "/u/z2"))
        try check(abs(empty.level(at: later) - 0.5) < 1e-9, "a run of empty items counts items")
    }

    private static func administratorItemsCountOnlyOncePastTheirBatch() throws {
        let items = [item("adm1", "user-caches", 500, admin: true), item("adm2", "user-caches", 500, admin: true), item("m1", "cargo", 1_000)]
        var meter = CleanRunMeter(preview: preview(items), startedAt: start)
        // Core names the administrator items while only checking them, before the dialog: nothing is removed yet.
        meter = meter.folding(step(0, 3, "/u/adm1")).folding(step(1, 3, "/u/adm2"))
        try check(meter.processedBytes == 0 && meter.level(at: later) == 0, "administrator items named during the check are not processed")
        // The first event past the batch (completed at or above their number) says the dialog is over.
        meter = meter.folding(step(2, 3, "/u/m1"))
        try check(meter.processedBytes == 1_000 && abs(meter.level(at: later) - 0.5) < 1e-9, "past the batch both administrator items are processed")
        let only = CleanRunMeter(preview: preview(Array(items.prefix(2))), startedAt: start)
            .folding(step(0, 2, "/u/adm1")).folding(step(1, 2, "/u/adm2")).folding(step(2, 2, "Done"))
        try check(only.level(at: later) == 1, "a run of administrator items alone ends with Done")
    }

    private static func eventsThatNameNothingAreIgnored() throws {
        var meter = CleanRunMeter(preview: fourItems(), startedAt: start)
        meter = meter.folding(step(0, 4, "/u/a")).folding(step(1, 4, "/somewhere/else"))
        try check(meter.processedBytes == 0, "a path outside the preview finishes nothing")
        meter = meter.folding(FfiProgress(operation: "scan", completed: 4, total: 4, message: "Done"))
        try check(meter.processedBytes == 0 && meter.level(at: later) == 0, "another operation's events are not ours")
        meter = meter.folding(step(2, 4, "Done"))
        try check(meter.processedBytes == 0, "Done before the last step is not the end")
    }

    private static func aFastRunStillTakesTheMinimumDuration() throws {
        // The engine finished in 0.1 s; the level still takes 1.2 s to fill, and the screen waits for it.
        var meter = CleanRunMeter(preview: fourItems(), startedAt: start)
        for (offset, path) in ["/u/a", "/u/b", "/u/c", "/u/d"].enumerated() { meter = meter.folding(step(UInt64(offset), 4, path)) }
        meter = meter.folding(step(4, 4, "Done"))
        let t = { (seconds: Double) in start.addingTimeInterval(seconds) }
        try check(abs(meter.level(at: t(0.3)) - 0.25) < timeSlack, "0.3 s into a 1.2 s fill: a quarter")
        try check(abs(meter.settleDelay(at: t(0.3)) - 0.9) < timeSlack, "the screen still waits 0.9 s")
        try check(meter.level(at: t(1.2)) == 1 && meter.settleDelay(at: t(1.2)) == 0 && meter.level(at: t(60)) == 1, "full at 1.2 s, and stays full")
        try check(meter.level(at: t(-5)) == 0, "a clock before the start reads empty")
        // A slow run is not held back by the pace: the level follows the engine.
        let slow = CleanRunMeter(preview: fourItems(), startedAt: start).folding(step(0, 4, "/u/a")).folding(step(1, 4, "/u/b"))
        try check(abs(slow.level(at: t(30)) - 0.1) < 1e-9, "the engine's progress leads when it is slower than the pace")
    }

    private static func arcsShortenWithTheirScreensProcessedItems() throws {
        var meter = CleanRunMeter(preview: fourItems(), startedAt: start)
        try check(meter.remainingShare(of: .cachesLogs, at: later) == 1 && meter.remainingShare(of: .filesTrash, at: later) == 1, "every arc starts whole")
        meter = meter.folding(step(0, 4, "/u/a")).folding(step(1, 4, "/u/b")).folding(step(2, 4, "/u/c"))
        try check(abs(meter.remainingShare(of: .cachesLogs, at: later) - 0) < 1e-9, "Caches & Logs, 300 of 300 processed, is gone")
        try check(meter.remainingShare(of: .developer, at: later) == 1, "Developer's item is still in progress, so its arc is whole")
        try check(meter.remainingShare(of: .filesTrash, at: later) == 1, "an untouched screen keeps its arc")
        // The pace holds the arcs back with the level.
        let paced = meter.remainingShare(of: .cachesLogs, at: start.addingTimeInterval(0.12))
        try check(abs(paced - 2.0 / 3.0) < timeSlack, "a third of the way to the level, a third of the arc is gone: \(paced)")
        try check(CleanRunMeter(preview: fourItems(), startedAt: start).remainingShare(of: .cachesLogs, at: later) == 1, "no events, no change")
    }

    private static func report(_ outcomes: [String: FfiRemovalOutcome], stopped: FfiStopReason? = nil) -> FfiRemovalReport {
        let results = ["a", "b", "c", "d"].map { id in
            FfiRemovalResult(candidateId: id, categoryId: "x", path: "/u/\(id)", sizeBytes: 0, outcome: outcomes[id] ?? .notAttempted)
        }
        return FfiRemovalReport(results: results, bytesSelected: 1_000, bytesFreed: 0, bytesFreedIsUpperBound: false, bytesMovedToTrash: 0,
                                deletedCount: 0, movedCount: 0, failedCount: 0, skippedCount: 0, notAttemptedCount: 0, stopped: stopped,
                                bytesRequested: 0, authenticationCancelled: false)
    }

    private static let failed = FfiRemovalOutcome.failed(reason: .deleteFailed, detail: "Directory not empty", sourceStillPresent: true)

    private static func theReportSettlesTheLevelAtWhatWasRemoved() throws {
        var meter = CleanRunMeter(preview: fourItems(), startedAt: start)
        for (offset, path) in ["/u/a", "/u/b", "/u/c", "/u/d"].enumerated() { meter = meter.folding(step(UInt64(offset), 4, path)) }
        meter = meter.folding(step(4, 4, "Done"))
        try check(!meter.isPartial && meter.level(at: later) == 1, "a finished run fills the face")
        // b (200) and d (400) failed: the level stops at what was removed, 400 of 1,000.
        let partial = meter.settled(by: report(["a": .deleted, "b": failed, "c": .movedToTrash, "d": failed]))
        try check(partial.isPartial && abs(partial.level(at: later) - 0.4) < 1e-9, "a partial run stops the level short: 400 of 1,000")
        try check(partial.couldntRemoveBytes == 600, "600 bytes could not be removed")
        try check(abs(partial.remainingShare(of: .cachesLogs, at: later) - 200.0 / 300.0) < 1e-9, "Caches & Logs keeps b's share of its arc, dimmed")
        try check(partial.remainingShare(of: .developer, at: later) == 0 && partial.remainingShare(of: .filesTrash, at: later) == 1, "Developer is gone, Files & Trash stays")
        let whole = meter.settled(by: report(["a": .deleted, "b": .deleted, "c": .deleted, "d": .deleted]))
        try check(!whole.isPartial && whole.level(at: later) == 1 && whole.couldntRemoveBytes == 0, "a clean run settles at 1 with nothing left")
        // The report replaces the live count: events after it change nothing.
        try check(partial.folding(step(9, 4, "Done")) == partial, "a settled meter takes no more events")
    }

    private static func stopIsNotCountedAsCouldntBeRemoved() throws {
        var meter = CleanRunMeter(preview: fourItems(), startedAt: start)
        meter = meter.folding(step(0, 4, "/u/a")).folding(step(1, 4, "/u/b"))
        // The person pressed Stop after a: b was named but not acted on, c and d were never reached.
        let stopped = meter.settled(by: report(["a": .movedToTrash], stopped: .cancelled))
        try check(stopped.isPartial && abs(stopped.level(at: later) - 0.1) < 1e-9, "Stop leaves the level at what was removed")
        try check(stopped.couldntRemoveBytes == 0, "what Stop left is not 'couldn't be removed'")
        // A stop for another reason, or a failure, is.
        let denied = meter.settled(by: report(["a": .movedToTrash, "b": failed], stopped: .automationDenied))
        try check(denied.couldntRemoveBytes == 900, "failures and the rest after an Automation denial could not be removed")
        let mixed = meter.settled(by: report(["a": .movedToTrash, "b": failed], stopped: .cancelled))
        try check(mixed.couldntRemoveBytes == 200, "a failure before Stop still counts")
    }
}
