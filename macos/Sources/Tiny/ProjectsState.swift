import Foundation
import Observation
import TinyEngine

// The Projects page's state (spec 2026-12-04-projects-page, D1-D16). One Scan runs a Clean scan of the five project-output categories
// on the page's own `CleanState` (spec 2026-12-10-independent-page-scans: its scan slot, results and ticks are never Smart Clean's),
// then asks core to group what it found by project (`cleanProjects`), and reads the agent worktree list through `AgentWorktreesState`
// (the Agents card's own reader; nothing here calls core's worktree methods). Build-output ticks are the page's `CleanState`'s: a project row ticks exactly its cleanable folders' candidate IDs,
// so the preview, the confirmation and the run name the same IDs the page shows, and a kept folder (no candidate) can never be ticked.
// Worktree ticks are this page's own (the Agents card's ticks are never touched); a locked worktree is never in them. A project's tick
// takes its build folders only: a worktree is a whole folder with code, ticked one by one (spec 2026-12-25-projects-worktree-safety). After
// each scan the page sets the start ticks itself: proven sleeping projects' folders only, no worktree (D5, D15). A linked worktree core
// lists as its own project is folded into its worktree row when that row can be ticked, and stays a project row otherwise (B1,
// `ProjectsModel.visible`).
//
// Two actions, each with its own button and confirmation, never one after the other: a Clean of the ticked build output through Clean's one
// path (fresh preview, consent, run), and a move of the ticked worktrees through `AgentWorktreesState.moveConfirmed`, after a dialog that
// names each one and what git ignores in it. Both are written into Clean History.
//
// Public API
//   ProjectsState(engine:clean:actions:worktrees:now:)  `scan()`, `open()`, `toggle(row:)`, `toggle(folder:)`, `toggle(worktree:)`,
//                                          `clearHidden()`, `setFilter(_:)`, `requestClean(present:)`, `cleanHeld`,
//                                          `requestMove(present:)`, `moveHeld`, `problem`, `ticksLocked`
//   ProjectsState.rows / totals            what the page draws, from `ProjectsModel` over the last grouping, the worktree list and the ticks

@MainActor @Observable
final class ProjectsState {
    /// The categories whose folders a project owns (core's `PROJECT_CATEGORIES`).
    static var categoryIDs: [String] { ProjectsPageSwitch.categoryIDs }

    enum Phase: Equatable { case idle, scanning, ready, failed(String) }

    private(set) var phase: Phase = .idle
    /// The last grouping, as core returned it.
    private var grouped: [FfiProject] = []
    /// The last grouping without the folders gone since: this page's own Clean took them (its report says so) or another state's run
    /// removed them (IS1). Rows and totals never count what is gone, and no scan is needed to drop it. A project with worktrees to tick
    /// stays with no folder left.
    var projects: [FfiProject] { ProjectsModel.without(gone, in: grouped, worktrees: listedWorktrees) }
    /// What the list no longer holds. A scan under it replaces Clean's own record of that before the new list shows, so what was gone at
    /// its start stays gone.
    private var gone: Set<String> { isScanning ? clean.goneIDs.union(goneBeforeScan) : clean.goneIDs }
    private(set) var filter: ProjectsModel.Filter = .all
    /// The project whose detail is open, by root.
    private(set) var selected: String?
    /// The worktree whose modal is open, by folder (held here so a scene can open it).
    private(set) var openedWorktree: String?
    private(set) var scannedAt: Date?
    /// A Clean or a worktree move is under way, from its confirmation until it has ended.
    private(set) var cleaning = false
    /// Clean's or the move's dialog is up: a queued scan waits for its answer.
    private(set) var confirming = false
    /// Stop was pressed during the Clean: its run ends where it is.
    private(set) var stopping = false
    /// The confirmed worktrees are moving.
    private(set) var movingWorktrees = false
    /// How many worktrees the last action moved to the Trash; 0 after a Clean. Their line offers Clean History, never Empty Trash.
    private(set) var movedWorktrees = 0
    /// Move was pressed and git is asked what it ignores in the worktrees, before the dialog; nil otherwise.
    private var asking: UUID?
    /// A Clean's or a move's question is open or on its way.
    var isAsking: Bool { confirming || asking != nil }
    /// What the last Clean took, until the next scan.
    private(set) var cleanedBytes: UInt64?
    /// The part of `cleanedBytes` that went to the Trash (build output the run moved, and worktrees); the rest was removed for good.
    private(set) var cleanedToTrash: UInt64 = 0
    /// The removed-for-good part of `cleanedBytes` is core's upper estimate (`bytesFreedIsUpperBound`): the line says `up to`.
    private(set) var cleanedIsUpperBound = false
    /// What became of the Empty Trash offered after that Clean (the board sheet's result line).
    enum TrashFollowUp: Equatable { case offered, emptied, refused }
    private(set) var trashFollowUp = TrashFollowUp.offered
    /// The ticked worktrees' folders with the commit each was ticked on: a path git reuses for another worktree is not ticked.
    @ObservationIgnored private var worktreeTickHeads: [String: String] = [:]
    /// Stands for `worktreeTickHeads` in observation.
    private var worktreeTickChanges = 0
    /// One line after a Clean or a move that could not start or left something in place (`AgentWorktreesMoveCopy.line`).
    private(set) var problem: String?

    let clean: CleanState
    /// The agent worktree list (the Agents card's state); nil leaves the page without worktrees.
    @ObservationIgnored let worktrees: AgentWorktreesState?
    /// The agent sessions the worktree list is read for. Set by `AppState`.
    @ObservationIgnored var sessions: () -> [AgentSession] = { [] }
    /// Agent worktrees are on (`AppState.agentWorktreesOn`). Set by `AppState`.
    @ObservationIgnored var readsWorktrees: () -> Bool = { true }
    @ObservationIgnored private let engine: any CleanEngine
    @ObservationIgnored let actions: ActionState
    @ObservationIgnored private let navigation = CleanCardsNavigation()
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var generation = 0
    /// The running grouping's token, so Stop reaches its git reads.
    @ObservationIgnored private var groupToken: CancellationToken?

    init(engine: any CleanEngine, clean: CleanState, actions: ActionState, worktrees: AgentWorktreesState? = nil,
         now: @escaping () -> Date = Date.init) {
        self.engine = engine
        self.clean = clean
        self.actions = actions
        self.worktrees = worktrees
        self.now = now
        // A new list or size read: ticks it no longer allows (locked now, gone, its path reused) are dropped for good.
        worktrees?.listed = { [weak self] in self?.pruneWorktreeTicks() }
    }

    var currentDate: Date { now() }

    // MARK: Model

    private var listedWorktrees: [AgentWorktreeGroup] {
        guard let worktrees, readsWorktrees(), worktrees.model.phase == .listed else { return [] }
        return worktrees.model.groups
    }

    /// The listed worktrees under the project at their repo's root, by project root.
    var attached: [String: [ProjectsModel.Attached]] {
        guard let worktrees, readsWorktrees(), worktrees.model.phase == .listed else { return [:] }
        return ProjectsModel.attach(worktrees.model.groups, to: projects, sized: worktrees.model.sized)
    }

    /// The projects the page shows: a flagged linked worktree whose worktree row can take it is left out (B1).
    var shownProjects: [FfiProject] { ProjectsModel.visible(projects, attached: attached) }

    /// Every project candidate ID the last scan found.
    private var candidateIDs: Set<String> {
        Set(projects.flatMap { $0.outputs.compactMap(\.candidateId) })
    }

    /// The candidate IDs of the projects shown: a folded linked worktree's folders go with its worktree row, never on their own.
    private var shownCandidateIDs: Set<String> {
        Set(shownProjects.flatMap { $0.outputs.compactMap(\.candidateId) })
    }

    /// The ticked project folders: Clean's selection inside the shown projects, never a kept, held or folded one.
    /// While a scan runs under the kept list they stay as they were at its start: Clean's own start selection stands for a moment before
    /// the new list's.
    var ticked: Set<String> { (keepsList ? keptSelection : clean.selection).intersection(shownCandidateIDs).subtracting(gone) }

    /// The worktrees that can be ticked here now: listed, under a project row, not locked.
    private var tickable: [String: ProjectsModel.Attached] {
        Dictionary(attached.values.flatMap(ProjectsModel.unlocked).map { ($0.row.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The ticked worktrees that count: tickable now, on the commit they were ticked on. Every project's, whatever the filter shows.
    var tickedWorktrees: Set<String> {
        _ = worktreeTickChanges
        let tickable = tickable
        return Set(worktreeTickHeads.filter { tickable[$0.key]?.row.head == $0.value }.keys)
    }

    var rows: [ProjectsModel.Row] {
        ProjectsModel.rows(shownProjects, ticked: ticked, filter: filter, worktrees: attached, tickedWorktrees: tickedWorktrees, now: now())
    }
    var totals: ProjectsModel.Totals {
        ProjectsModel.totals(shownProjects, ticked: ticked, worktrees: attached, tickedWorktrees: tickedWorktrees)
    }
    /// Xcode's part of what the totals count: its DerivedData folders a tick can take. Nil when the scan did not read them: core
    /// skips them while Xcode or a build runs.
    var xcodeBuildBytes: UInt64? {
        let categories = clean.categories.filter { $0.id == FoundMoreSections.XcodeBuild.categoryID }
        for category in categories {
            switch category.status {
            case .appRunning, .failed: return nil
            default: break
            }
        }
        let ids = Set(categories.flatMap(\.candidates).map(\.id))
        return shownProjects.flatMap(ProjectsModel.cleanable).filter { $0.candidateId.map(ids.contains) ?? false }
            .reduce(UInt64(0)) { $0.saturatingAdd($1.sizeBytes) }
    }
    var hiddenPicks: Int {
        ProjectsModel.hiddenPicks(shownProjects, ticked: ticked, filter: filter, worktrees: attached, tickedWorktrees: tickedWorktrees)
    }
    var hiddenWorktreePicks: Int {
        ProjectsModel.hiddenWorktreePicks(shownProjects, filter: filter, worktrees: attached, tickedWorktrees: tickedWorktrees)
    }
    var isScanning: Bool { phase == .scanning }
    /// The running scan keeps the last list on the sheet, to look at only, until its own is grouped (D291).
    private(set) var keepsList = false
    @ObservationIgnored private var keptSelection: Set<String> = []
    @ObservationIgnored private var goneBeforeScan: Set<String> = []

    /// A scan ended with no list of its own while the last one stands: that one is back, and a failure says why on its line.
    private func keepList(failure: String? = nil) {
        if let failure { problem = [problem, LargeFilesState.rescanFailed(failure)].compactMap { $0 }.joined(separator: " ") }
        keepsList = false
        phase = .ready
    }

    /// The scan ended after its Clean half replaced every item: core now knows the folders by new IDs only, so the list that stays takes
    /// them by path, with the ticks it had, less any Clean's
    /// own scan did not carry (an item that needs more care now, or that a rule holds). A folder the new scan did not find leaves it, and one only the new scan found stays unticked.
    private func moveListToNewItems() {
        let items = clean.categories.filter { Self.categoryIDs.contains($0.id) }.flatMap(\.candidates)
        let ids = Dictionary(items.map { ($0.path, $0.id) }, uniquingKeysWith: { first, _ in first })
        let lost = grouped.flatMap(\.outputs).filter { ids[$0.path] == nil }.compactMap(\.candidateId)
        var ticks: Set<String> = []
        grouped = ProjectsModel.without(goneBeforeScan.union(lost), in: grouped, worktrees: listedWorktrees).map { project in
            var project = project
            project.outputs = project.outputs.map { output in
                guard let old = output.candidateId, let new = ids[output.path] else { return output }
                if keptSelection.contains(old) { ticks.insert(new) }
                var output = output
                output.candidateId = new
                return output
            }
            return project
        }
        clean.setTicks(of: Set(items.map(\.id)), to: ticks.intersection(clean.selection), byPerson: false)
    }
    var selectedProject: FfiProject? { projects.first { $0.root == selected } }

    // MARK: Scan

    /// The page's Clean scan of the five categories, then the grouping, then the start ticks (D5); the worktree list is read beside it.
    /// It runs beside Smart Clean's scan (IS1). A scan Clean refuses (a write elsewhere) leaves the page as it was.
    @discardableResult
    func scan() -> Task<Void, Never>? {
        guard phase != .scanning, !cleaning else { return nil }
        // A scoped hand scan: `group` sets the start ticks (a `selecting: false` scan would leave Clean's start for later, which once
        // ticked every project's output).
        let kept = clean.selection, gone = clean.goneIDs
        guard let task = clean.scan(categoryIDs: Self.categoryIDs) else { return nil }
        generation += 1
        let mine = generation
        keptSelection = kept
        goneBeforeScan = gone
        keepsList = phase == .ready && !projects.isEmpty
        phase = .scanning
        asking = nil
        clearResult()
        let listing = open()
        return Task {
            await task.value
            await finishScan(generation: mine)
            await listing?.value
        }
    }

    /// The Clean half of scan `mine` has ended: its folders are grouped, or the list from before it comes back.
    private func finishScan(generation mine: Int) async {
        guard generation == mine else { return }
        // Clean stays ready on its earlier discovery after a Stop or a failure, so those come first: grouping that discovery again would
        // read git after Stop, date the earlier list as new and put the start ticks over the person's.
        if clean.scanCancelled {
            // The person's Stop is not a failure: the page goes back to what it showed before.
            if scannedAt == nil { phase = .idle } else { keepList() }
        } else if clean.phase == .ready, !clean.scanFailed {
            await group(generation: mine)
        } else {
            let failure = clean.scanFailure ?? clean.error?.message ?? CleanCopy.scanStoppedMessage
            if projects.isEmpty { phase = .failed(failure) } else { keepList(failure: failure) }
        }
    }

    #if TINY_SNAPSHOTS
    /// A scene's ended Clean: the figures a run would have left. No scene runs a Clean.
    func showResultForScene(cleaned: UInt64, toTrash: UInt64, problem line: String?, upperBound: Bool = false, worktrees: Int = 0) {
        cleanedBytes = cleaned
        movedWorktrees = worktrees
        cleanedToTrash = toTrash
        cleanedIsUpperBound = upperBound
        problem = line
    }
    #endif

    /// Empty Trash from the result line ran, or ended on macOS refusing Finder Automation.
    func noteTrashEmptied() { trashFollowUp = .emptied }
    func noteEmptyTrashRefused() { trashFollowUp = .refused }
    /// Empty Trash on this sheet emptied the Trash. The sheet then says what that freed, so a Clean that left nothing
    /// to explain ends its own line; one with a problem, or that also removed something for good, keeps it.
    func trashEmptiedHere() {
        noteTrashEmptied()
        if problem == nil, (cleanedBytes ?? 0) <= cleanedToTrash { dismissNotice() }
    }

    /// The result line's ×: the ended Clean's line and its problem go together. Nothing runs, and nothing while a Clean does.
    func dismissNotice() {
        guard !cleaning else { return }
        clearResult()
    }

    private func clearResult() {
        cleanedBytes = nil
        cleanedToTrash = 0
        cleanedIsUpperBound = false
        movedWorktrees = 0
        trashFollowUp = .offered
        problem = nil
    }

    /// The folders to leave alone changed and core dropped the page's scan and the worktree list: the page is as before a scan.
    func forgetList() {
        guard phase != .scanning, !cleaning else { return }
        generation += 1
        grouped = []
        selected = nil
        openedWorktree = nil
        scannedAt = nil
        asking = nil
        clearResult()
        setWorktreeTicks([:])
        phase = .idle
        worktrees?.forgetList()
    }

    /// Stop: the page's own scan or its grouping (git reads), never Smart Clean's scan.
    func cancel() {
        clean.cancel()
        groupToken?.cancel()
    }

    /// Stop during the Clean: its run ends where it is. A worktree move is short and ends on its own, so the notice's Stop is off while it
    /// goes.
    func stopClean() {
        guard cleaning, !movingWorktrees, !stopping else { return }
        stopping = true
        if clean.phase == .executing { clean.cancel() }
    }

    /// The sheet closed while git was asked about the ticked worktrees: the press goes with it, and no dialog opens over the board.
    func sheetClosed() { asking = nil }

    /// The floating notice while the Clean runs: its count and Stop (`PageCleanRunNotice`); nil while none runs.
    var runNotice: PageCleanRunNotice? {
        PageCleanRunNotice.of(clean: clean, cleaning: cleaning, stopping: stopping, after: movingWorktrees ? ProjectsCleanCopy.movingWorktrees : nil)
    }

    /// The page opened, or a scan started: one read of the worktree list and the sizes it lacks (the Agents card's reader). Nothing
    /// while worktrees are off or a move runs (the move reads the list itself when it ends).
    @discardableResult
    func open() -> Task<Void, Never>? {
        guard let worktrees, readsWorktrees(), !worktrees.isMoving else { return nil }
        return worktrees.open(sessions: sessions())
    }

    /// The board sheet opened (D94): the worktree list is read only once the sheet holds a list; a never-scanned one reads nothing
    /// (a scan reads it itself).
    @discardableResult
    func openSheet() -> Task<Void, Never>? {
        phase == .ready ? open() : nil
    }

    private func group(generation mine: Int) async {
        let token = CancellationToken()
        groupToken = token
        defer { if groupToken === token { groupToken = nil } }
        do {
            let found = try await engine.cleanProjects(token: token)
            guard generation == mine else { return }
            grouped = found
            scannedAt = now()
            // D5: the start ticks are the proven sleeping projects' folders; the rest start unticked, whatever Clean's own start was.
            // Over every item of the page's categories, not only the grouped ones: Clean's start must leave no ungrouped folder ticked.
            let pageItems = Set(clean.categories.filter { Self.categoryIDs.contains($0.id) }.flatMap(\.candidates).map(\.id))
            clean.setTicks(of: candidateIDs.union(pageItems), to: ProjectsModel.initialTicks(found), byPerson: false)
            // D15: a scan ticks no worktree.
            setWorktreeTicks([:])
            if selected.map({ root in !found.contains { $0.root == root } }) == true { selected = nil }
            keepsList = false
            phase = .ready
        } catch {
            guard generation == mine else { return }
            moveListToNewItems()
            if case .Cancelled? = error as? FfiError {
                if scannedAt == nil { phase = .idle } else { keepList() }
            } else if keepsList {
                keepList(failure: CleanCopy.error(error, during: .scan).message)
            } else {
                phase = .failed(CleanCopy.error(error, during: .scan).message)
            }
        }
    }

    // MARK: Ticks and filter

    func setFilter(_ next: ProjectsModel.Filter) { filter = next }

    func select(_ root: String?) { selected = root }

    func openWorktree(_ id: String?) { openedWorktree = id }

    /// The ticks wait while the Clean runs and while its preview loads (release 0.17 B11): a tick then drops that preview, no dialog
    /// appears, and the press puts the build-output ticks from before it back, so a folder just unticked would be ticked again. They wait
    /// too while a pressed Move asks git about its worktrees: its dialog lists the ones ticked at the press.
    var ticksLocked: Bool { cleaning || isScanning || clean.previewLoading || asking != nil }

    private var canTick: Bool { phase == .ready && !ticksLocked }

    private func setWorktreeTicks(_ next: [String: String]) {
        guard next != worktreeTickHeads else { return }
        worktreeTickHeads = next
        worktreeTickChanges &+= 1
    }

    private func pruneWorktreeTicks() {
        let tickable = tickable
        setWorktreeTicks(worktreeTickHeads.filter { tickable[$0.key]?.row.head == $0.value })
    }

    /// A row's tick: its cleanable folders on, or off when they are all on already; a partly ticked row ticks the rest. Never a worktree,
    /// on or off. Nothing happens to a row with nothing to take, or while a scan or a Clean runs.
    func toggle(row: ProjectsModel.Row) {
        guard canTick, row.tick != .disabled else { return }
        let ids = Set(row.candidateIDs).intersection(shownCandidateIDs)
        let on = row.tick != .on
        clean.setTicks(of: ids, to: on ? ids : [])
    }

    /// One folder of an open project: on when off, off when on. Kept folders have no candidate and never reach here.
    func toggle(folder id: String) {
        guard canTick, shownCandidateIDs.contains(id) else { return }
        clean.setTicks(of: [id], to: ticked.contains(id) ? [] : [id])
    }

    /// One worktree row: on when off, off when on. A locked worktree, or one no project row shows, never changes. An unmeasurable one
    /// can be ticked; the move then waits until it is unticked.
    func toggle(worktree id: String) {
        guard canTick, let item = tickable[id] else { return }
        var next = worktreeTickHeads
        next[id] = tickedWorktrees.contains(id) ? nil : item.row.head
        setWorktreeTicks(next)
    }

    /// The status line's `Clear`: unticks every folder and worktree of the projects the filter hides.
    func clearHidden() {
        guard canTick else { return }
        let hidden = ProjectsModel.hidden(shownProjects, filter: filter)
        let ids = Set(hidden.flatMap { $0.outputs.compactMap(\.candidateId) })
        if !ids.isEmpty { clean.setTicks(of: ids, to: []) }
        let attached = attached
        var next = worktreeTickHeads
        for id in hidden.flatMap({ (attached[$0.root] ?? []).map(\.row.id) }) { next[id] = nil }
        setWorktreeTicks(next)
    }

    // MARK: Clean

    /// The scope of the build-output part: exactly the ticked project folders.
    var scope: CleanControlScope {
        let removal = clean.cachedHeadroomBasis.selection(ticked, in: Set(Self.categoryIDs)).whole
        return CleanControlScope(name: "project build output", removal: removal)
    }

    private func operations(_ hooks: CleanRowsHooks) -> CleanCardsOperations {
        var operations = CleanCardsOperations(clean: clean, navigation: navigation, screen: .developer, hooks: hooks)
        operations.screenScoped = false
        return operations
    }

    /// The ticked worktrees as the list shows them now, every project's whatever the filter shows (S1): the same set the totals add up,
    /// the dialog lists and the move takes. Ordered as the page lists them.
    private var tickedWorktreeRows: [AgentWorktreeRow] {
        let ticked = tickedWorktrees
        let attached = attached
        return ProjectsModel.rows(shownProjects, ticked: [], filter: .all, worktrees: attached, tickedWorktrees: ticked, now: now())
            .flatMap(\.worktrees).filter(\.ticked)
            .compactMap { row in attached[row.project]?.first { $0.row.id == row.id }?.row }
    }

    /// Why nothing here can start now, whichever button is pressed.
    private var held: String? {
        if phase == .scanning { return CleanCopy.waitForScan }
        if cleaning { return CleanCopy.waitForClean }
        return asking == nil ? nil : CleanCopy.waitForAction
    }

    /// Why Clean cannot start now (its tooltip); nil when it can.
    var cleanHeld: String? {
        if let held { return held }
        guard !ticked.isEmpty else { return ProjectsCleanCopy.nothingTicked }
        return operations(CleanRowsHooks()).blocker(scope, busy: actions.isRunning)
    }

    /// Why the ticked worktrees cannot move now (the button's tooltip); nil when they can.
    var moveHeld: String? {
        if let held { return held }
        let totals = totals
        if totals.pickedWorktrees == 0 { return ProjectsCleanCopy.nothingTicked }
        if totals.unmeasurableWorktrees { return ProjectsCleanCopy.unmeasurable }
        if totals.unmeasuredWorktrees { return ProjectsCleanCopy.measuring }
        if actions.isRunning || worktrees?.isMoving == true || clean.previewLoading || clean.pendingConfirmation != nil { return CleanCopy.waitForAction }
        // A write elsewhere (Homebrew's, beside which this page may scan) holds core's gate alone.
        if clean.writeElsewhere() { return clean.heldBy().map(RunningScan.waitFor) ?? CleanCopy.waitForAction }
        // Core refuses a worktree move while any scan runs.
        return worktrees?.scanElsewhere().map { "\($0). \(CleanCopy.waitForIt)" }
    }

    typealias Present = @MainActor (ConfirmationCopy, @escaping @MainActor (Bool) -> Void) -> Void

    /// The Clean (D12, D14): the ticked build output and nothing else. `present` shows one confirmation, once a fresh preview of exactly
    /// those folders says what it takes (S3), and answers once. Confirmed, the build output runs through Clean's path. A cancel changes
    /// nothing; the ticks a refused or cancelled Clean staged go back as they were (`restoresTicksWithoutRun`).
    func requestClean(present: @escaping Present) {
        guard cleanHeld == nil else { return }
        problem = nil
        let projectCount = totals.pickedProjects
        let started = RunBox()
        var hooks = CleanRowsHooks()
        hooks.restoresTicksWithoutRun = true
        hooks.cleanConfirmed = { [clean] confirmed in
            started.run = confirmed.run
            // Read now: Clean's error says why its run did not start, and putting its ticks back clears it.
            if confirmed.run == nil { started.refusal = clean.error?.message }
        }
        // The preview failed or something held the engine: no dialog, and the page says why instead of staying silent.
        hooks.noConfirmation = { [weak self] in
            guard let self else { return }
            problem = clean.error?.message ?? ProjectsCleanCopy.previewFailed
        }
        var operations = operations(hooks)
        operations.showConfirmation = { [weak self] clean, copy, _, decide in
            let words = clean.preview.map {
                ProjectsCleanCopy.confirmation(ProjectsCleanCopy.Output(projects: projectCount, selected: $0.bytesSelected, split: clean.selectionSplit,
                                                                        comesBack: !clean.previewComesBackChanged))
            }
            self?.confirming = true
            present(words ?? copy) { confirmed in
                self?.confirming = false
                // A scan elsewhere holds the run up without Clean calling back: its words, read before the answer clears them.
                let held = clean.scanElsewhere()
                // Clean's own answer first: a confirmed preview starts its run (or is refused) right here, a cancel restores the ticks.
                decide(confirmed)
                guard confirmed, let self else { return }
                if let run = started.run {
                    self.run(run)
                } else {
                    self.problem = started.refusal ?? held.map { "\($0). \(CleanCopy.waitForIt)" } ?? clean.error?.message ?? ActionCopy.busy.text
                }
            }
        }
        operations.requestClean(scope, rowID: nil, busy: actions.isRunning)
    }

    /// The worktree move: git is asked what it ignores in each ticked worktree, then `present` shows one confirmation that names every
    /// folder. Confirmed, exactly those move, each as the dialog showed it, branch and commit included (core checks each again).
    func requestMove(present: @escaping Present) {
        guard moveHeld == nil, let worktrees else { return }
        problem = nil
        let pressed = tickedWorktreeRows
        guard !pressed.isEmpty else { return }
        let mine = UUID()
        asking = mine
        Task {
            let ignored = await worktrees.ignored(in: pressed)
            guard asking == mine else { return }
            asking = nil
            confirming = true
            present(ProjectsCleanCopy.moveConfirmation(pressed, ignored: ignored)) { [weak self] confirmed in
                self?.confirming = false
                if confirmed { self?.runMove(pressed) }
            }
        }
    }

    /// A confirmed Clean: `cleaning` holds until it has ended, and `cleanedBytes` is set then, from what it reported. Nothing is scanned
    /// again: the rows drop what the report says went (`projects`). Only a run whose outcome is unknown (it threw) scans again.
    private func run(_ build: Task<Void, Never>) {
        clearResult()
        cleaning = true
        stopping = false
        let roots = Dictionary(projects.flatMap { project in project.outputs.compactMap { $0.candidateId.map { ($0, project.root) } } },
                               uniquingKeysWith: { first, _ in first })
        Task {
            await build.value
            var cleaned: UInt64 = 0
            var lines: [String] = []
            if clean.reportRun != nil, let report = clean.report {
                cleaned = report.bytesFreed.saturatingAdd(report.bytesMovedToTrash)
                cleanedToTrash = report.bytesMovedToTrash
                cleanedIsUpperBound = report.bytesFreedIsUpperBound
                // What the run left, by cause: the hero's `Cleaned` alone read as if everything ticked had gone.
                lines = ProjectsCleanCopy.left(report)
                await record(report, roots: roots, bytes: cleaned)
            } else if let error = clean.error {
                // The run threw: nothing is known to have moved, and the page says why.
                lines.append(error.message)
            }
            problem = lines.isEmpty ? nil : lines.joined(separator: " ")
            cleanedBytes = cleaned
            cleaning = false
            stopping = false
            // A run that threw left no report: what moved is unknown, so the page reads the disk again rather than guess.
            keptSelection = clean.selection
            goneBeforeScan = clean.goneIDs
            if clean.error?.needsRescan == true, let task = clean.scan(categoryIDs: Self.categoryIDs, keepingFeedback: true) {
                generation += 1
                let mine = generation
                keepsList = !projects.isEmpty
                phase = .scanning
                await task.value
                await finishScan(generation: mine)
            }
            await open()?.value
        }
    }

    /// Clean History's line for a Clean: the folders that went and the projects they were in.
    private func record(_ report: FfiRemovalReport, roots: [String: String], bytes: UInt64) async {
        guard let worktrees, readsWorktrees() else { return }
        let gone = report.results.filter { result in
            switch result.outcome {
            case .movedToTrash, .deleted, .pruned: true
            default: false
            }
        }
        guard !gone.isEmpty else { return }
        let projects = Set(gone.map { roots[$0.candidateId] ?? $0.candidateId })
        await worktrees.recordBuildOutput(folders: gone.count, projects: projects.count, bytes: bytes)
    }

    /// The confirmed worktrees, through the Agents card's mover (no second dialog, the card's ticks untouched). The figure and the line
    /// come from core's report.
    private func runMove(_ pressed: [AgentWorktreeRow]) {
        guard let worktrees else { return }
        // The sheet may have started a Clean or a scan while the dialog was open.
        if let held { problem = held; return }
        switch worktrees.moveConfirmed(pressed) {
        case .refused(let reason):
            problem = reason
        case .started(let move):
            clearResult()
            cleaning = true
            movingWorktrees = true
            Task {
                let result = await move.value
                var next = worktreeTickHeads
                for row in pressed { next[row.id] = nil }
                setWorktreeTicks(next)
                let moved = pressed.filter { result.moved.contains($0.id) }
                movedWorktrees = moved.count
                cleanedBytes = moved.reduce(UInt64(0)) { $0 + ($1.bytes ?? 0) }
                cleanedToTrash = cleanedBytes ?? 0
                problem = result.line
                movingWorktrees = false
                cleaning = false
                await open()?.value
            }
        }
    }
}

/// The build-output run a confirmed preview started (or why none did), handed from Clean's hook to the page's answer.
@MainActor private final class RunBox {
    var run: Task<Void, Never>?
    var refusal: String?
}
