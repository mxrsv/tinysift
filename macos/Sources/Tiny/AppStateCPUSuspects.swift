import Foundation
import TinyEngine

extension AppState {
    /// Whole-machine readings from this window interval's sample, never an older one.
    var currentUsage: FfiSystemUsage? { snapshotIsCurrent ? systemUsage : nil }

    /// The apps and background processes the CPU page counts: a process an agent session owns belongs to the session.
    func cpuGroups(locked: Bool = false) -> [AppGroup] {
        ResourceTable.withoutSessions(groups, sessions: locked || !readsAgents ? [] : agentSessions)
    }
}
