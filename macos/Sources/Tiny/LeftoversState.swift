import Foundation
import Observation
import TinyEngine

/// What the Leftovers list asks of core. `Engine` conforms; fixtures and checks stand in.
protocol LeftoversEngine: Sendable {
    func uninstallGoneApps(withContainers: Bool, token: CancellationToken) async throws -> FfiGoneApps
    func uninstallMoveLeftovers(_ listingId: String, appIds: [String], token: CancellationToken,
                                progress: any ProgressListener) async throws -> FfiUninstallReport
}

extension Engine: LeftoversEngine {}

/// What apps no longer on this Mac left behind: scan, tick apps, confirm, move to the Trash, report. Nothing starts ticked. Swift names
/// the listing and its app IDs, never a path; core scans again before it moves anything and spends the listing, so nothing is replayed.
@Observable @MainActor
final class LeftoversState {
    enum Phase: Equatable {
        case idle, scanning, stopped
        /// `containers`: whether other apps' containers were read too.
        case loaded(FfiGoneApps, containers: Bool)
        case failed(String)
        case moving
        /// The run's report; nil when its result could not be confirmed.
        case moved(FfiUninstallReport?)
    }

    private(set) var phase = Phase.idle
    private(set) var stopping = false
    /// The ticked apps' IDs in the listing on screen.
    private(set) var selection: Set<String> = []
    /// The listing shown in the open confirmation; it can be confirmed once.
    private(set) var pendingConfirmation: String?
    /// Why the last press moved nothing.
    private(set) var message: String?
    private(set) var progress: FfiProgress?

    /// A write on another screen, which holds core's gate alone.
    @ObservationIgnored var writeElsewhere: () -> String? = { nil }
    /// Whether Full Disk Access was seen on. Without it a read of another app's container makes macOS ask, so the scan leaves them out.
    @ObservationIgnored var readsContainers: () -> Bool = { false }
    /// Another feature's running scan, in the words a held control shows; core refuses a write while any scan runs.
    @ObservationIgnored var scanElsewhere: () -> String? = { nil }
    /// A finished scan: what it listed, whether containers were read, and when it started. The board's tile keeps its total.
    @ObservationIgnored var onListed: (FfiGoneApps, Bool, Date) -> Void = { _, _, _ in }
    /// A move that ran: the bytes that went to the Trash, nil when its result is unknown.
    @ObservationIgnored var onMoved: (UInt64?) -> Void = { _ in }
    @ObservationIgnored private let engine: any LeftoversEngine
    /// Shared guard and notices for every tracked mutation.
    @ObservationIgnored private let actions: ActionState
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var expiresAt: Date?
    /// The run whose progress is shown.
    @ObservationIgnored private var run: UUID?
    /// The sheet closed while a scan or a move ran: no list it leaves is kept.
    @ObservationIgnored private var left = false
    @ObservationIgnored private var token: CancellationToken?

    init(engine: any LeftoversEngine, actions: ActionState, now: @escaping () -> Date = Date.init) {
        self.engine = engine
        self.actions = actions
        self.now = now
    }

    var isScanning: Bool { phase == .scanning }
    var isMoving: Bool { phase == .moving }
    /// A move under way, its unread report or a refusal no sheet has shown: a sheet that opens starts there.
    var holdsSheet: Bool { if case .moved = phase { true } else { isMoving || (left && message != nil) } }
    var found: FfiGoneApps? { if case .loaded(let found, _) = phase { found } else { nil } }

    /// Why Scan Again is off.
    var scanHeld: String? {
        switch phase {
        case .scanning: LeftoversCopy.scanningTitle
        case .moving: LeftoversCopy.movingTitle
        default: pendingConfirmation != nil ? CleanCopy.waitForAction : writeElsewhere().map(RunningScan.waitFor)
        }
    }

    /// The list has nothing yet, or Full Disk Access came after a scan without containers. A stopped or failed scan waits for a press.
    var needsScan: Bool {
        guard scanHeld == nil else { return false }
        return switch phase {
        case .idle: true
        case .loaded(_, let containers): !containers && readsContainers()
        case .scanning, .stopped, .failed, .moving, .moved: false
        }
    }

    /// Reads the list again. `keepingMessage` leaves why nothing was moved on screen.
    @discardableResult
    func scan(keepingMessage: Bool = false) -> Task<Void, Never>? {
        guard scanHeld == nil else { return nil }
        let containers = readsContainers(), token = CancellationToken(), engine = engine
        // Expiry counts from the start: a slow scan leaves less time, never more.
        let askedAt = now()
        selection = []
        if !keepingMessage { message = nil }
        self.token = token
        stopping = false
        left = false
        phase = .scanning
        return Task {
            do {
                let found = try await engine.uninstallGoneApps(withContainers: containers, token: token)
                expiresAt = askedAt.addingTimeInterval(TimeInterval(found.expiresInSeconds))
                phase = .loaded(found, containers: containers)
                onListed(found, containers, askedAt)
            } catch FfiError.Cancelled {
                phase = .stopped
            } catch {
                phase = .failed(ActionCopy.describe(error))
            }
            self.token = nil
            if left { phase = .idle }
        }
    }

    func stop() {
        guard isScanning || isMoving else { return }
        stopping = true
        token?.cancel()
    }

    /// The sheet closed. The next one scans again, so an app installed since is never listed as gone. A move goes on, and the next sheet
    /// opens on it (`holdsSheet`).
    func leave() {
        pendingConfirmation = nil
        guard isScanning || isMoving else {
            forget()
            return
        }
        left = true
        if isScanning { stop() }
    }

    /// Done on the report: the list is read again.
    func done() {
        guard case .moved = phase else { return }
        forget()
    }

    private func forget() {
        phase = .idle
        selection = []
        message = nil
    }

    // MARK: Selection and move

    var selected: [FfiGoneApp] { (found?.apps ?? []).filter { selection.contains($0.appId) } }

    /// Whether a row can be ticked now.
    func canSelect(_ app: FfiGoneApp) -> Bool { found?.movable == true && app.heldBy == nil && pendingConfirmation == nil }

    func toggle(_ app: FfiGoneApp) {
        guard canSelect(app), found?.apps.contains(app) == true else { return }
        if selection.remove(app.appId) == nil { selection.insert(app.appId) }
    }

    /// What holds the move, in the words under the button; nil when only a tick is missing or nothing does. Core reads containers again
    /// for a move, so Full Disk Access must still be on.
    var moveHeld: String? {
        if let scan = scanElsewhere() { return ActionCopy.waitsForScan(scan) }
        if let write = writeElsewhere() { return RunningScan.waitFor(write) }
        if actions.isRunning { return CleanCopy.waitForAction }
        return readsContainers() ? nil : LeftoversCopy.containersUnread
    }

    var canMove: Bool { found?.movable == true && !selection.isEmpty && pendingConfirmation == nil && moveHeld == nil }

    /// Opens the confirmation for the ticked apps; an expired list is read again instead.
    func requestMove() -> ConfirmationCopy? {
        guard canMove, let found else { return nil }
        guard !isExpired else { return rereadExpired() }
        pendingConfirmation = found.listingId
        return LeftoversCopy.confirmation(selected)
    }

    /// Maps the confirmation once: only a confirmed listing that is still the one on screen moves.
    @discardableResult
    func finishConfirmation(_ confirmed: Bool, listingId: String) -> Task<Void, Never>? {
        guard pendingConfirmation == listingId else { return nil }
        pendingConfirmation = nil
        guard confirmed, let found, found.listingId == listingId else { return nil }
        guard canMove else {
            message = moveHeld.map { "Nothing was moved. \($0)" }
            return nil
        }
        guard !isExpired else {
            _ = rereadExpired()
            return nil
        }
        return move(found, selected)
    }

    /// No window could show the confirmation: nothing runs, and the list says why.
    func confirmationUnavailable() {
        pendingConfirmation = nil
        message = UninstallCopy.confirmationUnavailable.text
    }

    private var isExpired: Bool { expiresAt.map { now() >= $0 } ?? true }

    private func rereadExpired() -> ConfirmationCopy? {
        message = LeftoversCopy.expired
        scan(keepingMessage: true)
        return nil
    }

    private func move(_ found: FfiGoneApps, _ chosen: [FfiGoneApp]) -> Task<Void, Never>? {
        let summary = LeftoversCopy.summary(chosen), marker = UUID()
        let planned = chosen.flatMap(\.paths).map { PlannedRemoval(path: $0) }
        guard actions.beginTracked(marker, summary: summary, items: planned) else {
            message = actions.notice?.text ?? UninstallCopy.busy
            return nil
        }
        let shown = phase, token = CancellationToken(), engine = engine
        self.token = token
        run = marker
        left = false
        stopping = false
        progress = nil
        message = nil
        phase = .moving
        let relay = ProgressRelay { [weak self] update in Task { @MainActor [weak self] in self?.receive(update, for: marker) } }
        return Task {
            do {
                let report = try await engine.uninstallMoveLeftovers(found.listingId, appIds: chosen.map(\.appId), token: token, progress: relay)
                phase = .moved(report)
                onMoved(report.bytesMovedToTrash)
                actions.onRemoved(BoardRemoval(tile: BoardApps.applicationsID, moved: report.bytesMovedToTrash,
                                               wentWrong: report.failedCount > 0 || report.skippedCount > 0 || report.stopped != nil))
            } catch let error as FfiError {
                refused(error, shown: shown)
            } catch {
                // A Rust panic or bridge failure: items may or may not have moved. Never retried.
                actions.post(UninstallCopy.unknownOutcome(summary))
                phase = .moved(nil)
                onMoved(nil)
            }
            actions.endTracked(marker)
            run = nil
            self.token = nil
            stopping = false
            progress = nil
            // Refused with the list still good, but the sheet has gone.
            if left, self.found != nil { (phase, selection) = (.idle, []) }
            // Refused after the listing was spent: read it again, once this run has let go of the guard. With the sheet gone, the next
            // one does.
            if phase == .idle, !left { scan(keepingMessage: true) }
        }
    }

    /// Nothing moved. Core raises the first four before it spends the listing, so the list and its ticks stay.
    private func refused(_ error: FfiError, shown: Phase) {
        message = LeftoversCopy.moveError(error)
        switch error {
        case .Busy, .InvalidInput, .UntrustedHome, .ProtectionUnavailable: phase = shown
        case .Cancelled:
            selection = []
            phase = .stopped
        default:
            selection = []
            phase = .idle
        }
    }

    private func receive(_ update: FfiProgress, for id: UUID) {
        guard run == id else { return }
        if let progress, update.completed < progress.completed { return }
        progress = update
    }
}
