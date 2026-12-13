import AppKit
import CoreGraphics
import Foundation
import TinyEngine

/// One row of a new-look app table (NL-F30 to NL-F32): an app group, an agent session or a background process, with the sorted
/// figure and its bar, and the last column.
struct LookTableRow: Identifiable, Equatable {
    enum Last: Equatable {
        case text(String?)
        /// CPU's `Last 5 min` `[I 37]`: the app's last five minutes, every row on one scale (0 to 1).
        case trend([Double])
        /// A disclosure chevron: Applications' Updates list (NL-F44).
        case chevron
    }

    let id: String
    let name: String
    /// `N processes` under the name; left out for one process (DS62, DS27).
    let processes: Int
    let icon: StatsRowIcon
    let category: StatsCategory
    /// The sorted measure's text without its mark; nil reads `—`, never zero.
    let figure: String?
    /// The bar's length, 0 to 1.
    let share: Double?
    let last: Last
    /// What the row ranks by.
    let value: Double
    /// The last column's figure, for sorting by it (`[I 21]`); nil when unread or a line.
    var lastValue: Double?
    /// What the table ranks by: the figure as the row shows it (CPU to one decimal), so the order and the column always agree; nil
    /// ranks by `value`.
    var rank: Double?
    /// A floor when part of the figure could not be read: the table draws a `+` after it (SM1).
    var figureMark = CleanSizeMark.exact
    /// The same for a text in the last column.
    var lastMark = CleanSizeMark.exact
    /// A `Running` chip beside the name (Applications, NL-F41).
    var running = false
    /// A quiet line under the name in place of the process count: `Installed with Homebrew` (NL-F41).
    var note: String?

    /// The rank key: the shown figure, `value` without one; unread (-1) ranks last.
    var rankKey: Double { rank ?? value }

    var processLine: String? { processes > 1 ? ResourceFormat.processes(processes) : nil }

    /// The line under the name: the row's note, else its process count.
    var secondLine: String? { note ?? processLine }

    var spoken: String {
        let lastText: String? = switch last {
        case .text(let text): text
        case .trend, .chevron: nil
        }
        let figureText = figure.map { [figureMark.spokenLead, $0].filter { !$0.isEmpty }.joined(separator: " ") }
        let lastSpoken = lastText.map { [lastMark.spokenLead, $0].filter { !$0.isEmpty }.joined(separator: " ") }
        return [name, running ? "running" : nil, secondLine, figureText ?? "unavailable", lastSpoken].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The columns' titles (NL-F31: never `Threads`, `PID` or `Processes`).
struct LookTableColumns: Equatable {
    var name = "Process"
    let main: String
    /// nil: no last column (Memory, DS79).
    let last: String?
    /// The last column has a figure to sort by; `Last 5 min` is a line and does not sort.
    var sortsLast = true
    /// The main figure's width: a percent fits the mock's 46; a memory figure with its unit (`942.1 MB`) needs more.
    var figureWidth = LookTableLayout.figureWidth
    /// The main column draws a bar beside its figure; Updates' versions have none (NL-F44).
    var hasBar = true
    var barWidth = Theme.LookSize.tableBarWidth
    var lastWidth = LookTableLayout.lastWidth
    /// Applications (mock `dd-apps`): the main column is as wide as its figure and bar, and the name's column takes the rest; else the
    /// two share the room 1.3 : 1 and the main column sits midway (NL-U21).
    var fixedMain = false
    /// The main column's bar and the last column's line: the page's category tone (LV-C2), or `neutralMark` (mock `.nbar`).
    var barColor = Theme.Look.neutralMark

    static let memoryFigureWidth: CGFloat = 62

    /// The main column's fixed width, nil when it shares the room.
    var mainWidth: CGFloat? { fixedMain ? figureWidth + (hasBar ? LookTableLayout.columnGap + barWidth : 0) : nil }
}

/// The rows of the new look's app tables (NL-F30 to NL-F37): app groups and agent sessions, ranked by the figure each row shows
/// (`LookRowOrder.ranked`), filtered by a kind. A logic type: the checks read it.
enum LookTableRows {
    /// The groups and sessions a table ranks: an agent's processes count for its session, never also for the app it was started from;
    /// background processes that share a name fold into one row.
    static func ranked(groups: [AppGroup], sessions: [AgentSession]) -> [AppGroup] {
        AppGroup.overviewRows(groups, sessions: sessions, hasAgentsScreen: true)
    }

    /// The kind tabs (open question 6): All, Apps, Agents, macOS, then Tools and Other only while they have rows; never `System` or
    /// `Containers`.
    static func tabs(_ rows: [LookTableRow]) -> [StatsCategory?] {
        let present = Set(rows.map(\.category))
        return [nil, .apps, .agents, .macOS] + [StatsCategory.tools, .other].filter(present.contains)
    }

    /// CPU-sorted rows (NL-F37, `[I 16]`): an app's CPU is a share of the whole Mac (`cpuPercent` ÷ logical cores), one decimal, so no
    /// row reads more than the Mac's total; its bar is that share. `last` is the Memory figure.
    /// With `series` (the CPU page, `[I 37]`), the last column is each row's last five minutes as a line, every row on one scale: the
    /// highest value any row reached.
    static func byCPU(_ groups: [AppGroup], sessions: [AgentSession], cores: Int, series: [String: [Double]] = [:],
                      locale: Locale = .autoupdatingCurrent) -> [LookTableRow] {
        let sessionsByID = Dictionary(sessions.map { ($0.usage.id, $0) }, uniquingKeysWith: { first, _ in first })
        let peak = max(trendFloor, series.values.joined().max() ?? 0)
        return LookRowOrder.ranked(groups.map { group in
            let mac = macShare(group.cpuPercent, cores: cores)
            let last: LookTableRow.Last = series.isEmpty ? .text(ResourceFormat.memory(group)) : .trend((series[group.id] ?? []).map { $0 / peak })
            // A figure with an unmeasured helper under it is a floor, as the panel says (`129 % CPU+`).
            let floor = CleanSizeMark.floor(group.cpuIsPartial)
            var built = row(group, session: sessionsByID[group.id], figure: mac.map { ResourceFormat.percent($0, digits: 1, locale: locale) },
                            share: mac.map { $0 / 100 }, last: last, value: mac ?? -1,
                            lastValue: series.isEmpty ? group.memoryBytes.map { Double($0) } : nil)
            // The figure reads one decimal: two rows that read the same rank as equals, by name.
            built.rank = mac.map { ($0 * 10).rounded() / 10 }
            if mac != nil { built.figureMark = floor }
            return built
        })
    }

    /// The trend's scale never falls under this (percent of one core), so an idle table draws flat lines, not noise.
    static let trendFloor = 1.0

    /// Memory-sorted rows (NL-F22, `[I 34]`): the group's summed footprint, its bar the share of the Mac's RAM.
    static func byMemory(_ groups: [AppGroup], sessions: [AgentSession], totalBytes: UInt64) -> [LookTableRow] {
        let sessionsByID = Dictionary(sessions.map { ($0.usage.id, $0) }, uniquingKeysWith: { first, _ in first })
        return LookRowOrder.ranked(groups.map { group in
            let bytes = group.memoryBytes
            let share = bytes.flatMap { totalBytes > 0 ? min(1, Double($0) / Double(totalBytes)) : nil }
            return row(group, session: sessionsByID[group.id], figure: ResourceFormat.memory(group), share: share, last: .text(nil),
                       value: bytes.map { Double($0) } ?? -1)
        })
    }

    /// An app's CPU as a share of the whole Mac, 0 to 100; nil when unmeasured or without a core count.
    static func macShare(_ cpuPercent: Double?, cores: Int) -> Double? {
        guard let cpuPercent, cores > 0 else { return nil }
        return min(max(cpuPercent / Double(cores), 0), 100)
    }

    private static func row(_ group: AppGroup, session: AgentSession?, figure: String?, share: Double?, last: LookTableRow.Last,
                            value: Double, lastValue: Double? = nil) -> LookTableRow {
        // An agent session reads as the mock writes it: its tool, then its folder (`Claude Code · tinysift`).
        LookTableRow(id: group.id, name: session.map { "\($0.tool.displayName) · \($0.label)" } ?? group.name, processes: group.members.count,
                     icon: session.map { .agent($0.tool) } ?? group.mark, category: session == nil ? StatsCategory.of(group) : .agents,
                     figure: figure, share: share, last: last, value: value, lastValue: lastValue)
    }
}

/// The table's filter field (UR-C2): the rows whose name holds what the user typed.
enum LookTableFilter {
    /// Case and diacritic blind `contains` on the row's name; an empty (or blank) query keeps every row, in order.
    static func matching(_ rows: [LookTableRow], query: String) -> [LookTableRow] {
        let wanted = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return rows }
        return rows.filter { $0.name.range(of: wanted, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// A query that is typed: only then can an empty list be `No matches`.
    static func isActive(_ query: String) -> Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

/// What a table row opens and what the table's `⋯` acts on (NL-F34, NL-F38, NL-F89): one identity, the row's own id, for the row, the
/// pick, the detail panel and the menu. The panel opens on the row's own group from the list the table ranks (a folded background row's
/// `name:` group, not the first process of that name), so the panel's id is the row's and the pick can never be drawn on another row.
enum LookTableActions {
    enum Target {
        /// An agent session's row opens the session panel Agents draws, on the page the row is on.
        case session(AgentSession)
        case group(AppGroup)
        /// The app or process has left the list since the row was drawn.
        case gone
    }

    /// O(1) lookup index built once per process sample so per-row context menus and drag payloads avoid linear scans.
    struct Index {
        let sessionsByID: [String: AgentSession]
        let groupsByID: [String: AppGroup]

        init(groups: [AppGroup], sessions: [AgentSession]) {
            sessionsByID = Dictionary(sessions.map { ($0.usage.id, $0) }, uniquingKeysWith: { first, _ in first })
            groupsByID = Dictionary(groups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }

        func target(of id: String) -> Target {
            if let session = sessionsByID[id] { return .session(session) }
            return groupsByID[id].map(Target.group) ?? .gone
        }

        func quitPayload(of id: String) -> QuitDragPayload? {
            switch target(of: id) {
            case .session(let session): .session(session.id)
            case .group(let group): .tile(group.id)
            case .gone: nil
            }
        }

        @MainActor func menu(for row: LookTableRow?, open: @escaping (LookTableRow) -> Void) -> [LookMenuItem] {
            let found: Target = row.map { target(of: $0.id) } ?? .gone
            let path: String? = switch found {
            case .session(let session): LookTableActions.revealPath(session.usage)
            case .group(let group): LookTableActions.revealPath(group)
            case .gone: nil
            }
            let listed = if case .gone = found { false } else { true }
            return [LookMenuItem(title: "View Details", enabled: listed) { if let row { open(row) } },
                    LookMenuItem(title: "Reveal in Finder", enabled: path != nil) {
                        if let path { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
                    }]
        }
    }

    /// What the row `id` opens now, in `groups` (the list the table ranks, `LookTableRows.ranked`) and the sessions it was given.
    static func target(of id: String, groups: [AppGroup], sessions: [AgentSession]) -> Target {
        if let session = sessions.first(where: { $0.usage.id == id }) { return .session(session) }
        return groups.first { $0.id == id }.map(Target.group) ?? .gone
    }

    /// What dragging the row `id` to `Drop to quit` carries (SP89): its group as a tile, an agent session as itself; a row whose app has
    /// left drags nothing.
    static func quitPayload(of id: String, groups: [AppGroup], sessions: [AgentSession]) -> QuitDragPayload? {
        switch target(of: id, groups: groups, sessions: sessions) {
        case .session(let session): .session(session.id)
        case .group(let group): .tile(group.id)
        case .gone: nil
        }
    }

    /// The table's `⋯` (DS80): `View Details` opens the row drawn as picked, `Reveal in Finder` shows its app or program in Finder; both
    /// are off with no row drawn as picked or once its app has left. No Quit: it lives in the detail panel (DS31).
    @MainActor static func menu(for row: LookTableRow?, groups: [AppGroup], sessions: [AgentSession],
                                open: @escaping (LookTableRow) -> Void) -> [LookMenuItem] {
        let found: Target = row.map { Self.target(of: $0.id, groups: groups, sessions: sessions) } ?? .gone
        let path: String? = switch found {
        case .session(let session): revealPath(session.usage)
        case .group(let group): revealPath(group)
        case .gone: nil
        }
        let listed = if case .gone = found { false } else { true }
        return [LookMenuItem(title: "View Details", enabled: listed) { if let row { open(row) } },
                LookMenuItem(title: "Reveal in Finder", enabled: path != nil) {
                    if let path { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
                }]
    }

    /// What Finder shows for a group: the app's bundle, else the program its first process runs; nil when neither is known.
    static func revealPath(_ group: AppGroup?) -> String? {
        guard let group else { return nil }
        return group.bundlePath ?? group.members.lazy.compactMap(\.executablePath).first
    }
}

/// Caches ranked groups, O(1) lookup index, CPU rows, and 5-minute sparklines per process sample so 1-2 s totals ticks
/// and filter typing on Overview/CPU/Memory do not re-rank 100-500 process groups on every redraw.
@MainActor final class LookRankedCache {
    struct Key: Equatable {
        let groupsVersion: Int
        let sessionsVersion: Int
        let sessions: [String]
    }
    struct Entry {
        let key: Key
        let ranked: [AppGroup]
        let index: LookTableActions.Index
        var cpuSeries: [String: [Double]]?
        var cpuRowsCores: Int?
        var cpuRows: [LookTableRow]?
        var memoryRowsTotalBytes: UInt64?
        var memoryRows: [LookTableRow]?
        var overviewRowsCores: Int?
        var overviewRows: [LookTableRow]?
    }
    private var entry: Entry?

    func ranked(groupsVersion: Int, sessionsVersion: Int, groups: [AppGroup], sessions: [AgentSession]) -> (ranked: [AppGroup], index: LookTableActions.Index) {
        let key = Key(groupsVersion: groupsVersion, sessionsVersion: sessionsVersion, sessions: sessions.map(\.id))
        if let entry, entry.key == key {
            return (entry.ranked, entry.index)
        }
        let ranked = LookTableRows.ranked(groups: groups, sessions: sessions)
        let index = LookTableActions.Index(groups: ranked, sessions: sessions)
        entry = Entry(key: key, ranked: ranked, index: index)
        return (ranked, index)
    }

    func cpuSeries(groupsVersion: Int, sessionsVersion: Int, groups: [AppGroup], sessions: [AgentSession], history: ResourceHistory) -> [String: [Double]] {
        let (ranked, _) = self.ranked(groupsVersion: groupsVersion, sessionsVersion: sessionsVersion, groups: groups, sessions: sessions)
        if let series = entry?.cpuSeries { return series }
        let built = Dictionary(ranked.compactMap { group in
            history.appCPU[group.id].map { (group.id, $0.samples.compactMap(\.completeValue)) }
        }, uniquingKeysWith: { first, _ in first })
        entry?.cpuSeries = built
        return built
    }

    func cpuRows(groupsVersion: Int, sessionsVersion: Int, groups: [AppGroup], sessions: [AgentSession], cores: Int, history: ResourceHistory) -> [LookTableRow] {
        let (ranked, _) = self.ranked(groupsVersion: groupsVersion, sessionsVersion: sessionsVersion, groups: groups, sessions: sessions)
        if entry?.cpuRowsCores == cores, let rows = entry?.cpuRows { return rows }
        let series = cpuSeries(groupsVersion: groupsVersion, sessionsVersion: sessionsVersion, groups: groups, sessions: sessions, history: history)
        let built = LookTableRows.byCPU(ranked, sessions: sessions, cores: cores, series: series)
        entry?.cpuRowsCores = cores
        entry?.cpuRows = built
        return built
    }

    func memoryRows(groupsVersion: Int, sessionsVersion: Int, groups: [AppGroup], sessions: [AgentSession], totalBytes: UInt64) -> [LookTableRow] {
        let (ranked, _) = self.ranked(groupsVersion: groupsVersion, sessionsVersion: sessionsVersion, groups: groups, sessions: sessions)
        if entry?.memoryRowsTotalBytes == totalBytes, let rows = entry?.memoryRows { return rows }
        let built = LookTableRows.byMemory(ranked, sessions: sessions, totalBytes: totalBytes)
        entry?.memoryRowsTotalBytes = totalBytes
        entry?.memoryRows = built
        return built
    }

    func overviewRows(groupsVersion: Int, sessionsVersion: Int, groups: [AppGroup], sessions: [AgentSession], cores: Int) -> [LookTableRow] {
        let (ranked, _) = self.ranked(groupsVersion: groupsVersion, sessionsVersion: sessionsVersion, groups: groups, sessions: sessions)
        if entry?.overviewRowsCores == cores, let rows = entry?.overviewRows { return rows }
        let built = LookTableRows.byCPU(ranked, sessions: sessions, cores: cores)
        entry?.overviewRowsCores = cores
        entry?.overviewRows = built
        return built
    }
}

/// An item of a `⋯` menu: its title, whether it can act, and what it does.
struct LookMenuItem {
    let title: String
    var enabled = true
    /// A choice that is the current one wears the menu's check.
    var checked = false
    /// The heading of the part of the menu this item opens (Large Files' "Size filter"): the menu draws a line and the heading above
    /// the first item of each new section. Nil, the default, keeps the item in the part above it, with no line.
    var section: String?
    /// The ⌘ key the menu shows beside the title (`k` for Search); empty for none. The menu shows it; the window binds the key itself.
    var key = ""
    let action: () -> Void
}

/// A `⋯`'s items as the menu it opens: each item's title, off when it cannot act, and its action when chosen. The menu takes the
/// window's appearance through the view it opens under.
@MainActor final class LookPopUpMenu: NSObject {
    let menu = NSMenu()
    private let actions: [() -> Void]
    /// The items that act, by their index in `items`; headings and lines are not among them.
    private var entries: [NSMenuItem] = []

    init(items: [LookMenuItem]) {
        actions = items.map(\.action)
        super.init()
        menu.autoenablesItems = false
        var section: String?
        for (index, item) in items.enumerated() {
            if let heading = item.section, heading != section {
                if !menu.items.isEmpty { menu.addItem(.separator()) }
                menu.addItem(.sectionHeader(title: heading))
            } else if item.section == nil, section != nil {
                menu.addItem(.separator())
            }
            section = item.section
            let entry = NSMenuItem(title: item.title, action: #selector(choose(_:)), keyEquivalent: item.key)
            entry.target = self
            entry.tag = index
            entry.isEnabled = item.enabled
            entry.state = item.checked ? .on : .off
            menu.addItem(entry)
            entries.append(entry)
        }
    }

    /// Opens under `view` and returns once the menu has closed, after the chosen item has run.
    func popUp(under view: NSView) {
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.maxY : view.bounds.minY), in: view)
    }

    @objc func choose(_ sender: NSMenuItem) { perform(sender.tag) }

    /// Runs item `index` of `items`, as choosing it does.
    func perform(_ index: Int) {
        guard entries.indices.contains(index), entries[index].isEnabled else { return }
        actions[index]()
    }
}

/// How a table is sorted (`[I 21]`): by its main measure (the page's ranking, the figure the row shows), by the last column's figure,
/// or by name. A logic type: the checks read it.
struct LookTableSort: Equatable {
    enum Key: Equatable { case name, main, last }

    var key = Key.main
    var ascending = false

    static let main = LookTableSort()

    /// A click on a column: the same column turns round; another starts descending, a name ascending.
    func picking(_ next: Key) -> LookTableSort {
        next == key ? LookTableSort(key: key, ascending: !ascending) : LookTableSort(key: next, ascending: next == .name)
    }

    /// `rows` (ranked by the main figure, `LookRowOrder.ranked`) in this sort. An unread figure (`—`) sorts last in every direction,
    /// never as zero; rows that read the same figure, or the same name, keep one order by name and then id, so two sessions of one tool
    /// in one folder never swap places when only their CPU order flips.
    func apply(to rows: [LookTableRow]) -> [LookTableRow] {
        switch key {
        case .main:
            guard ascending else { return rows }
            return Self.figureFirst(rows, value: { $0.rankKey >= 0 ? $0.rankKey : nil }, ascending: true)
        case .last:
            return Self.figureFirst(rows, value: \.lastValue, ascending: ascending)
        case .name:
            let byName = rows.sorted(by: Self.byName)
            return ascending ? byName : byName.reversed()
        }
    }

    /// Read rows by `value` in the direction asked, ties by name; unread rows after them, by name.
    private static func figureFirst(_ rows: [LookTableRow], value: (LookTableRow) -> Double?, ascending: Bool) -> [LookTableRow] {
        let read = rows.compactMap { row in value(row).map { (row, $0) } }.sorted { first, second in
            first.1 != second.1 ? (ascending ? first.1 < second.1 : first.1 > second.1) : byName(first.0, second.0)
        }.map(\.0)
        return read + rows.filter { value($0) == nil }.sorted(by: byName)
    }

    /// By name A to Z, then by id: a total order, so equal names never depend on the order the rows came in.
    private static func byName(_ first: LookTableRow, _ second: LookTableRow) -> Bool {
        let order = first.name.localizedStandardCompare(second.name)
        return order == .orderedSame ? first.id < second.id : order == .orderedAscending
    }
}

/// The table's column widths (NL-U21, NL-U23): logo 20 (`Theme.LookSize.rowMark`), the name's column and the main column share what is left 1.3 : 1 (the main
/// column at least 136), the last column 84. Only the name's column gives width as the window narrows; nothing reflows.
struct LookTableLayout {
    let nameWidth: CGFloat
    let mainWidth: CGFloat

    /// `hasLast`: Memory's table has no last column (DS79), so the main column takes its place. `fixedMain`: the main column's own
    /// width (Applications), the name's column taking the rest.
    /// `leastMain`: the main column's figure, gap and bar, which it never draws narrower than.
    init(width: CGFloat, hasLast: Bool = true, lastWidth: CGFloat = Self.lastWidth, fixedMain: CGFloat? = nil, leastMain: CGFloat = 0) {
        let last = hasLast ? lastWidth + Self.columnGap : 0
        let free = max(0, width - 2 * Self.inset - 2 * Theme.Space.s2 - Self.logo - last - 2 * Self.columnGap)
        let main = fixedMain.map { min($0, free) } ?? max(Self.minimumMain, leastMain, free / (1 + Self.nameShare))
        mainWidth = main
        nameWidth = max(0, free - main)
    }

    init(width: CGFloat, columns: LookTableColumns) {
        let least = columns.figureWidth + (columns.hasBar ? Self.columnGap + columns.barWidth : 0)
        self.init(width: width, hasLast: columns.last != nil, lastWidth: columns.lastWidth, fixedMain: columns.mainWidth, leastMain: least)
    }

    static let inset = Theme.Space.s2
    static let logo = Theme.LookSize.rowMark
    static let lastWidth: CGFloat = 84
    static let minimumMain: CGFloat = 136
    static let nameShare: CGFloat = 1.3
    static let columnGap = Theme.Space.s3
    static let titleHeight: CGFloat = 47
    static let headerHeight: CGFloat = 33
    static let tabWidth: CGFloat = 49
    /// The figure's width in the main column.
    static let figureWidth: CGFloat = 46
    /// The `N more` line's height.
    static let moreHeight = Theme.LookSize.smallControl

    /// Whole rows that fit under the column titles, leaving room for `N more` when some do not; never fewer than three (`[I 17]`).
    static func rowsThatFit(height: CGFloat, total: Int, cap: Int) -> Int {
        let room = height - headerHeight - Theme.Space.s2 - Theme.Space.s1
        // A hair of tolerance, so a height made for N rows holds N despite rounding.
        let whole = { (space: CGFloat) in Int((space / Theme.LookSize.tableRow + 0.001).rounded(.down)) }
        if min(whole(room), cap) >= total { return total }
        return max(minimumRows, min(cap, whole(room - moreHeight)))
    }

    static let minimumRows = 3

    /// The height a table needs for `rows` whole rows under its title, column titles and, when `more` rows are left over, `N more`;
    /// with a footer of `footer` points. Overview's table is this tall (NL-F12: eleven rows), so it fills its card at every window size.
    static func height(rows: Int, more: Bool, footer: CGFloat) -> CGFloat {
        titleHeight + headerHeight + Theme.Space.s2 + Theme.Space.s1 + CGFloat(rows) * Theme.LookSize.tableRow + (more ? moreHeight : 0) + footer
    }
}
