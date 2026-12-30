import Foundation
import Observation
import TinyEngine

/// Agent worktrees on the window's Agents page: the repos where sessions ran are passed to core as the sessions change,
/// and the list and its sizes are read once each time the page opens, never per sample. Move to Trash → one confirmation
/// → core moves exactly the confirmed worktrees, checking each again, and prunes their repos. Nothing moves without that
/// confirmation and nothing runs on a timer.
@MainActor @Observable
final class AgentWorktreesState {
    private(set) var model = AgentWorktreesModel.waiting
    /// Another feature's running scan, in its own words ("Clean is scanning"); core refuses a write while one runs. Set by `AppState`.
    @ObservationIgnored var scanElsewhere: () -> String? = { nil }
    /// Told the worktrees each move sent to the Trash, so no list still offers what was in them. Set by `AppState`.
    @ObservationIgnored var movedPaths: @MainActor ([String]) -> Void = { _ in }
    /// Called after each list or size read lands (the Projects page drops ticks the new list no longer allows).
    @ObservationIgnored var listed: @MainActor () -> Void = {}
    @ObservationIgnored private let engine: any WorktreeEngine
    @ObservationIgnored private let actions: ActionState
    /// The sessions last passed to core, so a sample that changes nothing passes nothing.
    @ObservationIgnored private var remembered: Set<String> = []
    /// The sessions of the last opening: a move reads them again, and the list after a move is read for them.
    @ObservationIgnored private var sessions: [AgentSession] = []
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    /// The confirmation on screen: only it can start a move, and only once.
    @ObservationIgnored private var pending: Pending?

    private struct Pending {
        let id = UUID()
        let rows: [(repo: String, row: AgentWorktreeRow)]
    }

    init(engine: any WorktreeEngine, actions: ActionState) {
        self.engine = engine
        self.actions = actions
    }

    /// A move is running: the shared action guard is this card's.
    var isMoving: Bool { model.moving != nil }

    /// The sessions of a sample: core remembers their repos for 30 days. Only a change of the set reaches core, and core runs no git
    /// for it.
    func remember(_ sessions: [AgentSession]) {
        let processes = Self.processes(sessions)
        let key = Set(processes.map { "\($0.pid):\($0.tool)" })
        guard key != remembered else { return }
        remembered = key
        Task { [engine] in await engine.worktreeRemember(processes) }
    }

    /// The Agents page opened: one listing, then one size read for what the cache did not hold. The last list stays on the card
    /// until the new one arrives; an open while a read runs replaces it. A running move keeps its card: it reads the list itself
    /// when it ends.
    @discardableResult
    func open(sessions: [AgentSession]) -> Task<Void, Never> {
        self.sessions = sessions
        guard !isMoving else { return Task {} }
        return read(keeping: nil)
    }

    /// The folders to leave alone changed and core forgot its list: a list on the card is read again, and nothing of the old one stays.
    func forgetList() {
        guard !isMoving, model.phase != .waiting || reading != nil else { return }
        pending = nil
        model = .waiting
        _ = read(keeping: nil)
    }

    /// The page closed: a read still running is dropped when it returns. A move goes on.
    func close() {
        reading?.cancel()
        reading = nil
        generation += 1
    }

    func toggle(_ id: String) { model.toggle(id) }
    func toggleGroup(_ id: String) { model.toggleGroup(id) }

    // MARK: Move to Trash

    /// Move to Trash: `present` shows the confirmation for exactly the ticked rows and hands its answer to `finishConfirmation` with the id it got.
    @discardableResult
    func requestMove(present: @MainActor (ConfirmationCopy, UUID) -> Void) -> Bool {
        guard model.canMove, let bytes = model.selectedBytes else { return false }
        if let refusal = waitReason() {
            model.problem = refusal
            return false
        }
        let request = Pending(rows: model.selectedByRepo)
        pending = request
        present(AgentWorktreesMoveCopy.confirmation(request.rows, bytes: bytes), request.id)
        return true
    }

    /// The confirmation's answer, taken once. Confirmed, the shared action guard and its in-flight marker are claimed first, then core
    /// moves the confirmed worktrees; each that goes leaves the card, and the list is read again after.
    @discardableResult
    func finishConfirmation(_ confirmed: Bool, id: UUID) -> Task<Void, Never>? {
        guard let request = pending, request.id == id else { return nil }
        pending = nil
        guard confirmed else { return nil }
        switch start(request.rows.map(\.row)) {
        case .refused(let reason):
            model.problem = reason
            return nil
        case .started(let move):
            return Task { _ = await move.value }
        }
    }

    /// What a confirmed move did, from core's report: the worktrees that went to the Trash and the one line for those that stayed.
    struct ConfirmedMove: Equatable {
        let moved: Set<String>
        let line: String?
    }

    enum ConfirmedStart {
        case started(Task<ConfirmedMove, Never>)
        /// Nothing was sent to core; the reason in the app's words.
        case refused(String)
    }

    /// Another page's one confirmation already named these rows (the Projects page's Clean): they move as that dialog showed them,
    /// with the branch and commit it showed (core checks each again). No dialog of its own, no size gate, and the card's ticks stay as
    /// they are.
    func moveConfirmed(_ rows: [AgentWorktreeRow]) -> ConfirmedStart {
        guard !rows.isEmpty else { return .refused(ActionCopy.busy.text) }
        return start(rows)
    }

    /// Claims the shared action guard and its in-flight marker, then asks core to move exactly `rows`; each that goes leaves the card,
    /// and the list is read again after.
    private func start(_ rows: [AgentWorktreeRow]) -> ConfirmedStart {
        // A scan may have started while the dialog was open.
        if let refusal = waitReason() { return .refused(refusal) }
        let count = rows.count
        let summary = AgentWorktreesMoveCopy.summary(count)
        let marker = UUID()
        let planned = rows.map { PlannedRemoval(path: $0.id, bytes: $0.bytes) }
        guard actions.beginTracked(marker, summary: summary, items: planned) else { return .refused(actions.notice?.text ?? ActionCopy.busy.text) }
        close()
        model.problem = nil
        model.moving = AgentWorktreesModel.Moving(total: count)
        // Each row as the dialog showed it: a list read while it was open never changes what core checks the move against.
        let items = rows.map { FfiWorktreeMoveItem(path: $0.id, branch: $0.branch, head: $0.head, bytes: $0.bytes) }
        let titles = Dictionary(rows.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let processes = Self.processes(sessions)
        let relay = ProgressRelay { update in
            guard update.operation == AgentWorktreesMoveCopy.movedStep else { return }
            Task { @MainActor [weak self] in self?.moved(update.message) }
        }
        let token = CancellationToken()
        let engine = engine
        return .started(Task {
            var line: String?
            var moved = Set<String>()
            do {
                let report = try await engine.worktreeMove(items, sessions: processes, token: token, progress: relay)
                moved = Set(report.results.filter { $0.outcome == .moved }.map(\.path))
                model.remove(moved)
                movedPaths(Array(moved))
                let bytes = items.filter { moved.contains($0.path) }.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes ?? 0) }
                actions.onRemoved(BoardRemoval(tile: AppState.Screen.projects.rawValue, moved: bytes, wentWrong: moved.count < items.count))
                line = AgentWorktreesMoveCopy.line(report, titles: titles)
            } catch let error as FfiError {
                line = AgentWorktreesMoveCopy.refusal(error)
            } catch {
                // A Rust panic or bridge failure: worktrees may or may not have moved.
                actions.post(ActionCopy.unknownOutcome(summary))
                line = AgentWorktreesMoveCopy.unknown
            }
            actions.endTracked(marker)
            model.moving = nil
            model.problem = line
            await read(keeping: line).value
            return ConfirmedMove(moved: moved, line: line)
        })
    }

    // MARK: Before a move, and after

    /// What git ignores in `rows`, by folder: the Projects sheet's confirmation says it.
    func ignored(in rows: [AgentWorktreeRow]) async -> [String: FfiIgnored] {
        let found = await engine.worktreeIgnored(rows.map(\.id))
        return Dictionary(found.map { ($0.path, $0.ignored) }, uniquingKeysWith: { first, _ in first })
    }

    /// The Projects sheet's last runs; nil when they could not be read.
    func history() async -> [FfiCleanRun]? { try? await engine.cleanHistory() }

    func recordBuildOutput(folders: Int, projects: Int, bytes: UInt64) async {
        await engine.cleanHistoryAddBuildOutput(folders: UInt64(folders), projects: UInt64(projects), bytes: bytes)
    }

    /// The dialog could not be shown: the request is dropped, and the footer says nothing was sent.
    func confirmationUnavailable(id: UUID) {
        guard pending?.id == id else { return }
        pending = nil
        model.problem = ActionCopy.confirmationUnavailable.text
    }

    /// One worktree went: its row leaves now, and the button counts on.
    private func moved(_ path: String) {
        guard var moving = model.moving else { return }
        moving.done = min(moving.done + 1, moving.total)
        model.moving = moving
        model.remove([path])
    }

    /// Why a move cannot start now; core would refuse it as busy.
    private func waitReason() -> String? {
        if actions.isRunning { return ActionCopy.busy.text }
        return scanElsewhere().map(ActionCopy.waitsForScan)
    }

    /// One listing and the sizes it lacks; `line` stays on the card over the new list (the line a move left).
    private func read(keeping line: String?) -> Task<Void, Never> {
        reading?.cancel()
        generation += 1
        let request = generation
        let processes = Self.processes(sessions)
        let task = Task { [engine] in
            let list: FfiWorktreeList
            do {
                list = try await engine.worktreeList(processes)
            } catch {
                guard request == generation else { return }
                model = AgentWorktreesModel(phase: .failed(error.localizedDescription))
                return
            }
            guard !Task.isCancelled, request == generation else { return }
            model = AgentWorktreesModel(list: list)
            model.problem = line
            listed()
            guard model.measuring else { return }
            let sizes = await engine.worktreeSizes()
            guard !Task.isCancelled, request == generation else { return }
            model.apply(sizes)
            model.sized = true
            listed()
        }
        reading = task
        return task
    }

    private static func processes(_ sessions: [AgentSession]) -> [FfiAgentProcess] {
        sessions.map { FfiAgentProcess(pid: $0.root.pid, tool: $0.tool.rawValue) }
    }
}
