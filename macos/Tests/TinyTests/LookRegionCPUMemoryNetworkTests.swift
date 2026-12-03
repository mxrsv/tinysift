import Foundation
import TinyEngine

/// Look v2's CPU, Memory and Network pages (task 11; LV-B4, LV-C2, LV-O3;
/// functions list items 12, 14, 15, 36): the toolbar status in the app's own words, Network's one threshold and its figures, the
/// lane's time labels, and a breakdown's bar that keeps each part's step while sizes change.
@MainActor enum LookRegionCPUMemoryNetworkTests {
    static func run() throws {
        try cpuAndMemoryStatusesUseTheAppsWords()
        try networkSaysHeavyOnlyOverTheConstant()
        try theLaneAxisDividesTheDrawnSpan()
        try aBreakdownKeepsEachPartsStep()
        try networkReadsBothDirectionsAndTheirPeaks()
        try aShortRecordFillsTheNetworkChart()
        print("PASS: 6 look v2 CPU, Memory and Network checks (status words, the 100 MB/s constant, lane axis, breakdown steps, Network figures and span)")
    }

    private static func usage(cpu: Float = 20, down: UInt64 = 0, up: UInt64 = 0, warming: Bool = false) -> FfiSystemUsage {
        var usage = OverviewBoardFixtureValues.usage(cpu: cpu, cores: 12)
        usage.network = FfiNetworkThroughput(receivedBytesPerSecond: down, sentBytesPerSecond: up)
        usage.networkWarmingUp = warming
        return usage
    }

    private static func cpuAndMemoryStatusesUseTheAppsWords() throws {
        let cpu = { (percent: Double) in LookOverviewModel.cpu(usage(cpu: Float(percent)), line: .empty) }
        try check(LookRegionStatus.cpu(cpu(20)) == LookPageStatus(.ok, "Normal"), "calm CPU: a green check and Normal")
        try check(LookRegionStatus.cpu(cpu(75)) == LookPageStatus(.warning, "High load"), "CPU from 70: High load, the app's word")
        try check(LookRegionStatus.cpu(cpu(95)) == LookPageStatus(.critical, "Maxed out"), "CPU from 90: Maxed out")
        try check(LookRegionStatus.cpu(LookReading()) == LookPageStatus(.none, "Collecting…"), "no sample yet: Collecting…, no icon")
        try check(LookRegionStatus.cpu(LookReading(unavailable: true)) == nil, "unreadable CPU: no status, the lane says Unavailable")
        let memory = LookReading(figure: "14.8 GB", severity: .normal)
        try check(LookRegionStatus.memory(memory, pressure: .normal) == LookPageStatus(.ok, "Pressure normal"), "memory pressure normal")
        try check(LookRegionStatus.memory(memory, pressure: .warning) == LookPageStatus(.warning, "Pressure warning"), "pressure warning")
        try check(LookRegionStatus.memory(memory, pressure: .critical) == LookPageStatus(.critical, "Pressure critical"), "pressure critical")
        try check(LookRegionStatus.memory(memory, pressure: nil) == nil, "pressure unread: nothing is said rather than normal")
        try check(LookRegionStatus.memory(LookReading(), pressure: nil) == LookPageStatus(.none, "Collecting…"), "memory before the first sample")
    }

    private static func networkSaysHeavyOnlyOverTheConstant() throws {
        try check(LookNetworkTraffic.heavy == 100_000_000, "the one constant is 100 MB/s")
        try check(LookRegionStatus.network(usage(down: 99_000_000)) == LookPageStatus(.ok, "Normal traffic"), "under it: Normal traffic")
        try check(LookRegionStatus.network(usage(down: 100_000_000)) == LookPageStatus(.ok, "Normal traffic"), "at it: still normal, over means more")
        try check(LookRegionStatus.network(usage(down: 100_000_001)) == LookPageStatus(.warning, "Heavy traffic"), "over it: Heavy traffic")
        try check(LookRegionStatus.network(usage(down: 1, up: 900_000_000)) == LookPageStatus(.ok, "Normal traffic"), "heavy is about download")
        try check(LookRegionStatus.network(usage(warming: true)) == LookPageStatus(.none, "Collecting…"), "rates warming up: Collecting…")
        try check(LookRegionStatus.network(nil) == LookPageStatus(.none, "Collecting…"), "no usage yet: Collecting…")
        // Read, not warming up, and no rates: no interface answered. That is not "Collecting…" for ever (audit U5, 2026-11-24).
        var unread = usage()
        unread.network = nil
        try check(LookRegionStatus.network(unread) == nil, "rates that could not be read say nothing")
        let words = [LookRegionStatus.network(usage()), LookRegionStatus.network(usage(down: 200_000_000))].compactMap { $0?.text }
        try check(!words.contains { $0.contains("Connected") || $0.contains("Offline") }, "the app cannot tell: no Connected, no Offline")
    }

    private static func theLaneAxisDividesTheDrawnSpan() throws {
        try check(LookLaneAxis.relative(span: 900) == ["15 min ago", "10", "5", "Now"], "15 minutes in thirds")
        try check(LookLaneAxis.relative(span: 3600) == ["60 min ago", "45", "30", "15", "Now"], "an hour in quarters")
        try check(LookLaneAxis.relative(span: 21_600) == ["6 h ago", "4", "2", "Now"], "six hours in thirds")
        try check(LookLaneAxis.relative(span: 86_400) == ["24 h ago", "18", "12", "6", "Now"], "a day in quarters")
        try check(LookLaneAxis.relative(span: 380) == ["6 min ago", "4", "2", "Now"], "a short history labels what is drawn, not the range")
        try check(LookLaneAxis.relative(span: 40) == ["40 s ago", "Now"], "under 90 s: seconds")
        try check(LookLaneAxis.relative(span: 0).isEmpty && LookLaneAxis.relative(span: .nan).isEmpty, "nothing drawn, no labels")
        let newest = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let clock = LookLaneAxis.clock(span: 3600, newest: newest)
        try check(clock.count == 6 && Set(clock).count == 6, "six clock labels, each its own time")
        try check(LookLaneAxis.clock(span: 3600, newest: nil).isEmpty, "no record, no clock labels")
        // A record of a few minutes puts several ticks in one minute: each time is printed once, the other ticks stay blank in place.
        let short = LookLaneAxis.clock(span: 120, newest: newest)
        let said = short.filter { !$0.isEmpty }
        try check(short.count == 6 && said.count < 6 && Set(said).count == said.count && short.last?.isEmpty == false,
                  "a short record never repeats a time, and keeps the newest: \(short)")
    }

    private static func aBreakdownKeepsEachPartsStep() throws {
        let ramp = Theme.Look.Ramp.cpu
        func parts(_ values: [Double]) -> [LookSteps.Part] { zip(["Apps", "Agents", "macOS"], values).map { LookSteps.Part(name: $0, value: $1) } }
        let rest = LookSteps.Part(name: "Idle", value: 50)
        let calm = LookSteps(parts: parts([24, 6, 4]), tones: .ramp(ramp), rest: rest, keepsOrder: true)
        try check(calm.segments.map(\.name) == ["Apps", "Agents", "macOS"], "the bar lays the parts as the legend lists them")
        try check(calm.segments.map(\.tone) == [ramp.part(0), ramp.part(1), ramp.part(2)], "Apps the main tone, Agents the lightest, macOS the darkest")
        let swapped = LookSteps(parts: parts([4, 24, 6]), tones: .ramp(ramp), rest: rest, keepsOrder: true)
        try check(swapped.tone(of: "Agents") == ramp.part(1), "Agents keeps its step when it grows past Apps")
        let none = LookSteps(parts: parts([24, 0, 4]), tones: .ramp(ramp), rest: rest, keepsOrder: true)
        try check(none.segments.map(\.name) == ["Apps", "macOS"] && none.tone(of: "macOS") == ramp.part(2), "an empty part is not drawn and macOS keeps its own step")
        try check(none.rest?.tone == Theme.Look.track, "a bar's rest defaults to the track; the card passes `idle`")
        let ranked = LookSteps(parts: parts([4, 24, 6]), tones: .ramp(ramp), rest: rest)
        try check(ranked.segments.first?.name == "Agents", "without `keepsOrder` the bar is largest first, as before")
    }

    private static func networkReadsBothDirectionsAndTheirPeaks() throws {
        var record = MachineRecord()
        let newest = Date(timeIntervalSinceReferenceDate: 800_000_000)
        for index in 0..<360 {
            let at = newest.addingTimeInterval(-Double(359 - index) * MachineRecord.sampleInterval)
            record.append(MachineSample(at: at, cpu: 10, memoryUsed: 1, networkReceived: Double(index % 40) * 1_000_000, networkSent: 500_000))
        }
        let model = LookNetworkModel(usage: usage(down: 12_400_000, up: 1_100_000), record: record, range: .oneHour, unit: .bytes)
        // The formatter's own words, so the checks hold in any locale.
        let rate = { (bytes: Double) in ResourceFormat.rate(bytes, unit: .bytes) }
        let down = LookFigureParts.split(rate(12_400_000)), up = LookFigureParts.split(rate(1_100_000))
        try check(model.down.reading.figure == down.number && model.down.unit == down.unit && down.unit == "MB/s", "download: the number and its unit apart")
        try check(model.up.reading.figure == up.number && model.up.unit == up.unit, "upload likewise")
        try check(model.down.note == "Peak \(rate(39_000_000)) · last hour", "the peak under the figure, in the rate's own unit and the range's words")
        try check(model.up.note == "Peak \(rate(1_100_000)) · last hour", "upload has its own peak: the record's 0.5 MB/s, lifted to the live 1.1 MB/s")
        let calmUp = LookNetworkModel(usage: usage(down: 12_400_000, up: 100_000), record: record, range: .oneHour, unit: .bytes)
        try check(calmUp.up.note == "Peak \(rate(500_000)) · last hour", "a live rate under the record's peak leaves the record's peak")
        try check(model.status == LookPageStatus(.ok, "Normal traffic"), "the status after the name")
        try check(model.down.reading.severity == .normal && model.up.reading.severity == .normal, "calm traffic: figures in ink")
        let heavy = LookNetworkModel(usage: usage(down: 150_000_000, up: 1_000_000), record: record, range: .oneHour, unit: .bytes)
        try check(heavy.down.reading.severity == .warning && heavy.up.reading.severity == .warning, "heavy traffic: both figures read in the warning colour")
        try check(heavy.status == LookPageStatus(.warning, "Heavy traffic"), "and the title says so")
        try check(heavy.down.note == "Peak \(rate(150_000_000)) · last hour", "a live rate above the record's peak is the peak, never a peak lower than the figure")
        let empty = LookNetworkModel(usage: nil, record: MachineRecord(), range: .oneHour, unit: .bytes)
        try check(empty.down.reading.figure == nil && empty.down.unit == nil && empty.down.note == "Peak —", "nothing read: the dash and Peak —")
        try check(empty.down.line.isEmpty && empty.axis.isEmpty, "no lines and no labels")
        try check(LookFigureParts.split("14.8 GB") == LookFigureParts(number: "14.8", unit: "GB")
                  && LookFigureParts.split("36%") == LookFigureParts(number: "36", unit: "%") && LookFigureParts.split("—") == LookFigureParts(number: "—", unit: nil),
                  "figures split at the unit")
    }

    private static func aShortRecordFillsTheNetworkChart() throws {
        let newest = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func run(minutes: Double) -> [[(at: Date, value: Double)]] {
            [(0...Int(minutes * 6)).map { (at: newest.addingTimeInterval(-minutes * 60 + Double($0) * 10), value: 1.0) }]
        }
        try check(LookNetworkModel.drawnSpan(run(minutes: 10), range: .oneHour, newest: newest) == 600, "ten minutes of record: the chart draws ten, edge to edge")
        try check(LookNetworkModel.drawnSpan(run(minutes: 59.9), range: .oneHour, newest: newest) == 3600, "a window the record fills draws the whole range")
        try check(LookNetworkModel.drawnSpan([], range: .sixHours, newest: newest) == 6 * 3600, "no record: the range")
    }
}
