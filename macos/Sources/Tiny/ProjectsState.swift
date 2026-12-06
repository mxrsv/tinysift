import Foundation
import Observation
import TinyEngine

// The Projects page's state (spec 2026-12-04-projects-page, D1-D11). One Scan runs Clean's own scan of the five project-output categories
// (the shared `CleanState`, so the queue, the scan slots, Kept paths and the ticks are Clean's), then asks core to group what it found
// by project (`cleanProjects`). The ticks are Clean's: a project row ticks exactly its cleanable folders' candidate IDs, so the preview,
// the confirmation and the run name the same IDs the page shows, and a kept folder (no candidate) can never be ticked. After each scan
// the page sets the start ticks itself: proven sleeping projects only (D5).
//
// Public API
//   ProjectsState(engine:clean:actions:)   `scan()`, `toggle(row:)`, `setFilter(_:)`, `requestClean(present:)`, `cleanHeld`
//   ProjectsState.rows / totals            what the page draws, from `ProjectsModel` over the last grouping and the current ticks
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
    private(set) var scannedAt: Date?
    /// A Clean is under way, from the confirmation until the run ends.
    private(set) var cleaning = false
    /// The scan waits behind Smart Clean's: Clean runs one scan at a time and queued this one.
    private(set) var waitingForClean = false
    /// What the last Clean took, until the next scan.
    private(set) var cleanedBytes: UInt64?

    let clean: CleanState
    @ObservationIgnored private let engine: any CleanEngine
    @ObservationIgnored let actions: ActionState
    @ObservationIgnored private let navigation = CleanCardsNavigation()
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var generation = 0

    init(engine: any CleanEngine, clean: CleanState, actions: ActionState, now: @escaping () -> Date = Date.init) {
        self.engine = engine
        self.clean = clean
        self.actions = actions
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

    var rows: [ProjectsModel.Row] { ProjectsModel.rows(projects, ticked: ticked, filter: filter, now: now()) }
    var totals: ProjectsModel.Totals { ProjectsModel.totals(projects, ticked: ticked) }
    var hiddenPicks: Int { ProjectsModel.hiddenPicks(projects, ticked: ticked, filter: filter) }
    var isScanning: Bool { phase == .scanning }
    var selectedProject: FfiProject? { projects.first { $0.root == selected } }

    /// The ticked bytes beside the sidebar row; nothing while a scan runs or when nothing is ticked.
    var sidebarFigure: String? {
        guard phase != .scanning else { return nil }
        let bytes = totals.pickedBytes
        return bytes > 0 ? ResourceFormat.bytes(Double(bytes)) : nil
    }

    // MARK: Scan

    /// Clean's scan of the five categories, then the grouping, then the start ticks (D5). Pressed while Smart Clean scans or a Clean
    /// runs, Clean queues it (one Clean scan at a time): the page waits for that queued scan, says so, then groups. A scan Clean refuses
    /// leaves the page as it was.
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
        }
    }

    func cancel() { clean.cancel() }

    private func group(generation mine: Int) async {
        do {
            let found = try await engine.cleanProjects(inFolder: false, token: CancellationToken())
            guard generation == mine else { return }
            projects = found
            scannedAt = now()
            // D5: the start ticks are the proven sleeping projects' folders; the rest start unticked, whatever Clean's own start was.
            clean.setTicks(of: candidateIDs, to: ProjectsModel.initialTicks(found))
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

    /// A click on a row: all of its cleanable folders on, or all off when they are all on already. Nothing happens to a row with
    /// nothing cleanable, or while a scan or a Clean runs.
    func toggle(row: ProjectsModel.Row) {
        guard phase == .ready, !cleaning, row.tick != .disabled else { return }
        let ids = Set(row.candidateIDs)
        clean.setTicks(of: ids, to: row.tick == .on ? [] : ids)
    }

    /// One folder of an open project: on when off, off when on. Kept folders have no candidate and never reach here.
    func toggle(folder id: String) {
        guard phase == .ready, !cleaning, candidateIDs.contains(id) else { return }
        clean.setTicks(of: [id], to: ticked.contains(id) ? [] : [id])
    }

    // MARK: Clean

    /// The scope of the button: exactly the ticked project folders.
    var scope: CleanControlScope {
        let removal = clean.cachedHeadroomBasis.selection(ticked, in: Set(Self.categoryIDs)).whole
        return CleanControlScope(name: "project build output", removal: removal)
    }

    private func operations(_ hooks: CleanRowsHooks) -> CleanCardsOperations {
        var operations = CleanCardsOperations(clean: clean, navigation: navigation, screen: .developer, hooks: hooks)
        operations.screenScoped = false
        return operations
    }

    /// Why Clean cannot start now (its tooltip); nil when it can. Nothing ticked reads as "Nothing selected".
    var cleanHeld: String? {
        if phase == .scanning { return CleanCopy.waitForScan }
        if ticked.isEmpty { return "Nothing is ticked." }
        return operations(CleanRowsHooks()).blocker(scope, busy: actions.isRunning)
    }

    /// Clean's one path: a fresh preview of exactly the ticked folders, `present` shows the confirmation and answers once, then the run.
    /// The ticks a refused or cancelled Clean staged go back as they were (`restoresTicksWithoutRun`).
    func requestClean(present: @escaping @MainActor (ConfirmationCopy, @escaping @MainActor (Bool) -> Void) -> Void) {
        guard cleanHeld == nil else { return }
        let asked = scope
        var hooks = CleanRowsHooks()
        hooks.restoresTicksWithoutRun = true
        hooks.cleanConfirmed = { [weak self] confirmed in self?.started(confirmed.run, bytes: asked.bytes) }
        var operations = operations(hooks)
        operations.showConfirmation = { _, copy, _, decide in present(copy, decide) }
        operations.requestClean(asked, rowID: nil, busy: actions.isRunning)
    }

    private func started(_ run: Task<Void, Never>?, bytes: UInt64) {
        guard let run else { return }
        cleaning = true
        Task {
            await run.value
            cleaning = false
            if clean.reportRun != nil, let report = clean.report { cleanedBytes = report.bytesFreed.saturatingAdd(report.bytesMovedToTrash) }
            // The folders the run took are gone: group again from what is left, so rows and figures follow the disk.
            if let task = clean.scan(categoryIDs: Self.categoryIDs, selecting: false, keepingFeedback: true) {
                generation += 1
                let mine = generation
                phase = .scanning
                await task.value
                if generation == mine, clean.phase == .ready { await group(generation: mine) }
            }
        }
    }
}
