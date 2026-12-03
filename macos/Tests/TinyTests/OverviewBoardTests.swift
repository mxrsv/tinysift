import Foundation
import TinyEngine

/// Overview's board (OV1-OV10, BL7, BL8, AC-S7, AC-S11): each figure derived in the right
/// direction, the sentence against what needs attention, sparse and locked data, the real inputs of the attention rules, and the
/// off path where a release keeps 0.5.1's Overview.
@MainActor enum OverviewBoardTests {
    private static let base = Date(timeIntervalSince1970: 1_800_000_000)
    private static let gibibyte: UInt64 = 1 << 30

    static func run() async throws {
        try coresFreeAreWholeCoresLeftOfTheMachine()
        try trendAndRamAreDerivedFromTheSample()
        try diskChangeHasTheRightSignSpanAndRunway()
        try networkTotalsIntegrateTheRecordOverItsRealSpan()
        try batteryAndDrainSayOnlyWhatIsRead()
        try limitsSessionsAndTheSentence()
        try theHeroSwapsBetweenSentenceAndAttention()
        try topAppsAreApplicationsOnly()
        try await theAttentionRulesReadTheRealInputs()
        try theOffPathKeepsTheOldOverview()
        print("PASS: 10 Overview board checks (cores free, trend and RAM, disk change, network totals and span, battery, limits and sentence, hero swap, top apps, attention inputs, off path, grid shares)")
    }

    private static func usage(cpu: Float? = 38, warming: Bool = false, cores: UInt32? = 12, load: FfiLoadAverage? = nil, used: UInt64? = 41 * gibibyte,
                              total: UInt64? = 64 * gibibyte, parts: (UInt64, UInt64, UInt64)? = nil, network: FfiNetworkThroughput? = nil,
                              pressure: FfiMemoryPressure? = .normal) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: cpu, cpuWarmingUp: warming, memoryUsedBytes: used, memoryTotalBytes: total, memoryAppsBytes: parts?.0,
                       memoryWiredBytes: parts?.1, memoryCompressedBytes: parts?.2, cpuCores: [20, 17, 92, 71], cpuBrand: nil, logicalCores: cores,
                       loadAverage: load, swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: pressure, network: network, networkWarmingUp: false)
    }

    private static func coresFreeAreWholeCoresLeftOfTheMachine() throws {
        try check(OverviewCPU.coresFree(busy: 38, cores: 12) == 7, "38% of 12 cores leaves floor(7.44) = 7")
        try check(OverviewCPU.coresFree(busy: 0, cores: 12) == 12 && OverviewCPU.coresFree(busy: 100, cores: 12) == 0, "idle frees all, full frees none")
        try check(OverviewCPU.coresFree(busy: 90, cores: 10) == 1, "90% of 10 leaves one core, though 1 - 0.9 is not exactly 0.1")
        try check(OverviewCPU.coresFree(busy: 99.9, cores: 12) == 0 && OverviewCPU.coresFree(busy: -5, cores: 12) == 12, "never below 0 nor above the cores")
        let tile = OverviewCPU(usage: usage(), kinds: nil)
        try check(tile?.percent == 38 && tile?.second == "7 of 12 cores free", "the tile says the total, then the headroom")
        try check(OverviewCPU(usage: usage(cpu: nil), kinds: nil) == nil && OverviewCPU(usage: usage(warming: true), kinds: nil) == nil,
                  "an unread or warming-up CPU has no tile, never a zero")
        try check(OverviewCPU(usage: usage(cores: nil), kinds: nil)?.second == "2 of 4 cores free", "without a logical count the per-core readings give the cores")
    }

    private static func trendAndRamAreDerivedFromTheSample() throws {
        func trend(_ one: Double, _ fifteen: Double) -> LoadTrend? {
            OverviewCPU(usage: usage(load: FfiLoadAverage(one: one, five: one, fifteen: fifteen)), kinds: nil)?.trend
        }
        try check(trend(6.1, 4.8) == .rising && trend(3.0, 4.8) == .easing && trend(4.9, 4.8) == .steady, "1 min against 15 min, steady inside 10%")
        try check(trend(6.1, 4.8)?.arrow.meaning == .bad && trend(3.0, 4.8)?.arrow.meaning == .good, "rising load is red, easing is green")
        let ram = OverviewRAM(usage: usage(used: 41 * gibibyte, total: 64 * gibibyte, parts: (30 * gibibyte, 5 * gibibyte, 6 * gibibyte)))
        try check(ram?.free == 23 * gibibyte && ram?.parts?.compressed == 6 * gibibyte, "free or cached is the whole less the used")
        try check(ram.map { $0.parts.map { $0.apps + $0.wired + $0.compressed } == $0.used } == true, "the parts add up to the used figure")
        try check(OverviewRAM(usage: usage(used: 70 * gibibyte, total: 64 * gibibyte))?.free == 0, "used above the total never gives a negative rest")
        try check(OverviewRAM(usage: usage(parts: nil))?.parts == nil && OverviewRAM(usage: usage(total: nil)) == nil, "no breakdown, no total: nothing invented")
        try check(OverviewRAM(usage: usage(pressure: .critical))?.pressure == .critical, "the pressure word is macOS's own")
    }

    private static func diskRecord(_ samples: [(TimeInterval, UInt64)]) -> DiskRecord {
        var record = DiskRecord()
        for (age, free) in samples { record.append(DiskSample(at: base.addingTimeInterval(-age), free: free, total: 1_000_000_000_000)) }
        return record
    }

    private static func diskChangeHasTheRightSignSpanAndRunway() throws {
        let capacity = FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: 1_000_000_000_000, availableBytes: 61_000_000_000)
        let day = DiskRecord.changeWindow
        let falling = OverviewDisk(capacity: capacity, record: diskRecord([(day, 64_200_000_000), (0, 61_000_000_000)]))
        try check(falling?.change?.arrow.direction == .falling && falling?.change?.arrow.meaning == .bad, "falling free space is red")
        try check(falling?.change?.amount == ResourceFormat.fileBytes(3_200_000_000) && falling?.change?.span == "in 24 h", "the amount is the fall over the full day")
        try check(falling?.change?.daysToFull == "~19 days", "61 GB at 3.2 GB a day is about 19 days")
        let growing = OverviewDisk(capacity: capacity, record: diskRecord([(day, 58_000_000_000), (0, 61_000_000_000)]))
        try check(growing?.change?.arrow.meaning == .good && growing?.change?.daysToFull == nil, "growing free space is green and has no runway")
        try check(falling?.change?.footSuffix == "/day" && growing?.change?.footSuffix == "/day", "a change over a whole day reads as a pace, beside `full in …` too")
        let short = OverviewDisk(capacity: capacity, record: diskRecord([(7 * 3_600, 61_700_000_000), (0, 61_000_000_000)]))
        try check(short?.change?.span == "in 7 h" && short?.change?.footSuffix == " in 7 h", "under a day the real span is stated, never scaled to a day")
        let nearly = OverviewDisk(capacity: capacity, record: diskRecord([(day - 1_500, 64_200_000_000), (0, 61_000_000_000)]))
        try check(nearly?.change?.span == "in 24 h" && nearly?.change?.footSuffix == "/day", "a span that rounds to 24 h is a day on the foot, not `in 24 h`")
        let still = OverviewDisk(capacity: capacity, record: diskRecord([(day, 61_000_000_000), (0, 61_000_000_000)]))
        try check(still?.change?.amount == "No change" && still?.change?.footSuffix == " in 24 h", "no change keeps its span: there is no pace to state")
        try check(OverviewDisk(capacity: capacity, record: diskRecord([(1_800, 61_700_000_000), (0, 61_000_000_000)]))?.change == nil,
                  "under an hour of samples says nothing about change")
        try check(OverviewDisk(capacity: capacity, record: DiskRecord())?.change == nil && OverviewDisk(capacity: nil, record: DiskRecord()) == nil,
                  "a first launch has no change; no capacity, no tile")
        try check(DiskRecord.fullHorizonDays == 30 && OverviewDisk(capacity: capacity, record: diskRecord([(day, 61_100_000_000), (0, 61_000_000_000)]))?.change?.daysToFull == nil,
                  "a runway of more than 30 days is not shown")
    }

    private static func record(seconds: Int, down: Double?, up: Double?, skipping gap: ClosedRange<Int>? = nil) -> MachineRecord {
        var record = MachineRecord()
        for step in 0...(seconds / 10) where !(gap?.contains(step) ?? false) {
            record.append(MachineSample(at: base.addingTimeInterval(TimeInterval(step * 10)), cpu: 10, memoryUsed: 1, networkReceived: down, networkSent: up))
        }
        return record
    }

    private static func networkTotalsIntegrateTheRecordOverItsRealSpan() throws {
        let sixHours = OverviewNetwork.totals(record(seconds: 21_600, down: 100_000, up: 10_000))
        try check(sixHours?.received == 2_160_000_000 && sixHours?.sent == 216_000_000, "rate times interval, summed over 6 h")
        try check(sixHours.map { OverviewNetwork.spanText($0.span) } == "6 h", "a full record says 6 h")
        let launched = OverviewNetwork.totals(record(seconds: 7_200, down: 100_000, up: 10_000))
        try check(launched.map { OverviewNetwork.spanText($0.span) } == "2 h" && launched?.received == 720_000_000, "two hours after launch says 2 h, never 6")
        try check(OverviewNetwork.spanText(40 * 60) == "40 min", "under an hour says minutes")
        // 100 s with no sample splits the record: the silence adds nothing.
        let gapped = OverviewNetwork.totals(record(seconds: 600, down: 100_000, up: 10_000, skipping: 20...40))
        try check(gapped?.received == 100_000 * 10 * 38 && gapped?.sent == 10_000 * 10 * 38, "a gap adds nothing: 38 counted intervals of 60")
        try check(OverviewNetwork.totals(record(seconds: 600, down: nil, up: nil)) == nil, "samples without a rate give no totals")
        try check(OverviewNetwork.totals(MachineRecord()) == nil, "an empty record gives none")
        let rate = FfiNetworkThroughput(receivedBytesPerSecond: 2_400_000, sentBytesPerSecond: 310_000)
        let now = OverviewNetwork(usage: usage(network: rate), record: record(seconds: 600, down: 1, up: 1))
        try check(now.down == ResourceFormat.rate(2_400_000, unit: .bytes) && now.up == ResourceFormat.rate(310_000, unit: .bytes), "the rates now come from the sample")
        try check(OverviewNetwork(usage: usage(network: rate), record: record(seconds: 600, down: 1, up: 1), locked: true).totals == nil, "locked: no totals")
        try check(OverviewNetwork(usage: usage(network: nil), record: MachineRecord()).down == nil, "no throughput is unavailable, not zero")
    }

    private static func batteryAndDrainSayOnlyWhatIsRead() throws {
        let health = BatteryHealth(percent: 91, cycles: 412)
        try check(OverviewBattery(availability: .absent, health: nil) == nil && OverviewBattery(availability: nil, health: nil) == nil,
                  "no battery, or none read yet: no tile (R9)")
        let on = OverviewBattery(availability: .reading(BatteryReading(percent: 72, state: .onBattery, minutes: 308)), health: health)
        try check(on?.percent == 72 && on?.timeLine == "5h 8m left" && on?.healthLine == "Health 91% · 412 cycles", "level, time left and health")
        let charging = OverviewBattery(availability: .reading(BatteryReading(percent: 40, state: .charging, minutes: 65)), health: nil)
        try check(charging?.timeLine == "1h 5m to full" && charging?.healthLine == "Health unavailable", "charging says time to full; unread health is unavailable")
        try check(OverviewBattery(availability: .reading(BatteryReading(percent: 5, state: .onBattery, minutes: nil)), health: nil)?.timeLine == "Time left unavailable",
                  "no estimate is not a time")
        try check(OverviewBattery(availability: .unreadable, health: health)?.percent == nil, "an unreadable battery has a tile with no level")
        if let on {
            let popover = OverviewReadingPopover.battery(on, health: health, record: MachineRecord())
            try check(popover.action == .openBattery && OverviewPopoverAction.openBattery.title == "Open Battery",
                      "the Battery popover's one button opens the Battery page, as CPU's and Network's open theirs")
        }
        func drain(_ minutes: Int, perHour: Double, onBattery: Bool = true) -> MachineRecord {
            var record = MachineRecord()
            for step in 0...(minutes * 6) {
                let age = Double(minutes * 60 - step * 10)
                record.append(MachineSample(at: base.addingTimeInterval(-age), cpu: 1, memoryUsed: 1, batteryPercent: 80 + perHour * age / 3_600, onBattery: onBattery))
            }
            return record
        }
        let rate = OverviewBatteryDrain.percentPerHour(drain(60, perHour: 14))
        try check(rate.map { abs($0 - 14) < 0.1 } == true && rate.map(OverviewBatteryDrain.text) == "14% per hour", "14% an hour over the last hour")
        try check(OverviewBatteryDrain.percentPerHour(drain(10, perHour: 14)) == nil && OverviewBatteryDrain.percentPerHour(drain(60, perHour: 14, onBattery: false)) == nil,
                  "too little time on battery, or none: no pace")
    }

    private static func limitWindow(_ left: Double, resets: Date?) -> AgentLimitWindow {
        var window = AgentLimitWindow(label: "5-hour", percentLeft: left, resetsIn: "28m")
        window.resetsAt = resets
        return window
    }

    private static func session(_ pid: UInt32, folder: String, cpu: Float) -> AgentSession {
        let row = FfiProcessInfo(pid: pid, name: "claude", user: "me", isCurrentUser: true, parentPid: 1, startTime: 1_000 + UInt64(pid), cpuPercent: cpu,
                                 cpuMeasured: true, memoryBytes: 1 << 20, executablePath: "/bin/claude", refusal: nil)
        return AgentSessions.make([row], workingDirectories: [pid: "/Users/me/\(folder)"])[0]
    }

    private static func limitsSessionsAndTheSentence() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let locale = Locale(identifier: "en_GB")
        let noon = calendar.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 12)) ?? base
        let today = calendar.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 14, minute: 30)) ?? base
        let monday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 9)) ?? base
        try check(OverviewLimit.clock(today, now: noon, calendar: calendar, locale: locale) == "14:30", "a reset today says the time")
        try check(OverviewLimit.clock(monday, now: noon, calendar: calendar, locale: locale) == "Mon 09:00", "a later one names its day")
        let low = OverviewLimit(tool: .claudeCode, window: limitWindow(7, resets: nil), now: noon, locale: locale)
        try check(low.percentLeft == 7 && low.isLow && low.resets == "resets in 28m", "7% left is low; no clock time falls back to the time left")
        try check(!OverviewLimit(tool: .codex, window: limitWindow(10.5, resets: today), now: noon, locale: locale).isLow
                  && OverviewLimit(tool: .codex, window: limitWindow(10, resets: today), now: noon, locale: locale).isLow, "low is 10% or less")
        let sessions = OverviewSessions([session(1, folder: "tinysift", cpu: 112), session(2, folder: "reins", cpu: 20), session(3, folder: "idle", cpu: 0)])
        try check(sessions.count == 3 && sessions.heaviest == OverviewSessions.Heaviest(tool: .claudeCode, label: "tinysift", cpu: 112), "the heaviest session")
        try check(sessions.cores.map { abs($0 - 1.32) < 0.001 } == true && sessions.rest.hasPrefix("sessions · "), "132% of one core is 1.3 cores")
        try check(OverviewSessions([]).cores == nil && OverviewSessions([]).heaviest == nil, "no sessions: nothing measured")
        let ok = OverviewLimit(tool: .claudeCode, window: limitWindow(62, resets: today), now: noon, locale: locale)
        let full = OverviewSentence.make(sessions: sessions, limit: ok).spoken
        try check(full.hasPrefix("Mac is fine. Agents are using ") && full.hasSuffix("; Claude's 5\u{2011}hour limit has 62% left."), "the mock's sentence: \(full)")
        try check(OverviewSentence.make(sessions: nil, limit: nil).spoken == "Mac is fine.", "no agents and no limit: the first words alone")
        try check(OverviewSentence.make(sessions: nil, limit: ok).spoken == "Mac is fine. Claude's 5\u{2011}hour limit has 62% left.", "a limit alone")
        try check(OverviewSentence.make(sessions: OverviewSessions([]), limit: nil).spoken == "Mac is fine.", "no live session says nothing about agents")
        // BL12, AC-S21: the figure is the percent left alone; its spoken label keeps "left", and 10% or less is low.
        try check(ok.figure == "62%" && ok.spoken.contains("62 percent left") && !ok.isLow, "62% left reads `62%`, spoken `62 percent left`")
        try check(low.figure == "7%" && low.spoken.contains("7 percent left") && low.isLow, "7% left reads `7%`, spoken `7 percent left`, low")
    }

    private static func theHeroSwapsBetweenSentenceAndAttention() throws {
        let streak = OverCoreStreak(subject: .session("s", .claudeCode), name: "tinysift (2)", seconds: 360)
        let app = OverCoreStreak(subject: .group("xcode"), name: "Xcode", seconds: 480)
        let limit = AttentionLimit(tool: .claudeCode, window: "5-hour", percentLeft: 7, resets: "14:30")
        var inputs = OverviewBoardInputs(usage: usage(), now: base)
        inputs.sessions = [session(1, folder: "tinysift", cpu: 50)]
        try check({ if case .sentence = OverviewBoardModel(inputs).hero { true } else { false } }(), "nothing to report: the sentence")
        inputs.attention = AttentionInputs(limits: [limit], streaks: [streak, app])
        guard case .attention(let lines) = OverviewBoardModel(inputs).hero else { throw CheckFailure(message: "attention expected") }
        try check(lines.count == 3 && lines.first?.action == .limits, "something to report: attention, never the sentence too")
        let waiting = OverviewBoardModel(OverviewBoardInputs(phase: .connecting, usage: nil, now: base))
        try check(waiting.hero == .waiting("Reading your Mac…") && waiting.cpu == nil && waiting.phase.word == "Connecting…", "before the first sample nothing is claimed")
        let failed = OverviewBoardModel(OverviewBoardInputs(phase: .unavailable, usage: nil, now: base))
        try check(failed.phase.word == "Unavailable" && failed.battery == nil, "a failed sample is unavailable")
    }

    private static func app(_ name: String, cpu: Float, memory: UInt64 = 1 << 20, pid: UInt32, application: Bool = true) -> AppGroup {
        AppGroup(id: name, name: name, bundlePath: application ? "/Applications/\(name).app" : nil, members: [
            FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: 1, startTime: 1_000, cpuPercent: cpu, cpuMeasured: true,
                           memoryBytes: memory, executablePath: nil, refusal: nil)])
    }

    private static func topAppsAreApplicationsOnly() throws {
        let groups = (1...6).map { app("App\($0)", cpu: Float($0 * 10), pid: UInt32($0)) } + [app("daemon", cpu: 500, pid: 90, application: false)]
        let top = OverviewTopApp.top(groups: groups, sessions: [], sort: .cpu, ranking: OverviewRanking())
        try check(top.map(\.name) == ["App6", "App5", "App4", "App3", "App2"], "the top five applications; a background process never lists")
        try check(top.first?.value == ResourceFormat.percent(60), "the figure is the measure ranked by")
        let memory = OverviewTopApp.top(groups: groups, sessions: [], sort: .memory, ranking: OverviewRanking())
        try check(memory.count == 5 && memory.first?.value == ResourceFormat.bytes(Double(1 << 20)), "by memory the figure is the size")
    }

    private static func theAttentionRulesReadTheRealInputs() async throws {
        let state = AppState(limitReader: { _ in
            let window = AgentLimitReading.Window(minutes: 300, usedPercent: 93, resetsAt: Date().addingTimeInterval(1_800))
            return AgentLimitReads(claudeCode: .reading(AgentLimitReading(tool: .claudeCode, windows: [window], readAt: Date())))
        })
        state.statsRegions = [.overview]
        await state.refreshLimits()
        // The window's samples are two seconds apart; 180 steps hold the app over a core for six minutes.
        for tick in 0...180 {
            state.statsFacts.observeOverCore([OverCoreStreaks.Reading(subject: .group("xcode"), name: "Xcode", cpu: 130)],
                                             at: base.addingTimeInterval(TimeInterval(tick) * ResourceSeries.sampleInterval))
        }
        let inputs = state.overviewAttentionInputs(now: Date())
        try check(inputs.limits.map { Int($0.percentLeft.rounded()) } == [7], "the limit reading's 93% used is 7% left")
        try check(inputs.streaks.map(\.name) == ["Xcode"] && (inputs.streaks.first?.seconds ?? 0) >= AttentionRules.sustained, "the window's own streak, over five minutes")
        try check(inputs.thermal == state.statsFacts.thermal.level, "the real thermal level")
        let lines = AttentionRules.lines(inputs)
        try check(lines.map(\.action) == [.limits, .openGroup("xcode")], "the rules turn them into lines: limit first, then the app")
    }

    private static func theOffPathKeepsTheOldOverview() throws {
        let release = AppState()
        release.statsRegions = []
        try check(release.newStatsPage == nil && release.statsPage(for: .overview) == nil,
                  "a release routes Overview to its 0.5.1 page")
        let others = AppState()
        others.statsRegions = [.cpu, .ram, .agents, .search]
        try check(others.newStatsPage == nil, "another region on does not turn Overview's board on")
        let on = AppState()
        on.statsRegions = [.overview]
        try check(on.newStatsPage == .overview && on.statsPage(for: .cpu) == nil, "only the Overview region routes the board, and only on Overview")
        var calls = 0
        release.refreshBatteryHealth { _ in calls += 1; return nil }
        try check(calls == 0 && release.statsFacts.batteryHealth == nil && !release.statsFacts.thermal.isObserving, "the release reads and observes nothing for the board")
    }
}
