import Foundation
import TinyEngine

// What the board's CPU and Memory popovers show (spec 2026-12-13-widget-board, step 3: D22, D27, D53). Logic types only: `BoardPopover`
// draws them, and the checks feed them without a view.
//
// Public API
//   BoardPopoverKind        which popover a SYSTEM tile opens: CPU's, or Memory's
//   BoardPopoverRow         one of the top five apps: its icon, name and figure, and whether its Quit shows
//   BoardCPUPopover         CPU: the figure and caption with the hour's peak, the chip, the last hour's line, the load, the top five
//   BoardMemoryPopover      Memory: the figure and caption with swap, the pressure, "Where it went" in three parts, the top five
//   BoardPopoverQuit        a row's Quit, through the app's own confirmation (`AppQuitControl`)

/// Which popover a SYSTEM tile opens (D27).
enum BoardPopoverKind: String, Equatable, Sendable {
    case cpu, memory

    /// The page the sidebar window draws for this popover's measure; on the board "Show all processes" opens the Processes sheet instead (D99).
    var page: AppState.Screen {
        switch self {
        case .cpu: .cpu
        case .memory: .memory
        }
    }
}

/// One row of a popover's top five apps (D27): an app or an agent session, as the CPU or Memory page ranks it.
struct BoardPopoverRow: Equatable, Identifiable {
    let id: String
    let name: String
    let icon: StatsRowIcon
    /// The row's figure in the page's words (`12.4%`, `3.1 GB`); `—` when unread, never zero.
    let figure: String
    /// An app shows Quit on hover; an agent session does not (its processes are quit one by one, in the full list), nor does TinySift itself.
    let quits: Bool

    var spoken: String { "\(name), \(figure)" }

    static let unread = "—"
    /// How many rows a popover lists (D27).
    static let count = 5

    /// The first five rows of a page's table (`LookTableRows.byCPU` or `byMemory`) that are apps or agent sessions: macOS's own
    /// processes and background tools stay in the full list. `sessions` are the agent sessions' row ids.
    static func top(_ rows: [LookTableRow], sessions: Set<String>, own: String = ownBundle) -> [BoardPopoverRow] {
        rows.filter { $0.category == .apps || $0.category == .agents }.prefix(count).map { row in
            BoardPopoverRow(id: row.id, name: row.name, icon: row.icon, figure: row.figure.map { row.figureMark.write($0) } ?? unread,
                            quits: !sessions.contains(row.id) && !isThisApp(row.icon, own: own))
        }
    }

    static var ownBundle: String { Bundle.main.bundleURL.path }

    /// TinySift cannot quit itself from its own list (`AppQuit` refuses it), so its row offers no Quit.
    static func isThisApp(_ icon: StatsRowIcon, own: String = ownBundle) -> Bool {
        if case .item(.app(let bundle)) = icon { bundle.path == own } else { false }
    }
}

/// The CPU popover (D27): `36%` over `4.3 of 12 cores · peak 82% in the last hour`, the chip's name, the last hour's usage as a cyan line
/// from the machine record, the load averages, and the top five apps by CPU.
struct BoardCPUPopover: Equatable {
    /// The figure and the tile's caption, or the tile's state (`Collecting…`, `Unavailable`) with no figure.
    let tile: BoardTileContent
    let caption: String?
    /// `Apple M4 Pro`; nil when macOS did not say.
    let chip: String?
    /// The last hour, 0 to 100% of the Mac (`LookOverviewModel.cpuLine`).
    let line: LookLine
    /// The line's two ends: `60 min ago` (or less while the record is younger) and `Now`; empty with no line.
    let axis: [String]
    /// `Load 3.2 / 2.8 / 2.5`: the 1, 5 and 15 minute load averages.
    let load: String?
    let rows: [BoardPopoverRow]
    /// Before the first process sample, what the rows' place says instead (`AppState.unsampledWords`).
    let waiting: String?
    /// `Thermal state Serious` while the Mac is hot, so a hot Mac's toast opens where its state shows (menubar-toasts T11); nil while
    /// it is not.
    let heat: Heat?
    /// The range control under the chart; nil while the app history is off (D372).
    var ranges: AppHistoryRanges?
    /// The moment picked on the chart: the figure and the apps are its own, not now's.
    var moment: AppHistoryMoment?

    struct Heat: Equatable {
        let word: String
        let severity: Severity
    }

    init(usage: FfiSystemUsage?, sampling: Bool, line: LookLine, span: TimeInterval, rows: [BoardPopoverRow], waiting: String?,
         thermal: ThermalLevel = .nominal, quarterly: Bool = false) {
        tile = BoardSystem.cpu(usage, missing: sampling ? .warming : .unavailable)
        let severity = ActiveWarnings.severity(of: thermal)
        heat = severity != .normal ? Heat(word: thermal.word, severity: severity) : nil
        self.line = line
        self.rows = rows
        self.waiting = waiting
        chip = usage?.cpuBrand?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        axis = AppHistoryWords.axis(span: span, empty: line.isEmpty)
        load = usage?.loadAverage.map { average in
            "Load " + [average.one, average.five, average.fifteen].map { ResourceFormat.decimal($0, digits: 1) }.joined(separator: " / ")
        }
        let peak = line.runs.joined().map(\.value).max().map { ResourceFormat.percent(min(max($0, 0), 100)) }
        // Over the week a reading is a quarter of an hour's mean, whose highest is not the peak.
        let highest = quarterly ? "busiest 15 min" : "peak"
        caption = [tile.caption, peak.map { "\(highest) \($0) \(Self.within(span))" }].compactMap { $0 }.joined(separator: " · ").nonEmpty
    }

    /// What the empty chart says: `Collecting…` while the first readings come in, `Unavailable` when they could not be read, as the
    /// tile says (D38); nil once the line has a sample.
    var chartNote: String? {
        guard line.isEmpty else { return nil }
        if case .unavailable = tile.state { return LookRegionStatus.unavailable }
        return LookRegionStatus.collecting
    }

    /// `in the last hour`, or the minutes the record holds while it is younger than an hour; a longer chart says its own hours or days.
    static func within(_ span: TimeInterval) -> String {
        let minutes = Int((span / 60).rounded())
        if minutes >= 2 * 24 * 60 { return "in the last \(Int((span / AppHistoryRecord.day).rounded())) days" }
        if minutes >= 90 { return "in the last \(Int((span / 3600).rounded())) hours" }
        return minutes >= 59 || minutes < 1 ? "in the last hour" : "in the last \(minutes) min"
    }
}

/// The Memory popover (D27, D53): `14.8 GB` over `62% of 24 GB · 1.2 GB swap`, the pressure word, "Where it went" as one bar of three
/// parts that add up to the used figure, and the top five apps by memory.
struct BoardMemoryPopover: Equatable {
    /// One part of "Where it went" (D53): apps, compressed, and macOS (the wired memory the Memory page already calls macOS).
    struct Part: Equatable, Identifiable {
        let category: StatsCategory
        let bytes: UInt64

        var id: StatsCategory { category }
        var title: String { category.title }
        var size: String { OverviewRAM.text(bytes) }
    }

    let tile: BoardTileContent
    let caption: String?
    /// `Pressure: Normal`; nil when macOS did not report it.
    let pressure: String?
    /// Empty when macOS did not split the used figure.
    let parts: [Part]
    let rows: [BoardPopoverRow]
    let waiting: String?
    /// The chart over the figure's range and its two ends; nil while the app history is off (D372).
    var chart: Chart?
    /// What grew since memory was at its lowest in the range; the rows are then these apps and not the largest.
    var growth: AppHistoryGrowth?

    var fullCaption: String? { [caption, growth?.caption].compactMap { $0 }.joined(separator: " · ").nonEmpty }

    struct Chart: Equatable {
        let line: LookLine
        let axis: [String]
        let ranges: AppHistoryRanges
    }

    init(usage: FfiSystemUsage?, sampling: Bool, rows: [BoardPopoverRow], waiting: String?) {
        tile = BoardSystem.memory(usage, missing: sampling ? .warming : .unavailable)
        self.rows = rows
        self.waiting = waiting
        pressure = usage?.memoryPressure.map { "Pressure: \(LookMemoryModel.word(Severity.memory($0)))" }
        let swap: String? = usage.flatMap { usage in
            guard let used = usage.swapUsedBytes, let total = usage.swapTotalBytes else { return nil }
            return total == 0 ? "no swap in use" : "\(OverviewRAM.text(used)) swap"
        }
        caption = tile.figure == nil ? nil : [tile.caption, swap].compactMap { $0 }.joined(separator: " · ").nonEmpty
        parts = OverviewRAM(usage: usage)?.parts.map(Self.parts) ?? []
    }

    /// D53's three parts, in the bar's order; core's split already sums to the used figure, so nothing is a remainder.
    static func parts(_ split: OverviewMemoryParts) -> [Part] {
        [Part(category: .apps, bytes: split.apps), Part(category: .compressed, bytes: split.compressed),
         Part(category: .macOS, bytes: split.wired)]
    }

    var partsTotal: UInt64 { parts.reduce(0) { $0 + $1.bytes } }

    /// What VoiceOver says for the bar: each part's name and size.
    var spokenParts: String { parts.map { "\($0.title) \($0.size)" }.joined(separator: ", ") }
}

/// A popover row's Quit (D27, AC8): the app's group now, asked through the window's own confirmation (`AppQuitControl`, `ActionState`),
/// never a quit of its own. A row whose app has left since the popover drew it does nothing.
@MainActor enum BoardPopoverQuit {
    static func quit(_ id: String, groups: [AppGroup], actions: ActionState,
                     resolve: @escaping AppQuitControl.Resolve = AppQuitControl.live) async -> AppQuitResult? {
        guard let group = groups.first(where: { $0.id == id }) else { return nil }
        return await AppQuitControl.quit(group, actions: actions, resolve: resolve)
    }
}

extension String {
    fileprivate var nonEmpty: String? { isEmpty ? nil : self }
}
