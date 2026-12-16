import Foundation
import TinyEngine

/// Smart Clean's cards against the fake engine (SL3–SL7, AC-H8): one selection store, the
/// start selection, a click and Review ticks, the order, the skipped line, the ring and the inert face. Nothing is removed.
@MainActor enum SmartCleanCardsTests {
    private typealias T = CleanTests

    static func run() async throws {
        try await theStartSelectionFollowsTheRules()
        try await buildOutputCardsInTheOldSmartClean()
        try await aClickTogglesTheCardAndEveryFigureFollows()
        try await reviewTicksMakeACardPartial()
        try await cardsKeepTheirOrderAndEmptyOnesCollapse()
        try await theRingHasOneArcPerSelectedFamily()
        try await nothingSelectedReadsPickACard()
        try await reportOnlyIsNeverInAFigure()
        try columnsAndBarMarks()
        try await cleanedCardsStaySkippedOnesAreNamedAndReviewAgrees()
        try await skippedGroupsShareOneLine()
        try await groupsMacOSRefusedAreNamed()
        try await emptyGroupsAreListedWithWhy()
        print("PASS: 13 SmartCleanCards checks (every scanned group with nothing to clean listed under the groups found with why and never one the scan did not look at, the old Project Output and Recent Projects cards with the Projects switch off, a group whose read macOS refused is named with its card, never one that found something or is held by an open app, at most five columns of 180 pt, bar marks on one row or dropped, SL6 start selection, click toggles figure/reading/bar/ring, Review ticks give x of y, stable order and no Nothing found line, three-family ring without Other, Pick a card, report only never counted, cleaned cards stay with their word, open apps' groups in one Quit line by Dock name)")
    }

    // MARK: Fixtures

    private static func item(_ id: String, _ size: UInt64, _ path: String, risk: FfiRisk = .safe) -> FfiCleanCandidate {
        T.candidate(id, risk: risk, size: size, path: path)
    }

    /// App Caches and Package Caches rebuild themselves; Project Output has an idle and an active project; Old Agent Versions holds an old Codex version
    /// (unselected) and an old agent release (selected); Old Downloads, the Trash and Android SDK (here a prune, an "up to") start unselected; the dyld
    /// cache is report only.
    private static func universe() -> [FfiCleanCategory] {
        [
            T.category("user-caches", candidates: [item("uc-1", 100, "/c/a/one"), item("uc-2", 200, "/c/a/two")]),
            T.category("cargo", candidates: [item("cargo-1", 300, "/d/cargo")]),
            T.category("node-modules", risk: .review, candidates: [item("nm-idle", 500, "/p/idle/node_modules"),
                                                                  item("nm-active", 700, "/p/active/node_modules", risk: .review)]),
            T.category("codex-releases", risk: .review, candidates: [item("cx-1", 4000, "/h/codex", risk: .review)], comesBack: .redownload),
            T.category("agent-releases", candidates: [item("ar-1", 50, "/h/agent-releases")], comesBack: .redownload),
            T.category("android-sdk", risk: .review, desktop: .removeWithTool, candidates: [item("sdk-1", 5000, "/u/Library/Android/sdk/system-images", risk: .review)],
                       comesBack: .redownload, prunes: true),
            T.category("system-simulator-caches", desktop: .reportOnly(reason: .needsAdministrator),
                       candidates: [item("dyld", 9000, "/Library/Developer/CoreSimulator/Caches/dyld")]),
            T.category("downloads-old", risk: .review, candidates: [item("dl-1", 2000, "/u/dl", risk: .review)], comesBack: .trashOnly),
            T.category("trash", risk: .destructive, desktop: .emptyTrash, candidates: [item("trash-1", 3000, "/u/.Trash")], comesBack: .notRecoverable),
            T.category("browser-caches", candidates: []),
        ]
    }

    private static func scanned(_ categories: [FfiCleanCategory]? = nil) async -> (CleanState, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(categories ?? universe())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, cleanup)
    }

    private static let disk = SmartCleanDisk(capacity: 100_000, free: 10_000)

    private static func results(_ clean: CleanState) -> SmartCleanResults {
        SmartCleanResults.make(clean: clean, basis: clean.headroomBasis, disk: disk, xcode: .absent, appName: .processNames)
    }

    private static func card(_ results: SmartCleanResults, _ id: String) -> SmartCleanCard? { results.cards.first { $0.id == id } }

    private static func required(_ results: SmartCleanResults, _ id: String) throws -> SmartCleanCard {
        guard let card = card(results, id) else { throw CheckFailure(message: "no card \(id): \(results.cards.map(\.id))") }
        return card
    }

    // MARK: Checks

    private static func theStartSelectionFollowsTheRules() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let shown = results(clean)
        let marks = Dictionary(uniqueKeysWithValues: shown.cards.map { ($0.id, $0.mark) })
        try check(marks["user-caches"] == .on && marks["pkg"] == .on, "SL6: kinds that rebuild themselves start selected: \(marks)")
        try check(marks["out"] == nil && marks["recent"] == nil && !clean.selection.contains("nm-idle"),
                  "with the Projects page on, Smart Clean has no Project Output or Recent Projects card and ticks no project folder: \(marks)")
        try check(marks["agent-versions"] == .mixed && clean.selection.contains("ar-1") && !clean.selection.contains("cx-1"),
                  "SL6/HC13: a Safe old agent release starts ticked, an old Codex version does not, so Old Agent Versions starts partial")
        try check(marks["downloads-old"] == .off && marks["trash"] == .off, "SL6: your files and the Trash start unselected")
        let ai = try required(shown, "agent-versions")
        try check(ai.figure == CleanFigure(bytes: 50).text && ai.of == "of \(CleanFigure(bytes: 4_050).text)", "SL5: the partial card reads x of y")
        try check(ai.accessibilityValue == "partly ticked" && card(shown, "pkg")?.accessibilityValue == "ticked"
                  && card(shown, "trash")?.accessibilityValue == "not ticked", "VoiceOver reads a checkbox with its mixed state")
        let caches = try required(shown, "user-caches")
        try check(caches.accessibilityLabel.hasPrefix("App Caches, "), "the card's name is the spec's group name")
    }

    private static func aClickTogglesTheCardAndEveryFigureFollows() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let before = results(clean)
        try check(before.button == .clean(CleanFigure(bytes: 300 + 300 + 50)), "the button is the selection: \(before.button)")
        try check(before.reading?.freeAfterClean == 10_000 + 650, "Free after Clean follows the selection")
        let downloads = try required(before, "downloads-old")
        clean.toggle(card: downloads.id)
        let after = results(clean)
        try check(card(after, "downloads-old")?.mark == .on, "a click selects the card")
        // HC32: Old Downloads goes to the Trash; the button is the selected cards added up, so it counts, but Free after Clean does not.
        try check(after.selection.totals.bytes == 650 + 2_000 && after.button == .clean(CleanFigure(bytes: 2_650)),
                  "the button is the sum of the selected cards, Trash-bound included: \(after.button)")
        try check(after.reading?.freeAfterClean == 10_000 + 650 && after.reading?.trashBytes == 2_000,
                  "Free after Clean ignores the Trash-bound card; the bar names it apart")
        try check(after.arcs.map(\.ids) == [["cachesLogs"], ["developer"], ["filesTrash"]], "its family gains an arc: \(after.arcs.map(\.ids))")
        clean.toggle(card: downloads.id)
        try check(card(results(clean), "downloads-old")?.mark == .off && results(clean).button == before.button, "a second click clears it")
        let caches = try required(before, "user-caches")
        clean.toggle(card: caches.id)
        try check(card(results(clean), "user-caches")?.mark == .off && clean.selection.isDisjoint(with: ["uc-1", "uc-2"]) && clean.selection.contains("cargo-1"),
                  "a click on a selected card clears all its items and no other card's")
        clean.toggle(card: caches.id)
        try check(clean.selection.isSuperset(of: ["uc-1", "uc-2", "cargo-1"]) && results(clean).button == before.button, "a second click selects them again")
    }

    /// The build-output cards a folder's Smart Clean still shows (switch off reaches them). With the Projects switch off, Project Output (idle projects) and Recent
    /// Projects (projects in use) are cards of their own over the same categories.
    private static func buildOutputCardsInTheOldSmartClean() async throws {
        ProjectsPageSwitch.override = false
        defer { ProjectsPageSwitch.override = nil }
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let before = results(clean)
        let marks = Dictionary(uniqueKeysWithValues: before.cards.map { ($0.id, $0.mark) })
        try check(marks["out"] == .on && marks["recent"] == .on,
                  "Project Output and Recent Projects both start whole (owner, 2026-12-02, superseding HC29's unselected start): \(marks)")
        let output = try required(before, "out")
        try check(output.figure == CleanFigure(bytes: 500).text && output.of == nil && card(before, "recent")?.figure == CleanFigure(bytes: 700).text,
                  "FG4: each card's figure is what its click takes, never the other card's projects: \(output.figure) \(output.of ?? "")")
        try check(output.accessibilityLabel.hasPrefix("Project Output, "), "the card's name is the spec's group name")
        try check(before.cards.map(\.id) == ["android-sdk", "agent-versions", "trash", "downloads-old", "recent", "out", "user-caches", "pkg"], "SL4: largest found first")
        try check(before.button == .clean(CleanFigure(bytes: 300 + 300 + 500 + 700 + 50)), "the button is the selection: \(before.button)")
        try check(before.arcs.map(\.bytes) == [300, 1_550], "each arc is its family's selected bytes")
        clean.toggle(card: "recent")
        try check(!clean.selection.contains("nm-active") && clean.selection.contains("nm-idle"), "clearing Recent Projects keeps Project Output")
        clean.toggle(card: output.id)
        try check(card(results(clean), "out")?.mark == .off && !clean.selection.contains("nm-idle"), "a click on a selected card clears all its items")
        clean.toggle(card: output.id)
        try check(clean.selection.contains("nm-idle") && !clean.selection.contains("nm-active"), "Project Output never takes an active project")
        clean.toggle(card: "recent")
        try check(clean.selection.contains("nm-active") && card(results(clean), "recent")?.mark == .on && card(results(clean), "out")?.mark == .on,
                  "one click on Recent Projects takes the active project and leaves Project Output as it was")
        clean.toggle(card: "recent")
        try check(!clean.selection.contains("nm-active") && clean.selection.contains("nm-idle"), "clearing Recent Projects keeps Project Output")
        clean.setTicks(in: ["node-modules"], to: ["nm-idle", "nm-active"])
        try check(card(results(clean), "recent")?.mark == .on, "ticking the active project in Review selects Recent Projects")
    }

    private static func reviewTicksMakeACardPartial() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        clean.setTicks(in: ["user-caches"], to: ["uc-2"])
        let user = try required(results(clean), "user-caches")
        try check(user.mark == .mixed && user.figure == CleanFigure(bytes: 200).text && user.of == "of \(CleanFigure(bytes: 300).text)",
                  "a Review untick makes the card partial: \(user.figure) \(user.of ?? "")")
    }

    private static func cardsKeepTheirOrderAndEmptyOnesCollapse() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let order = results(clean).cards.map(\.id)
        try check(order == ["android-sdk", "agent-versions", "trash", "downloads-old", "user-caches", "pkg"], "SL4: largest found first: \(order)")
        for card in results(clean).cards { clean.toggle(card: card.id) }
        try check(results(clean).cards.map(\.id) == order, "no card moves when the selection changes")
        try check(results(clean).skippedLine == nil, "groups with nothing found get no card and no line under the table")
    }

    private static func theRingHasOneArcPerSelectedFamily() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let shown = results(clean)
        try check(shown.arcs.map(\.ids) == [["cachesLogs"], ["developer"]] && shown.arcs.allSatisfy { !$0.isOther && $0.hue != nil },
                  "SL7: one arc per family with a selection, in its tone, no Other: \(shown.arcs.map(\.ids))")
        try check(shown.arcs.map(\.bytes) == [300, 350] && shown.arcs.reduce(0) { $0 + $1.bytes } == shown.selection.totals.bytes,
                  "each arc is its family's selected bytes and they add up to the button")
    }

    private static func nothingSelectedReadsPickACard() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        for card in results(clean).cards where card.isSelected { clean.toggle(card: card.id) }
        let shown = results(clean)
        try check(shown.button == .pick && shown.button.title == "Pick a card" && shown.button.detail == nil && shown.button.inertReason != nil,
                  "SL7: nothing selected: Pick a card, inert, with a reason for its tooltip")
        try check(shown.arcs.isEmpty && shown.reading?.freeAfterClean == 10_000, "no arcs, nothing after Clean")
        let (empty, cleanupEmpty) = await scanned([])
        defer { cleanupEmpty() }
        try check(results(empty).button == .scan && results(empty).cards.isEmpty, "nothing found at all: the button scans again")
    }

    private static func reportOnlyIsNeverInAFigure() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let shown = results(clean)
        try check(!shown.cards.contains { $0.id == "xc" }, "the report-only dyld cache has no card")
        try check(!clean.selection.contains("dyld"), "nor is it selected")
        clean.setTicks(in: ["system-simulator-caches"], to: ["dyld"])
        try check(results(clean).selection == shown.selection, "a tick cannot put it in the button")
        // HC32: a prune's card (Android SDK here) starts unselected; selecting it adds its ceiling, so the button reads "up to".
        try check(card(shown, "android-sdk")?.mark == .off && !clean.selection.contains("sdk-1"), "the prune starts unselected (HC13)")
        clean.toggle(card: "android-sdk")
        try check(clean.selection.contains("sdk-1") && results(clean).button == .clean(CleanFigure(bytes: 650 + 5_000, mark: .upTo)),
                  "the prune selected: the button adds its up to: \(results(clean).button)")
    }

    /// SL8, CS5: a cleaned card stays, dimmed, with its result word; a group skipped because its app is open is never "Nothing found";
    /// what was ticked runs through the round button.
    private static func cleanedCardsStaySkippedOnesAreNamedAndReviewAgrees() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(universe().filter { $0.id != "browser-caches" }
                                   + [T.category("browser-caches", status: .appRunning(app: "Google Chrome"))])
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let before = results(clean)
        try check(before.skippedLine == "Quit Google Chrome to scan Browser Caches." && card(before, "browser-caches") == nil,
                  "an open app's group is named under the cards: \(String(describing: before.skippedLine))")
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: ["uc-1", "uc-2"])
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        let results = preview.items.map { FfiRemovalResult(candidateId: $0.candidateId, categoryId: $0.categoryId, path: $0.path, sizeBytes: $0.sizeBytes,
                                                           outcome: .deleted, extent: .removed, bytesFreed: $0.sizeBytes) }
        var report = T.removal(results.map(\.outcome))
        report.results = results
        await engine.answerRemoval(with: report)
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        let after = Self.results(clean)
        let caches = card(after, "user-caches")
        try check(caches == nil, "a card whose items a run all took is not drawn: \(String(describing: caches))")
        let empty = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).empty
        try check(empty.first { $0.id == "user-caches" }?.reason == .cleaned, "it is listed as cleaned: \(empty)")
    }

    /// SL4a, HC35–HC37: every open app's groups share one line, apps by their Dock name, lists joined "A, B and C".
    private static func skippedGroupsShareOneLine() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(universe().filter { !["browser-caches", "user-caches", "downloads-old"].contains($0.id) }
                                   + [T.category("browser-caches", status: .appRunning(app: "Code")),
                                      T.category("user-caches", status: .appRunning(app: "codex")),
                                      T.category("downloads-old", status: .appRunning(app: "Code"))])
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let names = OpenAppName { $0 == "Code" ? "Visual Studio Code" : nil }
        let line = SmartCleanResults.make(clean: clean, basis: clean.headroomBasis, disk: disk, xcode: .absent, appName: names).skippedLine
        try check(line == "Quit Codex and Visual Studio Code to scan App Caches, Browser Caches and Old Downloads.",
                  "one line for two apps and three groups: \(String(describing: line))")
        try check(SmartCleanCards.list(["A"]) == "A" && SmartCleanCards.list(["A", "B"]) == "A and B"
                  && SmartCleanCards.list(["A", "B", "C"]) == "A, B and C", "lists join as A, B and C")
        let vscode = [(executable: URL?(URL(fileURLWithPath: "/Applications/Visual Studio Code.app/Contents/MacOS/Code")),
                       bundle: URL?(URL(fileURLWithPath: "/Applications/Visual Studio Code.app")))]
        try check(OpenAppName.bundleName(of: "Code", in: vscode) == "Visual Studio Code", "the process Code reads as its bundle's name")
        try check(OpenAppName.bundleName(of: "codex", in: vscode) == nil && OpenAppName.processNames("codex") == "Codex",
                  "a process with no app bundle reads with a capital first letter")
    }

    /// UR-M4: a group that found nothing and lists unreadable paths is one macOS refused to read, said by its card's name; a group that found
    /// something, one with nothing and no unreadable path, and one held by an open app are not.
    private static func groupsMacOSRefusedAreNamed() async throws {
        let unreadable = [FfiUnreadablePath(path: "/Users/alice/Library/Safari", entries: 3, detail: "Operation not permitted")]
        var refused = T.category("browser-caches")
        refused.unreadable = unreadable
        var partlyRead = T.category("user-caches", candidates: [item("uc-1", 100, "/c/a/one")])
        partlyRead.unreadable = unreadable
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(universe().filter { !["browser-caches", "user-caches", "downloads-old", "cargo"].contains($0.id) }
                                   + [refused, partlyRead, T.category("downloads-old"), T.category("cargo", status: .appRunning(app: "Code"))])
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let layout = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
        try check(layout.refused == ["Browser Caches"], "only the group with nothing found and an unreadable path is refused: \(layout.refused)")
        try check(layout.skipped.map(\.app) == ["Code"] && layout.cards.contains { $0.id == "user-caches" }, "an open app's group and a group that found something are not")
        try check(LookSmartCleanStatus.leftOut(["Safari", "Mail"]) == "Safari and Mail were left out"
                  && LookSmartCleanStatus.leftOut(["Browser Caches"]) == "Browser Caches was left out" && LookSmartCleanStatus.leftOut([]) == nil,
                  "the words: joined as the app joins lists, was for one and were for several, nothing for none")
        let (calm, calmEngine, _, calmCleanup) = T.make()
        defer { calmCleanup() }
        await calmEngine.useCategories(universe())
        await calm.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(SmartCleanCards.make(clean: calm, basis: calm.cachedHeadroomBasis).refused.isEmpty, "with nothing refused the layout is as before")
    }

    /// Owner, 2026-12-11 (replaces HC34): every scanned group with nothing a tick takes is listed under the groups found, in the catalogue's
    /// order, with why; a group the scan has no result for is not, and nothing the table counts or ticks changes.
    private static func emptyGroupsAreListedWithWhy() async throws {
        var refused = T.category("font-quicklook-caches")
        refused.unreadable = [FfiUnreadablePath(path: "/Users/alice/Library/Caches/com.apple.FontRegistry", entries: 3, detail: "Operation not permitted")]
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(universe() + [T.category("chat-caches", status: .appRunning(app: "Slack")), refused,
                                                T.category("homebrew", status: .failed(detail: "brew exited 1"))])
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let layout = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
        try check(layout.empty.map(\.id) == ["browser-caches", "chat", "font-quicklook-caches", "xc", "homebrew"],
                  "the scanned groups with nothing to clean, in the catalogue's order, and no group without a result: \(layout.empty.map(\.id))")
        try check(layout.empty.map(\.reason) == [.nothingFound, .held(app: "Slack"), .unread, .needsAdministrator, .failed],
                  "each with why: \(layout.empty.map(\.reason))")
        try check(Set(layout.cards.map(\.id)).isDisjoint(with: layout.empty.map(\.id)), "a group is found or empty, never both")
        let names = OpenAppName { $0 == "Slack" ? "Slack" : nil }
        let shown = SmartCleanRefreshResults.make(clean: clean, appName: names)
        try check(shown.empty.map(\.reason) == ["Nothing found", "Quit Slack to scan", "Could not be read", "Needs an administrator", "Scan failed"]
                  && shown.empty.map(\.name) == ["Browser Caches", "Chat & Streaming", "Font & Quick Look", "Xcode & Simulators", "Homebrew"],
                  "the rows' words: \(shown.empty)")
        try check(shown.rows.map(\.id) == layout.cards.map(\.id) && shown.footer.hasPrefix("\(shown.selectedCount) of \(layout.cards.count) selected"),
                  "the table's rows, its tick-all and its count stay the groups found: \(shown.footer)")
        let found = T.category("trash", candidates: [item("t-1", 0, "/u/.Trash")])
        try check(SmartCleanCards.emptyReason([], heldBy: nil, gone: []) == nil, "no result for the group: nothing is said")
        try check(SmartCleanCards.emptyReason([found], heldBy: nil, gone: []) == .nothingToClean, "something there that no tick takes")
        try check(SmartCleanCards.emptyReason([found], heldBy: nil, gone: ["t-1"]) == .cleaned, "all of it already removed")
        try check(SmartCleanCards.emptyReason([found], heldBy: "Finder", gone: []) == .held(app: "Finder"), "an open app wins over what is there")
    }

    /// Owner, 2026-11-06: at most five columns of at least about 180 pt; the bar's marks share one row and are dropped, never stacked.
    private static func columnsAndBarMarks() throws {
        try check(SmartCleanCards.columns(width: 100) == 1 && SmartCleanCards.columns(width: 736) == 3 && SmartCleanCards.columns(width: 2400) == 5,
                  "1 column when narrow, 3 at the 1024 pt window, never more than 5")
        let mark = { (id: String, x: Double, leftwards: Bool) in HeadroomMarks.Mark(id: id, x: x, width: 80, leftwards: leftwards) }
        let roomy = HeadroomMarks.fit([mark("After Clean", 400, true), mark("Free now", 500, false)], in: 1000)
        try check(roomy == [.init(id: "After Clean", leftwards: true), .init(id: "Free now", leftwards: false)], "with room each mark takes its side")
        let tight = HeadroomMarks.fit([mark("After Clean", 940, true), mark("Free now", 960, false), mark("After emptying the Trash", 950, true)], in: 1000)
        try check(tight == [.init(id: "After Clean", leftwards: true)], "little free space: what cannot fit on the row is dropped: \(tight)")
        let turned = HeadroomMarks.fit([mark("Free now", 980, false)], in: 1000)
        try check(turned == [.init(id: "Free now", leftwards: true)], "a lone mark turns to the side that stays on the bar")
    }
}
