import Foundation
import TinyEngine

/// The one-button Clean (owner, 2026-10-28): a scan ticks everything that rebuilds itself, and the hero's button goes
/// straight to one confirmation of the previewed selection. Nothing is removed.
@MainActor enum CleanOneButtonTests {
    static func run() async throws {
        try await preselectionRule()
        try await aVirtualenvOutsideGitIsNeverPreselected()
        try await ancestorOfAnUnselectedReviewItemIsNotPreselected()
        try await yourFilesAreTickedOnlyByAClick()
        try await heroConfirmsThePreviewedSelection()
        try await heroConfirmsATickedRuntime()
        try await heroWaitsForTheSelectionPreview()
        try await heroRenewsAnExpiredPreview()
        try await heroFailureShowsTheErrorAndPresentsNothing()
        print(
            "PASS: 9 one-button clean checks (preselection rule, virtualenv outside git, ancestor guard, Your files by click, hero confirmation, a ticked runtime in it, preview wait, expired preview renewal, failed renewal, copy)"
        )
    }

    typealias T = CleanTests

    /// Rebuilt: everything, Review too. Build output: the idle project. Your files, the Trash row, private-looking and held
    /// items: nothing.
    private static func preselectionRule() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        let categories = [
            T.category("rebuilt", risk: .review, candidates: [T.candidate("r-safe", path: "/c/a"), T.candidate("r-review", risk: .review, path: "/c/b"),
                                                              T.candidate("r-unclaimed", path: "/c/release", evidence: [.owningAppUnknown])]),
            T.category("build", risk: .review, candidates: [T.candidate("b-idle", path: "/p/idle/target"),
                                                            T.candidate("b-active", risk: .review, path: "/p/active/target"),
                                                            T.candidate("b-hard", risk: .review, path: "/p/game/Library", evidence: [.hardToRestore]),
                                                            T.candidate("b-edited", risk: .review, path: "/p/web/node_modules", evidence: [.editedInside]),
                                                            T.candidate("b-job", risk: .review, path: "/p/bot/target", evidence: [.jobMayNeedIt])],
                       comesBack: .rebuild(command: "cargo build"), section: .buildOutput),
            T.category("old", risk: .review, candidates: [T.candidate("f-safe", path: "/u/Downloads/a"),
                                                          T.candidate("f-review", risk: .review, path: "/u/Downloads/b")], comesBack: .trashOnly),
            T.category("trash", risk: .destructive, desktop: .emptyTrash,
                       candidates: [T.candidate("t-row", risk: .destructive, path: "/u/.Trash")], comesBack: .notRecoverable),
            T.category("keys", candidates: [T.candidate("p-key", path: "/k/key", evidence: [.sensitive(reason: "key")]), T.candidate("p-ok", path: "/k/ok")]),
        ]
        await engine.useCategories(categories)
        await clean.scan()?.value
        try check(clean.selection == ["r-safe", "r-review", "b-idle", "b-active", "p-ok"],
                  "Rebuilt automatically ticks Review items too; build output every project, active ones too; never Your files, the Trash row, a private-looking item or a cache no app claims")
        let discovery = FfiDiscovery(discoveryId: "d", categories: categories)
        try check(CleanState.preselected(discovery, held: ["r-review"]) == ["r-safe", "b-idle", "b-active", "p-ok"], "a held item is never preselected")
        try check(CleanState.preselected(discovery, held: ["b-idle"]) == ["r-safe", "r-review", "b-active", "p-ok"], "a held idle project is not ticked either")
        let ticked = T.candidate("b", risk: .review)
        try check(CleanState.needsMoreCare(T.candidate("b", risk: .review, evidence: [.editedInside]), than: ticked), "a tick is not carried onto a folder edited since")
        try check(!CleanState.needsMoreCare(ticked, than: ticked), "nor lost when nothing changed")
        let hard = T.candidate("b", risk: .review, evidence: [.hardToRestore])
        try check(CleanState.needsMoreCare(T.candidate("b", risk: .review, evidence: [.hardToRestore, .jobMayNeedIt]), than: hard), "one mark does not stand for another")
        try check(!CleanState.needsMoreCare(hard, than: hard), "the same mark keeps the tick")
        let unclaimed = T.candidate("b", risk: .review, evidence: [.owningAppUnknown])
        try check(CleanState.needsMoreCare(unclaimed, than: ticked) && !CleanState.needsMoreCare(unclaimed, than: unclaimed),
                  "a scan's tick is not carried onto a cache whose app is gone, and one made on an unclaimed cache stays")
        try check(clean.clickAdds(categories[0]) == ["r-safe", "r-review"], "a click on the row leaves the unclaimed cache out")
        try check(CleanState.comesBackChanged(hard) && !CleanState.comesBackChanged(T.candidate("b", evidence: [.jobMayNeedIt])),
                  "only what no tool restores as it was drops \"make these again\"")
    }

    /// SC24: a virtualenv is idle by its manifest's age alone outside git, so no scan ticks it; one in an idle repository and
    /// `__pycache__` still start ticked.
    private static func aVirtualenvOutsideGitIsNeverPreselected() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        let manifest = FfiEvidence.manifestModified(file: "requirements.txt", at: 1_780_000_000)
        let categories = [
            T.category(
                "python-caches", risk: .review,
                candidates: [
                    T.candidate("pycache", path: "/p/a/__pycache__"),
                    T.candidate(
                        "venv-git", path: "/p/a/.venv",
                        evidence: [manifest, .lastCommit(at: 1_780_000_000), .workTreeClean, .venvMarker]),
                    T.candidate("venv-no-git", risk: .review, path: "/p/b/.venv", evidence: [manifest, .venvMarker, .notGitRepo]),
                ], comesBack: .rebuild(command: "python -m venv, then pip install"))
        ]
        await engine.useCategories(categories)
        await clean.scan()?.value
        try check(clean.selection == ["pycache", "venv-git"], "the full scan leaves the virtualenv outside git unticked: \(clean.selection)")
        let found = FfiDiscovery(discoveryId: "d", categories: categories)
        let smart = CleanState.scopedStart(found, mode: .permanent, carried: [:], scanned: ["python-caches"])
        try check(smart == ["pycache", "venv-git"], "Smart Clean's first scan does too: \(smart)")
        let basis = CleanHeadroomBasis(categories: categories, held: [], gone: [], mode: .permanent)
        let own = basis.ownClean(in: ["python-caches"]).candidateIDs, click = basis.cardClick(in: ["python-caches"])
        try check(click == ["pycache", "venv-git"], "a click on Project Output leaves it out too: \(click.sorted())")
        try check(own == ["pycache", "venv-git", "venv-no-git"], "though its figure counts it: \(own.sorted())")
    }

    /// A folder core would leave out is not ticked: it covers an unticked Review item (or a private-looking one).
    private static func ancestorOfAnUnselectedReviewItemIsNotPreselected() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories([
            T.category("rebuilt", candidates: [T.candidate("top", path: "/c"), T.candidate("mid", risk: .review, path: "/c/m"),
                                               T.candidate("other", path: "/c/other"), T.candidate("same", path: "/c/m/leaf"),
                                               T.candidate("holder", path: "/s")]),
            T.category("old", risk: .review, candidates: [T.candidate("leaf", risk: .review, path: "/c/m/leaf"),
                                                          T.candidate("private", path: "/s/key", evidence: [.sensitive(reason: "key")])],
                       comesBack: .trashOnly)])
        await clean.scan()?.value
        try check(clean.selection == ["other"],
                  "a path equal to or above an unticked Review item stays unticked, down the whole chain; so does one above a private-looking item")
    }

    /// A scan ticks nothing in Your files, but a click on a Safe row there ticks its Safe items.
    private static func yourFilesAreTickedOnlyByAClick() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories([
            T.category("downloads", candidates: [T.candidate("safe-dl", path: "/u/Downloads/a"), T.candidate("old", risk: .review, path: "/u/Downloads/b")],
                       comesBack: .trashOnly)])
        await clean.scan()?.value
        try check(clean.selection.isEmpty && !clean.canReview, "a scan ticks nothing in Your files")
        clean.toggle(category: "downloads")
        try check(clean.selection == ["safe-dl"], "a click on a Safe Your files row ticks its Safe items only")
        let discovery = FfiDiscovery(discoveryId: "d", categories: clean.categories)
        try check(CleanState.preselected(discovery, includingYourFiles: true) == ["safe-dl"]
                  && CleanState.preselected(discovery).isEmpty, "only the click rule adds Your files")
    }

    /// The hero's button: the preview that already totals the selection is confirmed once, and only then does it run.
    private static func heroConfirmsThePreviewedSelection() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        // Without the simulator runtime: it starts ticked since BP6 and comes back only by hand, so the confirmation would not
        // say that everything comes back.
        await engine.useCategories(CleanRemovalTests.categories().filter { $0.id != "simulator-runtimes" })
        await clean.scan()?.value
        try check(clean.preview == nil && clean.canConfirmPreview, "no preview yet: a click would ask for one")
        await clean.requestPreview()?.value
        guard clean.canConfirmPreview, let preview = clean.preview else { throw CheckFailure(message: "preview") }
        try check(Set(preview.items.map(\.candidateId)) == clean.selection, "the preview is of the whole default selection")
        guard let copy = clean.requestMove() else { throw CheckFailure(message: "confirmation") }
        try check(copy.message.hasPrefix(CleanCopy.rebuildsAgain) && copy.title.hasPrefix("Clean ")
                  && !copy.message.contains(CleanCopy.combinedSizeExplanation),
                  "everything ticked comes back, so the confirmation says so, with marks and no size caveat")
        var executed = await engine.executed
        try check(executed.isEmpty, "nothing runs before the confirmation answers")
        try check(clean.finishConfirmation(false, previewId: preview.previewId) == nil, "cancel runs nothing")
        executed = await engine.executed
        try check(executed.isEmpty && clean.preview?.previewId == preview.previewId && clean.canConfirmPreview,
                  "after Cancel the preview and the button stay")
        guard clean.requestMove() != nil else { throw CheckFailure(message: "second confirmation") }
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        executed = await engine.executed
        try check(executed == [preview.previewId] && !clean.reviewing, "confirm runs exactly the previewed selection, without the review sheet")
    }

    /// The same button with the simulator runtime the scan ticks since BP6 (code review of #120): the preview and the run take it, and the
    /// confirmation says macOS removes it, never that everything comes back by itself.
    private static func heroConfirmsATickedRuntime() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(CleanRemovalTests.categories())
        await clean.scan()?.value
        try check(clean.selection.contains("runtime"), "BP6: the scan ticks the unused simulator runtime: \(clean.selection.sorted())")
        await clean.requestPreview()?.value
        guard clean.canConfirmPreview, let preview = clean.preview else { throw CheckFailure(message: "preview") }
        try check(Set(preview.items.map(\.candidateId)) == clean.selection, "the preview is of the whole default selection, the runtime too")
        guard let copy = clean.requestMove() else { throw CheckFailure(message: "confirmation") }
        try check(!copy.message.hasPrefix(CleanCopy.rebuildsAgain) && copy.message.contains("of simulator runtimes in the background.")
                  && copy.message.contains("You install these again yourself: simulator runtimes (Xcode Settings)."),
                  "a runtime comes back only by hand, so the confirmation says macOS removes it and where to get it: \(copy.message)")
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        let executed = await engine.executed
        try check(executed == [preview.previewId], "confirm runs exactly the previewed selection, the runtime included")
    }

    /// While the preview of a changed selection loads, the button cannot confirm the old one.
    private static func heroWaitsForTheSelectionPreview() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(CleanRemovalTests.categories())
        await clean.scan()?.value
        await clean.requestPreview()?.value
        clean.toggle(candidate: "logs")
        try check(clean.preview == nil && clean.requestMove() == nil, "a tick drops the old preview, so there is nothing to confirm")
        await engine.holdPreviews()
        let loading = clean.requestPreview()
        try check(clean.previewLoading && !clean.canConfirmPreview, "disabled while the preview loads")
        await engine.releasePreviews()
        await loading?.value
        try check(clean.canConfirmPreview, "enabled once it arrives")
        let none = CleanCopy.confirmation(clean.preview!, rebuildsAll: false)
        try check(!none.message.contains(CleanCopy.rebuildsAgain), "the opening line is only added when everything comes back")
        clean.toggle(candidate: "trash-row")
        await clean.requestPreview()?.value
        guard let mixed = clean.requestMove() else { throw CheckFailure(message: "mixed confirmation") }
        try check(!mixed.message.contains(CleanCopy.rebuildsAgain), "the Trash row is Your files: no \"make these again\" line")
    }

    /// A list left open past core's 15 minutes never forces a rescan: the click renews the preview and confirms that one.
    private static func heroRenewsAnExpiredPreview() async throws {
        var clock = Date()
        let (clean, engine, _, cleanup) = T.make(now: { clock })
        defer { cleanup() }
        await engine.useCategories(CleanRemovalTests.categories())
        await clean.scan()?.value
        await clean.requestPreview()?.value
        guard let stale = clean.preview?.previewId else { throw CheckFailure(message: "preview") }
        let before = await engine.previewCount
        clock = clock.addingTimeInterval(16 * 60)
        try check(clean.canConfirmPreview, "an expired preview keeps the button enabled")
        var shown: [(copy: ConfirmationCopy, id: String)] = []
        guard let renewal = clean.confirmPreview(present: { shown.append(($0, $1)) }) else { throw CheckFailure(message: "renewal") }
        try check(shown.isEmpty && clean.previewLoading && !clean.canConfirmPreview, "disabled while the fresh preview is in flight")
        await renewal.value
        let after = await engine.previewCount
        try check(after == before + 1 && clean.error == nil, "one new preview is requested and no rescan is required")
        guard let fresh = clean.preview, let presented = shown.first else { throw CheckFailure(message: "fresh preview and dialog") }
        try check(fresh.previewId != stale && presented.id == fresh.previewId && shown.count == 1
                  && presented.copy == CleanCopy.confirmation(fresh, emptiesTrash: clean.previewEmptiesTrash, split: clean.selectionSplit,
                                                              rebuildsAll: presented.copy.message.hasPrefix(CleanCopy.rebuildsAgain),
                                                              byHand: CleanCopy.installedAgain(["simulator-runtimes"])),
                  "the dialog copy and its ID come from the fresh preview")
        try check(clean.finishConfirmation(false, previewId: presented.id) == nil, "cancel runs nothing")
        var executed = await engine.executed
        try check(executed.isEmpty, "nothing executed after Cancel")
        try check(clean.confirmPreview(present: { shown.append(($0, $1)) }) == nil && shown.count == 2, "a current preview is presented at once")
        await clean.finishConfirmation(true, previewId: shown[1].id)?.value
        executed = await engine.executed
        try check(executed == [fresh.previewId], "confirm executes the fresh preview")
    }

    /// A failed renewal shows the usual error, presents nothing and names what to do.
    private static func heroFailureShowsTheErrorAndPresentsNothing() async throws {
        var clock = Date()
        let (clean, engine, _, cleanup) = T.make(now: { clock })
        defer { cleanup() }
        await engine.useCategories(CleanRemovalTests.categories())
        await clean.scan()?.value
        await clean.requestPreview()?.value
        clock = clock.addingTimeInterval(16 * 60)
        await engine.failPreview(with: .InvalidInput(detail: "x"))
        var shown = 0
        await clean.confirmPreview(present: { _, _ in shown += 1 })?.value
        try check(shown == 0 && clean.error != nil && clean.error?.needsRescan == false && clean.previewFailed && !clean.canConfirmPreview,
                  "the preview error shows, no rescan is forced, the button waits for a new selection")
        try check(CleanHeroCopy.buttonHelp(canReview: true, loading: false, failed: true).contains("Change it"), "the tooltip says what to do")
        try check(CleanHeroCopy.buttonHelp(canReview: true, loading: true, failed: false) == "Checking the selection…", "and while loading")
    }
}
