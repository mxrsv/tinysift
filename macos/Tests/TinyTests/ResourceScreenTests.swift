import Foundation
import TinyEngine

/// The CPU and RAM screens' rules: the chart never joins across a gap, a row's figures need a current sample, an agent counts once,
/// and a selection never jumps.
enum ResourceScreenTests {
    static func run() throws {
        try aGapIsNeverDrawnAsALine()
        try aShortRecordKeepsTheRangeAndHasNoGapBeforeIt()
        try thinningKeepsTheSpike()
        try thePointerFindsNothingInAGap()
        try unmeasuredCPUIsAGapNotZero()
        try anAgentCountsOnce()
        try figuresNeedACurrentSample()
        try barsShareTheirCeilings()
        try aPartialTotalIsAFloor()
        try aSelectionNeverJumps()
        try anEndedRowKeepsWhatItWas()
        try actionsKeepTheirOwnProcess()
        try aPortNeedsTheSameProcess()
        try loadAndScaleRead()
        try memoryFiguresFitAndMeasure()
        print("PASS: 15 resource screen checks (gaps, range, thinning, pointer, unmeasured, one count per agent, current sample, bars, floors, selection, ended, targets, ports, core kinds, load and scale, memory figures)")
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw CheckFailure(message: "a resource screen fixture is missing a row") }
        return value
    }

    private static let start = Date(timeIntervalSinceReferenceDate: 700_000_000)

    private static func record(_ readings: [(seconds: TimeInterval, cpu: Double?)]) -> MachineRecord {
        var record = MachineRecord()
        for reading in readings { record.append(MachineSample(at: start.addingTimeInterval(reading.seconds), cpu: reading.cpu, memoryUsed: reading.cpu.map { UInt64($0) })) }
        return record
    }

    private static func aGapIsNeverDrawnAsALine() throws {
        let model = MachineChartModel(record: record([(0, 10), (10, 20), (1000, 30), (1010, 40)]), range: .oneHour, measure: .cpu)
        try check(model.runs.count == 2, "a silence splits the line")
        try check(model.gaps == [start.addingTimeInterval(10)...start.addingTimeInterval(1000)], "the gap runs between the two readings around it")
        try check(model.peak == 40 && model.latest == 40, "peak and latest read the record")
    }

    private static func aShortRecordKeepsTheRangeAndHasNoGapBeforeIt() throws {
        let model = MachineChartModel(record: record([(0, 10), (10, 20)]), range: .oneHour, measure: .cpu)
        let newest = start.addingTimeInterval(10)
        try check(model.domain == newest.addingTimeInterval(-3600)...newest, "the range is the whole hour, ending at the newest reading")
        try check(model.gaps.isEmpty, "the time before the record is empty, not a gap")
        try check(model.ticks.count == MachineChartModel.tickCount && model.ticks.first == model.domain?.lowerBound && model.ticks.last == newest, "the clock spans the range")
        let empty = MachineChartModel(record: MachineRecord(), range: .fiveMinutes, measure: .cpu)
        try check(empty.domain == nil && empty.peak == nil && empty.ticks.isEmpty, "no readings draw nothing")
    }

    private static func thinningKeepsTheSpike() throws {
        var readings = (0..<2000).map { (seconds: TimeInterval($0) * 10, cpu: Optional(5.0)) }
        readings[1234].cpu = 99
        let model = MachineChartModel(record: record(readings), range: .sixHours, measure: .cpu, pointLimit: 100)
        let drawn = model.runs.joined()
        try check(drawn.count <= 101, "a long range draws no more points than it has room for")
        try check(drawn.map(\.value).max() == 99 && model.peak == 99, "a spike survives thinning")
        let short = MachineChartModel(record: record([(0, 1), (10, 2), (20, 3)]), range: .fiveMinutes, measure: .cpu)
        try check(short.runs.joined().count == 3, "a short range keeps every reading")
    }

    private static func thePointerFindsNothingInAGap() throws {
        let model = MachineChartModel(record: record([(0, 10), (10, 20), (1000, 30)]), range: .oneHour, measure: .cpu)
        try check(model.nearest(to: start.addingTimeInterval(11))?.value == 20, "a reading close by")
        try check(model.nearest(to: start.addingTimeInterval(500)) == nil, "nothing in the middle of a gap")
        try check(model.nearest(to: start.addingTimeInterval(-500)) == nil, "nothing before the record")
    }

    private static func unmeasuredCPUIsAGapNotZero() throws {
        let model = MachineChartModel(record: record([(0, 10), (10, nil), (20, 30)]), range: .oneHour, measure: .cpu)
        try check(model.runs.count == 2 && !model.runs.joined().contains { $0.value == 0 }, "a reading nobody measured breaks the line and is never zero")
    }

    private static func process(_ pid: UInt32, _ name: String, parent: UInt32 = 1, cpu: Float? = 10, memory: UInt64? = 100, path: String? = nil, start: UInt64? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: start ?? UInt64(pid), cpuPercent: cpu,
                       cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: path, refusal: nil)
    }

    private static let editor = "/Applications/Editor.app/Contents/MacOS/Editor"

    /// An editor, an agent started from its terminal with one child, and a daemon.
    private static func table(current: Bool = true, listeners: [FfiListener] = []) -> ResourceTable {
        let rows = [process(1, "launchd", parent: 0), process(10, "Editor", cpu: 50, memory: 500, path: editor),
                    process(20, "claude", parent: 10, cpu: 30, memory: 300, path: "/bin/claude"), process(21, "node", parent: 20, cpu: 5, memory: 50),
                    process(30, "daemon", cpu: 200, memory: 1000)]
        return ResourceTable(sessions: AgentSessions.make(rows, workingDirectories: [20: "/dev/tinysift"]), groups: AppGroups.make(rows), processes: rows,
                             listeners: listeners, current: current)
    }

    private static func anAgentCountsOnce() throws {
        let table = table()
        let editor = try require(table.groups.first { $0.name == "Editor" })
        try check(editor.members.map(\.pid) == [10], "what a session counts leaves the editor it was started from")
        try check(editor.cpuPercent == 50 && editor.memoryBytes == 500, "the editor's total is its own")
        let rows = table.rows(for: .cpu)
        try check(rows.first { $0.group == .agents }?.name == "tinysift" && rows.first { $0.group == .agents }?.value == ResourceFormat.percent(35), "the session sums itself and its child")
        try check(rows.first { $0.name == "daemon" }?.group == .background && rows.first { $0.name == "Editor" }?.group == .apps, "a lone process is not an app")
        let alone = process(5, "claude", path: "/bin/claude")
        let session = AgentSessions.make([alone], workingDirectories: [:])
        try check(ResourceTable.withoutSessions(AppGroups.make([alone]), sessions: session).isEmpty, "a group the session emptied has no row")
    }

    private static func figuresNeedACurrentSample() throws {
        let stale = table(current: false)
        let rows = stale.rows(for: .cpu)
        try check(!rows.isEmpty && rows.allSatisfy { $0.value == nil && $0.other == nil && $0.share == nil }, "without a current sample a row keeps its name and shows no figure")
        try check(rows.first { $0.name == "daemon" }?.metrics[.cpu] == 200, "the order still holds")
        let detail = try require(stale.detail(of: .session(table().sessions[0].id), page: .cpu))
        try check(detail.number == nil && detail.facts.first?.value == PopoverReadings.unavailable, "nor does the pane")
    }

    private static func barsShareTheirCeilings() throws {
        let table = table()
        let cpu = table.rows(for: .cpu), memory = table.rows(for: .memory)
        try check(cpu.first { $0.name == "daemon" }?.share == 1 && cpu.first { $0.name == "Editor" }?.share == 0.25, "CPU bars share the busiest row above one core")
        try check(memory.first { $0.name == "daemon" }?.share == 1 && memory.first { $0.name == "Editor" }?.share == 0.5, "RAM bars scale to the largest row")
        let small = ResourceTable(sessions: [], groups: AppGroups.make([process(9, "quiet", cpu: 50)]), processes: [], current: true)
        try check(small.rows(for: .cpu).first?.share == 0.5, "below one core the scale stays one core")
        try check(cpu.first { $0.name == "Editor" }?.value == ResourceFormat.percent(50) && memory.first { $0.name == "Editor" }?.other == ResourceFormat.percent(50),
                  "each page leads with its measure and keeps the other second")
    }

    private static func aPartialTotalIsAFloor() throws {
        let rows = [process(40, "Editor", cpu: 50, memory: 500, path: editor), process(41, "Helper", parent: 40, cpu: nil, memory: nil, path: "/Applications/Editor.app/Contents/Helper")]
        let table = ResourceTable(sessions: [], groups: AppGroups.make(rows), processes: rows, current: true)
        let row = try require(table.rows(for: .cpu).first)
        try check(row.value == ResourceFormat.percent(50) + "+" && row.other?.hasSuffix("+") == true, "a total with unread members says it is a floor")
        let detail = try require(table.detail(of: row.id, page: .cpu))
        try check(detail.number == ResourceFormat.decimal(50, digits: 0) && detail.unit == "%" && detail.mark == .atLeast,
                  "the pane's number, its unit and the floor's + are three parts")
    }

    private static func aSelectionNeverJumps() throws {
        let rows = table().rows(for: .cpu)
        try check(ResourceTable.selection(current: nil, opened: nil, rows: rows, sort: .cpu) == rows.first { $0.name == "daemon" }?.id, "nothing chosen yet: the busiest row")
        try check(ResourceTable.selection(current: nil, opened: nil, rows: [], sort: .cpu) == nil, "no rows, no selection")
        let gone = ResourceRowID.group("process:99:99")
        try check(ResourceTable.selection(current: gone, opened: nil, rows: rows, sort: .cpu) == gone, "a choice whose row left stays")
        let editor = try require(rows.first { $0.name == "Editor" }?.id)
        try check(ResourceTable.selection(current: nil, opened: editor, rows: rows, sort: .cpu) == editor, "the popover's app opens chosen")
        try check(ResourceTable.selection(current: gone, opened: editor, rows: rows, sort: .cpu) == gone, "a later sample does not take the user's choice back")
    }

    private static func anEndedRowKeepsWhatItWas() throws {
        let table = table()
        let id = ResourceRowID.session(table.sessions[0].id)
        let ended = ResourceTable.ended(try require(table.detail(of: id, page: .cpu)))
        try check(ended.title == "tinysift" && ended.number == nil && ended.unitLine == ResourceTable.endedWord, "it says Ended and shows no reading")
        try check(ended.facts.map(\.label) == ["PID", "Parent", "Repo", "Runs from"], "it keeps who it was and drops what it no longer has: \(ended.facts.map(\.label))")
        try check(ended.facts.first { $0.label == "Parent" }?.value == "Editor (10)" && ended.facts.first { $0.label == "Repo" }?.value == "tinysift", "by name")
    }

    private static func actionsKeepTheirOwnProcess() throws {
        let table = table()
        guard case .process(let root)? = table.target(of: .session(table.sessions[0].id)) else { throw CheckFailure(message: "a session's action goes to its root") }
        try check(root.identity == table.sessions[0].root, "the session's root, with its start time")
        guard case .app(let group)? = table.target(of: .group(try require(table.groups.first { $0.name == "Editor" }).id)) else { throw CheckFailure(message: "an app's action goes through AppQuit") }
        try check(group.bundlePath == "/Applications/Editor.app", "the app")
        try check(table.target(of: .group("process:99:99")) == nil && table.detail(of: .group("process:99:99"), page: .cpu) == nil, "a row that left has no target")
        try check(table.pid(of: .group(group.id)) == 10, "an app's PID is its oldest process")
    }

    private static func aPortNeedsTheSameProcess() throws {
        func listener(_ port: UInt16, pid: UInt32, start: UInt64) -> FfiListener {
            FfiListener(port: port, address: "127.0.0.1", pid: pid, process: process(pid, "x", start: start), refusal: nil, actionable: true)
        }
        let table = table(listeners: [listener(3000, pid: 21, start: 21), listener(3000, pid: 21, start: 21), listener(80, pid: 21, start: 21), listener(9000, pid: 30, start: 7)])
        let session = try require(table.detail(of: .session(table.sessions[0].id), page: .cpu))
        try check(session.facts.first { $0.label == "Port" }?.value == "80, 3000", "a session lists its children's ports once each")
        let daemon = try require(table.detail(of: try require(table.rows(for: .cpu).first { $0.name == "daemon" }?.id), page: .cpu))
        try check(!daemon.facts.contains { $0.label == "Port" }, "a reused PID's port is not this process's")
    }

    private static func memoryFiguresFitAndMeasure() throws {
        let gigabyte: UInt64 = 1 << 30
        let dot = ResourceFormat.decimal(1.5, digits: 1).dropFirst().first.map(String.init) ?? "."
        try check(ResourceTable.rowBytes(gigabyte * 21 / 5) == "4\(dot)2 GB", "gigabytes keep one decimal")
        try check(ResourceTable.rowBytes(gigabyte * 9 / 10) == "922 MB", "megabytes keep none, so the column holds them")
        try check(ResourceTable.rowBytes(2048) == "2 KB", "kilobytes")
        // `Double.init` on a UInt64 is `init(bitPattern:)`: a real byte count must stay a real number all the way to the chart.
        var record = MachineRecord()
        record.append(MachineSample(at: start, cpu: nil, memoryUsed: gigabyte))
        try check(MachineChartModel(record: record, range: .oneHour, measure: .memoryUsed).peak == Double(gigabyte), "the chart reads bytes as bytes")
        try check(table().rows(for: .memory).first { $0.name == "daemon" }?.metrics[.memory] == 1000, "the sort reads bytes as bytes")
        try check(ResourcePage.cpu.sorts == [.cpu, .name] && ResourcePage.memory.sorts == [.memory, .name], "a page sorts by its own measure or name, never the other page's")
    }

    private static func loadAndScaleRead() throws {
        let locale = ResourceFormat.decimal(8.8, digits: 1)
        try check(MachineReadingText.load(one: 8.8, five: 5.4, fifteen: 4.1).hasPrefix(locale + " · "), "load reads as three figures")
        try check(MachineReadingText.memoryScale(total: 100, peak: 50) == 100, "the scale is the Mac's RAM")
        try check(MachineReadingText.memoryScale(total: nil, peak: 50) == 50, "unread RAM still fits the line")
        try check(MachineReadingText.memoryScale(total: nil, peak: nil) == 1, "nothing read never divides by zero")
        try check(MachineReadingText.memoryLabels(top: 1).allSatisfy(\.isEmpty), "nothing read names no scale")
        try check(MachineReadingText.memoryLabels(top: 1_073_741_824).last == ResourceFormat.bytes(1_073_741_824), "a read scale names its top")
    }
}
