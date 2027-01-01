import Foundation
import TinyEngine

// What each app used, kept for a week (spec 2026-12-13-widget-board, D371). Value types and the file only: `AppHistoryKeeper` feeds them
// and `AppHistoryDetail` turns them into what the popovers say.
//
// Public API
//   AppHistoryApp         who: an app, an agent session, or background processes of one name
//   AppHistorySlot        about a minute (or a quarter of an hour): the Mac's readings and what the apps behind them used
//   AppHistoryCollector   process reads in, one slot out for about every minute of them
//   AppHistoryRecord      a day of minutes and a week of quarters
//   AppHistoryStore       its file, across Quit

/// Who used it, with what a row needs to be drawn after the app has left.
struct AppHistoryApp: Codable, Hashable, Sendable {
    /// The id its row has in the app's lists, so a Quit finds the app that runs now.
    let id: String
    let name: String
    var bundle: String?
    /// The agent's own name in the app (`AgentTool.rawValue`), so a file with a tool this version does not know still loads.
    var toolID: String?

    var tool: AgentTool? { toolID.flatMap(AgentTool.init(rawValue:)) }
}

struct AppHistoryUse: Equatable, Sendable {
    let app: AppHistoryApp
    /// Percent of the whole Mac, over the slot; nil where it was under what a slot keeps.
    var cpu: Double?
    /// At the slot's end.
    var memory: UInt64?
    /// CPU energy, in nanojoules (`EnergyReading`).
    var energy: UInt64?
}

struct AppHistorySlot: Equatable, Sendable {
    /// The slot's end.
    var at: Date
    /// The seconds it covers.
    var span: TimeInterval
    /// The Mac's own readings over it.
    var cpu: Double?
    var memory: UInt64?
    var battery: Double?
    var onBattery: Bool?
    /// What every process the kernel lets TinySift read used together, so a row's share is of a whole.
    var energy: UInt64 = 0
    /// What an app that is not among `uses` held at most.
    var memoryFloor: UInt64 = AppHistorySlot.leastMemory
    var uses: [AppHistoryUse] = []

    var start: Date { at.addingTimeInterval(-span) }

    /// How many apps a slot keeps by each measure, and the least it keeps one for.
    static let topCPU = 6, topMemory = 24, topEnergy = 8
    static let leastCPU = 0.5
    static let leastMemory: UInt64 = 100 << 20

    /// Only the largest by each measure stay, and only with the measures they are among the largest in.
    mutating func trim() {
        let cpu = Self.largest(uses, \.cpu, count: Self.topCPU, least: Self.leastCPU)
        let memory = Self.largest(uses, \.memory, count: Self.topMemory, least: Self.leastMemory)
        let energy = Self.largest(uses, \.energy, count: Self.topEnergy, least: 1)
        // A full list leaves out apps as large as its smallest.
        memoryFloor = max(memoryFloor, memory.count == Self.topMemory ? uses.filter { memory.contains($0.app.id) }.compactMap(\.memory).min() ?? 0 : 0)
        uses = uses.compactMap { use in
            let kept = AppHistoryUse(app: use.app, cpu: cpu.contains(use.app.id) ? use.cpu : nil, memory: memory.contains(use.app.id) ? use.memory : nil,
                                     energy: energy.contains(use.app.id) ? use.energy : nil)
            return kept.cpu == nil && kept.memory == nil && kept.energy == nil ? nil : kept
        }
    }

    private static func largest<Value: Comparable>(_ uses: [AppHistoryUse], _ value: (AppHistoryUse) -> Value?, count: Int, least: Value) -> Set<String> {
        let measured = uses.compactMap { use in value(use).flatMap { $0 >= least ? (id: use.app.id, value: $0) : nil } }
        return Set(measured.sorted { ($0.value, $1.id) > ($1.value, $0.id) }.prefix(count).map(\.id))
    }

    /// This slot and the one after it as one. An app missing from either used less there than a slot keeps, which counts as nothing.
    mutating func join(_ next: AppHistorySlot) {
        let whole = span + next.span
        guard whole > 0 else { return }
        func mean(_ first: Double?, _ second: Double?) -> Double? {
            first == nil && second == nil ? nil : ((first ?? 0) * span + (second ?? 0) * next.span) / whole
        }
        var joined: [String: AppHistoryUse] = [:]
        for use in uses { joined[use.app.id] = AppHistoryUse(app: use.app, cpu: mean(use.cpu, nil), memory: nil, energy: use.energy) }
        for use in next.uses {
            let before = uses.first { $0.app.id == use.app.id }
            joined[use.app.id] = AppHistoryUse(app: use.app, cpu: mean(before?.cpu, use.cpu), memory: use.memory,
                                               energy: before?.energy == nil && use.energy == nil ? nil : Self.sum(before?.energy ?? 0, use.energy ?? 0))
        }
        // The Mac's own reading is the mean of what was read: a stretch without one is not a rest.
        if let first = cpu, let second = next.cpu { cpu = (first * span + second * next.span) / whole } else { cpu = cpu ?? next.cpu }
        at = next.at
        span = whole
        memory = next.memory ?? memory
        battery = next.battery ?? battery
        onBattery = next.onBattery ?? onBattery
        energy = Self.sum(energy, next.energy)
        memoryFloor = next.memoryFloor
        uses = joined.values.sorted { $0.app.id < $1.app.id }
        trim()
    }

    static func sum(_ first: UInt64, _ second: UInt64) -> UInt64 {
        let sum = first.addingReportingOverflow(second)
        return sum.overflow ? .max : sum.partialValue
    }
}

/// Process reads become a slot when they cover about a minute, whoever asked for them: the open window every 25 s, or the background once a
/// minute while nothing is open.
struct AppHistoryCollector: Sendable {
    /// A row of the app's lists in one process read.
    struct Row: Sendable {
        let app: AppHistoryApp
        /// Percent of the whole Mac since the read before.
        let cpu: Double?
        let memory: UInt64?
        let members: [ProcessIdentity]
    }

    static let slot: TimeInterval = 50
    /// A longer silence (asleep, a read that failed) is nobody's minute: its CPU is not spread over it.
    static let longestRead: TimeInterval = 180

    private(set) var lastRead: Date?
    private var started: Date?
    private var covered: TimeInterval = 0
    /// Percent times seconds, by the row's id: a session's name can change under it.
    private var cpu: [String: Double] = [:]
    private var energy: [String: UInt64] = [:]
    private var apps: [String: AppHistoryApp] = [:]
    private var allEnergy: UInt64 = 0
    private var counters: EnergySnapshot?

    /// What is under way is dropped: the Mac slept.
    mutating func reset() {
        self = AppHistoryCollector()
    }

    /// `machine` is the background record's samples, for the Mac's own readings. `over` is the seconds the rows' CPU covers, which are fewer than
    /// since the last read here when a list in between was not kept; nil is since that read. Returns the slot this read completed.
    mutating func add(_ rows: [Row], at now: Date, over: TimeInterval? = nil, energy snapshot: EnergySnapshot?, machine: [MachineSample]) -> AppHistorySlot? {
        let since = lastRead.map { now.timeIntervalSince($0) }
        // A clock set back starts over, as the other records do.
        if let since, since <= 0 {
            if since < -Self.slot { reset() } else { return nil }
        }
        for row in rows { apps[row.app.id] = row.app }
        addEnergy(snapshot, rows: rows)
        lastRead = now
        let measured = over ?? since ?? 0
        guard let since, since > 0, since <= Self.longestRead, measured > 0, measured <= Self.longestRead else {
            (started, covered, cpu) = (now, 0, [:])
            return nil
        }
        for row in rows {
            guard let share = row.cpu, share.isFinite, share > 0 else { continue }
            cpu[row.app.id, default: 0] += share * measured
        }
        covered += measured
        guard covered >= Self.slot, let start = started else { return nil }
        let samples = machine.filter { $0.at > start && $0.at <= now }
        let busy = samples.compactMap(\.cpu).filter(\.isFinite)
        var slot = AppHistorySlot(at: now, span: covered, cpu: busy.isEmpty ? nil : busy.reduce(0, +) / Double(busy.count),
                                  memory: samples.last?.memoryUsed, battery: samples.last?.batteryPercent,
                                  // A minute that touched the charger is the charger's: the stretch on battery starts after it.
                                  onBattery: samples.contains { $0.onBattery == false } ? false : samples.last?.onBattery, energy: allEnergy)
        var uses = apps.mapValues { AppHistoryUse(app: $0) }
        for row in rows { uses[row.app.id]?.memory = row.memory }
        for (id, seconds) in cpu { uses[id]?.cpu = min(seconds / covered, 100) }
        for (id, spent) in energy where spent > 0 { uses[id]?.energy = spent }
        slot.uses = uses.values.sorted { $0.app.id < $1.app.id }
        slot.trim()
        (started, covered, cpu, energy, allEnergy, apps) = (now, 0, [:], [:], 0, [:])
        return slot
    }

    /// The counters only grow while a process lives, so what was used between two reads is their difference (`ProcessEnergy.compare`).
    private mutating func addEnergy(_ snapshot: EnergySnapshot?, rows: [Row]) {
        guard let snapshot else {
            counters = nil
            return
        }
        defer { counters = snapshot }
        guard case .window(let window) = ProcessEnergy.compare(baseline: counters, current: snapshot) else { return }
        for spent in window.deltas.values { allEnergy = AppHistorySlot.sum(allEnergy, spent) }
        for row in rows {
            let spent = row.members.compactMap { window.deltas[$0] }.reduce(UInt64(0), AppHistorySlot.sum)
            if spent > 0 { energy[row.app.id] = AppHistorySlot.sum(energy[row.app.id] ?? 0, spent) }
        }
    }
}

/// A day of slots a minute long, and the week in quarters of an hour.
struct AppHistoryRecord: Equatable, Sendable {
    static let day: TimeInterval = 24 * 3600
    static let week: TimeInterval = 7 * day
    static let quarter: TimeInterval = 15 * 60
    /// A chart's line breaks at a longer silence: three slots of each length.
    static let minuteGap: TimeInterval = 180
    static let quarterGap: TimeInterval = 45 * 60

    private(set) var minutes: [AppHistorySlot] = []
    private(set) var quarters: [AppHistorySlot] = []

    init(minutes: [AppHistorySlot] = [], quarters: [AppHistorySlot] = []) {
        self.minutes = minutes.sorted { $0.at < $1.at }
        self.quarters = quarters.sorted { $0.at < $1.at }
    }

    mutating func append(_ slot: AppHistorySlot) {
        // The clock was set back: what is dated after this slot would hide it.
        minutes.removeAll { $0.at >= slot.at }
        if quarters.last.map({ $0.at >= slot.at }) ?? false { quarters.removeAll { $0.at >= slot.at } }
        minutes.append(slot)
        if let last = quarters.last, Self.quarter(of: last.at) == Self.quarter(of: slot.at) {
            quarters[quarters.count - 1].join(slot)
        } else {
            quarters.append(slot)
        }
        self = kept(at: slot.at)
    }

    private static func quarter(of date: Date) -> Int { Int((date.timeIntervalSince1970 / quarter).rounded(.down)) }

    /// Without what is too old at `now`, or dated after it.
    func kept(at now: Date) -> AppHistoryRecord {
        let latest = now.addingTimeInterval(60)
        var record = self
        record.minutes.removeAll { $0.at < now.addingTimeInterval(-Self.day) || $0.at > latest }
        record.quarters.removeAll { $0.at < now.addingTimeInterval(-Self.week) || $0.at > latest }
        return record
    }

    /// The slot that holds `date`: a minute where the day still has it, else its quarter, and its quarter alone for a chart of quarters. Nil
    /// where nothing was read, never the nearest.
    func slot(holding date: Date, quarterly: Bool = false) -> AppHistorySlot? {
        func holding(_ slots: [AppHistorySlot], slack: TimeInterval) -> AppHistorySlot? {
            slots.filter { date > $0.start.addingTimeInterval(-slack) && date <= $0.at.addingTimeInterval(slack) }
                .min { distance($0, date) < distance($1, date) }
        }
        // The Mac's own samples come every 10 s and the newest slot is still being filled.
        return (quarterly ? nil : holding(minutes, slack: AppHistoryCollector.slot)) ?? holding(quarters, slack: 0)
    }

    private func distance(_ slot: AppHistorySlot, _ date: Date) -> TimeInterval {
        date > slot.at ? date.timeIntervalSince(slot.at) : max(slot.start.timeIntervalSince(date), 0)
    }
}

/// The record's file, beside the day record's (`LookDayRecordStore`). It holds app names and the folder names of agent sessions, and
/// stays on this Mac. Two
/// development copies of one bundle ID share it, and the last to write wins.
struct AppHistoryStore: Equatable, Sendable {
    static let fileName = "app-history.json"

    let file: URL

    static func standard() -> AppHistoryStore? {
        DiskRecordStore.standard().map { AppHistoryStore(file: $0.file.deletingLastPathComponent().appendingPathComponent(fileName)) }
    }

    /// Each app once, and the uses as short rows that point at it: a day is over a thousand slots.
    private struct Contents: Codable {
        var version = 1
        var apps: [AppHistoryApp]
        var minutes: [Slot]
        var quarters: [Slot]
    }

    private struct Slot: Codable {
        let at: Int
        let span: Int
        var cpu: Int?
        var memory: Int?
        var battery: Int?
        var onBattery: Bool?
        let energy: Int
        let floor: Int
        /// App, CPU in tenths of a percent, memory in MiB, energy in millijoules; -1 where the slot does not say.
        let uses: [[Int]]
    }

    private static let mebibyte: UInt64 = 1 << 20
    private static let millijoule: UInt64 = 1_000_000

    func load(now: Date = Date()) -> AppHistoryRecord {
        guard let data = try? Data(contentsOf: file), let contents = try? JSONDecoder().decode(Contents.self, from: data), contents.version == 1 else {
            return AppHistoryRecord()
        }
        func slots(_ stored: [Slot]) -> [AppHistorySlot] {
            // A damaged file must not reach a figure, or a conversion that traps.
            stored.filter { slot in
                (1...3_600).contains(slot.span) && (0...253_402_300_799).contains(slot.at)
                    && [slot.cpu, slot.battery.map { $0.multipliedReportingOverflow(by: 10) }.map { $0.overflow ? -1 : $0.partialValue }].allSatisfy { $0.map { (0...1_000).contains($0) } ?? true }
                    && slot.uses.allSatisfy { $0.count == 4 && $0[1] <= 1_000 }
            }.map { slot in
                AppHistorySlot(at: Date(timeIntervalSince1970: TimeInterval(slot.at)), span: TimeInterval(slot.span), cpu: slot.cpu.map { Double($0) / 10 },
                               memory: slot.memory.flatMap { Self.amount($0, Self.mebibyte) }, battery: slot.battery.map(Double.init), onBattery: slot.onBattery,
                               energy: Self.amount(slot.energy, Self.millijoule) ?? 0, memoryFloor: Self.amount(slot.floor, Self.mebibyte) ?? 0,
                               uses: slot.uses.compactMap { use in
                                   guard use.count == 4, contents.apps.indices.contains(use[0]) else { return nil }
                                   return AppHistoryUse(app: contents.apps[use[0]], cpu: use[1] < 0 ? nil : Double(use[1]) / 10,
                                                        memory: Self.amount(use[2], Self.mebibyte), energy: Self.amount(use[3], Self.millijoule))
                               })
            }
        }
        return AppHistoryRecord(minutes: slots(contents.minutes), quarters: slots(contents.quarters)).kept(at: now)
    }

    /// A failed write is not shown: the record stays in memory and the next save writes it again.
    @discardableResult
    func save(_ record: AppHistoryRecord) -> Bool {
        var apps: [AppHistoryApp] = [], index: [AppHistoryApp: Int] = [:]
        func number(_ app: AppHistoryApp) -> Int {
            if let known = index[app] { return known }
            apps.append(app)
            index[app] = apps.count - 1
            return apps.count - 1
        }
        func slots(_ kept: [AppHistorySlot]) -> [Slot] {
            kept.map { slot in
                Slot(at: Int(slot.at.timeIntervalSince1970.rounded()), span: Int(slot.span.rounded()), cpu: slot.cpu.map { Int(($0 * 10).rounded()) },
                     memory: slot.memory.map { Self.units($0, Self.mebibyte) }, battery: slot.battery.map { Int($0.rounded()) }, onBattery: slot.onBattery,
                     energy: Self.units(slot.energy, Self.millijoule), floor: Self.units(slot.memoryFloor, Self.mebibyte),
                     uses: slot.uses.map { use in
                         [number(use.app), use.cpu.map { Int(($0 * 10).rounded()) } ?? -1, use.memory.map { Self.units($0, Self.mebibyte) } ?? -1,
                          use.energy.map { Self.units($0, Self.millijoule) } ?? -1]
                     })
            }
        }
        let minutes = slots(record.minutes), quarters = slots(record.quarters)
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Contents(apps: apps, minutes: minutes, quarters: quarters)).write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private static func units(_ value: UInt64, _ unit: UInt64) -> Int { Int(clamping: value / unit) }

    private static func amount(_ units: Int, _ unit: UInt64) -> UInt64? {
        guard units >= 0 else { return nil }
        let product = UInt64(units).multipliedReportingOverflow(by: unit)
        return product.overflow ? .max : product.partialValue
    }
}
