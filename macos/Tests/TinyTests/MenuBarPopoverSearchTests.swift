import Foundation
import TinyEngine

/// Search in the menu bar popover (A2, A3): what is found and with which figures (QS-U06), the
/// window search's ranking, the card's shares and lines against the whole Mac (QS-U04), rows that hold still while the text is the same
/// and the pick (QS-U07), and when the frame shows results at all (QS-U03).
@MainActor enum MenuBarPopoverSearchTests {
    static func run() throws {
        try appsAndLoneProcessesAreFoundWithTheListsFigures()
        try matchesRankAsTheWindowsSearch()
        try theCardMeasuresAgainstTheWholeMac()
        try anUnmeasuredFigureIsNeverZero()
        try rowsHoldStillWhileTheTextIsTheSame()
        try thePickStaysWithItsAppAndClearsWhenItLeaves()
        try aLoneProcessKeepsItsRowWhenItsGroupFolds()
        print("PASS: 7 popover search checks (apps and processes with the lists' figures, ranking, shares of the Mac, unmeasured, held order, pick, folding process)")
    }

    private static let gibibyte: UInt64 = 1_073_741_824

    private static func group(_ name: String, cpu: Float?, memory: UInt64?, pid: UInt32, start: UInt64 = 1, bundled: Bool = true) -> AppGroup {
        AppGroup(id: name, name: name, bundlePath: bundled ? "/Applications/\(name).app" : nil, members: [
            FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: nil, startTime: start,
                           cpuPercent: cpu, cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: nil, refusal: nil)
        ])
    }

    private static func found(_ name: String, cpu: Double? = 10, memory: UInt64? = gibibyte, pid: UInt32 = 1) -> PopoverSearchApp {
        PopoverSearchApp(id: name, name: name, icon: .app(bundlePath: "/Applications/\(name).app"), cpuPercent: cpu, memoryBytes: memory,
                         key: PopoverProcessKey(pid: pid, startTime: 1))
    }

    /// A lone process as `AppGroups` ids it: by PID and start alone, by name once two of it are folded.
    private static func process(_ name: String, id: String, pid: UInt32) -> PopoverSearchApp {
        PopoverSearchApp(id: id, name: name, cpuPercent: 5, memoryBytes: gibibyte, key: PopoverProcessKey(pid: pid, startTime: 1))
    }

    /// QS-U06, A2: every app and lone process of the sample, busiest first, each held by its group's lead; a result's figures are the
    /// ones the Top Processes table prints for the same app.
    private static func appsAndLoneProcessesAreFoundWithTheListsFigures() throws {
        let groups = [group("Safari", cpu: 41, memory: 2 * gibibyte, pid: 10), group("Xcode", cpu: 182.4, memory: 4 * gibibyte, pid: 20),
                      group("node", cpu: 24, memory: gibibyte / 2, pid: 30, bundled: false)]
        let readings = PopoverReadings(usage: nil, groups: groups, sessions: [], disk: nil, diskAlmostFull: false, lastScan: nil)
        let list = readings.searchList ?? []
        try check(list.map(\.name) == ["Xcode", "Safari", "node"], "apps and the lone process, busiest first")
        try check(list.last?.icon == nil && list.first?.icon != nil, "a lone process has no icon of its own; an app has its bundle's")
        try check(list.first?.key == PopoverProcessKey(pid: 20, startTime: 1) && list.first?.key == groups[1].popoverLead,
                  "a result is held by its group's lead process")
        let rows = PopoverProcessRow.rows(list, cores: 12)
        for (app, row) in zip(list, rows) {
            try check(app.cpuFigure(cores: 12) == row.cpu && app.memoryFigure == row.memory, "\(app.name): the Top Processes table's figures")
        }
        try check(list.first?.cpuFigure(cores: 12) == PopoverProcessRow.cpuFigure(15.2) && list.first?.cpuFigure(cores: nil) == ResourceFormat.percent(182.4),
                  "CPU is a share of the whole Mac; % of one core only while the cores are unknown")
        let none = PopoverReadings(usage: nil, groups: nil, sessions: [], disk: nil, diskAlmostFull: false, lastScan: nil)
        try check(none.searchList == nil, "no sample of the popover's own: nothing to search yet")
    }

    /// QS-U06, QS-U03: apps before lone processes; then exact, prefix, the start of a word, anywhere; equal matches keep CPU order; case
    /// and accents never matter; spaces alone are no text.
    private static func matchesRankAsTheWindowsSearch() throws {
        let apps = [found("Xcode"), found("Docker"), found("Visual Studio Code"), found("Discord"), found("Code"), found("Coda Café")]
        try check(PopoverSearch.matches(apps, query: "code").map(\.name) == ["Code", "Visual Studio Code", "Xcode"],
                  "exact first, then the start of a word, then anywhere")
        try check(PopoverSearch.matches(apps, query: "co").map(\.name) == ["Code", "Coda Café", "Visual Studio Code", "Xcode", "Discord"],
                  "prefixes, then a word's start, then anywhere in the order given")
        try check(PopoverSearch.matches(apps, query: "  CAFE ").map(\.name) == ["Coda Café"], "case, accents and the spaces around never matter")
        try check(PopoverSearch.matches(apps, query: "zoomm").isEmpty && PopoverSearch.matches(apps, query: "   ").isEmpty,
                  "nothing matches, and spaces alone are no text")
        try check(PopoverSearch.matches(apps, query: "vsc").map(\.name) == ["Visual Studio Code"]
                  && PopoverSearch.matches(apps, query: "dokcer").map(\.name) == ["Docker"],
                  "initials and a typo find the app, as the window's search does")
        try check(!PopoverSearch.matches(apps, query: "code").contains { $0.name == "Coda Café" },
                  "a typo is forgiven only when nothing matched as typed")
        // Owner, 2026-12-15: apps come before lone processes, even a process that matches better or is busier.
        let lone = { (name: String) in PopoverSearchApp(id: name, name: name, cpuPercent: 50, memoryBytes: gibibyte) }
        let mixed = [lone("chronod"), found("Google Chrome"), lone("CallHistorySyncHelper"), found("PowerChime")]
        try check(PopoverSearch.matches(mixed, query: "ch").map(\.name) == ["Google Chrome", "PowerChime", "chronod", "CallHistorySyncHelper"],
                  "apps first, each part by match then CPU: \(PopoverSearch.matches(mixed, query: "ch").map(\.name))")
        try check(PopoverSearch.text("   ").isEmpty && PopoverSearch.text(" co ") == "co", "the frame shows results only for text")
        try check(PopoverSearch.title(1) == "1 match" && PopoverSearch.title(3) == "3 matches", "the list's title counts the matches")
        try check(PopoverSearch.noResults(" zoomm ") == "No results for “zoomm”", "the window search's line where nothing matches")
    }

    /// QS-U04: CPU's figure and bar are the share of the whole Mac and its line says it in cores; Memory's the share of the Mac's memory.
    private static func theCardMeasuresAgainstTheWholeMac() throws {
        let xcode = PopoverSearchApp(id: "Xcode", name: "Xcode", processes: 38, cpuPercent: 182, memoryBytes: 4 * gibibyte)
        let card = PopoverSearchCard(xcode, cores: 12, memoryTotal: 24 * gibibyte)
        try check(card.processes == "38 processes" && card.cpu.figure == PopoverProcessRow.cpuFigure(182.0 / 12), "the name's line and the table's figure")
        try check(abs((card.cpu.share ?? 0) - 182.0 / 1200) < 1e-9 && card.cpu.line == "\(ResourceFormat.decimal(1.8, digits: 1)) of 12 cores",
                  "182% of one core is 1.8 of 12 cores")
        try check(card.memory.share == 4.0 / 24 && card.memory.line == "\(ResourceFormat.share(4.0 / 24)) of 24 GB",
                  "4 of 24 GB, as the window's Of total prints a share")
        let heavy = PopoverSearchCard(PopoverSearchApp(id: "a", name: "a", cpuPercent: 2600, memoryBytes: 200 * gibibyte), cores: 24,
                                      memoryTotal: 128 * gibibyte)
        try check(heavy.cpu.share == 1 && heavy.memory.share == 1, "a bar never runs past full")
        let small = PopoverSearchCard(PopoverSearchApp(id: "b", name: "b", cpuPercent: 2, memoryBytes: 4_000_000), cores: 12, memoryTotal: 24 * gibibyte)
        try check(small.memory.line == "<\(ResourceFormat.share(0.001)) of 24 GB" && small.cpu.line == "<\(ResourceFormat.decimal(0.1, digits: 1)) of 12 cores",
                  "a measured share too small for its decimal reads <0.1, never zero")
        let idle = PopoverSearchCard(PopoverSearchApp(id: "i", name: "i", cpuPercent: 0, memoryBytes: 0), cores: 12, memoryTotal: 24 * gibibyte)
        try check(idle.cpu.share == 0 && idle.cpu.line == "\(ResourceFormat.decimal(0, digits: 1)) of 12 cores" && idle.memory.line == "\(ResourceFormat.share(0)) of 24 GB",
                  "a measured nothing is zero")
        let near = PopoverSearchCard(PopoverSearchApp(id: "e", name: "e", cpuPercent: 8, memoryBytes: 1), cores: 12, memoryTotal: 24 * gibibyte)
        try check(near.cpu.line == "\(ResourceFormat.decimal(0.1, digits: 1)) of 12 cores", "8% of one core is 0.1 cores")
        try check(PopoverSearchCard(PopoverSearchApp(id: "c", name: "c", cpuPercent: 5, memoryBytes: 1), cores: 12, memoryTotal: 1).processes == "1 process",
                  "one process is singular")
    }

    /// QS-U04: a figure that was not measured stays unread; a Mac whose cores or memory are not known keeps the figure and draws no share.
    private static func anUnmeasuredFigureIsNeverZero() throws {
        let unread = PopoverSearchCard(PopoverSearchApp(id: "a", name: "a", cpuPercent: nil, memoryBytes: nil), cores: 12, memoryTotal: 24 * gibibyte)
        try check(unread.cpu == PopoverSearchMeasure(figure: nil, share: nil, line: nil) && unread.memory.figure == nil && unread.memory.share == nil,
                  "nothing measured: no figure, no line")
        try check(unread.cpu.hasBar && unread.memory.hasBar, "the Mac's totals are known: the bar stays, empty")
        let app = PopoverSearchApp(id: "b", name: "b", cpuPercent: 50, memoryBytes: gibibyte)
        for card in [PopoverSearchCard(app, cores: nil, memoryTotal: nil), PopoverSearchCard(app, cores: 0, memoryTotal: 0)] {
            try check(card.cpu.figure != nil && card.cpu.share == nil && card.cpu.line == nil && !card.cpu.hasBar,
                      "cores unknown: the figure alone, and no bar that would read as nothing")
            try check(card.memory.figure != nil && card.memory.share == nil && card.memory.line == nil && !card.memory.hasBar,
                      "memory unknown: the figure alone, no bar")
        }
    }

    /// QS-U07: with the same text a new sample changes nothing in the order and a new match joins at the end; a new text starts over.
    private static func rowsHoldStillWhileTheTextIsTheSame() throws {
        let first = [found("Code"), found("Xcode"), found("Discord")]
        var hold = PopoverSearchHold().updated(query: "co", matches: first)
        try check(hold.rows(first, query: "co").map(\.name) == ["Code", "Xcode", "Discord"], "the first matches set the order")
        let next = [found("Discord"), found("Docker Compose"), found("Xcode"), found("Code")]
        hold = hold.updated(query: " co ", matches: next)
        try check(hold.rows(next, query: "co").map(\.name) == ["Code", "Xcode", "Discord", "Docker Compose"],
                  "a new sample moves no row; an app that starts matching joins at the end")
        let gone = [found("Discord"), found("Code")]
        try check(hold.updated(query: "co", matches: gone).rows(gone, query: "co").map(\.name) == ["Code", "Discord"], "an app that left is dropped")
        try check(hold.rows(next, query: "cod").map(\.name) == next.map(\.name), "another text is not held yet: its matches keep their order")
        try check(hold.updated(query: "cod", matches: next).rows(next, query: "cod").map(\.name) == next.map(\.name), "a new text starts over")
    }

    /// QS-U05, QS-U07, QS-U10: the first row is picked until a click or a key picks another; the pick stays with its app through new
    /// samples and clears when the app leaves or opens again as another process (UG-PO6); ↑ ↓ wrap, and pick again after a clear.
    private static func thePickStaysWithItsAppAndClearsWhenItLeaves() throws {
        let rows = [found("Code", pid: 1), found("Xcode", pid: 2), found("Discord", pid: 3)]
        var hold = PopoverSearchHold().updated(query: "co", matches: rows)
        try check(hold.pick(in: rows)?.name == "Code" && PopoverSearchHold().pick(in: []) == nil, "the first row is picked; no row, no pick")
        hold = hold.picking(rows[1])
        let resampled = [found("Xcode", cpu: 90, pid: 2), found("Code", pid: 1), found("Discord", pid: 3)]
        hold = hold.updated(query: "co", matches: resampled)
        try check(hold.pick(in: hold.rows(resampled, query: "co"))?.cpuPercent == 90, "the pick stays with its app, with the new figures")
        try check(hold.moved(1, in: rows).pick(in: rows)?.name == "Discord" && hold.moved(1, in: rows).moved(1, in: rows).pick(in: rows)?.name == "Code",
                  "↓ moves on and wraps to the first row")
        try check(PopoverSearchHold().moved(-1, in: rows).pick(in: rows)?.name == "Discord", "↑ from the first row wraps to the last")
        let relaunched = [found("Code", pid: 1), found("Xcode", pid: 77), found("Discord", pid: 3)]
        try check(hold.updated(query: "co", matches: relaunched).pick(in: relaunched) == nil,
                  "an app that quit and opened again is another process: nothing is picked")
        let left = [found("Code", pid: 1), found("Discord", pid: 3)]
        let cleared = hold.updated(query: "co", matches: left)
        try check(cleared.pick(in: left) == nil && cleared.updated(query: "co", matches: left).pick(in: left) == nil,
                  "the picked app left: nothing is picked, and a new sample picks nothing for the user")
        try check(cleared.moved(1, in: left).pick(in: left)?.name == "Code" && cleared.moved(-1, in: left).pick(in: left)?.name == "Discord",
                  "after a clear ↓ takes the first row and ↑ the last")
        try check(cleared.picking(left[1]).pick(in: left)?.name == "Discord", "a click picks again")
        try check(hold.updated(query: "x", matches: rows).pick(in: rows)?.name == "Code", "a new text picks the first row again")
        let firstLeft = PopoverSearchHold().updated(query: "co", matches: rows).updated(query: "co", matches: Array(rows.dropFirst()))
        try check(firstLeft.pick(in: Array(rows.dropFirst())) == nil, "the first row was the pick: when its app leaves, nothing is picked")
    }

    /// QS-U07: a lone process's group changes its id when another of its name starts or exits (it folds, and unfolds). Its row and
    /// its pick stay while its lead process does; they go when that process does.
    private static func aLoneProcessKeepsItsRowWhenItsGroupFolds() throws {
        let alone = [found("Node Editor", pid: 1), process("node", id: "process:40:1", pid: 40)]
        var hold = PopoverSearchHold().updated(query: "node", matches: alone).picking(alone[1])
        let folded = [process("node", id: "folded:node", pid: 40), found("Node Editor", pid: 1)]
        hold = hold.updated(query: "node", matches: folded)
        try check(hold.rows(folded, query: "node").map(\.name) == ["Node Editor", "node"], "a second node starts: the row keeps its place")
        try check(hold.pick(in: folded)?.id == "folded:node", "and stays picked, under its new group")
        let unfolded = [found("Node Editor", pid: 1), process("node", id: "process:41:1", pid: 41)]
        try check(hold.updated(query: "node", matches: unfolded).pick(in: unfolded) == nil,
                  "the first node exits: its row is another process now, and nothing is picked")
        try check(alone[0].held.id == "Node Editor" && alone[1].held.id != alone[1].id, "an app is held by its group, a lone process by its name")
    }
}
