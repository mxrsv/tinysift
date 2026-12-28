import Foundation
import TinyEngine

/// The tick that deletes this clean's own files for good (spec 2026-12-26-delete-for-good). Every engine is `FakeCleanEngine`: no file is
/// touched. Which items may skip the Trash is core's answer; the fake marks the ones a check names.
@MainActor enum DeleteForGoodTests {
    private typealias T = CleanTests
    private typealias Step = EmptyTrashStepTests
    private static let gb: UInt64 = 1_000_000_000

    static func run() async throws {
        try await theTickNamesEveryFileAndLeavesTheRest()
        try await aTickKeepsWhatIsInstalledAgainByHand()
        try await onlyATickedCleanDeletesForGood()
        try await aTickNeverReachesAnotherClean()
        try await noTickWithoutAnEligibleItem()
        try await anEngineThatCannotRefuses()
        try theSettingStartsOffAndResets()
        print("PASS: 7 delete for good checks (every file named, what is installed again by hand still said, the unclaimed cache stays in the Trash, only a ticked clean deletes, "
              + "one clean at a time, no tick with nothing eligible, a refusing engine, and the setting)")
    }

    private static let found = [
        T.category("downloads-old", risk: .review, candidates: [
            T.candidate("dl-1", risk: .review, size: 3 * gb, path: "/u/Downloads/film.mov"),
            T.candidate("dl-2", risk: .review, size: gb, path: "/u/Downloads/disk.dmg")], comesBack: .trashOnly),
        T.category("user-caches", candidates: [T.candidate("uc-1", size: 2 * gb, path: "/u/Library/Caches/unknown", evidence: [.owningAppUnknown])]),
    ]

    private static func make(skipping: Set<String> = ["dl-1", "dl-2"]) async -> (AppState, FakeCleanEngine, () -> Void) {
        let (state, engine, cleanup) = await Step.make()
        await engine.useCategories(found)
        await engine.letSkipTrash(skipping)
        await engine.streamRemoval()
        await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (state, engine, cleanup)
    }

    /// Ticks `ids` and presses Clean; `answer` is the open dialog.
    private static func press(_ state: AppState, _ ids: [String], startsOn: Bool = false,
                              _ answer: @escaping @MainActor (CleanState, ConfirmationCopy, String, @escaping @MainActor (Bool) -> Void) -> Void) async throws {
        state.settings.startsDeletingForGood = startsOn
        state.clean.setTicks(in: Set(state.clean.categories.map(\.id)), to: Set(ids))
        state.openReviewSheet()
        var asked = false
        state.boardRequestClean(present: { clean, copy, previewID, decide in
            asked = true
            answer(clean, copy, previewID, decide)
        })
        try await Step.until { asked }
    }

    private static func theTickNamesEveryFileAndLeavesTheRest() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        var shown: ConfirmationCopy?
        try await press(state, ["dl-1", "dl-2", "uc-1"], startsOn: true) { _, copy, _, decide in shown = copy; decide(false) }
        guard let shown, let tick = shown.tick else { throw CheckFailure(message: "the dialog offers the tick") }
        try check(tick.ids == ["dl-1", "dl-2"] && tick.rows.map(\.title) == ["film.mov", "disk.dmg"], "every file by name, largest first: \(tick.rows)")
        try check(tick.label.contains(CleanCopy.bytes(4 * gb).replacingOccurrences(of: " ", with: "\u{00A0}")), "the box says how much: \(tick.label)")
        try check(tick.startsOn, "the setting ticks it ahead")
        var again: ConfirmationCopy?
        state.boardRequestClean(present: { _, copy, _, decide in again = copy; decide(false) },
                                back: BoardCleanBack(ask: CleanAsk(), window: nil, added: nil, note: nil, unticked: true))
        try await Step.until { again != nil }
        try check(again?.tick?.startsOn == false, "a dialog that comes back after an app was closed keeps the box the person unticked")
        try check(!shown.isDestructive && shown.title.hasPrefix("Move "), "unticked, today's words: \(shown.title)")
        let ticked = shown.ticked
        try check(ticked.isDestructive && ticked.title.hasPrefix("Clean ") && ticked.message.contains("can’t be put back")
                    && ticked.message.contains("goes to the Trash"), "ticked, it says what cannot be put back: \(ticked.message)")
        try check(ticked.rows == tick.rows && ticked.note == DeleteForGood.unclaimedStay, "and what still goes to the Trash: \(String(describing: ticked.note))")
    }

    private static func aTickKeepsWhatIsInstalledAgainByHand() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        await engine.useCategories(found + [T.category("playwright", candidates: [T.candidate("pw-1", size: gb, path: "/u/Library/Caches/ms-playwright")])])
        await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        var shown: ConfirmationCopy?
        try await press(state, ["dl-1", "pw-1"]) { _, copy, _, decide in shown = copy; decide(false) }
        guard let shown, shown.tick != nil else { throw CheckFailure(message: "the dialog offers the tick") }
        for copy in [shown, shown.ticked] {
            try check(copy.message.contains(CleanCopy.installedAgainOpening + "Playwright browsers"), "said ticked or not: \(copy.message)")
        }
    }

    private static func onlyATickedCleanDeletesForGood() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        // The dialog's own answer, in its own order: the tick, then the run.
        try await press(state, ["dl-1"]) { clean, copy, previewID, decide in
            ConfirmDialog.answer(.confirmTicked, ticked: { if let tick = copy.tick { clean.deleteForGood(tick.ids, previewId: previewID) } },
                                 finish: decide)
        }
        try await Step.until { state.boardSheet == .result }
        try check(state.clean.report?.results.map(\.outcome) == [.deleted] && state.boardResult(now: Date())?.trashStep == nil,
                  "it counts as freed, with nothing left to empty")
        let ticked = await engine.deletedForGood
        try check(ticked == [["dl-1"]], "exactly the file the dialog named: \(ticked)")
        let (plain, plainEngine, plainCleanup) = await make()
        defer { plainCleanup() }
        try await press(plain, ["dl-1", "uc-1"], startsOn: true) { clean, copy, previewID, decide in
            ConfirmDialog.answer(.confirm, ticked: { if let tick = copy.tick { clean.deleteForGood(tick.ids, previewId: previewID) } }, finish: decide)
        }
        try await Step.until { plain.boardSheet == .result }
        let unticked = await plainEngine.deletedForGood, ran = await plainEngine.executed.count
        try check(unticked.isEmpty && ran == 1, "a box the person unticked deletes nothing for good, whatever the setting says")
    }

    private static func aTickNeverReachesAnotherClean() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        try await press(state, ["dl-1"]) { clean, copy, previewID, decide in
            if let tick = copy.tick { clean.deleteForGood(tick.ids, previewId: previewID) }
            clean.deleteForGood(["uc-1"], previewId: "another")
            decide(false)
        }
        try await press(state, ["dl-1"]) { _, _, _, decide in decide(true) }
        try await Step.until { state.boardSheet == .result }
        let deleted = await engine.deletedForGood
        try check(deleted.isEmpty, "a tick on a cancelled dialog is gone with it")
    }

    private static func noTickWithoutAnEligibleItem() async throws {
        let (state, _, cleanup) = await make(skipping: [])
        defer { cleanup() }
        var shown: ConfirmationCopy?
        try await press(state, ["dl-1", "uc-1"], startsOn: true) { _, copy, _, decide in shown = copy; decide(false) }
        try check(shown != nil && shown?.tick == nil, "nothing may skip the Trash: no box")
    }

    /// A build whose engine lacks the call must fail, never fall back to the Trash or to deleting everything.
    private static func anEngineThatCannotRefuses() async throws {
        let engine = SilentEngine()
        do {
            _ = try await engine.cleanRemove("p", forGood: ["a"], token: CancellationToken(), progress: NoProgress())
            throw CheckFailure(message: "an engine without the call answered")
        } catch FfiError.Unsupported {}
    }

    private static func theSettingStartsOffAndResets() throws {
        let name = "tinysift-delete-for-good-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        try check(!settings.startsDeletingForGood, "off until the person turns it on")
        settings.startsDeletingForGood = true
        try check(AppSettings(defaults: defaults).startsDeletingForGood, "stored")
        settings.reset()
        try check(!settings.startsDeletingForGood, "Reset turns it off")
        try check(AppSettings.resetCopy(namesLook: false).message.contains("deleting your files for good"), "and says so")
    }
}

private final class NoProgress: ProgressListener {
    func onProgress(progress: FfiProgress) {}
}

/// Conforms with nothing about deleting for good.
private struct SilentEngine: CleanEngine {
    private var refused: FfiError { .Unsupported(detail: "a check's engine") }
    func cleanDiscover(_ options: FfiCleanOptions, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiscovery { throw refused }
    func cleanPreview(_ candidateIds: [String], mode: FfiDeleteMode) async throws -> FfiPreview { throw refused }
    func cleanProtection() async throws -> FfiProtection { throw refused }
    func cleanKeep(_ candidateId: String, expectedRevision: UInt64) async throws -> FfiProtection { throw refused }
    func cleanUnkeep(_ ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection { throw refused }
    func cleanRemove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiRemovalReport { throw refused }
}
