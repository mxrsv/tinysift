import Foundation
import TinyEngine

/// Smart Clean's Review panel model (AC-R3, AC-R4, RP10), against the fake engine. Nothing is
/// removed.
@MainActor enum CleanReviewPanelTests {
    private typealias T = CleanTests

    /// 2026-11-14 12:00 UTC.
    private static let now = Date(timeIntervalSince1970: 1_794_657_600)
    private static func ago(_ days: Int) -> Int64 { Int64(now.timeIntervalSince1970) - Int64(days) * 86_400 }

    static func run() async throws {
        try await theHeaderIsTheCardsFigureAndCount()
        try await theOldBuildOutputHeaderCounts()
        try await tickAllIsACardClick()
        try await aPanelTickMovesTheCardAndTheButton()
        try await heldAndReportOnlyAreNeverTicked()
        try await rowsSayFactsFirstAndTodayIsToday()
        try await oldProjectRowsSayFactsFirst()
        try await theTrashListsItsLargestItems()
        try await ticksWaitForARunningScan()
        try boxLinesNeverPromisePutBack()
        try theBoxSaysWhenCleanDeletesForGood()
        try aRowOffersAlwaysKeepAsTheOldRowDid()
        try foldersKeepTheirLastComponent()
        try await rowsShowWhatTheItemIs()
        try await aRefusedPathIsToldUnderItsSection()
        try await theModalDrawsAndWalksOneFlatOrder()
        try aCacheRowSaysItsOwnerAgeAndRoute()
        print("PASS: 16 CleanReviewPanel checks (a cache row names its owner or that none claims it, when it last changed and where Clean sends it, the old Project Output and Recent Projects rows say their facts first, the old Project Output, Xcode and Recent Projects panels with the Projects switch off, a refused path is told under its section with core's reason, a cache no app claims gets the Trash line, a row offers Always keep only where Rust gives a scope and it is not kept, off with the app's reason while the rules are held, the box says first when Clean deletes for good, once, and never when the items go to the Trash, row icons: a video's frame, a dataless file's Finder icon, a photo's thumbnail, a Finder icon, a runtime's symbol; figure and count equal the card's click, Tick all is a card click, a tick by hand counts in the total, a panel tick moves the card, the button and Free after Clean, held reads a trailing + and report only is never counted, sections and rows largest first, facts first and age 0 reads today, the Trash's five largest with dates and the rest, ticks lock while a scan runs, no Put Back, folders keep their last component)")
    }

    /// A cache row says who made it, how long it sat unchanged and where it goes, so a card mixing deleted and trashed items tells which is
    /// which (owner, 2026-12-11: "Review first" on every row told nothing).
    private static func aCacheRowSaysItsOwnerAgeAndRoute() throws {
        let claimed = T.candidate("bun", risk: .review, evidence: [.owningApp(name: "Bun"), .modified(at: ago(94))])
        let unclaimed = T.candidate("electron", risk: .review, evidence: [.owningAppUnknown, .modified(at: ago(0))])
        let undated = T.candidate("x", risk: .review, evidence: [.owningAppUnknown])
        let caches = T.category("user-caches", risk: .review, candidates: [claimed, unclaimed, undated])
        func fact(_ candidate: FfiCleanCandidate, _ mode: FfiDeleteMode?) -> String {
            CleanReviewPanesModel.fact(of: candidate, in: caches, now: now, idleDays: 7, mode: mode)
        }
        try check(fact(claimed, .permanent) == "Bun · Modified 94 days ago · Deleted for good", "a claimed cache is deleted for good: \(fact(claimed, .permanent))")
        try check(fact(claimed, .trash) == "Bun · Modified 94 days ago · To Trash", "the Trash setting moves it: \(fact(claimed, .trash))")
        try check(fact(unclaimed, .permanent) == "No app claims it · Modified today · To Trash", "an unclaimed cache goes to the Trash in either mode: \(fact(unclaimed, .permanent))")
        try check(fact(undated, nil) == "No app claims it", "no date and no mode: the owner alone, never Review first: \(fact(undated, nil))")
    }

    // MARK: Fixtures

    private nonisolated static let home = "/Users/alice"
    private static let downloads = "\(home)/Downloads"

    private static func item(_ id: String, _ size: UInt64, _ path: String, risk: FfiRisk = .safe, evidence: [FfiEvidence] = []) -> FfiCleanCandidate {
        T.candidate(id, risk: risk, size: size, path: path, evidence: evidence)
    }

    private static func trashEvidence() -> [FfiEvidence] {
        [.trashEntry(name: "Screen Recording.mov", bytes: 2_310, addedAt: ago(12)), .trashEntry(name: "Xcode_26.1.xip", bytes: 1_420, addedAt: ago(9)),
         .trashEntry(name: "obs-backup.zip", bytes: 812, addedAt: nil), .trashEntry(name: "node_modules", bytes: 406, addedAt: ago(0)),
         .trashEntry(name: "photos", bytes: 388, addedAt: ago(5)), .trashEntry(name: "notes.txt", bytes: 20, addedAt: ago(1)),
         .trashEntry(name: "a.txt", bytes: 10, addedAt: ago(2)), .trashRest(count: 3, bytes: 30)]
    }

    private static func universe() -> [FfiCleanCategory] {
        let idle = [FfiEvidence.manifestModified(file: "package.json", at: ago(41)), .lastCommit(at: ago(45))]
        let active = [FfiEvidence.manifestModified(file: "package.json", at: ago(0)), .lastCommit(at: ago(1))]
        var held = T.category("simulator-devices", status: .appRunning(app: "Simulator"))
        held.totalBytes = 900
        return [
            T.category("user-caches", candidates: [item("uc-1", 100, "/c/a/one"), item("uc-2", 200, "/c/a/two")]),
            T.category("downloads-old", risk: .review, candidates: [
                item("dl-old", 1_180, "\(downloads)/livestream.mkv", risk: .review, evidence: [.lastOpened(at: ago(41))]),
                item("dl-new", 840, "\(downloads)/dataset.zip", risk: .review, evidence: [.modified(at: ago(0))]),
                item("dl-priv", 210, "\(downloads)/Tax return.zip", risk: .review, evidence: [.sensitive(reason: "tax"), .lastOpened(at: ago(60))]),
            ], comesBack: .trashOnly),
            T.category("trash", risk: .destructive, desktop: .emptyTrash, candidates: [item("trash-1", 5_396, "\(home)/.Trash", evidence: trashEvidence())],
                       comesBack: .notRecoverable),
            T.category("node-modules", risk: .review, candidates: [
                item("nm-idle", 500, "\(home)/Development/old-site/node_modules", evidence: idle),
                item("nm-kept", 300, "\(home)/Development/kept-site/node_modules", evidence: idle),
                item("nm-active", 700, "\(home)/Development/deck/node_modules", risk: .review, evidence: active)]),
            T.category("xcode-derived", candidates: [item("dd-1", 3_200, "\(home)/Library/Developer/Xcode/DerivedData/App-a"),
                                                     item("dd-2", 1_400, "\(home)/Library/Developer/Xcode/DerivedData/Kit-b")]),
            held,
            T.category("system-simulator-caches", desktop: .reportOnly(reason: .needsAdministrator),
                       candidates: [item("dyld", 12_700, "/Library/Developer/CoreSimulator/Caches/dyld")]),
        ]
    }

    private static func scanned() async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make(now: { now })
        await engine.useCategories(universe())
        await engine.configure { $0.addRule("\(home)/Development/kept-site") }
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, engine, cleanup)
    }

    private static func panel(_ clean: CleanState, _ id: String) throws -> CleanReviewPanelModel {
        guard let model = CleanReviewPanelModel(clean: clean, cardID: id, home: home) else { throw CheckFailure(message: "no panel for \(id)") }
        return model
    }

    private static func results(_ clean: CleanState) -> SmartCleanResults {
        SmartCleanResults.make(clean: clean, basis: clean.cachedHeadroomBasis, disk: SmartCleanDisk(capacity: 100_000, free: 10_000), xcode: .absent,
                               appName: .processNames)
    }

    private static func card(_ clean: CleanState, _ id: String) throws -> SmartCleanCard {
        guard let card = results(clean).cards.first(where: { $0.id == id }) else { throw CheckFailure(message: "no card \(id)") }
        return card
    }

    private static func section(_ model: CleanReviewPanelModel, _ id: String) throws -> CleanReviewPanelModel.Section {
        guard let section = model.sections.first(where: { $0.id == id }) else { throw CheckFailure(message: "no section \(id): \(model.sections.map(\.id))") }
        return section
    }

    // MARK: Checks

    /// AC-R3: the header's figure is the card's, and the count leaves out Kept, private, held and report-only items.
    private static func theHeaderIsTheCardsFigureAndCount() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        for card in results(clean).cards {
            let model = try panel(clean, card.id)
            try check(model.figure == card.available.text, "\(card.id): the header reads the card's figure: \(model.figure) vs \(card.available.text)")
        }
        let downloads = try panel(clean, "downloads-old")
        try check(downloads.count == "2 items", "the count is what a click takes: no private-looking file")
        try check(CleanReviewPanelModel(clean: clean, cardID: "out", home: home) == nil && CleanReviewPanelModel(clean: clean, cardID: "recent", home: home) == nil,
                  "with the Projects page on, Smart Clean has no Project Output or Recent Projects panel")
    }

    /// The build-output cards a folder's Smart Clean still shows (switch off reaches them). The counts of Project Output, Xcode and Recent Projects leave out a
    /// Kept project, a held simulator and a report-only cache.
    private static func theOldBuildOutputHeaderCounts() async throws {
        ProjectsPageSwitch.override = false
        defer { ProjectsPageSwitch.override = nil }
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let counts = try ["downloads-old", "out", "xc", "recent"].map { try panel(clean, $0).count }
        try check(counts == ["2 items", "1 folder", "2 items", "1 folder"],
                  "the count is what a click takes: no private-looking file, Kept project, held simulator or report-only cache: \(counts)")
    }

    /// RM5: the modal draws one flat list (what Clean can take first, then held, then report only) and the arrow keys walk that same
    /// list; the foot's tick-all takes what the card's click takes and reads `N of M`.
    private static func theModalDrawsAndWalksOneFlatOrder() async throws {
        // The build-output cards a folder's Smart Clean still shows (switch off reaches them).
        ProjectsPageSwitch.override = false
        defer { ProjectsPageSwitch.override = nil }
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let model = try panel(clean, "xc")
        // Whatever order the sections arrive in, tickable ones come first and each group keeps its order.
        let shuffled = Array(model.sections.reversed())
        let flat = CleanReviewPanelModel.flatOrder(shuffled)
        try check(flat.map(\.id) == ["xcode-derived", "system-simulator-caches", "simulator-devices"],
                  "the flat list puts the tickable section first, then the others in the order given: \(flat.map(\.id))")
        let drawn = flat.flatMap(\.rows).map(\.id)
        try check(drawn == ["dd-1", "dd-2", "dyld"],
                  "the drawn rows are the keyboard's rows, in one order: \(drawn)")
        try check(CleanReviewPanelModel.flatOrder(model.sections).map(\.id) == model.sections.map(\.id),
                  "the model's own order is already the modal's")
        let picked = try card(clean, "xc").selected.text
        try check(model.footer(ticked: clean.selection) == .init(mark: .on, text: "2 of 2 · \(picked)"),
                  "the foot reads what is ticked: \(model.footer(ticked: clean.selection))")
        model.toggleAll(in: clean)
        try check(clean.selection.isDisjoint(with: model.members) && model.footer(ticked: clean.selection).mark == .off,
                  "the foot's tick-all clears a fully ticked card")
        model.toggleAll(in: clean)
        try check(Set(model.tickAll).isSubset(of: clean.selection) && model.footer(ticked: clean.selection).mark == .on,
                  "and ticks it again, held and report-only rows left out")
    }

    /// AC-R3: Tick all takes exactly what a click on the card takes, and the footer reads it.
    private static func tickAllIsACardClick() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let model = try panel(clean, "downloads-old")
        try check(model.tickAll == clean.cachedHeadroomBasis.ownClean(in: ["downloads-old"]).candidateIDs && model.tickAll == ["dl-old", "dl-new"],
                  "Tick all is the card's click: \(model.tickAll)")
        try check(model.footer(ticked: clean.selection) == .init(mark: .off, text: "Tick all"), "nothing ticked reads Tick all")
        model.toggleAll(in: clean)
        let viaPanel = clean.selection
        let whole = try card(clean, "downloads-old")
        try check(model.footer(ticked: clean.selection) == .init(mark: .on, text: "2 of 2 · \(whole.selected.text)"),
                  "the footer reads N of M and the card's selected figure: \(model.footer(ticked: clean.selection))")
        model.toggleAll(in: clean)
        try check(clean.selection.isDisjoint(with: model.members), "Tick all again clears the card")
        clean.toggle(card: "downloads-old")
        try check(clean.selection == viaPanel, "a card click ticks exactly what Tick all ticked")
        try check(!clean.selection.contains("dl-priv"), "a private-looking file stays out of both")
    }

    /// AC-R2: a tick in the panel changes the card's figure, the round button and Free after Clean as the same tick on the card does.
    private static func aPanelTickMovesTheCardAndTheButton() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let model = try panel(clean, "downloads-old")
        let before = results(clean)
        guard let row = model.sections.first?.rows.first(where: { $0.id == "dl-old" }) else { throw CheckFailure(message: "no dl-old row") }
        model.toggle(row, in: clean)
        let after = results(clean)
        let partial = try card(clean, "downloads-old")
        try check(partial.mark == .mixed && partial.selectedBytes == 1_180 && partial.figure == partial.selected.text, "the card turns partial: \(partial)")
        try check(after.selection.totals.bytes == before.selection.totals.bytes + 1_180, "the round button's scope takes the file")
        try check(after.reading?.freeAfterEmptyingTrash != before.reading?.freeAfterEmptyingTrash, "the reading follows the tick (the file goes to the Trash)")
        try check(model.footer(ticked: clean.selection).text == "1 of 2 · \(partial.selected.text)", "the footer: \(model.footer(ticked: clean.selection))")
        let privateRow = model.sections.first?.rows.first { $0.id == "dl-priv" }
        try check(privateRow?.showsCheckbox == true && privateRow?.fact == "Looks private", "a private-looking file can be ticked by hand")
        if let privateRow { model.toggle(privateRow, in: clean) }
        try check(clean.selection.contains("dl-priv"), "a tick by hand takes it")
        let byHand = model.footer(ticked: clean.selection).text
        try check(byHand.hasPrefix("2 of 3 · "), "a tick by hand counts in the total too, never \"2 of 2\" past it: \(byHand)")
    }

    /// AC-R3, RP8: a held category reads a trailing + and has no checkbox; report only is listed, never ticked or counted.
    private static func heldAndReportOnlyAreNeverTicked() async throws {
        // The build-output cards a folder's Smart Clean still shows (switch off reaches them).
        ProjectsPageSwitch.override = false
        defer { ProjectsPageSwitch.override = nil }
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let model = try panel(clean, "xc")
        let held = try section(model, "simulator-devices")
        let report = try section(model, "system-simulator-caches")
        let derived = try section(model, "xcode-derived")
        try check(model.sections.map(\.id) == ["xcode-derived", "simulator-devices", "system-simulator-caches"],
                  "what Clean can take first, then what an app holds, report only last, whatever its size: \(model.sections.map(\.id))")
        let downloads = try panel(clean, "downloads-old")
        try check(derived.rows.map(\.id) == ["dd-1", "dd-2"] && downloads.sections.first?.rows.map(\.id) == ["dl-old", "dl-new", "dl-priv"],
                  "rows largest first")
        try check(held.amount.hasSuffix("+") && held.pool.isEmpty && held.note == CleanCopy.rowStatus(of: clean.categories.first { $0.id == "simulator-devices" }!),
                  "held: +, nothing to tick, today's sentence: \(held)")
        try check(report.rows.map(\.id) == ["dyld"] && report.rows.allSatisfy { !$0.showsCheckbox } && report.note?.hasPrefix("Report only") == true,
                  "report only: listed without checkboxes, one sentence: \(report)")
        try check(model.tickAll == ["dd-1", "dd-2"], "report only and held items are never in Tick all: \(model.tickAll)")
        try check(model.showsSectionHeaders && derived.rows.allSatisfy(\.showsCheckbox), "a card of several categories shows section headers")
        let toolled = derived.rows.map { $0.line(head: true) }
        try check(derived.rows.allSatisfy { $0.tool?.isEmpty == false && $0.line(head: true).hasPrefix($0.tool ?? "") && $0.line(head: false) == $0.fact }
                  && toolled.count == 2, "RM7: the modal's flat list names the tool first in a row's line, the panel's line is the fact alone: \(toolled)")
        try check(model.mark(of: derived, ticked: clean.selection) == .on, "Xcode build files rebuild themselves and start ticked")
        model.toggle(derived, in: clean)
        try check(model.mark(of: derived, ticked: clean.selection) == .off && clean.selection.isDisjoint(with: derived.members), "a section's tick clears it")
        model.toggle(derived, in: clean)
        try check(model.mark(of: derived, ticked: clean.selection) == .on, "and ticks it again")
        let single = try panel(clean, "downloads-old")
        try check(!single.showsSectionHeaders, "one category, no section header")
    }

    /// RP6: the fact comes first, then the folder; Kept has no checkbox; age 0 reads "today".
    private static func rowsSayFactsFirstAndTodayIsToday() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let downloads = try panel(clean, "downloads-old")
        let rows = Dictionary(uniqueKeysWithValues: (downloads.sections.first?.rows ?? []).map { ($0.id, $0) })
        try check(rows["dl-new"]?.fact == "Modified today" && rows["dl-old"]?.fact == "Not opened for 41 days", "facts: \(rows.mapValues(\.fact))")
        try check(rows.values.allSatisfy { $0.folder == nil && $0.line == $0.fact }, "every row sits in ~/Downloads, so no folder is shown")
        let every = CleanCatalog.smartCards.compactMap { CleanReviewPanelModel(clean: clean, cardID: $0.card.id, home: home) }
        try check(!every.flatMap(\.sections).flatMap(\.rows).contains { $0.fact.contains("0 days") }, "no row says 0 days")
    }

    /// The build-output cards a folder's Smart Clean still shows (switch off reaches them): Project Output and Recent Projects rows say their facts first.
    private static func oldProjectRowsSayFactsFirst() async throws {
        ProjectsPageSwitch.override = false
        defer { ProjectsPageSwitch.override = nil }
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let output = try panel(clean, "out")
        let kept = output.sections.flatMap(\.rows).first { $0.id == "nm-kept" }
        try check(kept?.fact == "Kept" && kept?.showsCheckbox == false, "a Kept project: no checkbox, its fact reads Kept: \(String(describing: kept))")
        let idle = output.sections.flatMap(\.rows).first { $0.id == "nm-idle" }
        try check(idle?.line == "Idle for 41 days · ~/Development/old-site", "fact first, then the folder: \(String(describing: idle?.line))")
        let recent = try panel(clean, "recent").sections.flatMap(\.rows)
        try check(recent.map(\.id) == ["nm-active"] && recent.first?.fact == "In use · edited today", "Recent Projects lists the project in use only")
        let every = CleanCatalog.smartCards.compactMap { CleanReviewPanelModel(clean: clean, cardID: $0.card.id, home: home) }
        try check(!every.flatMap(\.sections).flatMap(\.rows).contains { $0.fact.contains("0 days") }, "no row says 0 days")
    }

    /// RP10: the five largest with their added dates, the rest summed, and the count of top-level items.
    private static func theTrashListsItsLargestItems() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let model = try panel(clean, "trash")
        guard let trash = model.trash else { throw CheckFailure(message: "no Trash contents") }
        try check(trash.largest.map(\.name) == ["Screen Recording.mov", "Xcode_26.1.xip", "obs-backup.zip", "node_modules", "photos"],
                  "largest first, five of them: \(trash.largest.map(\.name))")
        try check(trash.largest.map(\.added) == ["Added 12 days ago", "Added 9 days ago", nil, "Added today", "Added 5 days ago"],
                  "added dates, today for 0, nothing without one: \(trash.largest.map(\.added))")
        try check(trash.largest.first?.path == "\(home)/.Trash/Screen Recording.mov", "an item's path sits in the Trash")
        try check(trash.rest == "5 more items" && trash.restSize == CleanCopy.bytes(60), "two more listed items and core's three: \(String(describing: trash.rest))")
        try check(model.count == "10 items", "the header counts the top-level items: \(String(describing: model.count))")
        try check(model.tickAll == ["trash-1"] && model.footer(ticked: clean.selection).mark == .off, "Include in Clean is the Trash card's selection, off at first")
        model.toggleAll(in: clean)
        let trashCard = try card(clean, "trash")
        try check(clean.selection.contains("trash-1") && trashCard.mark == .on, "Include in Clean selects the card")
    }

    /// RP12: while a scan runs the ticks are locked and say why.
    private static func ticksWaitForARunningScan() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        let model = try panel(clean, "downloads-old")
        try check(CleanReviewPanelModel.lockReason(clean) == nil, "nothing runs: the ticks work")
        await engine.holdDiscovery()
        let task = clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
        let before = clean.selection
        try check(CleanReviewPanelModel.lockReason(clean) == "Wait for the running scan or clean to finish.", "a scan runs: the ticks wait")
        model.toggleAll(in: clean)
        if let row = model.sections.first?.rows.first { model.toggle(row, in: clean) }
        try check(clean.selection == before, "a locked tick changes nothing")
        await engine.releaseDiscovery()
        await task?.value
    }

    /// AC-R4: no box line promises Put Back; every card has two or three lines.
    private static func boxLinesNeverPromisePutBack() throws {
        for mode in [FfiDeleteMode.permanent, .trash] {
            for entry in CleanCatalog.smartCards {
                let categories = entry.card.categoryIDs.map { T.category($0, prunes: $0 == "android-sdk") }
                let lines = CleanCopy.reviewFacts(cardID: entry.card.id, categories: categories, mode: mode, idleDays: 7)
                try check((2...3).contains(lines.count), "\(entry.card.id): two or three lines: \(lines.map(\.text))")
                try check(!lines.contains { $0.text.lowercased().contains("put back") }, "\(entry.card.id): no Put Back")
            }
        }
        let trash = CleanCopy.reviewFacts(cardID: "trash", categories: [], mode: .permanent, idleDays: 7)
        try check(trash.first?.cannotBeUndone == true && trash.dropFirst().allSatisfy { !$0.cannotBeUndone }, "the Trash's first line cannot be undone")
        try check(CleanCopy.reviewFacts(cardID: "out", categories: [], mode: .permanent, idleDays: 14).last?.text == "Only projects idle for more than 14 days.",
                  "Project Output names the setting's days")
        try check(CleanCopy.trashAdded(nil, now: now) == nil && CleanCopy.trashAdded(ago(1), now: now) == "Added 1 day ago", "added dates")
        // The archives warning stands only when the scan found archives (audit U4, 2026-11-24).
        let found = CleanCopy.reviewFacts(cardID: "xc", categories: [T.category("xcode-archives", candidates: [T.candidate("xa-1")])], mode: .permanent, idleDays: 7)
        let none = CleanCopy.reviewFacts(cardID: "xc", categories: [T.category("xcode-derived", candidates: [T.candidate("xd-1")]), T.category("xcode-archives", candidates: [])],
                                         mode: .permanent, idleDays: 7)
        try check(found.last?.text == CleanCopy.reviewArchivesLost && found.last?.cannotBeUndone == true, "archives found: the warning")
        // UR-M2's for-good line opens every permanent box; apart from it, no line warns when no archive was found.
        let rest = none.filter { $0.text != CleanCopy.reviewDeletesForGood }
        try check(rest.count == 2 && !rest.contains { $0.text == CleanCopy.reviewArchivesLost || $0.cannotBeUndone }, "no archives: no warning: \(none.map(\.text))")
    }

    /// UR-M2: the fact box opens with the for-good warning on a card whose items Clean deletes for good in the delete mode, once, and
    /// never on a card whose items go to the Trash.
    private static func theBoxSaysWhenCleanDeletesForGood() throws {
        let item = [T.candidate("x-1")]
        let rebuilt = [T.category("user-caches", candidates: item)]
        let yourFiles = [T.category("downloads-old", candidates: item, comesBack: .trashOnly)]
        let build = [T.category("node-modules", candidates: item, comesBack: .rebuild(command: "npm install"))]
        let tool = [T.category("homebrew", desktop: .removeWithTool, candidates: item, comesBack: .appRecreates)]
        let gone = [T.category("old-archives", desktop: .removeWithTool, candidates: item, comesBack: .notRecoverable)]
        let empty = [T.category("user-caches", candidates: [])]
        let words = CleanCopy.reviewDeletesForGood
        func facts(_ card: String, _ categories: [FfiCleanCategory], _ mode: FfiDeleteMode) -> [CleanReviewFact] {
            CleanCopy.reviewFacts(cardID: card, categories: categories, mode: mode, idleDays: 7)
        }
        func count(_ lines: [CleanReviewFact]) -> Int { lines.filter { $0.text == words }.count }

        let permanent = facts("caches", rebuilt, .permanent)
        try check(permanent.first == CleanReviewFact.warning(words) && count(permanent) == 1, "rebuilt items, Trash setting off: the warning is the first line")
        try check(count(facts("caches", rebuilt, .trash)) == 0, "rebuilt items, Trash setting on: no warning, the card keeps its own lines")
        try check(count(facts("downloads-old", yourFiles, .permanent)) == 0 && facts("downloads-old", yourFiles, .permanent).first?.text == CleanCopy.reviewMovesToTrash,
                  "a card that always moves to the Trash keeps its Trash line and says nothing about good")
        try check(count(facts("recent", build, .permanent)) == 1 && facts("recent", build, .permanent).first == CleanReviewFact.warning(words), "project output, Trash setting off")
        try check(count(facts("recent", build, .trash)) == 0, "project output, Trash setting on")
        try check(count(facts("homebrew", tool, .trash)) == 1, "a tool's own removal deletes for good in either mode")
        try check(count(facts("trash", [T.category("trash", desktop: .emptyTrash, candidates: item)], .permanent)) == 0
                  && facts("trash", [], .trash).first?.text == CleanCopy.reviewTrashForGood, "the Trash card keeps its one for-good line, no second")
        let lost = facts("old", gone, .trash)
        try check(count(lost) == 0 && lost.contains(CleanReviewFact.warning(CleanCopy.reviewNotRecoverable)), "a card already saying it cannot be undone gets no second line")
        // The archives line stands only when the scan found archives (audit U4): this Xcode card found one.
        let archives = facts("xc", rebuilt + [T.category("xcode-archives", candidates: [T.candidate("xa-1")])], .permanent)
        try check(archives.first == CleanReviewFact.warning(words) && archives.contains(CleanReviewFact.warning(CleanCopy.reviewArchivesLost)), "Xcode: the for-good line first, its archives line stays")
        try check(count(facts("caches", empty, .permanent)) == 0, "a category with nothing found deletes nothing")
        try check(count(facts("mixed", rebuilt + yourFiles, .permanent)) == 1, "a card with one for-good category says it")
        // mxrsv/tinysift#32: a cache no app claims goes to the Trash in either mode; the box says so within AC-R4's three lines.
        let unclaimed = T.candidate("u-1", evidence: [.owningAppUnknown])
        let onlyUnclaimed = facts("user-caches", [T.category("user-caches", candidates: [unclaimed])], .permanent)
        try check(count(onlyUnclaimed) == 0 && onlyUnclaimed.first?.text == CleanCopy.reviewUnclaimedToTrash,
                  "only unclaimed caches: no for-good line, the Trash line first: \(onlyUnclaimed.map(\.text))")
        let both = facts("user-caches", [T.category("user-caches", candidates: item + [unclaimed])], .permanent)
        try check(both.first == CleanReviewFact.warning(words) && both.dropFirst().first?.text == CleanCopy.reviewUnclaimedToTrash && both.count == 3,
                  "claimed and unclaimed: the for-good line, then the Trash line, three lines: \(both.map(\.text))")
        try check(!facts("user-caches", [T.category("user-caches", candidates: item + [unclaimed])], .trash).contains { $0.text == CleanCopy.reviewUnclaimedToTrash },
                  "with the Trash setting on everything moves: no Trash line")
        // build-review 2026-11-29: an old toolchain comes back only when you install it again.
        let toolchains = facts("tools", [T.category("nvm-versions", candidates: item, comesBack: .redownload)], .permanent)
        try check(toolchains.contains { $0.text == CleanCopy.reviewToolchainsByHand } && !toolchains.contains { $0.text.hasPrefix("Downloaded again") },
                  "Old Toolchains says how they come back: \(toolchains.map(\.text))")
    }

    /// mxrsv/tinysift#32, CE-A2: build output whose `deploy/` holds a program keypair is never offered; its section says so, with core's
    /// reason, and the rest of `target` is offered.
    private static func aRefusedPathIsToldUnderItsSection() async throws {
        // The build-output cards a folder's Smart Clean still shows (switch off reaches them).
        ProjectsPageSwitch.override = false
        defer { ProjectsPageSwitch.override = nil }
        let (clean, engine, _, cleanup) = T.make(now: { now })
        defer { cleanup() }
        let idle = [FfiEvidence.manifestModified(file: "Cargo.toml", at: ago(41)), .lastCommit(at: ago(45))]
        let reason = "deploy/ holds a program keypair, which is the program's id; a rebuild makes a new one"
        let project = "\(home)/Development/anchor-app/target"
        await engine.useCategories([
            T.category("rust-targets", risk: .review, candidates: [item("rt-debug", 900, "\(project)/debug", evidence: idle)],
                       comesBack: .rebuild(command: "cargo build"), refused: [FfiRefusedPath(path: "\(project)/deploy", reason: reason)]),
        ])
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let targets = try section(try panel(clean, "out"), "rust-targets")
        try check(targets.note == "1 path never offered: \(reason).", "the section names the refused path's reason: \(String(describing: targets.note))")
        try check(targets.rows.map(\.id) == ["rt-debug"] && targets.rows.allSatisfy(\.showsCheckbox), "the rest of target is offered and tickable")
        try check(targets.rows.first?.name == "anchor-app/target/debug", "a target's child names its project: \(targets.rows.first?.name ?? "")")
        // Core 05b841f: a transcript's row is its project, the session's ID beside it; one core could not name keeps its file's name.
        let transcripts = T.category("agent-transcripts", risk: .review, candidates: [
            item("tr-named", 120, "\(home)/.claude/projects/-Users-alice-Developer-app/0b4e1f2c-5d6e-4f70-8a9b-1c2d3e4f5a6b.jsonl", risk: .review,
                 evidence: [.modified(at: ago(30)), .agentProject(name: "app")]),
            item("tr-plain", 40, "\(home)/.claude/projects/-Users-alice-Developer-old/9f8e7d6c-5b4a-4321-8fed-cba987654321.jsonl", risk: .review,
                 evidence: [.modified(at: ago(30))])], comesBack: .trashOnly)
        let rows = CleanReviewPresentation.sections([transcripts], home: home).first?.blocks.flatMap(\.rows) ?? []
        try check(rows.first { $0.candidate.id == "tr-named" }?.name == "app"
                  && rows.first { $0.candidate.id == "tr-plain" }?.name == "9f8e7d6c-5b4a-4321-8fed-cba987654321.jsonl",
                  "the project names its row: \(rows.map(\.name))")
        try check(CleanReviewPresentation.sessionLabel(path: "/x/0b4e1f2c-5d6e-4f70-8a9b-1c2d3e4f5a6b.jsonl") == "session 0b4e1f2c", "the session's short ID")
        try check(SmartCleanCards.projectName(of: "\(project)/debug") == "anchor-app" && SmartCleanCards.projectName(of: "\(home)/Development/site/node_modules") == "site",
                  "the project is the folder above target, else the folder holding the output")
        let mixed = [FfiRefusedPath(path: "/a", reason: "Claude is running"), FfiRefusedPath(path: "/b", reason: "Claude is running"),
                     FfiRefusedPath(path: "/c", reason: "Cursor is running (pid 12)")]
        try check(CleanCopy.refusedNote(mixed) == "3 paths never offered: Claude is running (2), and 1 for other reasons.",
                  "several reasons: the most common, its count and the rest: \(CleanCopy.refusedNote(mixed) ?? "")")
        try check(CleanReviewPresentation.displayNames(["\(home)/.codex/sessions/2026/10/30", "\(home)/.codex/sessions/2026/11/02"])
                  == ["\(home)/.codex/sessions/2026/10/30": "2026/10/30", "\(home)/.codex/sessions/2026/11/02": "2026/11/02"], "a day folder keeps its date")
    }

    /// UR-M1: the row's `Always keep…` follows the old review row: absent without a scope or when kept, off with the reason when it cannot act.
    private static func aRowOffersAlwaysKeepAsTheOldRowDid() throws {
        let why = "A scan is running in Large Files."
        typealias Offer = CleanReviewKeepOffer
        try check(Offer.of(hasScope: true, isKept: false, canKeep: true, reason: why) == .available, "a keepable item offers the action")
        try check(Offer.of(hasScope: true, isKept: false, canKeep: false, reason: why) == .blocked(why), "while the rules are held: off, with the reason")
        try check(Offer.of(hasScope: false, isKept: false, canKeep: false, reason: why) == .none, "no scope from Rust (a link): nothing to offer")
        try check(Offer.of(hasScope: true, isKept: true, canKeep: false, reason: why) == .none, "kept already: its fact says Kept, no button")
    }

    /// AC-R7: a video shows a Quick Look frame, a `.zip` its Finder icon, a runtime with no file a symbol.
    private static func rowsShowWhatTheItemIs() async throws {
        try check(CleanReviewIcon.of(path: "/u/Downloads/demo.MOV") == .video("/u/Downloads/demo.MOV")
                  && CleanReviewIcon.of(path: "/u/Downloads/demo.MOV").source == .thumbnail("/u/Downloads/demo.MOV"), "a video: a Quick Look frame")
        try check(CleanReviewIcon.of(path: "/u/p.heic").source == .thumbnail("/u/p.heic") && CleanReviewIcon.of(path: "/u/p.heic").size == CleanReviewIcon.photoSize,
                  "a photo: a square thumbnail")
        try check(CleanReviewIcon.of(path: "/u/a.zip").source == .file("/u/a.zip") && CleanReviewIcon.of(path: "/u/raw.mkv").source == .file("/u/raw.mkv"),
                  "a zip and an MKV (no Quick Look frame): the Finder icon")
        try check(CleanReviewIcon.of(path: "<simulator-runtime:1>").source == .symbol("iphone") && CleanReviewIcon.of(path: "<homebrew:cleanup>").videoPath == nil,
                  "no file: a symbol, and no length to read")
        try check(CleanReviewIcon.of(path: "/u/Desktop/old.mov", isDataless: { _ in true }) == .finder("/u/Desktop/old.mov"),
                  "a video kept only in iCloud: its Finder icon, so no frame or length downloads it")
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let trash = try panel(clean, "trash").trash
        try check(trash?.largest.first?.icon == .video("\(home)/.Trash/Screen Recording.mov") && trash?.largest[1].icon == .finder("\(home)/.Trash/Xcode_26.1.xip"),
                  "the Trash's items take the same icons")
        let row = try panel(clean, "downloads-old").sections.first?.rows.first { $0.id == "dl-new" }
        try check(row?.icon == .finder("\(downloads)/dataset.zip"), "a row's icon is its file's")
    }

    private static func foldersKeepTheirLastComponent() throws {
        try check(CleanReviewPanelModel.shortFolder("~/Downloads") == "~/Downloads", "a short folder stays whole")
        try check(CleanReviewPanelModel.shortFolder("~/Documents/Development/Personal/tinysift/tinysift-core") == "~/…/tinysift-core",
                  "a long one keeps its head and last folder")
        let long = CleanReviewPanelModel.shortFolder("~/" + String(repeating: "a", count: 50))
        try check(long.hasPrefix("…/") && long.hasSuffix("a"), "a last folder too long for the head keeps itself: \(long)")
    }
}
