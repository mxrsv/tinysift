import Foundation
import TinyEngine

/// Every threshold RAM's cards decide with, named once (RA1-RA6). Memory is counted in
/// binary units, as `ResourceFormat.bytes` writes it.
enum RAMRules {
    static let mebibyte = 1_048_576.0
    static let gibibyte = 1_073_741_824.0
    /// RA4: at or above this many MB a minute an app counts as growing (the mock's 20).
    static let growingMBPerMinute = 20.0
    /// RA5: a 5-minute change at or above this is red; below it only a fall is coloured (green).
    static let redChange = 150 * mebibyte
    /// RA6: Used moved by less than this over the hour is `steady`.
    static let steadyUsed = 0.5 * gibibyte
    /// RA1: swap moved by less than this over the hour is `no change`.
    static let steadySwap = 64 * mebibyte
    /// RA3: a session at or above this CPU percent now is working; the rest are idle (the Agents page's split, AG4).
    static let workingCPU = 5.0
    /// RA5: a tile's 5-minute change reads `—` until its series spans five minutes, less the gap that ends a line, so it never shows a
    /// change over a shorter stretch as the 5-minute one.
    static var fullChangeSpan: TimeInterval { ResourceSeries.window - ResourceSeries.gapThreshold }
    /// RA3: the biggest moves Free up lists.
    static let moves = 3
    /// RA4: the growers listed under the fastest one, and the muted rows of the calm state.
    static let runnersUp = 2
    static let calmListed = 3
    /// RA1 and RA6: a change over the record needs at least this long a stretch, or it is not claimed.
    static let minimumChangeSpan: TimeInterval = 300
    static let hour: TimeInterval = 3600
    /// A stretch this close to the hour is called `1 h`; a shorter one says its real length.
    static let wholeHour: TimeInterval = 3300

    /// From this size a figure is written in GB with one decimal, as the mock does (`4.1 GB`); below it in whole MB.
    static let gigabyteFloor = 0.1 * gibibyte

    static func megabytes(_ bytes: Double) -> Int { Int((abs(bytes) / mebibyte).rounded()) }

    /// `4.1` and `GB`, or `780` and `MB`.
    static func sizeParts(_ bytes: UInt64) -> (number: String, unit: String) {
        let value = Double(bytes)
        return value >= gigabyteFloor ? (ResourceFormat.decimal(value / gibibyte, digits: 1), "GB") : (String(megabytes(value)), "MB")
    }

    static func size(_ bytes: UInt64) -> String {
        let parts = sizeParts(bytes)
        return "\(parts.number) \(parts.unit)"
    }

    /// `1 h`, or the real length of a shorter stretch (`23 min`).
    static func spanText(_ span: TimeInterval) -> String { span >= wholeHour ? "1 h" : ResourceFormat.span(span) }
}

/// What RAM's cards read: the sample, the machine record and the 5-minute memory series, as plain values so a scene and a check feed
/// the same derivation the window does.
struct RAMCardsInputs {
    var phase = OverviewPhase.ready
    var usage: FfiSystemUsage?
    var record = MachineRecord()
    /// Apps and background processes as the sample read them.
    var groups: [AppGroup] = []
    /// The live sessions of a current sample; empty when none, or when agents are not read.
    var sessions: [AgentSession] = []
    /// 5-minute memory per `AppGroup.id`, and of compressed memory (DA10).
    var appMemory: [String: ResourceSeries] = [:]
    var compressed = ResourceSeries()
    /// When true, omits the folded Agents group and 1-hour readings.
    var locked = false
    var now = Date()
}

/// One block of `Where it went`: a category of CP9 and what it holds.
struct RAMBlock: Identifiable, Equatable {
    let category: StatsCategory
    let bytes: UInt64
    /// What the block names inside: Agents its sessions, macOS its wired memory (`nil`: nothing to add).
    var note: String?
    /// The logos of the tools running, for the Agents block.
    var tools: [AgentTool] = []

    var id: String { category.rawValue }
    var name: String { category.title }
}

/// RA2 (SP99): the used memory split by category, whose figures add up to it. What no read group holds lands in macOS; groups that add
/// up to more than the used figure are scaled down together, so no block is ever negative (`StatsSplit`).
struct RAMComposition: Equatable {
    let used: UInt64
    /// In the legend's order (`StatsCategory.allCases`); a category under `StatsSplit.hiddenBelow` GB has no block.
    let blocks: [RAMBlock]
    let split: StatsSplit

    init?(ram: OverviewRAM, apps: [AppGroup], agents: RAMAgents?) {
        guard let parts = ram.parts else { return nil }
        let gibibyte = RAMRules.gibibyte
        var held: [(category: StatsCategory, value: Double)] = [(.macOS, Double(parts.wired) / gibibyte), (.compressed, Double(parts.compressed) / gibibyte)]
        if let agents { held.append((.agents, Double(agents.bytes) / gibibyte)) }
        held += apps.compactMap { group in group.memoryBytes.map { (StatsCategory.of(group), Double($0) / gibibyte) } }
        guard let split = StatsSplit(parts: held, total: Double(ram.used) / gibibyte, remainder: .macOS) else { return nil }
        used = ram.used
        self.split = split
        blocks = split.shares.map { share in
            let bytes = UInt64((share.value * gibibyte).rounded())
            var block = RAMBlock(category: share.category, bytes: bytes)
            switch share.category {
            case .agents:
                if let agents { block.note = "\(agents.count) session\(agents.count == 1 ? "" : "s")"; block.tools = agents.tools }
            case .macOS: if parts.wired > 0 { block.note = "Wired \(RAMRules.sizeParts(parts.wired).number) · system apps" }
            default: break
            }
            return block
        }
    }

    static func larger(_ a: AppGroup, _ b: AppGroup) -> Bool {
        let (left, right) = (a.memoryBytes ?? 0, b.memoryBytes ?? 0)
        return left != right ? left > right : a.name.localizedStandardCompare(b.name) == .orderedAscending
    }

    var total: UInt64 { blocks.reduce(0) { $0 + $1.bytes } }
}

/// The live sessions folded into one `Agents · N` (BL3): their summed memory, the tools running, and which are idle (RA3).
struct RAMAgents: Equatable {
    let name: String
    let count: Int
    let tools: [AgentTool]
    let bytes: UInt64
    let idleCount: Int
    let idleBytes: UInt64

    /// `nil` without a live session.
    init?(sessions: [AgentSession]) {
        guard !sessions.isEmpty else { return nil }
        let table = ResourceTable(sessions: sessions, groups: [], processes: [], current: true)
        name = ResourceTable.agentsName(count: sessions.count)
        count = sessions.count
        tools = table.toolsRunning
        bytes = table.agentsUsage?.memoryBytes ?? 0
        // A session whose CPU is unread is neither working nor idle: it is left out of the move, never guessed.
        let idle = sessions.filter { ($0.usage.cpuPercent ?? .infinity) < RAMRules.workingCPU }
        idleCount = idle.count
        idleBytes = idle.reduce(0) { $0 + ($1.usage.memoryBytes ?? 0) }
    }
}

/// RA3: one move of Free up, with what it would give back. Always "about": shared memory makes the figure approximate.
struct RAMFreeUpMove: Identifiable, Equatable {
    enum Subject: Equatable {
        case idleAgents(count: Int, tools: [AgentTool])
        case quit(groupID: String, name: String, icon: StatsRowIcon)
    }

    let subject: Subject
    let bytes: UInt64

    var id: String {
        switch subject {
        case .idleAgents: "idle-agents"
        case .quit(let id, _, _): "quit-\(id)"
        }
    }

    var title: String {
        switch subject {
        case .idleAgents(let count, _): "End \(count) idle agent \(count == 1 ? "session" : "sessions")"
        case .quit(_, let name, _): "Quit \(name)"
        }
    }

    var button: String {
        if case .idleAgents = subject { "Review…" } else { "Quit" }
    }

    var back: String { RAMRules.size(bytes) }
    var spoken: String { "\(title), about \(back) back" }

    /// The largest moves first: idle agent sessions and each application.
    static func moves(apps: [AppGroup], agents: RAMAgents?) -> [RAMFreeUpMove] {
        var all: [RAMFreeUpMove] = []
        if let agents, agents.idleCount > 0, agents.idleBytes > 0 {
            all.append(RAMFreeUpMove(subject: .idleAgents(count: agents.idleCount, tools: agents.tools), bytes: agents.idleBytes))
        }
        for group in apps where group.isApplication {
            guard let bytes = group.memoryBytes, bytes > 0 else { continue }
            all.append(RAMFreeUpMove(subject: .quit(groupID: group.id, name: group.name, icon: group.mark), bytes: bytes))
        }
        let ordered = all.sorted { a, b in a.bytes != b.bytes ? a.bytes > b.bytes : a.title.localizedStandardCompare(b.title) == .orderedAscending }
        return Array(ordered.prefix(RAMRules.moves))
    }
}

/// RA4: one app, or compressed memory, with how fast it grew over the series it has.
struct RAMGrower: Identifiable, Equatable {
    let id: String
    let name: String
    let icon: StatsRowIcon
    /// The app's group; `nil` for compressed memory, which cannot be quit.
    let groupID: String?
    /// Bytes a minute, over the series' real span.
    let perMinute: Double
    let size: UInt64
    let before: UInt64
    /// The real distance between the two readings, never the nominal 5 minutes.
    let span: TimeInterval
    let series: ResourceSeries

    var isGrowing: Bool { perMinute >= RAMRules.growingMBPerMinute * RAMRules.mebibyte }
    var megabytesPerMinute: Int { RAMRules.megabytes(perMinute) }
    /// `410 MB/min`, with the sign of a fall in a calm list.
    var rate: String { "\(perMinute < 0 && megabytesPerMinute > 0 ? "−" : "")\(megabytesPerMinute) MB/min" }
    /// The calm figure without its unit: `+8`, or `−12` for a fall.
    var calmValue: String { "\(perMinute < 0 && megabytesPerMinute > 0 ? "−" : "+")\(megabytesPerMinute)" }
    var calmRate: String { "\(calmValue) MB/min" }
    /// `5 min ago`, or the real stretch when the series is shorter.
    var ago: String { "\(ResourceFormat.span(span)) ago" }
}

/// One name and figure of RA4's single line under the fastest grower (SP100): `Chrome ↑ 36`.
struct RAMAlso: Equatable {
    let name: String
    let value: String
    /// Red while the grower is above the growing threshold; muted in the calm state.
    let rising: Bool
}

enum RAMGrowth: Equatable {
    /// No series has a minute of readings yet: nothing is claimed either way.
    case measuring
    case growing(lead: RAMGrower, runnersUp: [RAMGrower])
    case calm(top: [RAMGrower])

    static func make(apps: [AppGroup], memory: [String: ResourceSeries], compressed: ResourceSeries) -> RAMGrowth {
        var growers = apps.filter(\.isApplication).compactMap { group in
            memory[group.id].flatMap { grower(id: group.id, name: group.name, icon: group.mark, groupID: group.id, series: $0) }
        }
        growers += grower(id: "compressed", name: "Compressed", icon: .none, groupID: nil, series: compressed).map { [$0] } ?? []
        guard !growers.isEmpty else { return .measuring }
        growers.sort { a, b in a.perMinute != b.perMinute ? a.perMinute > b.perMinute : a.name.localizedStandardCompare(b.name) == .orderedAscending }
        if let lead = growers.first, lead.isGrowing { return .growing(lead: lead, runnersUp: Array(growers.dropFirst().prefix(RAMRules.runnersUp))) }
        return .calm(top: Array(growers.prefix(RAMRules.calmListed)))
    }

    /// The line under the lead (`Also: Chrome ↑ 36 · Compressed ↑ 24 MB/min`) or, calm, the top three at muted rates (`Xcode +8 · Chrome +6
    /// · Docker +2 MB/min`): one line, the unit once at its end.
    var also: [RAMAlso] {
        switch self {
        case .measuring: []
        case .growing(_, let runnersUp):
            runnersUp.map { RAMAlso(name: $0.name, value: $0.isGrowing ? "↑ \($0.megabytesPerMinute)" : $0.calmValue, rising: $0.isGrowing) }
        case .calm(let top): top.map { RAMAlso(name: $0.name, value: $0.calmValue, rising: false) }
        }
    }

    static let alsoPrefix = "Also: "
    static let alsoUnit = "MB/min"

    /// The same line as plain text, for VoiceOver and tests.
    var alsoLine: String? {
        let items = also
        guard !items.isEmpty else { return nil }
        var prefix = ""
        if case .growing = self { prefix = Self.alsoPrefix }
        return prefix + items.map { "\($0.name) \($0.value)" }.joined(separator: " · ") + " " + Self.alsoUnit
    }

    private static func grower(id: String, name: String, icon: StatsRowIcon, groupID: String?, series: ResourceSeries) -> RAMGrower? {
        guard case .value(let change) = series.change, change.span > 0, let now = series.latest else { return nil }
        let size = UInt64(max(0, now))
        let before = UInt64(max(0, now - change.delta))
        return RAMGrower(id: id, name: name, icon: icon, groupID: groupID, perMinute: change.delta / change.span * 60, size: size, before: before,
                         span: change.span, series: series)
    }
}

/// RA5: the applications and processes the treemap does not name, as `Others` tiles.
struct RAMOthers: Equatable {
    struct Entry: Equatable {
        let id: String
        let name: String
        let icon: StatsRowIcon
        /// `macOS` for a system app, a command-line tool's folder (CP4).
        var tag: String?
        /// The legend category the tile belongs to (CP9).
        var category = StatsCategory.apps
        /// Same-name processes folded into it (`×N`, SP86).
        var count = 1
        let bytes: UInt64
        let partial: Bool
        /// The 5-minute change in bytes; `nil` until the series spans five minutes (`RAMRules.fullChangeSpan`).
        let change: Double?
    }

    /// Every app with a memory reading, largest first; the page sorts and cuts them for display.
    let entries: [Entry]

    init(apps: [AppGroup], composition: RAMComposition?, memory: [String: ResourceSeries]) {
        let rest = apps.filter { $0.memoryBytes != nil }.sorted(by: RAMComposition.larger)
        entries = rest.map { group in
            var change: Double?
            if case .value(let value)? = memory[group.id]?.change, value.span >= RAMRules.fullChangeSpan { change = value.delta }
            return Entry(id: group.id, name: group.name, icon: group.mark, tag: group.tag, category: .of(group), count: group.folded, bytes: group.memoryBytes ?? 0,
                         partial: group.memoryIsPartial, change: change)
        }
    }

    /// Every tile, in `sort` order; the grid scrolls (SP106). No remainder row (SP92).
    func rows(sort: DenseSort, category: StatsCategory? = nil) -> [DenseRow<String>] {
        DenseRows.sorted(entries(in: category).map(Self.row), by: sort)
    }

    /// The tiles as they stood when a popover opened, in that order (PO1): filtered by `category` as the free grid is, with a
    /// tile's current figures in place of its held ones. A held tile that has left the sample keeps its last figures, so the popover has its
    /// tile to stand beside; it is not in any category, so only the unfiltered grid keeps it.
    func rows(held: [DenseRow<String>], category: StatsCategory? = nil) -> [DenseRow<String>] {
        let current = Dictionary(entries.map { ($0.id, Self.row($0)) }, uniquingKeysWith: { first, _ in first })
        let inCategory = category.map { chosen in Set(entries(in: chosen).map(\.id)) }
        return held.filter { inCategory?.contains($0.id) ?? true }.map { current[$0.id] ?? $0 }
    }

    /// The order a panel holds (PO1), always from the FULL unfiltered list, never from a filtered view: the tiles as the free grid draws them
    /// under `sort`. The category applies on top of it when drawing (`rows(held:category:)`). An explicit change (sort, category) takes it
    /// again; `previous` and `tile` keep the open tile's last row when its process ended and it is no longer in the sample.
    func hold(sort: DenseSort, keeping previous: [DenseRow<String>] = [], tile: String? = nil) -> [DenseRow<String>] {
        var order = rows(sort: sort)
        if let tile, !order.contains(where: { $0.id == tile }), let last = previous.first(where: { $0.id == tile }) { order.append(last) }
        return order
    }

    /// A tile opened that the held order does not have joins its end with its own row.
    func including(_ held: [DenseRow<String>], id: String) -> [DenseRow<String>] {
        guard !held.contains(where: { $0.id == id }), let entry = entries.first(where: { $0.id == id }) else { return held }
        return held + [Self.row(entry)]
    }

    /// The tiles of one category, or every tile for `nil` (a block of `Where it went` filters the grid, as CPU's legend does).
    func entries(in category: StatsCategory?) -> [Entry] {
        category.map { chosen in entries.filter { $0.category == chosen } } ?? entries
    }

    static func row(_ entry: Entry) -> DenseRow<String> {
        DenseRow(id: entry.id, name: entry.name, icon: entry.icon, value: Double(entry.bytes),
                 valueText: CleanSizeMark.floor(entry.partial).write(ResourceTable.rowBytes(entry.bytes)), second: flag(entry.change), tag: entry.tag,
                 count: entry.count)
    }

    /// The tile's flag (SP95): `↑ N MB` in red once the app grew `redChange` or more in 5 minutes; nothing otherwise, and never a false
    /// zero before five minutes of readings. The 5-minute change stays in the panel.
    static func flag(_ change: Double?) -> DenseFigure? {
        guard let change, change >= RAMRules.redChange else { return nil }
        let size = ResourceFormat.bytes(change)
        return DenseFigure(text: "↑ \(size)", tone: .bad, spoken: "up \(size) in 5 minutes, growing fast")
    }
}

/// RA6: the hour as text. No chart: the hour's used line is flat and fails the chart test.
struct RAMHourBand: Equatable {
    enum Used: Equatable {
        case rising(UInt64), falling(UInt64), steady
    }

    enum Content: Equatable {
        /// Hides 1-hour readings when locked.
        case locked
        /// Too little recorded to claim a change.
        case collecting
        case text(used: Used?, peak: (bytes: UInt64, at: Date)?)

        static func == (lhs: Content, rhs: Content) -> Bool {
            switch (lhs, rhs) {
            case (.locked, .locked), (.collecting, .collecting): true
            case let (.text(a, p), .text(b, q)): a == b && p?.bytes == q?.bytes && p?.at == q?.at
            default: false
            }
        }
    }

    /// `Last hour`, or `Last 23 min` while the record is shorter.
    let title: String
    let content: Content

    init(record: MachineRecord, locked: Bool) {
        let samples = record.samples(last: RAMRules.hour).compactMap { sample in sample.memoryUsed.map { (at: sample.at, bytes: $0) } }
        guard !locked else {
            title = "Last hour"
            content = .locked
            return
        }
        guard let first = samples.first, let last = samples.last, last.at.timeIntervalSince(first.at) >= RAMRules.minimumChangeSpan else {
            title = "Last hour"
            content = .collecting
            return
        }
        let span = last.at.timeIntervalSince(first.at)
        title = span >= RAMRules.wholeHour ? "Last hour" : "Last \(ResourceFormat.span(span))"
        let delta = Double(last.bytes) - Double(first.bytes)
        let used: Used = abs(delta) < RAMRules.steadyUsed ? .steady : delta > 0 ? .rising(UInt64(delta)) : .falling(UInt64(-delta))
        let peak = samples.max { $0.bytes < $1.bytes }.map { (bytes: $0.bytes, at: $0.at) }
        content = .text(used: used, peak: peak)
    }
}

/// RA1: the swap's change over the record's last hour, from the first to the last swap reading in it.
enum RAMSwapChange {
    /// `nil` before there is a stretch long enough to claim a change from, and while swap is not recorded (never zero).
    static func reading(record: MachineRecord) -> VerdictChange? {
        let swaps = record.samples(last: RAMRules.hour).compactMap { sample in sample.swapUsed.map { (at: sample.at, bytes: $0) } }
        guard let first = swaps.first, let last = swaps.last, last.at.timeIntervalSince(first.at) >= RAMRules.minimumChangeSpan else { return nil }
        let span = RAMRules.spanText(last.at.timeIntervalSince(first.at))
        let delta = Double(last.bytes) - Double(first.bytes)
        guard abs(delta) >= RAMRules.steadySwap else { return VerdictChange(arrow: nil, text: "no change in \(span)") }
        return VerdictChange(arrow: ChangeArrow(.swap, delta: delta), text: "\(RAMRules.size(UInt64(abs(delta)))) in \(span)")
    }
}

/// Everything RAM's cards say (RA1-RA7), derived once. A state changes what the cards hold, never which cards there are (BL6).
struct RAMCardsModel {
    let phase: OverviewPhase
    let locked: Bool
    let verdict: VerdictContent
    let agents: RAMAgents?
    /// `nil` without the memory breakdown.
    let composition: RAMComposition?
    let freeUp: [RAMFreeUpMove]
    let growth: RAMGrowth
    let others: RAMOthers
    let band: RAMHourBand

    init(_ inputs: RAMCardsInputs) {
        let apps = ResourceTable.withoutSessions(inputs.groups, sessions: inputs.sessions)
        let agents = inputs.locked ? nil : RAMAgents(sessions: inputs.sessions)
        let ram = OverviewRAM(usage: inputs.usage)
        let composition = ram.flatMap { RAMComposition(ram: $0, apps: apps, agents: agents) }
        phase = inputs.phase
        locked = inputs.locked
        self.agents = agents
        self.composition = composition
        freeUp = ram.map { _ in RAMFreeUpMove.moves(apps: apps, agents: agents) } ?? []
        growth = RAMGrowth.make(apps: apps, memory: inputs.appMemory, compressed: inputs.compressed)
        others = RAMOthers(apps: apps, composition: composition, memory: inputs.appMemory)
        band = RAMHourBand(record: inputs.record, locked: inputs.locked)
        verdict = Self.verdict(inputs, ram: ram, apps: apps, agents: agents)
    }

    private static func verdict(_ inputs: RAMCardsInputs, ram: OverviewRAM?, apps: [AppGroup], agents: RAMAgents?) -> VerdictContent {
        let unavailable = PopoverReadings.unavailable
        // Without a sample there is no chip and no swap line: the total already says "—", and a zero is never shown (RA1).
        guard let ram else {
            return VerdictContent(total: unavailable, unit: "", second: VerdictLine([.plain(inputs.phase.word ?? "Unavailable")]))
        }
        let lead = ram.lead
        let swap = inputs.usage?.swapUsedBytes
        var swapReading = VerdictReading(label: "Swap", value: swap.map { RAMRules.size($0) } ?? unavailable)
        if swap != nil, !inputs.locked { swapReading.change = RAMSwapChange.reading(record: inputs.record) }
        let pressure = ram.pressure.map { VerdictBadge(label: "Pressure", word: $0.word, severity: .memory(inputs.usage?.memoryPressure)) }
        return VerdictContent(total: lead.number, unit: lead.unit, second: VerdictLine([.strong("\(RAMRules.size(ram.free)) free or cached")]),
                              sentence: sentence(used: ram.used, apps: apps, agents: agents), badge: pressure, note: swapReading)
    }

    /// Who holds the most: the two largest holders among the applications and the folded agents, and their share of the used memory.
    static func sentence(used: UInt64, apps: [AppGroup], agents: RAMAgents?) -> VerdictLine? {
        var holders = apps.filter(\.isApplication).compactMap { group in group.memoryBytes.map { (name: group.name, bytes: $0, agents: false) } }
        if let agents, agents.bytes > 0 { holders.append((name: "agents", bytes: agents.bytes, agents: true)) }
        holders.sort { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let top = Array(holders.prefix(2))
        guard used > 0, let first = top.first, first.bytes > 0 else { return nil }
        let share = Int((Double(top.reduce(0) { $0 + $1.bytes }) / Double(used) * 100).rounded())
        let names = top.flatMap { [VerdictRun.plain(" and "), VerdictRun.strong($0.name)] }.dropFirst()
        let verb = top.count == 1 && !first.agents ? "holds" : "hold"
        return VerdictLine((top.count == 1 && !first.agents ? [] : [.plain("Your ")]) + names + [.plain(" \(verb) "), .strong("\(share)%"), .plain(" of memory in use.")])
    }
}
