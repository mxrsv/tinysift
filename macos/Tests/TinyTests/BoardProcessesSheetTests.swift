import AppKit
import Foundation
import SwiftUI
import TinyEngine

/// The board's Processes sheet (spec 2026-12-13-widget-board, track B: D27, D99 to D101, D218 to D227; `BoardProcessesSheet`): the popovers'
/// `Show all processes` open it on their measure as a new trail, it names itself in a crumb, the table filters, sorts and says why it is
/// empty, the lane writes the header's figure with `Since` at its left end, the breakdown is D101's parts in solid tints, and a level
/// carries both CPU and Memory on every process with Force Quit and Quit in the footer, neither ending in `…`. Fixtures only: nothing is quit.
@MainActor enum BoardProcessesSheetTests {
    static func run() async throws {
        try theHeaderWordsHoldTheCountAndTheAge()
        try await showAllProcessesOpensTheSheetOnItsMeasure()
        try theTableFiltersSortsAndSaysWhyItIsEmpty()
        try theLaneEndsOnTheHeadersFigure()
        try theBreakdownIsD101sPartsInSolidTints()
        try aLevelHoldsBothFiguresAndTheFootersButtons()
        try aProtectedOrEndedLevelOffersNoQuit()
        try aRowAndItsPartLightEachOther()
        try theRowsSublineFollowsTheRender()
        try aLevelKeepsItsOrderUnderThePointer()
        print("PASS: 10 board Processes sheet checks (the caption's count and age, Collecting… and Unavailable in its place; Show all processes opens the sheet on its measure as a new trail and names it in a crumb; the table's kind, filter and sort, Last 5 min sorting by its trend and the words of an empty table; the lane's figure and caption, Since at its left end, the heat; CPU's four parts and Memory's three plus free in tints that reach 3:1; a level's CPU and Memory on every process, floors, Force Quit then Quit with no …; a protected or ended process offers none; a row's hover lights its part and a part's its rows; the sub-line of an agent, macOS and app row; a level holds its order under the pointer)")
    }

    private static let gibibyte = Double(1 << 30)

    private static func usage(cpu: Float? = 36, warming: Bool = false, split: Bool = true) -> FfiSystemUsage {
        let used = UInt64(11.2 * gibibyte), apps = UInt64(6.8 * gibibyte), compressed = UInt64(1.9 * gibibyte)
        return FfiSystemUsage(cpuPercent: cpu, cpuWarmingUp: warming, memoryUsedBytes: used, memoryTotalBytes: 16 << 30,
                              memoryAppsBytes: split ? apps : nil, memoryWiredBytes: split ? used - apps - compressed : nil,
                              memoryCompressedBytes: split ? compressed : nil, cpuCores: [], cpuBrand: nil, logicalCores: 12, loadAverage: nil,
                              swapUsedBytes: 0, swapTotalBytes: 0, memoryPressure: .normal, network: nil, networkWarmingUp: true)
    }

    // MARK: Words and ways in

    private static func theHeaderWordsHoldTheCountAndTheAge() throws {
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        try check(BoardProcessesSheet.caption(count: 182, sampledAt: now.addingTimeInterval(-12), now: now, waiting: nil)
                  == "182 processes · updated 12 s ago", "the render's second line")
        try check(BoardProcessesSheet.caption(count: 1, sampledAt: now, now: now, waiting: nil) == "1 process · updated just now", "one process, just now")
        try check(BoardProcessesSheet.caption(count: nil, sampledAt: nil, now: now, waiting: LookRegionStatus.collecting) == "Collecting…"
                  && BoardProcessesSheet.caption(count: nil, sampledAt: nil, now: now, waiting: LookRegionStatus.unavailable) == "Unavailable",
                  "before a sample the caption says so, as the table's place does")
        try check(BoardProcessesSheet.title == "Processes" && BoardProcessesSheet.filterPrompt == "Filter processes"
                  && !BoardProcessesSheet.filterPrompt.contains("182"), "the placeholder holds no count (it stays in the header)")
    }

    private static func showAllProcessesOpensTheSheetOnItsMeasure() async throws {
        let previous = WidgetBoardSwitch.override
        defer { WidgetBoardSwitch.override = previous }
        WidgetBoardSwitch.override = true
        let name = "tinysift-board-processes-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let state = AppState(markerDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(name), cleanDefaults: defaults)
        defer { try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent(name)) }
        state.openDiskSheet()
        state.openProcessesSheet(.memory)
        try check(state.boardSheet == .processes(.memory) && state.boardTrail.isEmpty, "a popover's link starts a new trail on its measure: \(String(describing: state.boardSheet))")
        try check(BoardSheet.processes(.cpu).kind == .processes && BoardSheet.processes(.memory).kind == .processes,
                  "a new measure moves within the open sheet, as a new focus does on the Review sheet")
        state.openProcessesSheet(.cpu)
        state.boardFollow(.disk)
        try check(state.boardCrumb(now: Date()).map(\.name) == [BoardProcessesSheet.title], "another sheet's crumb names Processes: \(state.boardCrumb(now: Date()))")
        state.boardBack()
        try check(state.boardSheet == .processes(.cpu), "Back returns to the Processes sheet on its measure")
        state.closeDiskSheet()
        state.boardSheet = nil
        // Search's Open and the menu bar's app rows keep landing on the popover (D67, Kept), not on the sheet.
        state.screen = .cpu
        try check(state.boardSheet == nil && state.boardPopoverAsked == .cpu, "Open lands on the tile's popover: \(String(describing: state.boardSheet))")
    }

    // MARK: Table

    private static func tableRow(_ id: String, _ name: String, _ category: StatsCategory, value: Double, trend: [Double]? = nil) -> LookTableRow {
        LookTableRow(id: id, name: name, processes: 2, icon: .none, category: category, figure: "\(value)%", share: value / 100,
                     last: trend.map { .trend($0) } ?? .text(nil), value: value)
    }

    private static func theTableFiltersSortsAndSaysWhyItIsEmpty() throws {
        let rows = BoardProcessesSheet.withTrendSort([
            tableRow("chrome", "Google Chrome", .apps, value: 9.4, trend: [0.9, 0.8, 0.9]),
            tableRow("xcode", "Xcode", .apps, value: 6.1, trend: [0.1, 0.1, 0.1]),
            tableRow("claude", "Claude Code · tinysift", .agents, value: 4.8, trend: [0.5, 0.6, 0.7]),
            tableRow("window", "WindowServer", .macOS, value: 3.2, trend: [0.2, 0.2, 0.2]),
        ])
        let chips = BoardProcessesSheet.chips(rows, tab: nil)
        try check(chips.map(\.title) == ["All", "Apps", "Agents", "macOS"] && chips.allSatisfy { $0.count == nil }, "the kinds that have rows, no counts: \(chips.map(\.title))")
        try check(chips.first { $0.selected }?.id == "all", "All is selected until a kind is")
        try check(BoardProcessesSheet.chips(rows, tab: .agents).first { $0.selected }?.title == "Agents" && BoardProcessesSheet.tab(forChip: "agents") == .agents,
                  "a chip selects its kind")
        try check(BoardProcessesSheet.effectiveTab(.tools, in: rows) == nil, "a kind with no row filters nothing (Tools shows only when present)")
        let apps = BoardProcessesSheet.shown(rows, tab: .apps, query: "", sort: .main)
        try check(apps.map(\.id) == ["chrome", "xcode"], "the kind's rows in the measure's order: \(apps.map(\.id))")
        try check(BoardProcessesSheet.shown(rows, tab: nil, query: "claude", sort: .main).map(\.id) == ["claude"], "the filter matches the name")
        var sort = LookTableSort.main.picking(.last)
        try check(BoardProcessesSheet.shown(rows, tab: nil, query: "", sort: sort).map(\.id) == ["chrome", "claude", "window", "xcode"],
                  "Last 5 min sorts by the trend's mean, most first: \(BoardProcessesSheet.shown(rows, tab: nil, query: "", sort: sort).map(\.id))")
        sort = sort.picking(.last)
        try check(BoardProcessesSheet.shown(rows, tab: nil, query: "", sort: sort).map(\.id) == ["xcode", "window", "claude", "chrome"], "a second click reverses")
        try check(BoardProcessesSheet.shown(rows, tab: nil, query: "", sort: LookTableSort.main.picking(.name)).map(\.id)
                  == ["claude", "chrome", "window", "xcode"], "Process sorts A to Z")
        let none = BoardProcessesSheet.shown(rows, tab: nil, query: "zzz", sort: .main)
        try check(BoardProcessesSheet.empty(shown: none, all: rows, tab: nil, query: "zzz", waiting: nil) == .noMatches
                  && Optional(BoardProcessesSheet.noMatches) == BoardProcessesSheet.empty(shown: none, all: rows, tab: nil, query: "zzz", waiting: nil)?.text,
                  "a typed filter with no row says `No matches`")
        try check(BoardProcessesSheet.empty(shown: [], all: [], tab: nil, query: "", waiting: LookRegionStatus.collecting) == .waiting("Collecting…"),
                  "before the first sample the list says so, which is not `none`")
        try check(BoardProcessesSheet.empty(shown: [], all: rows, tab: .agents, query: "", waiting: nil) == .none("No apps in Agents"),
                  "a kind with no row, in today's words")
        try check(BoardProcessesSheet.empty(shown: rows, all: rows, tab: nil, query: "", waiting: nil) == nil, "rows shown, nothing said")
        try check(BoardProcessesSheet.part(of: .tools, measure: .cpu) == .macOS && BoardProcessesSheet.part(of: .apps, measure: .memory) == .apps,
                  "a row lights its breakdown part: CPU's macOS holds tools and the rest")
    }

    // MARK: Lane and breakdown

    private static func theLaneEndsOnTheHeadersFigure() throws {
        let cpu = BoardProcessesLane.make(.cpu, usage: usage(), sampling: false, line: .empty, span: 3600, since: nil)
        try check(cpu.figure == "36%" && cpu.caption == "\(LookOverviewModel.coresLine(percent: 36, cores: 12)) · Normal" && !cpu.isState, "CPU: the figure, the cores and the word: \(cpu.figure) \(cpu.caption ?? "nil")")
        let memory = BoardProcessesLane.make(.memory, usage: usage(), sampling: false, line: .empty, span: 3600, since: nil)
        try check(memory.figure == "\(ResourceFormat.decimal(11.2, digits: 1)) GB" && memory.caption == "70% of 16 GB · Pressure normal", "Memory keeps the share beside the pressure: \(memory.caption ?? "nil")")
        let first = BoardProcessesLane.make(.cpu, usage: nil, sampling: true, line: .empty, span: 3600, since: nil)
        try check(first.figure == "Collecting…" && first.isState && first.caption == nil && first.note == "Collecting…", "before the first reading: Collecting…")
        let gone = BoardProcessesLane.make(.memory, usage: nil, sampling: false, line: .empty, span: 3600, since: nil)
        try check(gone.figure == "Unavailable" && gone.isState, "a read that failed: Unavailable")
        let refused = BoardProcessesLane.make(.cpu, usage: usage(cpu: nil), sampling: false, line: .empty, span: 3600, since: nil)
        try check(refused.figure == "Unavailable", "a refused CPU reading: Unavailable")
        let since = Date(timeIntervalSince1970: 1_797_000_000)
        let axis = BoardProcessesLane.axis(span: 3600, since: since, empty: false)
        try check(axis.first == BoardProcessesLane.sinceText(since) && axis.first?.hasPrefix("Since ") == true && axis.last == "Now",
                  "`Since HH:MM` at the left end, `Now` at the right: \(axis)")
        try check(BoardProcessesLane.axis(span: 3600, since: nil, empty: false) == LookLaneAxis.relative(span: 3600) && BoardProcessesLane.axis(span: 3600, since: since, empty: true).isEmpty,
                  "a full history keeps today's ticks; an empty chart draws none")
    }

    private static func theBreakdownIsD101sPartsInSolidTints() throws {
        let split = StatsSplit(parts: [(.apps, 22), (.agents, 6), (.macOS, 8)], total: 36, remainder: .macOS)
        let cpu = BoardProcessesBreakdown.cpu(LookBreakdown.cpu(split))
        try check(cpu.parts.map(\.name) == ["Apps", "Agents", "macOS", "Idle"], "CPU keeps apps, agents, macOS and idle: \(cpu.parts.map(\.name))")
        try check(cpu.parts.map(\.tint) == [0, 1, 2, nil], "each part a solid tint, idle the track's fill: \(cpu.parts.map(\.tint))")
        try check(abs(cpu.parts.reduce(0) { $0 + $1.share } - 1) < 0.0001, "the parts add up to the whole Mac")
        try check(cpu.parts.map(\.category) == [.apps, .agents, .macOS, nil], "each part names the kind its hover lights")
        try check(BoardProcessesBreakdown.cpu(nil).parts.isEmpty, "no list total, no parts")
        let memory = BoardProcessesBreakdown.memory(usage: usage())
        try check(memory.parts.map(\.name) == ["Apps", "Compressed", "macOS", "Free"], "Memory: D53's three parts plus free: \(memory.parts.map(\.name))")
        try check(memory.parts.map(\.figure) == [6.8, 1.9, 2.5, 4.8].map { "\(ResourceFormat.decimal($0, digits: 1)) GB" }, "the parts equal the popover's, free the rest: \(memory.parts.map(\.figure))")
        try check(abs(memory.parts.reduce(0) { $0 + $1.share } - 1) < 0.0001, "the parts and free add up to the whole RAM")
        try check(BoardProcessesBreakdown.memory(usage: usage(split: false)).parts.isEmpty, "no split from macOS, an empty bar")
        // D224: every solid tint reaches 3:1 on the sheet's fill, never a fading opacity of the data colour.
        let sheet = luminance(NSColor(Theme.Look.Board.sheet))
        for (index, tone) in (Theme.Look.Board.cpuParts + Theme.Look.Board.memoryParts).enumerated() {
            let ratio = (luminance(NSColor(tone)) + 0.05) / (sheet + 0.05)
            try check(ratio >= 3, "tint \(index) reaches 3:1 on the sheet: \(ratio)")
        }
        try check(Theme.Look.Board.cpuParts.count == 3 && BoardPopoverKind.cpu.page == .cpu, "three CPU tints for apps, agents and macOS")
    }

    private static func luminance(_ color: NSColor) -> Double {
        let rgb = color.usingColorSpace(.sRGB) ?? color
        func channel(_ value: CGFloat) -> Double {
            let v = Double(value)
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(rgb.redComponent) + 0.7152 * channel(rgb.greenComponent) + 0.0722 * channel(rgb.blueComponent)
    }

    // MARK: Level

    private static func process(_ pid: UInt32, _ name: String, megabytes: Double?, cpu: Float?, role: FfiProcessRole? = nil, parent: UInt32 = 1,
                                path: String? = nil, refusal: FfiRefusal? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: 1_800_000_000 + UInt64(pid),
                       cpuPercent: cpu, cpuMeasured: cpu != nil, memoryBytes: megabytes.map { UInt64($0 * 1_048_576) }, executablePath: path,
                       cpuTimeNs: 0, responsiblePid: nil, responsibleStartTime: nil, role: role, refusal: refusal)
    }

    private static func level(_ group: AppGroup, page: PopoverLead, live: [FfiProcessInfo]? = nil) -> (BoardProcessesLevel, [ProcessIdentity: FfiProcessInfo]) {
        let live = live ?? group.members
        let panel = StatsDetailPanelModel.make(opened: group, current: group, page: page, cpu: nil, memory: nil, totalMemory: 16 << 30, ports: [], live: live)
        let model = ProcessDetailClustersModel.app(panel, group: group, roles: Dictionary(group.members.map { ($0.identity, $0.role) }, uniquingKeysWith: { first, _ in first }),
                                                   cpu: nil, memory: nil, totalMemory: 16 << 30, browser: false, cores: 12)
        let readings = Dictionary(group.members.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        return (BoardProcessesLevel(model: model, readings: readings, measure: page == .cpu ? .cpu : .memory, crumb: group.name), readings)
    }

    private static func aLevelHoldsBothFiguresAndTheFootersButtons() throws {
        let bundle = "/Applications/Example.app"
        let members = [process(10, "Example", megabytes: 400, cpu: 3.1, path: "\(bundle)/Contents/MacOS/Example"),
                       process(11, "Example Helper", megabytes: 600, cpu: 2.4, role: .renderer, parent: 10, path: "\(bundle)/Helper"),
                       process(12, "Example Helper", megabytes: 100, cpu: nil, role: .renderer, parent: 10, path: "\(bundle)/Helper")]
        let group = AppGroup(id: "app:\(bundle)", name: "Example", bundlePath: bundle, members: members)
        let (cpuLevel, _) = level(group, page: .cpu)
        try check(cpuLevel.crumb == "Example" && cpuLevel.title == "Example", "the crumb names the app")
        let all = cpuLevel.rows.flatMap { row in row.source.line.map { [$0] } ?? row.children.map(\.line) }
        try check(all.count == 3, "every process is listed, none cut: \(all.count)")
        let both = BoardProcessesLevel.cpu(all, Dictionary(members.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first }))
        try check(both.text == "\(ProcessPopoverModel.cpuFigure(5.5))%" && both.mark == .floor(true), "CPU added up as a share of one core, a floor while one helper is unread: \(both.text) \(both.mark)")
        let memory = BoardProcessesLevel.memory(all, Dictionary(members.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first }))
        try check(memory.text == ProcessDetailClustersModel.memoryText(1_100 * 1_048_576) && memory.mark == .exact, "Memory added up: \(memory.text)")
        try check(BoardProcessesLevel.cpu([], [:]) == .unread && BoardProcessesLevel.memory([], [:]).text == PopoverReadings.unavailable, "nothing read reads `—`, never zero")
        for row in cpuLevel.rows where row.isGroup {
            try check(row.children.count == row.source.count && row.children.allSatisfy { $0.cpu.text != "" && $0.memory.text != "" },
                      "a kind group opens its processes, each with CPU and Memory")
        }
        // D219, D226: Force Quit takes the destructive fill, Quit the blue button; neither label ends in `…`.
        let strong = cpuLevel.model.strong
        try check(cpuLevel.forceQuit == .forceQuit && cpuLevel.quit == .quit && strong == [.forceQuit, .quit], "Force Quit then Quit: \(strong)")
        try check([cpuLevel.forceQuit, cpuLevel.quit].compactMap { $0?.title }.allSatisfy { !$0.hasSuffix("…") }, "no Quit label ends in …")
        try check(cpuLevel.quiet == [.revealInFinder], "Reveal in Finder stays, in the footer: \(cpuLevel.quiet)")
        try check(BoardProcessesFooter.label(.forceQuit, title: "Example") == "Force Quit Example"
                  && BoardProcessesFooter.label(.quitAll(3), title: "Example") == "Quit all 3 Example processes, 3 of them", "VoiceOver names what each reaches")
        let fold = AppGroup(id: "folded:worker", name: "worker", bundlePath: nil, members: (0..<3).map { process(40 + UInt32($0), "worker", megabytes: 10, cpu: 1) }, folded: 3)
        let (foldLevel, _) = level(fold, page: .memory)
        try check(foldLevel.forceQuit == .forceQuitAll(3) && foldLevel.quit == .quitAll(3) && foldLevel.model.badge == "×3", "a fold: Force Quit all 3, Quit all 3")
        try check(foldLevel.measure == .memory && foldLevel.model.page == .memory, "the level opened from Memory leads with Memory")
    }

    private static func aProtectedOrEndedLevelOffersNoQuit() throws {
        let server = AppGroup(id: "process:WindowServer", name: "WindowServer", bundlePath: nil,
                              members: [process(148, "WindowServer", megabytes: 410, cpu: 9, path: "/System/Library/WindowServer", refusal: .systemProcess)])
        let (protected, _) = level(server, page: .cpu)
        try check(protected.forceQuit == nil && protected.quit == nil && protected.model.refusal != nil && !protected.model.ended,
                  "a protected process says why and offers no Quit: \(String(describing: protected.model.refusal))")
        let app = AppGroup(id: "app:/Applications/Gone.app", name: "Gone", bundlePath: "/Applications/Gone.app",
                           members: [process(20, "Gone", megabytes: 10, cpu: 1, path: "/Applications/Gone.app/Contents/MacOS/Gone")])
        let (ended, _) = level(app, page: .cpu, live: [])
        try check(ended.model.ended && ended.forceQuit == nil && ended.quit == nil && ended.quiet.isEmpty, "an ended process offers nothing")
        try check(StatsDetailPanelModel.endedNote == "This process has ended.", "and says so, in today's words")
    }

    // MARK: Hover, sub-line, hold

    /// DESIGN.md › Board asks both directions: a row's hover lights its kind's part (CPU's macOS part holds tools and the rest), and
    /// leaving clears only what that row lit.
    private static func aRowAndItsPartLightEachOther() throws {
        let tools = BoardProcessesSheet.part(of: .tools, measure: .cpu)
        try check(BoardProcessesSheet.lighting(nil, part: tools, inside: true) == .macOS, "a tools row lights CPU's macOS part")
        try check(BoardProcessesSheet.lighting(.macOS, part: tools, inside: false) == nil, "leaving it clears the part")
        try check(BoardProcessesSheet.lighting(.apps, part: tools, inside: false) == .apps, "leaving a row after another part was lit keeps that part")
        let compressed = BoardProcessesSheet.part(of: .compressed, measure: .memory)
        try check(BoardProcessesSheet.lighting(nil, part: compressed, inside: true) == .compressed, "on Memory a row lights its own kind's part")
        try check(BoardProcessesSheet.lighting(.apps, part: nil, inside: true) == nil, "a part with no kind (free, idle) lights no row")
    }

    /// D227, the approved render: `Agent · 3 processes`, `macOS`, and an app's process count.
    private static func theRowsSublineFollowsTheRender() throws {
        func row(_ category: StatsCategory, processes: Int) -> LookTableRow {
            LookTableRow(id: "x", name: "x", processes: processes, icon: .none, category: category, figure: "1%", share: 0.1, last: .text(nil), value: 1)
        }
        try check(BoardProcessesSheet.subline(row(.agents, processes: 3)) == "Agent · 3 processes", "an agent session: \(String(describing: BoardProcessesSheet.subline(row(.agents, processes: 3))))")
        try check(BoardProcessesSheet.subline(row(.agents, processes: 1)) == "Agent · 1 process", "one agent process")
        try check(BoardProcessesSheet.subline(row(.macOS, processes: 1)) == "macOS" && BoardProcessesSheet.subline(row(.macOS, processes: 4)) == "macOS",
                  "a macOS process says macOS, whatever its count")
        try check(BoardProcessesSheet.subline(row(.apps, processes: 12)) == "12 processes" && BoardProcessesSheet.subline(row(.apps, processes: 1)) == nil,
                  "an app says its process count, nothing for one")
    }

    /// `[I 4]` (D219): while the pointer is in the list the rows keep the order they had at entry, each open group's processes too; a refresh
    /// that changes the ranking moves nothing until the pointer leaves.
    private static func aLevelKeepsItsOrderUnderThePointer() throws {
        func group(main: Double, helper: Double) -> AppGroup {
            let bundle = "/Applications/Example.app"
            return AppGroup(id: "app:\(bundle)", name: "Example", bundlePath: bundle, members: [
                process(10, "Example", megabytes: main, cpu: 1, path: "\(bundle)/Contents/MacOS/Example"),
                process(11, "Example Helper", megabytes: helper, cpu: 1, role: .renderer, parent: 10, path: "\(bundle)/Helper"),
                process(12, "Example Helper", megabytes: helper, cpu: 1, role: .renderer, parent: 10, path: "\(bundle)/Helper")])
        }
        let (before, _) = level(group(main: 100, helper: 500), page: .memory)
        let (after, _) = level(group(main: 2_000, helper: 500), page: .memory)
        try check(before.rows.count > 1 && before.rows.map(\.id) != after.rows.map(\.id), "the fixture's refresh reorders the rows: \(before.rows.map(\.id)) then \(after.rows.map(\.id))")
        let held = before.order
        try check(after.holding(held).rows.map(\.id) == before.rows.map(\.id), "held, the rows keep the order the pointer entered on")
        try check(after.holding(nil).rows.map(\.id) == after.rows.map(\.id), "no hold, the measure's order")
        let reversed = ProcessDetailHeldOrder(rows: held.rows, children: held.children.mapValues { Array($0.reversed()) })
        for row in after.holding(reversed).rows {
            try check(row.children.map(\.id) == (reversed.children[row.id] ?? []), "an open group's processes keep their held order")
        }
    }
}
