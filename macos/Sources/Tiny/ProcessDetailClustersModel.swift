import Foundation
import TinyEngine

/// A figure of the panel's stats card (PD-U05). `critical` is the 5-minute growth at SP95's line.
struct ProcessDetailStat: Equatable, Sendable {
    let label: String
    let value: String
    var critical = false
}

/// A process under an open group row: `PID n`, its figure, its `⋯`.
struct ProcessDetailChild: Equatable, Identifiable, Sendable {
    let line: StatsDetailLine
    let figure: String

    var id: ProcessIdentity { line.identity }
}

/// A row of the list (PD-U02, PD-U03): a kind with its count, or one process.
struct ProcessDetailRow: Equatable, Identifiable, Sendable {
    enum Icon: Equatable, Sendable {
        /// The app's logo, or a session's tool: the root's own line.
        case mark
        case kind(ProcessKind)
        /// A process that is not part of an app: a fold's, a session's, a protected one.
        case process
    }

    let key: ProcessKindGroup.Key
    let title: String
    /// `the app` or `the session` on the root's own line.
    let note: String?
    let count: Int
    let icon: Icon
    /// `12%` or `420 MB` without its mark.
    let figure: String
    /// A floor when some of the row's processes could not be added to: the row draws a `+` after the figure.
    let figureMark: CleanSizeMark
    /// The bar: the row's share of the largest row (the shared scale).
    let share: Double
    let depth: Int
    /// A one-process row's process: its `⋯` and its drag. `nil` for a group.
    let line: StatsDetailLine?
    let children: [ProcessDetailChild]
    /// The real process names, and the PID of a one-process row (PD-U03, A3).
    let tooltip: String

    var id: ProcessKindGroup.Key { key }
    /// `figure` written with its mark, `1.1 GB+`.
    var figureText: String { figureMark.write(figure) }
    /// `figure` as VoiceOver says it: `at least 1.1 GB`.
    var figureSpoken: String { [figureMark.spokenLead, figure].filter { !$0.isEmpty }.joined(separator: " ") }

    /// The same row with its processes in `order` (`ProcessKindGroups.holding`).
    func holdingChildren(_ order: [ProcessIdentity]?) -> ProcessDetailRow {
        guard order != nil else { return self }
        return ProcessDetailRow(key: key, title: title, note: note, count: count, icon: icon, figure: figure, figureMark: figureMark, share: share, depth: depth, line: line,
                                children: ProcessKindGroups.holding(children, key: \.id, order: order), tooltip: tooltip)
    }
}

/// `[I 4]`: the order of the rows, and of each row's processes, when the pointer entered the panel.
struct ProcessDetailHeldOrder: Equatable, Sendable {
    let rows: [ProcessKindGroup.Key]
    let children: [ProcessKindGroup.Key: [ProcessIdentity]]

    init(_ rows: [ProcessDetailRow]) {
        self.rows = rows.map(\.key)
        children = Dictionary(rows.map { ($0.key, $0.children.map(\.id)) }, uniquingKeysWith: { first, _ in first })
    }

    init(rows: [ProcessKindGroup.Key], children: [ProcessKindGroup.Key: [ProcessIdentity]]) {
        self.rows = rows
        self.children = children
    }

    /// `rows` as drawn while the pointer is inside: held order first, each row's processes in their held order; `nil` is the measure's.
    static func apply(_ held: ProcessDetailHeldOrder?, to rows: [ProcessDetailRow]) -> [ProcessDetailRow] {
        guard let held else { return rows }
        return ProcessKindGroups.holding(rows, key: \.key, order: held.rows).map { $0.holdingChildren(held.children[$0.key]) }
    }
}

/// What the four-cluster panel draws (PD-U01): ① the header, lead figure and stats card, ② the rows, ③ the ports, ④ the actions.
/// Pure rules built from the shipped panel's model, so both panels offer the same actions on the same processes.
struct ProcessDetailClustersModel: Equatable, Sendable {
    let title: String
    let kind: String
    let badge: String?
    let mark: StatsRowIcon
    let page: PopoverLead
    let figure: String
    let unit: String
    /// UR-C5: the same app as a share of the whole Mac, quiet beside the CPU figure; nil elsewhere and while the figure is unavailable.
    let scale: String?
    /// A floor when part of the figure could not be read: the panel draws a `+` after the unit.
    var figureMark = CleanSizeMark.exact
    let stats: [ProcessDetailStat]
    /// A session's `Spends` line.
    let spends: PopoverLimit?
    let rows: [ProcessDetailRow]
    let ports: [UInt16]
    let quiet: [StatsDetailAction]
    let strong: [StatsDetailAction]
    /// Why core will not act on the panel's process; said above the bar in place of Quit.
    let refusal: String?
    let ended: Bool
    let bound: ProcessIdentity?

    /// The narrowest bar, so a row that takes little still shows one.
    static let minimumShare = 0.03

    /// An app, a background process or a fold, from the shipped panel's model. `group` is the group the panel shows (its members carry
    /// the panel's own reads); `roles` is what the panel's PID reads said each process is (`AppState.detailRoles`, PD-U08), a key with a
    /// `nil` value being a process read without a role.
    @MainActor static func app(_ panel: StatsDetailPanelModel, group: AppGroup, roles: [ProcessIdentity: FfiProcessRole?], cpu: ResourceSeries?,
                               memory: ResourceSeries?, totalMemory: UInt64?, browser: Bool, cores: Int) -> ProcessDetailClustersModel {
        let readings = Dictionary(group.members.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        let members = panel.lines.map { line in
            let reading = readings[line.identity]
            return ProcessKindMember(line: line, role: roles[line.identity] ?? reading?.role, value: reading.flatMap { measure($0, panel.page) })
        }
        let rolesRead = panel.lines.contains { roles.index(forKey: $0.identity) != nil }
        let context: ProcessKindGroups.Context = panel.foldCount != nil ? .fold : .app(browser: browser, rolesRead: rolesRead)
        let partial = panel.page == .cpu ? group.cpuIsPartial : group.memoryIsPartial
        let lead = panel.page == .cpu ? (figure: group.cpuPercent.map(ProcessPopoverModel.cpuFigure) ?? PopoverReadings.unavailable, unit: CPUScale.oneCoreUnit)
            : ProcessPopoverModel.split(group.memoryBytes.map { memoryText(Double($0)) } ?? PopoverReadings.unavailable)
        let main = panel.bound.flatMap { bound in panel.lines.first { $0.identity == bound } }
        return ProcessDetailClustersModel(
            title: panel.title, kind: panel.kind, badge: panel.foldCount.map { "×\($0)" }, mark: group.mark, page: panel.page,
            figure: lead.figure, unit: lead.unit,
            scale: panel.page == .cpu ? CPUScale.macLine(cpuPercent: group.cpuPercent, cores: cores, partial: partial) : nil,
            figureMark: .floor(partial && lead.figure != PopoverReadings.unavailable), stats: stats(group, page: panel.page, cpu: cpu, memory: memory, totalMemory: totalMemory),
            spends: nil, rows: rows(members, context: context, page: panel.page, appTitle: panel.title, isApplication: group.isApplication),
            ports: ports(panel.content.facts), quiet: panel.quiet, strong: panel.strong,
            refusal: panel.ended || !panel.strong.isEmpty ? nil : main?.refusal, ended: panel.ended, bound: panel.bound)
    }

    /// An agent session (PO3): CPU leads, `Ran`, `Cost`, `Memory`, `Of total` and the `Spends` line; the tree keeps its order and depth.
    @MainActor static func session(_ panel: AgentsDetailPanelModel, session: AgentSession, live: [FfiProcessInfo], totalMemory: UInt64?)
        -> ProcessDetailClustersModel {
        let alive = Dictionary(live.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        let readings = Dictionary(session.members.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        let members = panel.lines.map { line in
            let reading = alive[line.identity] ?? readings[line.identity]
            return ProcessKindMember(line: line, role: nil, value: reading.flatMap { measure($0, .cpu) })
        }
        let memoryBytes = session.usage.memoryBytes
        let stats = panel.stats.map { ProcessDetailStat(label: $0.label, value: $0.value) } + [
            ProcessDetailStat(label: "Memory", value: memoryBytes.map { memoryText(Double($0)) } ?? PopoverReadings.unavailable),
            ProcessDetailStat(label: "Of total", value: share(memoryBytes, of: totalMemory)),
        ]
        let root = panel.bound.flatMap { bound in panel.lines.first { $0.identity == bound } }
        return ProcessDetailClustersModel(
            title: panel.title, kind: panel.kind, badge: nil, mark: .tool(session.tool), page: .cpu, figure: panel.figure, unit: panel.unit,
            scale: nil, stats: stats, spends: panel.limit, rows: rows(members, context: .session, page: .cpu, appTitle: panel.title, isApplication: false),
            ports: ports(panel.facts), quiet: panel.quiet, strong: panel.strong,
            refusal: panel.ended || !panel.strong.isEmpty ? nil : root?.refusal, ended: panel.ended, bound: panel.bound)
    }

    // MARK: Rules

    /// PD-U05: Memory page `Of total`, `5 min`, `CPU`, `CPU peak`; CPU page `5 min peak`, `Memory`, `5 min`, `Of total`. `5 min` is the
    /// signed change, critical at SP95's `RAMRules.redChange` or more.
    static func stats(_ group: AppGroup, page: PopoverLead, cpu: ResourceSeries?, memory: ResourceSeries?, totalMemory: UInt64?)
        -> [ProcessDetailStat] {
        let change: Double? = if case .value(let value)? = memory?.change { value.delta } else { nil }
        let growth = ProcessDetailStat(label: "5 min", value: change.map(ResourceFormat.signedBytes) ?? PopoverReadings.unavailable,
                                       critical: (change ?? 0) >= RAMRules.redChange)
        let ofTotal = ProcessDetailStat(label: "Of total", value: share(group.memoryBytes, of: totalMemory))
        let peak = cpu?.peak.map { "\(ProcessPopoverModel.cpuFigure($0))%" } ?? PopoverReadings.unavailable
        switch page {
        case .memory:
            return [ofTotal, growth,
                    ProcessDetailStat(label: "CPU", value: group.cpuPercent.map { "\(ProcessPopoverModel.cpuFigure($0))%" } ?? PopoverReadings.unavailable),
                    ProcessDetailStat(label: "CPU peak", value: peak)]
        case .cpu:
            return [ProcessDetailStat(label: "5 min peak", value: peak),
                    ProcessDetailStat(label: "Memory", value: group.memoryBytes.map { memoryText(Double($0)) } ?? PopoverReadings.unavailable),
                    growth, ofTotal]
        }
    }

    /// The list's rows from its processes (PD-U02, PD-U03).
    static func rows(_ members: [ProcessKindMember], context: ProcessKindGroups.Context, page: PopoverLead, appTitle: String,
                     isApplication: Bool) -> [ProcessDetailRow] {
        let groups = ProcessKindGroups.make(members, context: context)
        let grouped = ProcessKindGroups.groupsByKind(context, count: members.count)
        let (browser, rolesRead) = if case .app(let browser, let rolesRead) = context { (browser, rolesRead) } else { (false, true) }
        let top = max(groups.compactMap(\.value).max() ?? 0, .leastNonzeroMagnitude)
        return groups.map { group in
            let one = group.members[0]
            let kind = ProcessKind.of(one.role, browser: browser)
            let names = Array(NSOrderedSet(array: group.members.map(\.line.name))) as? [String] ?? []
            let isRoot = group.count == 1 && one.line.isApp
            let title: String = if isRoot && context != .session { appTitle }
                else if case .kind(let kind) = group.key { kind.label }
                else if context == .fold { "PID \(one.line.pid)" }
                else if context == .session || !isApplication || one.line.refusal != nil || kind == .background { one.line.name }
                else { kind.label }
            let icon: ProcessDetailRow.Icon = if isRoot { .mark }
                else if case .kind(let kind) = group.key { .kind(kind) }
                else if context != .session && context != .fold && isApplication && rolesRead { .kind(kind) }
                else { .process }
            return ProcessDetailRow(
                key: group.key, title: title, note: isRoot ? one.line.note : nil, count: group.count, icon: icon,
                figure: figure(group.value, page: page), figureMark: group.value == nil ? .exact : .floor(group.partial),
                share: group.value.map { max(minimumShare, $0 / top) } ?? 0, depth: grouped ? 0 : one.line.depth,
                line: group.count == 1 ? one.line : nil,
                children: group.count > 1 ? group.members.map { ProcessDetailChild(line: $0.line, figure: figure($0.value, page: page)) } : [],
                tooltip: group.count == 1 ? "\(one.line.name)\nPID \(one.line.pid)" : names.joined(separator: "\n"))
        }
    }

    /// `12%` or `2.4%` for CPU, `420 MB` or `4.2 GB` for memory; `—` when unread. A sum some members could not add to is a floor, which
    /// the row's `figureMark` says.
    static func figure(_ value: Double?, page: PopoverLead) -> String {
        guard let value else { return PopoverReadings.unavailable }
        return page == .cpu ? "\(ProcessPopoverModel.cpuFigure(value))%" : memoryText(value)
    }

    /// `5.7 GB` from a gigabyte up, whole megabytes below it (`420 MB`, never under `1 MB`), as the mock writes memory.
    static func memoryText(_ bytes: Double) -> String {
        let megabytes = bytes / mebibyte
        return megabytes >= 1_024 ? "\(ResourceFormat.decimal(megabytes / 1_024, digits: 1)) \(ResourceFormat.gb)"
            : "\(ResourceFormat.decimal(max(1, megabytes), digits: 0)) \(ResourceFormat.mb)"
    }

    private static let mebibyte: Double = 1_048_576

    /// The page's measure for one process: CPU only when truly measured, memory as its footprint.
    static func measure(_ process: FfiProcessInfo, _ page: PopoverLead) -> Double? {
        page == .cpu ? AgentsFormat.cpu(process) : process.memoryBytes.map { Double($0) }
    }

    /// `24%`, or `9.4%` below ten, as the mock writes a share of RAM.
    private static func share(_ bytes: UInt64?, of total: UInt64?) -> String {
        guard let bytes, let total, total > 0 else { return PopoverReadings.unavailable }
        return "\(ProcessPopoverModel.cpuFigure(Double(bytes) / Double(total) * 100))%"
    }

    private static func ports(_ facts: [PopoverFactItem]) -> [UInt16] {
        facts.lazy.compactMap { fact -> [UInt16]? in if case .ports(let ports) = fact.value { ports } else { nil } }.first ?? []
    }
}
