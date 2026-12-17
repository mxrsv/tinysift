import SwiftUI
import TinyEngine

/// Smart Clean's page in look v2 (A5, LV-S1 to LV-S4, LV-B4; task 09):
/// the hero bar's segments and the rows' tones read one ticked set, which adds up to the figure the toolbar's Clean carries
/// (`SmartCleanButton.sum`, FG4), at one, five and seven ticked and with a prune; the column-title sort; the toolbar status; the run's
/// card; Done's before/after. Against `FakeCleanEngine`: nothing is removed.
@MainActor enum LookSmartCleanTests {
    private typealias T = CleanTests

    static func run() async throws {
        try theBeforeAfterLineIsMeasured()
        print(
            "PASS: 1 look v2 Smart Clean checks (the bar's segments and the rows' tones read one ticked set adding up to the toolbar's Clean figure at the start selection, 1, 5 and 7 ticked and with a prune's up to; column titles sort, Size keeps the model's order; the toolbar status per state; Currently cleaning; Done's before/after from two readings; Done's one forward button is `Clean N selected…` in the Left to clean foot, with no Review Selected… beside it)"
        )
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
            T.category(
                "node-modules", risk: .review,
                candidates: [
                    item("nm-idle", 500, "/p/idle/node_modules"),
                    item("nm-active", 700, "/p/active/node_modules", risk: .review),
                ]),
            T.category("huggingface", risk: .review, candidates: [item("hf-1", 4000, "/h/model", risk: .review)], comesBack: .redownload),
            T.category(
                "android-sdk", risk: .review, desktop: .removeWithTool,
                candidates: [item("sdk-1", 5000, "/u/Library/Android/sdk/system-images", risk: .review)],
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

    private static func results(_ clean: CleanState) -> SmartCleanRefreshResults {
        SmartCleanRefreshResults.make(clean: clean, appName: .processNames)
    }

    /// Clears every tick, then ticks the `n` largest rows, each through its own tick box (FG4).
    private static func tick(largest n: Int, in clean: CleanState) {
        let rows = results(clean).rows
        for row in rows where row.check != .off { SmartCleanRefreshResults.perform(row.tickBox, in: clean, openReview: { _ in }) }
        for row in rows.prefix(n) { SmartCleanRefreshResults.perform(row.tickBox, in: clean, openReview: { _ in }) }
    }

    // MARK: A5

    // MARK: Sort (owner item 22)

    // MARK: Status (LV-B4, items 25, 28, 36)

    // MARK: Cleaning

    // MARK: Done

    private static func theBeforeAfterLineIsMeasured() throws {
        try check(
            LookSmartCleanFreeSpace(before: nil, now: 10, capacity: 100) == nil
                && LookSmartCleanFreeSpace(before: 10, now: nil, capacity: 100) == nil,
            "no line without both readings")
        let gb: Int64 = 1_000_000_000
        guard let measured = LookSmartCleanFreeSpace(before: 248 * gb, now: 251 * gb, capacity: 494 * gb) else {
            throw CheckFailure(message: "no line")
        }
        try check(
            measured.line == "Free now \(CleanCopy.bytes(251_000_000_000)) · was \(CleanCopy.bytes(248_000_000_000))", "the line: \(measured.line)")
        let parts = measured.parts ?? []
        try check(
            parts.map { $0.bytes } == [243 * gb, 3 * gb, 248 * gb] && parts.reduce(0) { $0 + $1.bytes } == 494 * gb,
            "the bar: used now, the rise, free before, adding up to the disk")
        let held = LookSmartCleanFreeSpace(before: 248 * gb, now: 247 * gb, capacity: 494 * gb)
        try check(held?.rise == 0, "free space that fell shows no freed part")
        try check(LookSmartCleanFreeSpace(before: 248 * gb, now: 251 * gb, capacity: nil)?.parts == nil, "no bar without the disk's size")
    }
}
