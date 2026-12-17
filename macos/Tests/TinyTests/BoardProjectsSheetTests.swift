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
        try await theFooterCountsProjectsAndWorktreesAndTheButtonNamesTheSize()
        try await hiddenPicksAreSaid()
        try await aHeldCleanSaysWhy()
        try await theRowsSayTheirStateInWordsAndAPartTickItsShare()
        try theChipsFollowTheD105Rules()
        try await tenRowsThenShowMore()
        try theResultLineSaysWhatWentWhere()
        try await aRealCleanLeavesItsLineUntilTheNextScan()
        try await theTileOpensTheSheetAndScansNothing()
        try theSheetReadsWorktreesBehindItsSwitch()
        print("PASS: 11 board Projects sheet checks (caption scope and age with no figure, the card's figure and the selection's size, the footer's project and worktree count with the size on the button, hidden picks said, a held Clean says why, state words with no dot and a part tick's share, All with no count and Sleeping with one, ten rows then Show more with a ticked worktree kept, the result line's Trash and for-good parts with Empty Trash and a refusal, a Clean's line until the next scan, the tile opens the sheet without scanning, worktrees read behind the sheet's switch)")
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
        try check(Sheet.make(projects: state, now: now, saved: stale).caption == "Home folder · not scanned yet", "a stale one does not")
        await state.scan()?.value
        sheet = Sheet.make(projects: state, now: now, saved: saved)
        try check(sheet.caption == "Home folder · scanned just now", "this session's scan wins, and no figure: \(sheet.caption)")
        let whole = CleanFigure(bytes: 1_800 * mb)
        try check(sheet.figure == whole.value + "\u{00A0}" + whole.unit && sheet.counts == "in 2 projects",
                  "what Clean could take: both outputs and the unlocked worktree: \(sheet.figure) \(sheet.counts)")
        try check(sheet.legend == "\(size(900)) selected" && abs(sheet.share - 0.5) < 0.001,
                  "the legend holds the selection's size: \(sheet.legend) \(sheet.share)")
        state.toggle(row: row(state, "sleeper"))
        state.toggle(row: row(state, "sleeper"))
        sheet = Sheet.make(projects: state, now: now)
        try check(sheet.legend == "Nothing selected" && sheet.share == 0, "nothing selected: \(sheet.legend)")
    }

    private static func theFooterCountsProjectsAndWorktreesAndTheButtonNamesTheSize() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        var sheet = Sheet.make(projects: state, now: now)
        try check(sheet.footerWords == "1 of 2 projects selected" && sheet.cleanTitle == "Clean \(size(900))…",
                  "the scan's ticks: \(sheet.footerWords) / \(sheet.cleanTitle)")
        state.toggle(worktree: "/wt/s-merged")
        sheet = Sheet.make(projects: state, now: now)
        try check(sheet.footerWords == "1 of 2 projects · 1 worktree selected", "both kinds are counted: \(sheet.footerWords)")
        try check(sheet.cleanTitle == "Clean \(size(1_300))…" && !sheet.footerWords.contains("GB"),
                  "the button takes the folders and the worktree, and only it names the size: \(sheet.cleanTitle)")
        state.toggle(row: row(state, "sleeper"))
        sheet = Sheet.make(projects: state, now: now)
        try check(sheet.footerWords == "Nothing selected" && sheet.cleanTitle == "Clean…" && !sheet.canClean && sheet.help == Sheet.selectFirst,
                  "nothing selected holds Clean: \(sheet.footerWords) / \(sheet.cleanTitle) / \(sheet.help)")
        state.toggle(worktree: "/wt/s-merged")
        sheet = Sheet.make(projects: state, now: now)
        try check(sheet.footerWords == "1 worktree selected" && sheet.cleanTitle == "Clean \(size(400))…" && sheet.canClean,
                  "a worktree alone: \(sheet.footerWords) / \(sheet.cleanTitle)")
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

    private static func aHeldCleanSaysWhy() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(worktree: "/wt/s-merged")
        state.worktrees?.scanElsewhere = { "Scanning Docker" }
        let sheet = Sheet.make(projects: state, now: now)
        let why = "Scanning Docker. \(CleanCopy.waitForIt)"
        try check(!sheet.canClean && sheet.footerWords == why && sheet.help == why, "core refuses a move during a scan, and the sheet says so: \(sheet.footerWords)")
        var asked = false
        state.requestClean { _, decide in asked = true; decide(false) }
        try check(!asked, "a held Clean asks nothing")
    }

    private static func theRowsSayTheirStateInWordsAndAPartTickItsShare() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        let sleeper = row(state, "sleeper")
        try check(Sheet.state(sleeper) == "\(ProjectsModel.markName(sleeper.mark)) · \(sleeper.when)" && Sheet.state(sleeper).hasPrefix("Sleeping · "),
                  "state in words (D114): \(Sheet.state(sleeper))")
        try check(Sheet.state(row(state, "busy")).hasPrefix("Active · "), "an active project: \(Sheet.state(row(state, "busy")))")
        try check(Sheet.caption(sleeper) == "\(sleeper.detail) · 2 worktrees", "the caption keeps its worktree count: \(Sheet.caption(sleeper))")
        try check(Sheet.caption(row(state, "busy")) == row(state, "busy").detail, "no count without worktrees")
        let part = CleanFigure(bytes: 900 * mb), whole = CleanFigure(bytes: sleeper.bytes)
        let first = part.unit == whole.unit ? part.value : size(900)
        try check(sleeper.tick == .mixed && Sheet.size(sleeper) == "\(first) of \(size(1_300))", "a part tick says how much: \(Sheet.size(sleeper))")
        state.toggle(row: sleeper)
        try check(Sheet.size(row(state, "sleeper")) == size(1_300), "fully ticked it says the whole: \(Sheet.size(row(state, "sleeper")))")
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
        try check(Sheet.shown(plain + [sleeper], expanded: false, open: nil).hidden.count == 4, "an unticked worktree may be behind the fold")
        try check(Sheet.shown(plain + [sleeper], expanded: false, open: sleeper.id).shown.last?.id == sleeper.id, "an open project is never behind the fold")
        state.toggle(worktree: "/wt/s-merged")
        let ticked = Sheet.shown(plain + [row(state, "sleeper")], expanded: false, open: nil)
        try check(ticked.shown.last?.id == sleeper.id && ticked.hidden.count == 3, "nor is a project holding a ticked worktree")
    }

    private static func theResultLineSaysWhatWentWhere() throws {
        let seen = PermissionObservation.observed("allowed"), blocked = PermissionObservation.blocked("blocked")
        func line(_ cleaned: UInt64, _ trashed: UInt64, _ problem: String? = nil, _ followUp: ProjectsState.TrashFollowUp = .offered,
                  finder: PermissionObservation = .observed("allowed")) -> Sheet.Result? {
            Sheet.Result.ended(cleaned: cleaned * mb, trashed: trashed * mb, problem: problem, followUp: followUp, finder: finder)
        }
        try check(line(0, 0) == nil, "no line before a Clean")
        try check(line(900, 0) == Sheet.Result(mark: .symbol("checkmark"), title: "Cleaned \(size(900))", detail: nil, actions: []),
                  "all removed for good: no Empty Trash, no Undo: \(String(describing: line(900, 0)))")
        try check(line(1_300, 400) == Sheet.Result(mark: .symbol("trash"), title: "Cleaned \(size(900)) · \(size(400)) moved to the Trash", detail: nil, actions: [.emptyTrash]),
                  "both parts, with Empty Trash: \(String(describing: line(1_300, 400)))")
        let stayed = "1 worktree stayed."
        try check(line(400, 400, stayed) == Sheet.Result(mark: .warning, title: "\(size(400)) moved to the Trash", detail: stayed, actions: [.emptyTrash]),
                  "what stayed is said in the same line: \(String(describing: line(400, 400, stayed)))")
        let refused = line(400, 400, stayed, .refused, finder: blocked)
        try check(refused?.actions == [.openAutomation] && refused?.detail == "\(stayed) \(PermissionCopy.trashNotEmptied)",
                  "a refused Empty Trash offers the way to allow it: \(String(describing: refused))")
        try check(line(400, 400, stayed, .refused, finder: seen)?.actions == [.emptyTrash], "allowed again, Empty Trash is back")
        try check(line(400, 400, nil, .emptied)?.actions == [], "once emptied there is nothing to press, and no dismiss (D104, D115)")
        try check(line(0, 0, "Nothing was moved.") == Sheet.Result(mark: .warning, title: "Nothing was moved.", detail: nil, actions: []),
                  "a Clean that took nothing says why: \(String(describing: line(0, 0, "Nothing was moved.")))")
    }

    private static func aRealCleanLeavesItsLineUntilTheNextScan() async throws {
        let fixture = await make()
        defer { fixture.cleanup() }
        let state = fixture.state
        state.toggle(row: row(state, "sleeper"))
        state.toggle(row: row(state, "sleeper"))
        state.toggle(worktree: "/wt/s-merged")
        var after = list()
        after.repos[0].worktrees.removeAll { $0.path == "/wt/s-merged" }
        fixture.worktrees.listed = after
        state.requestClean { _, decide in decide(true) }
        for _ in 0..<800 where state.cleaning || state.phase != .ready || state.worktrees?.isMoving == true {
            try await Task.sleep(for: .milliseconds(5))
        }
        try check(fixture.worktrees.moves == [["/wt/s-merged"]], "only the ticked worktree moved, through the page's Clean: \(fixture.worktrees.moves)")
        let result = Sheet.Result.of(state, finder: .observed("allowed"))
        try check(result?.title == "\(size(400)) moved to the Trash" && result?.actions == [.emptyTrash],
                  "a moved worktree counts as moved to the Trash, never as freed: \(String(describing: result))")
        await state.scan()?.value
        try check(Sheet.Result.of(state, finder: .observed("allowed")) == nil, "the next scan ends the line")
    }

    private static func theTileOpensTheSheetAndScansNothing() async throws {
        let previous = WidgetBoardSwitch.override
        defer { WidgetBoardSwitch.override = previous }
        WidgetBoardSwitch.override = true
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
        let board = WidgetBoardSwitch.override, trees = AgentWorktreesSwitch.override
        defer {
            WidgetBoardSwitch.override = board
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
        WidgetBoardSwitch.override = true
        try check(state.projectsReadWorktrees, "the board's sheet reads worktrees (D124)")
        WidgetBoardSwitch.override = false
        try check(state.projectsReadWorktrees == state.agentWorktreesOn, "with the board off, the page is as before")
        WidgetBoardSwitch.override = true
        AgentWorktreesSwitch.override = false
        try check(state.projectsReadWorktrees == state.agentWorktreesOn, "with the switch off, nothing new is read")
    }

    private static func unwrap<V>(_ value: V?, _ what: String) throws -> V {
        guard let value else { throw CheckFailure(message: "missing \(what)") }
        return value
    }
}
