import Foundation
import TinyEngine

/// The CPU, RAM and Battery screens: same rows, a different leading figure.
enum ResourcePage: Sendable {
    case cpu, memory, battery

    var listTitle: String {
        switch self {
        case .cpu: "Using the most"
        case .memory: "Holding the most"
        case .battery: "Using the most energy"
        }
    }

    var defaultSort: StatsSortKey {
        switch self {
        case .cpu: .cpu
        case .memory: .memory
        case .battery: .energy
        }
    }

    /// CPU and RAM sort by their own measure or by name: the other measure is the row's second column, and sorting by it would leave
    /// the title and bars describing something else. Battery also sorts by CPU, because its bars rank energy, a different thing than
    /// its second column (spec, Battery).
    var sorts: [StatsSortKey] { self == .battery ? [.energy, .cpu, .name] : [defaultSort, .name] }

    /// The span the ranking covers, which the list says (spec, Battery).
    var scope: String? { self == .battery ? BatteryApps.Surface.window.scope : nil }
}

/// A row keeps its target across samples: a session by its root's identity, an app by its bundle, a lone process by PID and
/// start time (`AppGroup.id` holds them).
enum ResourceRowID: Hashable, Sendable {
    case session(String), group(String)
    /// Every live session folded into one `Agents · N` row (stats pages BL3): choosing it opens Agents, never a popover.
    case agents
}

/// What Quit and Force Quit act on. A session's and a lone process's actions go to one PID; an app asks `AppQuit`.
enum ResourceTarget {
    case process(FfiProcessInfo)
    case app(AppGroup)
}

/// One sample's processes as Table B's rows. Whole-machine figures never come from here: these sums only describe a row.
struct ResourceTable {
    let sessions: [AgentSession]
    /// Apps and lone processes, without what a session already counts.
    let groups: [AppGroup]
    /// A sample from this window interval. Without one a row keeps its name and its figures show as unavailable.
    let current: Bool
    /// The Battery page's ranked rows (`BatteryApps.ranked`), by `ranked(by:)`. Empty for CPU and RAM.
    private(set) var energy: [BatteryAppRow] = []
    private let processes: [UInt32: FfiProcessInfo]
    private let ports: [UInt32: [UInt16]]

    init(sessions: [AgentSession], groups: [AppGroup], processes: [FfiProcessInfo], listeners: [FfiListener] = [], current: Bool) {
        self.sessions = sessions
        self.groups = Self.withoutSessions(groups, sessions: sessions)
        self.current = current
        self.processes = Dictionary(processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        var ports: [UInt32: [UInt16]] = [:]
        // A port probe may name a PID the sample has since given to another process; only a matching start time counts.
        for listener in listeners where listener.process?.startTime == self.processes[listener.pid]?.startTime && listener.process != nil {
            ports[listener.pid, default: []].append(listener.port)
        }
        self.ports = ports
    }

    /// An agent started from an editor's terminal is also inside that editor's app group. It shows once, under Agents, so the
    /// editor's row is what the editor itself uses.
    static func withoutSessions(_ groups: [AppGroup], sessions: [AgentSession]) -> [AppGroup] {
        let taken = Set(sessions.flatMap(\.members).map(\.identity))
        guard !taken.isEmpty else { return groups }
        return groups.compactMap { group in
            let kept = group.members.filter { !taken.contains($0.identity) }
            if kept.count == group.members.count { return group }
            return kept.isEmpty ? nil : AppGroup(id: group.id, name: group.name, bundlePath: group.bundlePath, members: kept, kind: group.kind,
                                                  // A fold never counts more processes than it still holds.
                                                  folded: min(group.folded, kept.count))
        }
    }

    /// This table with the Battery page's energy ranking, for `rows(for: .battery)`.
    func ranked(by rows: [BatteryAppRow]) -> ResourceTable {
        var copy = self
        copy.energy = rows
        return copy
    }

    /// `foldingSessions` is CPU and RAM with their stats page on (BL3, SP2): every live session folds into one `Agents · N` row
    /// carrying their summed CPU and memory and the logos of the tools running, and it sorts with the apps by its total, so it
    /// leads when agents use the most. Without a live session there is no such row.
    func rows(for page: ResourcePage, foldingSessions: Bool = false) -> [StatsRow<ResourceRowID>] {
        if page == .battery { return batteryRows() }
        let folded = foldingSessions ? agentsUsage : nil
        let agentUsages: [AppGroup] = foldingSessions ? folded.map { [$0] } ?? [] : sessions.map(\.usage)
        let usages = agentUsages + groups
        let cpuCeiling = max(100, usages.compactMap(\.cpuPercent).max() ?? 0)
        let memoryCeiling = usages.compactMap(\.memoryBytes).max().map { Double($0) } ?? 0
        func row(_ id: ResourceRowID, _ usage: AppGroup, name: String, sub: String? = nil, icon: StatsRowIcon, tool: AgentTool? = nil,
                 group: StatsGroup, pid: UInt32?, repo: String? = nil) -> StatsRow<ResourceRowID> {
            let cpu = current ? AgentsFormat.cpuText(usage) : nil, memory = current ? Self.memoryFigure(usage) : nil
            let bar = page == .cpu ? usage.cpuPercent.map { $0 / cpuCeiling }
                : usage.memoryBytes.flatMap { memoryCeiling > 0 ? Double($0) / memoryCeiling : nil }
            // The last sample's figures keep the order between samples; only drawn figures need a current one.
            return StatsRow(id: id, name: name, sub: sub, icon: icon, value: page == .cpu ? cpu : memory, share: current ? bar : nil,
                            other: page == .cpu ? memory : cpu, tool: tool, group: group, pid: pid.map(Int.init), repo: repo,
                            metrics: [.cpu: usage.cpuPercent, .memory: usage.memoryBytes.map { Double($0) }].compactMapValues { $0 })
        }
        var agents: [StatsRow<ResourceRowID>] = []
        if let folded {
            agents = [row(.agents, folded, name: folded.name, icon: .tools(toolsRunning), group: .apps, pid: nil)]
        } else if !foldingSessions {
            agents = sessions.map { session in
                row(.session(session.id), session.usage, name: session.label, sub: session.tool.displayName, icon: .agent(session.tool),
                    tool: session.tool, group: .agents, pid: session.root.pid, repo: session.folder)
            }
        }
        return agents + groups.map { group in
            row(.group(group.id), group, name: group.name, icon: group.mark,
                group: Self.group(of: group), pid: Self.mainProcess(of: group)?.pid)
        }
    }

    /// Battery's rows are the ranking's, each joined to the CPU page's row of the same id for its name, icon, group, PID and CPU. Its
    /// figure is `#n`, its bar the share of the leader's energy, and no row appears for a group the table no longer has.
    private func batteryRows() -> [StatsRow<ResourceRowID>] {
        let known = Dictionary(rows(for: .cpu).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return energy.compactMap { ranked in
            guard var row = known[ranked.id] else { return nil }
            (row.other, row.value, row.share) = (row.value, "#\(ranked.place)", ranked.ratio)
            // Sorted largest first, and the leader is place 1.
            row.metrics[.energy] = -Double(ranked.place)
            return row
        }
    }

    private static func group(of group: AppGroup) -> StatsGroup { group.isApplication ? .apps : .background }

    /// The folded row's name: N is the live sessions.
    static func agentsName(count: Int) -> String { "Agents · \(count)" }

    /// Every live session's processes as one group, summed with an app's partial-total rules; `nil` without a session. A process
    /// belongs to one session only: a root never has an agent above it.
    var agentsUsage: AppGroup? {
        guard !sessions.isEmpty else { return nil }
        return AppGroup(id: "agents", name: Self.agentsName(count: sessions.count), bundlePath: nil, members: sessions.flatMap(\.members))
    }

    /// The tools with a live session, in a fixed order so the stacked logos never swap places between samples.
    var toolsRunning: [AgentTool] {
        let running = Set(sessions.map(\.tool))
        return AgentTool.allCases.filter(running.contains)
    }

    /// A floor when some of the group's processes could not be read, as `AppGroup.memoryIsPartial` says.
    private static func memoryReading(_ usage: AppGroup) -> (figure: String, mark: CleanSizeMark)? {
        usage.memoryBytes.map { (rowBytes($0), .floor(usage.memoryIsPartial)) }
    }

    private static func memoryFigure(_ usage: AppGroup) -> String? { memoryReading(usage).map { $0.mark.write($0.figure) } }

    /// "922 MB" and "4.2 GB": short enough for the list's number column, where the app's usual "921.6 MB" would truncate.
    static func rowBytes(_ bytes: UInt64) -> String {
        let value = Double(bytes), kilo = 1024.0, mega = kilo * 1024, giga = mega * 1024
        if value >= giga { return ResourceFormat.decimal(value / giga, digits: 1) + " GB" }
        if value >= mega { return ResourceFormat.decimal(value / mega, digits: 0) + " MB" }
        return ResourceFormat.decimal(value / kilo, digits: 0) + " KB"
    }

    /// The process a row's PID and parent describe: the group's oldest, which started the others.
    private static func mainProcess(of group: AppGroup) -> FfiProcessInfo? {
        group.members.min { ($0.startTime, $0.pid) < ($1.startTime, $1.pid) }
    }

    func target(of id: ResourceRowID) -> ResourceTarget? {
        switch id {
        case .session(let session):
            guard let session = sessions.first(where: { $0.id == session }) else { return nil }
            return session.rootProcess.map(ResourceTarget.process)
        case .group(let id):
            guard let group = groups.first(where: { $0.id == id }) else { return nil }
            return group.isApplication ? .app(group) : Self.mainProcess(of: group).map(ResourceTarget.process)
        case .agents:
            // Many sessions are no one process: the row opens Agents, where each session has its own actions.
            return nil
        }
    }

    /// The PID a row's menu copies and its pane shows.
    func pid(of id: ResourceRowID) -> UInt32? {
        switch target(of: id) {
        case .process(let process): process.pid
        case .app(let group): Self.mainProcess(of: group)?.pid
        case nil: nil
        }
    }

    /// The row's place in the Battery ranking; `nil` for a row the ranking does not list.

    /// The pane for a row, or `nil` when the row has left the list.
    func detail(of id: ResourceRowID, page: ResourcePage) -> StatsDetail? {
        switch id {
        case .session(let wanted):
            guard let session = sessions.first(where: { $0.id == wanted }) else { return nil }
            let root = session.rootProcess
            return detail(title: session.label, icon: .agent(session.tool), usage: session.usage, main: root, repo: session.folder,
                          path: root?.executablePath, page: page)
        case .group(let wanted):
            guard let group = groups.first(where: { $0.id == wanted }) else { return nil }
            let main = Self.mainProcess(of: group)
            return detail(title: group.name, icon: group.mark, usage: group, main: main,
                          repo: nil, path: group.bundlePath ?? main?.executablePath, page: page)
        case .agents:
            return nil
        }
    }

    private func detail(title: String, icon: StatsRowIcon, usage: AppGroup, main: FfiProcessInfo?, repo: String?, path: String?,
                        page: ResourcePage) -> StatsDetail {
        let unavailable = PopoverReadings.unavailable
        let cpu = current ? AgentsFormat.cpuText(usage) : nil, memory = current ? Self.memoryFigure(usage) : nil
        let cpuReading = current ? AgentsFormat.cpuReading(usage) : nil, memoryReading = current ? Self.memoryReading(usage) : nil
        // Battery's pane leads with CPU like the CPU page's, and adds the row's place in the ranking.
        let leadsWithCPU = page != .memory
        var facts: [StatsDetail.Fact] = []
        facts.append(leadsWithCPU ? .init(label: "Memory", value: memory ?? unavailable) : .init(label: "CPU", value: cpu ?? unavailable))
        if let main { facts.append(.init(label: "PID", value: String(main.pid))) }
        if let main, main.parentPid != nil {
            facts.append(.init(label: "Parent", value: AgentsPresentation.parentText(main) { processes[$0] }))
        }
        let open = current ? Array(Set(usage.members.flatMap { ports[$0.pid] ?? [] })).sorted() : []
        if !open.isEmpty { facts.append(.init(label: "Port", value: open.map(String.init).joined(separator: ", "))) }
        if let repo { facts.append(.init(label: "Repo", value: repo, isPath: true)) }
        if let path { facts.append(.init(label: "Runs from", value: path, isPath: true)) }
        // The percent sign sits apart from a CPU number, and "of one core" says what it is a share of.
        // A floor's `+` is its own part after the unit (SM1), so the figure comes apart from its mark.
        let shown = leadsWithCPU ? cpuReading : memoryReading
        let number = shown.map { leadsWithCPU ? String($0.figure.dropLast()) : $0.figure }
        return StatsDetail(title: title, icon: icon, number: number, unit: leadsWithCPU ? "%" : "", mark: shown?.mark ?? .exact, unitLine: leadsWithCPU ? "of one core" : "memory", facts: facts)
    }

    static let endedWord = "Ended"

    /// A selection whose process exited: what it was, no figures it no longer has, and nothing left to act on.
    static func ended(_ last: StatsDetail) -> StatsDetail {
        let live: Set<String> = ["CPU", "Memory", "Port", "Rank"]
        return StatsDetail(title: last.title, icon: last.icon, unitLine: endedWord, facts: last.facts.filter { !live.contains($0.label) })
    }

    /// The row to show: a choice stands even after its row has left, so the list never jumps. With none yet, the app a popover row
    /// opened on, else the list's first.
    static func selection(current: ResourceRowID?, opened: ResourceRowID?, rows: [StatsRow<ResourceRowID>], sort: StatsSortKey) -> ResourceRowID? {
        if let current { return current }
        if let opened, rows.contains(where: { $0.id == opened }) { return opened }
        return StatsTable.sorted(rows, by: sort).first?.id
    }
}

extension ResourceTable {
    /// The last sample's rows, with figures only while it is current.
    @MainActor init(state: AppState) {
        self.init(sessions: state.readsAgents ? state.agentSessions : [], groups: state.groups, processes: state.processes,
                  listeners: state.listeners?.listeners ?? [], current: state.snapshotIsCurrent)
    }
}
