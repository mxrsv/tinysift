import AppKit
import Observation
import TinyEngine

/// What the background record needs from core: a whole-machine reading and the startup disk, neither of which walks processes.
protocol MachineEngine: Sendable {
    func machineUsage() async -> FfiSystemUsage
    /// nil means no trustworthy sample, never zero bytes.
    func diskCapacity() async -> FfiDiskCapacity?
}

extension Engine: MachineEngine {}

/// Keeps `MachineRecord` and the startup disk's state current for as long as the app runs, window open or not. It reads
/// about every `MachineRecord.sampleInterval` seconds and stops while the Mac sleeps; opening a window or the popover adds
/// its own reads and never changes these.
@MainActor @Observable
final class MachineRecorder {
    /// Disk capacity changes slowly, so it is read on every sixth tick instead of every one.
    static let diskEvery = 6

    private(set) var record = MachineRecord()
    /// The newest reading, for the popover to show on opening without waiting for a sample of its own.
    private(set) var latest: FfiSystemUsage?
    private(set) var disk: FfiDiskCapacity?
    /// Counts `adopt(disk:)`, so a slower read of the recorder's own never replaces a newer figure.
    @ObservationIgnored private var adoptedDisks: UInt64 = 0
    /// The startup disk across Quit, for Overview's 24 hour change (DA3). Empty, and never written, while the Overview region is off.
    private(set) var diskRecord = DiskRecord()
    /// The new look's 24 hours across Quit (`LookDayRecord`): a minute at a time from `record`. Empty, and never written, while the new
    /// look is off (a release).
    private(set) var dayRecord = LookDayRecord()
    /// Monotonic counter bumped whenever `record` or `dayRecord` changes so chart caches invalidate only on 10 s history updates.
    private(set) var historyRevision: UInt64 = 0
    /// Mac asleep: no reads, and the stretch shows as a gap.
    private(set) var asleep = false
    /// The newest battery answer, for the popover to show on opening without a read of its own. `nil` before the first tick.
    private(set) var battery: BatteryAvailability?
    @ObservationIgnored private let engine: any MachineEngine
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let readBattery: () -> BatteryAvailability
    /// The stats pages whose stores this recorder fills: swap for RAM, disk samples for Overview. Empty in a release, which keeps
    /// the record and the files it had before the pages (AC-S11).
    @ObservationIgnored private let regions: Set<StatsRegion>
    @ObservationIgnored private let diskStore: DiskRecordStore?
    @ObservationIgnored private let dayStore: LookDayRecordStore?
    /// The last write of the day file: the next waits for it, so an older minute never lands after a newer one.
    @ObservationIgnored private var daySave: Task<Void, Never>?
    /// The last write of the disk file, serialized off the main actor.
    @ObservationIgnored private var diskSave: Task<Void, Never>?
    /// How many rolled minutes to batch before rewriting `machine-day.json` (1 in tests, 5 in the app; flushed on sleep/quit).
    @ObservationIgnored private let daySaveEvery: Int
    @ObservationIgnored private var unsavedDayMinutes = 0
    @ObservationIgnored private var ticks = 0
    /// Told after each reading that landed: the alerts look at it then (AL6), so they need no timer of their own.
    @ObservationIgnored var onSample: @MainActor () -> Void = {}
    /// Told after each reading too: the app history takes its own pace from it (D371).
    @ObservationIgnored var onTick: @MainActor () -> Void = {}
    /// Told each disk reading of the recorder's own that it kept, so the window shows it too. A reading it adopted came from the window.
    @ObservationIgnored var onDisk: @MainActor (FfiDiskCapacity?) -> Void = { _ in }
    /// The first read after waking is thrown away: it averages the whole sleep.
    @ObservationIgnored private var discardNext = false
    /// One whole-machine call made by the menu bar's source, with the time it covers: since the previous call from anyone, because core
    /// keeps one sampler per session and every rate is measured since the previous call.
    private struct MenuRead {
        let usage: FfiSystemUsage
        let span: TimeInterval
    }
    /// The menu bar's source is sampling: the tick then takes the average of its reads (`averagedMenuUsage`) in place of a call of its own,
    /// which would only measure the stretch since the last menu read.
    @ObservationIgnored private(set) var isFedByMenuBar = false
    @ObservationIgnored private var menuReads: [MenuRead] = []
    /// The read just made, not yet kept by `keepMenuRead`.
    @ObservationIgnored private var unkeptRead: MenuRead?
    /// When core was last called, by this recorder or by the menu bar's reads.
    @ObservationIgnored private var lastCallAt: Date?
    /// Most recent whole-machine reading and its timestamp, reused by the window's totals tick while the menu bar polls.
    @ObservationIgnored private var latestRead: (usage: FfiSystemUsage, at: Date)?
    @ObservationIgnored private var cachedHistory: (revision: UInt64, history: LookHistory)?
    @ObservationIgnored private var cachedCPULane: (revision: UInt64, range: LookRange, line: LookLine, span: TimeInterval)?
    @ObservationIgnored private var cachedNetworkLane: (revision: UInt64, line: LookLine)?
    @ObservationIgnored private var cachedNetworkLines: (revision: UInt64, lines: BoardNetworkDetail.Lines)?
    @ObservationIgnored private var cachedBatteryLane: (revision: UInt64, line: LookLine, span: TimeInterval)?
    @ObservationIgnored private var cachedMemoryLane: (revision: UInt64, range: LookRange, totalBytes: UInt64, line: LookLine, span: TimeInterval)?
    /// `diskStore` replaces the app's file for a check; it is used only while `regions` holds Overview. `dayStore` is the new look's
    /// file: the app passes `LookDayRecordStore.standard()`; checks and scenes pass their own or none, so they write nothing.
    init(engine: any MachineEngine, now: @escaping () -> Date = Date.init, battery: @escaping () -> BatteryAvailability = BatteryReader.read,
         regions: Set<StatsRegion> = StatsPagesSwitch.built, diskStore: DiskRecordStore? = nil,
         dayStore: LookDayRecordStore? = nil, daySaveEvery: Int = 1) {
        self.engine = engine
        self.now = now
        readBattery = battery
        self.regions = regions
        self.diskStore = regions.contains(.overview) ? diskStore ?? DiskRecordStore.standard() : nil
        if let store = self.diskStore { diskRecord = store.load(now: now()) }
        self.dayStore = dayStore
        self.daySaveEvery = max(1, daySaveEvery)
        if let dayStore { dayRecord = dayStore.load(now: now()) }
    }

    /// Disk is almost full: the startup disk is at or above `Severity.diskCritical`. A missing reading is never a warning.
    var diskAlmostFull: Bool {
        guard let disk, let used = StorageState.usedBytes(disk) else { return false }
        return Severity.disk(usedBytes: used, totalBytes: disk.totalBytes) == .critical
    }

    /// One whole-machine reading that joins no record: what the menu bar's readings take at `Update readings every` while a number style
    /// shows CPU, RAM or Network (BR3). It is the same cheap call a tick makes, without a process walk.
    func readUsageNow() async -> FfiSystemUsage {
        let usage = await engine.machineUsage()
        let at = now()
        // A clock that stands still or goes back counts as a very short read, never a negative weight.
        let span = lastCallAt.map { max(at.timeIntervalSince($0), Self.minimumSpan) } ?? MachineRecord.sampleInterval
        lastCallAt = at
        latestRead = (usage, at)
        unkeptRead = MenuRead(usage: usage, span: span)
        return usage
    }

    /// Reuses a fresh menu-bar whole-machine reading when the menu bar is already polling at the same cadence,
    /// avoiding duplicate FFI calls and shortened rate windows for CPU and network.
    func recentMenuUsage(maxAge: TimeInterval) -> FfiSystemUsage? {
        guard isFedByMenuBar, let latestRead else { return nil }
        let age = now().timeIntervalSince(latestRead.at)
        guard age >= 0, age <= maxAge else { return nil }
        return latestRead.usage
    }

    /// Cached `LookHistory` for the current `historyRevision` so 2 s totals ticks do not rebuild history structs.
    func lookHistory() -> LookHistory {
        let revision = historyRevision
        if let cached = cachedHistory, cached.revision == revision { return cached.history }
        let built = LookHistory(record, day: dayRecord)
        cachedHistory = (revision, built)
        return built
    }

    /// Cached CPU lane line and drawn span, recomputed only when history advances or the picked range changes.
    func cpuLane(range: LookRange) -> (line: LookLine, span: TimeInterval) {
        let revision = historyRevision
        if let cached = cachedCPULane, cached.revision == revision, cached.range == range {
            return (cached.line, cached.span)
        }
        let history = lookHistory()
        let span = history.drawnSpan(for: range, of: .cpu)
        let line = LookOverviewModel.cpuLine(history, span: span)
        cachedCPULane = (revision, range, line, span)
        return (line, span)
    }

    /// Cached download line of the last hour, for the board's Network tile; recomputed only when history advances.
    func networkLane() -> LookLine {
        let revision = historyRevision
        if let cached = cachedNetworkLane, cached.revision == revision { return cached.line }
        let history = lookHistory()
        let span = history.drawnSpan(for: .hour, of: .download)
        let runs = history.runs(last: span, of: .download)
        let line = LookLine(runs: runs, span: span, newest: history.newest, ceiling: LookLine.networkCeiling(runs))
        cachedNetworkLane = (revision, line)
        return line
    }

    /// The last hour both ways for the Network popover, on one time axis and one scale.
    func networkLines() -> BoardNetworkDetail.Lines {
        let revision = historyRevision
        if let cached = cachedNetworkLines, cached.revision == revision { return cached.lines }
        let history = lookHistory()
        let span = history.drawnSpan(for: .hour, sharedBy: [.download, .upload])
        let down = history.runs(last: span, of: .download), up = history.runs(last: span, of: .upload)
        let ceiling = LookLine.networkCeiling(down + up)
        let lines = BoardNetworkDetail.Lines(down: LookLine(runs: down, span: span, newest: history.newest, ceiling: ceiling),
                                             up: LookLine(runs: up, span: span, newest: history.newest, ceiling: ceiling), span: span)
        cachedNetworkLines = (revision, lines)
        return lines
    }

    /// The charge since launch, up to the record's six hours: the minutes kept across Quit hold no battery.
    func batteryLane() -> (line: LookLine, span: TimeInterval) {
        let revision = historyRevision
        if let cached = cachedBatteryLane, cached.revision == revision { return (cached.line, cached.span) }
        let runs = record.runs(last: MachineRecord.window) { $0.batteryPercent }
        let newest = record.samples.last?.at
        let span = runs.first?.first.flatMap { first in newest.map { $0.timeIntervalSince(first.at) } } ?? 0
        let line = LookLine(runs: runs, span: span, newest: newest, ceiling: 100)
        cachedBatteryLane = (revision, line, span)
        return (line, span)
    }

    /// Cached Memory lane line and drawn span, recomputed only when history, range, or total RAM changes.
    func memoryLane(range: LookRange, totalBytes: UInt64) -> (line: LookLine, span: TimeInterval) {
        let revision = historyRevision
        if let cached = cachedMemoryLane, cached.revision == revision, cached.range == range, cached.totalBytes == totalBytes {
            return (cached.line, cached.span)
        }
        let history = lookHistory()
        let span = history.drawnSpan(for: range, of: .memoryUsed)
        let line = LookLine(runs: history.runs(last: span, of: .memoryUsed), span: span, newest: history.newest, ceiling: Double(totalBytes))
        cachedMemoryLane = (revision, range, totalBytes, line, span)
        return (line, span)
    }

    /// The read just made is one the menu bar kept (not thrown away after waking): the next tick averages it with the others.
    func keepMenuRead() {
        guard let read = unkeptRead else { return }
        unkeptRead = nil
        guard isFedByMenuBar else { return }
        menuReads.append(read)
    }

    /// The menu bar's source starts or stops reading on its own. While it does, the tick makes no call of its own (`averagedMenuUsage`);
    /// when it stops the tick goes back to its own call.
    func feedFromMenuBar(_ on: Bool) {
        guard on != isFedByMenuBar else { return }
        isFedByMenuBar = on
        menuReads = []
        unkeptRead = nil
    }

    private static let minimumSpan: TimeInterval = 0.001
    /// Quick reads after launch and the gap between them, before the ten-second beat.
    private static let launchReads = 2
    private static let launchGap: TimeInterval = 1.5

    /// The reading a tick records while the menu bar reads: the time-weighted average of the reads since the last tick. CPU is each
    /// read's percent weighted by the time it covers; network is the total bytes over the total time; memory, swap and the rest are the
    /// newest read's. `nil` without a read, when the tick makes its own call.
    private func averagedMenuUsage() -> FfiSystemUsage? {
        guard isFedByMenuBar, let newest = menuReads.last else { return nil }
        var average = newest.usage
        let cpu = menuReads.filter { !$0.usage.cpuWarmingUp && $0.usage.cpuPercent != nil }
        let cpuTime = cpu.reduce(0) { $0 + $1.span }
        if cpuTime > 0 {
            average.cpuPercent = Float(cpu.reduce(0) { $0 + Double($1.usage.cpuPercent ?? 0) * $1.span } / cpuTime)
            average.cpuWarmingUp = false
        }
        let network = menuReads.filter { !$0.usage.networkWarmingUp && $0.usage.network != nil }
        let networkTime = network.reduce(0) { $0 + $1.span }
        if networkTime > 0 {
            let received = network.reduce(0) { $0 + Double($1.usage.network?.receivedBytesPerSecond ?? 0) * $1.span }
            let sent = network.reduce(0) { $0 + Double($1.usage.network?.sentBytesPerSecond ?? 0) * $1.span }
            average.network = FfiNetworkThroughput(receivedBytesPerSecond: UInt64((received / networkTime).rounded()),
                                                   sentBytesPerSecond: UInt64((sent / networkTime).rounded()))
            average.networkWarmingUp = false
        }
        return average
    }

    /// A disk reading made elsewhere, after a clean or by the open window: the menu bar and the popover show it at once, without waiting
    /// for the next `diskEvery` tick. A failed one keeps the last figure. The 24 hour change ends at it too.
    func adopt(disk reading: FfiDiskCapacity?) {
        guard let reading else { return }
        disk = reading
        adoptedDisks &+= 1
        recordDiskSample()
    }

    func sleep() {
        asleep = true
        flushDayRecord()
    }

    func wake() {
        guard asleep else { return }
        asleep = false
        discardNext = true
    }

    /// One tick: a whole-machine read and the battery level, plus the disk on every `diskEvery`th. Does nothing while asleep. A
    /// Mac found to have no battery is never asked again (R9).
    func sampleOnce() async {
        guard !asleep else { return }
        let usage: FfiSystemUsage
        if let averaged = averagedMenuUsage() {
            usage = averaged
        } else {
            usage = await engine.machineUsage()
            let at = now()
            lastCallAt = at
            latestRead = (usage, at)
        }
        menuReads = []
        let readDisk = ticks % Self.diskEvery == 0
        ticks += 1
        if readDisk {
            let adopted = adoptedDisks
            let reading = await engine.diskCapacity()
            // A reading adopted meanwhile may follow a clean that this one began before: it stays.
            if adopted == adoptedDisks {
                disk = reading
                onDisk(reading)
            }
        }
        // A sleep that began during the read makes this reading average the sleep too.
        guard !asleep else { return }
        if readDisk { recordDiskSample() }
        if battery != .absent { battery = readBattery() }
        if discardNext { discardNext = false; return }
        latest = usage
        let power = Self.power(battery)
        let network = usage.networkWarmingUp ? nil : usage.network
        record.append(MachineSample(at: now(), cpu: usage.cpuWarmingUp ? nil : usage.cpuPercent.map(Double.init),
                                    memoryUsed: usage.memoryUsedBytes, batteryPercent: power.percent, onBattery: power.onBattery,
                                    networkReceived: network.map { Double($0.receivedBytesPerSecond) }, networkSent: network.map { Double($0.sentBytesPerSecond) },
                                    swapUsed: regions.contains(.ram) ? usage.swapUsedBytes : nil))
        recordMinute()
        historyRevision &+= 1
        onSample()
        onTick()
    }

    /// A minute has passed: its mean joins the day record, and the file is written off the main actor every `daySaveEvery` minutes (NL-F02, DS80).
    private func recordMinute() {
        guard let dayStore, dayRecord.roll(record, now: now()) else { return }
        unsavedDayMinutes += 1
        guard unsavedDayMinutes >= daySaveEvery else { return }
        saveDayRecord(to: dayStore)
    }

    /// Persists any batched minutes immediately (called on sleep and app termination so no history is lost).
    func flushDayRecord() {
        guard let dayStore, unsavedDayMinutes > 0 else { return }
        saveDayRecord(to: dayStore)
    }

    private func saveDayRecord(to dayStore: LookDayRecordStore) {
        unsavedDayMinutes = 0
        let snapshot = dayRecord, previous = daySave
        daySave = Task.detached(priority: .utility) {
            await previous?.value
            dayStore.save(snapshot)
        }
    }

    /// Waits for the record writes already started off the main actor, so a check reads the file only after they land.
    func waitForSaves() async {
        await diskSave?.value
        await daySave?.value
    }

    /// The disk reading just taken goes to the record while Overview is on, which keeps one as a sample about every ten minutes; no read
    /// of its own.
    private func recordDiskSample() {
        guard regions.contains(.overview), let disk, StorageState.usedBytes(disk) != nil else { return }
        let sample = DiskSample(at: now(), free: disk.availableBytes, total: disk.totalBytes)
        guard diskRecord.append(sample), let diskStore else { return }
        let snapshot = diskRecord, previous = diskSave
        diskSave = Task.detached(priority: .utility) {
            await previous?.value
            diskStore.save(snapshot)
        }
    }

    private static func power(_ battery: BatteryAvailability?) -> (percent: Double?, onBattery: Bool?) {
        guard case .reading(let reading)? = battery else { return (nil, nil) }
        let onBattery: Bool? = switch reading.state {
        case .onBattery?, .low?: true
        case .charging?, .pluggedNotCharging?: false
        case nil: nil
        }
        return (reading.percent.map(Double.init), onBattery)
    }

    /// Reads at once, twice more 1.5 s apart, then every ten seconds with room for the system to batch the wake-ups, until cancelled.
    func run() async {
        let center = NSWorkspace.shared.notificationCenter
        let observers = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.sleep() }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.wake() }
            },
            NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.flushDayRecord() }
            },
        ]
        defer {
            center.removeObserver(observers[0])
            center.removeObserver(observers[1])
            NotificationCenter.default.removeObserver(observers[2])
        }
        // The first read has no CPU (warming up), and a line needs two points: two quick follow-ups put a chart on the Overview tiles within seconds of launch.
        var quickReads = Self.launchReads
        while !Task.isCancelled {
            await sampleOnce()
            let wait = quickReads > 0 ? Self.launchGap : MachineRecord.sampleInterval
            quickReads = max(0, quickReads - 1)
            // `Task.sleep` throws only on cancellation, which ends the loop.
            guard (try? await Task.sleep(for: .seconds(wait), tolerance: .seconds(quickReads > 0 ? 0.2 : 2))) != nil else { return }
        }
    }
}
