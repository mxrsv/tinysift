import Foundation
import TinyEngine

/// What each app used over the week, and what CPU's, Memory's and Battery's popovers say from it (D372).
@MainActor enum AppHistoryTests {
    private static let base = Date(timeIntervalSince1970: 1_800_000_000)
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()
    private static let words = Locale(identifier: "en_GB")
    private static let gib: UInt64 = 1 << 30
    private static let mib: UInt64 = 1 << 20

    static func run() async throws {
        try readsBecomeSlots()
        try aSilenceIsNobodysMinute()
        try energyIsTheCountersDifference()
        try aSlotKeepsTheLargest()
        try quartersJoinMinutes()
        try theFileComesBackWhole()
        try rangesOpenWithTheRecord()
        try aPressPicksThePeak()
        try theMomentNamesItsApps()
        try busyNeedsAStretch()
        try memoryGrowsFromItsLowest()
        try batteryCountsFromTheUnplugging()
        try await theBackgroundReadsOnceAMinute()
        try await nothingIsKeptWhileOff()
        print("PASS: 14 app history checks (slots, silence, energy, trimming, quarters, file, ranges, picking, moment, busy, growth, unplugged, pace, off)")
    }

    private static func at(_ seconds: TimeInterval) -> Date { base.addingTimeInterval(seconds) }

    private static func app(_ name: String, bundle: Bool = true) -> AppHistoryApp {
        AppHistoryApp(id: "g:\(name)", name: name, bundle: bundle ? "/Applications/\(name).app" : nil)
    }

    private static func identity(_ pid: UInt32) -> ProcessIdentity { ProcessIdentity(pid: pid, startTime: 10) }

    private static func row(_ name: String, cpu: Double? = nil, memory: UInt64? = nil, pid: UInt32 = 1) -> AppHistoryCollector.Row {
        AppHistoryCollector.Row(app: app(name), cpu: cpu, memory: memory, members: [identity(pid)])
    }

    private static func slot(_ seconds: TimeInterval, memory: UInt64? = nil, battery: Double? = nil, onBattery: Bool? = nil, energy: UInt64 = 0,
                             uses: [AppHistoryUse] = []) -> AppHistorySlot {
        AppHistorySlot(at: at(seconds), span: 60, memory: memory, battery: battery, onBattery: onBattery, energy: energy, uses: uses)
    }

    private static func line(_ values: [(TimeInterval, Double)]) -> LookLine {
        LookLine(runs: [values.map { (at: at($0.0), value: $0.1) }], span: (values.last?.0 ?? 0) - (values.first?.0 ?? 0), newest: at(values.last?.0 ?? 0),
                 ceiling: 100)
    }

    private static func readsBecomeSlots() throws {
        var collector = AppHistoryCollector()
        try check(collector.add([row("Xcode", cpu: 90)], at: at(0), energy: nil, machine: []) == nil, "the first read has no time behind it")
        try check(collector.add([row("Xcode", cpu: 20)], at: at(25), energy: nil, machine: []) == nil, "25 s is not a slot yet")
        let machine = [10.0, 30, 50].map { MachineSample(at: at($0), cpu: $0, memoryUsed: nil) }
        let slot = collector.add([row("Xcode", cpu: 40, memory: gib)], at: at(50), energy: nil, machine: machine)
        try check(slot?.span == 50 && slot?.at == at(50), "two reads make the slot")
        try check(slot?.uses.first?.cpu == 30, "CPU is the mean over the slot, without the first read's")
        try check(slot?.uses.first?.memory == gib, "memory is the last read's")
        // The window's first list after a pause covers a sliver, and the one before it was not kept.
        _ = collector.add([row("Xcode", cpu: 10)], at: at(100), energy: nil, machine: [])
        _ = collector.add([row("TinySift", cpu: 90)], at: at(140), over: 0.25, energy: nil, machine: [])
        let sliver = collector.add([row("Xcode", cpu: 10)], at: at(200), energy: nil, machine: [])
        try check((sliver?.uses.first { $0.app.name == "TinySift" }?.cpu ?? 0) < 0.5, "a sliver's reading does not stand for the minute")
        var fresh = AppHistoryCollector()
        _ = fresh.add([row("Xcode")], at: at(0), over: 0, energy: nil, machine: [])
        try check(fresh.add([row("Xcode")], at: at(60), over: 0, energy: nil, machine: []) == nil, "a list that measured no CPU is no minute without any")
        try check(fresh.add([row("Xcode", cpu: 30)], at: at(120), over: 60, energy: nil, machine: [])?.uses.first?.cpu == 30, "it starts the next one's count")
        try check(slot?.cpu == 30, "the Mac's CPU is the mean of its own samples")
    }

    private static func aSilenceIsNobodysMinute() throws {
        var collector = AppHistoryCollector()
        _ = collector.add([row("Xcode", cpu: 50)], at: at(0), energy: nil, machine: [])
        try check(collector.add([row("Xcode", cpu: 50)], at: at(600), energy: nil, machine: []) == nil, "ten minutes apart are not joined")
        let next = collector.add([row("Xcode", cpu: 10)], at: at(660), energy: nil, machine: [])
        try check(next?.span == 60 && next?.uses.first?.cpu == 10, "the slot after it starts fresh")
        try check(collector.add([row("Xcode", cpu: 10)], at: at(0), energy: nil, machine: []) == nil, "a clock set back starts over")
        try check(collector.add([row("Xcode", cpu: 10)], at: at(60), energy: nil, machine: []) != nil, "and goes on from there")
    }

    private static func energyIsTheCountersDifference() throws {
        func snapshot(_ seconds: TimeInterval, _ readings: [UInt32: UInt64]) -> EnergySnapshot {
            let each = readings.map { (identity($0.key), EnergyReading(startAbstime: 1, nanojoules: $0.value)) }
            return EnergySnapshot(uptime: seconds, wall: 1_000 + seconds, readings: Dictionary(uniqueKeysWithValues: each), unreadable: 0)
        }
        var collector = AppHistoryCollector()
        let rows = [row("Xcode", pid: 1), row("Safari", pid: 2)]
        _ = collector.add(rows, at: at(0), energy: snapshot(0, [1: 1_000, 2: 5_000, 3: 0]), machine: [])
        let slot = collector.add(rows, at: at(60), energy: snapshot(60, [1: 4_000, 2: 5_000, 3: 1_000]), machine: [])
        try check(slot?.uses.first { $0.app.name == "Xcode" }?.energy == 3_000, "an app used what its counter grew by")
        try check(slot?.uses.contains { $0.app.name == "Safari" } == false, "a counter that stood still is no use")
        try check(slot?.energy == 4_000, "the whole counts processes outside the rows too")
    }

    private static func aSlotKeepsTheLargest() throws {
        var full = slot(0, uses: (0..<40).map { AppHistoryUse(app: app("a\($0)"), cpu: Double($0), memory: UInt64($0) * 100 * mib) })
        full.trim()
        try check(full.uses.compactMap(\.cpu).count == AppHistorySlot.topCPU && full.uses.compactMap(\.memory).count == AppHistorySlot.topMemory,
                  "the largest by each measure")
        try check(full.memoryFloor == 16 * 100 * mib, "an app left out held at most the smallest kept")
        var quiet = slot(0, uses: [AppHistoryUse(app: app("idle"), cpu: 0.1, memory: 5 * mib)])
        quiet.trim()
        try check(quiet.uses.isEmpty && quiet.memoryFloor == AppHistorySlot.leastMemory, "small readings are left out")
    }

    private static func quartersJoinMinutes() throws {
        var record = AppHistoryRecord()
        // 1_800_000_000 stands on a quarter.
        for minute in 1...20 {
            let busy = minute <= 7
            record.append(AppHistorySlot(at: at(Double(minute) * 60), span: 60, cpu: busy ? 80 : 20, energy: 10,
                                         uses: busy ? [AppHistoryUse(app: app("Xcode"), cpu: 70, energy: 5)] : []))
        }
        try check(record.minutes.count == 20 && record.quarters.count == 2, "two quarters of twenty minutes")
        let first = record.quarters[0]
        try check(first.span == 14 * 60 && first.cpu == 50, "a quarter's CPU is the mean of its minutes")
        try check(first.uses.first?.cpu == 35, "an app that left counts as nothing for the rest")
        try check(first.uses.first?.energy == 35 && first.energy == 140, "energy adds up")
        try check(record.kept(at: at(2 * 24 * 3600)).minutes.isEmpty && record.kept(at: at(2 * 24 * 3600)).quarters.count == 2, "minutes go after a day")
        try check(record.kept(at: at(8 * 24 * 3600)).quarters.isEmpty, "quarters after a week")
        record.append(slot(300))
        try check(record.minutes.last?.at == at(300) && record.minutes.count == 5, "a clock set back drops what is dated after it")
    }

    private static func theFileComesBackWhole() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("app-history-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AppHistoryStore(file: folder.appendingPathComponent(AppHistoryStore.fileName))
        try check(store.load(now: at(0)) == AppHistoryRecord(), "no file is an empty record")
        var record = AppHistoryRecord()
        let agent = AppHistoryApp(id: "s:1", name: "Claude Code · site", toolID: AgentTool.claudeCode.rawValue)
        record.append(AppHistorySlot(at: at(0), span: 60, cpu: 41.5, memory: 9 * gib, battery: 80, onBattery: true, energy: 7_000_000, uses: [
            AppHistoryUse(app: agent, cpu: 12.5, memory: nil, energy: 3_000_000), AppHistoryUse(app: app("Xcode"), cpu: nil, memory: 2 * gib, energy: nil),
        ]))
        try check(store.save(record) && store.load(now: at(60)) == record, "everything but rounding survives a Quit")
        try check(store.load(now: at(60)).minutes.first?.uses.first?.app.tool == .claudeCode, "an agent keeps its logo")
        let hostile = #"{"version":1,"apps":[],"minutes":[{"at":1800000000,"span":9223372036854775807,"energy":0,"floor":0,"uses":[]}],"quarters":[{"at":1800000000,"span":60,"battery":9223372036854775807,"energy":0,"floor":0,"uses":[[7,1]]}]}"#
        try Data(hostile.utf8).write(to: store.file)
        try check(store.load(now: at(60)) == AppHistoryRecord(), "readings no Mac has are left out")
        let writer = AppHistoryWriter(store)
        writer.write(record, revision: 2)
        writer.write(AppHistoryRecord(), revision: 1)
        try check(store.load(now: at(60)) == record, "an older record never replaces a newer one")
        try Data("{".utf8).write(to: store.file)
        try check(store.load(now: at(60)) == AppHistoryRecord(), "a broken file is an empty record")
    }

    private static func rangesOpenWithTheRecord() throws {
        try check(AppHistoryRanges(.week, machine: 600, week: 600) == AppHistoryRanges(.hour, machine: 600, week: 600), "ten minutes open the hour only")
        try check(AppHistoryRanges(.week, machine: 7_200, week: 7_200).picked == .day, "a closed step draws the longest open one")
        try check(AppHistoryRanges(.week, machine: 90_000, week: 90_000).open.count == 3, "a day and more opens the week")
        let week = BoardCPUPopover(usage: nil, sampling: false, line: line([(0, 10), (90_000, 38)]), span: 90_000, rows: [], waiting: nil, quarterly: true)
        try check(week.caption?.contains("busiest 15 min") == true && week.caption?.contains("peak") == false, "a quarter's mean is not called a peak")
        var record = AppHistoryRecord()
        for quarter in 0..<8 where quarter != 4 && quarter != 5 && quarter != 6 {
            record.append(AppHistorySlot(at: at(Double(quarter) * 900 + 60), span: 60, cpu: 10))
        }
        try check(record.weekLine(ceiling: 100, \.cpu).line.runs.count == 2, "the week's line breaks where nothing was read")
    }

    private static func aPressPicksThePeak() throws {
        let line = line([(0, 10), (100, 90), (200, 10), (300, 10), (400, 10)])
        try check(line.picked(at: 0.24, columns: 20)?.value == 90, "a press beside the peak means the peak")
        try check(line.picked(at: 0.75, columns: 20)?.value == 10, "a press elsewhere means that moment")
        try check(LookLine.empty.picked(at: 0.5, columns: 20) == nil, "an empty chart has no moment")
        let gap = LookLine(runs: [[(at: at(0), value: 5), (at: at(100), value: 5)], [(at: at(900), value: 5), (at: at(1_000), value: 5)]], span: 1_000,
                           newest: at(1_000), ceiling: 100)
        try check(gap.seams.isEmpty == false || gap.picked(at: 0.5, columns: 50) == nil, "nor has a gap")
        try check(line.point(at: at(100))?.value == 90 && line.point(at: at(-500)) == nil, "a moment that slid off the chart is let go")
    }

    private static func theMomentNamesItsApps() throws {
        let line = line([(0, 10), (60, 94), (180, 80), (300, 12)])
        var record = AppHistoryRecord()
        record.append(slot(70, uses: [AppHistoryUse(app: app("Xcode"), cpu: 61.4), AppHistoryUse(app: app("mds", bundle: false), cpu: 8),
                                      AppHistoryUse(app: app("Notes"), memory: gib)]))
        guard let peak = line.highest else { throw AppHistoryTestError.missing }
        let moment = AppHistoryMoment(peak, on: line, range: .hour, record: record, current: 22, running: ["g:Xcode"], now: at(300), own: "none",
                                      calendar: utc, locale: words)
        try check(moment.figure == "94%" && moment.time == "at 08:01", "the figure is the moment's: \(moment.figure) \(moment.time)")
        try check(moment.caption == "Busy for 2 min · now 22%", "how long and what it is now: \(moment.caption ?? "")")
        try check(moment.title == "Using the most around 08:01" && moment.rows.map(\.name) == ["Xcode", "mds"], "its apps, most CPU first")
        try check(moment.rows.map(\.quits) == [true, false], "only an app that still runs can be asked to quit")
        let unread = AppHistoryMoment(peak, on: line, range: .hour, record: AppHistoryRecord(), current: nil, running: [], now: at(300), own: "none",
                                      calendar: utc, locale: words)
        try check(unread.rows.isEmpty && unread.note == "Apps were not recorded then", "no slot is said, never guessed")
        try check(AppHistoryWords.time(at(0), now: at(24 * 3600), calendar: utc, locale: words) == "Fri 08:00", "another day names itself")
    }

    private static func busyNeedsAStretch() throws {
        let burst = line([(0, 10), (10, 95), (20, 10)])
        try check(burst.highest.flatMap { AppHistoryMoment.busy(around: $0, on: burst) } == nil, "ten seconds are not busy")
        let calm = line([(0, 30), (600, 40), (1_200, 30)])
        try check(calm.highest.flatMap { AppHistoryMoment.busy(around: $0, on: calm) } == nil, "nor is 40%")
        let long = line([(0, 10), (60, 60), (1_200, 94), (2_340, 55), (2_400, 20)])
        try check(long.highest.flatMap { AppHistoryMoment.busy(around: $0, on: long) } == 2_280, "38 minutes at 50% and more")
        try check(AppHistoryWords.length(12_000) == "3h 20m" && AppHistoryWords.length(7_200) == "2h", "lengths read as hours and minutes")
    }

    private static func memoryGrowsFromItsLowest() throws {
        func record(_ last: UInt64) -> AppHistoryRecord {
            AppHistoryRecord(minutes: [
                slot(0, memory: 12 * gib), slot(60, memory: 9 * gib, uses: [AppHistoryUse(app: app("Chrome"), memory: gib)]),
                slot(1_800, memory: last, uses: [AppHistoryUse(app: app("Chrome"), memory: 3 * gib), AppHistoryUse(app: app("Figma"), memory: gib),
                                                 AppHistoryUse(app: app("Notes"), memory: 150 * mib)]),
            ])
        }
        let growth = AppHistoryGrowth(record(13 * gib), range: .hour, running: ["g:Chrome"], now: at(1_800), own: "none", calendar: utc, locale: words)
        try check(growth?.title == "Grew the most since 08:01", "since the lowest point: \(growth?.title ?? "none")")
        try check(growth?.caption.hasPrefix("up ") == true && growth?.caption.hasSuffix("since 08:01") == true, "by how much: \(growth?.caption ?? "none")")
        try check(growth?.rows.map(\.name) == ["Chrome", "Figma"], "what grew, most first; an app new since counts over the floor, small ones are left out")
        try check(growth?.rows.map(\.quits) == [true, false], "Quit for what still runs")
        try check(AppHistoryGrowth(record(13 * gib), range: .hour, running: [], now: at(1_800 + 9 * 3600)) == nil, "last night's growth is not this morning's")
        try check(AppHistoryGrowth(record(9 * gib + 100 * mib), range: .hour, running: [], now: at(1_800)) == nil, "a flat memory has not grown")
    }

    private static func batteryCountsFromTheUnplugging() throws {
        func charge(_ slots: [AppHistorySlot], now: TimeInterval) -> AppHistoryCharge? {
            AppHistoryCharge(AppHistoryRecord(minutes: slots), percent: 60, running: ["g:Xcode"], now: at(now), own: "none", calendar: utc, locale: words)
        }
        func used(_ name: String, _ energy: UInt64) -> AppHistoryUse { AppHistoryUse(app: app(name), energy: energy) }
        let plugged = slot(60, battery: 100, onBattery: false, energy: 900, uses: [used("Steam", 900)])
        let away = (2...11).map { slot(Double($0) * 60, battery: 100 - Double($0), onBattery: true, energy: 100, uses: [used("Xcode", 60), used("Safari", 30)]) }
        let seen = charge([plugged] + away, now: 670)
        try check(seen?.unplugged == "Unplugged for 10 min" && seen?.axis == ["Unplugged 08:01", "Now"], "from the unplugging: \(seen?.unplugged ?? "none")")
        try check(seen?.rows.map(\.name) == ["Xcode", "Safari"] && seen?.rows.map(\.figure) == ["60%", "30%"], "shares of all apps' energy since then")
        try check(seen?.rows.map(\.share) == [1, 0.5] && seen?.rows.map(\.quits) == [true, false], "bars against the first")
        func detail(_ state: BatteryPowerState) -> BoardBatteryDetail {
            BoardBatteryDetail(.reading(BatteryReading(percent: 60, state: state, minutes: 190)), drain: 11, line: .empty, span: 0, health: nil, apps: .collecting,
                               charge: seen)
        }
        try check(detail(.onBattery).caption.hasSuffix("\nUnplugged for 10 min") && detail(.onBattery).rows == seen?.rows, "the popover says it on its own line")
        try check(!detail(.charging).caption.contains("Unplugged") && detail(.charging).rows.isEmpty, "never once the charger is in")
        let unseen = charge(away, now: 670)
        try check(unseen?.unplugged == nil && unseen?.axis.first == "08:01", "an unplugging nobody saw is not claimed")
        try check(charge(away + [slot(720, onBattery: false)], now: 720) == nil, "on the charger there is none")
        let later = (1...6).map { slot(4 * 3600 + Double($0) * 60, battery: 97 - Double($0), onBattery: true, energy: 100, uses: [used("Notes", 50)]) }
        let charged = charge([plugged] + away + later, now: 4 * 3600 + 370)
        try check(charged?.unplugged == nil && charged?.rows.map(\.name) == ["Notes"], "charged while asleep: another stretch, its start not claimed")
        let slept = charge([plugged] + away + later.map { slot in
            var slot = slot
            slot.battery = 80
            return slot
        }, now: 4 * 3600 + 370)
        try check(slept?.unplugged != nil, "a sleep on battery goes on")
        try check(charge([plugged] + away.prefix(2), now: 190) == nil, "two minutes rank nothing")
        try check(charge([plugged] + away, now: 4_000) == nil, "a record that stopped is not now")
    }

    private static func theBackgroundReadsOnceAMinute() async throws {
        let clock = Clock(base), keeper = AppHistoryKeeper(store: nil, now: { clock.now }, readEnergy: { EnergySnapshot(uptime: 0, wall: 0, readings: [:], unreadable: 0) })
        var reads = 0
        func tick() async {
            keeper.tick {
                reads += 1
                await keeper.add(groups: [], sessions: [], cores: 8, machine: nil)
            }
            await keeper.settle()
        }
        for _ in 0..<13 {
            await tick()
            clock.now += 10
        }
        try check(reads == 3, "ticks every 10 s read once a minute: \(reads)")
        try check(keeper.record.minutes.count == 2, "and make a slot each after the first")
        clock.now += 30
        await keeper.add(groups: [], sessions: [], cores: 8, machine: nil)
        await tick()
        try check(reads == 3, "a read the window made counts")
        keeper.tick { reads += 1 }
        clock.now += 60
        keeper.tick { reads += 1 }
        keeper.tick { reads += 1 }
        await keeper.settle()
        try check(reads == 4, "one at a time")
    }

    private static func nothingIsKeptWhileOff() async throws {
        let before = AppHistorySwitch.override
        defer { AppHistorySwitch.override = before }
        let state = AppState()
        state.appHistoryStore = nil
        AppHistorySwitch.override = false
        state.appHistoryTick()
        try check(state.appHistory == nil && state.appHistoryRanges(.day) == nil, "off: no record and no range control")
        AppHistorySwitch.override = true
        state.visible = true
        state.appHistoryTick()
        try check(state.appHistory != nil && state.appHistoryRanges(.day)?.picked == .hour, "on: the record starts")
        AppHistorySwitch.override = false
        state.appHistoryTick()
        try check(state.appHistory == nil, "turned off again: it goes")
    }

    private final class Clock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }
}

private enum AppHistoryTestError: Error { case missing }
