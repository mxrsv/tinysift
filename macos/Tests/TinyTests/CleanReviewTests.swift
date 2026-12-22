import Foundation
import TinyEngine

/// Review presentation, covered-parent deselect and kept-path copy and focus helpers, against fixtures only.
/// The runner is `scripts/test-native.sh`; no real `cleanExecute` and no settings file is involved.
@MainActor enum CleanReviewTests {
    static func run() async throws {
        try sizeClassification()
        try orderingAndBuckets()
        try namesAndPaths()
        try await expandingAndSortingKeepSelection()
        try await coveredParentDeselect()
        try heldRowsStayReviewed()
        try focusAfterRemoval()
        try reviewCopy()
        try keptPathCopy()
        try await inspectionScopeRegressions()
        print("PASS: 11 review checks (size classes, order and buckets, names and paths, unchanged selection, covered-parent deselect, held rows stay reviewed, focus after removal, copy, kept-path copy, sensitive-only inspection, review scope lifecycle)")
    }

    private static func item(_ id: String, _ path: String, _ size: UInt64, unreadable: UInt64 = 0, risk: FfiRisk = .safe) -> FfiCleanCandidate {
        FfiCleanCandidate(id: id, path: path, sizeBytes: size, unreadableEntries: unreadable, risk: risk, evidence: [])
    }

    private static func ids(_ section: ReviewSection) -> [String] { section.blocks.flatMap(\.rows).map(\.id) }

    private static func sizeClassification() throws {
        try check(ReviewSize(item("z", "/z", 0)) == .measured(0), "a complete walk with no bytes is a known zero")
        try check(ReviewSize(item("p", "/p", 48_000_000, unreadable: 3)) == .atLeast(48_000_000), "unreadable entries with bytes are a lower bound")
        try check(ReviewSize(item("u", "/u", 0, unreadable: 5)) == .unavailable, "unreadable entries with no bytes are no size")
        try check(CleanCopy.reviewSize(.measured(0)) == "0 bytes" && !CleanCopy.reviewSize(.measured(0)).contains("Zero"), "known zero reads as 0 bytes")
        try check(CleanCopy.reviewSize(.atLeast(48_000_000)) == CleanCopy.bytes(48_000_000) + "+"
                  && CleanCopy.spokenReviewSize(.atLeast(48_000_000)) == "at least " + CleanCopy.bytes(48_000_000) && CleanCopy.reviewSize(.unavailable) == "Size unavailable",
                  "partial and unknown sizes are named, never plain numbers")
        try check(CleanCopy.reviewSize(.unavailable) != CleanCopy.reviewSize(.measured(0)), "unknown is never shown as known zero")
    }

    private static func orderingAndBuckets() throws {
        let rows = [item("a-100", "/p/a", 100), item("2", "/z/same", 300), item("zero", "/p/zero", 0), item("y", "/a/y", 300),
                    item("1", "/z/same", 300), item("p1", "/p/p1", 500, unreadable: 1), item("u2", "/m", 0, unreadable: 2),
                    item("p2", "/p/p2", 800, unreadable: 2), item("u1", "/b", 0, unreadable: 1)]
        let second = [item("only", "/q", 7)]
        let sections = CleanReviewPresentation.sections([CleanTests.category("b-first", candidates: rows), CleanTests.category("a-second", candidates: second)],
                                                        home: "/Users/you")
        try check(sections.map(\.id) == ["b-first", "a-second"], "category order is kept")
        try check(ids(sections[0]) == ["y", "1", "2", "a-100", "zero", "p2", "p1", "u1", "u2"],
                  "exact sizes descending with path then ID tie-break, known zero last of them, then partial, then unavailable")
        try check(sections[0].blocks.map(\.bucket) == [.measured, .partial, .unavailable], "partial and unknown sizes sit in their own blocks")
        try check(CleanCopy.bucketNote(.measured) == nil && CleanCopy.bucketNote(.partial)?.contains("lower bounds") == true
                  && CleanCopy.bucketNote(.unavailable)?.contains("Size unavailable") == true, "separate blocks say what they are")
        let shuffled = CleanReviewPresentation.sections([CleanTests.category("b-first", candidates: rows.reversed())], home: "/Users/you")
        try check(ids(shuffled[0]) == ids(sections[0]), "input order does not change the order")
        try check(sections[0].blocks[0].rows.first { $0.id == "1" }?.sharesPath == true && sections[0].blocks[0].rows.first { $0.id == "y" }?.sharesPath == false,
                  "equal paths are flagged")
    }

    private static func namesAndPaths() throws {
        let names = CleanReviewPresentation.displayNames([
            "/Users/you/Developer/old-parser/target", "/Users/you/Developer/scratch-cli/target", "/Users/you/Library/Caches/x",
            "/a/x/t", "/b/x/t", "/logs/keep", "/logs/keep/", "/"])
        try check(names["/Users/you/Developer/old-parser/target"] == "old-parser/target"
                  && names["/Users/you/Developer/scratch-cli/target"] == "scratch-cli/target", "duplicate basenames gain a parent")
        try check(names["/Users/you/Library/Caches/x"] == "x", "a unique basename stays short")
        try check(names["/a/x/t"] == "a/x/t" && names["/b/x/t"] == "b/x/t", "components are added until names differ")
        try check(names["/logs/keep"] == "keep" && names["/logs/keep/"] == "keep" && names["/"] == "/", "trailing slash and root")
        let home = "/Users/you"
        try check(CleanReviewPresentation.parent(of: "/Users/you/Developer/a", home: home) == "~/Developer", "home becomes ~")
        try check(CleanReviewPresentation.parent(of: "/Users/you/a", home: home) == "~", "a direct child of home has parent ~")
        try check(CleanReviewPresentation.parent(of: "/Users/youtube/a", home: home) == "/Users/youtube", "a prefix neighbour of home is not home")
        try check(CleanReviewPresentation.parent(of: "/", home: home) == "/" && CleanReviewPresentation.parent(of: "/x", home: home) == "/", "root parents")
        try check(CleanReviewPresentation.contains("/a/b", "/a/b/c") && CleanReviewPresentation.contains("/a/b/", "/a/b")
                  && !CleanReviewPresentation.contains("/a/b", "/a/bc"), "containment is per component")
    }

    private static func expandingAndSortingKeepSelection() async throws {
        let (clean, _, _, cleanup) = CleanTests.make()
        defer { cleanup() }
        await clean.scan()?.value
        clean.toggle(candidate: "review-1")
        let before = clean.selection
        let reviewed = CleanReviewPresentation.reviewed(clean.categories, selection: clean.selection, covered: [])
        var expanded: Set<String> = []
        for category in CleanReviewPresentation.sections(reviewed) { for id in ids(category) { expanded.insert(id) } }
        for category in CleanReviewPresentation.sections(clean.categories) { for id in ids(category) { expanded.remove(id) } }
        try check(clean.selection == before && expanded.isEmpty, "sorting and expanding never change the selection")
        try check(reviewed.map(\.id) == ["safe", "review"], "only categories with a selected or covered item are reviewed")
        try check(CleanReviewPresentation.reviewed(clean.categories, selection: [], covered: ["safe-parent"]).map(\.id) == ["safe"],
                  "a category holding only a covered item is still reviewed")
    }

    private static func coveredParentDeselect() async throws {
        let (clean, engine, _, cleanup) = CleanTests.make()
        defer { cleanup() }
        await engine.useCategories([CleanTests.category("nested", candidates: [CleanTests.candidate("parent", path: "/d/p"),
                                                                              CleanTests.candidate("child", path: "/d/p/c"),
                                                                              CleanTests.candidate("other", path: "/d/o")])])
        await clean.scan()?.value
        await clean.requestPreview()?.value
        while clean.previewLoading { await Task.yield() }
        try check(CleanReviewPresentation.coveringParents(clean.preview)["child"]?.candidateId == "parent", "the covering parent is named by ID")
        let target = CleanReviewPresentation.deselectTarget(for: "child", preview: clean.preview, selection: clean.selection)
        try check(target == "parent", "a child offers the selected parent it moves with")
        clean.toggle(candidate: "child")
        clean.toggle(candidate: target ?? "")
        try check(!clean.selection.contains("parent") && !clean.selection.contains("child") && clean.selection.contains("other"),
                  "deselecting the parent keeps the child and its sibling as they were")
        try check(CleanReviewPresentation.deselectTarget(for: "child", preview: clean.preview, selection: clean.selection) == nil
                  && CleanReviewPresentation.deselectTarget(for: "child", preview: nil, selection: clean.selection) == nil,
                  "a stale view cannot add the parent back")
        try check(CleanReviewPresentation.deselectTarget(for: "other", preview: clean.preview, selection: clean.selection) == nil,
                  "an item nothing carries has no parent to deselect")
        let selected = clean.categories.flatMap(\.candidates).filter { ["parent", "other"].contains($0.id) }
        try check(selected.count == 2, "the deselected parent and its sibling are still listed")
    }

    private static func heldRowsStayReviewed() throws {
        let kept = CleanTests.category("kept-only", candidates: [CleanTests.candidate("k", path: "/d/k")])
        let other = CleanTests.category("other", candidates: [CleanTests.candidate("o", path: "/d/o")])
        try check(CleanReviewPresentation.reviewed([kept, other], selection: ["o"], covered: []).map(\.id) == ["other"],
                  "without a held item only selected categories are reviewed")
        try check(CleanReviewPresentation.reviewed([kept, other], selection: ["o"], covered: [], held: ["k"]).map(\.id) == ["kept-only", "other"],
                  "a category with a held item stays listed after it leaves the selection, so its reason stays readable")
        try check(CleanReviewPresentation.reviewed([kept, other], selection: [], covered: [], held: ["k"]).map(\.id) == ["kept-only"],
                  "a held item is listed even when nothing is selected")
    }

    /// Opening a category only inspects it; even private-only categories remain reachable without a selection.
    static func inspectionScopeRegressions() async throws {
        try await sensitiveOnlyInspection()
        try await reviewScopeLifecycle()
    }

    private static func sensitiveOnlyInspection() async throws {
        let (clean, engine, _, cleanup) = CleanTests.make()
        defer { cleanup() }
        let privateItem = CleanTests.candidate("private", risk: .review, path: "/d/recovery-codes.txt",
                                              evidence: [.sensitive(reason: "recovery codes")])
        await engine.useCategories([CleanTests.category("downloads-old", risk: .review, candidates: [privateItem])])
        await clean.scan()?.value
        clean.toggle(category: "downloads-old")
        try check(clean.selection.isEmpty && !clean.canReview, "a private-only category never selects anything implicitly")
        clean.openReview(category: "downloads-old")
        try check(clean.reviewing && clean.reviewedCategories.map(\.id) == ["downloads-old"], "the private-only category opens for inspection")
        try check(clean.selection.isEmpty && clean.preview == nil && clean.requestPreview() == nil
                  && clean.requestMove() == nil && clean.pendingConfirmation == nil, "inspection without a selection cannot authorize a move")
        let previews = await engine.previewCount
        let executed = await engine.executed
        try check(previews == 0 && executed.isEmpty, "opening a private-only category sends neither preview nor execute")
        clean.toggle(candidate: "private")
        await clean.requestPreview()?.value
        try check(clean.selection == ["private"] && clean.preview?.items.map(\.candidateId) == ["private"],
                  "a private item can be included only after its individual checkbox is selected")
        clean.closeReview()
        try check(clean.reviewCategoryIDs.isEmpty, "closing drops the inspection scope")
    }

    private static func reviewScopeLifecycle() async throws {
        let (clean, engine, _, cleanup) = CleanTests.make()
        defer { cleanup() }
        await engine.useCategories([
            CleanTests.category("parent", candidates: [CleanTests.candidate("p", path: "/d/p")]),
            CleanTests.category("child", candidates: [CleanTests.candidate("c", path: "/d/p/c")]),
            CleanTests.category("other", candidates: [CleanTests.candidate("o", path: "/d/o")]),
            CleanTests.category("kept", candidates: [CleanTests.candidate("k", path: "/d/k")]),
            CleanTests.category("private", risk: .review, candidates: [CleanTests.candidate("s", risk: .review, path: "/d/private",
                                                                                          evidence: [.sensitive(reason: "key")])]),
            CleanTests.category("report", desktop: .reportOnly(reason: .notPerPathTrash), candidates: [CleanTests.candidate("r")])])
        await engine.configure { $0.addRule("/d/k") }
        await clean.scan()?.value
        clean.toggle(candidate: "c")
        clean.openReview(category: "private")
        while clean.previewLoading { await Task.yield() }
        try check(Set(clean.reviewedCategories.map(\.id)) == ["parent", "child", "other", "kept", "private"],
                  "inspection also shows selected, covered and held categories, without report-only browsing")
        let previewId = clean.preview?.previewId ?? "missing"
        _ = clean.requestMove()
        clean.toggle(candidate: "p")
        clean.toggle(candidate: "o")
        try check(clean.selection.isEmpty && Set(clean.reviewedCategories.map(\.id)) == ["parent", "child", "other", "kept", "private"],
                  "deselecting the last item and its covering parent keeps the open categories visible")
        try check(clean.requestPreview() == nil && clean.requestMove() == nil
                  && clean.finishConfirmation(true, previewId: previewId) == nil, "deselecting everything leaves no executable consent")
        clean.toggle(candidate: "o")
        try check(clean.selection == ["o"], "an unchecked item remains available to select again")
        clean.closeReview()
        clean.openReview()
        try check(Set(clean.reviewedCategories.map(\.id)) == ["other", "kept"], "reopening starts from the current pending set and held items")
        clean.closeReview()
        clean.openReview(category: "report")
        clean.openReview(category: "missing")
        try check(!clean.reviewing, "report-only and stale category entries cannot open the editable review")
        await engine.useCategories([CleanTests.category("new", candidates: [CleanTests.candidate("new")])])
        await clean.scan()?.value
        try check(clean.reviewCategoryIDs.isEmpty, "a rescan discards the previous inspection scope")
        clean.openReview()
        try check(clean.reviewedCategories.map(\.id) == ["new"], "the new scan never inherits old review categories")
        clean.closeReview()
        let executed = await engine.executed
        try check(executed.isEmpty, "inspection, deselection and rescan never execute cleanup")
    }

    private static func focusAfterRemoval() throws {
        let order = ["a", "b", "c"]
        try check(CleanReviewPresentation.focusAfterRemoving("b", from: order, remaining: ["a", "c"]) == "c", "focus moves to the rule that took the place")
        try check(CleanReviewPresentation.focusAfterRemoving("c", from: order, remaining: ["a", "b"]) == "b", "the last rule hands focus to the one before")
        try check(CleanReviewPresentation.focusAfterRemoving("a", from: ["a"], remaining: []) == nil, "the only rule leaves focus to Done")
        try check(CleanReviewPresentation.focusAfterRemoving("b", from: order, remaining: ["a", "c", "d"]) == "c"
                  && CleanReviewPresentation.focusAfterRemoving("x", from: order, remaining: ["a"]) == "a",
                  "an unknown rule falls back to the first one left")
    }

    private static func keptPathCopy() throws {
        let home = "/Users/you"
        let folder = CleanCopy.keepScope("/Users/you/Developer/old-parser/target", scope: .directory, home: home)
        let file = CleanCopy.keepScope("/Users/you/Downloads/invoice.pdf", scope: .file, home: home)
        try check(folder.contains("folder ~/Developer/old-parser/target") && folder.contains("anything inside it") && folder.contains("does not cover other folders, apps or categories"),
                  "a folder rule names its descendants and never an app or category")
        try check(file.contains("file ~/Downloads/invoice.pdf") && !file.contains("inside") && file.contains("other files, apps or categories"),
                  "a file rule covers the file and says nothing about descendants")
        try check(CleanCopy.keepAncestors.contains("holds this path") && CleanCopy.keepOutcome.contains("never selects anything"), "ancestors and outcome are stated")
        let kept = CleanCopy.protection(.kept(ruleId: "r", rulePath: "/Users/you/a"), home: home)
        let holds = CleanCopy.protection(.holdsKept(ruleId: "r", rulePath: "/Users/you/a/b"), home: home)
        try check(kept.contains("~/a") && holds.contains("~/a/b") && holds.hasPrefix("Not moved"), "guard notes shorten the home folder")
        try check(!CleanCopy.protection(.uncertain(detail: "x"), home: home).contains("Review") && !holds.contains("Review"),
                  "protection is never worded as a Review risk")
        let pills = [FfiProtectionGuard.kept(ruleId: "r", rulePath: "/a"), .holdsKept(ruleId: "r", rulePath: "/a"), .tinyStorage, .uncertain(detail: "x")]
            .map(CleanCopy.protectionPill)
        try check(Set(pills).count == 4 && !pills.contains("REVIEW"), "every guard has its own label, none the Review label")
        try check(CleanCopy.protectionIsPlainFact(.kept(ruleId: "r", rulePath: "/a")) && !CleanCopy.protectionIsPlainFact(.tinyStorage), "only a kept path is a plain fact")
        try check(CleanCopy.keptPathsTitle(nil) == "Kept paths" && CleanCopy.keptPathsTitle(3) == "Kept paths (3)", "entry title shows the count once read")
        try check(CleanCopy.protectedExcluded(1).contains("is not cleaned") && CleanCopy.protectedExcluded(2).contains("are not cleaned"), "protected exclusions are counted apart from merged paths")
        try check(CleanCopy.storeLocation("/Users/you/Library/Application Support/Tiny/clean-protection", home: home)
                  == "Settings folder: ~/Library/Application Support/Tiny/clean-protection"
                  && CleanCopy.storeUnavailable.contains("never resets") && CleanCopy.moveWaitsForRules.contains("stays off"),
                  "store guidance names the folder, and the copy never offers a reset")
    }

    private static func reviewCopy() throws {
        try check(CleanCopy.ifMoved(.rebuild(command: "cargo build")).contains("“cargo build”") && CleanCopy.ifMoved(.trashOnly).contains("only come back from the Trash"),
                  "consequence separates regeneration from restoration")
        try check(!CleanCopy.restoreFromTrash.contains("Put Back") && CleanCopy.restoreFromTrash.contains("until it is emptied"),
                  "restore copy: Clean's moves skip Finder, so it never promises Put Back (RM3)")
        // AGENTS.md: a move to the Trash is never described as recoverable (Finder may empty it later).
        let trashCopy = [CleanCopy.restoreFromTrash, CleanCopy.reviewMovesToTrash, AgentWorktreesMoveCopy.explanation,
                         LargeFilesDetails.trashSentence, ProjectsCleanCopy.worktreeSentence(.init(paths: ["/w1"], bytes: 1), toTrash: true),
                         PermissionCopy.finderConsent(blocked: false, removesForGood: false, emptiesTrash: false),
                         PermissionCopy.facts(.finderAutomation).joined(separator: " "),
                         UninstallCopy.confirmation(app: "Cap", names: ["Cap.app", "Cap prefs"], bytes: 1, dataCount: 1).message]
        let promises = ["put back can", "put back restores", "put back brings", "restores anything", "recoverable", "drag it out",
                        "drag one out", "to keep it"]
        for text in trashCopy {
            try check(!promises.contains { text.lowercased().contains($0) }, "no restore promise for a move to the Trash: \(text)")
        }
        try check(CleanCopy.storeUnavailable.contains("never resets") && CleanCopy.keepOutcome.contains("never selects"), "protection copy")
        try check(CleanCopy.sizeExplanation(.measured(1)) == nil && CleanCopy.sizeExplanation(.atLeast(1))?.contains("larger") == true
                  && CleanCopy.sizeExplanation(.unavailable)?.contains("no size") == true, "size explanations")
    }
}
