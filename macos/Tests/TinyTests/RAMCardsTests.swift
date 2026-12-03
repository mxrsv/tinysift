import CoreGraphics
import Foundation
import TinyEngine

/// RAM's cards (RA1-RA7, BL2, BL8, AC-S7, AC-S11): the treemap adds up and hides a negative
/// remainder, Free up is ordered and "about", growth uses a series' real span, the hour is text, and a release keeps 0.5.1's RAM page.
@MainActor enum RAMCardsTests {
    private static let base = Date(timeIntervalSince1970: 1_800_000_000)
    private static let gibibyte: UInt64 = 1 << 30
    private static let mebibyte: UInt64 = 1 << 20

    static func run() async throws {
        try treemapPartsAddUpToTheUsedMemory()
        try aNegativeRemainderNeverPrintsNegative()
        try aBlockFiltersOthersToItsCategory()
        try freeUpIsOrderedAndApproximate()
        try growthUsesTheSeriesRealSpan()
        try growthSaysNothingBeforeItHasMeasured()
        try othersHaveNoRemainderAndFlagOnlyFastGrowth()
        try theHourIsTextAndNeverClaimsMoreThanItHas()
        try swapChangeSaysItsRealSpan()
        try theVerdictNamesTheHolders()
        try theVerdictStacksWhereItsWiderFigureLeavesTheSentenceTooLittle()
        try theOffPathKeepsTheOldRAMPage()
        try ramActionsOnlyAskForTheProcessTheSampleHolds()
        try aRAMTileOpensItsPanelBoundToItsProcess()
        try aHeldGridKeepsItsOrderButFollowsTheFilter()
        try aTileThatIsNotLiveOpensNothing()
        try noAppIsLeftOutOfOthersBecauseOfTheAppsBlock()
        try aLeavingPagesCloseNeverClearsThePanelTheNextPageOpened()
        print("PASS: 17 RAM cards checks (a held grid keeps its order but follows the filter, a tile that is not live opens nothing, a scaled Apps block names no footprints, a leaving page never closes the next page's panel, category sums, negative remainder, treemap areas, block filter, no empty row, Free up order, compact rows, growth span, measuring, Others, hour text, swap span, verdict, off path, actions only ask for a live process, a tile opens its panel bound to PID plus start time)")
    }

    // MARK: Fixtures

    private static func usage(used: UInt64 = 41 * gibibyte, total: UInt64 = 64 * gibibyte, parts: (UInt64, UInt64, UInt64)? = (30 * gibibyte, 5 * gibibyte, 6 * gibibyte),
                              swap: UInt64? = 1 * gibibyte) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: 38, cpuWarmingUp: false, memoryUsedBytes: used, memoryTotalBytes: total, memoryAppsBytes: parts?.0,
                       memoryWiredBytes: parts?.1, memoryCompressedBytes: parts?.2, cpuCores: [20, 17], cpuBrand: nil, logicalCores: 12, loadAverage: nil,
                       swapUsedBytes: swap, swapTotalBytes: 4 * gibibyte, memoryPressure: .normal, network: nil, networkWarmingUp: false)
    }

    private static func process(_ pid: UInt32, _ name: String, cpu: Float = 1, memory: UInt64, path: String? = nil, refusal: FfiRefusal? = nil, startOffset: UInt64 = 0) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: 1, startTime: 1_762_400_000 + UInt64(pid) + startOffset, cpuPercent: cpu, cpuMeasured: true,
                       memoryBytes: memory, executablePath: path, refusal: refusal)
    }

    private static func app(_ name: String, _ memory: UInt64, pid: UInt32) -> AppGroup {
        AppGroup(id: name.lowercased(), name: name, bundlePath: "/Applications/\(name).app", members: [process(pid, name, memory: memory)])
    }

    private static func background(_ name: String, _ memory: UInt64, pid: UInt32) -> AppGroup {
        AppGroup(id: name.lowercased(), name: name, bundlePath: nil, members: [process(pid, name, memory: memory)])
    }

    /// Thirteen applications from 4 GB down in steps of 300 MB, and a background process.
    private static var groups: [AppGroup] {
        var groups: [AppGroup] = []
        for index in 0..<13 {
            let megabytes = UInt64(4096 - index * 300)
            groups.append(app("App\(index)", megabytes * mebibyte, pid: UInt32(10 + index)))
        }
        return groups + [background("kernel_task", 100 * mebibyte, pid: 90)]
    }

    private static func sessions(working: Int, idle: Int, memory: UInt64 = gibibyte) -> [AgentSession] {
        var rows: [FfiProcessInfo] = []
        var folders: [UInt32: String] = [:]
        for index in 0..<(working + idle) {
            let pid = UInt32(500 + index)
            rows.append(process(pid, "claude", cpu: index < working ? 80 : 1, memory: memory, path: "/Users/me/.local/bin/claude"))
            folders[pid] = "/Users/me/project-\(index)"
        }
        return AgentSessions.make(rows, workingDirectories: folders)
    }

    private static func series(size: UInt64, change: Double, span: TimeInterval = 300) -> ResourceSeries {
        var series = ResourceSeries()
        let steps = Int(span / ResourceSeries.sampleInterval)
        for step in 0...steps {
            let age = span - Double(step) * ResourceSeries.sampleInterval
            series.append(Double(size) - change * Double(mebibyte) * age / span, at: base.addingTimeInterval(-age))
        }
        return series
    }

    private static func inputs(groups: [AppGroup] = RAMCardsTests.groups, sessions: [AgentSession] = [], locked: Bool = false,
                               usage: FfiSystemUsage? = RAMCardsTests.usage()) -> RAMCardsInputs {
        RAMCardsInputs(usage: usage, groups: groups, sessions: sessions, locked: locked, now: base)
    }

    // MARK: Treemap

    private static func treemapPartsAddUpToTheUsedMemory() throws {
        // 50 GB in use: the groups (29.2 GB), agents, wired and compressed hold 43.3 GB, the rest is macOS's.
        let model = RAMCardsModel(inputs(sessions: sessions(working: 1, idle: 2), usage: usage(used: 50 * gibibyte)))
        guard let composition = model.composition else { throw CheckFailure(message: "no composition") }
        try check(abs(Double(composition.total) - Double(composition.used)) < 1024, "the categories add up to the used figure: \(composition.total) of \(composition.used)")
        try check(composition.blocks.map(\.category) == [.apps, .agents, .macOS, .compressed],
                  "one block per category that reads, in the legend's order: \(composition.blocks.map(\.category))")
        try check(composition.blocks.allSatisfy { $0.bytes > 0 }, "no block is empty or negative")
        let apps = composition.blocks.first { $0.category == .apps }
        try check(apps?.note == nil, "the Apps block names no application: Free up and Others do")
        try check(composition.blocks.first { $0.category == .agents }?.note == "3 sessions", "Agents counts the live sessions")
        try check(composition.blocks.first { $0.category == .compressed }?.bytes == 6 * gibibyte, "Compressed keeps compressed memory")
        try check(RAMCardsModel(inputs(usage: usage(parts: nil))).composition == nil, "no breakdown, no treemap: nothing is invented")
    }

    private static func aNegativeRemainderNeverPrintsNegative() throws {
        // The groups hold about 41 GB of footprints, but only 21 GB is in use: they are scaled together, nothing goes negative.
        let model = RAMCardsModel(inputs(usage: usage(used: 21 * gibibyte, parts: (10 * gibibyte, 5 * gibibyte, 6 * gibibyte))))
        guard let tight = model.composition else { throw CheckFailure(message: "no composition") }
        try check(tight.split.shares.allSatisfy { $0.value >= 0 } && tight.blocks.allSatisfy { $0.bytes <= tight.used }, "no category is negative")
        try check(abs(Double(tight.total) - Double(tight.used)) < 1024, "scaled down, the categories still add up to the used figure")
        // The remainder lands in macOS: an unread 3 GB makes macOS larger by exactly that.
        let sparse = RAMCardsModel(inputs(groups: [app("Solo", 2 * gibibyte, pid: 1)], usage: usage(used: 12 * gibibyte, parts: (7 * gibibyte, 3 * gibibyte, 2 * gibibyte))))
        try check(sparse.composition?.blocks.first { $0.category == .macOS }?.bytes == 8 * gibibyte, "memory no group holds is macOS's, with wired")
    }

    private static func aBlockFiltersOthersToItsCategory() throws {
        let tool = AppGroup(id: "mytool", name: "mytool", bundlePath: nil, members: [process(80, "mytool", memory: 200 * mebibyte, path: NSHomeDirectory() + "/.local/bin/mytool")])
        let model = RAMCardsModel(inputs(groups: groups + [tool]))
        let all = model.others.rows(sort: .measure)
        let tools = model.others.rows(sort: .measure, category: .tools).map(\.id)
        let apps = model.others.rows(sort: .measure, category: .apps)
        try check(tools == ["mytool"], "Tools shows only the tool's tile: \(tools)")
        try check(apps.count == 13 && apps.allSatisfy { $0.id.hasPrefix("app") } && all.count == apps.count + 2, "Apps shows only applications, every one of them: \(apps.count) of \(all.count)")
        try check(model.others.rows(sort: .measure, category: .agents).isEmpty, "a category with no tiles shows none")
        try check(model.others.rows(sort: .measure, category: nil).count == all.count, "no category shows every tile")
    }

    // MARK: Free up

    private static func freeUpIsOrderedAndApproximate() throws {
        // Idle agents: 3 sessions x 4 GB = 12 GB; the largest application holds 8 GB.
        let model = RAMCardsModel(inputs(sessions: sessions(working: 1, idle: 3, memory: 4 * gibibyte)))
        let moves = model.freeUp
        try check(moves.count == 3 && moves.map(\.bytes) == moves.map(\.bytes).sorted(by: >), "three moves, the largest first")
        try check(moves.first?.subject == .idleAgents(count: 3, tools: [.claudeCode]) && moves.first?.bytes == 12 * gibibyte, "idle agents lead: the working session stays")
        try check(moves.first?.title == "End 3 idle agent sessions" && moves.first?.button == "Review…", "the idle move reviews, it does not end anything")
        try check(moves.dropFirst().allSatisfy { $0.button == "Quit" && $0.title.hasPrefix("Quit App") }, "an application move quits")
        try check(moves.count <= RAMRules.moves && RAMRules.moves == 3, "three moves at most (SP100)")
        try check(moves.allSatisfy { !$0.title.contains("\n") && $0.spoken == "\($0.title), about \($0.back) back" }, "one line each, no before to after")
        try check(moves[0].back.hasPrefix("12") && moves[0].back.hasSuffix("GB"), "the figure is the bytes the move releases")
        let one = RAMCardsModel(inputs(sessions: sessions(working: 0, idle: 1, memory: 9 * gibibyte)))
        try check(one.freeUp.first?.title == "End 1 idle agent session", "one idle session is singular")
        try check(RAMCardsModel(inputs(usage: nil)).freeUp.isEmpty, "no sample, no moves")
    }

    // MARK: Growing

    private static func growthUsesTheSeriesRealSpan() throws {
        let xcode = app("Xcode", 3 * gibibyte, pid: 1), chrome = app("Chrome", 4 * gibibyte, pid: 2), docker = app("Docker", 2 * gibibyte, pid: 3)
        // 410 MB over a full 5 minutes is 82 MB/min; 100 MB over only 100 s is 60 MB/min, not 20.
        let memory = ["xcode": series(size: xcode.memoryBytes ?? 0, change: 410), "chrome": series(size: chrome.memoryBytes ?? 0, change: 100, span: 100),
                      "docker": series(size: docker.memoryBytes ?? 0, change: 0)]
        let compressed = series(size: 5 * gibibyte, change: 24 * 5)
        let growth = RAMGrowth.make(apps: [xcode, chrome, docker], memory: memory, compressed: compressed)
        guard case .growing(let lead, let runnersUp) = growth else { throw CheckFailure(message: "expected a grower, got \(growth)") }
        try check(lead.name == "Xcode" && lead.megabytesPerMinute == 82, "the fastest grower leads at its rate: \(lead.megabytesPerMinute) MB/min")
        try check(runnersUp.map(\.name) == ["Chrome", "Compressed"] && runnersUp.map(\.megabytesPerMinute) == [60, 24],
                  "the runners-up use their own span (100 s -> 60 MB/min) and compressed memory competes: \(runnersUp.map(\.megabytesPerMinute))")
        try check(lead.before == (xcode.memoryBytes ?? 0) - 410 * mebibyte && lead.span == 300, "size 5 minutes ago = size now - the change")
        try check(runnersUp[0].ago == "100 s ago" && lead.ago == "5 min ago", "the caption says the real span")
        try check(runnersUp[1].groupID == nil, "compressed memory cannot be quit")
        try check(growth.alsoLine == "Also: Chrome ↑ 60 · Compressed ↑ 24 MB/min", "the runners-up share one line, the unit once: \(growth.alsoLine ?? "nil")")
        try check(growth.also.map(\.rising) == [true, true], "growing runners-up are red")
        let slow = ["xcode": series(size: 3 * gibibyte, change: 40), "chrome": series(size: 4 * gibibyte, change: 30), "docker": series(size: 2 * gibibyte, change: 0)]
        let calm = RAMGrowth.make(apps: [xcode, chrome, docker], memory: slow, compressed: series(size: 5 * gibibyte, change: 10))
        guard case .calm(let top) = calm else { throw CheckFailure(message: "expected calm, got \(calm)") }
        try check(top.map(\.calmRate) == ["+8 MB/min", "+6 MB/min", "+2 MB/min"] && top.allSatisfy { !$0.isGrowing }, "calm lists the top three at muted rates: \(top.map(\.calmRate))")
        try check(calm.alsoLine == "Xcode +8 · Chrome +6 · Compressed +2 MB/min" && calm.also.allSatisfy { !$0.rising },
                  "calm lists the top three in one muted line, no prefix: \(calm.alsoLine ?? "nil")")
        let falling = RAMGrowth.make(apps: [docker], memory: ["docker": series(size: 2 * gibibyte, change: -60)], compressed: ResourceSeries())
        guard case .calm(let shrinking) = falling else { throw CheckFailure(message: "a shrinking app is not growing") }
        try check(shrinking.first?.calmRate == "−12 MB/min", "a fall carries a real minus sign")
    }

    private static func growthSaysNothingBeforeItHasMeasured() throws {
        let xcode = app("Xcode", 3 * gibibyte, pid: 1)
        try check(RAMGrowth.make(apps: [xcode], memory: [:], compressed: ResourceSeries()) == .measuring, "no series is measuring, not calm")
        try check(RAMGrowth.measuring.alsoLine == nil, "measuring has no line under it")
        let young = series(size: 3 * gibibyte, change: 500, span: 30)
        try check(RAMGrowth.make(apps: [xcode], memory: ["xcode": young], compressed: ResourceSeries()) == .measuring,
                  "30 seconds is under the minimum span: no rate is claimed")
        try check(RAMCardsModel(inputs()).growth == .measuring, "a page with no history says it is measuring")
    }

    // MARK: Others

    private static func othersHaveNoRemainderAndFlagOnlyFastGrowth() throws {
        let model = RAMCardsModel(inputs())
        try check(model.others.entries.count == 14, "Others holds every app with a reading, drawn or not: \(model.others.entries.count)")
        try check(model.others.rows(sort: .measure).count == model.others.entries.count, "the grid holds every tile, and no remainder row (SP92, SP106)")
        let byName = model.others.rows(sort: .name).map(\.name)
        try check(byName.count == model.others.entries.count && byName == byName.sorted { $0.localizedStandardCompare($1) == .orderedAscending },
                  "Name orders every tile")
        try check(DenseRows.sorted(model.others.entries.map(RAMOthers.row), by: .name).map(\.name) == model.others.entries.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending },
                  "Name sort orders the tiles")
        try check(RAMOthers.flag(nil) == nil && RAMOthers.flag(0) == nil && RAMOthers.flag(-Double(600 * mebibyte)) == nil,
                  "no flag for an unmeasured change, no change, or a fall (SP95)")
        try check(RAMOthers.flag(Double(149 * mebibyte)) == nil, "no flag below 150 MB")
        let flag = RAMOthers.flag(Double(400 * mebibyte))
        try check(flag?.tone == .bad && flag?.text == "↑ 400 MB", "red ↑ N MB from 150 MB: \(flag?.text ?? "nil")")
        try check(RAMOthers.flag(Double(RAMRules.redChange)) != nil, "exactly RAMRules.redChange flags")
        // The 5-minute change waits for five minutes of readings (RA5).
        let small = app("Small", 300 * mebibyte, pid: 900)
        let young = RAMOthers(apps: [small], composition: nil, memory: ["small": series(size: 300 * mebibyte, change: 40, span: 120)])
        let full = RAMOthers(apps: [small], composition: nil, memory: ["small": series(size: 300 * mebibyte, change: 40, span: 300)])
        try check(young.entries.first?.change == nil && RAMOthers.row(young.entries[0]).second == nil, "two minutes of readings: no flag")
        try check(full.entries.first.map { abs(($0.change ?? 0) - 40 * Double(mebibyte)) < 1 } == true, "five minutes: the change")
        let fast = RAMOthers(apps: [small], composition: nil, memory: ["small": series(size: 300 * mebibyte, change: 200, span: 300)])
        try check(RAMOthers.row(fast.entries[0]).second?.text == "↑ 200 MB" && RAMOthers.row(full.entries[0]).second == nil, "the tile carries the flag only when it grew fast")
        // A helper joined to its app by its responsible process leaves Others with the app the treemap names (SP85).
        let chrome = "/Applications/Google Chrome.app"
        let rows = [process(10, "Google Chrome", memory: 5 * gibibyte, path: chrome + "/Contents/MacOS/Google Chrome"),
                    FfiProcessInfo(pid: 11, name: "VTDecoderXPCService", user: "me", isCurrentUser: true, parentPid: 1, startTime: 1_762_400_100,
                                   cpuPercent: 1, cpuMeasured: true, memoryBytes: 185 * mebibyte, executablePath: "/System/Library/VTDecoderXPCService",
                                   responsiblePid: 10, responsibleStartTime: 1_762_400_010, refusal: nil)]
        let joined = RAMCardsModel(inputs(groups: AppGroups.make(rows) + groups))
        try check(joined.others.entries.contains { $0.name == "Google Chrome" } && !joined.others.entries.contains { $0.name == "VTDecoderXPCService" },
                  "a helper joined to its app is not a tile of its own; the app is one")
        let alone = RAMCardsModel(inputs(groups: AppGroups.make([rows[0], FfiProcessInfo(pid: 11, name: "VTDecoderXPCService", user: "me",
            isCurrentUser: true, parentPid: 1, startTime: 1_762_400_100, cpuPercent: 1, cpuMeasured: true, memoryBytes: 185 * mebibyte,
            executablePath: "/System/Library/VTDecoderXPCService", refusal: nil)]) + groups))
        try check(alone.others.entries.contains { $0.name == "VTDecoderXPCService" }, "without a responsible process it keeps its own tile")
    }

    // MARK: The hour

    private static func record(minutes: Int, used: (Int) -> UInt64, swap: ((Int) -> UInt64)? = nil) -> MachineRecord {
        var record = MachineRecord()
        for minute in 0...minutes {
            record.append(MachineSample(at: base.addingTimeInterval(Double(minute - minutes) * 60), cpu: 10, memoryUsed: used(minute), swapUsed: swap?(minute)))
        }
        return record
    }

    private static func theHourIsTextAndNeverClaimsMoreThanItHas() throws {
        let rising = RAMHourBand(record: record(minutes: 59, used: { UInt64(38.4 * 1_073_741_824) + UInt64($0) * 60 * mebibyte }), locked: false)
        guard case let .text(used, peak) = rising.content, case .rising(let delta)? = used else { throw CheckFailure(message: "expected a rise: \(rising.content)") }
        try check(rising.title == "Last hour" && abs(Double(delta) - 59 * 60 * Double(mebibyte)) < 1, "used rose by last - first over the hour")
        try check(peak.map { $0.at == base } == true, "the peak is the highest reading, with its time")
        let steady = RAMHourBand(record: record(minutes: 59, used: { minute in 40 * gibibyte + UInt64(minute) * mebibyte }), locked: false)
        guard case .text(.steady?, _) = steady.content else { throw CheckFailure(message: "under half a gigabyte is steady") }
        let falling = RAMHourBand(record: record(minutes: 59, used: { 50 * gibibyte - UInt64($0) * 100 * mebibyte }), locked: false)
        guard case .text(.falling?, _) = falling.content else { throw CheckFailure(message: "a fall of 5.8 GB is falling") }
        let short = RAMHourBand(record: record(minutes: 23, used: { 40 * gibibyte + UInt64($0) * 100 * mebibyte }), locked: false)
        try check(short.title == "Last 23 min", "a record shorter than the hour says its real length: \(short.title)")
        try check(RAMHourBand(record: record(minutes: 2, used: { _ in gibibyte }), locked: false).content == .collecting, "two minutes is too little to claim a change")
        try check(RAMHourBand(record: MachineRecord(), locked: false).content == .collecting, "an empty record collects")
    }

    private static func swapChangeSaysItsRealSpan() throws {
        let rising = record(minutes: 59, used: { _ in gibibyte }, swap: { gibibyte + UInt64($0) * 8 * mebibyte })
        let change = RAMSwapChange.reading(record: rising)
        try check(change?.arrow?.meaning == .bad && change?.arrow?.direction == .rising && change?.text.hasSuffix("in 1 h") == true, "rising swap is red, over the hour: \(String(describing: change))")
        let flat = RAMSwapChange.reading(record: record(minutes: 59, used: { _ in gibibyte }, swap: { _ in gibibyte }))
        try check(flat?.arrow == nil && flat?.text == "no change in 1 h", "a steady swap says no change")
        let short = RAMSwapChange.reading(record: record(minutes: 20, used: { _ in gibibyte }, swap: { gibibyte + UInt64($0) * 100 * mebibyte }))
        try check(short?.text.hasSuffix("in 20 min") == true, "a short record names its span, never `1 h`: \(String(describing: short?.text))")
        try check(RAMSwapChange.reading(record: record(minutes: 59, used: { _ in gibibyte })) == nil, "swap not recorded is unavailable, never zero")
        try check(RAMSwapChange.reading(record: record(minutes: 3, used: { _ in gibibyte }, swap: { _ in gibibyte })) == nil, "three minutes is too little")
        let falling = RAMSwapChange.reading(record: record(minutes: 59, used: { _ in gibibyte }, swap: { 4 * gibibyte - UInt64($0) * 50 * mebibyte }))
        try check(falling?.arrow?.meaning == .good, "falling swap is green")
    }

    // MARK: Verdict

    private static func theVerdictNamesTheHolders() throws {
        let live = sessions(working: 1, idle: 2, memory: 10 * gibibyte)
        let model = RAMCardsModel(inputs(sessions: live))
        try check(model.verdict.total == "41" && model.verdict.unit == "of 64 GB", "the used memory leads: \(model.verdict.total) \(model.verdict.unit)")
        try check(model.verdict.second.spoken.hasPrefix("23") && model.verdict.second.spoken.hasSuffix("GB free or cached"), "the headroom line: \(model.verdict.second.spoken)")
        // Agents hold 30 GB and App0 4 GB: 34 of 41 GB.
        try check(model.verdict.sentence?.spoken == "Your agents and App0 hold 83% of memory in use.", "who holds the most: \(model.verdict.sentence?.spoken ?? "nil")")
        try check(RAMCardsModel.sentence(used: 10 * gibibyte, apps: [app("Solo", 4 * gibibyte, pid: 1)], agents: nil)?.spoken == "Solo holds 40% of memory in use.",
                  "a single holder reads as one")
        try check(RAMCardsModel.sentence(used: 0, apps: [], agents: nil) == nil, "nobody to name, no sentence")
        try check(model.verdict.side == .none, "RAM's verdict has no right column")
        try check(model.verdict.badge?.label == "Pressure" && model.verdict.badge?.word == "Normal" && model.verdict.badge?.severity == .normal, "pressure is macOS's word in a chip")
        try check(model.verdict.note?.label == "Swap" && model.verdict.note?.value.hasPrefix("1") == true && model.verdict.note?.value.hasSuffix("GB") == true, "swap is a small line with its size")
        let waiting = RAMCardsModel(RAMCardsInputs(phase: .connecting, usage: nil))
        try check(waiting.verdict.second.spoken == "Connecting…" && waiting.verdict.total == PopoverReadings.unavailable, "no sample reads as waiting, never zero")
        try check(waiting.verdict.badge == nil && waiting.verdict.note == nil && !waiting.verdict.widensFigure, "no sample leaves the chip and the swap line out")
    }

    /// RA1: the chip and the swap line widen the figure, so the one-row verdict needs 2 x 18 + 400 + 30 + 440 = 906 pt, and a CPU-style
    /// tile with a right column needs 956. Below its limit the tile takes two rows: nothing is squeezed into the 112 pt it has.
    private static func theVerdictStacksWhereItsWiderFigureLeavesTheSentenceTooLittle() throws {
        let ram = RAMCardsModel(inputs(sessions: sessions(working: 1, idle: 2, memory: 10 * gibibyte))).verdict
        try check(ram.widensFigure, "RAM's figure carries the chip and the swap line")
        try check(VerdictStyle.standard.stacks(ram, in: 905) && !VerdictStyle.standard.stacks(ram, in: 906), "RAM stacks under 906 pt, not at 906")
        let plain = VerdictContent(total: "38", unit: "%", second: VerdictLine([]), side: .load(.rising, now: "6.1", fifteen: "4.8"))
        try check(!plain.widensFigure && VerdictStyle.standard.stacks(plain, in: 955) && !VerdictStyle.standard.stacks(plain, in: 956),
                  "a tile with a right column keeps its 956 pt limit")
    }

    // MARK: Off path

    private static func theOffPathKeepsTheOldRAMPage() throws {
        let release = AppState()
        release.statsRegions = []
        try check(release.newStatsPage == nil && release.statsPage(for: .memory) == nil, "with every region off RAM routes to its 0.5.1 page")
        let others = AppState()
        others.statsRegions = [.overview, .cpu, .agents, .search]
        others.screen = .memory
        try check(others.newStatsPage == nil, "another region on does not turn RAM's cards on")
        let on = AppState()
        on.statsRegions = [.ram]
        on.screen = .memory
        try check(on.newStatsPage == .ram && on.statsPage(for: .cpu) == nil && on.statsPage(for: .overview) == nil, "only the RAM region routes the cards, and only on RAM")
        let reading = usage()
        let sample = release.statsSample(usage: reading)
        try check(sample.series == nil && sample.culprits == nil, "the release records no compressed series and no extra group")
        try check(on.statsSample(usage: reading).series?.recordsCompressed == true, "the RAM region records compressed memory for its growing card")
        try check(release.history.memoryCompressed.samples.isEmpty && release.history.appMemory.isEmpty, "a release keeps no new series")
    }

    // MARK: Identity binding (PO1, PO5, AC-S8)

    private static func state(_ rows: [FfiProcessInfo]) -> AppState {
        let state = AppState()
        state.apply(FfiProcessSnapshot(processes: rows, sampledAt: 100, cpuMeasured: true, systemUsage: usage()))
        return state
    }

    /// Only a confirmation is waiting, for this one process and kind: nothing runs before `ConfirmDialog` answers.
    private static func asks(_ actions: ActionState, _ process: FfiProcessInfo, _ kind: FfiTerminateKind) -> Bool {
        actions.pending?.target == .process(process, kind) && actions.running == nil && actions.notice == nil
    }

    private static func ramActionsOnlyAskForTheProcessTheSampleHolds() throws {
        let rows = [process(300, "Solo", memory: gibibyte), process(301, "Pinned", memory: gibibyte, refusal: .systemProcess)]
        let live = state(rows)
        let solo = try unwrap(live.groups.first { $0.name == "Solo" }, "Solo is a group")
        let soloMain = try unwrap(RAMGroupActions.main(of: solo), "Solo has a main process")
        let pinned = try unwrap(live.groups.first { $0.name == "Pinned" }, "Pinned is a group")
        try check(soloMain.identity == ProcessIdentity(pid: 300, startTime: soloMain.startTime), "a popover is bound to the group's main PID and start time")
        let calls: [(String, FfiTerminateKind, (AppGroup, AppState) -> Void)] = [
            ("the row's Quit", .graceful, { RAMGroupActions.quit($0, state: $1) }),
            ("the row's Force Quit", .force, { RAMGroupActions.forceQuit($0, state: $1) }),
            ("the popover's Quit", .graceful, { RAMGroupActions.perform(.quit, group: $0, state: $1) }),
            ("the popover's Force Quit", .force, { RAMGroupActions.perform(.forceQuit, group: $0, state: $1) })]
        for (name, kind, act) in calls {
            let state = state(rows)
            act(solo, state)
            try check(asks(state.actions, soloMain, kind), "\(name) for a live process opens its confirmation and runs nothing")
            let refused = self.state(rows)
            act(pinned, refused)
            try check(refused.actions.pending == nil && refused.actions.running == nil && refused.actions.notice?.tone == .warning,
                      "\(name) for a process core refuses says so and sends nothing")
        }
        // A group held from an earlier sample whose process has since ended, or whose PID was reused, asks for nothing.
        let later = state([process(400, "Other", memory: gibibyte)])
        let reused = state([process(300, "Solo", memory: gibibyte, startOffset: 1)])
        for (name, _, act) in calls {
            for (gone, label) in [(later, "ended"), (reused, "a reused PID")] {
                act(solo, gone)
                try check(gone.actions.pending == nil && gone.actions.running == nil && gone.actions.notice == nil, "\(name) for \(label) asks nothing")
            }
        }
        for action in [PopoverAction.openFolder, .copyPath, .endSession, .endAll(2)] {
            let state = state(rows)
            RAMGroupActions.perform(action, group: solo, state: state)
            try check(state.actions.pending == nil && state.actions.running == nil && state.actions.notice == nil, "\(action) is not a Quit and reaches nothing")
        }
    }

    /// A click on an Others tile opens the panel on that group, bound to its oldest process; another tile switches it; the panel's lines
    /// are the group's processes with the panel's own readings; closing clears it (PO1, SP87, AC-S23).
    private static func aRAMTileOpensItsPanelBoundToItsProcess() throws {
        let rows = [process(300, "Solo", memory: gibibyte), process(301, "Pinned", memory: 2 * gibibyte)]
        let live = state(rows)
        // Opening reads the list at once; a hidden window reads nothing, so this check never reaches the real engine.
        live.visible = false
        let solo = try unwrap(live.ramGroup(try unwrap(live.groups.first { $0.name == "Solo" }?.id, "Solo has an id")), "Solo is a RAM tile")
        let pinned = try unwrap(live.ramGroup(try unwrap(live.groups.first { $0.name == "Pinned" }?.id, "Pinned has an id")), "Pinned is a RAM tile")
        var selection = StatsDetailSelection()
        selection.open(solo, in: live)
        try check(selection.bound == rows[0].identity && live.detailBound == rows[0].identity && live.detailMembers == [rows[0].identity],
                  "a tile opens the panel bound to its PID plus start time, and its PIDs are the ones read")
        let model = StatsDetailPanelModel.make(opened: solo, current: live.withDetailReads(solo), page: .memory, cpu: nil, memory: nil,
                                               totalMemory: 64 * gibibyte, ports: [], live: live.detailProcesses)
        try check(model.bound == rows[0].identity && !model.ended && model.lines.map(\.pid) == [300], "the panel names that group's processes and is live")
        selection.open(pinned, in: live)
        try check(selection.tile == pinned.id && live.detailBound == rows[1].identity && live.detailMembers == [rows[1].identity],
                  "another tile switches the panel and the PIDs read")
        selection.close(in: live)
        try check(!selection.isOpen && live.detailBound == nil && live.detailMembers.isEmpty, "closing clears the panel and its PID reads")
    }

    /// With a panel open the grid holds its order (PO1) and still obeys the legend's category.
    private static func aHeldGridKeepsItsOrderButFollowsTheFilter() throws {
        let tool = AppGroup(id: "mytool", name: "mytool", bundlePath: nil, members: [process(80, "mytool", memory: 200 * mebibyte, path: NSHomeDirectory() + "/.local/bin/mytool")])
        let model = RAMCardsModel(inputs(groups: groups + [tool]))
        let all = model.others.rows(sort: .measure)
        let held = Array(all.reversed())
        let ended = DenseRow(id: "gone", name: "Gone", icon: all[0].icon, value: 1, valueText: "1 MB")
        try check(model.others.rows(held: held).map(\.id) == held.map(\.id), "a held grid keeps its order")
        try check(model.others.rows(held: held, category: .tools).map(\.id) == ["mytool"], "and the category filter")
        try check(model.others.rows(held: [ended] + held).first?.id == "gone" && model.others.rows(held: [ended] + held, category: .apps).allSatisfy { $0.id != "gone" },
                  "a held tile that ended stays in the unfiltered grid")
    }

    /// The highlight and the panel name the same tile: a tile whose group is not live opens nothing.
    private static func aTileThatIsNotLiveOpensNothing() throws {
        let rows = [process(300, "Solo", memory: gibibyte), process(301, "Pinned", memory: 2 * gibibyte)]
        let live = state(rows)
        live.visible = false
        let solo = try unwrap(live.ramGroup(try unwrap(live.groups.first { $0.name == "Solo" }?.id, "Solo has an id")), "Solo is a RAM tile")
        var selection = StatsDetailSelection()
        try check(selection.openRAMTile(solo.id, in: live) && selection.tile == solo.id, "a live tile opens its panel")
        try check(!selection.openRAMTile("folded:gone", in: live) && selection.tile == solo.id && selection.opened?.id == solo.id
                  && live.detailBound == rows[0].identity, "a tile that is not live changes neither the panel nor the highlight")
    }

    /// The Apps block names no application, so `Others` holds every app with a reading, the largest included (they were left out while the block named them),
    /// scaled or not.
    private static func noAppIsLeftOutOfOthersBecauseOfTheAppsBlock() throws {
        for (label, model) in [("scaled", RAMCardsModel(inputs(usage: usage(used: 2 * gibibyte)))), ("unscaled", RAMCardsModel(inputs()))] {
            let names = Set(model.others.entries.map(\.name))
            try check(["App0", "App1", "App2"].allSatisfy(names.contains), "the three largest apps are tiles of Others, \(label): \(names.sorted())")
            try check(model.composition?.blocks.first { $0.category == .apps }?.note == nil, "the Apps block names nothing, \(label)")
        }
    }

    /// A page that is leaving closes its own panel only: the page the user landed on may already have opened its own.
    private static func aLeavingPagesCloseNeverClearsThePanelTheNextPageOpened() throws {
        let rows = [process(300, "Solo", memory: gibibyte), process(301, "Pinned", memory: 2 * gibibyte)]
        let live = state(rows)
        live.visible = false
        let x = try unwrap(live.ramGroup(try unwrap(live.groups.first { $0.name == "Solo" }?.id, "Solo has an id")), "Solo is a RAM tile")
        let y = try unwrap(live.ramGroup(try unwrap(live.groups.first { $0.name == "Pinned" }?.id, "Pinned has an id")), "Pinned is a RAM tile")
        var leaving = StatsDetailSelection(), landing = StatsDetailSelection()
        leaving.open(x, in: live)
        landing.open(y, in: live)
        leaving.close(in: live)
        try check(live.detailBound == rows[1].identity && live.detailMembers == [rows[1].identity], "open for X, close for Y: the panel stays on the landing page's subject")
        landing.close(in: live)
        try check(live.detailBound == nil && live.detailMembers.isEmpty, "a page that still owns the panel clears it")
    }

    private static func unwrap<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }
}
