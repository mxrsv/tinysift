import AppKit
import TinyEngine

/// The shared blocks' rules: filtering, grouping, order, the bar's colour and the tool tokens.
@MainActor enum StatsBlocksTests {
    static func run() throws {
        try searchCoversNamePidRepoAndTool()
        try groupsKeepTheirOrderAndCountWhatIsLeft()
        try sortPutsUnreadRowsLastAndBreaksTies()
        try aPageOrderSurvivesWithoutASort()
        try onlyTheSelectedPlainRowIsBlue()
        try arrowsStopAtTheEnds()
        try aFrozenListKeepsItsOrderAndItsFigures()
        try limitSharesStayInRange()
        try limitTilesMapFromReadings()
        try toolTokensMeetContrast()
        try toolMarksDecodeAsVectors()
        try theLaneBarMeetsContrast()
        try agentSessionsFoldIntoOneRow()
        print("PASS: 13 stats block checks (search, groups, sort, page order, bar colour, arrows, frozen order, limit shares, limit tiles from readings, tool contrast, tool marks decode, lane contrast, folded Agents row)")
    }

    private static func row(_ name: String, group: StatsGroup? = nil, tool: AgentTool? = nil, pid: Int? = nil, repo: String? = nil,
                            cpu: Double? = nil, value: String? = nil) -> StatsRow<String> {
        StatsRow(id: name, name: name, sub: tool?.displayName, value: value, tool: tool, group: group, pid: pid, repo: repo,
                 metrics: cpu.map { [.cpu: $0] } ?? [:])
    }

    private static func searchCoversNamePidRepoAndTool() throws {
        let session = row("tinysift", tool: .codex, pid: 48_213, repo: "~/dev/tinysift")
        try check(session.matches("TINY"), "the name, ignoring case")
        try check(session.matches("4821"), "the PID")
        try check(session.matches("~/dev"), "the repo")
        try check(session.matches("codex"), "the tool")
        try check(session.matches("  "), "a blank query keeps everything")
        try check(!session.matches("chrome"), "anything else is filtered out")
    }

    private static func groupsKeepTheirOrderAndCountWhatIsLeft() throws {
        let rows = [row("Safari", group: .apps), row("Spotify", group: .apps), row("tinysift", group: .agents)]
        let all = StatsTable.sections(rows, query: "", sort: nil)
        try check(all.map(\.group) == [.agents, .apps], "Agents comes before Apps")
        try check(StatsGroup.allCases == [.agents, .apps, .background], "Background comes last")
        let filtered = StatsTable.sections(rows, query: "sa", sort: nil)
        try check(filtered.map(\.group) == [.apps] && filtered[0].rows.count == 1, "an empty group goes and a count is what the search left")
        try check(StatsTable.sections(rows, query: "nothing", sort: nil).isEmpty, "no match leaves no sections")
    }

    private static func sortPutsUnreadRowsLastAndBreaksTies() throws {
        let rows = [row("unread", pid: 1), row("low", pid: 2, cpu: 1), row("tie b", pid: 9, cpu: 50), row("tie a", pid: 3, cpu: 50)]
        try check(StatsTable.sorted(rows, by: .cpu).map(\.name) == ["tie a", "tie b", "low", "unread"], "largest first, PID on a tie, unread last")
        try check(StatsTable.sorted(rows, by: .name).map(\.name) == ["low", "tie a", "tie b", "unread"], "by name")
    }

    private static func aPageOrderSurvivesWithoutASort() throws {
        let rows = [row("claude", cpu: 1), row("node", cpu: 9)]
        try check(StatsTable.sections(rows, query: "", sort: nil)[0].rows.map(\.name) == ["claude", "node"], "a process tree keeps its order")
    }

    private static func onlyTheSelectedPlainRowIsBlue() throws {
        let plain = row("Safari"), agent = row("tinysift", tool: .codex)
        try check(plain.barRole(selected: true) == .data && plain.barRole(selected: false) == .neutral, "a plain row is blue only when selected")
        try check(agent.barRole(selected: false) == .tool(.codex) && agent.barRole(selected: true) == .tool(.codex), "an agent always wears its tool")
        try check(row("x").spoken == "x, unavailable", "an unread value is spoken as unavailable, not zero")
    }

    private static func arrowsStopAtTheEnds() throws {
        let ids = ["a", "b"]
        try check(StatsTable.neighbour(of: "a", in: ids, movingDown: true) == "b", "down moves on")
        try check(StatsTable.neighbour(of: "b", in: ids, movingDown: true) == "b", "the last row stays")
        try check(StatsTable.neighbour(of: "a", in: ids, movingDown: false) == "a", "the first row stays")
        try check(StatsTable.neighbour(of: nil, in: ids, movingDown: true) == "a", "no selection starts at the top")
        try check(StatsTable.neighbour(of: "gone", in: [String](), movingDown: true) == nil, "an empty list has nowhere to go")
    }

    /// While a menu is open the rows keep the order they had; a row that left is gone, one that arrived goes last, and the
    /// figures are the fresh ones.
    private static func aFrozenListKeepsItsOrderAndItsFigures() throws {
        let before = [row("a", cpu: 50), row("b", cpu: 40), row("c", cpu: 30)]
        let frozen = StatsTable.sorted(before, by: .cpu).map(\.id)
        let after = [row("c", cpu: 90), row("b", cpu: 40), row("d", cpu: 95), row("e", cpu: 10)]
        let held = StatsTable.reorder(StatsTable.sorted(after, by: .cpu), following: frozen)
        try check(held.map(\.id) == ["b", "c", "d", "e"], "kept rows hold their place, a row that left is gone, new rows go last in their own order")
        try check(held.first { $0.id == "c" }?.metrics[.cpu] == 90, "a held row still shows its fresh figure")
        try check(StatsTable.reorder(after, following: []).map(\.id) == after.map(\.id), "nothing frozen leaves the order alone")
    }

    private static func limitSharesStayInRange() throws {
        let window = AgentLimitWindow(label: "Weekly", percentLeft: 62.4, resetsIn: "1h")
        try check(window.percentText == "62", "percent left is whole")
        try check(AgentLimitWindow(label: "x", percentLeft: 140, resetsIn: "").leftShare == 1, "over-reporting clamps")
        try check(AgentLimitWindow(label: "x", percentLeft: -3, resetsIn: "").leftShare == 0, "under-reporting clamps")
        try check(window.spoken(tool: .codex) == "Codex, Weekly, 62 percent left, resets in 1h", "VoiceOver says what is left and when it resets")
    }

    private static func limitTilesMapFromReadings() throws {
        let now = Date(timeIntervalSince1970: 2_000_000)
        func reading(_ minutes: Int, used: Double, resetsIn: TimeInterval, age: TimeInterval = 10) -> AgentLimitOutcome {
            .reading(AgentLimitReading(tool: .claudeCode, windows: [.init(minutes: minutes, usedPercent: used, resetsAt: now.addingTimeInterval(resetsIn))],
                                       readAt: now.addingTimeInterval(-age)))
        }
        func windows(_ outcome: AgentLimitOutcome) throws -> [AgentLimitWindow] {
            guard let tile = AgentLimitTile(tool: .claudeCode, outcome: outcome, at: now), case .windows(let windows) = tile.content else {
                try check(false, "a current reading has windows")
                return []
            }
            return windows
        }
        let fresh = try windows(reading(300, used: 38, resetsIn: 6000)).first
        try check(fresh?.label == "5-hour" && fresh?.percentLeft == 62 && fresh?.resetsIn == "1h 40m", "label, percent left and reset time come from the reading")
        try check(fresh?.age == nil && fresh?.resetLine == "resets in 1h 40m", "a reading under two minutes old shows no age")
        let weekly = try windows(reading(10080, used: 0, resetsIn: 3600)).first
        try check(weekly?.label == "Weekly", "10080 minutes is Weekly")
        let other = try windows(reading(60, used: 0, resetsIn: 3600)).first
        try check(other?.label == "60 min", "an unknown window is named by its length")
        let old = try windows(reading(300, used: 38, resetsIn: 6000, age: 14 * 60)).first
        try check(old?.resetLine == "resets in 1h 40m · 14m ago", "an older reading keeps its reset time and adds its age")
        try check(old?.spoken(tool: .claudeCode).hasSuffix("resets in 1h 40m, read 14m ago") == true, "VoiceOver hears the age")
        try check(AgentLimitWindow.ageText(119) == nil && AgentLimitWindow.ageText(120) == "2m ago" && AgentLimitWindow.ageText(7200) == "2h ago"
                  && AgentLimitWindow.ageText(172_800) == "2d ago", "age wording")
        try check(AgentLimitWindow.resetText(20) == "1m" && AgentLimitWindow.resetText(7200) == "2h" && AgentLimitWindow.resetText(446_400) == "5d 4h",
                  "reset wording, never zero")
        try check(AgentLimitTile(tool: .codex, outcome: .noReading, at: now) == nil, "no reading has no tile, so nothing is invented")
        try check(AgentLimitTile(tool: .claudeCode, outcome: reading(300, used: 100, resetsIn: -1), at: now) == nil, "a window past its reset is dropped, never drawn as 0%")
        if case .unavailable? = AgentLimitTile(tool: .codex, outcome: .unrecognised, at: now)?.content {} else { try check(false, "a shape this build cannot read is unavailable, never a number") }
        try check(AgentLimitTile(tool: .codex, outcome: .unrecognised, at: now)?.spoken == "Codex limits unavailable", "VoiceOver says it is unavailable")
    }

    private static func toolTokensMeetContrast() throws {
        for tool in AgentTool.allCases {
            let tone = tool.tone
            try check(Theme.contrast(NSColor(hex: tone.inkHex), NSColor(hex: tone.fillHex)) >= 4.5, "\(tool) ink on its fill")
            try check(Theme.contrast(NSColor(hex: tone.darkMarkHex), Theme.tileDark) >= 3, "\(tool) mark on a dark tile")
            try check(Theme.contrast(NSColor(hex: tone.lightMarkHex), Theme.tileLight) >= 3, "\(tool) mark on a light tile")
        }
    }

    /// Every tool's own logo (owner, 2026-12-15: never a mark drawn here) decodes cleanly as a vector and names its source.
    private static func toolMarksDecodeAsVectors() throws {
        var uniqueSVGs: Set<String> = []
        for tool in AgentTool.allCases {
            let image = NSImage(data: Data(tool.logoSVG.utf8))
            try check(image != nil, "\(tool)'s vector mark decodes")
            uniqueSVGs.insert(tool.logoSVG)
        }
        try check(uniqueSVGs.count == AgentTool.allCases.count, "each tool has a distinct logo")
        try check(AgentTool.codex.logoSource == "openai.svg" && InstalledAgentIcon.bundleIDs(for: .codex).isEmpty,
                  "Codex shows the ChatGPT logo, an installed Codex app or not")
        for tool in AgentTool.allCases {
            try check(tool.logoSource.hasSuffix(".svg") && !tool.logoSource.isEmpty, "\(tool)'s logo names the brand file it comes from")
            try check(!tool.logoSVG.contains("stroke="), "\(tool)'s logo is the brand's filled artwork, not a stroked mark drawn here")
        }
    }

    /// Design language, Contrast: a bar part reaches 3:1 on its tile, which in dark is the panel's surface.
    private static func theLaneBarMeetsContrast() throws {
        let lane = NSColor(hex: Theme.laneHex)
        try check(Theme.contrast(lane, Theme.tileDark) >= 3, "the lane bar on a dark card")
        try check(Theme.contrast(lane, Theme.tileLight) >= 3, "the lane bar on a light tile")
        try check(Theme.contrast(.white, lane) >= 4.5, "white text on the lane bar")
    }

    /// Stats pages BL3: on CPU and RAM every live session folds into one `Agents · N` row that sorts with the apps by its total.
    private static func agentSessionsFoldIntoOneRow() throws {
        func process(_ pid: UInt32, _ name: String, parent: UInt32 = 1, cpu: Float, memory: UInt64, path: String? = nil) -> FfiProcessInfo {
            FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(pid), cpuPercent: cpu,
                           cpuMeasured: true, memoryBytes: memory, executablePath: path, refusal: nil)
        }
        // A Claude Code session started from an editor's terminal with one child, a Codex session, the editor and a daemon.
        let rows = [process(1, "launchd", parent: 0, cpu: 0, memory: 10),
                    process(10, "Editor", cpu: 50, memory: 500, path: "/Applications/Editor.app/Contents/MacOS/Editor"),
                    process(20, "claude", parent: 10, cpu: 30, memory: 300, path: "/bin/claude"), process(21, "node", parent: 20, cpu: 45, memory: 50),
                    process(40, "codex", cpu: 20, memory: 200, path: "/bin/codex"), process(30, "daemon", cpu: 60, memory: 1000)]
        let table = ResourceTable(sessions: AgentSessions.make(rows, workingDirectories: [20: "/dev/tinysift", 40: "/dev/site"]),
                                  groups: AppGroups.make(rows), processes: rows, current: true)
        let cpu = table.rows(for: .cpu, foldingSessions: true)
        guard let folded = cpu.first(where: { $0.id == .agents }) else { throw CheckFailure(message: "the folded Agents row is missing") }
        try check(cpu.filter { $0.id == .agents }.count == 1 && !cpu.contains { $0.group == .agents }, "every session folds into one row")
        try check(folded.name == "Agents · 2", "N is the live sessions")
        try check(folded.metrics[.cpu] == 95 && folded.metrics[.memory] == 550, "the row carries the sessions' summed CPU and memory")
        try check(folded.icon == .tools([.claudeCode, .codex]) && folded.group == .apps, "it wears the running tools' logos and sits with the apps")
        try check(StatsTable.sorted(cpu, by: .cpu).first?.id == .agents, "it leads when agents use the most")
        let memory = StatsTable.sorted(table.rows(for: .memory, foldingSessions: true), by: .memory)
        try check(memory.map(\.name).prefix(2) == ["daemon", "Agents · 2"], "it takes its place by its total, never first by rule")
        try check(table.target(of: .agents) == nil && table.detail(of: .agents, page: .cpu) == nil, "it opens Agents: no popover, no quit")
        try check(table.rows(for: .cpu).filter { $0.group == .agents }.count == 2, "without the fold each session keeps its row")
        let idle = ResourceTable(sessions: [], groups: AppGroups.make(rows), processes: rows, current: true)
        try check(!idle.rows(for: .cpu, foldingSessions: true).contains { $0.id == .agents }, "no live session, no row")
    }
}
