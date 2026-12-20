import Foundation
import TinyEngine

// What the board's Processes sheet shows (spec 2026-12-13-widget-board, track B: D27, D53, D67, D99 to D101, D127, D218 to D227; renders
// "TinySift — Processes Sheet", "— Memory" and "— Detail"). The CPU and Memory popovers' `Show all processes` opens it on the popover's
// measure. Logic only, so the checks compile it; `BoardProcessesSheetView.swift` draws it. Every figure is one today's CPU and Memory
// pages write, from the same rows, readings and panel models: nothing here is a measurement of its own.
//
// Public API
//   BoardProcessesSheet            the words, the header caption, the filter and sort of the table, the Last 5 min sort key
//   BoardProcessesLane             the measure's lane: figure, caption, the line, its axis with `Since HH:MM` at its left end
//   BoardProcessesBreakdown        CPU's apps, agents, macOS and idle; Memory's apps, compressed, macOS and free (D101)
//   BoardProcessesLevel            an app's or a session's level: today's panel model with both CPU and Memory on every process (D223)

enum BoardProcessesSheet {
    static let title = "Processes"
    static let filterPrompt = "Filter processes"
    static let noMatches = "No matches"
    /// The Breakdown bar with no parts yet: before the first sample, or when macOS gives no split.
    static let noBreakdown = "Breakdown not available"
    static let processColumn = "Process"
    static let lastColumn = "Last 5 min"
    static let processesHeading = "Processes"
    static let portsHeading = "Ports"
    static let cpuColumn = "CPU"
    static let memoryColumn = "Memory"

    /// The header's second line: `182 processes · updated 12 s ago`; the sample's absence in its place (`Collecting…`, `Unavailable`).
    static func caption(count: Int?, sampledAt: Date?, now: Date, waiting: String?) -> String {
        if let waiting { return waiting }
        let counted = count.map { ResourceFormat.processes($0) }
        let age = sampledAt.map { "updated \(LookProcessTableWords.age(max(0, now.timeIntervalSince($0))))" }
        return [counted, age].compactMap { $0 }.joined(separator: " · ")
    }

    /// The measure's column title, and the chip of a tab.
    static func columnTitle(_ kind: BoardPopoverKind) -> String { kind == .cpu ? cpuColumn : memoryColumn }

    /// The segmented control's two steps.
    static func measures() -> [(kind: BoardPopoverKind, title: String)] { [(.cpu, cpuColumn), (.memory, memoryColumn)] }

    // MARK: Table

    /// What sorts the `Last 5 min` column (D99's "Last 5 min each sort"): the mean of the row's trend, every row on one scale. Today's
    /// column is a line that does not sort; the sheet's header sorts it, so a figure stands for the line.
    static func withTrendSort(_ rows: [LookTableRow]) -> [LookTableRow] {
        rows.map { row in
            guard case .trend(let samples) = row.last, !samples.isEmpty else { return row }
            var sorted = row
            sorted.lastValue = samples.reduce(0, +) / Double(samples.count)
            return sorted
        }
    }

    /// The kind chip a sheet keeps: a kind that has no row any more filters nothing (`Tools` and `Other` show only while present).
    static func effectiveTab(_ tab: StatsCategory?, in rows: [LookTableRow]) -> StatsCategory? {
        tab.flatMap { LookTableRows.tabs(rows).contains($0) ? $0 : nil }
    }

    /// The chips (D93's frame, D225): `All`, then the kinds `LookTableRows.tabs` lists; the selected one System Blue; no counts.
    static func chips(_ rows: [LookTableRow], tab: StatsCategory?) -> [BoardToolChip] {
        let selected = effectiveTab(tab, in: rows)
        return LookTableRows.tabs(rows).map { kind in
            BoardToolChip(id: kind?.rawValue ?? "all", title: kind?.title ?? "All", selected: kind == selected)
        }
    }

    static func tab(forChip id: String) -> StatsCategory? { StatsCategory(rawValue: id) }

    /// The rows the table draws: the kind, then the name filter, then the sort.
    static func shown(_ rows: [LookTableRow], tab: StatsCategory?, query: String, sort: LookTableSort) -> [LookTableRow] {
        let kind = effectiveTab(tab, in: rows)
        let ofKind = kind.map { kind in rows.filter { $0.category == kind } } ?? rows
        return sort.apply(to: LookTableFilter.matching(ofKind, query: query))
    }

    enum Empty: Equatable {
        /// No sample yet: `Collecting…`, or `Unavailable` when the read failed (`AppState.unsampledWords`).
        case waiting(String)
        /// A typed filter that holds no row.
        case noMatches
        /// A kind with no row: `No apps in Agents` (today's table's words).
        case none(String)

        var text: String {
            switch self {
            case .waiting(let words): words
            case .noMatches: BoardProcessesSheet.noMatches
            case .none(let words): words
            }
        }
    }

    static func empty(shown: [LookTableRow], all: [LookTableRow], tab: StatsCategory?, query: String, waiting: String?) -> Empty? {
        if let waiting { return .waiting(waiting) }
        guard shown.isEmpty else { return nil }
        if LookTableFilter.isActive(query) { return .noMatches }
        return .none(effectiveTab(tab, in: all).map { "No apps in \($0.title)" } ?? "No apps")
    }

    /// A sort header's next sort (D99: a second click reverses). The measure column is `.main`.
    static func sort(_ current: LookTableSort, picking key: LookTableSort.Key) -> LookTableSort { current.picking(key) }

    /// A header's spoken name with its direction, for VoiceOver and the tooltip.
    static func sortHelp(title: String, sorted: Bool, ascending: Bool) -> String {
        sorted ? "Sorted by \(title), \(ascending ? "least" : "most") first. Sort the other way" : "Sort by \(title)"
    }

    /// The line under a table row's name (D227, the approved render): an agent session `Agent · 3 processes`, a macOS process `macOS`, an
    /// app its process count (nothing for one process), as `LookTableRow.secondLine` writes it for the pages' tables.
    static func subline(_ row: LookTableRow) -> String? {
        switch row.category {
        case .agents: "Agent · \(ResourceFormat.processes(row.processes))"
        case .macOS: row.note ?? "macOS"
        case .apps, .tools, .other, .compressed: row.secondLine
        }
    }

    /// What lights after a pointer enters or leaves `part`'s bar segment, legend entry or a row of that part (DESIGN.md › Board, both
    /// directions): entering lights it; leaving clears it only if it is still the one lit, so a pointer that moved on to another part keeps
    /// that part's light.
    static func lighting(_ current: StatsCategory?, part: StatsCategory?, inside: Bool) -> StatsCategory? {
        inside ? part : (current == part ? nil : current)
    }

    /// The breakdown part a row's hover lights, and the rows a part lights (DESIGN.md › Board): CPU's macOS part holds the tools and the
    /// other processes, as `LookBreakdown.cpu` folds them.
    static func part(of category: StatsCategory, measure: BoardPopoverKind) -> StatsCategory {
        guard measure == .cpu else { return category }
        switch category {
        case .tools, .other, .compressed: return .macOS
        case .apps, .agents, .macOS: return category
        }
    }
}

// MARK: Lane

/// The lane above the table (D218): the measure's figure and caption (the lane ends on the header's figure), the line over the picked
/// range, and its axis, `Since HH:MM` at the left end while the history is shorter than the range, `Now` at the right.
struct BoardProcessesLane: Equatable {
    /// The figure, or the state in its place: `Collecting…` before the first reading, `Unavailable` when it could not be read.
    let figure: String
    /// True when `figure` is a state, not a reading.
    let isState: Bool
    /// `4.3 of 12 cores · Normal`, `70% of 16 GB · Pressure normal`.
    let caption: String?
    /// `Thermal state Serious` while the Mac is hot (menubar-toasts T11), CPU only.
    let heat: BoardCPUPopover.Heat?
    let line: LookLine
    let axis: [String]
    /// The words over an empty chart.
    let note: String?

    static func make(_ kind: BoardPopoverKind, usage: FfiSystemUsage?, sampling: Bool, line: LookLine, span: TimeInterval, since: Date?,
                     thermal: ThermalLevel = .nominal) -> BoardProcessesLane {
        let reading: LookReading
        let status: LookPageStatus?
        switch kind {
        case .cpu:
            reading = LookOverviewModel.cpu(usage, line: line)
            status = LookRegionStatus.cpu(reading)
        case .memory:
            let (memory, pressure) = LookMemoryModel.reading(usage, line: line)
            reading = memory
            status = LookRegionStatus.memory(memory, pressure: pressure)
        }
        let figure = reading.figure
        let state = reading.unavailable || (figure == nil && !sampling) ? LookRegionStatus.unavailable : LookRegionStatus.collecting
        let caption = figure == nil ? nil : [reading.second, status?.text].compactMap { $0 }.joined(separator: " · ")
        let heat: BoardCPUPopover.Heat? = {
            let severity = ActiveWarnings.severity(of: thermal)
            return kind == .cpu && MenuBarToastSwitch.isOn && severity != .normal ? BoardCPUPopover.Heat(word: thermal.word, severity: severity) : nil
        }()
        return BoardProcessesLane(figure: figure ?? state, isState: figure == nil, caption: caption?.isEmpty == true ? nil : caption, heat: heat,
                                  line: line, axis: axis(span: span, since: since, empty: line.isEmpty), note: line.isEmpty ? state : nil)
    }

    /// The labels under the chart: today's ticks (`LookLaneAxis.relative`) with `Since HH:MM` for the first while the history is shorter
    /// than the range. Switching measures moves nothing: the range control's row holds no line under it.
    static func axis(span: TimeInterval, since: Date?, empty: Bool) -> [String] {
        guard !empty else { return [] }
        var labels = LookLaneAxis.relative(span: span)
        if let since, !labels.isEmpty { labels[0] = sinceText(since) }
        return labels
    }

    static func sinceText(_ date: Date) -> String { "Since \(date.formatted(date: .omitted, time: .shortened))" }
}

// MARK: Breakdown

/// The Breakdown as one bar and a one-line legend (D218, D101, D224).
struct BoardProcessesBreakdown: Equatable {
    struct Part: Identifiable, Equatable {
        let name: String
        let figure: String
        /// 0 to 1 of the whole.
        let share: Double
        /// The solid tint of `Board.cpuParts` or `Board.memoryParts`; nil for the rest (idle, free), which keeps the track's fill.
        let tint: Int?
        /// The kind of rows it holds, for the hover that lights both.
        let category: StatsCategory?
        var id: String { name }
        var spoken: String { "\(name) \(figure)" }
    }

    let parts: [Part]

    var spoken: String { parts.map(\.spoken).joined(separator: ", ") }

    /// CPU: apps, agents, macOS and idle from the rows' kinds (`LookCPUModel.breakdown`); none while the list's total is unread.
    static func cpu(_ breakdown: LookBreakdown?) -> BoardProcessesBreakdown {
        guard let breakdown else { return BoardProcessesBreakdown(parts: []) }
        let categories: [String: StatsCategory] = [StatsCategory.apps.title: .apps, StatsCategory.agents.title: .agents,
                                                   StatsCategory.macOS.title: .macOS]
        var tint = 0
        return BoardProcessesBreakdown(parts: breakdown.parts.map { part in
            defer { if !part.isRest { tint += 1 } }
            return Part(name: part.name, figure: ResourceFormat.percent(Double(part.percent)), share: part.share,
                        tint: part.isRest ? nil : tint, category: categories[part.name])
        })
    }

    /// Memory: D53's three parts plus free, so the parts add up to the whole RAM and equal the popover's. None when macOS did not split
    /// the used figure.
    static func memory(usage: FfiSystemUsage?) -> BoardProcessesBreakdown {
        guard let ram = OverviewRAM(usage: usage), let split = ram.parts else { return BoardProcessesBreakdown(parts: []) }
        let whole = Double(max(ram.total, 1))
        let parts = BoardMemoryPopover.parts(split)
        return BoardProcessesBreakdown(parts: parts.enumerated().map { index, part in
            Part(name: part.title, figure: part.size, share: Double(part.bytes) / whole, tint: index, category: part.category)
        } + [Part(name: "Free", figure: OverviewRAM.text(ram.free), share: Double(ram.free) / whole, tint: nil, category: nil)])
    }
}

// MARK: Level

/// An app's or a session's level (D99, D219, D220, D222, D223): the panel model today's pages build, with each process row's CPU and
/// Memory both read from the same live reads. The kind groups keep their order (the sheet's measure) and open inside their row.
struct BoardProcessesLevel: Equatable {
    /// A figure with its floor mark, `—` when unread.
    struct Figure: Equatable {
        let text: String
        var mark = CleanSizeMark.exact
        var spoken: String { [mark.spokenLead, text].filter { !$0.isEmpty }.joined(separator: " ") }
        static let unread = Figure(text: PopoverReadings.unavailable)
    }

    struct Child: Identifiable, Equatable {
        let line: StatsDetailLine
        let cpu: Figure
        let memory: Figure
        var id: ProcessIdentity { line.identity }
    }

    struct Row: Identifiable, Equatable {
        let source: ProcessDetailRow
        let cpu: Figure
        let memory: Figure
        let children: [Child]
        var id: ProcessKindGroup.Key { source.key }
        var isGroup: Bool { source.count > 1 }
    }

    let model: ProcessDetailClustersModel
    private(set) var rows: [Row]
    /// The sheet's measure, which orders the rows.
    let measure: BoardPopoverKind
    /// The crumb's last step: an app's name, an agent session's `<Tool · folder>`.
    let crumb: String

    var title: String { model.title }

    /// The level with its rows in the order they had when the pointer entered (`[I 4]`, D219), each open group's processes too; a row that
    /// appeared since goes after them in the measure's order and one that left is gone. `nil` is the measure's order.
    func holding(_ held: ProcessDetailHeldOrder?) -> BoardProcessesLevel {
        guard let held else { return self }
        var level = self
        level.rows = ProcessKindGroups.holding(rows, key: \.id, order: held.rows).map { row in
            Row(source: row.source, cpu: row.cpu, memory: row.memory,
                children: ProcessKindGroups.holding(row.children, key: \.id, order: held.children[row.id]))
        }
        return level
    }

    /// The order `holding` keeps: the rows as drawn now.
    var order: ProcessDetailHeldOrder {
        ProcessDetailHeldOrder(rows: rows.map(\.id), children: Dictionary(rows.map { ($0.id, $0.children.map(\.id)) }, uniquingKeysWith: { first, _ in first }))
    }

    /// `Quit` and `Force Quit` (or their `all N` forms) in the footer, in `strong`'s order: Force Quit first.
    var forceQuit: StatsDetailAction? { model.strong.first { Self.isForce($0) } }
    var quit: StatsDetailAction? { model.strong.first { !Self.isForce($0) } }
    var quiet: [StatsDetailAction] { model.quiet }

    private static func isForce(_ action: StatsDetailAction) -> Bool {
        switch action {
        case .forceQuit, .forceQuitAll: true
        default: false
        }
    }

    init(model: ProcessDetailClustersModel, readings: [ProcessIdentity: FfiProcessInfo], measure: BoardPopoverKind, crumb: String) {
        self.model = model
        self.measure = measure
        self.crumb = crumb
        rows = model.rows.map { row in
            let lines = row.line.map { [$0] } ?? row.children.map(\.line)
            let children = row.children.map { child in
                Child(line: child.line, cpu: Self.cpu([child.line], readings), memory: Self.memory([child.line], readings))
            }
            return Row(source: row, cpu: Self.cpu(lines, readings), memory: Self.memory(lines, readings), children: children)
        }
    }

    /// The processes' CPU added up, a share of one core as today's panel writes it (`ProcessPopoverModel.cpuFigure`); a floor when some
    /// could not be read.
    static func cpu(_ lines: [StatsDetailLine], _ readings: [ProcessIdentity: FfiProcessInfo]) -> Figure {
        let values = lines.compactMap { readings[$0.identity].flatMap(AgentsFormat.cpu) }
        guard !values.isEmpty else { return .unread }
        return Figure(text: "\(ProcessPopoverModel.cpuFigure(values.reduce(0, +)))%", mark: .floor(values.count < lines.count))
    }

    static func memory(_ lines: [StatsDetailLine], _ readings: [ProcessIdentity: FfiProcessInfo]) -> Figure {
        let values = lines.compactMap { readings[$0.identity]?.memoryBytes }
        guard !values.isEmpty else { return .unread }
        return Figure(text: ProcessDetailClustersModel.memoryText(Double(values.reduce(0, +))), mark: .floor(values.count < lines.count))
    }
}

/// Which footer buttons a level offers, and how they read (D219, D226): Force Quit takes the destructive fill, Quit the blue button, and
/// neither label ends in `…`, since both ask through `ConfirmDialog`.
enum BoardProcessesFooter {
    static func label(_ action: StatsDetailAction, title: String) -> String {
        switch action {
        case .quit, .forceQuit, .revealInFinder, .openFolder, .endSession: "\(action.title) \(title)"
        case .copyPath: "Copy path of \(title)"
        case .quitAll(let count), .forceQuitAll(let count): "\(action.title) \(title) processes, \(count) of them"
        case .endAll(let count): "End all \(count) idle sessions in \(title)"
        }
    }
}
