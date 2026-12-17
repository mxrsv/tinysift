import Foundation
import TinyEngine

/// Cleanup screen logic against a fake engine. The real `cleanRemove` is never called.
@MainActor enum CleanTests {
    static func run() async throws {
        try await selectionRules()
        try await preselectionContainmentAndRescan()
        try await previewConfirmExecuteRunsOnce()
        try reportMapping()
        try await errorStatesRequireRescan()
        try await previewErrorsShowAndDoNotRepeat()
        try await executeRefusalsShowInSheet()
        try await rescanOrSelectionChangeVoidsConfirmation()
        try await markerAroundExecute()
        try await progressOwnership()
        try await scanProgressOutlivesTheScreen()
        try await realDiscoveryIsReadOnlyAndScoped()
        try groupingCollapsesEmptyCategories()
        try await sensitiveItemsAreNeverSelectedByCategory()
        try evidenceCopy()
        try await previewCompletionIsBoundToItsRequest()
        try await closingOrEmptyReviewHoldsNoAuthorization()
        try reportAndSummaryCopy()
        try await heroFigures()
        try await findSpaceStartsScanOnlyFromItsAction()
        print("PASS: 20 clean checks (selection, containment/rescan, confirm/execute once, report, errors, preview errors, refusals, stale confirmation, marker, progress, scan progress kept for a screen made mid-scan, real discovery, grouping, sensitive selection, evidence copy, late preview results, closed/empty review, report and summary copy, hero figures and copy, Overview find-space action)")
        try await CleanRemovalTests.run()
        try await CleanOneButtonTests.run()
        try await CleanReviewTests.run()
        try await CleanProtectionTests.run()
        try await CleanLastScanTests.run()
    }

    private static func preselectionContainmentAndRescan() async throws {
        let (clean, engine, _, cleanup) = make()
        defer { cleanup() }
        let safe = ["/", "/logs", "/logs/", "/logs/keep", "/logs/keep/", "/logs/keeper",
                    "/logs/keep/child", "/logs/private", "/logs/private-other", "/logs/café"]
            .map { candidate($0, path: $0) }
        await engine.useCategories([
            category("safe", candidates: safe),
            category("review", risk: .review, candidates: [candidate("review", risk: .review, path: "/logs/keep")], comesBack: .trashOnly),
            category("private", candidates: [candidate("private", path: "/logs/private/key", evidence: [.sensitive(reason: "key")])]),
            category("unavailable", risk: .review, desktop: .reportOnly(reason: .notPerPathTrash),
                     candidates: [candidate("unicode", risk: .review, path: "/logs/café/file")])])
        await clean.scan()?.value
        // Rust compares whole components (`Path::starts_with`): "/logs/keep/" is the review item "/logs/keep".
        let expected: Set<String> = ["/logs/keeper", "/logs/keep/child", "/logs/private-other"]
        try check(clean.selection == expected, "preselection uses Rust's component containment, sensitive and report-only guards")
        clean.toggle(category: "safe")
        clean.toggle(category: "safe")
        try check(clean.selection == expected, "safe toggle uses the same guarded selection")
        await engine.useCategories([category("safe", candidates: safe)])
        await clean.scan()?.value
        try check(clean.selection == Set(safe.map(\.id)), "rescan replaces the old guarded selection")
        await engine.failDiscover(with: .Cancelled)
        await clean.scan()?.value
        try check(clean.selection.isEmpty, "failed rescan leaves no old preselection")
    }

    private static func findSpaceStartsScanOnlyFromItsAction() async throws {
        let engine = FakeCleanEngine()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-find-space-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = UserDefaults(suiteName: "tinysift-find-space-check")!
        defaults.removePersistentDomain(forName: "tinysift-find-space-check")
        let state = AppState(cleanEngine: engine, markerDirectory: directory, cleanDefaults: defaults)
        state.screen = .smartClean
        let beforeAction = await engine.callLog
        try check(beforeAction.isEmpty, "opening Smart Clean from the sidebar starts no scan")
        state.screen = .overview
        let scan = state.findSpaceToClean()
        try check(state.screen == .smartClean && state.clean.phase == .scanning, "Find space to clean opens Smart Clean and scans")
        await scan?.value
        let afterAction = await engine.callLog.filter { $0 == "discover" }
        try check(afterAction.count == 1, "the action starts exactly one scan")
    }

    private static func selectionRules() async throws {
        let (clean, _, _, cleanup) = make()
        defer { cleanup() }
        await clean.scan()?.value
        try check(clean.phase == .ready, "scan ready")
        try check(clean.selection == ["safe-1"], "only safe items of safe Move-to-Trash categories start selected")
        try check(!clean.selection.contains("safe-parent"), "a safe folder holding review items is not preselected (PC-C3)")
        try check(!CleanState.contains("/a/b", "/a/bc") && CleanState.contains("/a/b", "/a/b/c") && CleanState.contains("/a/b", "/a/b")
                  && CleanState.contains("/a/b/", "/a/b") && CleanState.contains("/a//b", "/a/b/c"),
                  "ancestor test is per path component")
        clean.toggle(category: "report")
        clean.toggle(candidate: "report-1")
        try check(!clean.selection.contains("report-1"), "report-only cannot be selected")
        clean.toggle(category: "running")
        try check(clean.selection == ["safe-1"], "a category whose app is running cannot be selected")
        clean.toggle(category: "review")
        try check(clean.selection.isSuperset(of: ["review-1", "review-2"]), "review items need an explicit selection")
        clean.toggle(candidate: "review-2")
        try check(!clean.selection.contains("review-2"), "per-path exclusion")
        try check(!CleanState.isSelectable(category("report", desktop: .reportOnly(reason: .notPerPathTrash))), "report-only rule")
        try await untickedChildMovesWithTickedParent()
        try await categoryCheckboxIsTriState()
    }

    /// M2: mixed state; a click clears any selection, and a safe category never adds review items.
    private static func categoryCheckboxIsTriState() async throws {
        let (clean, _, _, cleanup) = make()
        defer { cleanup() }
        await clean.scan()?.value
        let state = { (id: String) in CleanState.checkState(clean.categories.first { $0.id == id }!, selection: clean.selection) }
        try check(state("safe") == .mixed && state("review") == .off, "preselected safe category is mixed")
        clean.toggle(category: "safe")
        try check(state("safe") == .off && !clean.selection.contains("safe-1"), "clicking a category with any selection clears it")
        clean.toggle(category: "safe")
        try check(clean.selection == ["safe-1"], "a safe category adds only safe items that carry no review item")
        clean.toggle(candidate: "safe-review")
        clean.toggle(candidate: "safe-parent")
        try check(state("safe") == .on, "ticking the rest one by one makes it on")
        clean.toggle(category: "review")
        try check(state("review") == .on, "a review category selects its review items when clicked")
    }

    /// M1: a child under a ticked parent cannot be kept by unticking it; counts are deduplicated.
    private static func untickedChildMovesWithTickedParent() async throws {
        let (clean, engine, _, cleanup) = make()
        defer { cleanup() }
        await engine.useCategories([category("nested", candidates: [candidate("parent", path: "/d/p"), candidate("child", path: "/d/p/c")])])
        await clean.scan()?.value
        try check(clean.selection == ["parent", "child"] && clean.effectiveSelection.map(\.id) == ["parent"],
                  "a parent and its selected child count once")
        clean.toggle(candidate: "child")
        await clean.requestPreview()?.value
        while clean.previewLoading { await Task.yield() }
        try check(clean.coveredBy["child"] == "/d/p", "an unticked child is shown as moving with its parent")
        try check(clean.preview?.items.first?.covers.first { $0.candidateId == "child" }?.selected == false, "Rust reports it unselected")
        try await siblingNamesCountOnce()
        try await blockedCopyMatchesSelectability()
        try await selectionSummaryCountsOverlapsOnce()
    }

    /// The Clean hero: a path found by two categories counts once in the whole, and the per-category parts add up.
    private static func selectionSummaryCountsOverlapsOnce() async throws {
        let (clean, engine, _, cleanup) = make()
        defer { cleanup() }
        await engine.useCategories([
            category("app", candidates: [candidate("code", size: 300, path: "/c/code"), candidate("old", size: 50, path: "/c/old")]),
            category("electron", candidates: [candidate("code-dup", size: 300, path: "/c/code")]),
            category("venvs", risk: .review, candidates: [candidate("venv", risk: .review, size: 1_000, path: "/d/.venv")]),
            category("ollama-models", risk: .review, desktop: .reportOnly(reason: .notPerPathTrash),
                     candidates: [candidate("vm", risk: .review, size: 9_000, path: "/v")])])
        await clean.scan()?.value
        try check(clean.movableBytes == 1_350, "a path found twice counts once, and report-only items are not movable")
        try check(clean.selectedBytes == 1_350, "a duplicate selected path counts once in the selected total, the rebuilt Review venv included")
    }

    /// N1: "com.x.y" sorts before "com.x/z" as a string; the child must still count once.
    private static func siblingNamesCountOnce() async throws {
        let (clean, engine, _, cleanup) = make()
        defer { cleanup() }
        await engine.useCategories([category("names", candidates: [
            candidate("x", path: "/c/com.x"), candidate("xy", path: "/c/com.x.y"), candidate("xz", path: "/c/com.x/z")])])
        await clean.scan()?.value
        try check(Set(clean.effectiveSelection.map(\.id)) == ["x", "xy"], "a child after a sibling with a longer name counts once")
    }

    /// N2: "select them too" only when the blocked items can be selected; blocked items are not counted.
    private static func blockedCopyMatchesSelectability() async throws {
        let (clean, _, _, cleanup) = make()
        defer { cleanup() }
        await clean.scan()?.value
        let selectable = FfiPreviewExclusion(candidateId: "safe-parent", path: "/p", reason: .coversUnselectedReview(candidateIds: ["review-1"]))
        let reportOnly = FfiPreviewExclusion(candidateId: "safe-parent", path: "/p", reason: .coversUnselectedReview(candidateIds: ["review-1", "report-1"]))
        try check(clean.exclusionText(selectable).contains("Select it too"), "selectable review items can be selected")
        try check(clean.exclusionText(reportOnly) == CleanCopy.unmovableInside, "report-only items cannot be selected, so keep the folder")
        clean.toggle(candidate: "safe-parent")
        try check(clean.effectiveSelection.map(\.id) == ["safe-parent"], "parent counted before a preview")
        await clean.requestPreview()?.value
        while clean.previewLoading { await Task.yield() }
        try check(clean.preview?.excluded.first?.blocksReview == true, "the fake preview blocks it like Rust")
        try check(clean.effectiveSelection.map(\.id) == ["safe-1"], "an item the preview left out is not counted")
    }

    private static func previewConfirmExecuteRunsOnce() async throws {
        let (clean, engine, _, cleanup) = make()
        defer { cleanup() }
        await clean.scan()?.value
        clean.openReview()
        try check(clean.reviewing, "review sheet opens")
        await clean.requestPreview()?.value
        while clean.previewLoading { await Task.yield() }
        guard let preview = clean.preview, let copy = clean.requestMove() else { throw CheckFailure(message: "preview and confirmation") }
        let hundred = CleanCopy.bytes(100).replacingOccurrences(of: " ", with: "\u{00A0}")
        try check(copy.title == "Clean \(hundred)?" && copy.message == "Apps and tools make these again. \(hundred) can’t be put back."
                  && copy.confirmLabel == "Clean" && copy.cancelLabel == "Cancel" && copy.isDestructive,
                  "confirmation names the size, says build output comes back, and that it is deleted for good")
        try check(clean.finishConfirmation(false, previewId: preview.previewId) == nil, "cancel sends nothing")
        try check(clean.finishConfirmation(true, previewId: preview.previewId) == nil, "a cancelled confirmation cannot execute later")
        var freed: [(UInt64, Bool)] = []
        clean.runFreed = { freed.append(($0, $1)) }
        _ = clean.requestMove()
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        try check(clean.finishConfirmation(true, previewId: preview.previewId) == nil, "a confirmed preview cannot run again")
        try check(freed.count == 1 && freed.first?.0 == clean.report?.bytesFreed && freed.first?.1 == clean.report?.bytesFreedIsUpperBound,
                  "the finished run tells what core measured it freeing, once")
        let executed = await engine.executed
        try check(executed == [preview.previewId], "execute runs exactly once with the preview ID")
        try check(clean.phase == .ready && clean.report != nil && clean.preview == nil && !clean.reviewing, "the list stays; report kept; preview consumed")
    }

    private static func reportMapping() throws {
        let report = FakeCleanEngine.everyOutcome(stopped: .automationDenied)
        let sections = CleanReportSections(report)
        try check(CleanOutcome.allCases.map { sections.rows($0).count } == [3, 1, 1, 4, 2, 1], "outcomes split into sections")
        let summary = CleanCopy.resultSummary(report)
        try check(summary.hasPrefix("Freed \(CleanCopy.bytes(2_400_000))") && summary.contains("moved \(CleanCopy.bytes(1_000_000)) to the Trash")
                  && summary.contains("requested removal of"), "freed, moved and requested are reported apart")
        let guidance = CleanCopy.stopped(.automationDenied) ?? ""
        try check(guidance.contains("Privacy & Security → Automation") && guidance.contains("not moved") && !guidance.contains("nothing was deleted"),
                  "Clean's Automation guidance never claims nothing was deleted (deletions run before Finder)")
        try check(CleanCopy.automationGuidance.contains("nothing was deleted"), "Uninstall's guidance keeps it: uninstall only moves")
        try check(CleanCopy.stopped(.cancelled)?.contains("not attempted") == true && CleanCopy.stopped(nil) == nil, "stopped copy")
        let texts = report.results.map { CleanCopy.outcome($0.outcome) }
        try check(texts[0] == "Deleted for good" && texts[1] == "The Trash was emptied" && texts[2].contains("\(CleanCopy.bytes(400_000)) freed")
                  && texts[4].contains("background"), "freed, pruned and requested copy")
        try check(texts[5].contains("still in place") && texts[6].contains("check the Trash"), "a Finder failure says where the item is")
        try check(texts[7].contains("Part of it may already be gone") && !texts[7].contains("Trash") && !texts[7].contains("still in place"),
                  "a failed deletion never points at the Trash or claims the item is whole")
        try check(texts[8].contains("Part of the cache may already be pruned"), "a failed tool may have pruned part")
        try check(texts[9].contains("changed since the scan") && texts[10].contains("(Xcode)"), "skip reasons and details")
        try check(texts[11].contains("Not attempted"), "not attempted copy")
        try check(CleanCopy.error(FfiError.Cancelled, during: .execute).message.hasPrefix("Cleanup failed")
                  && CleanCopy.error(FfiError.Cancelled, during: .execute).needsRescan, "execute never reports a scan cancellation")
        // After a refused Move the review needs a new scan, and no Retry is on screen: the copy must say so.
        for error in [FfiError.ProtectionUnavailable(detail: "locked"), .ProtectionChanged] {
            let message = CleanCopy.error(error, during: .execute).message
            try check(message.localizedCaseInsensitiveContains("scan again") && !message.contains("Retry") && !message.contains("review the selection"),
                      "execute refusal points at the next step: \(message)")
        }
    }

    private static func errorStatesRequireRescan() async throws {
        for (error, needsRescan, phrase) in [(FfiError.Busy, true, "Another operation"),
                                              (.PreviewInvalid(detail: "preview already used"), true, "no longer valid"),
                                              (.UntrustedHome(detail: "HOME does not match the account home"), true, "HOME folder")] {
            let (clean, engine, _, cleanup) = make()
            defer { cleanup() }
            await clean.scan()?.value
            await engine.failExecute(with: error)
            await clean.requestPreview()?.value
            while clean.previewLoading { await Task.yield() }
            guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview") }
            await clean.finishConfirmation(true, previewId: preview.previewId)?.value
            try check(clean.error?.needsRescan == needsRescan && clean.error?.message.contains(phrase) == true, "error copy: \(phrase)")
            try check(!clean.canReview && clean.preview == nil, "review disabled until a new scan")
        }
        let (clean, engine, _, cleanup) = make()
        defer { cleanup() }
        await engine.failDiscover(with: .UntrustedHome(detail: "HOME does not match the account home"))
        await clean.scan()?.value
        try check(clean.phase == .idle && clean.error?.message.contains("HOME folder") == true, "HOME mismatch on scan")
        await engine.failDiscover(with: nil)
        await clean.scan()?.value
        try check(clean.phase == .ready && clean.error == nil, "a new scan clears the error")
        var clock = Date()
        let (expiring, _, _, cleanupExpiring) = make(now: { clock })
        defer { cleanupExpiring() }
        await expiring.scan()?.value
        await expiring.requestPreview()?.value
        while expiring.previewLoading { await Task.yield() }
        clock = clock.addingTimeInterval(16 * 60)
        try check(expiring.requestMove() == nil && expiring.error == CleanCopy.expired(after: 900) && expiring.error?.message.contains("after 15 minutes") == true, "an expired preview requires a rescan")
    }

    /// M3: preview errors keep Rust's detail, name the operation, and do not repeat.
    private static func previewErrorsShowAndDoNotRepeat() async throws {
        let (clean, engine, _, cleanup) = make()
        defer { cleanup() }
        await clean.scan()?.value
        await engine.failPreview(with: .InvalidInput(detail: "/x is report-only on the desktop"))
        await clean.requestPreview()?.value
        try check(clean.error?.message.hasPrefix("Preview failed: /x is report-only") == true, "preview error keeps Rust's detail")
        try check(!clean.canUpdatePreview && clean.requestPreview() == nil, "the same selection cannot repeat the error")
        await engine.failPreview(with: nil)
        clean.toggle(candidate: "review-1")
        try check(clean.error == nil && clean.canUpdatePreview, "changing the selection clears it and allows a new preview")
        try check(CleanCopy.error(CocoaError(.featureUnsupported), during: .preview).message.hasPrefix("Preview failed"),
                  "an unexpected preview error does not say scan")
    }

    /// M4: refusals to start show in the sheet and execute nothing.
    private static func executeRefusalsShowInSheet() async throws {
        let (clean, engine, _, cleanup) = make()
        defer { cleanup() }
        await clean.scan()?.value
        await clean.requestPreview()?.value
        guard let preview = clean.preview else { throw CheckFailure(message: "preview") }
        let quit = UUID()
        _ = clean.actions.beginTracked(quit, summary: "Quit “sleep” (PID 7)")
        try check(clean.requestMove() == nil && clean.error?.message == ActionCopy.busy.text, "requestMove checks the shared guard first")
        clean.actions.endTracked(quit)
        _ = clean.requestMove()
        _ = clean.actions.beginTracked(quit, summary: "Quit “sleep” (PID 7)")
        try check(clean.finishConfirmation(true, previewId: preview.previewId) == nil && clean.error != nil, "busy guard at execute shows in the sheet")
        clean.actions.endTracked(quit)
        _ = clean.requestMove()
        clean.confirmationUnavailable(preview.previewId)
        try check(clean.error?.message == ActionCopy.confirmationUnavailable.text && clean.pendingConfirmation == nil,
                  "no window for the confirmation is shown in the sheet")
        let executed = await engine.executed
        try check(executed.isEmpty, "nothing executed")
    }

    /// L1: a rescan or a selection change voids an open confirmation.
    private static func rescanOrSelectionChangeVoidsConfirmation() async throws {
        let (clean, engine, _, cleanup) = make()
        defer { cleanup() }
        await clean.scan()?.value
        await clean.requestPreview()?.value
        guard let first = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview") }
        clean.toggle(candidate: "review-1")
        try check(clean.preview == nil && clean.pendingConfirmation == nil, "a selection change drops the preview")
        try check(clean.finishConfirmation(true, previewId: first.previewId) == nil, "selection changed between confirm and execute")
        clean.toggle(candidate: "review-1")
        await clean.requestPreview()?.value
        guard let second = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview again") }
        clean.reviewing = true
        try check(clean.scan() == nil, "no rescan while the review sheet is open")
        clean.reviewing = false
        let rescan = clean.scan()
        try check(clean.preview == nil && clean.pendingConfirmation == nil, "rescanning drops the preview and the confirmation")
        try check(clean.finishConfirmation(true, previewId: second.previewId) == nil, "an old confirmation cannot run after a rescan")
        await rescan?.value
        let executed = await engine.executed
        try check(executed.isEmpty, "nothing executed")
    }

    private static func markerAroundExecute() async throws {
        let (clean, engine, marker, cleanup) = make()
        defer { cleanup() }
        await clean.scan()?.value
        await engine.observeMarker(marker)
        await clean.requestPreview()?.value
        while clean.previewLoading { await Task.yield() }
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview") }
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        let during = await engine.markersDuringExecute
        try check(during.contains { $0.hasPrefix("Clean 1 item") }, "marker durable before execute")
        try check(marker.pending.isEmpty, "marker cleared after execute")

        let (panicking, failing, panicMarker, cleanupPanic) = make()
        defer { cleanupPanic() }
        await panicking.scan()?.value
        await failing.panicExecute()
        await panicking.requestPreview()?.value
        while panicking.previewLoading { await Task.yield() }
        guard let second = panicking.preview, panicking.requestMove() != nil else { throw CheckFailure(message: "preview") }
        await panicking.finishConfirmation(true, previewId: second.previewId)?.value
        try check(panicking.error?.needsRescan == true && panicMarker.pending.isEmpty, "non-FfiError is an unknown outcome; marker cleared")
        let notice = panicking.actions.notice
        try check(notice?.tone == .unknown && notice?.text.contains("Check the Trash") == true
                  && notice?.text.contains("still running") == false, "unknown outcome tells the user to check the Trash")
    }

    /// A Smart Clean screen made mid-scan (the user left and came back) starts from the scan so far, never "0 of N places".
    private static func scanProgressOutlivesTheScreen() async throws {
        let (clean, _, _, cleanup) = make()
        defer { cleanup() }
        let task = clean.scan()
        guard let current = clean.operation else { throw CheckFailure(message: "operation id") }
        clean.receive(FfiProgress(operation: "scan", completed: 12, total: 43, message: "Browser caches", foundBytes: 5_000,
                                  category: "user-caches", currentCategory: "browser-caches"), for: current)
        let kept = clean.scanTracker
        try check(kept.completed == 12 && kept.total == 43 && kept.foundBytes == 5_000 && kept.line.place == "Browser caches",
                  "the scan so far is kept outside the screen: \(kept.line.rest)")
        await task?.value
        let next = clean.scan()
        try check(clean.scanTracker.completed == 0 && clean.scanTracker.foundBytes == nil, "a new scan starts from zero")
        await next?.value
    }

    private static func progressOwnership() async throws {
        let (clean, _, _, cleanup) = make()
        defer { cleanup() }
        let task = clean.scan()
        guard let current = clean.operation else { throw CheckFailure(message: "operation id") }
        clean.receive(FfiProgress(operation: "scan", completed: 1, total: 4, message: "old"), for: UUID())
        try check(clean.progress == nil, "progress from another call is ignored")
        clean.receive(FfiProgress(operation: "scan", completed: 2, total: 4, message: "now"), for: current)
        clean.receive(FfiProgress(operation: "scan", completed: 1, total: 4, message: "late"), for: current)
        try check(clean.progress?.message == "now", "progress belongs to its call and never goes backwards")
        await task?.value
        clean.receive(FfiProgress(operation: "scan", completed: 3, total: 4, message: "after"), for: current)
        try check(clean.progress == nil, "a finished call cannot report progress")
    }

    /// Read-only: the real discovery with the CLI's default scope.
    private static func realDiscoveryIsReadOnlyAndScoped() async throws {
        let options = CleanState.options
        try check(options.includeReview && !options.includeDestructive && options.idleDays == 30
                  && options.allBuildOutput && options.includeTrash && options.toolCommands,
                  "discovery scope: the CLI default plus every project's build output, the Trash row and tool commands")
        let found = try await Engine().cleanDiscover(options, token: CancellationToken(), progress: ProgressRelay { _ in })
        try check(!found.categories.isEmpty, "real discovery returns categories")
        try check(found.categories.allSatisfy { $0.risk != .destructive || ($0.id == "trash" && $0.desktopAction == .emptyTrash) },
                  "the Trash row is the only destructive category")
        let preselected = CleanState.preselected(found)
        let fromCategory = Dictionary(found.categories.flatMap { category in category.candidates.map { ($0.id, category) } },
                                      uniquingKeysWith: { first, _ in first })
        let candidates = found.categories.flatMap(\.candidates)
        try check(preselected.allSatisfy { id in
            guard let category = fromCategory[id], let item = candidates.first(where: { $0.id == id }) else { return false }
            switch CleanState.group(of: category) {
            case .rebuilt: return !CleanState.isSensitive(item)
            case .buildOutput: return !CleanState.isSensitive(item) && !CleanState.isIdleUnproven(item)
            case .yourFiles, .reportOnly: return false
            }
        }, "every preselected item is a Rebuilt automatically item or project build output, never Your files or the Trash")
        // Independent of `CleanState.contains`: compare standardized path components. Core leaves out a path that would
        // carry an unselected Review or private-looking item.
        let components = { (path: String) in URL(fileURLWithPath: path).standardizedFileURL.pathComponents }
        // Pseudo-paths such as `<simulator-runtime:ID>` are not on disk; standardizedFileURL would resolve them against the
        // working directory and make them look like children of whatever cache directory the run starts in.
        let unselectedGuarded = candidates.filter { ($0.risk != .safe || CleanState.isSensitive($0)) && !preselected.contains($0.id)
                && $0.path.hasPrefix("/") }
            .map { components($0.path) }
        for item in candidates where preselected.contains(item.id) {
            let ancestor = components(item.path)
            try check(!unselectedGuarded.contains { $0.starts(with: ancestor) }, "preselected \(item.path) carries no unticked review item")
        }
    }

    // MARK: Trust evidence (UI1-UI3)

    /// UI1: three groups in order; scanned empty movable categories collapse into one line; skipped ones keep tiles.
    private static func groupingCollapsesEmptyCategories() throws {
        let item = { candidate("c-\(UUID().uuidString)") }
        let categories = [
            category("cargo", candidates: [item()], comesBack: .rebuild(command: "cargo build")),
            category("downloads", risk: .review, candidates: [item()], comesBack: .trashOnly),
            category("ollama-models", desktop: .reportOnly(reason: .notPerPathTrash), candidates: [item()], comesBack: nil),
            category("yarn", comesBack: .redownload),
            category("mail", risk: .review, comesBack: .trashOnly),
            category("vscode", status: .appRunning(app: "Code")),
            category("broken", status: .failed(detail: "boom")),
            category("unknown", candidates: [item()], comesBack: nil),
            category("gone", candidates: [item()], comesBack: .notRecoverable)]
        let layout = CleanState.layout(categories + [
            category("rust-targets", candidates: [item()], comesBack: .rebuild(command: "cargo build")),
            category("named", candidates: [item()], comesBack: .appRecreates, section: .some(.yourFiles)),
            category("trash", risk: .destructive, desktop: .emptyTrash, candidates: [item()], comesBack: .notRecoverable)])
        try check(layout.sections.map(\.group) == [.rebuilt, .buildOutput, .yourFiles, .reportOnly], "groups appear in the agreed order")
        try check(layout.sections[1].categories.map(\.id) == ["rust-targets"], "Project build output sits between rebuilt and your files")
        try check(layout.sections[2].categories.map(\.id) == ["downloads", "unknown", "gone", "named", "trash"],
                  "Rust's section decides, not how items come back; the Trash row is one of your files")
        try check(layout.sections[0].categories.map(\.id) == ["cargo", "vscode", "broken"], "rebuilt group keeps skipped categories as tiles")
        try check(CleanState.layout(categories).sections[1].categories.map(\.id) == ["downloads", "unknown", "gone"],
                  "trashOnly, notRecoverable and an unregistered category (no section) are never called rebuilt")
        try check(layout.sections[3].categories.map(\.id) == ["ollama-models"], "report-only group")
        try check(layout.checkedEmpty.map(\.id) == ["yarn", "mail"], "scanned, movable, empty categories collapse")
        try check(CleanCopy.checkedEmpty(["Yarn cache", "Mail attachments"]) == "Checked, nothing found: Yarn cache, Mail attachments", "collapsed line copy")
        try check(CleanState.layout([category("only-empty")]).sections.isEmpty, "all-empty scan has no tiles")
        try check(CleanCopy.comesBack(.rebuild(command: "cargo build")) == "Comes back with “cargo build”"
                    && CleanCopy.comesBack(.redownload) == "Downloaded again when needed"
                    && CleanCopy.comesBack(.appRecreates) == "The app recreates it"
                    && CleanCopy.comesBack(.trashOnly) == "Only the Trash can bring these back"
                    && CleanCopy.comesBack(.notRecoverable) == "Permanent: cannot be restored", "comes-back copy")
        try check(CleanCopy.rowStatus(.appRunning(app: "Code")) == "Not scanned: Code is running."
                    && CleanCopy.rowStatus(.found) == nil, "a row says what was skipped, without the remedy")
        try check(CleanCopy.privateRowNote(1) == "1 private path left out. Tick it in the review."
                    && CleanCopy.privateRowNote(2) == "2 private paths left out. Tick them in the review.", "private row note")
    }

    /// Private-looking items are never selected by preselection or the tile toggle, but can be ticked one by one.
    private static func sensitiveItemsAreNeverSelectedByCategory() async throws {
        // Private-looking items are never preselected, in a Rebuilt automatically category or any other.
        let codes = candidate("codes", risk: .review, evidence: [.modified(at: 0), .sensitive(reason: "recovery codes")])
        let (clean, engine, _, cleanup) = make()
        defer { cleanup() }
        await engine.useCategories([
            category("downloads", risk: .review, candidates: [candidate("a", risk: .review), codes, candidate("b", risk: .review)],
                     comesBack: .trashOnly),
            category("vault", risk: .review, candidates: [candidate("only-private", evidence: [.sensitive(reason: "key")])], comesBack: .trashOnly),
            category("safe-dl", candidates: [candidate("s1"), candidate("s2", evidence: [.sensitive(reason: "certificate")])])])
        await clean.scan()?.value
        let state = { (id: String) in CleanState.checkState(clean.categories.first { $0.id == id }!, selection: clean.selection) }
        try check(clean.selection == ["s1"], "a safe category never preselects a private-looking item")
        clean.toggle(category: "downloads")
        try check(clean.selection == ["s1", "a", "b"], "the tile toggle skips private-looking items")
        try check(state("downloads") == .mixed, "tile is mixed while a private item stays unticked")
        clean.toggle(candidate: "codes")
        try check(clean.selection.contains("codes") && state("downloads") == .on, "ticked one by one, the tile becomes on")
        clean.toggle(category: "downloads")
        try check(state("downloads") == .off && clean.selection == ["s1"], "a click clears everything including a ticked private item")
        clean.toggle(category: "vault")
        try check(state("vault") == .off && !clean.selection.contains("only-private"), "a category of only private items selects nothing")
        clean.toggle(category: "safe-dl")
        clean.toggle(category: "safe-dl")
        try check(clean.selection == ["s1"], "a safe tile click never adds the private-looking item")
    }

    private static func evidenceCopy() throws {
        let utc = TimeZone(identifier: "UTC")!
        let may4 = Int64(1_777_896_000) // 2026-05-04 12:00 UTC
        try check(CleanCopy.date(may4, in: utc) == "4 May 2026", "abbreviated date, no time")
        // A review row lists each fact on its own line; a sensitive fact is a warning instead.
        func lines(_ facts: [FfiEvidence]) -> [String] { facts.compactMap { CleanCopy.evidence($0, in: utc) } }
        try check(lines([.manifestModified(file: "Cargo.toml", at: may4), .lastCommit(at: may4), .workTreeClean])
                  == ["Cargo.toml changed 4 May 2026", "Last commit 4 May 2026", "No uncommitted changes"], "git evidence")
        try check(lines([.modified(at: may4), .lastOpened(at: may4)]) == ["Modified 4 May 2026", "Last opened 4 May 2026"], "download evidence")
        try check(lines([.owningApp(name: "Code")]) == ["Owner: Code (not running)"], "owning app")
        try check(lines([.owningAppUnknown]) == ["Owner app unknown"], "owner unknown")
        try check(lines([.simulatorUnavailable(name: "iPhone 15", reason: "runtime profile not found")])
                  == ["simctl reports iPhone 15 unavailable: runtime profile not found"], "simulator device")
        try check(lines([.simulatorUnavailable(name: "iPad", reason: "")]) == ["simctl reports iPad unavailable"],
                  "simulator device without a reason")
        try check(lines([.venvMarker, .notGitRepo]) == ["Has pyvenv.cfg", "Not in a git repository"], "marker facts")
        try check(lines([.sensitive(reason: "recovery codes")]).isEmpty, "a sensitive fact is a warning, not an evidence line")
        let private1 = candidate("p", evidence: [.modified(at: may4), .sensitive(reason: "recovery codes")])
        try check(CleanCopy.sensitiveReason(private1) == "Looks private: recovery codes" && CleanState.isSensitive(private1), "sensitive warning")
        try check(CleanCopy.sensitiveReason(candidate("q")) == nil && !CleanState.isSensitive(candidate("q")), "no warning without a sensitive fact")
    }

    // MARK: Review and outcomes (P2)

    private static func waitForHeld(_ engine: FakeCleanEngine, _ count: Int) async throws {
        for _ in 0..<5_000 {
            if await engine.heldPreviewCount == count { return }
            try await Task.sleep(for: .milliseconds(1))
        }
        throw CheckFailure(message: "expected \(count) preview request(s) in flight")
    }

    /// A preview answer applies only for the request, selection and discovery that asked; ABA, out-of-order,
    /// rescan, expiry and a late error never restore a preview or clear another request's loading state.
    private static func previewCompletionIsBoundToItsRequest() async throws {
        var clock = Date()
        let (clean, engine, _, cleanup) = make(now: { clock })
        defer { cleanup() }
        await clean.scan()?.value
        await engine.holdPreviews()

        let delayed = clean.requestPreview()
        try check(clean.previewLoading && clean.preview == nil, "a delayed preview shows as loading")
        try await waitForHeld(engine, 1)
        await engine.releasePreview()
        await delayed?.value
        try check(!clean.previewLoading && clean.preview != nil && clean.previewExpiresAt != nil, "a delayed success applies while it is current")

        // ABA: the selection returns to the same IDs, but the first request is no longer the current one.
        let first = clean.requestPreview()
        try await waitForHeld(engine, 1)
        clean.toggle(candidate: "review-1")
        clean.toggle(candidate: "review-1")
        try check(!clean.previewLoading && clean.preview == nil, "a selection change drops loading and the preview at once")
        let second = clean.requestPreview()
        try await waitForHeld(engine, 2)
        await engine.releasePreview(at: 1)
        await second?.value
        guard let current = clean.preview else { throw CheckFailure(message: "the current request applies") }
        await engine.releasePreview(at: 0)
        await first?.value
        try check(clean.preview?.previewId == current.previewId && !clean.previewLoading, "a late result for the same IDs cannot replace the current preview (ABA, out of order)")

        // A stale answer does not clear the loading state of the request that replaced it.
        clean.toggle(candidate: "review-1")
        let stale = clean.requestPreview()
        try await waitForHeld(engine, 1)
        clean.toggle(candidate: "review-2")
        let newer = clean.requestPreview()
        try await waitForHeld(engine, 2)
        await engine.releasePreview(at: 0)
        await stale?.value
        try check(clean.previewLoading && clean.preview == nil, "a stale success neither applies nor ends the newer request's loading")
        await engine.releasePreview(at: 0)
        await newer?.value
        try check(!clean.previewLoading && clean.preview != nil, "the newer request applies")

        // Confirmation: asking again drops an open one.
        guard let shown = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "confirmation opens") }
        let again = clean.requestPreview()
        try check(clean.pendingConfirmation == nil && clean.preview == nil, "a new preview request drops the open confirmation")
        try check(clean.finishConfirmation(true, previewId: shown.previewId) == nil, "the old confirmation cannot execute")
        try await waitForHeld(engine, 1)
        await engine.releasePreview()
        await again?.value

        // Errors are bound the same way: a late error is ignored, a current one shows and does not repeat.
        await engine.failPreview(with: .InvalidInput(detail: "/x is report-only on the desktop"))
        clean.toggle(candidate: "review-1")
        let lateError = clean.requestPreview()
        try await waitForHeld(engine, 1)
        clean.toggle(candidate: "review-1")
        await engine.releasePreview()
        await lateError?.value
        try check(clean.error == nil && clean.previewFailedFor == nil && !clean.previewLoading, "a late preview error after a selection change shows nothing")
        let currentError = clean.requestPreview()
        try await waitForHeld(engine, 1)
        await engine.releasePreview()
        await currentError?.value
        try check(clean.error?.message.hasPrefix("Preview failed") == true && !clean.previewLoading && !clean.canUpdatePreview,
                  "a current preview error shows and is not repeated")
        await engine.failPreview(with: nil)

        // Expiry counts from the request, so a slow answer cannot buy time.
        clean.toggle(candidate: "review-1")
        let slow = clean.requestPreview()
        try await waitForHeld(engine, 1)
        clock = clock.addingTimeInterval(16 * 60)
        await engine.releasePreview()
        await slow?.value
        try check(clean.requestMove() == nil && clean.error == CleanCopy.expired(after: 900) && clean.pendingConfirmation == nil, "a late success is already expired")

        // Rescan: nothing asked before it applies afterwards.
        await clean.scan()?.value
        let beforeRescan = clean.requestPreview()
        try await waitForHeld(engine, 1)
        let rescan = clean.scan()
        try check(!clean.previewLoading && clean.preview == nil, "a rescan drops the request in flight")
        await engine.releasePreview()
        await beforeRescan?.value
        await rescan?.value
        try check(clean.preview == nil && !clean.previewLoading && clean.pendingConfirmation == nil, "a result from before the rescan is ignored")
        let executed = await engine.executed
        try check(executed.isEmpty, "nothing executed")
    }

    /// Cancel and an empty or zero-item review leave no authorization to move.
    private static func closingOrEmptyReviewHoldsNoAuthorization() async throws {
        let (clean, engine, _, cleanup) = make()
        defer { cleanup() }
        await clean.scan()?.value
        await engine.holdPreviews()
        clean.openReview()
        try await waitForHeld(engine, 1)
        clean.closeReview()
        try check(!clean.reviewing && !clean.previewLoading, "Cancel stops waiting for the preview")
        await engine.releasePreview()
        try await Task.sleep(for: .milliseconds(20))
        try check(clean.preview == nil && !clean.previewLoading, "a preview that finishes after Cancel is ignored")

        await engine.releasePreviews()
        clean.openReview()
        while clean.previewLoading { await Task.yield() }
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview") }
        clean.closeReview()
        try check(clean.pendingConfirmation == nil && clean.finishConfirmation(true, previewId: preview.previewId) == nil,
                  "Cancel drops an open confirmation")

        // Zero pending: a folder that holds an unselected review item moves nothing.
        clean.toggle(candidate: "safe-1")
        clean.toggle(candidate: "safe-parent")
        await clean.requestPreview()?.value
        while clean.previewLoading { await Task.yield() }
        try check(clean.preview?.items.isEmpty == true && clean.requestMove() == nil && clean.pendingConfirmation == nil,
                  "a preview with nothing to move cannot be confirmed")
        clean.toggle(candidate: "safe-parent")
        try check(clean.selection.isEmpty && !clean.canReview, "nothing selected cannot be reviewed")
        clean.openReview()
        try check(!clean.reviewing && clean.requestMove() == nil, "an empty selection opens no review")
        let executed = await engine.executed
        try check(executed.isEmpty, "nothing executed")
    }

    /// AC-O1 copy: sizes the scan measured are called apparent bytes; restoring is not regenerating; lower bounds say so.
    private static func reportAndSummaryCopy() throws {
        let mixed = FakeCleanEngine.everyOutcome(stopped: nil)
        let recovery = CleanCopy.resultRecovery(mixed)
        try check(recovery.contains("cannot be put back") && !recovery.contains("Put Back in Finder") && !recovery.contains("drag one out of the Trash")
                  && recovery.contains("new copy") && recovery.contains("until it is emptied") && recovery.contains("not counted as freed"),
                  "recovery copy separates freed space, the Trash (no Put Back for Clean's moves, RM3), regeneration and requested runtimes")
        let none = CleanTests.removal([])
        try check(CleanCopy.resultRecovery(none).hasPrefix("Nothing was deleted") && !CleanCopy.resultRecovery(none).contains("Put Back"),
                  "a run that did nothing does not promise Put Back")
        let missing = CleanCopy.outcome(FfiRemovalOutcome.failed(reason: .trashFailed, detail: "gone", sourceStillPresent: false))
        try check(missing.contains("no longer at its path") && missing.contains("check the Trash"), "a source that vanished stays uncertain")
        try check(CleanCopy.outcome(FfiRemovalOutcome.skipped(reason: .missing, detail: nil)).contains("no longer exists")
                  && CleanCopy.outcome(FfiRemovalOutcome.notAttempted).hasPrefix("Not attempted"), "missing and not-attempted outcomes")
        let preview = FfiPreview(previewId: "x", items: [], excluded: [], bytesSelected: 5_000_000, expiresInSeconds: 900)
        let five = CleanCopy.bytes(5_000_000), joined = five.replacingOccurrences(of: " ", with: "\u{00A0}")
        try check(CleanCopy.previewSummary(preview, lowerBound: true) == "\(CleanCopy.items(0)) · \(five)+ selected"
                  && CleanCopy.previewSummary(preview, lowerBound: false) == "\(CleanCopy.items(0)) · \(five) selected",
                  "the preview total carries a + when it is a lower bound: \(CleanCopy.previewSummary(preview, lowerBound: true))")
        try check(CleanCopy.confirmation(preview, lowerBound: true).title == "Move \(joined)+ to Trash?"
                  && CleanCopy.confirmation(preview).title == "Move \(joined) to Trash?",
                  "the confirmation marks a lower bound the way the hero does: \(CleanCopy.confirmation(preview, lowerBound: true).title)")
    }

    /// The hero's sections use the scan's dedupe: they add up to the totals, report-only stays out, and an item inside a
    /// movable item of another section counts in that item's section. The result hero keeps every outcome.
    private static func heroFigures() async throws {
        let (clean, engine, _, cleanup) = make()
        defer { cleanup() }
        await engine.useCategories([
            category("app", candidates: [candidate("code", size: 300, path: "/c/code"), candidate("old", size: 50, path: "/c/old")]),
            category("electron", candidates: [candidate("code-dup", size: 300, path: "/c/code")]),
            category("downloads", risk: .review, candidates: [candidate("project", risk: .review, size: 1_000, path: "/d/project")],
                     comesBack: .trashOnly),
            category("node", candidates: [candidate("modules", size: 200, path: "/d/project/node_modules")]),
            category("ollama-models", risk: .review, desktop: .reportOnly(reason: .notPerPathTrash),
                     candidates: [candidate("vm", risk: .review, size: 9_000, path: "/v")])])
        await clean.scan()?.value
        let hero = clean.heroFigures
        try check(hero.movableBytes == clean.movableBytes && hero.movableBytes == 1_350, "the hero's whole is the movable total, without report-only")
        try check(hero.selectedBytes == clean.selectedBytes && hero.selectedBytes == 550 && hero.selectedCount == 3,
                  "the hero's selected amount and count are the deduplicated selection")
        try check(hero.sections.map(\.group) == [.rebuilt, .yourFiles] && !hero.isLowerBound, "one part per section with something in it")
        try check(hero.sections.reduce(0) { $0 + $1.movableBytes } == hero.movableBytes
                  && hero.sections.reduce(0) { $0 + $1.selectedBytes } == hero.selectedBytes, "the parts add up to the totals")
        try check(hero.sections.map(\.movableBytes) == [350, 1_000] && hero.sections.map(\.selectedBytes) == [350, 200],
                  "a selected item inside a movable item of another section counts in that item's section")
        try check(hero.sections.allSatisfy { $0.selectedBytes <= $0.movableBytes }, "no part's selection outgrows it")
        clean.toggle(category: "app")
        try check(clean.heroFigures.sections.map(\.selectedBytes) == [300, 200], "a tick changes only the selected parts")
        let unreadable = FfiCleanCandidate(id: "u", path: "/u", sizeBytes: 5, unreadableEntries: 1, risk: .safe, evidence: [])
        try check(HeroFigures.CleanMovable(categories: [category("logs", candidates: [unreadable])], held: []).isLowerBound,
                  "unreadable entries make the movable total a lower bound")
        try check(HeroFigures.CleanMovable(categories: [category("logs", candidates: [unreadable])], held: ["u"]).total == 0,
                  "a held item is not movable")

        let report = FakeCleanEngine.everyOutcome(stopped: .automationDenied)
        let result = HeroFigures.CleanResult(report, frees: true)
        try check(result.outcomes.map(\.outcome) == CleanOutcome.allCases && result.outcomes.map(\.count) == [3, 1, 1, 4, 2, 1]
                  && result.outcomes.map(\.bytes) == [2_400_000, 1_000_000, 1_000_000, 4_000_000, 2_000_000, 1_000_000],
                  "every outcome keeps its count and size; freed, moved and requested are Rust's totals")
        try check(result.leadsWithFreed && result.leadBytes == 2_400_000 && !result.leadIsUpperBound, "a run that removed for good leads with freed")
        var partial = report
        partial.bytesFreedIsUpperBound = true
        try check(HeroFigures.CleanResult(partial, frees: true).leadIsUpperBound, "a prune whose walk after was partial makes freed \"up to\"")
        let moved = HeroFigures.CleanResult(report, frees: false)
        try check(!moved.leadsWithFreed && moved.leadBytes == 1_000_000, "a Trash-only run leads with what it moved")
        try check(result.doneCount == 5 && result.itemCount == 12 && result.notDoneCount == 7, "items not cleaned stay counted")
        let none = HeroFigures.CleanResult(CleanTests.removal([]), frees: false)
        try check(none.outcomes.allSatisfy { $0.count == 0 && $0.bytes == 0 } && none.notDoneCount == 0, "an empty run has empty outcomes")
        try check(result.openingTab == .failed && none.openingTab == nil, "the path list opens on Failed when something failed")
        let skippedOnly = CleanTests.removal([.skipped(reason: .changed, detail: nil)])
        try check(HeroFigures.CleanResult(skippedOnly, frees: false).openingTab == .skipped, "otherwise it opens on the first outcome with items")

        let gb = { (value: Double) in UInt64(value * 1e9) }
        let unit = CleanCopy.byteParts(gb(4.73)).unit
        try check(CleanCopy.sectionShare(selected: gb(3.21), of: gb(4.73)) == "\(CleanCopy.byteParts(gb(3.21)).number) of \(CleanCopy.bytes(gb(4.73)))"
                  && unit == CleanCopy.byteParts(gb(3.21)).unit, "a section's share names the shared unit once")
        try check(CleanCopy.sectionShare(selected: 360_000_000, of: gb(4.73)) == "\(CleanCopy.bytes(360_000_000)) of \(CleanCopy.bytes(gb(4.73)))",
                  "different units are both spelled out")
        try check(CleanCopy.sectionShare(selected: 0, of: gb(3.2)).hasPrefix("none of ")
                  && CleanCopy.sectionShare(selected: gb(3.2), of: gb(3.2)).hasPrefix("all "), "nothing and everything read as words")
        let incomplete = CleanSizeUncertainty(unreadable: true)
        let combined = CleanSizeUncertainty(unreadable: true, upperBound: true)
        let amount = CleanCopy.bytes(5_000_000)
        try check(CleanCopy.sectionShare(selected: 5_000_000, of: 5_000_000,
                                        selectedUncertainty: incomplete, movableUncertainty: incomplete)
                  == "\(amount)+ of \(amount)+",
                  "an equal partial selection must not become an exact all-size label")
        try check(CleanCopy.sectionShare(selected: 5_000_000, of: 10_000_000, movableUncertainty: incomplete)
                  == "\(amount) of \(CleanCopy.bytes(10_000_000))+",
                  "uncertainty outside the selection qualifies only the movable whole")
        try check(CleanCopy.sectionShare(selected: 5_000_000, of: 5_000_000,
                                        selectedUncertainty: combined, movableUncertainty: combined)
                  == "about \(amount) of about \(amount)",
                  "combined section uncertainty claims neither an upper nor a lower bound")
        try check(CleanCopy.ofMovable(10, lowerBound: true) == "of \(CleanCopy.bytes(10))+" && CleanCopy.ofMovable(10, lowerBound: false) == "of \(CleanCopy.bytes(10))",
                  "the movable whole says when it is a lower bound")
        try check(CleanCopy.selectedCaption(0) == "Nothing selected" && CleanCopy.selectedCaption(9) == "9 items selected"
                  && CleanCopy.doneCaption(2, of: 8) == "2 of 8 items" && CleanCopy.notCleaned(6) == "6 not cleaned"
                  && CleanCopy.notMoved(6) == "6 not moved", "hero captions and pills")
        let denied = report, cancelled = CleanTests.removal([.notAttempted], stopped: .cancelled)
        try check(CleanCopy.resultStoppedLine(denied) != CleanCopy.resultStopped(denied)
                  && CleanCopy.resultStoppedLine(denied)?.contains("Finder") == true
                  && CleanCopy.resultStoppedLine(cancelled) == CleanCopy.stopped(.cancelled) && CleanCopy.resultStoppedLine(CleanTests.removal([])) == nil,
                  "a Finder stop is one short line; other stops keep their sentence")
    }

    // MARK: Fixtures

    /// Each state starts from an emptied check domain for the Settings switch (one fixed name, so runs leave no files
    /// behind), removed again by `cleanup`; `defaults` shares one between states, as a relaunch does. A state reads the
    /// switch only when it is made.
    static func make(now: @escaping () -> Date = Date.init, defaults: UserDefaults? = nil) -> (CleanState, FakeCleanEngine, InFlightMarker, () -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-clean-\(UUID().uuidString)")
        let marker = InFlightMarker(directory: directory)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: marker)
        let engine = FakeCleanEngine()
        let domain = "tinysift-clean-check"
        let store = defaults ?? UserDefaults(suiteName: domain)!
        if defaults == nil { store.removePersistentDomain(forName: domain) }
        let clean = CleanState(engine: engine, actions: actions, defaults: store, now: now)
        // RM4: every check run writes its run reports into this temporary folder, never Application Support; no disk is read.
        clean.runRecorder.store = CleanRunReportStore(directory: directory.appendingPathComponent("clean-runs"))
        clean.runRecorder.readFreeSpace = { nil }
        clean.runRecorder.settleDelay = .zero
        return (clean, engine, marker, {
            try? FileManager.default.removeItem(at: directory)
            if defaults == nil { store.removePersistentDomain(forName: domain) }
        })
    }

    /// A run report of `outcomes`, 1 byte each; Rust's totals follow them (shared blocks play no part here).
    nonisolated static func removal(_ outcomes: [FfiRemovalOutcome], stopped: FfiStopReason? = nil,
                                    authenticationCancelled: Bool = false) -> FfiRemovalReport {
        let results = outcomes.enumerated().map { FfiRemovalResult(candidateId: "r\($0)", categoryId: "c", path: "/r\($0)", sizeBytes: 1, outcome: $1) }
        let count = { (outcome: CleanOutcome) in UInt64(outcomes.filter { CleanOutcome($0) == outcome }.count) }
        return FfiRemovalReport(results: results, bytesSelected: UInt64(outcomes.count), bytesFreed: count(.freed), bytesFreedIsUpperBound: false,
                                bytesMovedToTrash: count(.moved), deletedCount: count(.freed), movedCount: count(.moved), failedCount: count(.failed),
                                skippedCount: count(.skipped), notAttemptedCount: count(.notAttempted), stopped: stopped,
                                bytesRequested: count(.requested), authenticationCancelled: authenticationCancelled)
    }

    /// `section` follows Rust's `category_section` unless given: build output by ID, otherwise by how items come back.
    nonisolated static func category(_ id: String, risk: FfiRisk = .safe, desktop: FfiDesktopAction = .moveToTrash,
                         status: FfiCategoryStatus = .found, candidates: [FfiCleanCandidate] = [],
                         comesBack: FfiComesBack? = .appRecreates, section: FfiCleanSection?? = nil,
                         needsAdmin: Bool = false, refused: [FfiRefusedPath] = [], prunes: Bool = false) -> FfiCleanCategory {
        let derived: FfiCleanSection? = ["node-modules", "rust-targets", "build-folders"].contains(id) ? .buildOutput : comesBack.map {
            switch $0 {
            case .rebuild, .redownload, .appRecreates: .rebuilt
            case .trashOnly, .notRecoverable: .yourFiles
            }
        }
        return FfiCleanCategory(id: id, label: id, inclusionReason: "fixture", family: "dev", risk: risk, status: status,
                                desktopAction: desktop, candidates: candidates, totalBytes: candidates.reduce(0) { $0 + $1.sizeBytes },
                                unreadable: [], refused: refused, comesBack: comesBack, section: section ?? derived, needsAdmin: needsAdmin, prunes: prunes)
    }

    nonisolated static func candidate(_ id: String, risk: FfiRisk = .safe, size: UInt64 = 100,
                                      path: String? = nil, evidence: [FfiEvidence] = [], upperBound: Bool = false) -> FfiCleanCandidate {
        FfiCleanCandidate(id: id, path: path ?? "/Users/alice/Library/Caches/\(id)", sizeBytes: size, unreadableEntries: 0, risk: risk,
                          evidence: evidence, sizeIsUpperBound: upperBound)
    }
}
