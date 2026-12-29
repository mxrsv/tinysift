import Foundation
import TinyEngine

extension AppState {
    /// The apps and background processes the CPU page counts: a process an agent session owns belongs to the session.
    func cpuGroups(locked: Bool = false) -> [AppGroup] {
        ResourceTable.withoutSessions(groups, sessions: locked || !readsAgents ? [] : agentSessions)
    }
}
