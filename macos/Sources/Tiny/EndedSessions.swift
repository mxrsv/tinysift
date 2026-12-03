import Foundation

/// An agent session that ended during this run (DA9, AG5): what the dimmed row needs.
struct EndedSession: Equatable, Identifiable, Sendable {
    let id: String
    let label: String
    let tool: AgentTool
    /// The working directory's own folder name; `nil` when it could not be read.
    let folder: String?
    let startedAt: Date
    /// The last sample that held the session, so an exit behind a hidden window looks older than it was (as `EndedAgentSession`).
    let endedAt: Date
    /// Its cost in CPU-seconds at that sample, from core's cumulative CPU time (C2); `nil` until something supplies it.
    let lastCostSeconds: Double?

    var ran: TimeInterval { max(endedAt.timeIntervalSince(startedAt), 0) }
}

/// Every session that ended since launch, newest first, until Quit. `AgentsPageModel` keeps only the chosen session after it ends;
/// this keeps them all. Fed one current sample at a time, so a sample that is not current never ends a session.
struct EndedSessions: Equatable, Sendable {
    /// Bounded so a long run of short sessions cannot grow without end.
    static let capacity = 200

    private(set) var entries: [EndedSession] = []
    private var live: [String: EndedSession] = [:]

    /// `sessions` is the list of a current sample taken at `date`; one the previous sample held and this one does not has ended, at
    /// the previous sample's time. `cost` gives a session's CPU-seconds so far.
    /// A session of a tool that is not in `tools` (switched off, AT1) is dropped without a record: leaving the list is not ending.
    mutating func observe(_ sessions: [AgentSession], at date: Date, tools: Set<AgentTool> = AgentTool.all, cost: (AgentSession) -> Double? = { _ in nil }) {
        let present = Set(sessions.map(\.id))
        let gone = live.values.filter { !present.contains($0.id) && tools.contains($0.tool) }.sorted { ($0.endedAt, $0.id) > ($1.endedAt, $1.id) }
        entries = Array((gone + entries).prefix(Self.capacity))
        live = Dictionary(sessions.map { session in
            (session.id, EndedSession(id: session.id, label: session.label, tool: session.tool, folder: session.folder,
                                      startedAt: Date(timeIntervalSince1970: TimeInterval(session.root.startTime)), endedAt: date,
                                      lastCostSeconds: cost(session)))
        }, uniquingKeysWith: { first, _ in first })
    }
}
