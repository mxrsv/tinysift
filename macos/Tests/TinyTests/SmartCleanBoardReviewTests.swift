import Foundation
import TinyEngine

/// The Smart Clean board's Review panel, its ConfirmDialog lines and its schedule menu (R6, R7,
/// R9, R13, D12, D13; AC3, AC4, AC5), against the fake engine on the busy Mac. Nothing is removed.
@MainActor enum SmartCleanBoardReviewTests {
    private typealias T = CleanTests
    private static let mb: UInt64 = 1_000_000

    static func run() async throws {
        try await aCardsPanelListsItsGroups()
        try await searchAndSortFilterTheRows()
        try await aTickDuringASearchTakesOnlyTheRowsShown()
        try await reviewSelectedListsTheTickedGroups()
        try await theTrashCardKeepsItsLargestItems()
        try theColumnShowsTheBoardsPanels()
        try theConfirmationPutsTheIrreversibleFirst()
        try await tickingDeveloperDataNamesEachGroupAndItsConsequence()
        try scheduleMenuChecksTheChoiceAndDisablesTheDates()
        print("PASS: 9 SmartCleanBoardReview checks (a section's or Tick all's tick during a search takes only the rows shown; a card's panel lists its groups as sections, rows merged largest first, Ollama report only and never counted, the box opens with the card's rule, its ticks are the card's; search and Sort by; Review Selected… lists the ticked groups; the Trash card keeps its five largest; the column shows the board's panels; the confirmation names each card's consequence with the Trash first and Docker's prune apart; the schedule menu's choices, check and disabled dates)")
    }

    // MARK: Review panel (R6, D13)

    /// R6: Developer data's panel has one section per group with something found, largest first; Recent Projects merges node_modules
    /// across projects; Ollama (report only) is a section without ticks, never in Tick all or the figure; the box's first line is the rule.
    private static func aCardsPanelListsItsGroups() async throws {
        let (clean, cleanup) = await scanned(withOllama: true)
        defer { cleanup() }
        let model = try panel(clean, .card(.developer))
        let tickable = model.sections.filter { $0.kind == .tickable }.map(\.name)
        try check(tickable.first == "AI models" && Set(tickable).isSuperset(of: ["AI models", "Recent projects", "Docker", "Xcode archives", "Device support", "Android SDK"]),
                  "R6: one section per group, largest first: \(tickable)")
        let recent = try section(model, "recent")
        try check(recent.rows.count == 2 && recent.rows.map(\.bytes) == recent.rows.map(\.bytes).sorted(by: >),
                  "R6: Recent projects' rows merged largest first: \(recent.rows.map(\.bytes))")
        let ollama = model.sections.first { $0.id == "ollama-models" }
        try check(ollama.map { if case .reportOnly = $0.kind { true } else { false } } == true && ollama?.rows.allSatisfy { !$0.showsCheckbox } == true,
                  "R1/AM6: Ollama is a report-only section without ticks: \(String(describing: ollama))")
        try check(model.tickAll.isDisjoint(with: ["ol-0"]) && model.sections.last?.id == "ollama-models", "report only is never ticked and comes last")
        try check(model.facts.first?.text == SmartCleanBoard.rule(.developer), "D13: the box opens with the card's rule: \(model.facts.first?.text ?? "")")
        try check(model.showsTools && model.showsSectionHeaders, "a board panel has search, Sort by and section headers")
        let card = try boardCard(clean, .developer)
        try check(model.tickAll == card.pool && model.count == "\(card.pool.count) items", "the header counts what the card's click takes: \(model.count ?? "")")
        model.toggleAll(in: clean)
        let all = try boardCard(clean, .developer).mark
        try check(all == .on, "Tick all is the card's tick")
        model.toggle(recent, in: clean)
        let part = try boardCard(clean, .developer).mark
        try check(part == .mixed && model.mark(of: recent, ticked: clean.selection) == .off, "a section's tick moves the card: \(part)")
        model.toggleAll(in: clean)
        let again = try boardCard(clean, .developer).mark
        try check(again == .on, "D12: Tick all on a dash picks the whole card")
        let caches = try panel(clean, .card(.caches))
        try check(caches.facts.first?.text == SmartCleanBoard.rule(.caches) && caches.sections.contains { $0.id == "xcode-build" },
                  "Caches' panel: its rule first, Xcode & Simulators as one section")
    }

    /// D13: a query keeps the rows whose name holds it, dropping empty sections; Sort by Name orders rows by name.
    private static func searchAndSortFilterTheRows() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let model = try panel(clean, .card(.developer))
        let found = model.sections(matching: "PROJECT-2", sort: .size)
        try check(found.map(\.id) == ["recent"] && found.first?.rows.allSatisfy { $0.name.localizedCaseInsensitiveContains("project-2") } == true,
                  "search keeps matching rows only: \(found.map { ($0.id, $0.rows.map(\.name)) })")
        try check(model.sections(matching: "", sort: .size).map(\.id) == model.sections.map(\.id), "an empty query keeps every section")
        let recent = model.sections(matching: "", sort: .name).first { $0.id == "recent" }?.rows.map(\.name) ?? []
        try check(recent == recent.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, "Sort by Name: \(recent)")
    }

    /// Finding 4: while a search filters the rows, a section's tick and Tick all take only the rows shown, never one the search hides;
    /// with the query cleared they take the whole again.
    private static func aTickDuringASearchTakesOnlyTheRowsShown() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: [])
        let model = try panel(clean, .card(.developer))
        let recent = try section(model, "recent")
        let shown = model.sections(matching: "project-2", sort: .size)
        guard let found = shown.first(where: { $0.id == "recent" }) else { throw CheckFailure(message: "no Recent projects under the search") }
        let visible = Set(found.rows.map(\.id))
        try check(visible.count == 1 && visible.isStrictSubset(of: Set(recent.rows.map(\.id))), "the search shows part of Recent projects: \(visible)")
        model.toggle(found, in: clean)
        try check(clean.selection.intersection(recent.members) == visible, "the section's tick takes the shown row only: \(clean.selection.sorted())")
        model.toggle(found, in: clean)
        try check(clean.selection.isDisjoint(with: recent.members), "and clears it")
        model.toggleAll(in: clean, matching: "project-2")
        try check(clean.selection == visible, "Tick all under a search takes the shown rows only: \(clean.selection.sorted())")
        model.toggleAll(in: clean, matching: "project-2")
        try check(clean.selection.isEmpty, "and clears them")
        model.toggleAll(in: clean, matching: "")
        let card = try boardCard(clean, .developer)
        try check(card.mark == .on && clean.selection == card.pool, "with no query Tick all is the card's tick")
    }

    /// R7: `Review Selected…` lists the board groups ticked when it opened, in slot order, and its box follows the ticks.
    private static func reviewSelectedListsTheTickedGroups() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let basis = clean.headroomBasis
        clean.toggle(board: .trash)
        let groups = SmartCleanBoard.tickedGroups(clean: clean, basis: basis)
        let initial = Set(SmartCleanBoard.card(.caches).groups.map(\.id) + ["recent"])
        try check(groups.last == "trash" && groups.dropLast().allSatisfy(initial.contains) && groups.contains("recent") && !groups.contains("docker"),
                  "R7: the ticked groups, Caches' plus Recent projects then the Trash: \(groups)")
        let model = try panel(clean, .selected(groups))
        try check(model.name == SmartCleanSelectedToClean.title && Set(model.sections.map(\.id)).isSubset(of: Set(groups)),
                  "Selected to clean lists those groups: \(model.sections.map(\.id))")
        try check(model.facts(in: clean).contains { $0.text == CleanCopy.emptyTrashReach }, "its box says what Clean would confirm, the Trash's reach too")
        var column = SmartCleanReviewColumn()
        column.reviewSelected(board: groups)
        try check(column.shown(table: true, phase: .ready, cards: []) == .selected(SmartCleanSelectedToClean(boardGroups: groups)),
                  "the column shows the board's Selected to clean")
    }

    /// RP10 on the board: the Trash card's panel lists its largest items without ticks; its box opens with the rule that cannot be undone.
    private static func theTrashCardKeepsItsLargestItems() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let model = try panel(clean, .card(.trash))
        // The busy Mac's Trash carries no entries; RP10's largest items are `CleanReviewPanelTests`' (the same `trash(_:now:)`).
        try check(model.sections.isEmpty && !model.showsSectionHeaders, "the Trash's panel lists its contents, no ticked sections")
        try check(model.facts.first?.cannotBeUndone == true && model.facts.first?.text == SmartCleanBoard.rule(.trash), "its rule is the irreversible line")
        model.toggleAll(in: clean)
        let trash = try boardCard(clean, .trash).mark
        try check(trash == .on, "Include in Clean ticks the Trash card")
    }

    /// R6: a card's Review opens its own panel while the board shows; a run closes it (RP13).
    private static func theColumnShowsTheBoardsPanels() throws {
        var column = SmartCleanReviewColumn()
        column.review(SmartCleanBoard.reviewID(.yourFiles))
        try check(column.shown(table: true, phase: .ready, cards: []) == .group("board:yourFiles"), "a card's Review shows its panel")
        try check(column.shown(table: true, phase: .executing, cards: []) == nil && column.shown(table: false, phase: .ready, cards: []) == nil,
                  "none while a run goes or the board is not drawn")
        try check(SmartCleanBoard.card(ofReview: "board:developer") == .developer && SmartCleanBoard.card(ofReview: "xc") == nil,
                  "a catalogue group is never a board panel")
    }

    // MARK: Confirmation (R9, D14, AC4)

    private static func theConfirmationPutsTheIrreversibleFirst() throws {
        typealias C = SmartCleanBoardConfirmation
        let picks = [
            C.Pick(card: .caches, name: "Caches & build files", deleted: 47_650 * mb, groups: ["Package caches"]),
            C.Pick(card: .developer, name: "Developer data", deleted: 26_500 * mb, toTrash: 5_000 * mb,
                   groups: ["AI models", "Recent projects", "Xcode archives"], prunes: [C.Prune(name: "Docker", bytes: 5_600 * mb)]),
            C.Pick(card: .yourFiles, name: "Your files", toTrash: 3_830 * mb, groups: ["Old downloads"]),
            C.Pick(card: .trash, name: "Trash", deleted: 15_900 * mb),
        ]
        let list = C.list(picks, emptiesTrash: true)
        let rows = list.rows
        try check(rows.map(\.name) == ["Trash", "Developer data", "Docker", "Your files", "Caches & build files"],
                  "the Trash first, then Developer data, its prune, Your files, caches last: \(rows.map(\.name))")
        try check(rows.map(\.consequence) == [C.cannotBeUndone, C.someToTrash, C.ownTool, C.movesToTrash, C.rebuild],
                  "each row's consequence in a few words: \(rows.map(\.consequence))")
        try check(rows.map(\.cannotBeUndone) == [true, false, false, false, false], "only the Trash's row is marked")
        try check(rows.map(\.card) == [.trash, .developer, .developer, .yourFiles, .caches], "a prune row draws its card's symbol")
        try check(rows[1].figure == C.amount(31_500 * mb) && rows[2].figure == "up to \(C.amount(5_600 * mb))" && rows[0].figure == C.amount(15_900 * mb),
                  "each row's figure, a prune's `up to`: \(rows.map(\.figure))")
        try check(list.note == C.trashReach, "one quiet line when the Trash is emptied")
        try check(!list.text.contains("Recent projects") && !list.text.contains("Old downloads"), "no group names: \(list.text)")
        // Code review: a row never promises the Trash for what is deleted for good, nor "some" when all of it goes there.
        let installers = C.list([C.Pick(card: .yourFiles, name: "Your files", deleted: 9_800 * mb)], emptiesTrash: false)
        try check(installers.rows.map(\.consequence) == [C.deletedForGood], "Your files deleted for good says so: \(installers.rows.map(\.consequence))")
        let archives = C.list([C.Pick(card: .developer, name: "Developer data", toTrash: 4_100 * mb)], emptiesTrash: false)
        try check(archives.rows.map(\.consequence) == [C.movesToTrash], "Developer data all to the Trash says so: \(archives.rows.map(\.consequence))")
        // Code review of #120: a Safe simulator runtime on Caches comes back only by hand, never "Rebuild themselves".
        let runtime = C.list([C.Pick(card: .caches, name: "Caches & build files", deleted: 2_000 * mb, requested: 8_400 * mb)], emptiesTrash: false)
        let runtimeTrash = C.list([C.Pick(card: .caches, name: "Caches & build files", toTrash: 2_000 * mb, requested: 8_400 * mb)], emptiesTrash: false)
        try check(runtime.rows.map(\.consequence) == [C.rebuildRuntimesByHand] && runtimeTrash.rows.map(\.consequence) == [C.rebuildSomeToTrashRuntimesByHand],
                  "Caches holding a runtime says it comes back by hand: \(runtime.rows.map(\.consequence)) | \(runtimeTrash.rows.map(\.consequence))")
        // Code review of #121: a Review simulator runtime on Developer data has no Trash route; macOS removes it for good.
        let runtimes = C.list([C.Pick(card: .developer, name: "Developer data", requested: 8_400 * mb)], emptiesTrash: false)
        let runtimesDeleted = C.list([C.Pick(card: .developer, name: "Developer data", deleted: 1_000 * mb, requested: 8_400 * mb)], emptiesTrash: false)
        let runtimesTrash = C.list([C.Pick(card: .developer, name: "Developer data", toTrash: 4_100 * mb, requested: 8_400 * mb)], emptiesTrash: false)
        try check(runtimes.rows.map(\.consequence) == [C.removedForGood] && runtimesDeleted.rows.map(\.consequence) == [C.removedForGood]
                  && runtimesTrash.rows.map(\.consequence) == [C.someToTrash],
                  "Developer data's runtimes never read Moves to the Trash: \(runtimes.rows.map(\.consequence)) | "
                  + "\(runtimesDeleted.rows.map(\.consequence)) | \(runtimesTrash.rows.map(\.consequence))")
        let deletedOnly = C.list([C.Pick(card: .developer, name: "Developer data", deleted: 1_000 * mb)], emptiesTrash: false)
        try check(deletedOnly.rows.map(\.consequence) == [C.deletedForGood] && deletedOnly.note == nil,
                  "Developer data with nothing to the Trash is deleted for good, and no Trash line")
    }

    /// AC4: ticking Developer data, the rows name Developer data and Docker with their consequences and figures; the title is the board
    /// button's figure (HC27); Cancel stays today's.
    private static func tickingDeveloperDataNamesEachGroupAndItsConsequence() async throws {
        typealias C = SmartCleanBoardConfirmation
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: [])
        clean.toggle(board: .developer)
        let layout = SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis)
        let scope = SmartCleanRefreshConfirmation.boardScope(removal: layout.selection, clean: clean)
        let base = SmartCleanSelectedToClean.confirmationBase(removal: layout.selection, clean: clean)
        let copy = CleanCardsConfirmation.copy(base, scope: scope)
        let rows = copy.list?.rows ?? []
        let developer = rows.first { $0.name == "Developer data" }
        try check(developer.map { [C.someToTrash, C.deletedForGood].contains($0.consequence) && !$0.figure.isEmpty } == true,
                  "AC4: the Developer data row and its consequence: \(rows)")
        try check(rows.contains { $0.name == "Docker" && $0.consequence == C.ownTool && $0.figure.hasPrefix("up to ") }, "AC4: Docker's prune row: \(rows)")
        try check(Set(rows.map(\.card)) == [.developer], "only Developer data's rows: \(rows)")
        // D15: the title is Clean's measured sum, `+` with a ticked prune (the prune is its own row below).
        let figure = CleanFigure.amount(layout.sumBytes, mark: layout.sumPruneBytes > 0 ? .atLeast : .exact)
        try check(copy.title.replacingOccurrences(of: "\u{00A0}", with: " ") == "Clean \(figure)?", "HC27: the title is the board's Clean figure \(figure): \(copy.title)")
        try check(copy.cancelLabel == "Cancel" && copy.confirmLabel == "Clean", "Cancel and Clean: \(copy.cancelLabel) | \(copy.confirmLabel)")
        // The note may still hold a fact no row says (Developer data's AI model keeps `CleanModelNames.importedStays`); only the
        // Trash line is barred.
        try check(!(copy.list?.note ?? "").contains(C.trashReach) && !rows.contains { $0.card == .trash },
                  "no Trash row nor line when the Trash is not ticked: \(copy.list?.note ?? "no note")")
    }

    // MARK: Schedule menu (R13, AC3)

    private static func scheduleMenuChecksTheChoiceAndDisablesTheDates() throws {
        var picked: ScanSchedule?
        let lines = [ScanScheduleLine(mark: .done, what: "Last scan Nov 28", detail: "104,48 GB found"), ScanScheduleLine(mark: .next, what: "Next scan Dec 5")]
        let items = SmartCleanScheduleMenu.items(schedule: .weekly, lines: lines) { picked = $0 }
        try check(items.map(\.title) == ["Off", "Every week", "Every month", "Next scan Dec 5", "Last scan Nov 28 · 104,48 GB found"],
                  "AC3: the three choices, then next and last scan: \(items.map(\.title))")
        try check(items.map(\.checked) == [false, true, false, false, false], "AC3: the current choice is checked")
        try check(items.prefix(3).allSatisfy(\.enabled) && items.suffix(2).allSatisfy { !$0.enabled }, "AC3: next and last scan are disabled")
        try check(items.first?.section == SmartCleanScheduleMenu.title, "the menu's heading")
        items[2].action()
        try check(picked == .monthly, "a choice writes the schedule")
        let off = SmartCleanScheduleMenu.items(schedule: .off, lines: [lines[0]]) { _ in }
        try check(off.count == 4 && off[0].checked && off.last?.enabled == false, "Off: no next scan, the last one disabled")
    }

    // MARK: Helpers

    private static func panel(_ clean: CleanState, _ source: CleanReviewPanelModel.BoardSource) throws -> CleanReviewPanelModel {
        guard let model = CleanReviewPanelModel(clean: clean, board: source, basis: clean.headroomBasis, home: "/Users/alice") else {
            throw CheckFailure(message: "no board panel for \(source)")
        }
        return model
    }

    private static func section(_ model: CleanReviewPanelModel, _ id: String) throws -> CleanReviewPanelModel.Section {
        guard let section = model.sections.first(where: { $0.id == id }) else { throw CheckFailure(message: "no section \(id): \(model.sections.map(\.id))") }
        return section
    }

    private static func boardCard(_ clean: CleanState, _ id: SmartCleanBoard.CardID) throws -> SmartCleanBoardCard {
        guard let card = SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis).cards.first(where: { $0.id == id }) else {
            throw CheckFailure(message: "no card \(id)")
        }
        return card
    }

    private static func scanned(withOllama: Bool = false) async -> (CleanState, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        var categories = SmartCleanFigureRuleTests.busyMac()
        if withOllama {
            categories.append(T.category("ollama-models", risk: .review, candidates: [T.candidate("ol-0", risk: .review, size: 9_000 * mb, path: "/busy/ollama/models")]))
        }
        await engine.useCategories(categories)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs + (withOllama ? ["ollama-models"] : []))?.value
        return (clean, cleanup)
    }
}
