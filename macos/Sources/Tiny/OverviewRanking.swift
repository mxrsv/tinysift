import Foundation

/// Overview's "Using the most" order, held steady between samples: each row ranks by a smoothed value, and a row only
/// passes the one above it by a clear lead. The figures on the rows stay live; only the order is slow to change.
struct OverviewRanking: Equatable {
    /// Share of a new sample taken into the smoothed value: a sudden jump settles within a few 2 s refreshes.
    static let smoothing = 0.3
    /// A row passes the one above only when it is this many times larger, plus the floor below.
    static let lead = 1.25
    static let cpuFloor = 2.0
    static let memoryFloor = Double(16 << 20)
    /// Rows the steady order covers; more than Overview can show, so a row entering from below has room to climb.
    static let candidates = 24

    private(set) var order: [String] = []
    private(set) var smoothed: [String: Double] = [:]

    func updated(with groups: [AppGroup], sort: AppState.Sort) -> OverviewRanking {
        let current = Dictionary(groups.map { ($0.id, Self.value(of: $0, sort: sort)) }, uniquingKeysWith: { first, _ in first })
        // A first reading, or one after an unmeasured sample (-1, e.g. CPU warming up), starts from itself.
        let next = current.reduce(into: [String: Double]()) { result, entry in
            let previous = smoothed[entry.key].flatMap { $0 >= 0 && entry.value >= 0 ? $0 : nil }
            result[entry.key] = previous.map { $0 + Self.smoothing * (entry.value - $0) } ?? entry.value
        }
        let top = Array(next.keys.sorted { (next[$0]!, $1) > (next[$1]!, $0) }.prefix(Self.candidates))
        let topSet = Set(top), kept = order.filter(topSet.contains)
        let keptSet = Set(kept)
        var steady = kept + top.filter { !keptSet.contains($0) }
        // Each swap moves a clearly larger row above a smaller one, so the passes end.
        var swapped = true
        while swapped {
            swapped = false
            for index in steady.indices.dropLast() where Self.passes(next[steady[index + 1]]!, next[steady[index]]!, sort: sort) {
                steady.swapAt(index, index + 1)
                swapped = true
            }
        }
        return OverviewRanking(order: steady, smoothed: next)
    }

    /// `groups` in the steady order; before the first update, ranked by their current values.
    @MainActor func ordered(_ groups: [AppGroup], sort: AppState.Sort) -> [AppGroup] {
        let byID = Dictionary(groups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ranked = order.compactMap { byID[$0] }
        return ranked.isEmpty ? AppState.sortedGroups(groups, sort: sort) : ranked
    }

    private static func value(of group: AppGroup, sort: AppState.Sort) -> Double {
        group.overviewValue(sort: sort) ?? -1
    }

    private static func passes(_ lower: Double, _ upper: Double, sort: AppState.Sort) -> Bool {
        lower > max(upper, 0) * lead + (sort == .memory ? memoryFloor : cpuFloor)
    }
}

extension AppGroup {
    /// The measure Overview ranks and draws this row by. A bare `map(Double.init)` on `UInt64?` picks
    /// `Double(bitPattern:)`, so the conversion stays spelled out.
    func overviewValue(sort: AppState.Sort) -> Double? {
        sort == .memory ? memoryBytes.map { Double($0) } : cpuPercent
    }

    /// Overview's rows. With an Agents screen, an agent is its own row and leaves the app it was started from, as on the CPU and
    /// RAM screens. Without one there is nowhere for that row to open, so the editor's row keeps it.
    static func overviewRows(_ groups: [AppGroup], sessions: [AgentSession], hasAgentsScreen: Bool) -> [AppGroup] {
        guard hasAgentsScreen else { return overviewRows(groups) }
        return overviewRows(ResourceTable.withoutSessions(groups, sessions: sessions)) + sessions.map(\.usage)
    }

    /// Overview's rows: background processes that share a name fold into one row with their totals, so nine
    /// `mdworker_shared` workers read as one busy job. Applications are already one row each. A background row is
    /// keyed by its name, even with one process, so workers starting and exiting never change its identity.
    static func overviewRows(_ groups: [AppGroup]) -> [AppGroup] {
        let background = Dictionary(grouping: groups.filter { !$0.isApplication }, by: \.name)
        let folded = background.map { name, list in
            AppGroup(id: "name:\(name)", name: name, bundlePath: nil, members: list.flatMap(\.members).sorted { $0.pid < $1.pid })
        }
        return groups.filter(\.isApplication) + folded
    }

    /// Background processes folded into this row; 1 for an application or a lone process.
    var foldedCount: Int { isApplication ? 1 : members.count }
}
