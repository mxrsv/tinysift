import Foundation
import TinyEngine

/// What the open detail panel asks of the reads (DA-core3, SP96): the list is read at once
/// on opening it, and between list reads the totals' tick reads the panel's own PIDs alone, so its figures move at the readings' pace
/// while the grid beside it moves every 25 s. Group membership changes only on a list read.
extension AppState {
    /// A page opened the panel on the process it is bound to (PID plus start time), or switched it to another tile. Returns the
    /// opening's token, which the page keeps for its close.
    @discardableResult
    func openDetailPanel(bound: ProcessIdentity?) -> UUID {
        let owner = UUID()
        detailOwner = owner
        detailBound = bound
        detailReads = [:]
        refreshDetailMembers()
        requestRefresh()
        return owner
    }

    /// × or Esc: nothing but the totals is read any more.
    func closeDetailPanel() {
        detailOwner = nil
        detailBound = nil
        detailMembers = []
        detailReads = [:]
    }

    /// A page's close, for a page that may be leaving: clears only while the panel is still the one that page opened (its token), so a
    /// panel the next page has already opened is never cleared, even when both are bound to the same process.
    func closeDetailPanel(owner: UUID?) {
        guard let owner, detailOwner == owner else { return }
        closeDetailPanel()
    }

    /// The members of the group that holds the bound process now: a list read may have folded or unfolded it (SP86). A bound process that
    /// is an agent session's root reads the session's processes instead (the Agents panel, PO3).
    func refreshDetailMembers() {
        pruneDetailRoles()
        guard let bound = detailBound else { detailMembers = []; return }
        if let session = agentSessions.first(where: { $0.root == bound }) {
            detailMembers = session.members.map(\.identity)
            return
        }
        detailMembers = groups.first { $0.members.contains { $0.identity == bound } }?.members.map(\.identity) ?? []
    }

    /// Forgets the roles of processes that are gone; called on each list read. Assigns only when something left, so an unchanged map
    /// redraws nothing.
    func pruneDetailRoles() {
        guard !detailRoles.isEmpty else { return }
        let alive = Set(processes.map(\.identity))
        let kept = detailRoles.filter { alive.contains($0.key) }
        if kept.count != detailRoles.count { detailRoles = kept }
    }

    /// A PID read's figures. A PID core has not measured yet (it needs its third consecutive read) and one that is not a member keep
    /// the last list read's figures.
    /// `keepRoles`: the four-cluster panel reads the roles; a check can turn it off to see the figures alone.
    func applyDetailReads(_ rows: [FfiProcessInfo], keepRoles: Bool = true) {
        let wanted = Set(detailMembers)
        // A role is kept from the first read, measured or not: grouping by kind must not wait for the third read (PD-U08).
        let roles = keepRoles ? rows.filter { wanted.contains($0.identity) && detailRoles.index(forKey: $0.identity) == nil } : []
        if !roles.isEmpty { detailRoles.merge(roles.map { ($0.identity, $0.role) }, uniquingKeysWith: { first, _ in first }) }
        for row in rows where row.cpuMeasured && wanted.contains(row.identity) { detailReads[row.identity] = row }
    }

    /// The sampler's processes with the panel's own readings in place of the list read's.
    var detailProcesses: [FfiProcessInfo] {
        detailReads.isEmpty ? processes : processes.map { detailReads[$0.identity] ?? $0 }
    }

    /// The group with the panel's own readings in place of its members' list-read figures.
    func withDetailReads(_ group: AppGroup) -> AppGroup {
        guard group.members.contains(where: { detailReads[$0.identity] != nil }) else { return group }
        return AppGroup(id: group.id, name: group.name, bundlePath: group.bundlePath, members: group.members.map { detailReads[$0.identity] ?? $0 },
                        kind: group.kind, folded: group.folded)
    }
}
