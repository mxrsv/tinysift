import Foundation
import TinyEngine

/// The refreshed Smart Clean page from Clean on (AC-SC5, AC-SC6, AC-SC7): the confirmation
/// under `the selected groups`, the run read per group from recorded meter events, Stop, and Done. Against the fake engine and recorded
/// events; nothing real is removed.
@MainActor enum SmartCleanRefreshRunTests {
    private typealias T = CleanTests

    static func run() async throws {
        try await theConfirmationIsTodaysUnderTheGroupsName()
        try await selectedToCleansBoxIsTheDialogsLines()
        try await recentProjectsRebuildNoteInTheOldSmartClean()
        try await theRunReadsTheMeterPerGroup()
        try await stopEndsTheRunAsStoppedAndLeavesTheRestUnprocessed()
        try await aStopBeforeAnythingWasRemovedIsDoneWithNothingCleaned()
        try await onlyThePersonsStopKeepsTicks()
        try await doneDropsEmptiedGroupsNamesHeldAppsAndCleansWhatIsTicked()
        try doneLinesAreTodaysFactsButInUse()
        try await doneSaysWhatMovedToTheTrash()
        try await smartCleansOwnRunIsCleaningThenDoneAndAThrowShowsItsError()
        try await aRunStartedElsewhereIsNeverSmartCleans()
        try await aRunStartedElsewhereThatThrowsNeverShowsSmartCleansDone()
        try await doneEmptyTrashLeavesDoneWhenNothingRuns()
        try await aRescanQueuedBehindTheTrashScanDropsDone()
        try await aFailedScanOrPreviewShowsTodaysNotice()
        try await aRunThatLeftSomethingIsATriangleOnTheRow()
        try theCleaningLineSaysTheRunWaitsForThePassword()
        print("PASS: 18 Smart Clean refresh run checks (a run that left something warns in the status and is a triangle on the row while another page is open; the cleaning line says the run waits for the password; the old Recent Projects card names its rebuild in the confirmation and the box, with the Projects switch off; Done's Empty Trash leaves Done on a Cancel and on an empty Trash, says the Trash is empty only when it was read and is, and a rescan queued behind its scan still drops Done; the confirmation is today's under the selected groups with Recent Projects, a prune and the Trash; Selected to clean's box is the dialog's lines after its count, the line that can't be undone bold; N of M, the bytes level, each group's status and the footer from recorded events, paced; Stop reads Cleanup Stopped, leaves the rest unprocessed and keeps its ticks (SR-2), so the next preview lists only them and Clean asks again; a Stop before anything was removed is Done with 0 KB cleaned and every tick kept; a run stopped by anything but the person clears its ticks as before; Done drops emptied groups (they leave the run's table), says in use by the app, cleans only what is ticked; Done's lines are today's facts but in-use; a move to the Trash is named with Empty Trash; Smart Clean's own run is Cleaning then Done, a run that throws shows its error over Results and never the earlier Done; Large Files' Empty Trash is Results with ticks locked, never Cleaning or Done; a run from elsewhere that throws after Done is Results with its error, never that Done; a failed scan or preview shows today's notice)")
    }

    // MARK: Fixtures

    /// App Caches (uc-1 100, uc-2 200), Logs & Crash Reports (lg-1 300), Downloaded packages (cg-1 400, cg-2 500): ticked by the scan
    /// (CS1), 1,500 in all. Old Downloads (dl-1 900) starts unticked.
    private static func universe() -> [FfiCleanCategory] {
        [
            T.category("user-caches", candidates: [T.candidate("uc-1", size: 100, path: "/c/uc-1"), T.candidate("uc-2", size: 200, path: "/c/uc-2")]),
            T.category("user-logs", candidates: [T.candidate("lg-1", size: 300, path: "/l/lg-1")]),
            T.category("cargo", candidates: [T.candidate("cg-1", size: 400, path: "/d/cargo/cg-1"), T.candidate("cg-2", size: 500, path: "/d/cargo/cg-2")],
                       comesBack: .redownload),
            T.category("downloads-old", risk: .review, candidates: [T.candidate("dl-1", risk: .review, size: 900, path: "/u/Downloads/dl-1")],
                       comesBack: .trashOnly),
        ]
    }

    /// The confirmation's cases (AC-SC5): App Caches; Project Output (idle) and Recent Projects (in use); Android SDK, here a prune; the Trash.
    private static func confirmationUniverse() -> [FfiCleanCategory] {
        [
            T.category("user-caches", candidates: [T.candidate("uc-1", size: 100, path: "/c/uc-1")]),
            T.category("node-modules", risk: .review, candidates: [T.candidate("nm-idle", size: 700, path: "/p/old/node_modules"),
                                                                  T.candidate("nm-active", risk: .review, size: 800, path: "/p/kit/node_modules")],
                       comesBack: .rebuild(command: "npm install")),
            T.category("android-sdk", risk: .review, desktop: .removeWithTool, candidates: [T.candidate("sdk-1", risk: .review, size: 5_000, path: "/u/Library/Android/sdk/system-images")],
                       comesBack: .redownload, prunes: true),
            T.category("trash", risk: .destructive, desktop: .emptyTrash, candidates: [T.candidate("tr-1", risk: .destructive, size: 1_500, path: "/u/.Trash")],
                       comesBack: .notRecoverable),
        ]
    }

    /// The Trash (tr-1 1,500), never ticked by the scan: Done's and Large Files' Empty Trash take it.
    private static func trash() -> FfiCleanCategory {
        T.category("trash", risk: .destructive, desktop: .emptyTrash,
                   candidates: [T.candidate("tr-1", risk: .destructive, size: 1_500, path: "/u/.Trash")], comesBack: .notRecoverable)
    }

    private static func scanned(_ categories: [FfiCleanCategory]) async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(categories)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, engine, cleanup)
    }

    private static func layout(_ clean: CleanState) -> SmartCleanCards.Layout {
        SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
    }

    /// Only these cards ticked, each as its click takes it (SL6).
    private static func tick(_ cards: [String], in clean: CleanState) {
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: [])
        for card in cards { clean.toggle(card: card) }
    }

    /// The band's Clean on Smart Clean's path (staged preview, `ConfirmDialog`, run), with the dialog answered by `answer`.
    /// Returns the run once confirmed.
    /// Presses Smart Clean's Clean through the page's own hooks, so the run is marked as Smart Clean's (SR-2).
    private static func pressClean(_ clean: CleanState, scope: CleanControlScope,
                                   onConfirmed: @escaping @MainActor () -> Void = {},
                                   answer: @escaping @MainActor (ConfirmationCopy) -> Bool) async throws -> Task<Void, Never>? {
        var run: Task<Void, Never>?
        var answered = false
        var hooks = SmartCleanRefreshConfirmation.hooks(clean: clean, close: {})
        let marks = hooks.cleanConfirmed
        hooks.cleanConfirmed = { confirmed in
            marks(confirmed)
            run = confirmed.run
            onConfirmed()
        }
        var operations = CleanCardsOperations(clean: clean, navigation: CleanCardsNavigation(), screen: .cachesLogs, hooks: hooks)
        operations.screenScoped = false
        operations.showConfirmation = { _, copy, _, decide in answered = true; decide(answer(copy)) }
        operations.requestClean(scope, rowID: nil, busy: false)
        try await until { answered }
        // Cancel puts the ticks back on a task of its own.
        for _ in 0..<20 { await Task.yield() }
        return run
    }

    /// Progress and answers reach the main actor on tasks of their own, so a check waits for the state it expects.
    private static func until(_ condition: () async -> Bool) async throws {
        for _ in 0..<400 {
            if await condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        throw CheckFailure(message: "the flow never reached the state the check waits for")
    }

    // MARK: Confirmation (SC-F50, AC-SC5)

    /// Today's copy, with only the scope's name changed: the same title, amount, sentences, rebuild note, labels and roles, for a plain
    /// selection, one with Recent Projects, a prune and the Trash. `copy(_:removal:clean:)` builds exactly what the dialog shows.
    private static func theConfirmationIsTodaysUnderTheGroupsName() async throws {
        let (clean, _, cleanup) = await scanned(confirmationUniverse())
        defer { cleanup() }
        let name = SmartCleanRefreshConfirmation.scopeName
        try check(name == "the selected groups", "the refreshed page's scope name")
        let cases: [(cards: [String], check: (ConfirmationCopy) -> Bool, what: String)] = [
            (["user-caches"], { $0.title == "Clean \(name)?" && $0.isDestructive && $0.confirmLabel == "Clean" }, "a plain selection"),
            (["android-sdk"], { $0.title == "Prune \(name)?" }, "a prune"),
            (["trash"], { $0.title == "Empty the Trash?" && $0.confirmLabel == "Empty Trash" && $0.isDestructive }, "the Trash"),
        ]
        for (cards, expected, what) in cases { try await confirmationCopyIsTodays(clean, cards: cards, expected: expected, what: what) }
    }

    /// One case of `theConfirmationIsTodaysUnderTheGroupsName`: the page's confirmation for `cards` is today's copy under the new name.
    private static func confirmationCopyIsTodays(_ clean: CleanState, cards: [String], expected: (ConfirmationCopy) -> Bool, what: String) async throws {
        let today = "the selected cards", name = SmartCleanRefreshConfirmation.scopeName
        do {
            tick(cards, in: clean)
            let ticks = clean.selection
            let removal = layout(clean).selection
            var before: ConfirmationCopy?, after: ConfirmationCopy?, built: ConfirmationCopy?
            _ = try await pressClean(clean, scope: SmartCleanCards.confirmationScope(name: today, removal: removal, clean: clean)) {
                before = $0
                return false
            }
            _ = try await pressClean(clean, scope: SmartCleanRefreshConfirmation.scope(removal: removal, clean: clean)) { shown in
                after = shown
                // The preview's own copy, as the dialog's path asks for it, named by this page.
                built = clean.requestMove().map { SmartCleanRefreshConfirmation.copy($0, removal: removal, clean: clean) }
                return false
            }
            guard let before, let after else { throw CheckFailure(message: "\(what): no confirmation") }
            let renamed = ConfirmationCopy(title: before.title.replacingOccurrences(of: today, with: name),
                                           message: before.message.replacingOccurrences(of: today, with: name), confirmLabel: before.confirmLabel,
                                           isDestructive: before.isDestructive, cancelLabel: before.cancelLabel, detail: before.detail)
            try check(after == renamed && after.message.contains("from \(name).") && !after.message.contains(today),
                      "\(what): today's copy under the new name:\n\(after)\nvs\n\(before)")
            try check(built == after, "\(what): copy(_:removal:clean:) is what the dialog shows: \(String(describing: built))")
            try check(expected(after), "\(what): \(after)")
            try check(clean.selection == ticks, "\(what): Cancel leaves the ticks as they were")
        }
    }

    /// The build-output cards a folder's Smart Clean still shows (switch off reaches them). With the Projects switch off, Recent Projects (in use) adds the rebuild
    /// note to the confirmation and to the `Selected to clean` box.
    private static func recentProjectsRebuildNoteInTheOldSmartClean() async throws {
        ProjectsPageSwitch.override = false
        defer { ProjectsPageSwitch.override = nil }
        let (clean, _, cleanup) = await scanned(confirmationUniverse())
        defer { cleanup() }
        try await confirmationCopyIsTodays(clean, cards: ["out", "recent"], expected: { $0.message.hasSuffix("kit rebuilds on its next install or build.") },
                                           what: "with Recent Projects")
        try await boxIsTheDialogsLines(clean, cards: ["out", "recent"], what: "with Recent Projects")
        try await boxIsTheDialogsLines(clean, cards: ["user-caches", "out", "recent", "android-sdk", "trash"], what: "all of them, old cards")
        tick(["recent"], in: clean)
        try check(SmartCleanSelectedToClean.facts(removal: layout(clean).selection, clean: clean).last?.text == "kit rebuilds on its next install or build.",
                  "Recent Projects' note closes the box")
    }

    /// SC-F40: `Selected to clean`'s box says what the band's Clean would confirm, before any preview: the dialog's message after its
    /// `N items · <figure> from the selected groups.`, one line per sentence and the rebuild note, the line that cannot be undone bold.
    private static func selectedToCleansBoxIsTheDialogsLines() async throws {
        let (clean, _, cleanup) = await scanned(confirmationUniverse())
        defer { cleanup() }
        let cases: [(cards: [String], what: String)] = [
            (["user-caches"], "a plain selection"), (["android-sdk"], "a prune"), (["trash"], "the Trash"),
            (["user-caches", "android-sdk", "trash"], "all of them"),
        ]
        for (cards, what) in cases { try await boxIsTheDialogsLines(clean, cards: cards, what: what) }
        tick([], in: clean)
        try check(SmartCleanSelectedToClean.facts(removal: layout(clean).selection, clean: clean).isEmpty, "nothing ticked: no box")
        let joined = "Apps and tools make these again. 2.1\u{00A0}GB can’t be put back. Emptying the Trash also empties it on your other disks, and anything added meanwhile."
        try check(SmartCleanSelectedToClean.lines(of: joined).joined(separator: " ") == joined && SmartCleanSelectedToClean.lines(of: joined).count == 3,
                  "a decimal point never splits a line")
    }

    /// One case of `selectedToCleansBoxIsTheDialogsLines`: the box equals the lines the dialog shows after its count.
    private static func boxIsTheDialogsLines(_ clean: CleanState, cards: [String], what: String) async throws {
        let name = SmartCleanRefreshConfirmation.scopeName
        tick(cards, in: clean)
        let removal = layout(clean).selection
        let facts = SmartCleanSelectedToClean.facts(removal: removal, clean: clean)
        var shown: ConfirmationCopy?
        _ = try await pressClean(clean, scope: SmartCleanRefreshConfirmation.scope(removal: removal, clean: clean)) {
            shown = $0
            return false
        }
        guard let shown else { throw CheckFailure(message: "\(what): no confirmation") }
        let box = facts.map(\.text).joined(separator: " ")
        let count = shown.message.replacingOccurrences(of: " " + box, with: "")
        try check(!facts.isEmpty && shown.message.hasSuffix(" " + box) && count.hasSuffix("from \(name).")
                  && SmartCleanSelectedToClean.lines(of: count).count == 1,
                  "\(what): the box is the dialog's lines after its count:\n\(facts.map(\.text))\nvs\n\(shown.message)")
        try check(facts.filter(\.cannotBeUndone).map(\.text) == facts.map(\.text).filter { $0.hasSuffix("can’t be put back.") },
                  "\(what): only the line that can't be undone is bold: \(facts)")
    }

    // MARK: Cleaning in place (SC-U60, SC-F60, AC-SC6)

    private static let start = Date(timeIntervalSince1970: 1_000)
    /// Long after any run, so the pace never holds the level back.
    private static let later = Date(timeIntervalSince1970: 2_000)

    private static func step(_ completed: UInt64, _ total: UInt64, _ path: String) -> FfiProgress {
        FfiProgress(operation: "trash", completed: completed, total: total, message: path)
    }

    /// N of M, the bytes and each group's status, folded from core's events in its order; x-1 belongs to no group, so it counts in N of M
    /// and has no status, and neither has Old Downloads, which is not in the run.
    private static func theRunReadsTheMeterPerGroup() async throws {
        let (clean, _, cleanup) = await scanned(universe())
        defer { cleanup() }
        let plan = SmartCleanRefreshRunPlan(clean: clean)
        try check(plan.totalBytes == 1_500 && plan.totalMark == .exact && plan.totalBytes == layout(clean).sumBytes,
                  "the run's total is the band's figure when Clean was pressed: \(plan.totalBytes)")
        try check(plan.cardOf["uc-2"] == "user-caches" && plan.cardOf["lg-1"] == "logs" && plan.cardOf["cg-1"] == "pkg"
                  && plan.cardOf["dl-1"] == "downloads-old", "each item's group: \(plan.cardOf)")
        let items = [("uc-1", "user-caches", 100, "/c/uc-1"), ("uc-2", "user-caches", 200, "/c/uc-2"), ("lg-1", "user-logs", 300, "/l/lg-1"),
                     ("cg-1", "cargo", 400, "/d/cargo/cg-1"), ("x-1", "unknown", 0, "/x/1"), ("cg-2", "cargo", 500, "/d/cargo/cg-2")]
            .map { FfiPreviewItem(candidateId: $0.0, categoryId: $0.1, path: $0.3, sizeBytes: UInt64($0.2), risk: .safe, covers: [], permanent: true, needsAdmin: false) }
        let preview = FfiPreview(previewId: "p1", items: items, excluded: [], bytesSelected: 1_500, expiresInSeconds: 900, bytesToFree: 1_500,
                                 bytesToFreeIsUpperBound: false, bytesToTrash: 0, bytesRequested: 0, bytesNeedingAdmin: 0)
        var meter = CleanRunMeter(preview: preview, startedAt: start)
        typealias S = SmartCleanRefreshRun.Status
        func read(_ expected: [String: S], done: Int, bytes: UInt64, _ what: String) throws {
            let run = SmartCleanRefreshRun(meter: meter, plan: plan, at: later)
            try check(run.statuses == expected && run.itemsDone == done && run.itemsTotal == 6 && run.processedBytes == bytes
                      && run.line == "Cleaning… \(done) of 6", "\(what): \(run.statuses) \(run.itemsDone) \(run.processedBytes)")
        }
        try read(["user-caches": .waiting, "logs": .waiting, "pkg": .waiting], done: 0, bytes: 0, "before the first event every group waits")
        meter = meter.folding(step(0, 6, "/c/uc-1"))
        try read(["user-caches": .running(done: 0, total: 2), "logs": .waiting, "pkg": .waiting], done: 0, bytes: 0, "the named item's group runs")
        meter = meter.folding(step(1, 6, "/c/uc-2"))
        try read(["user-caches": .running(done: 1, total: 2), "logs": .waiting, "pkg": .waiting], done: 1, bytes: 100, "1 of 2 in App Caches")
        meter = meter.folding(step(2, 6, "/l/lg-1"))
        try read(["user-caches": .done, "logs": .running(done: 0, total: 1), "pkg": .waiting], done: 2, bytes: 300, "App Caches is done")
        meter = meter.folding(step(3, 6, "/d/cargo/cg-1")).folding(step(4, 6, "/x/1"))
        try read(["user-caches": .done, "logs": .done, "pkg": .waiting], done: 4, bytes: 1_000,
                 "core is on an item of no group: Downloaded packages, part done, waits for its turn")
        meter = meter.folding(step(5, 6, "/d/cargo/cg-2"))
        try read(["user-caches": .done, "logs": .done, "pkg": .running(done: 1, total: 2)], done: 5, bytes: 1_000, "its turn again: 1 of 2")
        meter = meter.folding(step(6, 6, "Done"))
        try read(["user-caches": .done, "logs": .done, "pkg": .done], done: 6, bytes: 1_500, "Done finishes every group")
        let full = SmartCleanRefreshRun(meter: meter, plan: plan, at: later)
        try check(full.percent == 100 && full.level == 1 && full.processedText == CleanFigure.amount(1_500, mark: .exact)
                  && full.ofTotal == "of \(CleanFigure.amount(1_500, mark: .exact))", "full: \(full.percent)% \(full.processedText) \(full.ofTotal)")
        try check(full.footer == "Cleaning 3 groups · \(CleanFigure.amount(1_500, mark: .exact))", "the table's footer names the groups in the run: \(full.footer)")
        // A run the engine finished at once still fills in the meter's minimum time: 0.33 s of 1.2 s is 27.5%, the same share of the bytes.
        let paced = SmartCleanRefreshRun(meter: meter, plan: plan, at: start.addingTimeInterval(0.33))
        try check(paced.percent == 27 && paced.processedBytes == 412 && paced.itemsDone == 6,
                  "the figure and the percent follow the paced level, the count is core's: \(paced.percent)% \(paced.processedBytes)")
        // The `of` is the confirmed figure with its mark: a prune's `up to` stays.
        let upTo = SmartCleanRefreshRun(meter: meter, plan: SmartCleanRefreshRunPlan(cardOf: plan.cardOf, totalBytes: 2_000, totalMark: .upTo), at: later)
        try check(upTo.ofTotal == "of \(CleanFigure.amount(2_000, mark: .upTo))" && upTo.processedBytes == 2_000, "a prune's total: \(upTo.ofTotal)")
    }

    // MARK: Stop (SC-F61, AC-SC6)

    /// Stop through today's path (`CleanState.cancel()`): the report says `cancelled`, Done reads `Cleanup Stopped`, and what Stop left
    /// is neither processed nor freed. Items in path order: uc-1, uc-2, cg-1, cg-2, lg-1; Stop is pressed while core is on cg-1.
    /// SR-2 (SC-F61): what the run processed is unticked, what it never reached keeps its ticks, so the band's Clean is their figure; the
    /// next preview lists only them, and that Clean asks for a new confirmation before anything runs.
    private static func stopEndsTheRunAsStoppedAndLeavesTheRestUnprocessed() async throws {
        let (clean, engine, cleanup) = await scanned(universe())
        defer { cleanup() }
        await engine.streamRemoval(pausingAfter: 3)
        var plan: SmartCleanRefreshRunPlan?
        let removal = layout(clean).selection
        let run = try await pressClean(clean, scope: SmartCleanRefreshConfirmation.scope(removal: removal, clean: clean),
                                       onConfirmed: { plan = SmartCleanRefreshRunPlan(clean: clean) }, answer: { _ in true })
        try await until { await engine.streamPaused && clean.runMeter?.currentID == "cg-1" }
        guard let plan, let live = clean.runMeter.map({ SmartCleanRefreshRun(meter: $0, plan: plan, at: later) }) else {
            throw CheckFailure(message: "no run on the page")
        }
        try check(plan.totalBytes == 1_500, "the plan read when the run started keeps the confirmed figure: \(plan.totalBytes)")
        try check(live.itemsDone == 2 && live.statuses == ["user-caches": .done, "pkg": .running(done: 0, total: 2), "logs": .waiting],
                  "mid-run: \(live.itemsDone) of \(live.itemsTotal), \(live.statuses)")
        try check(SmartCleanRefreshDone.make(clean: clean) == nil, "no Done while the run goes")
        clean.cancel()
        await engine.resumeStream()
        await run?.value
        guard let meter = clean.runMeter, let done = SmartCleanRefreshDone.make(clean: clean) else { throw CheckFailure(message: "no Done after Stop") }
        let ended = SmartCleanRefreshRun(meter: meter, plan: plan, at: later)
        try check(meter.settlement?.leftByStop == ["cg-1", "cg-2", "lg-1"], "core left the rest: \(String(describing: meter.settlement))")
        try check(ended.itemsDone == 2 && ended.statuses == ["user-caches": .done, "pkg": .waiting, "logs": .waiting],
                  "after Stop what was left is not processed and nothing runs: \(ended.statuses)")
        try check(done.stopped && done.title == "Cleanup Stopped" && done.freedBytes == 300 && done.freedLine == "\(CleanFigure.amount(300, mark: .exact)) cleaned",
                  "Done reads Cleanup Stopped with what was freed: \(done.title) \(done.freedLine)")
        try check(Set(done.table.rows.map(\.id)) == ["pkg", "logs", "downloads-old"]
                  && done.table.rows.allSatisfy { if case .caption = $0.line { true } else { false } },
                  "the emptied group left; what Stop left stays, with no cause: \(done.table.rows.map(\.id))")
        try check(clean.selection == ["cg-1", "cg-2", "lg-1"], "SR-2: processed items unticked, unreached still ticked: \(clean.selection.sorted())")
        let rows = Dictionary(uniqueKeysWithValues: done.table.rows.map { ($0.id, $0.check) })
        try check(rows["pkg"] == .on && rows["logs"] == .on && rows["downloads-old"] == .off, "the groups Stop left are ticked: \(rows)")
        try check(done.table.band.canClean && done.table.band.cleanTitle == "Clean \(CleanFigure.amount(1_200, mark: .exact))…",
                  "Clean continues at once with what was left: \(done.table.band.cleanTitle)")
        try check(done.lines.isEmpty, "a Stop names no cause: \(done.lines)")
        // The next Clean: a new preview of only what is ticked, and a new confirmation; Cancel runs nothing.
        for _ in 0..<20 { await Task.yield() }
        await clean.requestPreview()?.value
        let previewed = await engine.previewRequests.last
        try check(previewed == ["cg-1", "cg-2", "lg-1"], "the next preview lists only the ticked items: \(String(describing: previewed))")
        var asked: ConfirmationCopy?
        _ = try await pressClean(clean, scope: SmartCleanRefreshConfirmation.scope(removal: layout(clean).selection, clean: clean)) {
            asked = $0
            return false
        }
        try check(asked?.message.hasPrefix("\(CleanCopy.items(3)) · ") == true, "Clean asks again, for the three left: \(String(describing: asked?.message))")
        let runs = await engine.executed.count
        try check(runs == 1 && clean.selection == ["cg-1", "cg-2", "lg-1"], "Cancel runs nothing and keeps the ticks: \(runs) runs")
    }

    /// SC-F62, SR-11: Stop before the first item was removed still turns to Done, `0 KB cleaned`, every tick kept and no cause named.
    private static func aStopBeforeAnythingWasRemovedIsDoneWithNothingCleaned() async throws {
        let (clean, engine, cleanup) = await scanned(universe())
        defer { cleanup() }
        let ticks = clean.selection
        let before = SmartCleanRefreshResults.make(clean: clean)
        await engine.streamRemoval(pausingAfter: 1)
        let run = try await pressSmartClean(clean)
        try await until { await engine.streamPaused }
        clean.cancel()
        await engine.resumeStream()
        await run?.value
        guard let done = SmartCleanRefreshDone.make(clean: clean) else { throw CheckFailure(message: "no Done after a Stop that removed nothing") }
        try check(page(clean) == .done && done.stopped && done.freedLine == "0 KB cleaned", "Done, 0 KB cleaned: \(page(clean)) \(done.freedLine)")
        try check(clean.selection == ticks && done.table.band == before.band && done.lines.isEmpty,
                  "every tick kept, the band's Clean as before: \(done.table.band.cleanTitle)")
        try check(SmartCleanRefreshRunEnd.leaving(began: before, now: done.table).isEmpty
                  && SmartCleanRefreshRunEnd.hold(meter: clean.runMeter, leaving: false, at: Date().addingTimeInterval(100)) == 0, "nothing leaves, nothing to wait for")
    }

    /// SR-2 is the person's Stop only: a run core stopped (the saved rules changed) clears its scope's ticks, reached or not, as before.
    private static func onlyThePersonsStopKeepsTicks() async throws {
        let (clean, engine, cleanup) = await scanned(universe())
        defer { cleanup() }
        let results = [("uc-1", "user-caches", 100), ("uc-2", "user-caches", 200), ("lg-1", "user-logs", 300), ("cg-1", "cargo", 400), ("cg-2", "cargo", 500)]
            .enumerated().map { index, item in
                FfiRemovalResult(candidateId: item.0, categoryId: item.1, path: "/\(item.0)", sizeBytes: UInt64(item.2),
                                 outcome: index == 0 ? .deleted : .notAttempted, extent: index == 0 ? .removed : nil, bytesFreed: index == 0 ? 100 : 0)
            }
        await engine.answerRemoval(with: FfiRemovalReport(results: results, bytesSelected: 1_500, bytesFreed: 100, bytesFreedIsUpperBound: false,
                                                          bytesMovedToTrash: 0, deletedCount: 1, movedCount: 0, failedCount: 0, skippedCount: 0,
                                                          notAttemptedCount: 4, stopped: .protectionChanged, bytesRequested: 0, authenticationCancelled: false))
        let run = try await pressSmartClean(clean)
        await run?.value
        try check(clean.selection.isEmpty, "a run core stopped clears its ticks: \(clean.selection.sorted())")
        // It is not Complete either (audit U4, 2026-11-24): the page says Stopped, and why, since no other line does.
        let done = SmartCleanRefreshDone.make(clean: clean)
        try check(done?.stopped == true && done?.title == "Cleanup Stopped" && done?.lines.first?.warning == true
                  && done?.lines.first?.text == CleanCopy.stopped(.protectionChanged), "a run core stopped says Stopped and why: \(String(describing: done?.lines))")
    }

    // MARK: Done (SC-U70, SC-U71, SC-F62, AC-SC7)

    /// A finished run: Logs & Crash Reports was emptied and leaves (HC39); App Caches was held by two open apps and Downloaded packages by
    /// a busy file, each one line by cause (HC4); freed is core's measure (HC2); Clean afterwards takes only what is ticked then (FG4).
    /// The table and the band are the Results model's, so Done keeps their rules.
    private static func doneDropsEmptiedGroupsNamesHeldAppsAndCleansWhatIsTicked() async throws {
        let (clean, engine, cleanup) = await scanned(universe())
        defer { cleanup() }
        func result(_ id: String, _ category: String, _ size: UInt64, _ outcome: FfiRemovalOutcome, freed: UInt64 = 0, left: UInt64 = 0,
                    cause: FfiFailureCause? = nil) -> FfiRemovalResult {
            FfiRemovalResult(candidateId: id, categoryId: category, path: "/\(id)", sizeBytes: size, outcome: outcome,
                             extent: cause == nil ? .removed : .notRemoved, bytesFreed: freed, bytesLeft: left, cause: cause)
        }
        let results = [
            result("uc-1", "user-caches", 100, .skipped(reason: .appRunning, detail: "Slack"), cause: .inUse),
            result("uc-2", "user-caches", 200, .skipped(reason: .appRunning, detail: "Code"), cause: .inUse),
            result("lg-1", "user-logs", 300, .deleted, freed: 280),
            result("cg-1", "cargo", 400, .deleted, freed: 400),
            result("cg-2", "cargo", 500, .failed(reason: .deleteFailed, detail: "Resource busy", sourceStillPresent: true), left: 500, cause: .inUse),
        ]
        await engine.answerRemoval(with: FfiRemovalReport(results: results, bytesSelected: 1_500, bytesFreed: 680, bytesFreedIsUpperBound: false,
                                                          bytesMovedToTrash: 0, deletedCount: 2, movedCount: 0, failedCount: 1, skippedCount: 2,
                                                          notAttemptedCount: 0, stopped: nil, bytesRequested: 0, authenticationCancelled: false))
        let began = SmartCleanRefreshResults.make(clean: clean)
        let run = try await pressClean(clean, scope: SmartCleanRefreshConfirmation.scope(removal: layout(clean).selection, clean: clean)) { _ in true }
        await run?.value
        let appName = OpenAppName { $0 == "Code" ? "Visual Studio Code" : nil }
        guard let done = SmartCleanRefreshDone.make(clean: clean, appName: appName) else { throw CheckFailure(message: "no Done after the run") }
        try check(SmartCleanRefreshRunEnd.leaving(began: began, now: done.table) == ["logs"], "the emptied group leaves the run's table (SC-F62)")
        try check(SmartCleanRefreshRunEnd.hold(meter: clean.runMeter, leaving: true, at: Date().addingTimeInterval(100)) == SmartCleanRefreshRunEnd.afterSettle,
                  "once the band has settled, the page waits for the collapse only")
        try check(!done.stopped && done.title == "Cleanup Complete" && done.freedBytes == 680,
                  "freed is what core measured, not the scan's 700: \(done.title) \(done.freedBytes)")
        let rows = Dictionary(uniqueKeysWithValues: done.table.rows.map { ($0.id, $0.line) })
        try check(rows["logs"] == nil && Set(rows.keys) == ["user-caches", "pkg", "downloads-old"], "the emptied group is gone: \(rows.keys.sorted())")
        try check(rows["user-caches"] == .inUse("\(CleanCopy.bytes(300)) in use by Slack and Visual Studio Code"),
                  "held by open apps, named as the Dock does: \(String(describing: rows["user-caches"]))")
        try check(rows["pkg"] == .inUse("\(CleanCopy.bytes(500)) in use by an open app"), "a busy file names no app: \(String(describing: rows["pkg"]))")
        if case .inUse? = rows["downloads-old"] { throw CheckFailure(message: "a group the run did not touch has no held line") }
        try check(done.summary?.failures.map(\.kind) == [.inUse], "the same causes as today's done view: \(String(describing: done.summary?.failures))")
        try check(done.lines.isEmpty, "in use is said on the rows, not again as a line (HC4): \(done.lines)")
        // Status audit 2026-12-11: the toolbar said `Cleanup complete` with the check over a run that left items in use.
        let status = LookSmartCleanStatus.make(state: .done, waiting: false, rows: done.table.rows.count, byHand: 0, stopped: false, failed: false,
                                               leftSome: done.leftSome)
        try check(done.leftSome && status == LookPageStatus(.warning, LookSmartCleanStatus.leftSome),
                  "a run that left something is no success in the status: \(status)")
        // The run cleared its own ticks: nothing is ticked, so the band's Clean is plain and off.
        try check(clean.selection.isEmpty && !done.table.band.canClean && done.table.band.cleanTitle == "Clean",
                  "nothing ticked after the run: \(done.table.band.cleanTitle)")
        clean.toggle(card: "downloads-old")
        guard let ticked = SmartCleanRefreshDone.make(clean: clean, appName: appName) else { throw CheckFailure(message: "no Done after a tick") }
        try check(ticked.table.band.canClean && ticked.table.layout.selection.candidateIDs == ["dl-1"]
                  && ticked.table.band.cleanTitle == "Clean \(CleanFigure.amount(900, mark: .exact))…",
                  "Clean takes only what is ticked now, by the same sum as before the run: \(ticked.table.band.cleanTitle)")
    }

    /// Status audit 2026-12-11: a Smart Clean run that left part of what it was asked to remove showed no mark on the sidebar row
    /// while another page was open, as if it had all gone. It is the orange triangle until Smart Clean is opened; a run that left only
    /// what was already gone is no failure.
    private static func aRunThatLeftSomethingIsATriangleOnTheRow() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-run-left-\(UUID().uuidString)")
        let suite = "tiny-run-left-\(UUID().uuidString)"
        defer {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        let engine = FakeCleanEngine()
        await engine.useCategories(universe())
        let state = AppState(cleanEngine: engine, markerDirectory: directory, cleanDefaults: UserDefaults(suiteName: suite)!)
        let clean = state.clean
        clean.runRecorder.store = CleanRunReportStore(directory: directory.appendingPathComponent("clean-runs"))
        clean.runRecorder.readFreeSpace = { nil }
        clean.runRecorder.settleDelay = .zero
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        func report(_ cause: FfiFailureCause) -> FfiRemovalReport {
            let results = [
                FfiRemovalResult(candidateId: "cg-2", categoryId: "cargo", path: "/cg-2", sizeBytes: 500,
                                 outcome: .failed(reason: .deleteFailed, detail: "Resource busy", sourceStillPresent: true),
                                 extent: .notRemoved, bytesFreed: 0, bytesLeft: 500, cause: cause),
                FfiRemovalResult(candidateId: "lg-1", categoryId: "user-logs", path: "/lg-1", sizeBytes: 300, outcome: .deleted,
                                 extent: .removed, bytesFreed: 300, bytesLeft: 0, cause: nil),
            ]
            return FfiRemovalReport(results: results, bytesSelected: 800, bytesFreed: 300, bytesFreedIsUpperBound: false, bytesMovedToTrash: 0,
                                    deletedCount: 1, movedCount: 0, failedCount: 1, skippedCount: 0, notAttemptedCount: 0, stopped: nil,
                                    bytesRequested: 0, authenticationCancelled: false)
        }
        try check(!CleanFailureGroup.leftSome(report(.alreadyGone)) && CleanFailureGroup.leftSome(report(.inUse)),
                  "already gone is no failure; in use is")
        await engine.answerRemoval(with: report(.inUse))
        state.screen = .overview
        let run = try await pressClean(clean, scope: SmartCleanRefreshConfirmation.scope(removal: layout(clean).selection, clean: clean)) { _ in true }
        await run?.value
        try check(clean.reportRun != nil && clean.reportRun == clean.smartCleanRun, "Smart Clean's own run reported")
        try check(state.sidebarMark(of: state.cleanRow) == .failed && SmartCleanSidebar.mark(in: state) == .failed,
                  "the row is the orange triangle while another page is open: \(String(describing: state.sidebarMark(of: state.cleanRow)))")
        state.screen = .smartClean
        state.screen = .overview
        try check(state.sidebarMark(of: state.cleanRow) != .failed, "once Smart Clean has shown it, the triangle goes")
    }

    /// Status audit 2026-12-11: while a run waits behind macOS's password dialog, Smart Clean's own page hid the only line that said so
    /// (the notice gives way to the Cleaning band) and the band showed a count that did not move. The band now says it, and Stop, which
    /// cannot reach the run there, is off with the reason.
    private static func theCleaningLineSaysTheRunWaitsForThePassword() throws {
        try check(SmartCleanRefreshRun.caption(nil, waitingForAuthentication: true) == CleanCopy.waitingForAuthentication,
                  "the wait wins over the count")
        try check(SmartCleanRefreshRun.caption(nil, waitingForAuthentication: false).isEmpty, "no run read yet, no line")
    }

    /// SC-F70, SC-F71, HC4: Done's lines are today's done view's facts in its words and order: the Trash with Empty Trash, a removal a tool
    /// finishes later, each cause but in-use with its action (in use is on the rows), and macOS holding part of the space when free space
    /// rose by less than half of what was freed.
    private static func doneLinesAreTodaysFactsButInUse() throws {
        let failures = [CleanFailureGroup(kind: .inUse, count: 1, bytes: 300, paths: ["/a"]),
                        CleanFailureGroup(kind: .noPermission, count: 1, bytes: 200, paths: ["/b"]),
                        CleanFailureGroup(kind: .alreadyGone, count: 1, bytes: 100, paths: ["/c"])]
        let summary = CleanDoneModel(freedBytes: 4_000, trashBytes: 1_000, requestedBytes: 500, failures: failures, freeRise: 1_000)
        let lines = SmartCleanRefreshDone.lines(summary)
        try check(lines.map { Optional($0.text) } == [summary.trashLine, summary.requestedLine, failures[1].sentence, failures[2].sentence, summary.holdsSpaceLine],
                  "today's lines in today's order, in-use left out: \(lines.map(\.text))")
        try check(lines.map(\.action) == [.emptyTrash, nil, .cause(.allowAccess), nil, nil] && lines.map(\.warning) == [false, false, true, false, false],
                  "each with today's action; only a cause that failed warns: \(lines)")
        try check(lines.first?.action?.title == "Empty Trash" && lines[2].action?.title == "Allow Full Disk Access", "the board's action words")
        try check(SmartCleanRefreshDone.lines(CleanDoneModel(freedBytes: 4_000, freeRise: 3_000)).isEmpty, "free space rose enough: no line")
    }

    /// SC-F71: with the Settings switch on, what a run moved to the Trash is named apart from what it freed, with Empty Trash.
    private static func doneSaysWhatMovedToTheTrash() async throws {
        let (clean, engine, cleanup) = await scanned(universe())
        defer { cleanup() }
        clean.setTrashesRebuilt(true)
        let results = [("uc-1", "user-caches", 100), ("uc-2", "user-caches", 200), ("lg-1", "user-logs", 300), ("cg-1", "cargo", 400), ("cg-2", "cargo", 500)]
            .map { FfiRemovalResult(candidateId: $0.0, categoryId: $0.1, path: "/\($0.0)", sizeBytes: UInt64($0.2), outcome: .movedToTrash, extent: .movedToTrash) }
        await engine.answerRemoval(with: FfiRemovalReport(results: results, bytesSelected: 1_500, bytesFreed: 0, bytesFreedIsUpperBound: false,
                                                          bytesMovedToTrash: 1_500, deletedCount: 0, movedCount: 5, failedCount: 0, skippedCount: 0,
                                                          notAttemptedCount: 0, stopped: nil, bytesRequested: 0, authenticationCancelled: false))
        let run = try await pressSmartClean(clean)
        await run?.value
        guard let done = SmartCleanRefreshDone.make(clean: clean) else { throw CheckFailure(message: "no Done after a move to the Trash") }
        try check(done.freedLine == "0 KB cleaned" && done.lines.map(\.text) == ["\(CleanCopy.bytes(1_500)) moved to the Trash"]
                  && done.lines.first?.action == .emptyTrash, "the Trash apart, with Empty Trash: \(done.freedLine) \(done.lines)")
    }

    // MARK: Whose run (section 3.11, SC-F62; plan task 06b)

    /// The page's state as its router reads it.
    private static func page(_ clean: CleanState) -> SmartCleanRefreshState {
        SmartCleanRefreshState.of(clean, status: SmartCleanStatus.of(clean), ranHere: SmartCleanRefreshState.ranHere(clean))
    }

    /// The band's Clean on the path `CleanFlowScreen` runs it: Smart Clean's hooks, which mark the run, the dialog answered Yes.
    private static func pressSmartClean(_ clean: CleanState) async throws -> Task<Void, Never>? {
        var run: Task<Void, Never>?
        var confirmed = false
        var hooks = SmartCleanRefreshConfirmation.hooks(clean: clean, close: {})
        let marks = hooks.cleanConfirmed
        hooks.cleanConfirmed = { run = $0.run; confirmed = true; marks($0) }
        var operations = CleanCardsOperations(clean: clean, navigation: CleanCardsNavigation(), screen: .cachesLogs, hooks: hooks)
        operations.screenScoped = false
        operations.showConfirmation = { _, _, _, decide in decide(true) }
        operations.requestClean(SmartCleanRefreshConfirmation.scope(removal: layout(clean).selection, clean: clean), rowID: nil, busy: false)
        try await until { confirmed }
        return run
    }

    /// Smart Clean's own run is Cleaning while it goes (its running line left to the band) and Done once its report is in. A second run that
    /// throws leaves the first run's report behind: the page shows Results and the run's error, never that earlier Done.
    private static func smartCleansOwnRunIsCleaningThenDoneAndAThrowShowsItsError() async throws {
        let (clean, engine, cleanup) = await scanned(universe())
        defer { cleanup() }
        try check(page(clean) == .results && clean.smartCleanRun == nil, "before a run: Results")
        await engine.holdRemoval()
        let run = try await pressSmartClean(clean)
        try await until { await engine.removalHeld }
        try check(SmartCleanRefreshState.ranHere(clean) && clean.smartCleanRun == clean.operation && page(clean) == .cleaning,
                  "Smart Clean's own run is drawn in place: \(page(clean))")
        try check(!SmartCleanRefreshPageRules.showsNotices(state: .cleaning, clean: clean), "its running line is the band's, not a notice")
        await engine.releaseRemoval()
        await run?.value
        let first = clean.report
        try check(first != nil && clean.reportRun == clean.smartCleanRun && page(clean) == .done, "its report is Done: \(page(clean))")
        clean.toggle(card: "downloads-old")
        await engine.failExecute(with: .PreviewInvalid(detail: "the folder changed"))
        let failed = try await pressSmartClean(clean)
        await failed?.value
        try check(clean.report == first && clean.report != nil && clean.reportRun != clean.smartCleanRun,
                  "the run that threw left the earlier report, which is not its own")
        try check(page(clean) == .results, "a run that threw never shows the previous run's Done: \(page(clean))")
        try check(clean.error?.needsRescan == true && SmartCleanRefreshPageRules.showsNotices(state: page(clean), clean: clean),
                  "its error is today's notice on the page: \(String(describing: clean.error))")
    }

    /// Large Files' Empty Trash runs through the same `CleanState` while Smart Clean's Done stands: the page shows Results with ticks locked
    /// and today's running line while it goes, and Results after, never Cleaning or Done, and its plan is never read.
    private static func aRunStartedElsewhereIsNeverSmartCleans() async throws {
        let (clean, engine, cleanup) = await scanned(universe() + [trash()])
        defer { cleanup() }
        let own = try await pressSmartClean(clean)
        await own?.value
        try check(page(clean) == .done, "Smart Clean's own run ended in Done: \(page(clean))")
        await engine.holdRemoval()
        var finished = false
        LargeFilesTrash.empty(clean: clean, navigation: CleanCardsNavigation(),
                              confirm: { _, _, _, decide in decide(true) }, finished: { finished = true })
        try await until { await engine.removalHeld }
        try check(clean.phase == .executing && !SmartCleanRefreshState.ranHere(clean) && page(clean) == .results,
                  "another feature's run is Results on Smart Clean, never Cleaning: \(page(clean))")
        try check(CleanReviewPanelModel.lockReason(clean) != nil, "the ticks are locked while it runs")
        try check(SmartCleanRefreshPageRules.showsNotices(state: page(clean), clean: clean), "today's running line says what runs")
        await engine.releaseRemoval()
        try await until { finished }
        try check(clean.report != nil && clean.reportRun != clean.smartCleanRun && page(clean) == .results,
                  "its report is not Smart Clean's: Results, never Done: \(page(clean))")
    }

    /// A run started elsewhere throws after Smart Clean's Done: no report is that run's, so the page shows Results with its error, never
    /// the Done before it. Large Files' Empty Trash scans the Trash first, as a step that keeps the report (so Done's own Empty Trash can
    /// be cancelled without losing Done), and a card screen's Trash row runs without a scan: either way the earlier report stands and
    /// only `reportRun`, cleared when the run started, says it is not Smart Clean's.
    private static func aRunStartedElsewhereThatThrowsNeverShowsSmartCleansDone() async throws {
        typealias Start = @MainActor (CleanState, @escaping @MainActor () -> Void) -> Void
        let elsewhere: [(name: String, keepsReport: Bool, start: Start)] = [
            ("Large Files' Empty Trash", true, { clean, finished in
                LargeFilesTrash.empty(clean: clean, navigation: CleanCardsNavigation(),
                                      confirm: { _, _, _, decide in decide(true) }, finished: finished)
            }),
            ("a card screen's Trash row", true, { clean, finished in
                let hooks = CleanRowsHooks(cleanConfirmed: { confirmed in Task { await confirmed.run?.value; finished() } })
                var row = CleanCardsOperations(clean: clean, navigation: CleanCardsNavigation(), screen: .filesTrash, hooks: hooks)
                row.showConfirmation = { _, _, _, decide in decide(true) }
                row.requestClean(row: CleanCardsOperations.trashID, busy: false)
            }),
        ]
        for (name, keepsReport, start) in elsewhere {
            let (clean, engine, cleanup) = await scanned(universe() + [trash()])
            defer { cleanup() }
            let own = try await pressSmartClean(clean)
            await own?.value
            let first = clean.report
            try check(page(clean) == .done && first != nil, "\(name): Smart Clean's own run ended in Done: \(page(clean))")
            await engine.failExecute(with: .PreviewInvalid(detail: "the Trash changed"))
            var finished = false
            start(clean) { finished = true }
            try await until { finished }
            let runs = await engine.executed.count
            try check(runs == 2 && clean.phase == .ready, "\(name): the run reached core and threw: \(runs) runs")
            try check(page(clean) == .results, "\(name): Results, never Smart Clean's earlier Done: \(page(clean))")
            try check(clean.reportRun == nil && (keepsReport ? clean.report == first : clean.report == nil),
                      "\(name): the report is the earlier one or none, and no run's")
            try check(clean.error?.needsRescan == true && SmartCleanRefreshPageRules.showsNotices(state: page(clean), clean: clean),
                      "\(name): its error is today's notice on the page: \(String(describing: clean.error))")
        }
    }

    /// Done's Empty Trash scans the Trash row as a step of its own: that scan keeps the run's report, so a Cancel in the red dialog, and a
    /// press with nothing in the Trash, leave Done and its freed figure where they were (audit U1, 2026-11-24).
    private static func doneEmptyTrashLeavesDoneWhenNothingRuns() async throws {
        let (clean, engine, cleanup) = await scanned(universe() + [trash()])
        defer { cleanup() }
        let own = try await pressSmartClean(clean)
        await own?.value
        guard let before = SmartCleanRefreshDone.make(clean: clean), page(clean) == .done else {
            throw CheckFailure(message: "Smart Clean's own run ended in Done: \(page(clean))")
        }
        var asked = false
        var cancelled = SmartCleanRefreshConfirmation.emptyTrash(clean: clean, permissions: nil, close: {})
        cancelled.showConfirmation = { _, _, _, decide in asked = true; decide(false) }
        cancelled.emptyTrash()
        try await until { asked }
        for _ in 0..<20 { await Task.yield() }
        var runs = await engine.executed.count
        try check(runs == 1 && page(clean) == .done && SmartCleanRefreshDone.make(clean: clean)?.freedBytes == before.freedBytes,
                  "Cancel leaves Done and what it freed: \(page(clean)), \(runs) runs")
        // Nothing in the Trash: the scan finds no row, nothing asks, and Done stays.
        await engine.useCategories(universe())
        asked = false
        var empty = SmartCleanRefreshConfirmation.emptyTrash(clean: clean, permissions: nil, close: {})
        empty.showConfirmation = { _, _, _, decide in asked = true; decide(true) }
        empty.emptyTrash()
        try await until { await engine.requestedIDs.count >= 3 && clean.phase == .ready }
        for _ in 0..<20 { await Task.yield() }
        runs = await engine.executed.count
        try check(!asked && runs == 1 && page(clean) == .done, "an empty Trash asks nothing and leaves Done: \(page(clean)), asked \(asked)")
        try check(clean.actions.notice?.text == CleanCopy.trashAlreadyEmpty, "and the press is answered: \(String(describing: clean.actions.notice?.text))")
        // A Trash that could not be read is not an empty one: nothing says it is (code review, 2026-11-25).
        clean.actions.dismissNotice()
        await engine.useCategories(universe() + [T.category("trash", risk: .destructive, desktop: .emptyTrash, status: .failed(detail: "not permitted"))])
        var unread = SmartCleanRefreshConfirmation.emptyTrash(clean: clean, permissions: nil, close: {})
        unread.showConfirmation = { _, _, _, decide in asked = true; decide(true) }
        unread.emptyTrash()
        try await until { clean.actions.notice != nil }
        try check(!asked && clean.actions.notice?.text == CleanCopy.trashNotEmptiedHere && clean.actions.notice?.tone == .warning && page(clean) == .done,
                  "an unread Trash asks nothing, is never said to be empty, and the press is answered: \(String(describing: clean.actions.notice?.text))")
    }

    /// The scan Done's Empty Trash runs keeps the run's report, and a queued scan keeps it too. A rescan pressed while that step scan
    /// runs is still the person's rescan: it drops the report, so the page shows Results, never the Done from before it (code review,
    /// 2026-11-25).
    private static func aRescanQueuedBehindTheTrashScanDropsDone() async throws {
        let (clean, engine, cleanup) = await scanned(universe() + [trash()])
        defer { cleanup() }
        let own = try await pressSmartClean(clean)
        await own?.value
        try check(page(clean) == .done, "Smart Clean's own run ended in Done: \(page(clean))")
        await engine.holdDiscovery()
        var step = SmartCleanRefreshConfirmation.emptyTrash(clean: clean, permissions: nil, close: {})
        step.showConfirmation = { _, _, _, decide in decide(false) }
        step.emptyTrash()
        try await until { clean.phase == .scanning }
        try check(page(clean) == .done, "Done stays while the Trash is scanned: \(page(clean))")
        SmartCleanRefreshPageRules.scan(clean)
        try check(!clean.queuedScanIDs.isEmpty, "the rescan waits behind the Trash scan")
        await engine.releaseDiscovery()
        try await until { await engine.requestedIDs.count >= 3 && clean.phase == .ready && clean.queuedScanIDs.isEmpty }
        for _ in 0..<20 { await Task.yield() }
        try check(page(clean) == .results && clean.report == nil, "the rescan dropped Done: \(page(clean))")
    }

    /// A scan that fails goes back to Idle with today's notice; a preview that fails after Clean shows its notice over Results.
    private static func aFailedScanOrPreviewShowsTodaysNotice() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(universe())
        await engine.failDiscover(with: .InvalidInput(detail: "no home folder"))
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(page(clean) == .idle && clean.error != nil && SmartCleanRefreshPageRules.showsNotices(state: .idle, clean: clean),
                  "a failed scan is Idle with its notice: \(String(describing: clean.error))")
        await engine.failDiscover(with: nil)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(page(clean) == .results && clean.error == nil && !SmartCleanRefreshPageRules.showsNotices(state: .results, clean: clean),
                  "a scan that works clears it")
        // A preview core refuses as out of date: its error asks for a rescan, so it outlasts the ticks going back.
        await engine.failPreview(with: .PreviewInvalid(detail: "a folder changed"))
        var operations = CleanCardsOperations(clean: clean, navigation: CleanCardsNavigation(), screen: .cachesLogs,
                                              hooks: SmartCleanRefreshConfirmation.hooks(clean: clean, close: {}))
        operations.screenScoped = false
        var asked = false
        operations.showConfirmation = { _, _, _, decide in asked = true; decide(false) }
        operations.requestClean(SmartCleanRefreshConfirmation.scope(removal: layout(clean).selection, clean: clean), rowID: nil, busy: false)
        try await until { clean.error != nil && !clean.previewLoading }
        for _ in 0..<20 { await Task.yield() }
        try check(!asked && clean.phase == .ready && clean.smartCleanRun == nil, "a failed preview asks nothing and runs nothing")
        try check(page(clean) == .results && clean.error?.needsRescan == true && SmartCleanRefreshPageRules.showsNotices(state: .results, clean: clean),
                  "a failed preview after Clean shows its notice over Results: \(String(describing: clean.error))")
    }
}
