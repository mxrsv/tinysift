import Foundation
import TinyEngine

/// Scoped scans that accumulate, the queue behind a running operation, and scoped cleaning for the Clean card screens,
/// against the fake engine (SN1, SN2, SN5, SN6, CS1–CS3, CS5, AC3–AC7, AC13).
/// Nothing is removed.
@MainActor enum CleanScopeTests {
    private typealias T = CleanTests
    private typealias C = CleanCatalog

    static func run() async throws {
        try await idListsAreNeverEmptyOrUnknown()
        try await aScanReplacesOnlyItsCategoriesAndKeepsTicks()
        try await stopAndFailureChangeNothing()
        try await aScanOnOneScreenLeavesTheOthersCurrent()
        try await aCompletedScanShowsFailedAndSkippedCategories()
        try await aPressDuringAScanQueuesAndRunsNext()
        try await aPressDuringACleanQueuesAndStopEmptiesTheQueue()
        try await theOldFullScanKeepsItsBehaviour()
        try await theEngineRefusesOnlyWhatARescanReplaced()
        try await aSelectionStaysInItsScope()
        try await overlapsAreCountedOnce()
        try await aRunRecordSurvivesAScanOfAnotherCategory()
        try await aMissingRequestedCategoryFoundNothing()
        try await reportOnlyCategoriesAreNeverSelectable()
        try await preselectionKeepsTheConsentRules()
        try await aReviewReleaseWaitsForYou()
        try await anUnusedRuntimeStartsTickedOnlyWhenOld()
        try await pathsRemovedThroughOneCategoryAreGoneInTheOthers()
        try await anEmptyScanStaysNothingFoundWhenAnotherScreenScans()
        try await figuresAreKeptUntilATickAScanARunOrAPreviewChangesThem()
        try await aScanAlsoAsksForTheCategoriesNestedInsideIt()
        try await filesRecreatedAfterARunAreNotAlreadyRemoved()
        try await aQueuedScanKeepsTheFinishedOperationsFeedback()
        try aScanOfOneCategoryKeepsAnotherOnesTrashTick()
        try await aRescanDropsATickOnAnItemThatNowNeedsMoreCare()
        try await anItemAProcessHoldsIsNotTickedUntilItIsFree()
        print(
            "PASS: 25 CleanScope checks (never-empty and never-unknown ID lists, replace only the scanned, stop and failure change nothing, other screens stay current, failed and skipped, queue behind a scan and a clean, Stop empties it, old full scan, engine merge, scope isolation, overlap counted once, run record, missing ID, report-only, CS1 preselection, a Review agent release waits for you, only an old unused runtime starts ticked, already removed, empty scan, figure cache, nested partners scanned with the outer category, recreated files not already removed, queued scan keeps the run's result and error, a Trash tick survives a scan of another category, a tick on an item that now needs more care is dropped), an item a process holds: unticked and uncounted, again after a second scan, counted but not ticked once free, a hand tick kept, a cleared row stays cleared)"
        )
    }

    // MARK: Fixtures

    /// One category; item IDs are `<id>-<n>` (plus `-g<gen>` after the first generation), paths `/Users/alice/<id>/item` unless given.
    private static func cat(_ id: String, _ paths: [String] = [], size: UInt64 = 100, gen: Int = 1, risk: FfiRisk = .safe, itemRisk: FfiRisk? = nil,
                            desktop: FfiDesktopAction = .moveToTrash, status: FfiCategoryStatus = .found,
                            comesBack: FfiComesBack? = .appRecreates, sensitive: Bool = false, needsAdmin: Bool = false) -> FfiCleanCategory {
        let suffix = gen > 1 ? "-g\(gen)" : ""
        let items = (paths.isEmpty ? ["/Users/alice/\(id)/item"] : paths).enumerated().map { index, path in
            T.candidate("\(id)-\(index)\(suffix)", risk: itemRisk ?? risk, size: size, path: path,
                        evidence: sensitive ? [.sensitive(reason: "key")] : [])
        }
        return T.category(id, risk: risk, desktop: desktop, status: status, candidates: status == .found ? items : [], comesBack: comesBack,
                          needsAdmin: needsAdmin)
    }

    /// The engine's categories in its provider order; `gen` renames the items so a tick has to survive by path.
    private static func universe(gen: Int = 1) -> [FfiCleanCategory] {
        [cat("user-caches", ["/c/a/one", "/c/a/two"], gen: gen), cat("browser-caches", gen: gen),
         cat("quarantine", gen: gen, risk: .review), cat("downloads-old", risk: .review, comesBack: .trashOnly),
         cat("trash", risk: .destructive, desktop: .emptyTrash, comesBack: .notRecoverable),
         cat("cargo", gen: gen), cat("npm", gen: gen), cat("vscode", gen: gen),
         cat("node-modules", risk: .review, itemRisk: .safe, comesBack: .rebuild(command: "npm install")),
         cat("ollama-models", desktop: .reportOnly(reason: .notPerPathTrash)),
         cat("system-simulator-caches", desktop: .reportOnly(reason: .notPerPathTrash))]
    }

    /// `partners` false: a scan names only what was asked for, which is what most checks here are about.
    private static func make(_ categories: [FfiCleanCategory]? = nil, partners: Bool = false) async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        if !partners { clean.overlapPartners = [:] }
        await engine.useCategories(categories ?? universe())
        return (clean, engine, cleanup)
    }

    private static func ids(_ screen: C.Screen) -> Set<String> { Set((C.cards[screen] ?? []).flatMap(\.categoryIDs)) }

    private static func removal(of candidates: [FfiCleanCandidate], in categoryID: String) -> FfiRemovalReport {
        let bytes = candidates.reduce(UInt64(0)) { $0 + $1.sizeBytes }
        let results = candidates.map {
            FfiRemovalResult(candidateId: $0.id, categoryId: categoryID, path: $0.path, sizeBytes: $0.sizeBytes, outcome: .deleted)
        }
        return FfiRemovalReport(results: results, bytesSelected: bytes, bytesFreed: bytes, bytesFreedIsUpperBound: false, bytesMovedToTrash: 0,
                                deletedCount: UInt64(candidates.count), movedCount: 0, failedCount: 0, skippedCount: 0, notAttemptedCount: 0,
                                stopped: nil, bytesRequested: 0, authenticationCancelled: false)
    }

    /// Preview, confirm and run what the current scope has ticked.
    private static func runScope(_ clean: CleanState) async throws {
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "no confirmation for the scope") }
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
    }

    // MARK: Checks

    /// SN1: a list is never empty (core reads that as all), never names an ID no card offers, and keeps the other options.
    private static func idListsAreNeverEmptyOrUnknown() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        try check(clean.scan(categoryIDs: []) == nil, "an empty list is refused")
        try check(clean.scan(categoryIDs: ["user-caches", "no-such-id"]) == nil, "one unknown ID refuses the whole list")
        for id in C.neverOffered { try check(clean.scan(categoryIDs: [id]) == nil, "\(id) is never asked for") }
        try check(clean.scan(screen: .developer, requesting: ["user-caches"]) == nil, "an ID from another screen is refused")
        try check(clean.scan(screen: .developer, requesting: []) == nil, "nothing requested is refused")
        let refused = await engine.requestedIDs
        try check(refused.isEmpty && clean.phase == .idle && clean.scopeLedger == CleanScopeLedger(), "a refusal sends nothing and changes nothing")
        try check(CleanState.scanRequest(screen: .developer, requested: ["npm", "cargo"]) == ["cargo", "npm"],
                  "the request keeps the screen's categories only, in catalogue order, and adds nothing")
        await clean.scan(categoryIDs: ["cargo", "cargo", "npm"])?.value
        var expected = CleanState.options
        expected.categories = ["cargo", "npm"]
        expected.quietWorktrees = true
        expected.measureHeld = true
        expected.webAppProfiles = true
        expected.appContainers = true
        expected.everyPnpmStore = true
        expected.headlessChrome = true
        expected.usedSimulatorRuntimes = true
        expected.npxPackages = true
        let sent = await engine.requestedOptions
        try check(sent == [expected], "the list is deduplicated and every other option is the app's: \(sent)")
        try check(clean.lastScan == nil, "a scan of some categories does not write the machine's last total")
        await clean.scan(categoryIDs: ["app-orphans"])?.value
        await clean.scan()?.value
        let asked = await engine.requestedIDs
        try check(asked == [["cargo", "npm"], ["app-orphans"], []], "Leftovers may be asked for, and the old scan still sends the empty list: \(asked)")
        try check(clean.lastScan != nil, "the all-categories scan still writes the last total")
    }

    /// SN2: a scan replaces exactly the categories it names; every other category keeps its result and its ticks. A tick on a
    /// replaced category stays by path.
    private static func aScanReplacesOnlyItsCategoriesAndKeepsTicks() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan(screen: .cachesLogs, requesting: ["user-caches"])?.value
        try check(clean.selection == ["user-caches-0", "user-caches-1"], "the first scan ticks what rebuilds itself")
        clean.toggle(candidate: "user-caches-1")
        await engine.useCategories(universe(gen: 2))
        await clean.scan(screen: .cachesLogs, requesting: ["quarantine", "browser-caches"])?.value
        var asked = await engine.requestedIDs
        try check(asked.last == ["browser-caches", "quarantine"], "the scan names only what was asked: \(asked)")
        try check(clean.selection == ["user-caches-0", "browser-caches-0-g2"],
                  "the untick stays on the untouched category, the new one starts ticked ahead, Gatekeeper History does not: \(clean.selection.sorted())")
        let before = clean.reading(of: "user-caches")
        guard case .results(let summary) = before, summary.itemCount == 2, summary.bytes == 200 else { throw CheckFailure(message: "user-caches reading \(before)") }
        try check(clean.categories.map(\.id) == ["user-caches", "browser-caches", "quarantine"], "the discovery is the merged set: \(clean.categories.map(\.id))")
        clean.toggle(candidate: "quarantine-0-g2")
        await engine.useCategories(universe(gen: 3))
        await clean.scan(screen: .cachesLogs, requesting: ["font-quicklook-caches", "user-caches"])?.value
        asked = await engine.requestedIDs
        try check(asked.last == ["user-caches", "font-quicklook-caches"], "a rescan names only its categories: \(asked)")
        try check(clean.selection == ["user-caches-0-g3", "browser-caches-0-g2", "quarantine-0-g2"],
                  "a tick the user made on a replaced category is kept by path, the others stay: \(clean.selection.sorted())")
        try check(clean.reading(of: "font-quicklook-caches") == .nothingFound && clean.reading(of: "chat-caches") == .notScanned,
                  "an asked category with no result found nothing; one never asked is not scanned")
    }

    /// SN2, AC3: Stop or a failed scan leaves every category with the result it had, ticks included.
    private static func stopAndFailureChangeNothing() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan(screen: .cachesLogs, requesting: ["user-caches"])?.value
        clean.toggle(candidate: "user-caches-1")
        let kept = clean.selection
        let result = clean.reading(of: "user-caches")
        await engine.holdDiscovery()
        let task = clean.scan(screen: .cachesLogs, requesting: ["browser-caches", "user-caches"])
        try check(clean.reading(of: "user-caches") == .scanning && clean.reading(of: "browser-caches") == .scanning
                  && clean.reading(of: "chat-caches") == .notScanned, "the asked categories read as scanning, the rest as before")
        try check(clean.discovery != nil && clean.selection == kept, "a scan of some categories keeps the results on screen while it runs")
        await engine.failDiscover(with: .Cancelled)
        await engine.releaseDiscovery()
        await task?.value
        try check(clean.scanCancelled && clean.phase == .ready && clean.discovery != nil, "Stop leaves the discovery and a ready state")
        try check(clean.reading(of: "browser-caches") == .notScanned, "the new category is not scanned")
        try check(clean.reading(of: "user-caches") == result && clean.selection == kept, "an earlier result and its ticks are unchanged: \(clean.reading(of: "user-caches"))")
        clean.setScope(ids(.cachesLogs))
        try check(clean.canReview && clean.previewSelection == kept, "and still cleanable")
        await engine.failDiscover(with: .Busy)
        await clean.scan(screen: .developer, requesting: ["cargo"])?.value
        try check(clean.error != nil && !clean.scanCancelled && clean.phase == .ready && clean.reading(of: "cargo") == .notScanned
                  && clean.reading(of: "user-caches") == result && clean.selection == kept, "a failed scan changes nothing either")
    }

    /// AC3, SN2, SN5: a scan on screen A leaves B current, cleanable and ticked; nothing is ever out of date.
    private static func aScanOnOneScreenLeavesTheOthersCurrent() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        let screenA = ids(.cachesLogs), screenB = ids(.developer)
        await clean.scan(screen: .developer, requesting: ["cargo", "npm"])?.value
        clean.setScope(screenB)
        try check(clean.canReview && clean.selection == ["cargo-0", "npm-0"], "B is ready with its ticks")
        let summaryB = CleanCategorySummary(bytes: 100, itemCount: 1, isLowerBound: false)
        await clean.scan(screen: .cachesLogs, requesting: ["user-caches"])?.value
        try check(clean.reading(of: "cargo") == .results(summaryB) && clean.reading(of: "npm") == .results(summaryB), "B still reads as results")
        try check(clean.selection == ["cargo-0", "npm-0", "user-caches-0", "user-caches-1"], "B's ticks stay beside A's: \(clean.selection.sorted())")
        try check(clean.canReview && clean.previewSelection == ["cargo-0", "npm-0"] && clean.figures(in: screenB).available.count == 2,
                  "with B in scope the clean button is on and counts only B")
        clean.toggle(candidate: "cargo-0")
        try check(clean.selection == ["npm-0", "user-caches-0", "user-caches-1"], "B's items can still be ticked")
        clean.toggle(candidate: "cargo-0")
        clean.setScope(screenA)
        try check(clean.canReview && clean.canConfirmPreview, "A is cleanable at the same time")
        try check(clean.categories.allSatisfy { clean.reading(of: $0.id) != .notScanned }, "every scanned category still reads as scanned")
        await engine.useCategories(universe(gen: 2))
        await clean.scan(screen: .developer, requesting: ["cargo"])?.value
        do {
            _ = try await engine.cleanPreview(["cargo-0"], mode: .trash)
            throw CheckFailure(message: "the engine previewed a replaced candidate")
        } catch FfiError.PreviewInvalid(let detail) {
            try check(detail.contains("cargo-0") && detail.hasSuffix("scan again"), "core refuses a replaced category's old ID: \(detail)")
        }
        clean.setScope(screenB)
        try check(clean.previewSelection == ["cargo-0-g2", "npm-0"], "the rescanned item kept its tick by path, npm kept its own: \(clean.previewSelection.sorted())")
    }

    /// SN2, CR4: in a completed scan a category reported skipped or failed reads so, and its earlier result is not kept.
    private static func aCompletedScanShowsFailedAndSkippedCategories() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan(screen: .developer, requesting: ["cargo", "npm", "vscode"])?.value
        await engine.useCategories([cat("cargo", status: .appRunning(app: "Xcode")), cat("npm", status: .failed(detail: "tool failed")), cat("vscode")])
        await clean.scan(screen: .developer, requesting: ["cargo", "npm"])?.value
        try check(clean.reading(of: "cargo") == .skipped(app: "Xcode") && clean.reading(of: "npm") == .failed(reason: "tool failed"),
                  "skipped and failed, not the earlier result: \(clean.reading(of: "cargo")), \(clean.reading(of: "npm"))")
        try check(!clean.selection.contains("cargo-0") && !clean.selection.contains("npm-0") && clean.selection.contains("vscode-0"),
                  "their ticks went with their items, the untouched category kept its own: \(clean.selection.sorted())")
        await engine.useCategories(universe())
        await clean.scan(screen: .developer, requesting: ["cargo"])?.value
        try check(clean.selection.contains("cargo-0"), "a scan again after a skip starts like a first scan: \(clean.selection.sorted())")
    }

    private static func settle(_ clean: CleanState) async {
        while clean.phase == .scanning || clean.phase == .executing { await Task.yield() }
    }

    /// SN6, AC3: one scan at a time; presses during a scan wait, then run together as one scan.
    private static func aPressDuringAScanQueuesAndRunsNext() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan(screen: .cachesLogs, requesting: ["user-caches"])?.value
        await engine.holdDiscovery()
        let running = clean.scan(screen: .cachesLogs, requesting: ["browser-caches"])
        try check(clean.scan(screen: .developer, requesting: ["npm"]) == nil && clean.scan(categoryIDs: ["cargo", "npm"]) == nil
                  && clean.scan(screen: .filesTrash, requesting: ["downloads-old"]) == nil, "a press during a scan starts nothing")
        try check(clean.queuedScanIDs == ["npm", "cargo", "downloads-old"], "and waits: \(clean.queuedScanIDs.sorted())")
        try check(clean.scan() == nil && clean.queuedScanIDs.count == 3, "the old full scan is refused while busy, never queued")
        try check(clean.scan(categoryIDs: ["no-such-id"]) == nil && clean.queuedScanIDs.count == 3, "an unknown ID is not queued")
        try check(clean.reading(of: "cargo") == .notScanned, "a queued category has not been scanned")
        await engine.releaseDiscovery()
        await running?.value
        await settle(clean)
        let asked = await engine.requestedIDs
        try check(asked == [["user-caches"], ["browser-caches"], ["cargo", "npm", "downloads-old"]], "everything queued ran as one scan: \(asked)")
        try check(clean.queuedScanIDs.isEmpty && clean.phase == .ready, "the queue is empty afterwards")
        try check(["user-caches", "browser-caches", "cargo", "npm", "downloads-old"].allSatisfy { if case .results = clean.reading(of: $0) { true } else { false } },
                  "all five have results")
    }

    /// SN6: a Scan pressed during a clean waits for it; Stop empties the queue.
    private static func aPressDuringACleanQueuesAndStopEmptiesTheQueue() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan(screen: .cachesLogs, requesting: ["user-caches"])?.value
        clean.setScope(ids(.cachesLogs))
        await engine.answerRemoval(with: removal(of: [clean.selectedCandidates[0]], in: "user-caches"))
        await engine.holdRemoval()
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "no confirmation") }
        let run = clean.finishConfirmation(true, previewId: preview.previewId)
        try check(clean.phase == .executing && clean.scan(screen: .developer, requesting: ["cargo"]) == nil && clean.queuedScanIDs == ["cargo"],
                  "a press during a clean waits")
        await engine.releaseRemoval()
        await run?.value
        await settle(clean)
        var asked = await engine.requestedIDs
        try check(asked == [["user-caches"], ["cargo"]] && clean.queuedScanIDs.isEmpty && clean.reading(of: "cargo") != .notScanned,
                  "and runs when the clean ends: \(asked)")
        try check(clean.rowOutcome(for: "user-caches") != nil, "the clean's record of the other category stays")
        await engine.holdDiscovery()
        let stopped = clean.scan(screen: .developer, requesting: ["npm"])
        clean.scan(screen: .filesTrash, requesting: ["trash"])
        try check(clean.queuedScanIDs == ["trash"], "one waits behind the scan")
        clean.cancel()
        try check(clean.queuedScanIDs.isEmpty, "Stop empties the queue")
        await engine.failDiscover(with: .Cancelled)
        await engine.releaseDiscovery()
        await stopped?.value
        await settle(clean)
        asked = await engine.requestedIDs
        try check(asked.count == 3 && clean.phase == .ready && clean.reading(of: "npm") == .notScanned, "and nothing runs after it: \(asked)")
    }

    /// AC13: the old Clean screen's scan sends an empty list, replaces everything and, stopped, leaves nothing, as before.
    private static func theOldFullScanKeepsItsBehaviour() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan(screen: .developer, requesting: ["cargo"])?.value
        await clean.scan()?.value
        let asked = await engine.requestedIDs
        try check(asked.last == [] && clean.categories.count == 11 && clean.selection == CleanState.preselected(FfiDiscovery(discoveryId: "d1", categories: clean.categories), mode: clean.deleteMode)
                      .subtracting(clean.protection.heldIDs), "a full scan replaces everything and starts from the old preselection")
        await engine.holdDiscovery()
        let task = clean.scan()
        try check(clean.discovery == nil && clean.selection.isEmpty && clean.phase == .scanning, "it drops the discovery first")
        await engine.failDiscover(with: .Cancelled)
        await engine.releaseDiscovery()
        await task?.value
        try check(clean.discovery == nil && clean.phase == .idle && clean.scanCancelled, "and stopped it leaves nothing")
    }

    /// CO1, CO2, CO5 in the fake: a rescan retires only its categories' items; a preview of untouched categories survives it.
    private static func theEngineRefusesOnlyWhatARescanReplaced() async throws {
        let (_, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(universe())
        let relay = ProgressRelay { _ in }
        let options = { (ids: [String]) -> FfiCleanOptions in
            var options = CleanState.options
            options.categories = ids
            return options
        }
        _ = try await engine.cleanDiscover(options(["cargo", "npm"]), token: CancellationToken(), progress: relay)
        let merged = try await engine.cleanDiscover(options(["vscode"]), token: CancellationToken(), progress: relay)
        try check(merged.categories.map(\.id) == ["cargo", "npm", "vscode"], "a scan returns the merged set: \(merged.categories.map(\.id))")
        let preview = try await engine.cleanPreview(["cargo-0"], mode: .trash)
        await engine.useCategories(universe(gen: 2))
        _ = try await engine.cleanDiscover(options(["npm"]), token: CancellationToken(), progress: relay)
        _ = try await engine.cleanRemove(preview.previewId, token: CancellationToken(), progress: relay)
        _ = try await engine.cleanDiscover(options(["cargo"]), token: CancellationToken(), progress: relay)
        do {
            _ = try await engine.cleanRemove(preview.previewId, token: CancellationToken(), progress: relay)
            throw CheckFailure(message: "a preview of a rescanned category ran")
        } catch FfiError.PreviewInvalid {}
        let all = try await engine.cleanDiscover(options([]), token: CancellationToken(), progress: relay)
        try check(all.categories.count == 11, "an empty list is all and replaces all: \(all.categories.count)")
    }

    /// AC4, CS2: a group's clean button previews, counts and runs only that group's ticks.
    private static func aSelectionStaysInItsScope() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scanAll(screen: .developer)?.value
        try check(clean.selection == ["cargo-0", "npm-0", "vscode-0", "node-modules-0"],
                  "the start selection: packages, editors and the idle project folder (SL6): \(clean.selection)")
        // The rest is about scopes: leave the project folder out, as before Smart Clean selected idle projects.
        clean.setTicks(in: ["node-modules"], to: [])
        let packages: Set<String> = ["cargo", "npm", "pnpm", "yarn", "uv", "go-cache", "gradle-maven"]
        clean.setScope(packages)
        try check(clean.selectedCandidates.map(\.id) == ["cargo-0", "npm-0"] && clean.scopeFigures.selected.count == 2, "only the group's ticks count")
        try check(clean.figures(in: ["vscode"]).selected.count == 1, "another group still reads its own ticks")
        await clean.requestPreview()?.value
        var requests = await engine.previewRequests
        try check(requests == [["cargo-0", "npm-0"]], "the preview names only the group's items: \(requests)")
        await engine.answerRemoval(with: removal(of: clean.selectedCandidates, in: "cargo"))
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "confirmation") }
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        try check(Set(preview.items.map(\.candidateId)) == ["cargo-0", "npm-0"] && clean.selection == ["vscode-0"],
                  "the run took the group's items and left the editors' tick alone: \(clean.selection)")
        clean.setScope(["vscode"])
        try check(clean.previewSelection == ["vscode-0"] && clean.canReview, "the editors' clean button still has its tick")
        await clean.requestPreview()?.value
        requests = await engine.previewRequests
        try check(requests.last == ["vscode-0"], "and previews only that")
        clean.setScope(["cargo"])
        try check(!clean.canReview && clean.preview == nil, "one category scope shows no one else's tick and drops the old preview")
        clean.setScope(nil)
        try check(clean.selectedCandidates.map(\.id) == ["vscode-0"], "no scope is the old whole-discovery behaviour")
    }

    /// AC5, CS3: a path counted by two categories, or inside another selected path, counts once and is marked.
    private static func overlapsAreCountedOnce() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await engine.useCategories([
            cat("cargo", ["/h/dev/shared"], size: 1000), cat("pnpm", ["/h/dev/shared"], size: 1000), cat("npm", ["/h/dev/shared/pkg"], size: 400),
            cat("yarn", ["/h/dev/other"], size: 50), cat("gradle-maven", status: .appRunning(app: "Gradle"))])
        await clean.scanAll(screen: .developer)?.value
        let packages: Set<String> = ["cargo", "pnpm", "npm", "yarn"]
        let figures = clean.figures(in: packages)
        try check(figures.selected.count == 2 && figures.selected.bytes == 1050 && figures.selected.lostOverlap && figures.selected.mark == .exact,
                  "duplicate and nested paths count once, with no mark (HC30): \(figures.selected)")
        try check(figures.available == figures.selected, "the whole is deduplicated the same way")
        clean.setScope(packages)
        try check(clean.selectedBytes == 1050 && clean.effectiveSelection.count == 2, "the button's figure agrees")
        let apart = clean.figures(in: ["yarn"])
        try check(apart.selected == CleanScopeTotals(count: 1, bytes: 50), "no overlap: no mark, and rows never add up shared paths")
        let prune = T.category("uv", risk: .review, candidates: [T.candidate("uv-cache", risk: .review, size: 700, path: "/u/.cache/uv")], comesBack: .redownload, prunes: true)
        await engine.useCategories([cat("yarn", ["/h/dev/other"], size: 50), prune])
        await clean.scan(screen: .developer, requesting: ["yarn", "uv"])?.value
        let pruned = clean.figures(in: ["yarn", "uv"]).selected
        try check(pruned.bytes == 50 && pruned.pruneBytes == 700 && pruned.count == 2, "a pruned cache is counted apart, not as freed: \(pruned)")
        await engine.useCategories([
            cat("cargo", ["/h/dev/shared"], size: 1000), cat("pnpm", ["/h/dev/shared"], size: 1000), cat("npm", ["/h/dev/shared/pkg"], size: 400),
            cat("yarn", ["/h/dev/other"], size: 50), cat("gradle-maven", status: .appRunning(app: "Gradle"))])
        await clean.scanAll(screen: .developer)?.value
        clean.setScope(packages)
        let withBrowser = clean.figures(in: packages.union(["gradle-maven"]))
        try check(withBrowser.selected.isFloor && withBrowser.selected.mark == .atLeast && withBrowser.selected.bytes == 1050,
                  "an app's folders left out make the figure a floor: \(withBrowser.selected)")
    }

    /// CS5, SN2: what a run cleaned stays cleaned through a scan of other categories; a rescan of its own category starts over.
    private static func aRunRecordSurvivesAScanOfAnotherCategory() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan(screen: .cachesLogs, requesting: ["user-caches"])?.value
        clean.setScope(ids(.cachesLogs))
        await engine.answerRemoval(with: removal(of: [clean.selectedCandidates[0]], in: "user-caches"))
        try await runScope(clean)
        let left = CleanCategorySummary(bytes: 100, itemCount: 1, isLowerBound: false)
        try check(clean.reading(of: "user-caches") == .results(left), "after the run the reading counts what is left: \(clean.reading(of: "user-caches"))")
        await clean.scan(screen: .developer, requesting: ["cargo"])?.value
        try check(clean.reading(of: "user-caches") == .results(left) && clean.cleanedIDs == ["user-caches-0"] && clean.rowOutcome(for: "user-caches") != nil,
                  "a scan of another category keeps the cleaned item gone: \(clean.reading(of: "user-caches"))")
        await clean.scan(screen: .cachesLogs, requesting: ["user-caches"])?.value
        try check(clean.cleanedIDs.isEmpty && clean.rowOutcome(for: "user-caches") == nil
                  && clean.reading(of: "user-caches") == .results(CleanCategorySummary(bytes: 200, itemCount: 2, isLowerBound: false)),
                  "its own rescan replaces the record: \(clean.reading(of: "user-caches"))")
    }

    /// T0: core skips a provider that is absent; a requested ID that comes back missing was scanned and found nothing.
    private static func aMissingRequestedCategoryFoundNothing() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan(screen: .developer, requesting: ["cargo", "go-cache"])?.value
        let asked = await engine.requestedIDs
        try check(asked == [["cargo", "go-cache"]] && clean.categories.map(\.id) == ["cargo"], "go-cache was asked for and not returned")
        try check(clean.reading(of: "go-cache") == .nothingFound && clean.reading(of: "yarn") == .notScanned, "nothing found, not never scanned")
        await clean.scan(screen: .developer, requesting: ["npm"])?.value
        let again = await engine.requestedIDs
        try check(again.last == ["npm"] && clean.categories.map(\.id) == ["cargo", "npm"], "the next scan names only its own: \(again)")
        try check(clean.reading(of: "go-cache") == .nothingFound, "and go-cache is still scanned, with nothing found")
    }

    /// AC6, SC3: a report-only category has a size and Reveal, and no way to be ticked, previewed or run.
    private static func reportOnlyCategoriesAreNeverSelectable() async throws {
        let disguised = ["system-simulator-caches", "app-orphans"].map { cat($0) }
        for (name, categories) in [("engine report-only", Array(universe().suffix(2))), ("a mistaken Move to Trash", disguised)] {
            let (clean, _, cleanup) = await make(categories + [cat("cargo")])
            defer { cleanup() }
            await clean.scan(screen: .developer, requesting: ["ollama-models", "system-simulator-caches", "cargo"])?.value
            await clean.scan(categoryIDs: ["app-orphans", "ollama-models", "system-simulator-caches", "cargo"])?.value
            let reportOnly = ["ollama-models", "system-simulator-caches", "app-orphans"]
            try check(clean.selection == ["cargo-0"], "\(name): none is ticked ahead: \(clean.selection)")
            clean.toggle(category: "ollama-models")
            clean.toggle(candidate: "ollama-models-0")
            clean.toggle(candidate: "system-simulator-caches-0")
            clean.toggle(candidate: "app-orphans-0")
            try check(clean.selection == ["cargo-0"], "\(name): after a scan of IDs and with no scope set, no click takes them: \(clean.selection)")
            clean.setScope(ids(.developer).union(["app-orphans"]))
            clean.toggle(category: "ollama-models")
            clean.toggle(candidate: "ollama-models-0")
            clean.setScope(Set(reportOnly))
            try check(clean.selection == ["cargo-0"] && clean.previewSelection.isEmpty && !clean.canReview && clean.requestPreview() == nil,
                      "\(name): no click, scope or preview takes them")
            try check(clean.figures(in: Set(reportOnly)).available.count == 0, "\(name): they are not in the clean figures")
            let readings = reportOnly.filter { id in categories.contains { $0.id == id } }.map { clean.reading(of: $0) }
            try check(readings.count >= 2 && readings.allSatisfy { if case .reportOnly = $0 { true } else { false } }, "\(name): they read as report only: \(readings)")
        }
    }

    /// Owner, 2026-11-30: `agent-releases` is ticked ahead, but only its Safe items; a Review one (Claude Code's `*.backup.*`) waits for the
    /// user, at a Smart Clean scan and by the old full scan's rule. Every other Rebuilt category keeps OC23: its Review items start ticked.
    private static func aReviewReleaseWaitsForYou() async throws {
        let releases = T.category("agent-releases", risk: .review, candidates: [
            T.candidate("rel-new", risk: .safe, path: "/h/.local/share/claude/versions/2.1.329"),
            T.candidate("rel-backup", risk: .review, path: "/h/.local/share/claude/versions/2.0.75.backup.1766426061077")], comesBack: .redownload)
        let (clean, _, cleanup) = await make([releases, cat("user-caches", ["/h/Library/Caches/com.example.App"], risk: .review)])
        defer { cleanup() }
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(clean.selection.contains("rel-new") && !clean.selection.contains("rel-backup"),
                  "a Safe release starts ticked, a Review one waits: \(clean.selection.sorted())")
        try check(clean.selection.contains("user-caches-0"), "OC23 everywhere else: a Review cache still starts ticked")
        let old = CleanState.preselected(FfiDiscovery(discoveryId: "d", categories: clean.categories), mode: clean.deleteMode)
        try check(!old.contains("rel-backup") && old.contains("rel-new"), "the old full scan's rule leaves it too")
    }

    /// BP6: core lists only simulator runtimes no simulator used, Safe when installed
    /// more than 90 days ago, Review when newer or when a device set could not be read. A scan ticks the Safe ones only; with the
    /// Settings switch on (`.trash`) none, since a runtime has no Trash route.
    private static func anUnusedRuntimeStartsTickedOnlyWhenOld() async throws {
        let runtimes = T.category("simulator-runtimes", risk: .review, desktop: .requestRemoval, candidates: [
            T.candidate("rt-old", risk: .safe, size: 7_000_000_000, path: "<simulator-runtime:OLD>"),
            T.candidate("rt-new", risk: .review, size: 8_000_000_000, path: "<simulator-runtime:NEW>")], comesBack: .redownload)
        let (clean, _, cleanup) = await make([runtimes, cat("user-caches")])
        defer { cleanup() }
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(clean.selection.contains("rt-old") && !clean.selection.contains("rt-new"),
                  "an old unused runtime starts ticked, a recent one waits: \(clean.selection.sorted())")
        let discovery = FfiDiscovery(discoveryId: "d", categories: clean.categories)
        let old = CleanState.preselected(discovery, mode: .permanent)
        try check(old.contains("rt-old") && !old.contains("rt-new"), "the old full scan's rule agrees")
        try check(CleanState.preselected(discovery, mode: .trash).isDisjoint(with: ["rt-old", "rt-new"]),
                  "with the switch on, no runtime starts ticked")
        let round = clean.roundButton(screens: [.developer])
        try check(round.candidateIDs == ["rt-old"] && round.totals.bytes == 7_000_000_000,
                  "the round button counts the old runtime only: \(round.candidateIDs.sorted()) \(round.totals.bytes)")
        let (trashMode, _, cleanupTrash) = await make([runtimes, cat("user-caches")])
        defer { cleanupTrash() }
        trashMode.setTrashesRebuilt(true)
        await trashMode.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(trashMode.selection.isDisjoint(with: ["rt-old", "rt-new"]) && trashMode.selection.contains("user-caches-0"),
                  "a Smart Clean scan with the switch on ticks no runtime: \(trashMode.selection.sorted())")
    }

    /// CS1 as amended by SL6, AC7: only the start set (ticked ahead plus idle build output), and only where the existing consent rules allow it.
    private static func preselectionKeepsTheConsentRules() async throws {
        let (clean, engine, cleanup) = await make([
            cat("cargo"), cat("npm", ["/h/.npm/_cacache"]), cat("pnpm", sensitive: true), cat("yarn"),
            cat("xcode-derived", desktop: .deleteAsAdministrator, needsAdmin: true), cat("xcode-archives"),
            cat("node-modules", risk: .review, itemRisk: .safe, comesBack: .rebuild(command: "npm install")),
            cat("huggingface"), cat("uv", risk: .review)])
        defer { cleanup() }
        await engine.configure { $0.addRule("/h/.npm/_cacache") }
        let others = await engine.currentCategories()
        await engine.useCategories(others + [cat("go-cache", ["/p"]), cat("android-sdk", ["/p/m"], risk: .review)])
        await clean.scanAll(screen: .developer)?.value
        try check(!clean.selection.contains("go-cache-0") && !clean.selection.contains("android-sdk-0"),
                  "a path above an unticked Review item of a category that is not ticked ahead is not ticked either: \(clean.selection.sorted())")
        await engine.useCategories(others)
        await clean.scanAll(screen: .developer)?.value
        let old = CleanState.preselected(FfiDiscovery(discoveryId: "d1", categories: clean.categories), mode: clean.deleteMode)
        try check(old.contains("node-modules-0") && old.contains("xcode-archives-0"), "the old rule ticks more")
        try check(!old.contains("huggingface-0"), "AM4: not a model, even by the old rule")
        try check(clean.selection == ["cargo-0", "yarn-0", "uv-0", "node-modules-0"],
                  "ticked ahead plus idle project folders (SL6): not archives or models, not a kept path, a private-looking item or administrator-owned: \(clean.selection.sorted())")
        try check(clean.selection.isSubset(of: old.subtracting(clean.protection.heldIDs)), "never more than the existing rule")
        await engine.configure { $0.unavailable = "unreadable" }
        await clean.scanAll(screen: .developer)?.value
        try check(clean.selection.isEmpty, "without a reading of the saved rules nothing starts ticked")
        await engine.configure { $0.unavailable = nil }
        await clean.scan(screen: .cachesLogs, requesting: ["quarantine"])?.value
        try check(clean.selection.isEmpty, "a category missing from this Mac ticks nothing")
        await engine.useCategories(universe())
        await clean.scan(screen: .cachesLogs, requesting: ["quarantine", "user-caches"])?.value
        await clean.scan(screen: .filesTrash, requesting: ["downloads-old", "trash"])?.value
        try check(clean.selection == ["user-caches-0", "user-caches-1"] && clean.reading(of: "quarantine") == .results(CleanCategorySummary(bytes: 100, itemCount: 1, isLowerBound: false)),
                  "Files & Trash starts unticked, the Trash row included, Review risk is never ticked ahead, and the other screen keeps its ticks: \(clean.selection.sorted())")
        await clean.scan(screen: .cachesLogs, requesting: ["quarantine", "user-caches"])?.value
        try check(clean.selection == ["user-caches-0", "user-caches-1"], "Gatekeeper History starts unticked: \(clean.selection.sorted())")
    }

    /// CS5: a path removed through one category is gone in the others, derived from paths.
    private static func pathsRemovedThroughOneCategoryAreGoneInTheOthers() async throws {
        func item(_ id: String, _ path: String) -> FfiCleanCandidate { T.candidate(id, path: path) }
        let items = [item("a", "/x/y"), item("b", "/x/y"), item("c", "/x/y/z"), item("d", "/x/other"), item("e", "/x/yy")]
        try check(CleanState.alreadyRemoved(in: items, done: ["a"], fates: ["a": .deleted]) == ["b", "c"],
                  "the same path and anything below it, by whole components")
        try check(CleanState.alreadyRemoved(in: items, done: ["a"], fates: ["a": .deleted, "b": .notCleaned(reason: "changed")]) == ["c"],
                  "an item with a result of its own keeps it")
        let (clean, engine, cleanup) = await make([cat("cargo", ["/h/dev/shared"]), cat("pnpm", ["/h/dev/shared"]), cat("npm", ["/h/dev/shared/pkg"]),
                                                    cat("yarn", ["/h/dev/other"])])
        defer { cleanup() }
        await engine.omitCovers(true)
        await clean.scanAll(screen: .developer)?.value
        clean.setScope(ids(.developer))
        await engine.answerRemoval(with: removal(of: clean.categories.filter { $0.id == "cargo" }.flatMap(\.candidates), in: "cargo"))
        try await runScope(clean)
        let outcomes = clean.itemOutcomes()
        try check(outcomes["cargo-0"] == .deleted && outcomes["pnpm-0"] == .alreadyRemoved && outcomes["npm-0"] == .alreadyRemoved && outcomes["yarn-0"] == nil,
                  "the other categories' items at or below the removed path read as already removed: \(outcomes)")
        try check(clean.goneIDs == ["cargo-0", "pnpm-0", "npm-0"] && clean.figures(in: ids(.developer)).available.bytes == 100,
                  "they leave the figures, which keep only the folder nobody touched")
        clean.toggle(candidate: "pnpm-0")
        try check(clean.previewSelection.isEmpty, "and an item already gone cannot be run again")
    }

    /// A category that was scanned and held nothing stays "nothing found" through other scans, on the state and on the card screen.
    private static func anEmptyScanStaysNothingFoundWhenAnotherScreenScans() async throws {
        let (clean, _, cleanup) = await make()
        defer { cleanup() }
        await clean.scan(screen: .developer, requesting: ["cargo", "go-cache"])?.value
        try check(clean.reading(of: "go-cache") == .nothingFound, "the engine returned no go-cache: scanned, nothing found")
        await clean.scan(screen: .cachesLogs, requesting: ["user-caches"])?.value
        guard case .results = clean.reading(of: "cargo") else { throw CheckFailure(message: "cargo had items: \(clean.reading(of: "cargo"))") }
        try check(clean.reading(of: "go-cache") == .nothingFound, "an empty scan stays nothing found: \(clean.reading(of: "go-cache"))")
        try check(CleanCardsAdapter(clean: clean, screen: .developer).reading(of: "go-cache") == .nothingFound, "and so does the card screen")
    }

    /// `figures(in:)` is worked out once per state: the same answer is read back, and a tick, a preview, a run and a scan each make
    /// the next answer new.
    private static func figuresAreKeptUntilATickAScanARunOrAPreviewChangesThem() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan(screen: .developer, requesting: ["cargo", "npm", "node-modules"])?.value
        // SL6 starts the idle project ticked; this check ticks it itself.
        clean.setTicks(in: ["node-modules"], to: [])
        let screen = ids(.developer), packages: Set<String> = ["cargo", "npm"]
        clean.setScope(screen)
        let first = clean.figures(in: screen)
        let worked = clean.scopeCache.computed
        try check(first.available.count == 3 && first.selected.count == 2, "cargo and npm start ticked: \(first)")
        try check(clean.figures(in: screen) == first && clean.scopeCache.computed == worked, "asked again, it is read back, not worked out")
        _ = clean.figures(in: packages)
        _ = clean.figures(in: packages)
        try check(clean.scopeCache.computed == worked + 1, "another set is worked out once")
        clean.toggle(candidate: "node-modules-0")
        let ticked = clean.figures(in: screen)
        try check(ticked.selected.count == 3 && clean.scopeCache.computed == worked + 2, "a tick makes the next answer new: \(ticked.selected)")
        await clean.requestPreview()?.value
        let before = clean.scopeCache.computed
        _ = clean.figures(in: screen)
        try check(clean.scopeCache.computed == before + 1, "a preview arriving (with its exclusions) makes it new too")
        let removed = clean.selectedCandidates.filter { $0.id != "node-modules-0" }
        await engine.answerRemoval(with: removal(of: removed, in: "cargo"))
        try await runScope(clean)
        let after = clean.figures(in: screen)
        try check(after.available.count == 1 && after.selected.count == 0, "after a run the cleaned items are gone from both: \(after)")
        await clean.scan(screen: .developer, requesting: ["cargo"])?.value
        clean.setScope(screen)
        let rescanned = clean.figures(in: screen)
        try check(rescanned.available.count == 2, "a scan starts from the new discovery, not the cache; npm's cleaned item stays gone: \(rescanned)")
    }

    /// CS2, FFI consent: a scan of a category whose folders hold others' (user-caches lists Spotify's folder) also scans them while they have no
    /// result, so a path covering an unselected Review item is seen and left out; once they have a result it asks for the one category.
    private static func aScanAlsoAsksForTheCategoriesNestedInsideIt() async throws {
        let (clean, engine, cleanup) = await make([
            cat("user-caches", ["/c/a/com.spotify.client", "/c/a/other"]), cat("streaming-caches", ["/c/a/com.spotify.client"], risk: .review),
            cat("browser-caches"), cat("user-logs", ["/c/l/DiagnosticReports"]), cat("crash-reports", ["/c/l/DiagnosticReports/one.ips"])], partners: true)
        defer { cleanup() }
        try check(CleanState.withOverlapPartners(["cargo"], covered: []) == ["cargo"] && CleanState.withOverlapPartners([], covered: []).isEmpty,
                  "a category without partners, and the all-categories scan, are sent as they are")
        try check(CleanState.withOverlapPartners(["user-logs"], covered: ["jetbrains"]) == ["user-logs", "crash-reports"],
                  "a partner that already has a result is not asked for again")
        await engine.holdDiscovery()
        let running = clean.scan(screen: .filesTrash, requesting: ["trash"])
        try check(clean.scan(screen: .cachesLogs, requesting: ["user-logs"]) == nil && clean.queuedScanIDs == ["user-logs"], "a press during a scan waits as asked")
        await engine.releaseDiscovery()
        await running?.value
        await settle(clean)
        var asked = await engine.requestedIDs
        try check(asked.last == ["user-logs", "crash-reports", "jetbrains"], "the queue's partners are added when it starts, not when it waits: \(asked)")
        await clean.scan(screen: .cachesLogs, requesting: ["user-logs"])?.value
        asked = await engine.requestedIDs
        try check(asked.last == ["user-logs"], "and are not asked for again once they have a result: \(asked.last ?? [])")
        await clean.scan(screen: .cachesLogs, requesting: ["user-caches"])?.value
        asked = await engine.requestedIDs
        try check(asked.last == ["user-caches", "browser-caches", "chat-caches", "streaming-caches", "yarn", "go-cache"],
                  "user-caches comes with the categories inside ~/Library/Caches that have no result yet, in catalogue order: \(asked.last ?? [])")
        let removal = clean.ownClean(in: ["user-caches"])
        try check(!removal.candidateIDs.contains("user-caches-0") && removal.candidateIDs.contains("user-caches-1"),
                  "its Clean leaves out the folder that covers an unselected Review item of streaming-caches: \(removal.candidateIDs.sorted())")
    }

    /// CS5: a rescan after a run finds files recreated at a path the run removed; they are new items with results of their own, not
    /// "Already removed", while the items that really went with the removed folder stay gone.
    private static func filesRecreatedAfterARunAreNotAlreadyRemoved() async throws {
        let (clean, engine, cleanup) = await make([
            cat("user-logs", ["/h/Logs/JetBrains"]), cat("jetbrains", ["/h/Logs/JetBrains/idea.log"]), cat("go-cache", ["/h/Caches/go-build"])])
        defer { cleanup() }
        await engine.omitCovers(true)
        await clean.scan(screen: .cachesLogs, requesting: ["user-logs"])?.value
        await clean.scan(screen: .developer, requesting: ["jetbrains", "go-cache"])?.value
        clean.setScope(ids(.cachesLogs).union(ids(.developer)))
        await engine.answerRemoval(with: removal(of: clean.categories.filter { $0.id == "user-logs" }.flatMap(\.candidates), in: "user-logs"))
        try await runScope(clean)
        try check(clean.itemOutcomes()["jetbrains-0"] == .alreadyRemoved, "the log inside the removed folder is already removed: \(clean.itemOutcomes())")
        await engine.useCategories([cat("user-logs", ["/h/Logs/JetBrains"], gen: 2), cat("jetbrains", ["/h/Logs/JetBrains/new.log"], gen: 2),
                                    cat("go-cache", ["/h/Caches/go-build"], gen: 2)])
        await clean.scan(screen: .developer, requesting: ["jetbrains"])?.value
        let outcomes = clean.itemOutcomes()
        try check(outcomes["jetbrains-0-g2"] == nil && outcomes["jetbrains-0"] == nil && outcomes["user-logs-0"] == .deleted,
                  "a rescan of the nested category finds a new file, which the run never saw: \(outcomes)")
        let adapter = CleanCardsAdapter(clean: clean, screen: .developer)
        let editors = adapter.content(basis: clean.headroomBasis, disk: nil).rows.first { $0.id == "ed" }
        try check(editors?.state == .results && editors?.badge == nil && editors?.canClean == true && editors?.bytes == 100,
                  "its row has a Clean and its figure: \(String(describing: editors))")
        await clean.scan(screen: .developer, requesting: ["go-cache"])?.value
        try check(clean.itemOutcomes()["jetbrains-0-g2"] == nil, "and another scan changes nothing about it")
    }

    /// CS5, SN6: the scan a queued press starts the moment a clean ends keeps that clean's result line and error until the person or the
    /// Leftovers screen has read them; only the new scan's own error replaces them.
    private static func aQueuedScanKeepsTheFinishedOperationsFeedback() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan(screen: .developer, requesting: ["cargo", "npm"])?.value
        clean.setScope(ids(.developer))
        func start() async throws -> Task<Void, Never> {
            await engine.holdRemoval()
            await clean.requestPreview()?.value
            guard let preview = clean.preview, clean.requestMove() != nil, let run = clean.finishConfirmation(true, previewId: preview.previewId) else {
                throw CheckFailure(message: "no confirmation")
            }
            return run
        }
        await engine.answerRemoval(with: removal(of: [clean.selectedCandidates[0]], in: "cargo"))
        var run = try await start()
        _ = clean.scan(screen: .developer, requesting: ["vscode"])
        await engine.holdDiscovery()
        await engine.releaseRemoval()
        await run.value
        try check(clean.phase == .scanning && clean.report != nil && clean.showsResult && clean.runSummary != nil,
                  "the queued scan is running and the clean's result line is still there: \(clean.phase)")
        await engine.releaseDiscovery()
        await settle(clean)
        try check(clean.report != nil && clean.showsResult, "and after the scan: it stays until the selection or a new press changes it")
        await clean.scan(screen: .developer, requesting: ["npm"])?.value
        try check(clean.report == nil && !clean.showsResult, "a scan the person starts does clear it")
        clean.toggle(candidate: "npm-0")
        await engine.failExecute(with: .Busy)
        run = try await start()
        _ = clean.scan(screen: .developer, requesting: ["vscode"])
        await engine.holdDiscovery()
        await engine.releaseRemoval()
        await run.value
        let failure = clean.error
        try check(clean.phase == .scanning && failure != nil && failure?.needsRescan == true, "a failed clean's error is still shown while the queued scan runs: \(String(describing: failure))")
        await engine.failDiscover(with: .Cancelled)
        await engine.releaseDiscovery()
        await settle(clean)
        try check(clean.error != nil && clean.error != failure && clean.scanCancelled, "the new scan's own error replaces it: \(String(describing: clean.error))")
    }

    /// The Trash tick is dropped only when the Trash itself is rescanned (its contents may have changed); a scan of Leftovers keeps it.
    private static func aScanOfOneCategoryKeepsAnotherOnesTrashTick() throws {
        let found = FfiDiscovery(discoveryId: "d1", categories: universe())
        let ticked = { (id: String) in
            Dictionary(uniqueKeysWithValues: found.categories.filter { $0.id == id }.flatMap(\.candidates).map { ($0.path, $0) })
        }
        let carried = ["trash": ticked("trash"), "cargo": ticked("cargo")]
        let other = CleanState.scopedStart(found, mode: .trash, carried: carried, scanned: [CleanState.appOrphansID])
        try check(other.contains("trash-0") && other.contains("cargo-0"), "a scan of Leftovers keeps the Trash tick: \(other.sorted())")
        let same = CleanState.scopedStart(found, mode: .trash, carried: carried, scanned: ["trash"])
        try check(!same.contains("trash-0") && same.contains("cargo-0"), "a scan of the Trash drops its own tick only: \(same.sorted())")
    }

    /// SC1: an idle project's build output that the first scan ticked is not ticked again once a rescan finds the project in use;
    /// the other project's tick, on an item that needs no more care than before, stays.
    private static func aRescanDropsATickOnAnItemThatNowNeedsMoreCare() async throws {
        let paths = ["/p/app/node_modules", "/p/old/node_modules"]
        let output = { (gen: Int) in cat("node-modules", paths, gen: gen, risk: .review, itemRisk: .safe, comesBack: .rebuild(command: "npm install")) }
        let (clean, engine, cleanup) = await make([output(1)])
        defer { cleanup() }
        await clean.scan(screen: .developer, requesting: ["node-modules"])?.value
        try check(clean.selection == ["node-modules-0", "node-modules-1"], "both idle projects start ticked: \(clean.selection.sorted())")
        var inUse = output(2)
        inUse.candidates[0].risk = .review
        inUse.candidates[0].evidence = [.notGitRepo]
        await engine.useCategories([inUse])
        await clean.scan(screen: .developer, requesting: ["node-modules"])?.value
        try check(clean.selection == ["node-modules-1-g2"], "the project that now needs more care is left unticked: \(clean.selection.sorted())")
    }

    /// An item a running process holds when the scan ends (`inUseBy`) is not ticked and no figure counts it; a second scan that still
    /// finds it held leaves it out again, so it is not offered and skipped a second time. Once the process has ended the item counts in
    /// its row's Clean again. A rescan then adds no tick of its own, since the user may have cleared the row since, except to build output,
    /// whose clears are remembered (`clearedBuildOutput`). A tick on a free item is dropped when a rescan finds it held; a tick made by hand
    /// on a held item stays.
    private static func anItemAProcessHoldsIsNotTickedUntilItIsFree() async throws {
        for (id, comesBack) in [("cargo", FfiComesBack.redownload), ("node-modules", .rebuild(command: "npm install"))] {
            let paths = ["/p/app/\(id)", "/p/old/\(id)"]
            let output = { (gen: Int, holder: String?) in
                var category = cat(id, paths, gen: gen, risk: .review, itemRisk: .safe, comesBack: comesBack)
                category.candidates[0].inUseBy = holder
                return category
            }
            let rescan = { (clean: CleanState, engine: FakeCleanEngine, category: FfiCleanCategory) in
                await engine.useCategories([category])
                await clean.scan(screen: .developer, requesting: [id])?.value
            }
            let (clean, engine, cleanup) = await make([output(1, "node")])
            defer { cleanup() }
            await clean.scan(screen: .developer, requesting: [id])?.value
            try check(clean.selection == ["\(id)-1"], "the item node holds is not ticked: \(clean.selection.sorted())")
            let own = clean.ownClean(in: [id])
            try check(own.candidateIDs == ["\(id)-1"] && own.totals.bytes == 100, "and the row's Clean does not count it: \(own.candidateIDs.sorted()) \(own.totals.bytes)")
            try check(clean.clickAdds(clean.categories[0]) == ["\(id)-1"], "nor does a click on its row add it: \(clean.clickAdds(clean.categories[0]).sorted())")
            await rescan(clean, engine, output(2, "node"))
            try check(clean.selection == ["\(id)-1-g2"], "a second scan that still finds it held leaves it out again: \(clean.selection.sorted())")
            await rescan(clean, engine, output(3, nil))
            let freed = clean.ownClean(in: [id]), tickedAgain = SmartCleanBuildOutput.covers(id)
            try check(freed.candidateIDs == ["\(id)-0-g3", "\(id)-1-g3"], "once the process has ended the row's Clean counts it again: \(freed.candidateIDs.sorted())")
            try check(clean.selection == (tickedAgain ? ["\(id)-0-g3", "\(id)-1-g3"] : ["\(id)-1-g3"]), "the rescan ticks build output alone: \(clean.selection.sorted())")
            if !tickedAgain { clean.toggle(candidate: "\(id)-0-g3") }
            await rescan(clean, engine, output(4, "node"))
            try check(clean.selection == ["\(id)-1-g4"], "a tick on a free item is dropped when a rescan finds it held: \(clean.selection.sorted())")
            clean.toggle(candidate: "\(id)-0-g4")
            try check(clean.selection.contains("\(id)-0-g4"), "a held item can be ticked by hand: \(clean.selection.sorted())")
            await rescan(clean, engine, output(5, "node"))
            try check(clean.selection == ["\(id)-0-g5", "\(id)-1-g5"], "and that tick stays while the item is still held: \(clean.selection.sorted())")
            // The user clears the row while one item is held: a rescan that finds it free must not tick it on its own.
            clean.toggle(candidate: "\(id)-0-g5")
            clean.toggle(candidate: "\(id)-1-g5")
            await rescan(clean, engine, output(6, "node"))
            try check(clean.selection.isEmpty, "a cleared row stays cleared while the item is held: \(clean.selection.sorted())")
            await rescan(clean, engine, output(7, nil))
            try check(clean.selection.isEmpty, "and stays cleared once the item is free: \(clean.selection.sorted())")
        }
    }
}
