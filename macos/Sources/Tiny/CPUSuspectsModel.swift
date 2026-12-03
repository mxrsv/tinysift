import Foundation
import TinyEngine

/// What a CPU tile is about.
enum CPURowID: Hashable, Sendable {
    /// An app or a background process, by `AppGroup.id`.
    case group(String)
    /// Every live agent session folded into one (BL3): it opens Agents, never a popover.
    case agents

    /// A stable text, for ties between equal figures.
    var key: String {
        switch self {
        case .group(let id): "group:\(id)"
        case .agents: "agents"
        }
    }
}

/// One app, background process or the folded Agents group, with what the page knows about its CPU. A figure that was not measured
/// is not a subject: nothing is shown as zero.
struct CPUSubject: Identifiable, Equatable {
    let id: CPURowID
    let name: String
    let icon: StatsRowIcon
    /// `macOS` for a system app, a command-line tool's folder (CP4).
    var tag: String?
    /// Same-name processes folded into it (`×N`, SP86).
    var count = 1
    /// The category the bar's legend filters by (CP9).
    var category = StatsCategory.other
    /// Percent of one core, as the tiles show it.
    let cpu: Double
    /// Some members were not measured: `cpu` is a floor.
    let isPartial: Bool
    /// The last five minutes, recorded only while the window is visible.
    let series: ResourceSeries?
    /// How long it has stayed at or above one core without a break (DA8); `nil` when no streak is on record.
    let overSeconds: TimeInterval?
    let tools: [AgentTool]

    /// At or above one core right now: the tile wears the warning (CP2), and the grid is called `Suspects` (CP3).
    var isOver: Bool { cpu >= OverCoreStreaks.threshold }

    /// CPU now × minutes above one core (CP2).
    var impact: Double { cpu * (overSeconds ?? 0) / CPUSuspectsRules.secondsPerMinute }

    /// The tile's `⚠ N min` (CP2): whole minutes above one core, `<1 min` before the first, or when no streak is on record yet (the
    /// window counts only while it is visible, DA8). `nil` under one core.
    var overText: String? {
        guard isOver else { return nil }
        let minutes = Int((overSeconds ?? 0) / CPUSuspectsRules.secondsPerMinute)
        return minutes < 1 ? "<1 min" : "\(minutes) min"
    }
}

/// The numbers the page's rules use, in one place.
enum CPUSuspectsRules {
    static let secondsPerMinute = 60.0
    /// The machine is called idle only below this share of all its cores.
    static let idleBelow = 25.0
    static let minimumRows = 2
    /// The verdict's sentence names at most this many suspects.
    static let namedSuspects = 2
}

/// What the page reads (CP1–CP5): the sample, the process groups, the stores, as plain values so a scene and a check feed the same
/// derivation the window does.
struct CPUSuspectsInputs {
    var phase = OverviewPhase.ready
    var usage: FfiSystemUsage?
    /// The machine's CPU (percent of all cores) in the list read the groups come from; the totals ticks since then moved `usage` on, so
    /// the category split reads the parts against this and scales to `usage` (CP9). `nil` means the same read.
    var listCPUPercent: Float?
    /// Apps and background processes; a process an agent session owns is taken out by `ResourceTable`.
    var groups: [AppGroup] = []
    var sessions: [AgentSession] = []
    var history = ResourceHistory()
    /// The streaks the window counted (DA8), groups and sessions.
    var streaks: [OverCoreStreak] = []
    var record = MachineRecord()
    var culprits = CulpritRecord()
    var coreKinds: [CoreKind]? = CoreClusters.kinds
    /// When true, omits folded agent sessions and the hour band.
    var locked = false
    var now = Date()
    var locale = Locale.autoupdatingCurrent
}

/// The page's content (CP1–CP5), derived once from `CPUSuspectsInputs`. A state changes what the tiles hold, never which tiles there
/// are (BL6).
struct CPUSuspectsModel {
    let phase: OverviewPhase
    let cpu: OverviewCPU?
    let verdict: VerdictContent
    /// `Suspects`, or `Using the most` when nobody is above one core (CP3).
    let sectionLabel: String
    /// Every app, background process and the folded Agents group, in the grid's order (CP2): those above one core by impact, then
    /// everyone else by CPU now.
    let ranked: [CPUSubject]
    /// The machine's CPU in percent of one core (`cpu% × cores`); `nil` while unread.
    let busy: Double?
    /// CPU split by category, in percent of the whole Mac, adding up to the verdict (CP9); `nil` while unread.
    let categories: StatsSplit?
    let band: CPUHourBand
    let locked: Bool

    init(_ inputs: CPUSuspectsInputs) {
        phase = inputs.phase
        locked = inputs.locked
        let overview = OverviewCPU(usage: inputs.usage, kinds: inputs.coreKinds)
        let machine = Self.busy(overview, usage: inputs.usage)
        let order = Self.rank(Self.subjects(inputs))
        cpu = overview
        busy = machine
        categories = Self.categories(order, busy: machine, cores: overview?.cores, listBusy: Self.listBusy(inputs.listCPUPercent, cores: overview?.cores))
        ranked = order
        sectionLabel = order.contains(where: \.isOver) ? "Suspects" : "Using the most"
        verdict = Self.verdict(overview, usage: inputs.usage, ranked: order, phase: inputs.phase, busy: machine)
        band = CPUHourBand(record: inputs.record, culprits: inputs.culprits, cores: overview?.cores, locked: inputs.locked,
                           now: inputs.now, locale: inputs.locale)
    }

    // MARK: Subjects

    /// Heaviest first; equal figures fall back to the name and id, so neighbours never swap between samples.
    static func byCPU(_ subjects: [CPUSubject]) -> [CPUSubject] {
        subjects.sorted { ($0.cpu, $1.name, $1.id.key) > ($1.cpu, $0.name, $0.id.key) }
    }

    /// Every app, background process and the folded Agents group with a CPU reading.
    static func subjects(_ inputs: CPUSuspectsInputs) -> [CPUSubject] {
        let sessions = inputs.locked ? [] : inputs.sessions
        let table = ResourceTable(sessions: sessions, groups: inputs.groups, processes: [], current: true)
        var streaks: [String: TimeInterval] = [:]
        var sessionStreaks: [TimeInterval] = []
        for streak in inputs.streaks {
            switch streak.subject {
            case .group(let id): streaks[id] = streak.seconds
            case .session: sessionStreaks.append(streak.seconds)
            }
        }
        var subjects = table.groups.compactMap { group -> CPUSubject? in
            guard let cpu = group.cpuPercent else { return nil }
            return CPUSubject(
                id: .group(group.id), name: group.name, icon: group.mark, tag: group.tag, count: group.folded, category: .of(group), cpu: cpu,
                isPartial: group.cpuIsPartial, series: inputs.history.appCPU[group.id],
                overSeconds: cpu >= OverCoreStreaks.threshold ? streaks[group.id] : nil, tools: [])
        }
        if let agents = table.agentsUsage, let cpu = agents.cpuPercent {
            let series = inputs.history.appCPU[agents.id]
            subjects.append(
                CPUSubject(
                    id: .agents, name: agents.name, icon: .tools(table.toolsRunning), category: .agents, cpu: cpu, isPartial: agents.cpuIsPartial, series: series,
                    overSeconds: cpu >= OverCoreStreaks.threshold ? agentsSpan(series, sessionStreaks: sessionStreaks) : nil,
                    tools: table.toolsRunning))
        }
        return subjects
    }

    /// How long the folded group has been at or above one core, as far as the data shows: the longest of its sessions' streaks (the
    /// group is never below its busiest member) and the unbroken run at the end of its own 5-minute series. No store counts the
    /// group itself, so this never claims more than one of the two supports.
    static func agentsSpan(_ series: ResourceSeries?, sessionStreaks: [TimeInterval]) -> TimeInterval? {
        ([trailingSpan(series)].compactMap { $0 } + sessionStreaks).max()
    }

    /// The unbroken stretch at the end of `series` at or above one core, `nil` when the newest sample is below it or unread.
    private static func trailingSpan(_ series: ResourceSeries?) -> TimeInterval? {
        guard let samples = series?.samples, let newest = samples.last, (newest.completeValue ?? 0) >= OverCoreStreaks.threshold else { return nil }
        var oldest = newest
        for sample in samples.reversed().dropFirst() {
            guard (sample.completeValue ?? 0) >= OverCoreStreaks.threshold, oldest.at.timeIntervalSince(sample.at) <= ResourceSeries.gapThreshold
            else { break }
            oldest = sample
        }
        return newest.at.timeIntervalSince(oldest.at)
    }

    /// The grid's order (CP2): the subjects above one core ranked by impact, then everyone else by CPU now.
    static func rank(_ subjects: [CPUSubject]) -> [CPUSubject] {
        let over = subjects.filter(\.isOver).sorted { ($0.impact, $0.cpu, $1.name, $1.id.key) > ($1.impact, $1.cpu, $0.name, $0.id.key) }
        return over + byCPU(subjects.filter { !$0.isOver })
    }

    // MARK: Figures

    /// The machine's CPU in percent of one core: the share of all cores times the cores. `nil` while unread or without a core count.
    private static func busy(_ cpu: OverviewCPU?, usage: FfiSystemUsage?) -> Double? {
        guard let cpu, let cores = cpu.cores, cores > 0 else { return nil }
        return min(max(Double(usage?.cpuPercent ?? 0), 0), 100) * Double(cores)
    }

    /// A share of the machine's CPU, 0 to 1. Process figures and the machine's come from different reads, so it is clamped.
    static func share(of cpu: Double, busy: Double?) -> Double? {
        guard let busy, busy > 0 else { return nil }
        return min(1, max(0, cpu / busy))
    }

    /// CP9: each category's share in percent of the whole Mac (a subject's percent of one core over the core count). What no tile reads
    /// (the kernel, processes TinySift cannot see) is macOS's, so the shares add up to the verdict's figure.
    /// `listBusy` is the machine's CPU in the list read the subjects come from (`nil`: the same read as `busy`); the split keeps that
    /// read's proportions and scales them to `busy`.
    static func categories(_ subjects: [CPUSubject], busy: Double?, cores: Int?, listBusy: Double? = nil) -> StatsSplit? {
        guard let busy, let cores, cores > 0 else { return nil }
        let toMac = { (cpu: Double) in cpu / Double(cores) }
        return StatsSplit(parts: subjects.map { ($0.category, toMac($0.cpu)) }, total: toMac(busy), partsTotal: listBusy.map(toMac),
                          remainder: .macOS)
    }

    /// The list read's machine CPU in percent of one core, as `busy` is.
    private static func listBusy(_ percent: Float?, cores: Int?) -> Double? {
        guard let percent, let cores, cores > 0 else { return nil }
        return min(max(Double(percent), 0), 100) * Double(cores)
    }

    /// The tiles of one category, or every tile for `nil` (the legend's `All`).
    func ranked(in category: StatsCategory?) -> [CPUSubject] {
        guard let category else { return ranked }
        return ranked.filter { $0.category == category }
    }

    // MARK: Verdict

    private static func verdict(_ cpu: OverviewCPU?, usage: FfiSystemUsage?, ranked: [CPUSubject], phase: OverviewPhase,
                                busy: Double?) -> VerdictContent {
        guard let cpu else {
            return VerdictContent(total: PopoverReadings.unavailable, unit: "", second: VerdictLine([.plain(phase.word ?? "Unavailable")]))
        }
        var side = VerdictSide.none
        if let trend = cpu.trend, let load = usage?.loadAverage {
            side = .load(trend, now: ResourceFormat.decimal(load.one, digits: 1), fifteen: ResourceFormat.decimal(load.fifteen, digits: 1))
        }
        let severity = cpu.severity
        return VerdictContent(total: String(cpu.percent), unit: "%", second: VerdictLine([.strong(cpu.second ?? "Cores unavailable")]),
                              sentence: sentence(ranked: ranked, percent: cpu.percent, busy: busy), side: side,
                              badge: severity == .normal ? nil : VerdictBadge(label: "CPU", word: severity.word(for: .cpu), severity: severity))
    }

    /// CP1: the suspects' share of the load, or, with nobody above one core, a calm line that is true of this reading. "Mostly idle" is
    /// said only under `idleBelow`; a busy Mac with the work spread thin names its heaviest user instead.
    static func sentence(ranked: [CPUSubject], percent: Int, busy: Double?) -> VerdictLine? {
        let suspects = Array(ranked.filter(\.isOver).prefix(CPUSuspectsRules.namedSuspects))
        if !suspects.isEmpty {
            guard let busy, busy > 0 else { return nil }
            let share = min(1, suspects.reduce(0) { $0 + $1.cpu } / busy)
            let names = suspects.map { $0.id == .agents ? "your agents" : $0.name }
            let verb = suspects.count == 1 ? " accounts for " : " account for "
            var runs: [VerdictRun] = [.strong(names[0])]
            if names.count > 1 { runs += [.plain(" and "), .strong(names[1])] }
            return VerdictLine(runs + [.plain(verb), .strong("\(Int((share * 100).rounded()))%"), .plain(" of the load.")])
        }
        if Double(percent) < CPUSuspectsRules.idleBelow {
            return VerdictLine([.plain("The Mac is "), .strong("mostly idle"), .plain(". Nothing is above one core.")])
        }
        guard let top = ranked.first else { return VerdictLine([.plain("Nothing is above one core.")]) }
        return VerdictLine([.plain("Nothing is above one core. "), .strong(top.name), .plain(" uses the most, at "),
                            .strong("\(ProcessPopoverModel.cpuFigure(top.cpu))%"), .plain(" of one core.")])
    }
}

extension ProcessPopoverModel {
}

extension CPUSuspectsModel {
    /// The app a request opens the popover of: any app the grid holds, the page scrolls its tile into view. `nil`
    /// for a group that ended or was renumbered; the folded Agents tile opens Agents, never a popover (BL3), so it is never a landing.
    func landing(for item: StatsOpenRequest.Item, groups: [AppGroup]) -> String? {
        guard let group = item.group(in: groups) else { return nil }
        return ranked.contains { $0.id == .group(group.id) } ? group.id : nil
    }
}
