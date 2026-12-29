import Foundation
import TinyEngine

/// The Headroom screens read from the real `CleanState`: row state per reading, ranking, every figure equal to what its Clean removes,
/// the round button's words, report-only, the confirmation's wording, a row's run and what it leaves behind, and the scope rules
/// (CR2–CR6, CS2, CS4, CS5, SC3, SN2, SN5, SN6, AC4, AC6, AC7, AC11). Against the fake
/// engine; nothing is removed.
@MainActor enum CleanCardsAdapterTests {
    private typealias T = CleanTests
    private typealias C = CleanCatalog

    static func run() async throws {
        try await rowStateFollowsEachReading()
        try await rowsRankByAmountAndHoldStillWhileScanning()
        try await everyFigureEqualsWhatItsCleanRemoves()
        try await reportOnlyIsASentenceNotARow()
        try await confirmationNamesTheScope()
        try await theHeadlineSaysWhatThePreviewTakes()
        try await aRowCleanRunsItsScopeAndLeavesTheTicksAlone()
        try await cancellingAndBusyGuardChangeNothing()
        try await aScanElsewhereLeavesAScreenCurrent()
        try await releasingAScopeNeverTakesTheNextScreensScope()
        try await aFailedScanSaysSoAndAMissingToolSaysWhy()
        try await theResultLeadsOnlyWhereItsRunIsInView()
        try await everyOfferedCategoryHasAToolLabel()
        try await runtimeImagesWithoutXcodeSendThePersonToSystemSettings()
        try await aGroupWhoseOnlyFindingIsReportOnlyIsScanned()
        print(
            "PASS: 15 CleanCardsAdapter checks (row state per reading incl. Waiting, ranking and still while scanning, figures equal what each Clean removes, round button words, report-only sentence, confirmation wording, the headline says what a preview that left something out takes, a row's run and its dimmed badge, cancel and busy guard, scan elsewhere, scope release, failed and missing-tool wording, result only where its run is in view, tool labels, Open System Settings without Xcode, a report-only finding is scanned)"
        )
    }

    // MARK: Fixtures

    /// Item IDs are `<id>-<n>`, paths `/Users/alice/<id>/item` unless given.
    private static func cat(_ id: String, _ paths: [String] = [], size: UInt64 = 100, risk: FfiRisk = .safe, itemRisk: FfiRisk? = nil,
                            desktop: FfiDesktopAction = .moveToTrash, status: FfiCategoryStatus = .found,
                            comesBack: FfiComesBack? = .appRecreates) -> FfiCleanCategory {
        let items = (paths.isEmpty ? ["/Users/alice/\(id)/item"] : paths).enumerated().map { index, path in
            T.candidate("\(id)-\(index)", risk: itemRisk ?? risk, size: size, path: path)
        }
        return T.category(id, risk: risk, desktop: desktop, status: status, candidates: status == .found ? items : [], comesBack: comesBack)
    }

    private static func make(_ categories: [FfiCleanCategory]) async -> (CleanState, FakeCleanEngine, InFlightMarker, () -> Void) {
        let (clean, engine, marker, cleanup) = T.make()
        clean.overlapPartners = [:]
        await engine.useCategories(categories)
        await engine.observeMarker(marker)
        return (clean, engine, marker, cleanup)
    }

    private static func adapter(_ clean: CleanState, _ screen: C.Screen) -> CleanCardsAdapter { CleanCardsAdapter(clean: clean, screen: screen) }

    private static func ops(_ clean: CleanState, _ screen: C.Screen, _ navigation: CleanCardsNavigation = CleanCardsNavigation(),
                            hooks: CleanRowsHooks = CleanRowsHooks()) -> CleanCardsOperations {
        CleanCardsOperations(clean: clean, navigation: navigation, screen: screen, hooks: hooks)
    }

    private static func content(_ clean: CleanState, _ screen: C.Screen) -> CleanRowsContent {
        adapter(clean, screen).content(basis: clean.headroomBasis, disk: nil)
    }

    private static func row(_ id: String, _ clean: CleanState, _ screen: C.Screen) throws -> CleanRowModel {
        guard let found = content(clean, screen).rows.first(where: { $0.id == id }) else { throw CheckFailure(message: "no row \(id)") }
        return found
    }

    private static func removal(_ ids: [String], paths: [String: String]) -> FfiRemovalReport {
        let results = ids.map { FfiRemovalResult(candidateId: $0, categoryId: "x", path: paths[$0] ?? "", sizeBytes: 100, outcome: .deleted) }
        return FfiRemovalReport(results: results, bytesSelected: UInt64(ids.count) * 100, bytesFreed: UInt64(ids.count) * 100, bytesFreedIsUpperBound: false,
                                bytesMovedToTrash: 0, deletedCount: UInt64(ids.count), movedCount: 0, failedCount: 0, skippedCount: 0,
                                notAttemptedCount: 0, stopped: nil, bytesRequested: 0, authenticationCancelled: false)
    }

    private static func settle(_ clean: CleanState) async {
        while clean.phase == .scanning || clean.phase == .executing { await Task.yield() }
    }

    // MARK: Checks

    /// CR4: every state of a row follows what the ledger and the discovery say about its categories; none is out of date.
    private static func rowStateFollowsEachReading() async throws {
        var denied = cat("font-quicklook-caches", status: .found)
        denied.candidates = []
        denied.totalBytes = 0
        denied.unreadable = [FfiUnreadablePath(path: "/Users/alice/Library/Caches/fonts", entries: 1, detail: "Operation not permitted")]
        let (clean, engine, _, cleanup) = await make([
            cat("user-caches", ["/c/a/one", "/c/a/two"]), cat("browser-caches", status: .appRunning(app: "Safari")), denied,
            cat("chat-caches"), cat("user-logs"), cat("cargo")])
        defer { cleanup() }
        let before = content(clean, .cachesLogs)
        try check(before.rows.allSatisfy { $0.state == .notScanned && $0.action == .scan }, "before a scan every row waits with a Scan")
        await clean.scanAll(screen: .cachesLogs)?.value
        let app = try row("user-caches", clean, .cachesLogs)
        try check(app.state == .results && app.bytes == 200 && app.canClean && app.action == .reviewAndClean, "App Caches has results with Review and Clean: \(app)")
        let browser = try row("browser-caches", clean, .cachesLogs)
        try check(browser.state == .skipped && browser.skippedApp == "Safari" && browser.action == .scanAgain, "an app is open: skipped with Scan again")
        let fonts = try row("font-quicklook-caches", clean, .cachesLogs)
        try check(fonts.state == .noPermission && fonts.action == .allowAccess, "unreadable and empty: no permission, can ask")
        let chat = try row("chat", clean, .cachesLogs)
        try check(chat.state == .results, "a group row counts the categories with results")
        let advanced = try row("adv", clean, .cachesLogs)
        try check(advanced.state == .nothingFound, "a requested category with nothing is nothing found")
        await clean.scan(screen: .developer, requesting: ["cargo"])?.value
        let kept = try row("user-caches", clean, .cachesLogs)
        try check(kept.state == .results && kept.bytes == 200 && kept.action == .reviewAndClean, "after a scan on another screen the row stays current (SN2, SN5): \(kept)")
        // Waiting (SN6): a press while a scan runs queues, and the row says so until it runs.
        await engine.holdDiscovery()
        let running = clean.scan(screen: .developer, requesting: ["cargo"])
        clean.scan(screen: .cachesLogs, requesting: ["user-caches"])
        let during = content(clean, .cachesLogs)
        try check(during.rows.first { $0.id == "user-caches" }?.state == .waiting && during.rows.first { $0.id == "user-caches" }?.action == nil,
                  "a queued category's row reads Waiting, with no control")
        try check(content(clean, .developer).rows.first { $0.id == "pkg" }?.state == .scanning, "the running scan's row reads Scanning")
        await engine.releaseDiscovery()
        await running?.value
        await settle(clean)
        let again = try row("user-caches", clean, .cachesLogs)
        try check(again.state == .results, "once the queue ran, the row has its result again")
    }

    /// CR2: biggest first after a scan; nothing moves while one runs.
    private static func rowsRankByAmountAndHoldStillWhileScanning() async throws {
        let (clean, engine, _, cleanup) = await make([
            cat("cargo", size: 500), cat("vscode", size: 900), cat("node-modules", size: 300, risk: .review, itemRisk: .safe)])
        defer { cleanup() }
        let navigation = CleanCardsNavigation()
        let operations = ops(clean, .developer, navigation)
        let catalogue = (C.cards[.developer] ?? []).filter { !CleanCardsAdapter.isReportOnly($0) }.map(\.id)
        try check(CleanRowModel.ordered(content(clean, .developer).rows, scanning: false).map(\.id) == catalogue, "before a scan: the table's order, report-only left out")
        await operations.scanAll()?.value
        let sorted = CleanRowModel.ordered(content(clean, .developer).rows, scanning: false).map(\.id)
        try check(sorted == ["ed", "pkg", "out", "pnpm", "npx-packages", "xc", "simulators", "xcode-previews", "homebrew", "models", "agent-versions", "test-browsers", "tools", "android-sdk"],
                  "by amount, then the rows with nothing in their place: \(sorted)")
        await engine.holdDiscovery()
        let task = operations.scanAll()
        try check(navigation.shownOrder[.developer] == sorted, "the order is remembered as the scan starts")
        let during = content(clean, .developer).rows
        try check(CleanRowModel.ordered(during, scanning: true, previous: sorted).map(\.id) == sorted && during.allSatisfy { $0.state == .scanning },
                  "while it runs the rows keep their places and read Scanning")
        await engine.releaseDiscovery()
        await task?.value
    }

    /// CR6, AC4, AC7, AC11: the figure on a row, in the content and on the control equal what that Clean removes; the round button covers
    /// only CS1; a tick in the Review sheet changes none of them.
    private static func everyFigureEqualsWhatItsCleanRemoves() async throws {
        // The second project is active: its build output is Review, and a row's Clean never chooses it.
        var modules = cat("node-modules", ["/p/idle/node_modules", "/p/active/node_modules"], size: 300, risk: .review, itemRisk: .safe)
        modules.candidates[1].risk = .review
        let (clean, _, _, cleanup) = await make([
            cat("cargo", size: 500), cat("npm", size: 250), modules, cat("vscode", size: 900), cat("xcode-archives", size: 400, risk: .review),
            cat("user-caches", size: 70)])
        defer { cleanup() }
        await clean.scanAll(screen: .developer)?.value
        await clean.scanAll(screen: .cachesLogs)?.value
        let basis = clean.headroomBasis
        let pkg = try row("pkg", clean, .developer), out = try row("out", clean, .developer), ed = try row("ed", clean, .developer)
        let xc = try row("xc", clean, .developer)
        try check(pkg.bytes == 750 && ed.bytes == 900, "package and editor rows: all their items")
        try check(out.bytes == 300, "project output: the idle project only, never the active one (CS2, AC7): \(out.bytes)")
        try check(xc.bytes == 400 && xc.parts.map(\.strength) == [.own], "Xcode & Simulators: archives are in the row's Clean, not in the round button's part")
        let developer = content(clean, .developer)
        try check(developer.roundBytes == 750 + 900 && developer.roundItems == 3, "the round button covers only what rebuilds itself (CS1): \(developer.roundBytes)")
        let adapter = adapter(clean, .developer)
        try check(developer.roundBytes == adapter.roundControl(basis: basis).bytes && out.bytes == adapter.rowControl("out", basis: basis)?.bytes
                  && pkg.bytes == adapter.rowControl("pkg", basis: basis)?.bytes, "the figure on each control is the figure of its Clean (CR6)")
        try check(pkg.parts == [CleanBarPart(bytes: 750, strength: .full)] && out.parts == [CleanBarPart(bytes: 300, strength: .own)],
                  "a row whose Clean the round button also runs is full tone; one it never runs is the dimmed tone")
        // A tick elsewhere never counts (AC4).
        clean.setScope(C.Screen.developer.scopeIDs)
        clean.toggle(candidate: "xcode-archives-0")
        clean.toggle(candidate: "node-modules-1")
        let ticked = content(clean, .developer)
        try check(ticked.rows == developer.rows && ticked.roundBytes == developer.roundBytes, "ticking items in the Review sheet changes no row and not the round button")
        let other = content(clean, .cachesLogs)
        try check(other.roundBytes == 70 && other.rows.first { $0.id == "user-caches" }?.bytes == 70, "another screen's figures are its own")
        try check(
            adapter.rowControl("android-sdk")?.candidateIDs.isEmpty == true && adapter.rowControl("nonsense") == nil,
            "a row with nothing found runs nothing; no control exists for an unknown row")
    }

    /// SC3, AC6: no card is a report-only sentence; a report-only category inside a group (System simulator caches, Ollama models) stays
    /// out of its Clean.
    private static func reportOnlyIsASentenceNotARow() async throws {
        let (clean, _, _, cleanup) = await make([
            cat("xcode-derived"), cat("system-simulator-caches", size: 5_000, desktop: .reportOnly(reason: .notPerPathTrash), comesBack: nil),
            cat("ollama-models", size: 700, desktop: .reportOnly(reason: .notPerPathTrash), comesBack: nil)])
        defer { cleanup() }
        await clean.scanAll(screen: .developer)?.value
        let developer = content(clean, .developer)
        try check(developer.rows.contains { $0.id == "models" } && developer.rows.count == C.cards[.developer]?.count && developer.report == nil,
                  "every card is a row, and no card is a sentence")
        let xc = try row("xc", clean, .developer)
        try check(xc.bytes == 100, "System simulator caches (report only) are never part of the Xcode & Simulators figure: \(xc.bytes)")
        clean.setScope(C.Screen.developer.scopeIDs)
        clean.toggle(candidate: "ollama-models-0")
        clean.toggle(candidate: "system-simulator-caches-0")
        try check(!clean.selection.contains("ollama-models-0") && !clean.selection.contains("system-simulator-caches-0"), "no click ticks a report-only item")
        let control = adapter(clean, .developer).rowControl("xc")
        try check(control?.candidateIDs == ["xcode-derived-0"], "and the row's Clean never runs them: \(String(describing: control?.candidateIDs))")
        try check(adapter(clean, .developer).rowControl("models")?.candidateIDs.isEmpty == true, "nor does AI Models' Clean run Ollama's")
        try check(C.reportOnly == ["system-simulator-caches", "app-orphans", "ollama-models"] && C.neverOffered.isDisjoint(with: C.offeredIDs),
                  "the report-only set is the spec's, and the never-offered IDs stay out (SC1, SC3)")
    }

    /// CS4: the confirmation names the scope; red only when it cannot be undone.
    private static func confirmationNamesTheScope() async throws {
        let (clean, _, _, cleanup) = await make([cat("cargo"), cat("npm"), cat("trash", risk: .destructive, desktop: .emptyTrash, comesBack: .notRecoverable)])
        defer { cleanup() }
        await clean.scanAll(screen: .developer)?.value
        await clean.scanAll(screen: .filesTrash)?.value
        func copy(_ scope: CleanControlScope?) async throws -> ConfirmationCopy {
            guard let scope else { throw CheckFailure(message: "no scope") }
            clean.setScope(scope.categoryIDs)
            for id in scope.candidateIDs where !clean.selection.contains(id) { clean.toggle(candidate: id) }
            await clean.requestPreview()?.value
            guard let base = clean.requestMove() else { throw CheckFailure(message: "no confirmation") }
            return CleanCardsConfirmation.copy(base, scope: scope)
        }
        var shown = try await copy(adapter(clean, .developer).rowControl("pkg"))
        try check(shown.title == "Clean Downloaded packages?" && shown.message.hasPrefix("2 items · ") && shown.message.contains("from Downloaded packages.")
                  && shown.isDestructive && shown.cancelLabel == "Cancel", "deleted for good: the row in the title, red: \(shown)")
        clean.setTrashesRebuilt(true)
        shown = try await copy(adapter(clean, .developer).rowControl("pkg"))
        try check(shown.title == "Move Downloaded packages to the Trash?" && !shown.isDestructive && shown.message.contains("stays in the Trash"), "moved to the Trash: not red: \(shown)")
        shown = try await copy(adapter(clean, .developer).roundControl())
        try check(shown.title == "Move Developer to the Trash?", "the round button names its screen: \(shown.title)")
        shown = try await copy(adapter(clean, .filesTrash).rowControl("trash"))
        try check(shown.title == "Empty the Trash?" && shown.confirmLabel == "Empty Trash" && shown.isDestructive, "the Trash: Empty, red: \(shown)")
    }

    /// Release 0.17 C6: the headline came from Swift's scope and the sentences from core's preview, so an item core left out was counted and
    /// weighed in one and not in the other. The preview wins, and only where the two differ: a Kept rule saved since the last reading, a
    /// folder core drops for the Review item it holds, with a tool's prune and a shared-block ceiling marked as they are below.
    private static func theHeadlineSaysWhatThePreviewTakes() async throws {
        func headline(_ clean: CleanState, _ scope: CleanControlScope?) async throws -> (title: String, figure: String, message: String) {
            guard let scope else { throw CheckFailure(message: "no scope") }
            var shown: ConfirmationCopy?
            var operations = ops(clean, .developer)
            operations.showConfirmation = { _, copy, _, decide in
                shown = copy
                decide(false)
            }
            operations.requestClean(scope, rowID: nil, busy: false)
            for _ in 0..<400 where shown == nil { try await Task.sleep(for: .milliseconds(5)) }
            for _ in 0..<40 { await Task.yield() }
            guard let shown else { throw CheckFailure(message: "no confirmation") }
            return (shown.title, shown.message.components(separatedBy: " from ").first ?? "", shown.message)
        }
        func figure(_ items: Int, _ bytes: UInt64, _ mark: CleanSizeMark = .exact) -> String {
            "\(CleanCopy.items(items)) · \(CleanFigure.amount(bytes, mark: mark).replacingOccurrences(of: " ", with: "\u{00A0}"))"
        }

        let uv = T.category("uv", candidates: [T.candidate("uv-0", size: 900, path: "/Users/alice/uv/item")], comesBack: .redownload, prunes: true)
        let shared = T.category("cargo", candidates: [T.candidate("cargo-0", size: 400, path: "/Users/alice/cargo/item", upperBound: true)])
        let (clean, engine, _, cleanup) = await make([shared, cat("npm", size: 300), uv])
        defer { cleanup() }
        await clean.scanAll(screen: .developer)?.value
        let scope = adapter(clean, .developer).rowControl("pkg")
        var said = try await headline(clean, scope)
        try check(said.figure == figure(3, 700), "the preview takes the scope: the control's own number, unmarked as there: \(said)")

        await engine.configure { $0.addRule("/Users/alice/npm/item") }
        said = try await headline(clean, scope)
        try check(said.figure == figure(2, 400, .upTo), "a rule Swift has not read holds npm: one item and its size fewer: \(said)")
        let opening = CleanFigure.amount(400, mark: .upTo).replacingOccurrences(of: " ", with: "\u{00A0}").replacingOccurrences(of: "up", with: "Up")
        try check(said.message.contains("\(opening) can’t be put back."),
                  "the same number as the sentence below, which it opens: \(said.message)")

        await engine.configure { $0.addRule("/Users/alice/cargo/item") }
        said = try await headline(clean, scope)
        try check(said.title == "Prune Downloaded packages?" && said.figure == figure(1, 900, .upTo), "only the tool's prune is left: \(said)")

        // Core drops the folder for the unselected Review item inside and keeps its ticked child: as many items, another amount.
        let nested = T.category("gradle-maven", candidates: [
            T.candidate("g", size: 500, path: "/g"), T.candidate("g-a", size: 100, path: "/g/a"), T.candidate("g-b", risk: .review, size: 50, path: "/g/b"),
        ])
        let (folder, _, _, done) = await make([nested])
        defer { done() }
        await folder.scanAll(screen: .developer)?.value
        let whole = CleanControlScope(name: "Gradle", candidateIDs: ["g", "g-a"], categoryIDs: ["gradle-maven"], totals: CleanScopeTotals(count: 1, bytes: 500))
        said = try await headline(folder, whole)
        try check(said.figure == figure(1, 100), "the child alone goes: \(said)")
    }

    /// CS2, CS5: a row's Clean runs its scope, not the ticks; the Review ticks elsewhere stay; the row stays, dimmed, with its badge and one
    /// result line; the integrator's hooks hear about it.
    private static func aRowCleanRunsItsScopeAndLeavesTheTicksAlone() async throws {
        let (clean, engine, _, cleanup) = await make([cat("cargo"), cat("npm"), cat("node-modules", ["/p/a/node_modules", "/p/b/node_modules"], risk: .review, itemRisk: .safe)])
        defer { cleanup() }
        var shown: [ConfirmationCopy] = [], confirmed: [CleanConfirmed] = []
        var hooks = CleanRowsHooks()
        hooks.cleanConfirmed = { confirmed.append($0) }
        var operations = ops(clean, .developer, hooks: hooks)
        operations.showConfirmation = { clean, copy, id, decide in shown.append(copy); decide(true) }
        await operations.scanAll()?.value
        operations.syncScope()
        // SL6 starts idle projects ticked; clear them so the one tick below is the user's.
        clean.setTicks(in: ["node-modules"], to: [])
        // The user's own tick in the Review sheet, outside the row about to run.
        clean.toggle(candidate: "node-modules-1")
        // The user also unticked one of the row's own items; a row's Clean runs the whole row (CS2).
        clean.toggle(candidate: "cargo-0")
        await engine.answerRemoval(with: removal(["cargo-0", "npm-0"], paths: ["cargo-0": "/Users/alice/cargo/item", "npm-0": "/Users/alice/npm/item"]))
        operations.requestClean(row: "pkg", busy: false)
        while confirmed.isEmpty { await Task.yield() }
        await confirmed[0].run?.value
        await settle(clean)
        let requested = await engine.previewRequests.last, executed = await engine.executed
        try check(shown.count == 1 && shown[0].title == "Clean Downloaded packages?" && Set(requested ?? []) == ["cargo-0", "npm-0"] && executed.count == 1,
                  "one confirmation, one preview and run, of the row's items only: \(shown) \(String(describing: requested))")
        try check(confirmed.count == 1 && confirmed[0].rowID == "pkg" && confirmed[0].screen == .developer && confirmed[0].scope.items == 2, "the hook heard which control and what it was to remove")
        try check(clean.selection == ["node-modules-1"], "the tick outside the row stays: \(clean.selection)")
        let after = content(clean, .developer)
        let pkg = after.rows.first { $0.id == "pkg" }
        try check(pkg?.badge == .deleted && pkg?.isDim == true && pkg?.action == nil && pkg?.bytes == 0, "the row stays, dimmed, with Deleted where its size was: \(String(describing: pkg))")
        try check(adapter(clean, .developer).resultLine(in: adapter(clean, .developer).screenIDs)?.hasPrefix("Deleted") == true, "one result line")
        for _ in 0..<50 where clean.cleanScope != C.Screen.developer.scopeIDs { await Task.yield() }
        try check(clean.cleanScope == C.Screen.developer.scopeIDs, "the screen's scope is back after the run")
        try check(after.roundItems == 0 && after.rows.first { $0.id == "out" }?.state == .results, "the round button has nothing left; the other rows are untouched")
    }

    /// Cancel puts the user's ticks back, and another running action holds the guard.
    private static func cancellingAndBusyGuardChangeNothing() async throws {
        let (clean, _, _, cleanup) = await make([cat("cargo"), cat("npm")])
        defer { cleanup() }
        var shown = 0
        var operations = ops(clean, .developer)
        operations.showConfirmation = { _, _, _, decide in shown += 1; decide(false) }
        await operations.scanAll()?.value
        operations.syncScope()
        clean.toggle(candidate: "cargo-0")
        let before = clean.selection
        operations.requestClean(row: "pkg", busy: false)
        while shown == 0 { await Task.yield() }
        await Task.yield()
        try check(clean.selection == before && clean.phase == .ready && clean.pendingConfirmation == nil, "Cancel leaves the ticks as the user had them: \(clean.selection.sorted())")
        try check(clean.cleanScope == C.Screen.developer.scopeIDs, "and the screen's scope")
        var busyOps = ops(clean, .developer)
        busyOps.showConfirmation = { _, _, _, _ in shown += 100 }
        busyOps.requestClean(row: "pkg", busy: true)
        try check(shown == 1 && clean.selection == before, "another action holds the guard: nothing happens")
    }

    /// SN2, SN5: a scan on one screen leaves another screen's rows current, so there is nothing to rescan.
    private static func aScanElsewhereLeavesAScreenCurrent() async throws {
        let (clean, engine, _, cleanup) = await make([cat("cargo"), cat("npm"), cat("user-caches")])
        defer { cleanup() }
        let developer = ops(clean, .developer), caches = ops(clean, .cachesLogs)
        await developer.scan(categories: ["cargo", "npm"])?.value
        await caches.scan(categories: ["user-caches"])?.value
        let packages = try row("pkg", clean, .developer), cache = try row("user-caches", clean, .cachesLogs)
        try check(packages.state == .results && cache.state == .results, "both screens read results")
        let asked = await engine.requestedIDs
        try check(asked == [["cargo", "npm"], ["user-caches"]], "each scan asked for its own categories only: \(asked)")
        try check(developer.scan(row: "nonsense") == nil && developer.scan(categories: ["user-caches"]) == nil, "a row or category that is not on the screen scans nothing")
    }

    /// SwiftUI may run the next screen's onAppear before this one's onDisappear: releasing must not take the scope the next one set.
    private static func releasingAScopeNeverTakesTheNextScreensScope() async throws {
        let (clean, _, _, cleanup) = await make([cat("cargo"), cat("user-caches")])
        defer { cleanup() }
        let developer = ops(clean, .developer), caches = ops(clean, .cachesLogs)
        caches.syncScope()
        try check(clean.cleanScope == C.Screen.cachesLogs.scopeIDs, "Caches & Logs set its scope")
        developer.syncScope()
        caches.releaseScope()
        try check(clean.cleanScope == C.Screen.developer.scopeIDs, "Developer appeared first; Caches & Logs going away leaves its scope")
        developer.releaseScope()
        try check(clean.cleanScope == nil, "the screen that owns the scope gives it back, so the old Clean screen works on everything")
        caches.releaseScope()
        try check(clean.cleanScope == nil, "releasing with nothing set changes nothing")
    }

    /// A scan that failed is not "Nothing to clean": the row says so with core's reason. A missing tool stays nothing found.
    private static func aFailedScanSaysSoAndAMissingToolSaysWhy() async throws {
        let (clean, _, _, cleanup) = await make([
            cat("cargo", status: .failed(detail: "cargo exploded")), cat("npm"), cat("pnpm", status: .unavailable(reason: "pnpm was not found")),
            cat("android-sdk", status: .failed(detail: "sdkmanager crashed"))])
        defer { cleanup() }
        await clean.scanAll(screen: .developer)?.value
        let sdk = try row("android-sdk", clean, .developer), packages = try row("pkg", clean, .developer)
        try check(sdk.state == .failed && sdk.action == .scanAgain && sdk.captionText == "Sdkmanager crashed." && sdk.pill == "Downloads again",
                  "a failed single-category row says so, and its pill is still the consequence: \(sdk)")
        try check(packages.state == .results, "a group with results keeps showing them while a member failed")
        let adapter = adapter(clean, .developer)
        try check(adapter.reading(of: "pnpm") == .unavailable(reason: "pnpm was not found") && adapter.reading(of: "pnpm").unitState == .nothingFound,
                  "a missing tool is nothing found")
    }

    /// CS5: the result line belongs to the scope that ran. It does not lead another screen; a run with no scope shows wherever it is asked.
    private static func theResultLeadsOnlyWhereItsRunIsInView() async throws {
        let (clean, engine, _, cleanup) = await make([cat("cargo"), cat("npm"), cat("node-modules", risk: .review, itemRisk: .safe), cat("user-caches")])
        defer { cleanup() }
        var run: Task<Void, Never>?
        var developer = ops(clean, .developer)
        developer.showConfirmation = { _, _, _, decide in decide(true) }
        var confirmed: [CleanConfirmed] = []
        developer.hooks.cleanConfirmed = { confirmed.append($0); run = $0.run }
        await developer.scanAll()?.value
        await ops(clean, .cachesLogs).scanAll()?.value
        await engine.answerRemoval(with: removal(["cargo-0", "npm-0"], paths: ["cargo-0": "/Users/alice/cargo/item", "npm-0": "/Users/alice/npm/item"]))
        developer.requestClean(row: "pkg", busy: false)
        while confirmed.isEmpty { await Task.yield() }
        await run?.value
        await settle(clean)
        let packages = Set(["cargo", "npm", "pnpm", "yarn", "uv", "go-cache", "gradle-maven"]), after = adapter(clean, .developer), caches = adapter(clean, .cachesLogs)
        try check(clean.showsResult && clean.resultScope == ["cargo", "npm"], "the run remembers its scope: \(String(describing: clean.resultScope))")
        try check(after.resultLine(in: packages) != nil && after.resultLine(in: after.screenIDs) != nil, "it leads the row that ran and the screen that holds it")
        try check(after.resultLine(in: ["node-modules"]) == nil && caches.resultLine(in: caches.screenIDs) == nil, "not another group, nor another screen")
    }

    /// A row never shows a raw category ID: every category the screens offer has an engine label before it is scanned.
    private static func everyOfferedCategoryHasAToolLabel() async throws {
        let missing = C.offeredIDs.filter { CleanCardsAdapter.toolLabels[$0] == nil }
        try check(missing.isEmpty, "no offered category lacks a label: \(missing)")
        let (clean, _, _, cleanup) = await make([])
        defer { cleanup() }
        let before = adapter(clean, .cachesLogs)
        try check(before.displayName("quarantine") == "Gatekeeper quarantine events" && before.engineLabel("quarantine") != "quarantine",
                  "the Gatekeeper History category has a name before a scan: \(before.displayName("quarantine"))")
        try check(C.offeredIDs.allSatisfy { !adapter(clean, C.screen(of: $0) ?? .developer).displayName($0).isEmpty }, "every category has a name")
    }

    /// SC3, SC4: without Xcode core reports the runtime images as report only; the row then sends the person to System Settings instead of
    /// offering a cleanup, and with Xcode (or nothing found) it does not.
    private static func runtimeImagesWithoutXcodeSendThePersonToSystemSettings() async throws {
        let images = cat("simulator-runtime-images", desktop: .reportOnly(reason: .xcodeNotInstalled), comesBack: .redownload)
        let (clean, _, _, cleanup) = await make([images])
        defer { cleanup() }
        await clean.scanAll(screen: .developer)?.value
        func card(_ xcode: XcodePresence) throws -> CleanRowModel {
            let content = CleanCardsAdapter(clean: clean, screen: .developer, xcode: xcode).content(basis: clean.headroomBasis, disk: nil)
            guard let found = content.rows.first(where: { $0.id == "xc" }) else { throw CheckFailure(message: "no Xcode row") }
            return found
        }
        let absent = try card(.absent)
        try check(absent.state == .reportOnly && absent.action == .openSystemSettings && !absent.canClean && absent.figure == nil,
                  "no Xcode: Open System Settings… instead of a cleanup, and no figure: \(absent)")
        try check(absent.captionText == CleanCopy.reportOnly(.xcodeNotInstalled), "its caption says why: \(absent.captionText)")
        try check(clean.ownClean(in: ["simulator-runtime-images"]).isEmpty, "and nothing of it is in any Clean")
        let present = try card(.installed)
        try check(present.state == .nothingFound && present.action == nil, "with Xcode the report-only finding is an ordinary row with nothing to clean: \(present)")
        try check(XcodePresence.absent.isInstalled() == false && XcodePresence.installed.isInstalled(), "the presence check is injectable")
        let none = await make([cat("xcode-derived")])
        defer { none.3() }
        await none.0.scanAll(screen: .developer)?.value
        let content = CleanCardsAdapter(clean: none.0, screen: .developer, xcode: .absent).content(basis: none.0.headroomBasis, disk: nil)
        try check(content.rows.first { $0.id == "xc" }?.action == .reviewAndClean, "an Xcode row with real cleanups keeps Review and Clean")
    }

    /// CR4, SC3: a group whose only finding is report-only (System simulator caches) has been scanned: it never reads Not scanned.
    private static func aGroupWhoseOnlyFindingIsReportOnlyIsScanned() async throws {
        let (clean, _, _, cleanup) = await make([cat("system-simulator-caches", desktop: .reportOnly(reason: .notPerPathTrash), comesBack: nil)])
        defer { cleanup() }
        let before = try row("xc", clean, .developer)
        try check(before.state == .notScanned, "before a scan the group waits for one")
        await clean.scanAll(screen: .developer)?.value
        let scanned = try row("xc", clean, .developer)
        try check(scanned.state == .nothingFound && scanned.action == nil && scanned.badge == nil, "after it the group is scanned, with nothing to clean: \(scanned)")
    }
}

extension CleanCatalog.Screen {
    fileprivate var scopeIDs: Set<String> { Set((CleanCatalog.cards[self] ?? []).flatMap(\.categoryIDs)) }
}
