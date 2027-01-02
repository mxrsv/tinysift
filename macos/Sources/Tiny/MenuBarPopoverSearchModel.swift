import Foundation
import TinyEngine

/// Search in the menu bar popover: the user types an app's name and reads what that app takes
/// of the Mac now. Logic types only: the frame and the search page draw them, and the checks feed them without a view.

/// An app or lone process the search can find, with what the popover's sample measured for it (QS-U06). `PopoverPageLists` builds
/// them once per sample from the groups the window's CPU list shows: what an agent session started stays with Agents.
struct PopoverSearchApp: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    /// `nil` for a lone process, which has no icon of its own.
    let icon: ItemIconSource?

    /// An app (its group has an app bundle, `AppGroup.isApplication`), not a lone process: the search lists apps first.
    var isApp: Bool { icon != nil }
    let processes: Int
    /// A percentage of one core, as the popover's lists show it; `nil` while unmeasured, never zero.
    let cpuPercent: Double?
    let memoryBytes: UInt64?
    /// The lead process a pick holds the app by (`AppGroup.popoverLead`).
    let key: PopoverProcessKey?
    /// An app bundle whose lead process core would not refuse, so a Top apps row offers its Quit. The click still resolves the app
    /// (`AppQuit.resolve`) and says so when it cannot be quit.
    var quits = false

    init(id: String, name: String, icon: ItemIconSource? = nil, processes: Int = 1, cpuPercent: Double?, memoryBytes: UInt64?,
         key: PopoverProcessKey? = nil) {
        self.id = id
        self.name = name
        self.icon = icon
        self.processes = processes
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
        self.key = key
    }

    /// `key`: the lead process of the whole group, as the lists' picks hold it.
    init(_ group: AppGroup, key: PopoverProcessKey?) {
        self.init(id: group.id, name: group.name, icon: group.bundlePath.map { .app(bundlePath: $0) }, processes: group.members.count,
                  cpuPercent: group.cpuPercent, memoryBytes: group.memoryBytes, key: key)
        quits = group.isApplication && key.map { key in group.members.contains { PopoverProcessKey($0) == key && $0.refusal == nil } } == true
    }

    /// CPU as the Top Processes table prints it, a share of the whole Mac on `cores` (owner, 2026-12-05), so one app reads the same in
    /// the table and in a result; % of one core only while the Mac's cores are unknown.
    func cpuFigure(cores: Int?) -> String? {
        guard let percent = cpuPercent else { return nil }
        guard let cores, cores > 0 else { return ResourceFormat.percent(percent) }
        return PopoverProcessRow.cpuFigure(percent / Double(cores))
    }
    var memoryFigure: String? { memoryBytes.map { ResourceFormat.bytes(Double($0)) } }

    /// The app as the popover's Quit and the window's Details take it.
    var pick: PopoverPick { PopoverPick(row: .group(id), name: name, key: key) }

    /// What a row's place and the pick are held by. An app's group id never changes; a lone process's does when another of its name
    /// starts or exits (`process:<pid>:<start>` becomes a fold, and back), so it is held by its name.
    var held: PopoverSearchHeld { PopoverSearchHeld(id: icon == nil ? "process:" + name : id, key: key) }
}

/// A row across samples (QS-U07): its held id, and the lead process, so an app that quit and opened again is another row's pick.
struct PopoverSearchHeld: Equatable, Sendable {
    let id: String
    let key: PopoverProcessKey?
}

enum PopoverSearch {
    /// What was typed, as the search reads it: spaces alone are no text (QS-U03).
    static func text(_ typed: String) -> String { typed.trimmingCharacters(in: .whitespaces) }

    /// `apps` whose name matches `query` by the window search's rule (`SearchIndex.score`): apps first, then lone processes (owner,
    /// 2026-12-15), each part better matches first; equal matches keep the order given, which is by CPU. A typo is forgiven only when
    /// nothing matched as typed, as in the window.
    static func matches(_ apps: [PopoverSearchApp], query: String) -> [PopoverSearchApp] {
        let query = text(query)
        guard !query.isEmpty else { return [] }
        let exact = matches(apps, query: query, typos: false)
        return exact.isEmpty ? matches(apps, query: query, typos: true) : exact
    }

    private static func matches(_ apps: [PopoverSearchApp], query: String, typos: Bool) -> [PopoverSearchApp] {
        let prepared = SearchIndex.Query(query)
        return apps.enumerated().map { (index: $0.offset, app: $0.element, score: SearchIndex.score($0.element.name, query: prepared, typos: typos)) }
            .filter { $0.score > 0 }
            .sorted { ($1.app.isApp ? 1 : 0, $1.score, $0.index) < ($0.app.isApp ? 1 : 0, $0.score, $1.index) }.map(\.app)
    }

    /// `N matches` over the list.
    static func title(_ count: Int) -> String { count == 1 ? "1 match" : "\(ResourceFormat.count(count)) matches" }

    /// The line where nothing matches: the window search's.
    static func noResults(_ query: String) -> String { "No results for “\(text(query))”" }
}

/// One measure of the picked app (QS-U04): its figure, its share of the whole Mac for the bar, and the line under the bar.
struct PopoverSearchMeasure: Equatable, Sendable {
    /// `nil` while unmeasured: the card writes `—`.
    let figure: String?
    /// 0 to 1; `nil` leaves the bar empty: unmeasured.
    let share: Double?
    let line: String?
    /// The Mac's total is known, so a share can be drawn; without it the figure stands alone, with no bar that would read as nothing.
    var hasBar = true
}

/// The card over the matches (QS-U04): the picked app, its processes, and CPU and Memory against the whole Mac.
struct PopoverSearchCard: Equatable, Sendable {
    let name: String
    let icon: ItemIconSource?
    let processes: String
    let cpu: PopoverSearchMeasure
    let memory: PopoverSearchMeasure

    /// `cores` and `memoryTotal` are the Mac's; without one the measure keeps its figure and loses its bar and line.
    init(_ app: PopoverSearchApp, cores: Int?, memoryTotal: UInt64?) {
        name = app.name
        icon = app.icon
        processes = ResourceFormat.processes(app.processes)
        cpu = Self.cpu(app, cores: cores.flatMap { $0 > 0 ? $0 : nil })
        memory = Self.memory(app, total: memoryTotal.flatMap { $0 > 0 ? $0 : nil })
    }

    /// What a line writes for a measured share too small for its one decimal: never a zero.
    private static func least(_ digits: String) -> String { "<" + digits }

    /// `182%` of one core is 15.2% of a 12-core Mac, 1.8 of 12 cores: the figure and the bar are the share of the Mac, and the line says
    /// it in cores. A busy app too small for the line's decimal reads `<0.1 of 12 cores`.
    private static func cpu(_ app: PopoverSearchApp, cores: Int?) -> PopoverSearchMeasure {
        guard let cores, cores > 0 else { return PopoverSearchMeasure(figure: app.cpuFigure(cores: nil), share: nil, line: nil, hasBar: false) }
        guard let percent = app.cpuPercent else { return PopoverSearchMeasure(figure: nil, share: nil, line: nil) }
        let ofMac = percent / Double(cores), tenth = 0.1
        let said = LookOverviewModel.coresLine(percent: ofMac, cores: cores)
        let line = percent > 0 && said == LookOverviewModel.coresLine(percent: 0, cores: cores)
            ? "\(least(ResourceFormat.decimal(tenth, digits: 1))) of \(cores) cores" : said
        return PopoverSearchMeasure(figure: app.cpuFigure(cores: cores), share: min(1, max(0, ofMac / 100)), line: line)
    }

    /// `3.8 GB`, `15.8% of 24 GB`: the share as the window's `Of total` prints it. Memory too small for its decimal reads `<0.1%`.
    private static func memory(_ app: PopoverSearchApp, total: UInt64?) -> PopoverSearchMeasure {
        guard let total else { return PopoverSearchMeasure(figure: app.memoryFigure, share: nil, line: nil, hasBar: false) }
        guard let bytes = app.memoryBytes else { return PopoverSearchMeasure(figure: nil, share: nil, line: nil) }
        let share = min(1, Double(bytes) / Double(total)), thousandth = 0.001
        let said = ResourceFormat.share(share)
        let part = bytes > 0 && said == ResourceFormat.share(0) ? least(ResourceFormat.share(thousandth)) : said
        return PopoverSearchMeasure(figure: app.memoryFigure, share: share,
                                    line: "\(part) of \(LookOverviewModel.gigabytes(Double(total), digits: 0)) \(ResourceFormat.gb)")
    }
}

/// What the results hold while the text stays the same (QS-U07): the rows' order and the pick. A new text starts over; a new sample changes figures and adds a row at the end, never moves one.
struct PopoverSearchHold: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        /// No match yet for this text: the first row is picked once there is one.
        case waiting
        case picked(PopoverSearchHeld)
        /// The picked app left: nothing is picked until a click or a key picks again (UG-PO6).
        case cleared
    }

    private(set) var query: String?
    private(set) var order: AgentsHeldOrder?
    private(set) var phase = Phase.waiting

    init() {}

    /// The hold after `matches` arrived for `query`: the text typed, or the same text with a new sample.
    func updated(query: String, matches: [PopoverSearchApp]) -> PopoverSearchHold {
        let query = PopoverSearch.text(query), ids = matches.map(\.held.id)
        var next = query == self.query ? self : PopoverSearchHold()
        next.query = query
        next.order = next.order.map { $0.extended(with: ids) } ?? AgentsHeldOrder(repos: ids)
        switch next.phase {
        case .waiting:
            if let top = next.rows(matches, query: query).first { next.phase = .picked(top.held) }
        case .picked(let held):
            // The picked app left, or opened again as another process.
            if !matches.contains(where: { $0.held == held }) { next.phase = .cleared }
        case .cleared:
            break
        }
        return next
    }

    /// `matches` in the held order. A hold of another text holds nothing yet: the matches keep their own order.
    func rows(_ matches: [PopoverSearchApp], query: String) -> [PopoverSearchApp] {
        guard PopoverSearch.text(query) == self.query else { return matches }
        return AgentsHeldOrder.apply(matches, order: order?.repos, id: \.held.id)
    }

    /// The row the card shows: the pick while its app is among `rows`; the first row before a text's matches are held; none once the
    /// picked app left.
    func pick(in rows: [PopoverSearchApp]) -> PopoverSearchApp? {
        switch phase {
        case .waiting: rows.first
        case .picked(let held): rows.first { $0.held == held }
        case .cleared: nil
        }
    }

    /// A click on a row.
    func picking(_ app: PopoverSearchApp) -> PopoverSearchHold {
        var next = self
        next.phase = .picked(app.held)
        return next
    }

    /// ↑ or ↓ from the picked row, wrapping at both ends as the window's search does; with nothing picked, ↓ takes the first row and ↑
    /// the last.
    func moved(_ step: Int, in rows: [PopoverSearchApp]) -> PopoverSearchHold {
        guard let edge = step > 0 ? rows.first : rows.last else { return self }
        guard let current = pick(in: rows), let index = rows.firstIndex(of: current) else { return picking(edge) }
        return picking(rows[(index + step + rows.count) % rows.count])
    }
}
