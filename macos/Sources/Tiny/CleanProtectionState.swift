import Foundation
import Observation
import TinyEngine

/// What Rust last said about the saved "always keep" rules and about each discovered candidate.
/// It mirrors the reading and nothing more: it stores no cleanup selection, never decides what is
/// protected and never writes the rules file; every change goes through `CleanState` and Rust.
/// One request owns the model at a time, so a late answer for an older request is ignored.
@MainActor @Observable
final class CleanProtectionState {
    enum Status: Equatable {
        case notLoaded
        case available
        /// Rust could not read the saved rules. This is not "no rules": nothing may move or be saved.
        case unavailable(detail: String)
        /// The read itself failed (busy, bridge) or described another scan; same consequences.
        case failed(message: String)
    }

    enum Work: Equatable { case loading, saving, removing }

    private(set) var status: Status = .notLoaded
    /// What a rule write must pass back; meaningful only while `status == .available`.
    private(set) var revision: UInt64 = 0
    private(set) var rules: [FfiProtectionRule] = []
    /// The settings folder, for recovery guidance.
    private(set) var location: String?
    private(set) var work: Work?
    /// The outcome of the last rule change, or why it did not happen.
    private(set) var notice: ActionNotice?
    /// Candidates a saved rule, Tiny's own storage or a doubt keeps in place.
    private(set) var heldIDs: Set<String> = []
    private var candidates: [String: FfiCandidateProtection] = [:]
    @ObservationIgnored private var request: UUID?

    var isWriting: Bool { work == .saving || work == .removing }
    /// Cleanup (preview, Move) and rule changes need a reading Rust gave for this scan and no request in flight.
    var permitsCleanup: Bool { status == .available && work == nil }

    /// Why cleanup is blocked, or nil when it is not.
    var blockedReason: String? {
        switch status {
        case .notLoaded: return CleanCopy.protectionNotLoaded
        case .unavailable(let detail): return CleanCopy.protectionUnavailable(detail)
        case .failed(let message): return message
        case .available: return work == nil ? nil : CleanCopy.protectionWorking
        }
    }

    func guards(for candidateId: String) -> [FfiProtectionGuard] { candidates[candidateId]?.guards ?? [] }
    /// What "Always keep" would protect; nil when the candidate cannot be kept.
    func keepScope(for candidateId: String) -> FfiProtectionScope? { candidates[candidateId]?.keepScope }
    func isHeld(_ candidateId: String) -> Bool { heldIDs.contains(candidateId) }

    func isKept(_ candidateId: String) -> Bool {
        guards(for: candidateId).contains { if case .kept = $0 { return true } else { return false } }
    }

    func rule(_ id: String) -> FfiProtectionRule? { rules.first { $0.id == id } }

    // MARK: Requests (called by CleanState)

    /// Starts a request; any earlier one stops being current.
    func begin(_ next: Work) -> UUID {
        let id = UUID()
        request = id
        work = next
        return id
    }

    func isCurrent(_ id: UUID) -> Bool { request == id }

    /// A new scan: the reading described the old discovery (candidate IDs are reused), so drop it and
    /// every request in flight.
    func invalidate() {
        request = nil
        work = nil
        notice = nil
        status = .notLoaded
        clear()
    }

    /// Ends a request whose outcome is not a reading (a failed write); the caller reads again.
    @discardableResult
    func end(_ id: UUID) -> Bool {
        guard request == id else { return false }
        request = nil
        work = nil
        return true
    }

    /// Applies Rust's answer if `id` is still current. It must describe `discoveryId`, the scan on screen.
    @discardableResult
    func apply(_ reading: FfiProtection, for id: UUID, discoveryId: String?) -> Bool {
        guard end(id) else { return false }
        location = reading.location
        switch reading.status {
        case let .available(revision, rules, candidates):
            // Nothing on screen to project onto. Rust may still hold the scan Swift dropped (it refuses a new
            // scan before replacing its own), so its candidates are ignored, never matched against no scan.
            guard discoveryId != nil else {
                self.revision = revision
                self.rules = rules
                self.candidates = [:]
                heldIDs = []
                status = .available
                return true
            }
            guard reading.discoveryId == discoveryId else {
                clear()
                status = .failed(message: CleanCopy.protectionOutOfDate)
                return true
            }
            self.revision = revision
            self.rules = rules
            self.candidates = Dictionary(candidates.map { ($0.candidateId, $0) }, uniquingKeysWith: { _, last in last })
            heldIDs = Set(candidates.filter { !$0.guards.isEmpty }.map(\.candidateId))
            status = .available
        case .unavailable(let detail):
            clear()
            status = .unavailable(detail: detail)
        }
        return true
    }

    /// The read itself failed: nothing is known, so nothing is claimed.
    @discardableResult
    func fail(_ message: String, for id: UUID) -> Bool {
        guard end(id) else { return false }
        clear()
        status = .failed(message: message)
        return true
    }

    func post(_ notice: ActionNotice?) { self.notice = notice }

    private func clear() {
        revision = 0
        rules = []
        candidates = [:]
        heldIDs = []
    }
}
