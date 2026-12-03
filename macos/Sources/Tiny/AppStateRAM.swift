import Foundation
import TinyEngine

extension StatsDetailSelection {
    /// A click on a tile of Others: the panel opens on that tile's live group and `true` is returned; a group that is no longer live opens
    /// nothing and leaves the panel on the tile it was on, so the highlight and the panel never name different tiles.
    @MainActor mutating func openRAMTile(_ id: String, in state: AppState) -> Bool {
        guard let group = state.ramGroup(id) else { return false }
        _ = choose(group, in: state)
        return true
    }
}

extension AppState {
    /// RAM's cards read what the sample, the machine record and the memory series already hold (
    /// RA1-RA7); nothing here reads the Mac. Sessions count only while the sample is current, so a stale list is never shown as live.
    func ramCardsInputs(locked: Bool, now: Date) -> RAMCardsInputs {
        let phase: OverviewPhase = systemUsage != nil ? .ready : sampledAt == nil && listError == nil ? .connecting : .unavailable
        return RAMCardsInputs(
            phase: phase, usage: systemUsage, record: machine?.record ?? MachineRecord(), groups: groups,
            sessions: ramSessions, appMemory: history.appMemory, compressed: history.memoryCompressed,
            locked: locked, now: now)
    }

    private var ramSessions: [AgentSession] { snapshotIsCurrent && readsAgents ? agentSessions : [] }

    /// The apps and processes RAM counts, as its rows have them: what a session owns belongs to the session.
    var ramGroups: [AppGroup] { ResourceTable.withoutSessions(groups, sessions: ramSessions) }

    /// The group a RAM row, move or grower names, as the last sample has it.
    func ramGroup(_ id: String) -> AppGroup? { ramGroups.first { $0.id == id } }

    /// The group that holds `identity` now: an open popover follows its process into a fold that formed or broke (SP86).
    func ramGroup(holding identity: ProcessIdentity) -> AppGroup? { ramGroups.first { $0.members.contains { $0.identity == identity } } }

    /// The group a request opens the popover of: a row of Others, the only place RAM opens one. `nil` for a group that ended, was
    /// renumbered, or is not a row (a treemap block or the folded Agents block opens no popover).
    func ramLanding(_ item: StatsOpenRequest.Item, in model: RAMCardsModel) -> AppGroup? {
        guard let group = item.group(in: ramGroups), model.others.entries.contains(where: { $0.id == group.id }) else { return nil }
        return group
    }
}
