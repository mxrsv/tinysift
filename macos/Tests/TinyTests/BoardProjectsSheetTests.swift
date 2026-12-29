import Foundation
import TinyEngine

/// The board's Projects sheet's words and ways in (spec 2026-12-13-widget-board, D90 to D94, D104 to D106, D108, D114 to D116, D124;
/// `BoardProjectsSheet`), on `FakeCleanEngine` and `FakeWorktreeEngine`: nothing is read from disk, no git runs and nothing moves.
@MainActor enum BoardProjectsSheetTests {
    private typealias T = CleanTests
    private typealias W = AgentWorktreesTests
    private typealias Sheet = BoardProjectsSheet
    private static let mb: UInt64 = 1_000_000
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let day: Int64 = 86_400

    static func run() async throws {
        try await theCaptionHoldsTheScopeAndTheAgeAndTheCardTheFigure()
        try await theFooterCountsBothAndEachActionHasItsButton()
        try await hiddenPicksAreSaid()
        try await aHeldMoveSaysWhy()
        try await theRowsSayTheirStateInWordsAndAPartTickItsShare()
        try theChipsFollowTheD105Rules()
        try await tenRowsThenShowMore()
        try await aProjectsWorktreesStayFoldedUntilItOpens()
        try theResultLineSaysWhatWentWhere()
        try await aMoveLeavesItsLineUntilTheNextScan()
        try await theTileOpensTheSheetAndScansNothing()
        try theSheetReadsWorktreesBehindItsSwitch()
        try theWordsNameWorktreesOnlyBehindTheSwitch()
        try await aLockedLinkedWorktreeListedTwiceKeepsUniqueIDs()
        try await openingTheSheetReadsWorktreesOnlyOnceItHoldsAList()
        print("PASS: 16 board Projects sheet checks (caption scope and age with no figure, the card's figure and the selection's size, the footer's project and worktree count with Clean's size on its button and the move on its own, hidden picks said, a held move says why, state words with no dot and a part tick's share, All with no count and Sleeping with one, ten rows then Show more with a ticked worktree kept, a closed project hides its worktrees and says none or how many are ticked, an open one lists five, the result line's Trash and for-good parts with Empty Trash and a refusal, a move's line with Clean History until the next scan and its ×, a ticked row never behind Show more, freed with up to, an emptied Trash ending the Trash part, unique focus ids for a locked linked worktree, worktrees read only once the sheet holds a list, the tile opens the sheet without scanning, worktrees read and named behind the sheet's switch)")
    }

    // MARK: Fixtures

    private static func root(_ name: String) -> String { "/Users/alice/Code/\(name)" }

    private static func project(_ name: String, sleeping: Bool, output: (String, String, UInt64)) -> FfiProject {
        let folder = FfiProjectOutput(candidateId: output.0, path: "\(root(name))/\(output.1)", kind: output.1, sizeBytes: output.2 * mb,
                                      keptReason: nil, inUseBy: nil)
        return FfiProject(root: root(name), name: name, gitRoot: root(name), outputs: [folder], totalBytes: folder.sizeBytes,
                          lastActivityAt: Int64(now.timeIntervalSince1970) - (sleeping ? 200 : 3) * day, activitySource: .commit,
                          sleeping: sleeping, activityProven: true, linkedWorktree: false)
    }

    private static let projects = [
        project("sleeper", sleeping: true, output: ("s-node", "node_modules", 900)),
        project("busy", sleeping: false, output: ("b-target", "target", 500)),
    ]

    private static let categories = [
        T.category("node-modules", risk: .review, candidates: [T.candidate("s-node", risk: .review, size: 900 * mb, path: "\(root("sleeper"))/node_modules")]),
        T.category("rust-targets", risk: .review, candidates: [T.candidate("b-target", risk: .review, size: 500 * mb, path: "\(root("busy"))/target")]),
    ]

    private static func list() -> FfiWorktreeList {
        FfiWorktreeList(gitMissing: nil, repos: [
            FfiWorktreeRepo(name: "sleeper", gitDir: "\(root("sleeper"))/.git", worktrees: [
                W.worktree("/wt/s-merged", .merged, bytes: 400 * mb),
                W.worktree("/wt/s-dirty", .uncommitted, bytes: 50 * mb),
            ]),
        ])
    }

    private struct Fixture {
        let state: ProjectsState
        let clean: FakeCleanEngine
        let worktrees: FakeWorktreeEngine
        let cleanup: () -> Void
    }

    private static func make(scanned: Bool = true) async -> Fixture {
        let (clean, engine, _, cleanup) = T.make(now: { now })
        clean.setTrashesRebuilt(true)
        await engine.useCategories(categories)
        await engine.useProjects(projects)
        let fake = FakeWorktreeEngine(list: list(), sizes: [])
        let state = ProjectsState(engine: engine, clean: clean, actions: clean.actions,
                                  worktrees: AgentWorktreesState(engine: fake, actions: clean.actions), now: { now })
        state.readsWorktrees = { true }
        if scanned { await state.scan()?.value }
        return Fixture(state: state, clean: engine, worktrees: fake, cleanup: cleanup)
    }

    private static func row(_ state: ProjectsState, _ name: String) -> ProjectsModel.Row { state.rows.first { $0.name == name }! }

    private static func size(_ megabytes: UInt64) -> String { CleanFigure.sizeText(megabytes * mb) }

    // MARK: Checks

    private static func theCaptionHoldsTheScopeAndTheAgeAndTheCardTheFigure() async throws {
        let fixture = await make(scanned: false)
        defer { fixture.cleanup() }
        let state = fixture.state
        var sheet = Sheet.make(projects: state, now: now)
        try check(sheet.caption == "Home folder · not scanned yet", "before a scan: \(sheet.caption)")
        let saved = CleanLastScan(bytes: 4_000 * mb, isLowerBound: false, finishedAt: now.addingTimeInterval(-2 * 86_400))
        sheet = Sheet.make(projects: state, now: now, saved: saved)
        try check(sheet.caption == "Home folder · scanned 2 days ago", "the tile's saved scan dates it: \(sheet.caption)")
        let stale = CleanLastScan(bytes: 4_000 * mb, isLowerBound: false, finishedAt: now.addingTimeInterval(-9 * 86_400))
        try check(Sheet.make(projects: state, now: now, saved: stale).caption == "Home folder · scanned 9 days ago", "one past 7 days too, as on the tile")
        await state.scan()?.value
        sheet = Sheet.make(projects: state, now: now, saved: saved)
        try check(sheet.caption == "Home folder · scanned just now", "this session's scan wins, and no figure: \(sheet.caption)")
        let whole = CleanFigure(bytes: 1_800 * mb)
        try check(sheet.figure == whole.value + "\u{00A0}" + whole.unit && sheet.counts == "in 2 projects",
                  "what Clean could take: both outputs and the unlocked worktree: \(sheet.figure) \(sheet.counts)")
        try check(sheet.legend == "\(size(900)) selected" && abs(sheet.share - 0.5) < 0.001,
                  "the legend holds the selection's size: \(sheet.legend) \(sheet.share)")
        state.toggle(row: row(state, "sleeper"))
        sheet = Sheet.make(projects: state, now: now)
        try check(sheet.legend == "Nothing selected" && sheet.share == 0, "nothing selected: \(sheet.legend)")
    }

    private static func theFooterCountsBothAndEachActionHasItsButton() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        var sheet = Sheet.make(projects: state, now: now)
        try check(sheet.footerWords == "1 project · build folders only, 0 worktrees" && sheet.moveTitle == nil && sheet.cleanTitle == "Clean \(size(900))…",
                  "the scan's ticks: \(sheet.footerWords) / \(sheet.cleanTitle)")
        state.toggle(worktree: "/wt/s-merged")
        sheet = Sheet.make(projects: state, now: now)
        try check(sheet.footerWords == "1 project · build folders only · 1 worktree selected", "both kinds are counted: \(sheet.footerWords)")
        try check(sheet.cleanTitle == "Clean \(size(900))…" && !sheet.footerWords.contains("GB"),
                  "Clean takes the folders alone, and only it names the size: \(sheet.cleanTitle)")
        try check(sheet.moveTitle == "Move 1 Worktree…" && sheet.canMove && !sheet.onlyMoves, "the move is a button of its own: \(sheet.moveTitle ?? "nil")")
        state.toggle(row: row(state, "sleeper"))
        sheet = Sheet.make(projects: state, now: now)
        try check(sheet.footerWords == "1 worktree selected" && sheet.onlyMoves && sheet.canMove, "a worktree alone leaves the move alone: \(sheet.footerWords)")
        state.toggle(worktree: "/wt/s-merged")
        sheet = Sheet.make(projects: state, now: now)
        try check(sheet.footerWords == "Nothing selected" && sheet.cleanTitle == "Clean…" && !sheet.canClean && sheet.help == Sheet.selectFirst,
                  "nothing selected holds Clean: \(sheet.footerWords) / \(sheet.cleanTitle) / \(sheet.help)")
        let plain = Sheet.selectionWords(state.totals, listsWorktrees: false)
        try check(plain == "0 of 2 projects selected", "where no worktree is listed, none is mentioned: \(plain)")
    }

    private static func hiddenPicksAreSaid() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(row: row(state, "busy"))
        state.setFilter(.sleeping)
        let sheet = Sheet.make(projects: state, now: now)
        try check(sheet.hidesPicks && sheet.footerWords == "2 selected · 1 project hidden by filter", "a hidden project: \(sheet.footerWords)")
        state.setFilter(.all)
        try check(!Sheet.make(projects: state, now: now).hidesPicks, "All hides nothing")
    }

    private static func aHeldMoveSaysWhy() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(worktree: "/wt/s-merged")
        state.worktrees?.scanElsewhere = { "Scanning Docker" }
        var sheet = Sheet.make(projects: state, now: now)
        let why = "Scanning Docker. \(CleanCopy.waitForIt)"
        try check(!sheet.canMove && sheet.moveHelp == why && sheet.footerWords == why, "core refuses a move during a scan, and the sheet says so: \(sheet.footerWords)")
        try check(sheet.canClean, "the Clean is not the move's to hold: \(sheet.help)")
        state.toggle(row: row(state, "sleeper"))
        sheet = Sheet.make(projects: state, now: now)
        try check(sheet.onlyMoves && !sheet.canMove && sheet.footerWords == why, "nor with the move alone: \(sheet.footerWords)")
        var asked = false
        state.requestMove { _, decide in asked = true; decide(false) }
        try await Task.sleep(for: .milliseconds(30))
        try check(!asked && !state.ticksLocked, "a held move asks nothing")
    }

    private static func theRowsSayTheirStateInWordsAndAPartTickItsShare() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        let sleeper = row(state, "sleeper")
        try check(Sheet.state(sleeper) == "\(ProjectsModel.markName(sleeper.mark)) · \(sleeper.when)" && Sheet.state(sleeper).hasPrefix("Sleeping · "),
                  "state in words (D114): \(Sheet.state(sleeper))")
        try check(Sheet.state(row(state, "busy")).hasPrefix("Active · "), "an active project: \(Sheet.state(row(state, "busy")))")
        try check(Sheet.reason(sleeper, open: false) == "node_modules only" && Sheet.worktreeTail(sleeper, open: false) == " · 0 of 2 worktrees",
                  "a closed ticked row says what it takes and what it does not: \(Sheet.reason(sleeper, open: false))\(Sheet.worktreeTail(sleeper, open: false) ?? "")")
        try check(Sheet.reason(sleeper, open: true) == "node_modules" && Sheet.worktreeTail(sleeper, open: true) == " · 2 worktrees", "an open one counts them")
        let busy = row(state, "busy")
        try check(Sheet.worktreeTail(busy, open: false) == nil && Sheet.reason(busy, open: false) == busy.detail, "no count without worktrees")
        try check(sleeper.tick == .on && Sheet.size(sleeper) == size(900), "a row's size is its folders': \(Sheet.size(sleeper))")
        state.toggle(row: sleeper)
        let off = row(state, "sleeper")
        try check(Sheet.reason(off, open: false) == "node_modules" && Sheet.worktreeTail(off, open: false) == " · 2 worktrees", "unticked, only the count")
        let dirty = try unwrap(sleeper.worktrees.first { $0.id == "/wt/s-dirty" }, "the locked worktree")
        try check(dirty.locked && dirty.lockReason != nil, "a locked worktree carries the page's reason")
        try check(Sheet.caption(dirty, home: "/Users/alice") == "/wt/s-dirty · worktree" && Sheet.size(dirty) == size(50),
                  "a worktree's caption is its folder: \(Sheet.caption(dirty, home: "/Users/alice"))")
    }

    private static func theChipsFollowTheD105Rules() throws {
        var totals = ProjectsModel.Totals()
        totals.allProjects = 6
        var chips = Sheet.chips(totals, filter: .all)
        try check(chips.map(\.title) == ["All"] && chips.first?.count == nil, "no sleeping project, no Sleeping chip")
        totals.sleepingProjects = 4
        chips = Sheet.chips(totals, filter: .all)
        try check(chips.map(\.title) == ["All", "Sleeping"] && chips.map(\.count) == [nil, 4], "All with no count, Sleeping with one")
        totals.sleepingProjects = 0
        chips = Sheet.chips(totals, filter: .sleeping)
        try check(chips.filter(\.selected).map(\.id) == ["sleeping"], "the selected chip stays, so the way back shows")
        try check(Sheet.filter(chip: "sleeping") == .sleeping && Sheet.filter(chip: "all") == .all, "a chip is its filter")
    }

    private static func tenRowsThenShowMore() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        let busy = row(state, "busy"), sleeper = row(state, "sleeper")
        let plain = Array(repeating: busy, count: 13)
        let split = Sheet.shown(plain, expanded: false, open: nil)
        try check(Sheet.rowLimit == 10 && split.shown.count == 10 && split.hidden.count == 3, "ten rows, three behind Show more")
        try check(Sheet.moreTitle(split.hidden) == "Show 3 more · \(size(1_500))", "Show more counts what it brings: \(Sheet.moreTitle(split.hidden))")
        try check(Sheet.shown(plain, expanded: true, open: nil).hidden.isEmpty, "expanded shows all")
        try check(busy.tick == .off && sleeper.tick == .on, "the fixture: busy starts unticked, sleeping starts ticked (its worktrees do not)")
        try check(Sheet.shown(plain + [busy], expanded: false, open: nil).hidden.count == 4, "an unticked row may be behind the fold")
        let keptTick = Sheet.shown(plain + [sleeper], expanded: false, open: nil)
        try check(keptTick.shown.last?.id == sleeper.id && keptTick.hidden.count == 3, "a ticked row is never behind the fold (sleeping starts ticked)")
        try check(Sheet.shown(plain + [sleeper], expanded: false, open: sleeper.id).shown.last?.id == sleeper.id, "an open project is never behind the fold")
        state.toggle(worktree: "/wt/s-merged")
        let ticked = Sheet.shown(plain + [row(state, "sleeper")], expanded: false, open: nil)
        try check(ticked.shown.last?.id == sleeper.id && ticked.hidden.count == 3, "nor is a project holding a ticked worktree")
    }

    /// D270: many worktrees never push the next project away.
    private static func aProjectsWorktreesStayFoldedUntilItOpens() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        try check(Sheet.focusIDs(state.rows, open: nil, worktrees: []) == state.rows.map(\.id), "a closed list walks its projects alone")
        let sleeper = row(state, "sleeper")
        let opened = Sheet.focusIDs(state.rows, open: sleeper.id, worktrees: sleeper.worktrees)
        try check(opened == state.rows.flatMap { $0.id == sleeper.id ? [$0.id, "worktree:/wt/s-merged", "worktree:/wt/s-dirty"] : [$0.id] },
                  "the open project's worktrees follow it: \(opened)")
        state.toggle(worktree: "/wt/s-merged")
        let tail = Sheet.worktreeTail(row(state, "sleeper"), open: false)
        try check(tail == " · 1 of 2 worktrees", "a closed row says a hidden worktree is ticked: \(tail ?? "none")")
        let many = (0..<55).map { index in
            ProjectsModel.WorktreeRow(id: "/wt/\(index)", project: sleeper.id, repo: "sleeper", title: "b\(index)", tool: nil, status: "Merged",
                                      lockReason: nil, bytes: mb, locked: false, unmeasurable: false, ticked: false)
        }
        let split = Sheet.shownWorktrees(many, expanded: false, open: nil)
        try check(split.shown.map(\.id) == many.prefix(5).map(\.id) && Sheet.moreTitle(split.hidden) == "Show 50 more",
                  "five, then the rest: \(split.shown.count) / \(Sheet.moreTitle(split.hidden))")
        try check(Sheet.shownWorktrees(many, expanded: false, open: "/wt/40").shown.last?.id == "/wt/40", "an open worktree is never behind the fold")
        let late = ProjectsModel.WorktreeRow(id: "/wt/late", project: sleeper.id, repo: "sleeper", title: "late", tool: nil, status: "Merged",
                                             lockReason: nil, bytes: mb, locked: false, unmeasurable: false, ticked: true)
        try check(Sheet.shownWorktrees(many + [late], expanded: false, open: nil).shown.last?.id == "/wt/late", "nor is a ticked one")
        try check(Sheet.shownWorktrees(many, expanded: true, open: nil).hidden.isEmpty, "Show more shows all")
        try check(Sheet.shownWorktrees(Array(many.prefix(5)), expanded: false, open: nil).hidden.isEmpty, "five need no fold")
    }

    private static func theResultLineSaysWhatWentWhere() throws {
        let seen = PermissionObservation.observed("allowed"), blocked = PermissionObservation.blocked("blocked")
        func line(_ cleaned: UInt64, _ trashed: UInt64, _ problem: String? = nil, _ followUp: ProjectsState.TrashFollowUp = .offered,
                  finder: PermissionObservation = .observed("allowed")) -> Sheet.Result? {
            Sheet.Result.ended(cleaned: cleaned * mb, trashed: trashed * mb, problem: problem, followUp: followUp, finder: finder)
        }
        try check(line(0, 0) == nil, "no line before a Clean")
        try check(line(900, 0) == Sheet.Result(mark: .symbol("checkmark"), title: "\(size(900)) freed", detail: nil, actions: [], dismissable: true),
                  "all removed for good: no Empty Trash, no Undo: \(String(describing: line(900, 0)))")
        try check(line(1_300, 400) == Sheet.Result(mark: .symbol("trash"), title: "\(size(900)) freed · \(size(400)) moved to the Trash", detail: nil, actions: [.emptyTrash], dismissable: true),
                  "both parts, with Empty Trash: \(String(describing: line(1_300, 400)))")
        let stayed = "1 worktree stayed."
        try check(line(400, 400, stayed) == Sheet.Result(mark: .warning, title: "\(size(400)) moved to the Trash", detail: stayed, actions: [.emptyTrash], dismissable: true),
                  "what stayed is said in the same line: \(String(describing: line(400, 400, stayed)))")
        let refused = line(400, 400, stayed, .refused, finder: blocked)
        try check(refused?.actions == [.openAutomation] && refused?.detail == "\(stayed) \(PermissionCopy.trashNotEmptied)",
                  "a refused Empty Trash offers the way to allow it: \(String(describing: refused))")
        try check(line(400, 400, stayed, .refused, finder: seen)?.actions == [.emptyTrash], "allowed again, Empty Trash is back")
        try check(Sheet.Result.ended(cleaned: 900 * mb, trashed: 0, problem: nil, followUp: .offered, finder: seen, upperBound: true)?.title
                  == "up to \(size(900)) freed", "an upper estimate says `up to`")
        try check(Sheet.Result.ended(cleaned: 1_300 * mb, trashed: 400 * mb, problem: nil, followUp: .offered, finder: seen, upperBound: true)?.title
                  == "up to \(size(900)) freed · \(size(400)) moved to the Trash", "`up to` belongs to the freed part")
        try check(line(400, 400, nil, .emptied) == nil, "an emptied Trash ends a line that held only the Trash part")
        let emptied = line(1_300, 400, nil, .emptied)
        try check(emptied == Sheet.Result(mark: .symbol("checkmark"), title: "\(size(900)) freed", detail: nil, actions: [], dismissable: true),
                  "an emptied Trash drops the Trash part and its mark; the for-good part stays: \(String(describing: emptied))")
        let emptiedProblem = line(400, 400, stayed, .emptied)
        try check(emptiedProblem == Sheet.Result(mark: .warning, title: stayed, detail: nil, actions: [], dismissable: true),
                  "what stayed outlives the emptied Trash: \(String(describing: emptiedProblem))")
        let trees = AgentWorktreesSwitch.override
        defer { AgentWorktreesSwitch.override = trees }
        AgentWorktreesSwitch.override = true
        let moved = Sheet.Result.ended(cleaned: 1_800 * mb, trashed: 1_800 * mb, problem: nil, followUp: .offered, finder: seen, worktrees: 2)
        try check(moved == Sheet.Result(mark: .symbol("trash"), title: "2 worktrees moved to the Trash · \(size(1_800))", detail: nil, actions: [.history], dismissable: true),
                  "a move offers Clean History and never Empty Trash: \(String(describing: moved))")
        try check(line(0, 0, "Nothing was moved.") == Sheet.Result(mark: .warning, title: "Nothing was moved.", detail: nil, actions: [], dismissable: true),
                  "a Clean that took nothing says why: \(String(describing: line(0, 0, "Nothing was moved.")))")
    }

    private static func aMoveLeavesItsLineUntilTheNextScan() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(worktree: "/wt/s-merged")
        var after = list()
        after.repos[0].worktrees.removeAll { $0.path == "/wt/s-merged" }
        fixture.worktrees.listed = after
        state.requestMove { _, decide in decide(true) }
        for _ in 0..<800 where state.ticksLocked || state.cleaning || state.phase != .ready || state.worktrees?.isMoving == true {
            try await Task.sleep(for: .milliseconds(5))
        }
        try check(fixture.worktrees.moves == [["/wt/s-merged"]], "only the ticked worktree moved, through its own move: \(fixture.worktrees.moves)")
        let result = Sheet.Result.of(state, finder: .observed("allowed"))
        try check(result?.title == "1 worktree moved to the Trash · \(size(400))" && result?.actions.contains(.emptyTrash) == false,
                  "a moved worktree is never offered to Empty Trash: \(String(describing: result))")
        try check(result?.dismissable == true, "the ended line has no Undo, so it carries a ×")
        state.dismissNotice()
        try check(Sheet.Result.of(state, finder: .observed("allowed")) == nil && state.cleanedBytes == nil && state.problem == nil
                  && state.trashFollowUp == .offered, "the × clears the line and its problem")
        await state.scan()?.value
        try check(Sheet.Result.of(state, finder: .observed("allowed")) == nil, "the next scan ends the line")
    }

    private static func theTileOpensTheSheetAndScansNothing() async throws {
        let name = "tinysift-board-projects-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        }
        let engine = FakeCleanEngine()
        let state = AppState(cleanEngine: engine, markerDirectory: directory, cleanDefaults: defaults)
        state.screen = .overview
        state.openDiskSheet()
        state.screen = .projects
        try check(state.screen == .overview && state.boardSheet == .projects && state.boardTrail.isEmpty && state.actions.notice == nil,
                  "Projects opens its sheet on a new trail, with no toast: \(String(describing: state.boardSheet))")
        try check(state.projects.phase == .idle, "and scans nothing")
        state.openDiskSheet()
        state.boardFollow(.projects)
        try check(state.boardSheet == .projects && state.boardTrail == [.disk], "a link from another sheet keeps that sheet for Back")
        state.boardBack()
        try check(state.boardSheet == .disk, "Back returns to it")
    }

    private static func theSheetReadsWorktreesBehindItsSwitch() throws {
        let trees = AgentWorktreesSwitch.override
        defer {
            AgentWorktreesSwitch.override = trees
        }
        let name = "tinysift-board-projects-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        }
        let state = AppState(cleanEngine: FakeCleanEngine(), markerDirectory: directory, cleanDefaults: defaults)
        AgentWorktreesSwitch.override = true
        try check(state.projectsReadWorktrees, "the board's sheet reads worktrees (D124)")
        AgentWorktreesSwitch.override = false
        try check(state.projectsReadWorktrees == state.agentWorktreesOn, "with the switch off, nothing new is read")
    }

    /// The words before a scan and after an empty one: a release build, with the switch off, never says it looks at agent worktrees.
    private static func theWordsNameWorktreesOnlyBehindTheSwitch() throws {
        let kept = AgentWorktreesSwitch.override
        defer { AgentWorktreesSwitch.override = kept }
        AgentWorktreesSwitch.override = false
        try check(ProjectsModel.Hub.idleTitle == "Find your projects' build output", "the title: \(ProjectsModel.Hub.idleTitle)")
        try check(ProjectsModel.Hub.idleText == "Checks your project folders for node_modules, target, .next, Pods, build folders and virtualenvs. Nothing is removed until you clean.",
                  "the text: \(ProjectsModel.Hub.idleText)")
        try check(ProjectsModel.Hub.emptyText == "Nothing in node_modules, target, .next, Pods, build folders or virtualenvs was found.",
                  "nothing found: \(ProjectsModel.Hub.emptyText)")
        AgentWorktreesSwitch.override = true
        try check(ProjectsModel.Hub.idleTitle == "Find your projects' build output and agent worktrees", "on, the title names them")
        try check(ProjectsModel.Hub.idleText.contains("virtualenvs and agent worktrees.") && ProjectsModel.Hub.emptyText.contains("virtualenvs or agent worktrees was"),
                  "on, the texts name them")
    }

    /// Core can list a locked linked worktree as a project too: the project row and the worktree row then share a path, and the arrow
    /// keys walk one id list.
    private static func aLockedLinkedWorktreeListedTwiceKeepsUniqueIDs() async throws {
        let linked = "/wt/s-locked"
        let output = FfiProjectOutput(candidateId: "l-target", path: "\(linked)/target", kind: "target", sizeBytes: 300 * mb,
                                      keptReason: nil, inUseBy: nil)
        let twin = FfiProject(root: linked, name: "s-locked", gitRoot: linked, outputs: [output], totalBytes: output.sizeBytes,
                              lastActivityAt: Int64(now.timeIntervalSince1970) - 3 * day, activitySource: .commit, sleeping: false,
                              activityProven: true, linkedWorktree: true)
        let (clean, engine, _, cleanup) = T.make(now: { now })
        defer { cleanup() }
        await engine.useCategories(categories + [T.category("rust-targets-2", risk: .review,
                                                            candidates: [T.candidate("l-target", risk: .review, size: 300 * mb, path: "\(linked)/target")])])
        await engine.useProjects(projects + [twin])
        var withLocked = list()
        withLocked.repos[0].worktrees.append(W.worktree(linked, .lockedByGit(reason: "tool x"), bytes: 300 * mb))
        let state = ProjectsState(engine: engine, clean: clean, actions: clean.actions,
                                  worktrees: AgentWorktreesState(engine: FakeWorktreeEngine(list: withLocked, sizes: []), actions: clean.actions), now: { now })
        state.readsWorktrees = { true }
        await state.scan()?.value
        let rows = state.rows
        let raw = rows.flatMap { [$0.id] + $0.worktrees.map(\.id) }
        try check(Set(raw).count < raw.count, "the fixture lists \(linked) as a project and as a worktree: \(raw)")
        let ids = rows.flatMap { Sheet.focusIDs(rows, open: $0.id, worktrees: $0.worktrees) }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        try check(Set(ids).count == ids.count && ids.count == raw.count, "every id the list walks is unique: \(ids)")
    }

    private static func openingTheSheetReadsWorktreesOnlyOnceItHoldsAList() async throws {
        let fixture = await make(scanned: false)
        defer { fixture.cleanup() }
        let state = fixture.state
        let before = fixture.worktrees.counts.list
        await state.openSheet()?.value
        try check(state.phase == .idle && fixture.worktrees.counts.list == before, "a never-scanned sheet lists no worktree and sizes none (D94)")
        await state.scan()?.value
        let scanned = fixture.worktrees.counts.list
        try check(scanned > before, "the scan reads the list itself")
        await state.openSheet()?.value
        try check(fixture.worktrees.counts.list > scanned, "a sheet with a list reads it when it opens")
    }

    private static func unwrap<V>(_ value: V?, _ what: String) throws -> V {
        guard let value else { throw CheckFailure(message: "missing \(what)") }
        return value
    }
}
