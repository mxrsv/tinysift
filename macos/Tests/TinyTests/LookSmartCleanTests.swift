import SwiftUI
import TinyEngine

/// Smart Clean's page in look v2 (A5, LV-S1 to LV-S4, LV-B4; task 09):
/// the hero bar's segments and the rows' tones read one ticked set, which adds up to the figure the toolbar's Clean carries
/// (`SmartCleanButton.sum`, FG4), at one, five and seven ticked and with a prune; the column-title sort; the toolbar status; the run's
/// card; Done's before/after. Against `FakeCleanEngine`: nothing is removed.
@MainActor enum LookSmartCleanTests {
    private typealias T = CleanTests

    static func run() async throws {
        try await theBarAndTheRowsReadOneTickedSet()
        try theCountLeavesOutARowWithNoSegment()
        try await aColumnTitleSortsAndSizeKeepsTheModelsOrder()
        try theStatusSaysOneStateInTheAppsWords()
        try await theRunCardListsTheRunsCategories()
        try theBeforeAfterLineIsMeasured()
        try doneKeepsOneForwardButtonInTheNotCleanedFoot()
        print("PASS: 7 look v2 Smart Clean checks (the bar's segments and the rows' tones read one ticked set adding up to the toolbar's Clean figure at the start selection, 1, 5 and 7 ticked and with a prune's up to; column titles sort, Size keeps the model's order; the toolbar status per state; Currently cleaning; Done's before/after from two readings; Done's one forward button is `Clean N selected…` in the Left to clean foot, with no Review Selected… beside it)")
    }

    // MARK: Fixtures

    private static func item(_ id: String, _ size: UInt64, _ path: String, risk: FfiRisk = .safe) -> FfiCleanCandidate {
        T.candidate(id, risk: risk, size: size, path: path)
    }

    /// Nine categories, each its own row: rebuilt caches start ticked, the rest not; Android SDK prunes ("up to").
    private static func universe() -> [FfiCleanCategory] {
        [
            T.category("user-caches", candidates: [item("uc-1", 100, "/c/a/one"), item("uc-2", 200, "/c/a/two")]),
            T.category("browser-caches", candidates: [item("br-1", 900, "/c/b")]),
            T.category("user-logs", candidates: [item("log-1", 40, "/c/l")]),
            T.category("cargo", candidates: [item("cargo-1", 300, "/d/cargo")], comesBack: .redownload),
            T.category("node-modules", risk: .review, candidates: [item("nm-idle", 500, "/p/idle/node_modules"),
                                                                  item("nm-active", 700, "/p/active/node_modules", risk: .review)]),
            T.category("huggingface", risk: .review, candidates: [item("hf-1", 4000, "/h/model", risk: .review)], comesBack: .redownload),
            T.category("android-sdk", risk: .review, desktop: .removeWithTool, candidates: [item("sdk-1", 5000, "/u/Library/Android/sdk/system-images", risk: .review)],
                       comesBack: .redownload, prunes: true),
            T.category("downloads-old", risk: .review, candidates: [item("dl-1", 2000, "/u/dl", risk: .review)], comesBack: .trashOnly),
            T.category("mail-attachments", risk: .review, candidates: [item("mail-1", 650, "/u/mail", risk: .review)], comesBack: .trashOnly),
        ]
    }

    private static func scanned() async -> (CleanState, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(universe())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, cleanup)
    }

    private static func results(_ clean: CleanState) -> SmartCleanRefreshResults { SmartCleanRefreshResults.make(clean: clean, appName: .processNames) }

    /// Clears every tick, then ticks the `n` largest rows, each through its own tick box (FG4).
    private static func tick(largest n: Int, in clean: CleanState) {
        let rows = results(clean).rows
        for row in rows where row.check != .off { SmartCleanRefreshResults.perform(row.tickBox, in: clean, openReview: { _ in }) }
        for row in rows.prefix(n) { SmartCleanRefreshResults.perform(row.tickBox, in: clean, openReview: { _ in }) }
    }

    // MARK: A5

    /// The ticked set is read once: the bar's parts are exactly the ticked rows (plus anything ticked outside them), a row carries a tone
    /// only when it is ticked and then its own segment's, the tones are the action steps in bar order, and the parts add up to the band's
    /// figure, which is the toolbar Clean's (`SmartCleanButton.sum`).
    private static func checkOneTickedSet(_ shown: SmartCleanRefreshResults, _ label: String) throws {
        let hero = LookSmartCleanHero(shown)
        let cards = Dictionary(shown.layout.cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ticked = shown.rows.filter { $0.check != .off && (cards[$0.id]?.selectedBytes ?? 0) > 0 }
        try check(hero.ticked == ticked.map(\.id), "\(label): the hero's ticked set is the ticked rows in table order")
        let members = Set(hero.steps.segments.flatMap(\.members)).subtracting([LookSmartCleanHero.otherName])
        try check(members == Set(ticked.map(\.name)), "\(label): the bar's segments are the ticked rows: \(members.sorted())")
        for row in shown.rows {
            let segment = hero.steps.segments.first { $0.members.contains(row.name) }
            if ticked.contains(where: { $0.id == row.id }) {
                try check(segment != nil && hero.tone(ofRow: row.id) == segment?.tone, "\(label): \(row.name)'s dot and bar take its segment's tone")
            } else {
                try check(hero.tone(ofRow: row.id) == nil && segment == nil, "\(label): unticked \(row.name) is neutral and has no segment")
            }
        }
        let steps = Theme.Look.diskSpaceSteps
        try check(hero.steps.segments.count <= steps.count
                  && hero.steps.segments.enumerated().allSatisfy { $0.element.tone == steps[$0.offset] },
                  "\(label): the segments take the disk-space blue steps in order, largest first")
        let sum = hero.steps.segments.reduce(0.0) { $0 + $1.value }
        try check(UInt64(sum.rounded()) == shown.band.bytes && hero.bytes == shown.band.bytes && hero.figure == shown.band.figure
                  && shown.band.bytes == shown.layout.sumBytes,
                  "\(label): the bar adds up to the toolbar's Clean figure \(shown.band.figureText) (bar \(sum))")
        let restBytes = shown.layout.cards.reduce(UInt64(0)) { $0 + ($1.availableBytes > $1.selectedBytes ? $1.availableBytes - $1.selectedBytes : 0) }
        try check(hero.notSelected == restBytes && (hero.steps.rest?.value ?? 0) == Double(restBytes),
                  "\(label): the track is what the rows leave unticked")
        try check(hero.count == "\(ticked.count) of \(shown.rows.count) categories", "\(label): the hero counts the categories the bar draws")
    }

    private static func theBarAndTheRowsReadOneTickedSet() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        try check(results(clean).rows.count >= 7, "the fixture has at least seven rows: \(results(clean).rows.map(\.name))")
        try checkOneTickedSet(results(clean), "start selection")
        for n in [1, 5, 7] {
            tick(largest: n, in: clean)
            let shown = results(clean)
            try check(shown.selectedCount == n, "\(n) ticked: the table says \(shown.selectedCount)")
            try checkOneTickedSet(shown, "\(n) ticked")
            if n == 7 {
                let hero = LookSmartCleanHero(shown)
                try check(hero.grouped.map { $0.members.count == 4 && $0.name == "4 more" } == true && hero.steps.segments.count == 4,
                          "seven ticked: three steps of their own and `4 more` in the last")
            }
        }
        // Android SDK's prune: its `up to` reaches the figure, and the bar still adds up to it.
        tick(largest: 0, in: clean)
        SmartCleanRefreshResults.perform(.tick(cardID: "android-sdk"), in: clean, openReview: { _ in })
        let prune = results(clean)
        try check(prune.band.figure.mark == .upTo, "a ticked prune reads up to")
        try checkOneTickedSet(prune, "prune")
        tick(largest: 0, in: clean)
        let none = LookSmartCleanHero(results(clean))
        try check(none.steps.segments.isEmpty && none.bytes == 0 && none.ticked.isEmpty, "nothing ticked: no segment, 0 KB")
    }

    /// A row ticked while it holds nothing has no segment in the bar, so the hero's `n of m` leaves it out: the count is the rows the bar
    /// draws (`checkOneTickedSet` reads it against the fixtures' rows), and the words keep to what they are given.
    private static func theCountLeavesOutARowWithNoSegment() throws {
        try check(LookSmartCleanHero.countWords(drawn: 2, rows: 3) == "2 of 3 categories", "n of m")
        try check(LookSmartCleanHero.countWords(drawn: 0, rows: 3) == "0 of 3 categories", "none drawn")
        try check(LookSmartCleanHero.countWords(drawn: 1, rows: 1) == "1 of 1 category", "one row says category")
        try check(LookSmartCleanHero.countWords(drawn: 0, rows: 0) == "No categories", "no rows")
    }

    /// Done (owner, 2026-12-06, option A): the foot of `Left to clean` carries the one forward button, `Clean N selected…`; Review Selected… is gone
    /// from Done and the toolbar draws no Clean there.
    private static func doneKeepsOneForwardButtonInTheNotCleanedFoot() throws {
        try check(LookSmartCleanHero.doneCleanTitle(selected: 3) == "Clean 3 selected…", "the title names the ticked count")
        try check(LookSmartCleanHero.doneCleanTitle(selected: 0) == "Clean 0 selected…", "zero ticked keeps the same words, disabled")
    }

    // MARK: Sort (owner item 22)

    private static func aColumnTitleSortsAndSizeKeepsTheModelsOrder() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let rows = results(clean).rows
        let size = LookSmartCleanSort()
        try check(size.apply(to: rows).map(\.id) == rows.map(\.id), "Size, largest first, is the model's order (SL4)")
        try check(size.picking(.size).apply(to: rows).map(\.id) == rows.reversed().map(\.id), "a second click on Size turns it round")
        let name = size.picking(.name)
        let names = name.apply(to: rows).map(\.name)
        try check(name.ascending && names == names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, "Category sorts A to Z first")
        try check(name.picking(.name).apply(to: rows).map(\.name) == names.reversed(), "a second click on Category sorts Z to A")
        tick(largest: 1, in: clean)
        try check(size.apply(to: results(clean).rows).map(\.id) == rows.map(\.id), "a tick never moves a row")
    }

    // MARK: Status (LV-B4, items 25, 28, 36)

    private static func theStatusSaysOneStateInTheAppsWords() throws {
        typealias S = LookSmartCleanStatus
        let idle = S.make(state: .idle, waiting: false, rows: 0, byHand: 0, stopped: false, failed: false)
        try check(idle == LookPageStatus(.none, "Not scanned yet"), "idle: not scanned yet, no icon")
        try check(S.make(state: .idle, waiting: true, rows: 0, byHand: 0, stopped: false, failed: false) == LookPageStatus(.none, "Waiting"),
                  "a queued scan: Waiting (item 25)")
        try check(S.make(state: .idle, waiting: false, rows: 0, byHand: 0, stopped: false, failed: true) == LookPageStatus(.warning, "Scan failed"),
                  "a failed scan: the warning")
        try check(S.make(state: .scanning, waiting: false, rows: 0, byHand: 0, stopped: false, failed: false).text == "Scanning…", "scanning")
        try check(S.make(state: .results, waiting: false, rows: 5, byHand: 0, stopped: false, failed: false) == LookPageStatus(.ok, "Ready to review"),
                  "results: ready to review")
        try check(S.make(state: .results, waiting: false, rows: 5, byHand: 2, stopped: false, failed: false) == LookPageStatus(.warning, "2 items need you")
                  && S.make(state: .results, waiting: false, rows: 5, byHand: 1, stopped: false, failed: false).text == "1 item needs you",
                  "results with items TinySift can't remove: N items need you")
        try check(S.make(state: .results, waiting: false, rows: 0, byHand: 0, stopped: false, failed: false) == LookPageStatus(.ok, "Nothing to clean"),
                  "nothing found")
        try check(S.make(state: .done, waiting: false, rows: 0, byHand: 0, stopped: false, failed: false) == LookPageStatus(.ok, "Cleanup complete")
                  && S.make(state: .done, waiting: false, rows: 0, byHand: 0, stopped: true, failed: false) == LookPageStatus(.none, "Cleanup stopped"),
                  "done: the check only when complete (item 28)")
        // Item 28 on the hub: a stopped clean, or one that freed nothing, draws the ring and check in neutral ink.
        let stopped = LookRingHub<BroomGlyph>.Phase.done(freed: false)
        try check(stopped.tone == Theme.Look.idle && stopped.markTone == Theme.Look.ink3, "Cleanup Stopped: ring and check neutral")
        try check(LookRingHub<BroomGlyph>.Phase.done(freed: true).tone == Theme.Look.ok, "Cleanup Complete: green")
        try check(LookRingHub<BroomGlyph>.Phase.cleaning(0.4).tone == Theme.Look.action && LookRingHub<BroomGlyph>.Phase.scanning(0.4).tone == Theme.Look.ink2,
                  "the ring cleans in the action blue and scans in neutral ink (LV-C3)")
    }

    // MARK: Cleaning

    private static func theRunCardListsTheRunsCategories() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        tick(largest: 3, in: clean)
        let shown = results(clean)
        let waiting = LookSmartCleanRunRow.rows(shown, run: nil)
        try check(waiting.map(\.id) == shown.rows.filter { $0.check != .off }.map(\.id) && waiting.allSatisfy { $0.line == "Waiting" },
                  "before the meter reads, every ticked category waits, in table order")
        let row = LookSmartCleanRunRow(id: "x", name: "X", status: .running(done: 3, total: 7), figure: "1 GB")
        try check(row.line == "3 of 7 items" && LookSmartCleanRunRow(id: "y", name: "Y", status: .done, figure: "").line == "Done",
                  "a running category reads n of m items, a finished one Done")
    }

    // MARK: Done

    private static func theBeforeAfterLineIsMeasured() throws {
        try check(LookSmartCleanFreeSpace(before: nil, now: 10, capacity: 100) == nil && LookSmartCleanFreeSpace(before: 10, now: nil, capacity: 100) == nil,
                  "no line without both readings")
        let gb: Int64 = 1_000_000_000
        guard let measured = LookSmartCleanFreeSpace(before: 248 * gb, now: 251 * gb, capacity: 494 * gb) else { throw CheckFailure(message: "no line") }
        try check(measured.line == "Free now \(CleanCopy.bytes(251_000_000_000)) · was \(CleanCopy.bytes(248_000_000_000))", "the line: \(measured.line)")
        let parts = measured.parts ?? []
        try check(parts.map { $0.bytes } == [243 * gb, 3 * gb, 248 * gb] && parts.reduce(0) { $0 + $1.bytes } == 494 * gb,
                  "the bar: used now, the rise, free before, adding up to the disk")
        let held = LookSmartCleanFreeSpace(before: 248 * gb, now: 247 * gb, capacity: 494 * gb)
        try check(held?.rise == 0, "free space that fell shows no freed part")
        try check(LookSmartCleanFreeSpace(before: 248 * gb, now: 251 * gb, capacity: nil)?.parts == nil, "no bar without the disk's size")
    }
}
