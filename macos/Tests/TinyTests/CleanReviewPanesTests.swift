import Foundation
import TinyEngine

/// The three-pane Review sheet's model (RV1–RV3, CS2, CS3, CR6, SC3), against the
/// fake engine. Nothing is removed.
@MainActor enum CleanReviewPanesTests {
    private typealias T = CleanTests

    /// 2026-11-05 12:00 UTC.
    private static let now = Date(timeIntervalSince1970: 1_793_880_000)
    private static func ago(_ days: Int) -> Int64 { Int64(now.timeIntervalSince1970) - Int64(days) * 86_400 }

    static func run() async throws {
        try await defaultTicksFollowTheRowsClean()
        try await footerCountsUniquePaths()
        try await reportOnlyHasNoCheckbox()
        try await choosingChangesThePanes()
        try await theConfirmationNamesWhatTheFooterNames()
        try await anItemAProcessHoldsStartsUntickedAndSaysWho()
        print("PASS: 6 CleanReviewPanes checks (default ticks follow CS2, footer totals dedupe and honour the consent rule, report only has no checkbox, group and category choice change the panes, the confirmation equals the footer and the run, an item a process holds starts unticked and names the process)")
    }

    // MARK: Fixtures

    private static func item(_ id: String, _ size: UInt64, _ path: String, risk: FfiRisk = .safe, evidence: [FfiEvidence] = []) -> FfiCleanCandidate {
        T.candidate(id, risk: risk, size: size, path: path, evidence: evidence)
    }

    private static func universe() -> [FfiCleanCategory] {
        let idle = [FfiEvidence.manifestModified(file: "package.json", at: ago(41)), .lastCommit(at: ago(45)), .lastActivity(at: ago(41))]
        let active = [FfiEvidence.manifestModified(file: "package.json", at: ago(0)), .lastCommit(at: ago(1)), .lastActivity(at: ago(0))]
        return [
            T.category("user-caches", risk: .review, candidates: [
                item("uc-1", 100, "/c/a/one", risk: .review), item("uc-2", 200, "/c/a/two"),
                item("uc-secret", 400, "/c/a/secret", evidence: [.sensitive(reason: "key")]), item("uc-kept", 800, "/c/kept/x")]),
            // `ul-1` sits above a Review item of a category nothing ticks.
            T.category("user-logs", candidates: [item("ul-1", 10, "/l/dir")]),
            T.category("quarantine", risk: .review, candidates: [item("q-1", 50, "/l/dir/inner", risk: .review)]),
            // A path and one inside it: counted once (CS3).
            T.category("cargo", candidates: [item("cargo-1", 300, "/d/cargo"), item("cargo-2", 50, "/d/cargo/registry")]),
            T.category("node-modules", risk: .review, candidates: [
                item("nm-idle", 500, "/p/idle/node_modules", evidence: idle),
                item("nm-active", 700, "/p/active/node_modules", risk: .review, evidence: active)]),
            T.category("rust-targets", risk: .review, candidates: [item("rt-idle", 900, "/p/idle/target", evidence: idle)]),
            T.category("ollama-models", desktop: .reportOnly(reason: .notPerPathTrash), candidates: [item("ollama-1", 5000, "/v/ollama")]),
            // `gc-1` sits above a Review item of another screen's category: no figure may count it unless that item is in the Clean.
            T.category("go-cache", candidates: [item("gc-1", 70, "/z/dl")]),
            T.category("downloads-old", risk: .review, candidates: [item("dl-1", 90, "/z/dl/inner", risk: .review)]),
        ]
    }

    private static func make() async -> (CleanState, () -> Void) {
        let (clean, _, cleanup) = await makeWithEngine()
        return (clean, cleanup)
    }

    private static func makeWithEngine() async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make(now: { now })
        await engine.useCategories(universe())
        await engine.configure { $0.addRule("/c/kept") }
        await clean.scan()?.value
        return (clean, engine, cleanup)
    }

    private static func items(_ model: CleanReviewPanesModel, _ id: String) -> [String: CleanReviewPanesModel.Item] {
        Dictionary(uniqueKeysWithValues: model.items(in: id).map { ($0.id, $0) })
    }

    // MARK: Checks

    /// An item a running process holds when the scan ends starts unticked and says which process; the user may still tick it, and then
    /// the footer counts it. No amount a Clean shows ahead of that tick includes it.
    private static func anItemAProcessHoldsStartsUntickedAndSaysWho() async throws {
        let (clean, engine, _, cleanup) = T.make(now: { now })
        defer { cleanup() }
        var held = item("ul-held", 400, "/l/session")
        held.inUseBy = "tail"
        await engine.useCategories([T.category("user-logs", candidates: [item("ul-free", 100, "/l/old"), held])])
        await clean.scan()?.value
        let model = CleanReviewPanesModel(clean: clean, screen: .cachesLogs)
        let logs = items(model, "user-logs")
        try check(logs["ul-free"]?.startsTicked == true && logs["ul-held"]?.startsTicked == false && clean.selection == ["ul-free"],
                  "the held item is listed and starts unticked: \(logs.mapValues(\.startsTicked)) \(clean.selection.sorted())")
        try check(logs["ul-held"]?.canTick == true && logs["ul-held"]?.fact == "In use by tail", "it can be ticked and names the process: \(String(describing: logs["ul-held"]))")
        try check(clean.ownClean(in: ["user-logs"]).totals.bytes == 100, "the row's Clean leaves it out: \(clean.ownClean(in: ["user-logs"]).totals.bytes)")
        let footer = model.footer(for: "user-logs", ticked: ["ul-free", "ul-held"])
        try check(footer.count == 2 && footer.totals.bytes == 500, "ticked by hand, the footer counts it: \(footer.count) \(footer.totals.bytes)")
    }

    /// CS2: every item a row's Clean takes starts ticked; active, private-looking and Kept items start unticked and are listed.
    private static func defaultTicksFollowTheRowsClean() async throws {
        let (clean, cleanup) = await make()
        defer { cleanup() }
        let selection = clean.selection
        let model = CleanReviewPanesModel(clean: clean, screen: .developer)
        let caches = CleanReviewPanesModel(clean: clean, screen: .cachesLogs)
        let appCaches = items(caches, "user-caches")
        try check(Set(appCaches.keys) == ["uc-1", "uc-2", "uc-secret", "uc-kept"], "every item is listed, ticked or not: \(appCaches.keys.sorted())")
        try check(appCaches.values.filter(\.startsTicked).map(\.id).sorted() == ["uc-1", "uc-2"],
                  "a Review item of App Caches is ticked; private-looking and Kept items start unticked")
        try check(appCaches["uc-kept"]?.canTick == false && appCaches["uc-kept"]?.fact == "Kept", "a Kept item cannot be ticked and says why: \(String(describing: appCaches["uc-kept"]))")
        try check(appCaches["uc-secret"]?.canTick == true && appCaches["uc-secret"]?.fact == "Looks private", "a private-looking item may be ticked by the user")
        let output = items(model, "node-modules")
        try check(output["nm-idle"]?.startsTicked == true && output["nm-active"]?.startsTicked == false, "an active project's build output starts unticked")
        try check(output["nm-idle"]?.fact == "Idle for 41 days" && output["nm-active"]?.fact == "In use · edited today", "facts: \(output.mapValues(\.fact))")
        let expected = CleanCatalog.Screen.allCases.flatMap { screen in
            (CleanCatalog.cards[screen] ?? []).flatMap { card in clean.ownClean(in: Set(card.categoryIDs)).candidateIDs }
        }
        let every = [model, caches, CleanReviewPanesModel(clean: clean, screen: .filesTrash)].reduce(into: Set<String>()) { $0.formUnion($1.startTicked) }
        try check(every == Set(expected), "the sheet starts from exactly what each row's Clean removes (AC11)")
        try check(clean.selection == selection, "the sheet never touches the Clean state's own selection")
    }

    /// CS3 and the consent rule: unique paths, a mark when overlap was removed, nothing above an unticked Review item.
    private static func footerCountsUniquePaths() async throws {
        let (clean, cleanup) = await make()
        defer { cleanup() }
        let developer = CleanReviewPanesModel(clean: clean, screen: .developer)
        let both = developer.footer(for: "cargo", ticked: ["cargo-1", "cargo-2"])
        try check(both.count == 1 && both.totals.bytes == 300 && both.totals.lostOverlap, "a nested path counts once: \(both.totals)")
        try check(both.amount == CleanCopy.bytes(300) && both.summary == "1 item · \(CleanCopy.bytes(300))" && both.categoryName == "Rust packages",
                  "the footer names the unique total and the plain category: \(both.summary) in \(both.categoryName)")
        try check(both.candidateIDs == ["cargo-1", "cargo-2"], "Clean is asked for the ticked IDs; core merges the overlap")
        let one = developer.footer(for: "cargo", ticked: ["cargo-2"])
        try check(one.count == 1 && one.totals.bytes == 50 && !one.totals.lostOverlap && one.amount == CleanCopy.bytes(50), "one item, exact")
        let none = developer.footer(for: "cargo", ticked: [])
        try check(none.count == 0 && none.amount == nil && none.cleanTitle == "Clean…" && none.summary == "Nothing ticked", "nothing ticked reads as nothing")
        try check(developer.footer(for: "cargo", ticked: ["uc-1", "no-such-id"]).count == 0, "ticks of other categories and unknown IDs never count")
        let caches = CleanReviewPanesModel(clean: clean, screen: .cachesLogs)
        try check(caches.footer(for: "user-logs", ticked: ["ul-1"]).count == 0, "a path above an unticked Review item is left out, as core leaves it out")
        try check(caches.footer(for: "user-logs", ticked: ["ul-1", "q-1"]).count == 0,
                  "a Review item ticked in another category does not run with this Clean (CS2), so the path above it stays out")
        try check(caches.footer(for: "quarantine", ticked: ["q-1"]).count == 1 && caches.footer(for: "quarantine", ticked: ["q-1"]).totals.bytes == 50,
                  "ticking the Review item itself, in its own category, is the user's choice")
        try check(developer.footer(for: "go-cache", ticked: ["gc-1"]).count == 0, "an unticked Review item of another screen blocks the path above it too")
        let held = caches.footer(for: "user-caches", ticked: ["uc-kept", "uc-1"])
        try check(held.candidateIDs == ["uc-1"], "a Kept item never reaches Clean even if its ID is in the ticks: \(held.candidateIDs)")
    }

    /// SC3: a report-only category lists its size, no checkbox, nothing to clean.
    private static func reportOnlyHasNoCheckbox() async throws {
        let (clean, cleanup) = await make()
        defer { cleanup() }
        let model = CleanReviewPanesModel(clean: clean, screen: .developer)
        let ollama = model.items(in: "ollama-models")
        try check(!ollama.isEmpty && ollama.allSatisfy { !$0.showsCheckbox && !$0.canTick && !$0.startsTicked }, "report only: listed, no checkbox, not ticked")
        let footer = model.footer(for: "ollama-models", ticked: ["ollama-1"])
        try check(footer.isReportOnly && footer.candidateIDs.isEmpty && footer.count == 0, "nothing to clean in a report-only category")
        try check(model.note(for: "ollama-models")?.hasPrefix("Report only") == true, "the pane says so in a sentence")
        try check(model.groups.last?.isReportOnly == true && model.groups.last?.id == "models", "a group with only report-only findings is listed last")
        try check(items(model, "node-modules").values.allSatisfy(\.showsCheckbox), "an ordinary category has checkboxes")
        try check(!model.startTicked.contains("ollama-1"), "report-only items never start ticked")
    }

    /// RV1: the chosen group fills the second pane and the chosen category the third; the sheet opens on the largest.
    private static func choosingChangesThePanes() async throws {
        let (clean, cleanup) = await make()
        defer { cleanup() }
        let model = CleanReviewPanesModel(clean: clean, screen: .developer)
        try check(model.groups.map(\.id) == ["out", "pkg", "pnpm", "npx-packages", "ed", "xc", "simulators", "xcode-previews", "homebrew", "agent-versions", "test-browsers", "tools", "android-sdk", "models"],
                  "groups are ranked by what their Clean removes, then the catalogue's order, report only last: \(model.groups.map(\.id))")
        try check(model.defaultGroupID(preferred: nil) == "out" && model.defaultGroupID(preferred: "pkg") == "pkg" && model.defaultGroupID(preferred: "nope") == "out",
                  "opens on the asked group, else the largest")
        let out = model.categories(in: "out"), pkg = model.categories(in: "pkg")
        try check(out.map(\.id) == ["node-modules", "rust-targets"] && pkg.map(\.id) == ["cargo", "go-cache"], "a group lists the categories found in it: \(out.map(\.id)) \(pkg.map(\.id))")
        try check(out.first?.name == "JavaScript project folders" && out.first?.tool == "node-modules" && out.last?.name == "Rust build files",
                  "plain name first, tool name beside it")
        try check(model.defaultCategoryID(in: "out") == "rust-targets", "the category with the most to clean opens first")
        try check(Set(model.items(in: "node-modules").map(\.id)) == ["nm-idle", "nm-active"] && model.items(in: "rust-targets").map(\.id) == ["rt-idle"],
                  "choosing a category changes the items")
        try check(out.last?.amount == CleanCopy.bytes(900) && model.groups.first?.amount == CleanCopy.bytes(1400),
                  "pane amounts are what each Clean removes: the active project is not in them (CR6): \(out.map(\.amount)) \(model.groups.first?.amount ?? "")")
        try check(model.items(in: "no-such-category").isEmpty && model.categories(in: "no-such-group").isEmpty, "unknown IDs show nothing")
    }

    /// RV3, CS3, CS4: the confirmation names the footer's own count and size, and the IDs it stages are the ones core keeps: the
    /// engine's preview of them leaves nothing out and totals what the footer says.
    private static func theConfirmationNamesWhatTheFooterNames() async throws {
        let (clean, engine, cleanup) = await makeWithEngine()
        defer { cleanup() }
        let caches = CleanReviewPanesModel(clean: clean, screen: .cachesLogs)
        // The sheet's whole screen ticked, as it starts, plus the Review item of another category.
        let sheetTicks = caches.startTicked.union(["ul-1", "q-1"])
        let footer = caches.footer(for: "user-logs", ticked: sheetTicks)
        try check(footer.candidateIDs.isEmpty && footer.count == 0, "the covered path is out of the footer and out of what Clean is asked for: \(footer.candidateIDs)")
        // What the old hand-over did: rebuild the footer from this category's IDs alone. It must read the same as the sheet's.
        let rebuilt = caches.footer(for: "user-logs", ticked: footer.candidateIDs)
        try check(rebuilt == footer, "a footer rebuilt from the handed-over IDs equals the sheet's footer")
        let developer = CleanReviewPanesModel(clean: clean, screen: .developer)
        let cargo = developer.footer(for: "cargo", ticked: developer.startTicked.union(["cargo-1", "cargo-2", "uc-1", "q-1"]))
        let scope = cargo.scope
        try check(scope.items == cargo.count && scope.bytes == cargo.totals.bytes && scope.categoryIDs == ["cargo"] && scope.candidateIDs == ["cargo-1", "cargo-2"],
                  "the scope carries the footer's count, size and IDs: \(scope)")
        let base = ConfirmationCopy(title: "Move to Trash?", message: "Put Back can restore it.", confirmLabel: "Move to Trash", isDestructive: false)
        let copy = CleanCardsConfirmation.copy(base, scope: scope)
        let amount = CleanFigure.amount(scope.bytes, mark: scope.mark).replacingOccurrences(of: " ", with: "\u{00A0}")
        try check(copy.message.hasPrefix("\(CleanCopy.items(cargo.count)) · \(amount) from Rust packages."), "the confirmation reads the footer's numbers: \(copy.message)")
        let preview = try await engine.cleanPreview(Array(scope.candidateIDs), mode: clean.deleteMode)
        try check(preview.excluded.filter { $0.blocksReview || $0.isProtected }.isEmpty && preview.bytesSelected == 300,
                  "the engine keeps every staged item and totals the footer's size: \(preview.bytesSelected)")
    }
}
