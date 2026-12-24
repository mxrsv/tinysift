import Foundation

/// What follows a scheduled scan when the schedule may also Clean (spec 2026-12-22-scheduled-clean). Plain values in, an answer out: this
/// file and `ScheduledClean.swift` compile alone.
enum ScheduledCleanTests {
    struct Failure: Error { let message: String }

    @MainActor static func run() async throws {
        try whileTheChoiceIsOffAScanNeverCleans()
        try turnedOnAFinishedScanGoesOnToClean()
        try aPersonBackInTheAppIsNeverCleanedUnder()
        try aCleanSaysWhatItMovedAndHowToGetTheSpace()
        try whatStayedIsSaid()
        try nothingToTakeSaysNothingAboutCleaning()
        try aCleanThatMovedNothingNeverSaysItMoved()
        try aStopBeforeTheFirstItemIsNotAFailure()
        try await turnedOffTheCleanIsNeverCalled()
        try await turnedOnItCleansOnceAndSaysOneThing()
        try await someoneBackInTheAppStopsItBeforeTheClean()
        try anEmptyItemThatMovedIsNeverCalledNothing()
        try await aRunThatBrokeOffSendsThemToTheTrash()
        try whatWasCleanedIsNotTickedOnTheFirstOpen()
        print("PASS: 14 scheduled clean checks")
    }

    private static func whileTheChoiceIsOffAScanNeverCleans() throws {
        try expect(!ScheduledCleanRule.cleans(isOn: false, quiet: true), "off: the scan only looks")
    }

    private static func turnedOnAFinishedScanGoesOnToClean() throws {
        try expect(ScheduledCleanRule.cleans(isOn: true, quiet: true), "on: the scan goes on to clean")
    }

    private static func aPersonBackInTheAppIsNeverCleanedUnder() throws {
        try expect(!ScheduledCleanRule.cleans(isOn: true, quiet: false), "someone is using the app: the scan only looks")
    }

    private static func aCleanSaysWhatItMovedAndHowToGetTheSpace() throws {
        try expectWords(moved: 1_200_000_000, items: 1, stayed: 0, "Moved 1200 MB to the Trash. Empty the Trash to free the space.")
    }

    private static func whatStayedIsSaid() throws {
        try expectWords(moved: 5_000_000, items: 1, stayed: 1, "Moved 5 MB to the Trash, 1 item stayed. Empty the Trash to free the space.")
        try expectWords(moved: 5_000_000, items: 1, stayed: 3, "Moved 5 MB to the Trash, 3 items stayed. Empty the Trash to free the space.")
    }

    private static func nothingToTakeSaysNothingAboutCleaning() throws {
        try expectWords(moved: 0, items: 0, stayed: 0, nil)
    }

    private static func aCleanThatMovedNothingNeverSaysItMoved() throws {
        try expectWords(moved: 0, items: 0, stayed: 1, "Couldn’t move 1 item to the Trash. Nothing was removed.")
        try expectWords(moved: 0, items: 0, stayed: 2, "Couldn’t move 2 items to the Trash. Nothing was removed.")
    }

    private static func aStopBeforeTheFirstItemIsNotAFailure() throws {
        let words = ScheduledCleanCopy.body(moved: 0, items: 0, stayed: 2, stopped: true) { "\($0)" }
        try expect(words == "Stopped before anything moved to the Trash.", "stopped, got \(words ?? "nothing")")
    }

    /// Runs the flow after a finished scan and keeps what it called, in order.
    @MainActor private static func calls(isOn: Bool, quiet: Bool = true, outcome: ScheduledCleanFlow.Outcome = .nothing) async -> [String] {
        var calls: [String] = []
        let flow = ScheduledCleanFlow(isOn: { isOn }, isQuiet: { quiet },
                                      clean: { calls.append("clean"); return outcome },
                                      sayFound: { calls.append("found") }, say: { calls.append($0) },
                                      amount: { "\($0 / 1_000_000) MB" })
        await flow.scanFinished()
        return calls
    }

    @MainActor private static func turnedOffTheCleanIsNeverCalled() async throws {
        let off = await calls(isOn: false, outcome: .done(moved: 5_000_000, items: 1, stayed: 0))
        try expect(off == ["found"], "off: the scan's own notice and no clean, got \(off)")
    }

    @MainActor private static func turnedOnItCleansOnceAndSaysOneThing() async throws {
        let on = await calls(isOn: true, outcome: .done(moved: 5_000_000, items: 1, stayed: 0))
        try expect(on == ["clean", "Moved 5 MB to the Trash. Empty the Trash to free the space."], "on: one clean, then its words, got \(on)")
    }

    @MainActor private static func someoneBackInTheAppStopsItBeforeTheClean() async throws {
        let busy = await calls(isOn: true, quiet: false, outcome: .done(moved: 5_000_000, items: 1, stayed: 0))
        try expect(busy == ["found"], "someone is using the app: the scan's notice and no clean, got \(busy)")
    }

    @MainActor private static func aRunThatBrokeOffSendsThemToTheTrash() async throws {
        let broken = await calls(isOn: true, outcome: .unknown)
        try expect(broken == ["clean", "TinySift could not confirm what it moved. Check the Trash."], "a run that broke off, got \(broken)")
        let nothing = await calls(isOn: true, outcome: .nothing)
        try expect(nothing == ["clean", "found"], "nothing to take: the scan's own notice, got \(nothing)")
    }

    /// A scheduled scan keeps the ticks a scan by hand would have set for the first open; the Clean after it took some of those items.
    private static func whatWasCleanedIsNotTickedOnTheFirstOpen() throws {
        let left = ScheduledCleanRule.heldTicks(["cache", "log", "stayed"], afterCleaning: ["cache", "log"])
        try expect(left == ["stayed"], "the first open ticks only what is still there, got \(left)")
    }

    /// An empty folder weighs nothing, and still went to the Trash.
    private static func anEmptyItemThatMovedIsNeverCalledNothing() throws {
        try expectWords(moved: 0, items: 1, stayed: 2, "Moved 0 MB to the Trash, 2 items stayed. Empty the Trash to free the space.")
    }

    private static func expectWords(moved: UInt64, items: Int, stayed: Int, _ expected: String?) throws {
        let words = ScheduledCleanCopy.body(moved: moved, items: items, stayed: stayed) { "\($0 / 1_000_000) MB" }
        try expect(words == expected, "moved \(moved), stayed \(stayed): got \(words ?? "nothing")")
    }

    private static func expect(_ condition: Bool, _ message: String) throws {
        guard condition else { throw Failure(message: message) }
    }
}
