import Foundation
import Observation
import TinyEngine

// The Projects page's state (spec 2026-12-04-projects-page, D1-D16). One Scan runs Clean's own scan of the five project-output categories
// (the shared `CleanState`, so the queue, the scan slots, Kept paths and the ticks are Clean's), then asks core to group what it found
// by project (`cleanProjects`), and reads the agent worktree list through `AgentWorktreesState` (the Agents card's own reader; nothing
// here calls core's worktree methods). Build-output ticks are Clean's: a project row ticks exactly its cleanable folders' candidate IDs,
// so the preview, the confirmation and the run name the same IDs the page shows, and a kept folder (no candidate) can never be ticked.
// Worktree ticks are this page's own (the Agents card's ticks are never touched); a locked worktree is never in them. After each scan the
// page sets the start ticks itself: proven sleeping projects' folders only, no worktree (D5, D15). A linked worktree core lists as its own
// project is folded into its worktree row when that row can be ticked, and stays a project row otherwise (B1, `ProjectsModel.visible`).
//
// One Clean (D12, D14, D16): one confirmation names both kinds, the build output as the fresh preview counts it; on confirm the build
// output runs through Clean's one path (fresh preview, consent, run) and, after that run has ended, the ticked worktrees move through
// `AgentWorktreesState.moveConfirmed` with no second dialog. A build-output part that does not start skips the worktree part: the two
// were confirmed together.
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
    /// The ticked worktrees' folders with the commit each was ticked on: a path git reuses for another worktree is not ticked.
    @ObservationIgnored private var worktreeTickHeads: [String: String] = [:]
    /// Stands for `worktreeTickHeads` in observation.
    private var worktreeTickChanges = 0
    /// One line after a Clean that could not start a part or whose worktree part left rows in place (`AgentWorktreesMoveCopy.line`).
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
        // A new list or size read: ticks it no longer allows (locked now, gone, its path reused) are dropped for good.
        worktrees?.listed = { [weak self] in self?.pruneWorktreeTicks() }
    }

    var currentDate: Date { now() }

    // MARK: Model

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
    var ticked: Set<String> { clean.selection.intersection(shownCandidateIDs).subtracting(clean.goneIDs) }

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
    var hiddenPicks: Int {
        ProjectsModel.hiddenPicks(shownProjects, ticked: ticked, filter: filter, worktrees: attached, tickedWorktrees: tickedWorktrees)
    }
    var hiddenWorktreePicks: Int {
        ProjectsModel.hiddenWorktreePicks(shownProjects, filter: filter, worktrees: attached, tickedWorktrees: tickedWorktrees)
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
        // A scoped hand scan: every other page's ticks stay, and `group` sets this page's own (a `selecting: false` scan would clear
        // Smart Clean's ticks and leave Clean's start for later, which once ticked every project's output).
        let task = clean.scan(categoryIDs: Self.categoryIDs)
        let queued = task == nil ? clean.queuedScanStart() : nil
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
                let started = await queued.value
                guard generation == mine else { return }
                waitingForClean = false
                guard let started else {
                    phase = projects.isEmpty ? .idle : .ready
                    return
                }
                await started.value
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

    /// Stop. While the page only waits, Stop withdraws the wait and never stops Smart Clean's scan (the queued scan still runs, unread).
    func cancel() {
        guard waitingForClean else { return clean.cancel() }
        generation += 1
        waitingForClean = false
        phase = projects.isEmpty ? .idle : .ready
    }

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
            // Over every item of the page's categories, not only the grouped ones: Clean's start must leave no ungrouped folder ticked.
            let pageItems = Set(clean.categories.filter { Self.categoryIDs.contains($0.id) }.flatMap(\.candidates).map(\.id))
            clean.setTicks(of: candidateIDs.union(pageItems), to: ProjectsModel.initialTicks(found))
            // D15: a scan ticks no worktree.
            setWorktreeTicks([:])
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

    private func setWorktreeTicks(_ next: [String: String]) {
        guard next != worktreeTickHeads else { return }
        worktreeTickHeads = next
        worktreeTickChanges &+= 1
    }

    private func pruneWorktreeTicks() {
        let tickable = tickable
        setWorktreeTicks(worktreeTickHeads.filter { tickable[$0.key]?.row.head == $0.value })
    }

    /// A click on a row (D15): its cleanable folders and every worktree its tick takes (unlocked, not unmeasurable) on, or all off when
    /// they are all on already; a partly ticked row ticks the rest. Nothing happens to a row with nothing to take, or while a scan or a
    /// Clean runs.
    func toggle(row: ProjectsModel.Row) {
        guard canTick, row.tick != .disabled else { return }
        let ids = Set(row.candidateIDs).intersection(shownCandidateIDs)
        let on = row.tick != .on
        clean.setTicks(of: ids, to: on ? ids : [])
        // Only worktrees that can be ticked now: a locked one is never in `worktreeIDs`, and the list may have changed since.
        let tickable = tickable
        var next = worktreeTickHeads
        for id in row.worktreeIDs {
            if on, let item = tickable[id] { next[id] = item.row.head } else if !on { next[id] = nil }
        }
        setWorktreeTicks(next)
    }

    /// One folder of an open project: on when off, off when on. Kept folders have no candidate and never reach here.
    func toggle(folder id: String) {
        guard canTick, shownCandidateIDs.contains(id) else { return }
        clean.setTicks(of: [id], to: ticked.contains(id) ? [] : [id])
    }

    /// One worktree row: on when off, off when on. A locked worktree, or one no project row shows, never changes. An unmeasurable one
    /// can be ticked by hand; Clean then waits until it is unticked.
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

    /// Why Clean cannot start now (its tooltip); nil when it can.
    var cleanHeld: String? {
        if phase == .scanning { return CleanCopy.waitForScan }
        if cleaning { return CleanCopy.waitForClean }
        let totals = totals
        if ticked.isEmpty && totals.pickedWorktrees == 0 { return ProjectsCleanCopy.nothingTicked }
        if totals.unmeasurableWorktrees { return ProjectsCleanCopy.unmeasurable }
        if totals.unmeasuredWorktrees { return ProjectsCleanCopy.measuring }
        if totals.pickedWorktrees > 0 {
            if actions.isRunning || worktrees?.isMoving == true { return CleanCopy.waitForAction }
            // Core refuses a worktree move while any scan runs.
            if let scan = worktrees?.scanElsewhere() { return "\(scan). \(CleanCopy.waitForIt)" }
        }
        guard !ticked.isEmpty else { return nil }
        return operations(CleanRowsHooks()).blocker(scope, busy: actions.isRunning)
    }

    /// The one Clean (D12, D14): `present` shows one confirmation for everything ticked and answers once. With build output ticked,
    /// the confirmation waits for a fresh preview of exactly those folders and names what that preview takes (S3). Confirmed, the
    /// build output runs through Clean's path and, once that run has ended, the ticked worktrees move as the dialog showed them. A
    /// cancel changes nothing; the build-output ticks a refused or cancelled Clean staged go back as they were (`restoresTicksWithoutRun`).
    /// With only worktrees ticked, no Clean preview is asked for.
    func requestClean(present: @escaping @MainActor (ConfirmationCopy, @escaping @MainActor (Bool) -> Void) -> Void) {
        guard cleanHeld == nil else { return }
        problem = nil
        let totals = totals
        // What the dialog shows of each worktree, branch and commit included: the move sends exactly these.
        let pressed = tickedWorktreeRows
        let worktreePart = pressed.isEmpty ? nil
            : ProjectsCleanCopy.Worktrees(paths: pressed.map(\.id), bytes: pressed.reduce(UInt64(0)) { $0 + ($1.bytes ?? 0) })
        guard !ticked.isEmpty else {
            present(ProjectsCleanCopy.confirmation(output: nil, worktrees: worktreePart)) { [weak self] confirmed in
                guard confirmed else { return }
                self?.run(build: nil, worktrees: pressed)
            }
            return
        }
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
        operations.showConfirmation = { [weak self] clean, _, _, decide in
            let output = clean.preview.map {
                ProjectsCleanCopy.Output(projects: projectCount, selected: $0.bytesSelected, split: clean.selectionSplit)
            }
            present(ProjectsCleanCopy.confirmation(output: output, worktrees: worktreePart)) { confirmed in
                // A scan elsewhere holds the run up without Clean calling back: its words, read before the answer clears them.
                let held = clean.scanElsewhere()
                // Clean's own answer first: a confirmed preview starts its run (or is refused) right here, a cancel restores the ticks.
                decide(confirmed)
                guard confirmed, let self else { return }
                if let run = started.run {
                    self.run(build: run, worktrees: pressed)
                } else {
                    // The two parts were confirmed together: the worktrees stay too, and the page says why.
                    self.problem = started.refusal ?? held.map { "\($0). \(CleanCopy.waitForIt)" } ?? clean.error?.message ?? ActionCopy.busy.text
                }
            }
        }
        operations.requestClean(scope, rowID: nil, busy: actions.isRunning)
    }

    /// Both parts of a confirmed Clean, one after the other: `cleaning` holds from here until the regroup has started, and
    /// `cleanedBytes` is set once both have ended, from what each part reported.
    private func run(build: Task<Void, Never>?, worktrees pressed: [AgentWorktreeRow]) {
        cleaning = true
        cleanedBytes = nil
        Task {
            var cleaned: UInt64 = 0
            if let build {
                await build.value
                if clean.reportRun != nil, let report = clean.report { cleaned = report.bytesFreed.saturatingAdd(report.bytesMovedToTrash) }
            }
            if !pressed.isEmpty { cleaned = cleaned.saturatingAdd(await moveWorktrees(pressed)) }
            cleanedBytes = cleaned
            cleaning = false
            // What the run took is gone: group again from what is left, so rows and figures follow the disk, and read the worktrees again.
            // Another scan queued during the run starts first: this page waits for the queued scan, which takes its categories too.
            let direct = clean.scan(categoryIDs: Self.categoryIDs, keepingFeedback: true)
            let queued = direct == nil ? clean.queuedScanStart() : nil
            if direct != nil || queued != nil {
                generation += 1
                let mine = generation
                phase = .scanning
                let task = if let direct { direct } else { await queued?.value }
                await task?.value
                if generation == mine, task != nil, clean.phase == .ready { await group(generation: mine) }
                if generation == mine, phase == .scanning { phase = projects.isEmpty ? .idle : .ready }
            }
            await open()?.value
        }
    }

    /// The worktree part: exactly the confirmed rows, as the dialog showed them, through the Agents card's mover (no second dialog,
    /// the card's ticks untouched). Returns the bytes of the worktrees core's report says moved; its one line lands in `problem`.
    private func moveWorktrees(_ pressed: [AgentWorktreeRow]) async -> UInt64 {
        guard let worktrees else { return 0 }
        var next = worktreeTickHeads
        for row in pressed { next[row.id] = nil }
        switch worktrees.moveConfirmed(pressed) {
        case .refused(let reason):
            problem = reason
            return 0
        case .started(let move):
            let result = await move.value
            problem = result.line
            setWorktreeTicks(next)
            return pressed.filter { result.moved.contains($0.id) }.reduce(UInt64(0)) { $0 + ($1.bytes ?? 0) }
        }
    }
}

/// The build-output run a confirmed preview started (or why none did), handed from Clean's hook to the page's answer.
@MainActor private final class RunBox {
    var run: Task<Void, Never>?
    var refusal: String?
}
