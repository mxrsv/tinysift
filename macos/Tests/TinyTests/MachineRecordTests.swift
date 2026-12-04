import Foundation
import ServiceManagement
import TinyEngine

/// A `MachineEngine` that answers from a script, so a tick's effect on the record can be checked without waiting.
private final class FakeMachineEngine: MachineEngine, @unchecked Sendable {
    var usages: [FfiSystemUsage] = []
    var disk: FfiDiskCapacity?
    private(set) var machineReads = 0
    private(set) var diskReads = 0

    func machineUsage() async -> FfiSystemUsage {
        defer { machineReads += 1 }
        return usages[min(machineReads, usages.count - 1)]
    }

    func diskCapacity() async -> FfiDiskCapacity? {
        diskReads += 1
        return disk
    }
}

private final class FakeLoginItem: LoginItem {
    var status: SMAppService.Status = .notRegistered
    var failure: (any Error)?
    func register() throws {
        if let failure { throw failure }
        status = .enabled
    }
    func unregister() throws {
        if let failure { throw failure }
        status = .notRegistered
    }
}

@MainActor enum MachineRecordTests {
    private static let base = Date(timeIntervalSince1970: 1_000_000)

    static func run() async throws {
        try recordKeepsSixHoursAndIgnoresStaleTimestamps()
        try silencesAndMissingReadingsSplitTheLine()
        try recordMemoryIsBounded()
        try await recorderThrowsAwayWarmupAndSleep()
        try await recorderReadsDiskEverySixthTick()
        try await almostFullNeedsACriticalReading()
        try await batteryJoinsTheRecord()
        try await networkJoinsTheRecord()
        try await swapJoinsTheRecordForRAMOnly()
        try await diskSamplesFollowTheOverviewRegion()
        try dockFollowsTheMainWindow()
        try launchAtLoginShowsTheSystemsAnswer()
        print("PASS: 12 menu bar record checks (6 hours kept, stale timestamps, gaps, bounded size, warm-up and sleep, disk cadence, almost full, battery, network, swap with the RAM region, disk samples with the Overview region, Dock icon, open at login)")
    }

    private static func at(_ seconds: TimeInterval) -> Date { base.addingTimeInterval(seconds) }

    private static func sample(_ seconds: TimeInterval, cpu: Double? = 10, memory: UInt64? = 1) -> MachineSample {
        MachineSample(at: at(seconds), cpu: cpu, memoryUsed: memory)
    }

    private static func recordKeepsSixHoursAndIgnoresStaleTimestamps() throws {
        var record = MachineRecord()
        for tick in 0...(Int(MachineRecord.window / MachineRecord.sampleInterval) + 50) {
            record.append(sample(TimeInterval(tick) * MachineRecord.sampleInterval))
        }
        let newest = record.samples.last!.at
        try check(record.samples.count == MachineRecord.capacity, "capacity holds")
        try check(newest.timeIntervalSince(record.samples.first!.at) == MachineRecord.window, "exactly six hours are kept")
        record.append(MachineSample(at: newest, cpu: 99, memoryUsed: 1))
        record.append(MachineSample(at: newest.addingTimeInterval(-5), cpu: 99, memoryUsed: 1))
        try check(record.samples.last?.cpu == 10, "a timestamp at or before the newest is ignored")
        record.append(MachineSample(at: newest.addingTimeInterval(-MachineRecord.gapThreshold - 1), cpu: 5, memoryUsed: 1))
        try check(record.samples.count == 1, "a clock stepped far back starts a new record")
        try check(record.samples(last: 300).count == 1, "last(span) reads the tail")
    }

    private static func silencesAndMissingReadingsSplitTheLine() throws {
        var record = MachineRecord()
        record.append(sample(0)); record.append(sample(10)); record.append(sample(20, cpu: nil))
        record.append(sample(30)); record.append(sample(40))
        // A sleep: nothing recorded for an hour.
        record.append(sample(3_640)); record.append(sample(3_650))
        let lines = record.runs(last: 6 * 3600) { $0.cpu }
        try check(lines.map(\.count) == [2, 2, 2], "a missing reading and a long silence each break the line")
        try check(record.runs(last: 6 * 3600, of: { $0.cpu }).flatMap { $0 }.allSatisfy { $0.value == 10 }, "no value is invented across a gap")
        let recent = record.runs(last: 20) { $0.cpu }
        try check(recent.map(\.count) == [2], "a shorter range keeps only its own tail")
    }

    private static func recordMemoryIsBounded() throws {
        var record = MachineRecord()
        for tick in 0..<(MachineRecord.capacity + 500) { record.append(sample(TimeInterval(tick) * MachineRecord.sampleInterval)) }
        let bytes = MemoryLayout<MachineSample>.stride * record.samples.count
        // 88 B a sample until the swap reading (one optional UInt64, DA2) made it 104 B: still hundreds of kB, the same order of magnitude.
        try check(bytes < 250_000, "six hours of samples cost under 250 kB (\(bytes) B)")
    }

    private static func batteryJoinsTheRecord() async throws {
        func recorder(_ answers: [BatteryAvailability]) -> (MachineRecorder, () -> Int) {
            let engine = FakeMachineEngine()
            engine.usages = Array(repeating: usage(cpu: 10), count: answers.count + 3)
            var clock = base
            var asked = 0
            let recorder = MachineRecorder(engine: engine, now: { clock += 10; return clock }, battery: {
                defer { asked += 1 }
                return answers[min(asked, answers.count - 1)]
            })
            return (recorder, { asked })
        }

        let (none, noneAsked) = recorder([.absent, .reading(BatteryReading(percent: 50, state: .onBattery, minutes: nil))])
        for _ in 0..<3 { await none.sampleOnce() }
        try check(noneAsked() == 1 && none.battery == .absent, "no battery is asked once and never again")
        try check(none.record.samples.allSatisfy { $0.batteryPercent == nil && $0.onBattery == nil } && none.record.samples.count == 3,
                  "CPU and RAM keep recording without a battery")

        let (mute, muteAsked) = recorder([.unreadable, .reading(BatteryReading(percent: 80, state: .charging, minutes: 30))])
        await mute.sampleOnce()
        try check(mute.battery == .unreadable && mute.record.samples.last?.batteryPercent == nil, "unreadable is no level, never zero")
        await mute.sampleOnce()
        try check(muteAsked() == 2 && mute.record.samples.last?.batteryPercent == 80 && mute.record.samples.last?.onBattery == false,
                  "unreadable keeps asking, and charging is not on battery")
        try check(mute.battery == .reading(BatteryReading(percent: 80, state: .charging, minutes: 30)), "the newest answer is kept for the popover")

        let (on, onAsked) = recorder([
            .reading(BatteryReading(percent: 40, state: .onBattery, minutes: 90)), .reading(BatteryReading(percent: 9, state: .low, minutes: 10)),
            .reading(BatteryReading(percent: nil, state: nil, minutes: nil)),
        ])
        await on.sampleOnce()
        await on.sampleOnce()
        try check(on.record.samples.map(\.onBattery) == [true, true] && on.record.samples.map(\.batteryPercent) == [40, 9], "low is still on battery")
        on.sleep()
        await on.sampleOnce()
        try check(onAsked() == 2, "nothing is asked while the Mac sleeps")
        on.wake()
        await on.sampleOnce()
        await on.sampleOnce()
        try check(on.record.samples.last?.batteryPercent == nil && on.record.samples.last?.onBattery == nil, "a field macOS did not give stays nil")
    }

    private static func usage(cpu: Float?, warming: Bool = false, memory: UInt64? = 1_000, network: FfiNetworkThroughput? = nil,
                              networkWarming: Bool = false, swap: UInt64? = nil) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: cpu, cpuWarmingUp: warming, memoryUsedBytes: memory, memoryTotalBytes: 4_000,
                       memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil,
                       logicalCores: nil, loadAverage: nil, swapUsedBytes: swap, swapTotalBytes: nil, memoryPressure: nil,
                       network: network, networkWarmingUp: networkWarming)
    }

    /// Core's baseline sample and an unreadable port both leave the record's network empty, never zero; a measured rate lands
    /// in both directions and draws as its own measure.
    private static func networkJoinsTheRecord() async throws {
        let engine = FakeMachineEngine()
        let rate = FfiNetworkThroughput(receivedBytesPerSecond: 12_400_000, sentBytesPerSecond: 1_100_000)
        engine.usages = [usage(cpu: 10, network: rate, networkWarming: true), usage(cpu: 10, network: nil), usage(cpu: 10, network: rate)]
        var clock = base
        let recorder = MachineRecorder(engine: engine, now: { clock += 10; return clock })
        for _ in 0..<3 { await recorder.sampleOnce() }
        try check(recorder.record.samples.map(\.networkReceived) == [nil, nil, 12_400_000] && recorder.record.samples.map(\.networkSent) == [nil, nil, 1_100_000],
                  "warming up and unreadable stay nil; a rate is recorded in bytes per second")
        let download = MachineChartModel(record: recorder.record, range: .fiveMinutes, measure: .networkReceived)
        let upload = MachineChartModel(record: recorder.record, range: .fiveMinutes, measure: .networkSent)
        try check(download.peak == 12_400_000 && upload.peak == 1_100_000 && download.runs.count == 1, "each direction is its own measure")
        for (peak, top) in [(nil, 100_000.0), (0, 100_000), (120_000, 200_000), (12_400_000, 20_000_000), (50_000_000, 50_000_000), (51_000_000, 100_000_000)] as [(Double?, Double)] {
            try check(MachineReadingText.rateScale(peak: peak, unit: .bytes) == top, "a peak of \(String(describing: peak)) draws against \(top), not \(MachineReadingText.rateScale(peak: peak, unit: .bytes))")
        }
    }

    private static func recorderThrowsAwayWarmupAndSleep() async throws {
        let engine = FakeMachineEngine()
        engine.usages = [usage(cpu: nil, warming: true), usage(cpu: 20), usage(cpu: 30), usage(cpu: 40)]
        var clock = base
        let recorder = MachineRecorder(engine: engine, now: { clock += 10; return clock })
        await recorder.sampleOnce()
        try check(recorder.record.samples.map(\.cpu) == [nil], "warm-up is recorded as not measured, never zero")
        recorder.sleep()
        await recorder.sampleOnce()
        try check(engine.machineReads == 1 && recorder.record.samples.count == 1, "nothing is read while the Mac sleeps")
        recorder.wake()
        await recorder.sampleOnce()
        try check(recorder.record.samples.count == 1, "the first read after waking averages the sleep and is dropped")
        await recorder.sampleOnce()
        try check(recorder.record.samples.map(\.cpu) == [nil, 30], "recording resumes after that")
        try check(recorder.latest?.cpuPercent == 30, "the newest reading is kept for the popover")
    }

    /// Swap is recorded for the RAM page's 1 hour change (DA2, RA1); a release keeps the sample it always had (AC-S11).
    private static func swapJoinsTheRecordForRAMOnly() async throws {
        func record(regions: Set<StatsRegion>, swap: UInt64?) async -> [UInt64?] {
            let engine = FakeMachineEngine()
            engine.usages = [usage(cpu: 10, swap: swap), usage(cpu: 10, swap: swap.map { $0 + 5 })]
            var clock = base
            let recorder = MachineRecorder(engine: engine, now: { clock += 10; return clock }, regions: regions)
            for _ in 0..<2 { await recorder.sampleOnce() }
            return recorder.record.samples.map(\.swapUsed)
        }
        let on = await record(regions: [.ram], swap: 2_000)
        try check(on == [2_000, 2_005], "the RAM region records swap used at every sample")
        let unreadable = await record(regions: [.ram], swap: nil)
        try check(unreadable == [nil, nil], "an unreadable swap is nil, never zero")
        for regions: Set<StatsRegion> in [[], [.overview, .cpu, .agents, .search]] {
            let off = await record(regions: regions, swap: 2_000)
            try check(off == [nil, nil], "without the RAM region the sample carries no swap (\(regions.count) regions)")
        }
    }

    /// One disk sample about every ten minutes from the reads the recorder already makes, in a file across Quit, only while the
    /// Overview region is on (DA3, OV5); with it off nothing is recorded and no file or folder appears (AC-S11).
    private static func diskSamplesFollowTheOverviewRegion() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-recorder-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = DiskRecordStore(file: folder.appendingPathComponent("support", isDirectory: true).appendingPathComponent(DiskRecordStore.fileName))
        func run(regions: Set<StatsRegion>, ticks: Int, disk: FfiDiskCapacity?, start: TimeInterval = 0) async -> (MachineRecorder, FakeMachineEngine) {
            let engine = FakeMachineEngine()
            engine.usages = [usage(cpu: 1)]
            engine.disk = disk
            var seconds = start
            let recorder = MachineRecorder(engine: engine, now: { at(seconds) }, regions: regions, diskStore: store)
            for tick in 0..<ticks {
                seconds = start + TimeInterval(tick) * MachineRecord.sampleInterval
                await recorder.sampleOnce()
            }
            await recorder.waitForSaves()
            return (recorder, engine)
        }
        let disk = FfiDiskCapacity(name: "Data", mountPoint: "/", totalBytes: 1_000, availableBytes: 400)

        for regions: Set<StatsRegion> in [[], [.cpu, .ram, .agents, .search]] {
            let (off, engine) = await run(regions: regions, ticks: 130, disk: disk)
            try check(engine.diskReads == 22 && off.disk == disk, "the disk is read as it always was")
            try check(off.diskRecord.samples.isEmpty, "Overview off: no disk sample is kept")
            try check(!FileManager.default.fileExists(atPath: folder.path), "Overview off: no file and no folder are written")
        }

        let (on, _) = await run(regions: [.overview], ticks: 130, disk: disk)
        // 130 ticks of 10 s read the disk every 60 s; a read becomes a sample when ten minutes have passed: ticks 0, 60 and 120.
        try check(on.diskRecord.samples.map(\.at) == [at(0), at(600), at(1_200)], "one sample about every ten minutes, from the existing reads")
        try check(on.diskRecord.samples.allSatisfy { $0.free == 400 && $0.total == 1_000 }, "each carries free and total")
        try check(store.load() == on.diskRecord, "the file holds the record")
        // The next run's clock continues from where the last one stopped: a clock set back would restart the record instead.
        let (after, _) = await run(regions: [.overview], ticks: 1, disk: disk, start: 1_300)
        try check(after.diskRecord.samples.count == 3, "a new run starts from the file, so history survives Quit")

        try FileManager.default.removeItem(at: folder)
        let (nothing, _) = await run(regions: [.overview], ticks: 130, disk: nil)
        try check(nothing.diskRecord.samples.isEmpty && !FileManager.default.fileExists(atPath: folder.path), "no disk reading, no sample and no file")
        let (implausible, _) = await run(regions: [.overview], ticks: 13,
                                         disk: FfiDiskCapacity(name: "Data", mountPoint: "/", totalBytes: 0, availableBytes: 0))
        try check(implausible.diskRecord.samples.isEmpty, "a disk with no total is not a sample")
    }

    private static func recorderReadsDiskEverySixthTick() async throws {
        let engine = FakeMachineEngine()
        engine.usages = [usage(cpu: 1)]
        let recorder = MachineRecorder(engine: engine)
        for _ in 0..<13 { await recorder.sampleOnce() }
        try check(engine.diskReads == 3, "disk is read on the 1st, 7th and 13th tick (\(engine.diskReads))")
    }

    private static func almostFullNeedsACriticalReading() async throws {
        let engine = FakeMachineEngine()
        engine.usages = [usage(cpu: 1)]
        let recorder = MachineRecorder(engine: engine)
        try check(!recorder.diskAlmostFull, "no reading is not a warning")
        engine.disk = FfiDiskCapacity(name: "Data", mountPoint: "/", totalBytes: 1_000, availableBytes: 100)
        await recorder.sampleOnce()
        try check(!recorder.diskAlmostFull, "90% used is getting full, not almost full")
        engine.disk = FfiDiskCapacity(name: "Data", mountPoint: "/", totalBytes: 1_000, availableBytes: 40)
        for _ in 0..<MachineRecorder.diskEvery { await recorder.sampleOnce() }
        try check(recorder.diskAlmostFull, "96% used is almost full")
        engine.disk = nil
        for _ in 0..<MachineRecorder.diskEvery { await recorder.sampleOnce() }
        try check(!recorder.diskAlmostFull, "an unreadable disk clears the mark instead of keeping a stale one")
    }

    private static func dockFollowsTheMainWindow() throws {
        try check(DockPresence.policy(mainWindowOpen: true) == .regular, "open window: Dock icon")
        try check(DockPresence.policy(mainWindowOpen: false) == .accessory, "closed window: menu bar only")
    }

    private static func launchAtLoginShowsTheSystemsAnswer() throws {
        let item = FakeLoginItem()
        let login = LaunchAtLogin(item: item)
        try check(!login.isOn && login.failure == nil, "starts off")
        login.set(true)
        try check(login.isOn, "turning it on registers")
        item.status = .notRegistered
        login.refresh()
        try check(!login.isOn, "the user can switch it off in System Settings; the toggle follows")
        item.status = .requiresApproval
        login.refresh()
        try check(login.needsApproval && !login.isOn, "waiting for approval is not on")
        item.failure = NSError(domain: "fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: "denied"])
        login.set(true)
        try check(login.failure?.contains("denied") == true, "a failed change says why")
    }
}
