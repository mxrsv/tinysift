import Foundation

/// The two groups Table B lists, in their order on screen.
enum StatsGroup: String, CaseIterable, Sendable {
    case agents = "Agents", apps = "Apps", background = "Background"
}

enum StatsSortKey: String, CaseIterable, Sendable {
    case cpu = "CPU", memory = "Memory", energy = "Energy", name = "Name"
}

/// A chart's time range.
enum StatsRange: String, CaseIterable, Sendable {
    case fiveMinutes = "5m", oneHour = "1h", sixHours = "6h"
}

/// What a row's bar wears: an agent keeps its tool's colour; otherwise only the selected row's bar is blue.
enum StatsBarRole: Equatable, Sendable {
    case data, neutral
    case tool(AgentTool)
}

enum StatsRowIcon: Hashable, Sendable {
    case item(ItemIconSource)
    /// The tool's logo: a session.
    case tool(AgentTool)
    /// The `>_` glyph in the tool's mark colour: an agent's row among apps, or the top of a process tree. Drawn as the tool's
    /// logo where the stats pages are on (BL4, `StatsPagesSwitch.replacesAgentGlyph`).
    case agent(AgentTool)
    /// The logos of the tools running, stacked like avatars: the folded `Agents · N` row (BL3).
    case tools([AgentTool])
    /// A child process has no icon of its own (spec, third round).
    case none
}

/// One row of Table B. `ID` is whatever keeps the row bound to its target: a session id, or a PID with its start time.
struct StatsRow<ID: Hashable>: Identifiable {
    let id: ID
    let name: String
    var sub: String?
    var icon: StatsRowIcon = .none
    /// `nil` shows as unavailable, never as zero.
    var value: String?
    /// The bar's filled share, 0 to 1.
    var share: Double?
    var other: String?
    var tool: AgentTool?
    var group: StatsGroup?
    var pid: Int?
    var repo: String?
    /// Sits below its parent in a process tree.
    var isChild = false
    var metrics: [StatsSortKey: Double] = [:]

    func barRole(selected: Bool) -> StatsBarRole {
        if let tool { return .tool(tool) }
        return selected ? .data : .neutral
    }

    var spoken: String {
        [name, sub, value.map(CleanSizeMark.spoken(written:)) ?? "unavailable", other.map(CleanSizeMark.spoken(written:))].compactMap { $0 }.joined(separator: ", ")
    }

    func matches(_ query: String) -> Bool {
        let wanted = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return true }
        return [name, sub, pid.map(String.init), repo].compactMap { $0 }.contains { $0.localizedCaseInsensitiveContains(wanted) }
    }
}

struct StatsSection<ID: Hashable>: Identifiable {
    /// `nil` is a list without groups, such as one session's processes.
    let group: StatsGroup?
    let rows: [StatsRow<ID>]
    var id: String { group?.rawValue ?? "" }
}

enum StatsTable {
    /// Filters, then groups in screen order. A count is what the search left. `sort` nil keeps the page's order, for a
    /// process tree, where only siblings sort.
    static func sections<ID>(_ rows: [StatsRow<ID>], query: String, sort: StatsSortKey?) -> [StatsSection<ID>] {
        let kept = rows.filter { $0.matches(query) }
        let ordered = sort.map { key in sorted(kept, by: key) } ?? kept
        let ungrouped = ordered.filter { $0.group == nil }
        let groups = StatsGroup.allCases.compactMap { group -> StatsSection<ID>? in
            let inside = ordered.filter { $0.group == group }
            return inside.isEmpty ? nil : StatsSection(group: group, rows: inside)
        }
        return (ungrouped.isEmpty ? [] : [StatsSection(group: nil, rows: ungrouped)]) + groups
    }

    /// Largest first, by name when asked; a row the key could not read goes last, never counted as zero. PID then name
    /// break a tie, so equal rows do not trade places between samples.
    static func sorted<ID>(_ rows: [StatsRow<ID>], by key: StatsSortKey) -> [StatsRow<ID>] {
        rows.sorted { first, second in
            if key == .name {
                let order = first.name.localizedCaseInsensitiveCompare(second.name)
                if order != .orderedSame { return order == .orderedAscending }
            } else {
                let (a, b) = (first.metrics[key], second.metrics[key])
                if a != b {
                    guard let a else { return false }
                    guard let b else { return true }
                    return a > b
                }
            }
            let (a, b) = (first.pid ?? .max, second.pid ?? .max)
            return a != b ? a < b : first.name < second.name
        }
    }

    /// Rows in the order `frozen` names, while a menu is open: a row that has since left is gone, and one that arrived is
    /// appended in its fresh position among the other new rows. Every figure stays the fresh one; only the order holds.
    static func reorder<ID: Hashable>(_ rows: [StatsRow<ID>], following frozen: [ID]) -> [StatsRow<ID>] {
        let place = Dictionary(frozen.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let kept = rows.filter { place[$0.id] != nil }.sorted { place[$0.id, default: 0] < place[$1.id, default: 0] }
        return kept + rows.filter { place[$0.id] == nil }
    }

    /// The next row an arrow key lands on, staying on the ends.
    static func neighbour<ID: Hashable>(of current: ID?, in visible: [ID], movingDown: Bool) -> ID? {
        guard let current, let index = visible.firstIndex(of: current) else { return visible.first }
        return visible[min(max(index + (movingDown ? 1 : -1), 0), visible.count - 1)]
    }
}

/// One window a tool reports, such as its 5-hour or weekly limit. No row exists for a window the tool does not report.
struct AgentLimitWindow: Identifiable, Sendable {
    let label: String
    /// 0 to 100.
    let percentLeft: Double
    /// "1h 40m".
    let resetsIn: String
    /// "14m ago", only once the reading is old enough for the figure to be doubted.
    let age: String?
    /// When the window resets, for a surface that shows the clock time (Overview's `resets 14:30`); `nil` where only the time left is known.
    var resetsAt: Date?

    var id: String { label }
    var leftShare: Double { min(max(percentLeft, 0), 100) / 100 }
    var percentText: String { String(Int(leftShare * 100 + 0.5)) }
    /// What sits beside the number: the reset time, then the reading's age when it has one.
    var resetLine: String { "resets in \(resetsIn)" + (age.map { " · \($0)" } ?? "") }

    func spoken(tool: AgentTool) -> String {
        "\(tool.displayName), \(label), \(percentText) percent left, resets in \(resetsIn)" + (age.map { ", read \($0)" } ?? "")
    }

    /// A reading younger than this shows no age.
    static let ageShownAfter: TimeInterval = 120

    init(label: String, percentLeft: Double, resetsIn: String, age: String? = nil) {
        self.label = label
        self.percentLeft = percentLeft
        self.resetsIn = resetsIn
        self.age = age
    }

    init(_ window: AgentLimitReading.Window, readingAge: TimeInterval, at now: Date) {
        self.init(label: Self.label(minutes: window.minutes), percentLeft: 100 - window.usedPercent,
                  resetsIn: Self.resetText(window.resetsAt.timeIntervalSince(now)), age: Self.ageText(readingAge))
        resetsAt = window.resetsAt
    }

    static func label(minutes: Int) -> String {
        switch minutes {
        case 300: "5-hour"
        case 10080: "Weekly"
        default: "\(minutes) min"
        }
    }

    /// "12m", "1h 40m", "5d 3h". Rounds up, so a window that has not reset never reads as zero.
    static func resetText(_ seconds: TimeInterval) -> String {
        let minutes = max(Int((seconds / 60).rounded(.up)), 1)
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return minutes % 60 == 0 ? "\(hours)h" : "\(hours)h \(minutes % 60)m" }
        return hours % 24 == 0 ? "\(hours / 24)d" : "\(hours / 24)d \(hours % 24)h"
    }

    static func ageText(_ seconds: TimeInterval) -> String? {
        guard seconds >= ageShownAfter else { return nil }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes)m ago" }
        return minutes < 1440 ? "\(minutes / 60)h ago" : "\(minutes / 1440)d ago"
    }
}

/// One tool's tile. A tool with no reading, or whose windows have all reset, has no tile: nothing is invented for it. A shape
/// this build cannot read has a tile that says so and shows no number.
struct AgentLimitTile: Identifiable, Sendable {
    enum Content: Sendable {
        case windows([AgentLimitWindow])
        case unavailable
        /// Claude Code is here and the tap is not: asks once, then shrinks to a button. `hidesHints`: the user has no status
        /// line yet, and Claude Code hides its footer hints once one is set, which the question must say.
        case offer(collapsed: Bool, hidesHints: Bool)
        /// The tap is in; the first figures come with Claude Code's next reply.
        case waiting
    }

    /// What the tile's buttons ask for: the offer's two, and `Turn off` beside figures the tap wrote.
    enum Action: Sendable { case turnOn, notNow, turnOff }

    let tool: AgentTool
    let content: Content
    /// TinySift's tap is in the tool's settings, so the tile can take it out again.
    var removable = false
    /// Why the last change to the tool's setup changed nothing; shown under the content.
    var note: String?
    var id: AgentTool { tool }

    var spoken: String {
        switch content {
        case .windows(let windows): windows.map { $0.spoken(tool: tool) }.joined(separator: ". ")
        case .unavailable: "\(tool.displayName) limits unavailable"
        case .offer: "\(tool.displayName) limits are not shown yet"
        case .waiting: "\(tool.displayName) limits are waiting for its next reply"
        }
    }
}

/// The inits sit outside the struct so the memberwise `init(tool:content:removable:note:)` stays.
extension AgentLimitTile {
    init(tool: AgentTool, windows: [AgentLimitWindow]) { self.init(tool: tool, content: .windows(windows)) }

    init?(tool: AgentTool, outcome: AgentLimitOutcome, at now: Date) {
        switch outcome {
        case .noReading:
            return nil
        case .unrecognised:
            self.init(tool: tool, content: .unavailable)
        case .reading(let reading):
            guard let current = reading.current(at: now) else { return nil }
            self.init(tool: tool, content: .windows(current.windows.map { AgentLimitWindow($0, readingAge: reading.age(at: now), at: now) }))
        }
    }
}

/// What the always-visible pane says about the selected row.
struct StatsDetail {
    struct Fact: Identifiable {
        let label: String, value: String
        /// Set in the monospaced face: a path or repo.
        var isPath = false
        var id: String { label }
    }

    let title: String
    var icon: StatsRowIcon = .none
    /// `nil` shows as unavailable.
    var number: String?
    var unit = ""
    /// A floor when the number is a lower bound: the pane draws a `+` after the unit.
    var mark = CleanSizeMark.exact
    /// What the number is a share of: "of one core".
    var unitLine = ""
    var facts: [Fact] = []
}
