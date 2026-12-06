import Foundation
import Observation
import TinyEngine

// The Projects page's state (spec 2026-12-04-projects-page, D1-D16). One Scan runs Clean's own scan of the five project-output categories
// (the shared `CleanState`, so the queue, the scan slots, Kept paths and the ticks are Clean's), then asks core to group what it found
// by project (`cleanProjects`), and reads the agent worktree list through `AgentWorktreesState` (the Agents card's own reader; nothing
// here calls core's worktree methods). Build-output ticks are Clean's: a project row ticks exactly its cleanable folders' candidate IDs,
// so the preview, the confirmation and the run name the same IDs the page shows, and a kept folder (no candidate) can never be ticked.
// Worktree ticks are this page's own set of folders; a locked worktree is never in it. After each scan the page sets the start ticks
// itself: proven sleeping projects' folders only, no worktree (D5, D15).
//
// One Clean (D12, D14, D16): one confirmation names both kinds; on confirm the build output runs through Clean's one path (fresh preview,
// consent, run) and, after that run has ended, the ticked worktrees move through `AgentWorktreesState` with no second dialog.
//
// Public API
//   ProjectsState(engine:clean:actions:worktrees:now:)  `scan()`, `open()`, `toggle(row:)`, `toggle(folder:)`, `toggle(worktree:)`,
//                                          `clearHidden()`, `setFilter(_:)`, `requestClean(present:)`, `cleanHeld`, `problem`
//   ProjectsState.rows / totals            what the page draws, from `ProjectsModel` over the last grouping, the worktree list and the ticks
//   ProjectsState.sidebarFigure            the ticked bytes beside the sidebar row, nil while a scan runs or nothing is ticked

@MainActor @Observable
final class ProjectsState {
    /// The categories whose folders a project owns (core's `PROJECT_CATEGORIES`).
    static var categoryIDs: [String] { ProjectsPageSwitch.categoryIDs }

    enum Phase: Equatable { case idle, scanning, ready, failed(String) }

    private(set) var phase: Phase = .idle
    private(set) var projects: [FfiProject] = []
    private(set) var filter: ProjectsModel.Filter = .all
    /// The project whose detail is open, by root.
    private(set) var selected: String?
    /// The worktree whose modal is open, by folder (held here so a scene can open it).
    private(set) var openedWorktree: String?
    private(set) var scannedAt: Date?
    /// A Clean is under way, from the confirmation until both of its parts have ended.
    private(set) var cleaning = false
    /// The scan waits behind Smart Clean's: Clean runs one scan at a time and queued this one.
    private(set) var waitingForClean = false
    /// What the last Clean took, until the next scan.
    private(set) var cleanedBytes: UInt64?
    /// The ticked worktrees' folders, as the user left them; `tickedWorktrees` is what of it still counts.
    private(set) var worktreeTicks: Set<String> = []
    /// One line after a Clean whose worktree part left rows in place or could not start (`AgentWorktreesMoveCopy.line`); nil otherwise.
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

    init(engine: any CleanEngine, clean: CleanState, actions: ActionState, worktrees: AgentWorktreesState? = nil,
         now: @escaping () -> Date = Date.init) {
        self.engine = engine
        self.clean = clean
        self.actions = actions
        self.worktrees = worktrees
        self.now = now
    }

    var currentDate: Date { now() }

    // MARK: Model

    /// Every project candidate ID the last scan found.
    private var candidateIDs: Set<String> {
        Set(projects.flatMap { $0.outputs.compactMap(\.candidateId) })
    }

    /// The ticked project folders: Clean's selection inside the page's categories, never a kept or held one.
    var ticked: Set<String> { clean.selection.intersection(candidateIDs).subtracting(clean.goneIDs) }

    /// The listed worktrees under the project each belongs to, by project root.
    var attached: [String: [ProjectsModel.Attached]] {
        guard let worktrees, readsWorktrees(), worktrees.model.phase == .listed else { return [:] }
        return ProjectsModel.attach(worktrees.model.groups, to: projects)
    }

    /// The worktrees that can be ticked here now: listed, under a project row, not locked.
    private var tickable: [String: ProjectsModel.Attached] {
        Dictionary(attached.values.flatMap(ProjectsModel.unlocked).map { ($0.row.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The ticked worktrees that count: still listed under a project row and not locked.
    var tickedWorktrees: Set<String> { worktreeTicks.intersection(tickable.keys) }

    var rows: [ProjectsModel.Row] {
        ProjectsModel.rows(projects, ticked: ticked, filter: filter, worktrees: attached, tickedWorktrees: tickedWorktrees, now: now())
    }
    var totals: ProjectsModel.Totals {
        ProjectsModel.totals(projects, ticked: ticked, worktrees: attached, tickedWorktrees: tickedWorktrees)
    }
    var hiddenPicks: Int {
        ProjectsModel.hiddenPicks(projects, ticked: ticked, filter: filter, worktrees: attached, tickedWorktrees: tickedWorktrees)
    }
    var hiddenWorktreePicks: Int {
        ProjectsModel.hiddenWorktreePicks(projects, filter: filter, worktrees: attached, tickedWorktrees: tickedWorktrees)
    }
    var isScanning: Bool { phase == .scanning }
    var selectedProject: FfiProject? { projects.first { $0.root == selected } }

    /// The ticked bytes beside the sidebar row (build output plus worktrees); nothing while a scan runs or when nothing is ticked.
    var sidebarFigure: String? {
        guard phase != .scanning else { return nil }
        let bytes = totals.pickedBytes
        return bytes > 0 ? SmartCleanBand.sidebarFigure(bytes: bytes, mark: .exact) : nil
    }

    // MARK: Scan

    /// Clean's scan of the five categories, then the grouping, then the start ticks (D5); the worktree list is read beside it. Pressed
    /// while Smart Clean scans or a Clean runs, Clean queues it (one Clean scan at a time): the page waits for that queued scan, says
    /// so, then groups. A scan Clean refuses leaves the page as it was.
    @discardableResult
    func scan() -> Task<Void, Never>? {
        guard phase != .scanning, !cleaning else { return nil }
        let task = clean.scan(categoryIDs: Self.categoryIDs, selecting: false)
        let queued = task == nil ? clean.queuedScanEnd() : nil
        guard task != nil || queued != nil else { return nil }
        generation += 1
        let mine = generation
        phase = .scanning
        waitingForClean = queued != nil
        cleanedBytes = nil
        problem = nil
        let listing = open()
        return Task {
            if let task {
                await task.value
            } else if let queued {
                let ran = await queued.value
                guard generation == mine else { return }
                waitingForClean = false
                guard ran else {
                    phase = projects.isEmpty ? .idle : .ready
                    return
                }
            }
            guard generation == mine else { return }
            if clean.phase == .ready, clean.error == nil || clean.discovery != nil {
                await group(generation: mine)
            } else {
                phase = projects.isEmpty ? .failed(clean.error?.message ?? CleanCopy.scanStoppedMessage) : .ready
            }
            await listing?.value
        }
    }

    func cancel() { clean.cancel() }

    /// The page opened, or a scan started: one read of the worktree list and the sizes it lacks (the Agents card's reader). Nothing
    /// while worktrees are off or a move runs (the move reads the list itself when it ends).
    @discardableResult
    func open() -> Task<Void, Never>? {
        guard let worktrees, readsWorktrees(), !worktrees.isMoving else { return nil }
        return worktrees.open(sessions: sessions())
    }

    private func group(generation mine: Int) async {
        do {
            let found = try await engine.cleanProjects(inFolder: false, token: CancellationToken())
            guard generation == mine else { return }
            projects = found
            scannedAt = now()
            // D5: the start ticks are the proven sleeping projects' folders; the rest start unticked, whatever Clean's own start was.
            clean.setTicks(of: candidateIDs, to: ProjectsModel.initialTicks(found))
            // D15: a scan ticks no worktree.
            worktreeTicks = []
            if selected.map({ root in !found.contains { $0.root == root } }) == true { selected = nil }
            phase = .ready
        } catch {
            guard generation == mine else { return }
            phase = .failed(CleanCopy.error(error, during: .scan).message)
        }
    }

    // MARK: Ticks and filter

    func setFilter(_ next: ProjectsModel.Filter) { filter = next }

    func select(_ root: String?) { selected = root }

    func openWorktree(_ id: String?) { openedWorktree = id }

    private var canTick: Bool { phase == .ready && !cleaning }

    /// A click on a row (D15): its cleanable folders and every unlocked worktree under it on, or all off when they are all on already;
    /// a partly ticked row ticks the rest. Nothing happens to a row with nothing to take, or while a scan or a Clean runs.
    func toggle(row: ProjectsModel.Row) {
        guard canTick, row.tick != .disabled else { return }
        let ids = Set(row.candidateIDs)
        let on = row.tick != .on
        clean.setTicks(of: ids, to: on ? ids : [])
        // Only worktrees that can be ticked now: a locked one is never in `worktreeIDs`, and the list may have changed since.
        let worktreeIDs = Set(row.worktreeIDs).intersection(tickable.keys)
        if on { worktreeTicks.formUnion(worktreeIDs) } else { worktreeTicks.subtract(worktreeIDs) }
    }

    /// One folder of an open project: on when off, off when on. Kept folders have no candidate and never reach here.
    func toggle(folder id: String) {
        guard canTick, candidateIDs.contains(id) else { return }
        clean.setTicks(of: [id], to: ticked.contains(id) ? [] : [id])
    }

    /// One worktree row: on when off, off when on. A locked worktree, or one no project row shows, never changes.
    func toggle(worktree id: String) {
        guard canTick, tickable[id] != nil else { return }
        if worktreeTicks.contains(id) { worktreeTicks.remove(id) } else { worktreeTicks.insert(id) }
    }

    /// The status line's `Clear`: unticks every folder and worktree of the projects the filter hides.
    func clearHidden() {
        guard canTick else { return }
        let hidden = ProjectsModel.hidden(projects, filter: filter)
        let ids = Set(hidden.flatMap { $0.outputs.compactMap(\.candidateId) })
        if !ids.isEmpty { clean.setTicks(of: ids, to: []) }
        let attached = attached
        worktreeTicks.subtract(hidden.flatMap { (attached[$0.root] ?? []).map(\.row.id) })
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

    /// The ticked worktrees in the page's order, with what the dialog names of them.
    private var tickedWorktreeRows: [ProjectsModel.WorktreeRow] {
        rows.flatMap(\.worktrees).filter(\.ticked)
    }

    /// Why Clean cannot start now (its tooltip); nil when it can.
    var cleanHeld: String? {
        if phase == .scanning { return CleanCopy.waitForScan }
        if cleaning { return CleanCopy.waitForClean }
        let totals = totals
        if ticked.isEmpty && totals.pickedWorktrees == 0 { return ProjectsCleanCopy.nothingTicked }
        if totals.unmeasuredWorktrees { return ProjectsCleanCopy.measuring }
        if totals.pickedWorktrees > 0 {
            if actions.isRunning || worktrees?.isMoving == true { return CleanCopy.waitForAction }
            // Core refuses a worktree move while any scan runs.
            if let scan = worktrees?.scanElsewhere() { return "\(scan). \(CleanCopy.waitForIt)" }
        }
        guard !ticked.isEmpty else { return nil }
        return operations(CleanRowsHooks()).blocker(scope, busy: actions.isRunning)
    }

    /// The one Clean (D12, D14): `present` shows one confirmation for everything ticked and answers once. Confirmed, the build output
    /// runs through Clean's path (a fresh preview of exactly the ticked folders, then the run) and, once that run has ended, the
    /// ticked worktrees move. A cancel changes nothing; the build-output ticks a refused or cancelled Clean staged go back as they were
    /// (`restoresTicksWithoutRun`). With only worktrees ticked, no Clean preview is asked for.
    func requestClean(present: @escaping @MainActor (ConfirmationCopy, @escaping @MainActor (Bool) -> Void) -> Void) {
        guard cleanHeld == nil else { return }
        problem = nil
        let totals = totals
        let worktreeRows = tickedWorktreeRows
        let picked = ProjectsCleanCopy.Ticked(outputBytes: totals.pickedOutputBytes, outputProjects: totals.pickedProjects,
                                              worktreePaths: worktreeRows.map(\.id), worktreeBytes: totals.pickedWorktreeBytes)
        // What the dialog showed of each worktree: the move takes a row only while the list still shows it on that branch and commit.
        let shown = Dictionary(worktreeRows.compactMap { row in
            worktrees?.model.rows.first { $0.id == row.id }.map { (row.id, $0) }
        }, uniquingKeysWith: { first, _ in first })
        guard !ticked.isEmpty else {
            present(ProjectsCleanCopy.confirmation(picked)) { [weak self] confirmed in
                guard confirmed else { return }
                self?.run(build: nil, worktrees: shown, outputBytes: 0)
            }
            return
        }
        let asked = scope
        let started = RunBox()
        var hooks = CleanRowsHooks()
        hooks.restoresTicksWithoutRun = true
        hooks.cleanConfirmed = { confirmed in started.run = confirmed.run }
        var operations = operations(hooks)
        operations.showConfirmation = { [weak self] _, copy, _, decide in
            let permanent = copy.isDestructive ? copy.message : nil
            present(ProjectsCleanCopy.confirmation(picked, permanent: permanent)) { confirmed in
                // Clean's own answer first: a confirmed preview starts its run (or is refused) right here, a cancel restores the ticks.
                decide(confirmed)
                guard confirmed else { return }
                self?.run(build: started.run, worktrees: shown, outputBytes: asked.bytes)
            }
        }
        operations.requestClean(asked, rowID: nil, busy: actions.isRunning)
    }

    /// Both parts of a confirmed Clean, one after the other: `cleaning` holds from here until the regroup has started.
    private func run(build: Task<Void, Never>?, worktrees shown: [String: AgentWorktreeRow], outputBytes: UInt64) {
        cleaning = true
        cleanedBytes = nil
        Task {
            if let build {
                await build.value
                if clean.reportRun != nil, let report = clean.report { cleanedBytes = report.bytesFreed.saturatingAdd(report.bytesMovedToTrash) }
            }
            if !shown.isEmpty, let moved = await moveWorktrees(shown) {
                cleanedBytes = (cleanedBytes ?? 0).saturatingAdd(moved)
            }
            cleaning = false
            // What the run took is gone: group again from what is left, so rows and figures follow the disk, and read the worktrees again.
            if let task = clean.scan(categoryIDs: Self.categoryIDs, selecting: false, keepingFeedback: true) {
                generation += 1
                let mine = generation
                phase = .scanning
                await task.value
                if generation == mine, clean.phase == .ready { await group(generation: mine) }
            }
            await open()?.value
        }
    }

    /// The worktree part: the Agents card's move of exactly the confirmed rows, answered at once (the one dialog was already shown).
    /// Returns the bytes of the worktrees that left the list; nil when the move did not start. Its one line lands in `problem`.
    private func moveWorktrees(_ shown: [String: AgentWorktreeRow]) async -> UInt64? {
        guard let worktrees else { return nil }
        defer { worktreeTicks.subtract(shown.keys) }
        // Only rows still listed as the dialog showed them; the Agents card's ticks are set to exactly those for its move.
        let current = Dictionary(worktrees.model.selectable.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let same = Set(shown.filter { id, row in current[id].map { $0.branch == row.branch && $0.head == row.head } ?? false }.keys)
        let changed = shown.values.filter { !same.contains($0.id) }.map(\.title).sorted()
        let changedLine = changed.first.map { "\($0) stayed. It changed since the list was read." }
        for row in worktrees.model.selectable where worktrees.model.ticked.contains(row.id) != same.contains(row.id) {
            worktrees.toggle(row.id)
        }
        guard !same.isEmpty else {
            problem = changedLine ?? ProjectsCleanCopy.worktreesNotMoved
            return nil
        }
        var move: Task<Void, Never>?
        let asked = worktrees.requestMove { _, id in move = worktrees.finishConfirmation(true, id: id) }
        guard asked, let move else {
            problem = worktrees.model.problem ?? ProjectsCleanCopy.worktreesNotMoved
            return nil
        }
        await move.value
        problem = worktrees.model.problem ?? changedLine
        let left = Set(worktrees.model.rows.map(\.id))
        return same.filter { !left.contains($0) }.reduce(UInt64(0)) { $0 + (shown[$1]?.bytes ?? 0) }
    }
}

/// The build-output run a confirmed preview started, handed from Clean's hook to the page's answer.
@MainActor private final class RunBox {
    var run: Task<Void, Never>?
}
