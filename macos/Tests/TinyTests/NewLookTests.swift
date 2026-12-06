import Foundation
import TinyEngine

/// The new look's routing and shared rules: the range rule (AC-G3), fixed scales and gaps (AC-G7), Breakdowns that add up and never go negative (AC-C2, AC-G8), and the
/// order held under the pointer (AC-G4, logic half).
@MainActor enum NewLookTests {
    static func run() throws {
        try everyBuildRoutesTheSixScreens()
        try aRangeOpensAfterTheStepBefore()
        try aShortHistoryFillsTheChart()
        try linesKeepAFixedScaleAndBreakAtGaps()
        try diskDrawsStepsOrAFlatLine()
        try cpuBreakdownAddsUpAndNeverGoesNegative()
        try memoryBreakdownAddsUpToTheRAM()
        try theOrderHoldsUnderThePointer()
        print("PASS: 8 new look checks (routing, range rule, Since, fixed scale and gaps, disk steps, CPU and Memory Breakdowns, held order)")
    }

    // MARK: Routing

    private static func everyBuildRoutesTheSixScreens() throws {
        let state = AppState()
        let routed = AppState.Screen.allCases.compactMap { screen in state.newLookPage(for: screen).map { (screen, $0) } }
        // Browsers joins since 0.10.0, where every build draws look v2. Applications is a level of Storage (`.apps` opens it), and
        // Network has no page: it is listed nowhere.
        try check(Set(routed.map(\.0)) == [.overview, .memory, .cpu, .storage, .largeFiles, .browsers, .duplicates, .loginItems],
                  "the eight screens route to the new look")
        try check(state.newLookPage(for: .apps) == nil && state.newLookPage(for: .memory) == .memory, "each to its own page")
    }

    private static func aRangeOpensAfterTheStepBefore() throws {
        let minute: TimeInterval = 60
        try check(LookRange.allCases.map(\.title) == ["15m", "1h", "6h", "24h"], "four steps, 24h among them (DS77)")
        try check(LookRange.quarter.isOpen(covered: 0), "15m is always open")
        try check(!LookRange.hour.isOpen(covered: 5 * minute) && !LookRange.sixHours.isOpen(covered: 5 * minute), "after 5 minutes only 15m")
        try check(!LookRange.hour.isOpen(covered: 15 * minute), "1h opens only once the history is longer than 15 minutes")
        try check(LookRange.hour.isOpen(covered: 15 * minute + 1), "1h after 15 minutes")
        try check(LookRange.hour.isOpen(covered: 58 * minute) && !LookRange.sixHours.isOpen(covered: 58 * minute), "after 58 minutes 1h, not 6h")
        try check(LookRange.sixHours.isOpen(covered: 7 * 3600), "after 7 hours all three")
        try check(LookRange.effective(.sixHours, covered: 20 * minute) == .hour, "a closed pick draws the longest open step under it")
        try check(LookRange.effective(.sixHours, covered: 5 * minute) == .quarter, "down to 15m")
        try check(LookRange.hour.opensAfter == "Available after 15 minutes of running"
                  && LookRange.sixHours.opensAfter == "Available after 1 hour of running", "a dimmed step says when it opens")
    }

    private static func aShortHistoryFillsTheChart() throws {
        let launch = Date(timeIntervalSince1970: 1_800_000_000)
        let span = { (seconds: TimeInterval) -> LookHistory in
            var record = MachineRecord()
            for at in stride(from: 0, through: seconds, by: MachineRecord.sampleInterval) {
                record.append(MachineSample(at: launch.addingTimeInterval(at), cpu: 10, memoryUsed: nil))
            }
            return LookHistory(record)
        }
        let history = span(5 * 60)
        try check(history.since(for: .quarter) == launch, "Since shows the launch time while the history is shorter than the range")
        try check(history.drawnSpan(for: .quarter) == 5 * 60, "the chart spans what there is, not the full range")
        let line = LookLine(runs: [[(launch, 10), (launch.addingTimeInterval(5 * 60), 20)]], span: history.drawnSpan(for: .quarter),
                            newest: history.newest, ceiling: 100)
        try check(line.runs.first?.first?.x == 0 && line.live?.x == 1, "the line fills the width, never a stub at the right edge")
        let long = span(20 * 60)
        try check(long.since(for: .quarter) == nil && long.drawnSpan(for: .quarter) == 15 * 60, "a full range shows no Since")
        try check(long.since(for: .hour) == launch, "1h after 20 minutes says Since")
    }

    // MARK: Lines

    private static func linesKeepAFixedScaleAndBreakAtGaps() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var record = MachineRecord()
        // A quiet Mac between 2% and 4%, then a 30-minute sleep, then 3% again.
        for step in 0..<30 {
            record.append(MachineSample(at: start.addingTimeInterval(Double(step) * 10), cpu: 2 + Double(step % 3), memoryUsed: nil))
        }
        let woke = start.addingTimeInterval(300 + 1800)
        for step in 0..<6 { record.append(MachineSample(at: woke.addingTimeInterval(Double(step) * 10), cpu: 3, memoryUsed: nil)) }
        let history = LookHistory(record)
        let span = history.drawnSpan(for: .hour)
        let line = LookLine(runs: record.runs(last: span) { $0.cpu }, span: span, newest: history.newest, ceiling: 100)
        try check(line.runs.count == 2, "the sleep is a break between two runs, never a bridge")
        // DS83: the 30 minutes asleep are cut out of the axis; the runs meet at one seam and fill the width.
        try check(line.seams.count == 1 && line.seams.first?.duration == 1800 + 10, "one seam for the sleep: \(line.seams)")
        try check(line.runs.first?.first?.x == 0 && line.live?.x == 1, "the runs fill the width")
        try check(line.runs.first?.last?.x == line.seams.first?.x && line.runs.last?.first?.x == line.seams.first?.x,
                  "the runs meet at the seam: \(line.runs.map { $0.map(\.x) })")
        if let seam = line.seams.first {
            try check(LookLine.offLength(seam) == "Off 30 min" && LookLine.offSpan(seam).contains("–"),
                      "the seam names the time off: \(LookLine.offLength(seam)) \(LookLine.offSpan(seam))")
            try check(line.seam(near: seam.x + 0.001, reach: 0.01) == seam && line.seam(near: 0.5, reach: 0.01) == nil, "hover finds the seam only near it")
        }
        // A 20 s refused read is not time off: a break on the time axis, no seam.
        let read = (0..<45).map { (start.addingTimeInterval(Double($0) * 10), 30.0) }, after = (47..<90).map { (start.addingTimeInterval(Double($0) * 10), 30.0) }
        let refused = LookLine(runs: [read, after], span: 890, newest: after.last?.0, ceiling: 100)
        try check(refused.seams.isEmpty && refused.runs.count == 2, "a short break keeps its width: \(refused.seams)")
        // Two lone samples 20 hours apart: nothing to cut into, so the live end still draws at the right edge.
        let later = start.addingTimeInterval(20 * 3600)
        let lone = LookLine(runs: [[(start, 50)], [(later, 60)]], span: 20 * 3600, newest: later, ceiling: 100)
        try check(lone.live?.x == 1 && lone.seams.isEmpty, "lone samples keep the live dot: \(lone.runs)")
        // A lone sample between two cuts: one seam, not two on the same x.
        let tail = [(start.addingTimeInterval(5000), 40.0), (start.addingTimeInterval(5060), 41)]
        let middle = LookLine(runs: [read, [(start.addingTimeInterval(2000), 40)], tail], span: 5060, newest: tail.last?.0, ceiling: 100)
        try check(middle.seams.count == 1, "cuts on one x are one seam: \(middle.seams)")
        let ys = line.runs.joined().map(\.y)
        try check((ys.max() ?? 1) <= 0.04 && (ys.min() ?? 0) >= 0.02, "2% to 4% draws near the floor on a 0 to 100 scale")
        try check(LookLine.networkCeiling([[(start, 1000), (start, 2000)]]) == 2300, "Network's ceiling is 1.15 × the peak")
        try check(LookLine.networkCeiling([]) == 1, "a still network keeps a ceiling")
        try check(LookLine(runs: [], span: 60, newest: nil, ceiling: 100).isEmpty, "no sample draws nothing, never a zero line")
    }

    private static func diskDrawsStepsOrAFlatLine() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let gigabyte: UInt64 = 1_000_000_000
        let flat = LookLine.disk(DiskRecord(), span: 3600, now: now, current: 53)
        try check(flat.runs.count == 1 && flat.runs[0].allSatisfy { abs($0.y - 0.53) < 0.0001 }, "under two samples: a flat line at the reading")
        try check(LookLine.disk(DiskRecord(), span: 3600, now: now, current: nil).isEmpty, "no reading draws nothing")
        var record = DiskRecord()
        _ = record.append(DiskSample(at: now.addingTimeInterval(-1800), free: 500 * gigabyte, total: 1000 * gigabyte))
        _ = record.append(DiskSample(at: now.addingTimeInterval(-600), free: 400 * gigabyte, total: 1000 * gigabyte))
        let stepped = LookLine.disk(record, span: 3600, now: now, current: 60)
        let ys = stepped.runs.joined().map { ($0.y * 100).rounded() }
        try check(ys == [50, 50, 60, 60], "each sample holds until the next, then the reading: steps, not a slope")
    }

    // MARK: Breakdowns

    private static func cpuBreakdownAddsUpAndNeverGoesNegative() throws {
        // AC-C2: the Mac's total falls below the apps' sum between list reads; the parts are scaled, none is negative, Idle = 100 − total.
        let split = StatsSplit(parts: [(.apps, 30), (.agents, 25)], total: 40, partsTotal: 60, remainder: .macOS)
        let breakdown = try unwrap(LookBreakdown.cpu(split), "a CPU Breakdown")
        try check(breakdown.parts.allSatisfy { $0.value >= 0 }, "no part is negative")
        try check(abs(breakdown.parts.reduce(0) { $0 + $1.value } - 100) < 0.0001, "the parts add up to 100% of the Mac")
        try check(breakdown.parts.last?.name == "Idle" && abs((breakdown.parts.last?.value ?? 0) - 60) < 0.0001, "Idle is 100 − the Mac's CPU")
        try check(breakdown.parts.map(\.name).prefix(3) == ["Apps", "Agents", "macOS"], "category parts in the legend's order, then Idle")
        // The apps read above the list's own total: scaled down, macOS gets nothing, still no negative part.
        let over = StatsSplit(parts: [(.apps, 70), (.agents, 20)], total: 50, partsTotal: 60, remainder: .macOS)
        let squeezed = try unwrap(LookBreakdown.cpu(over), "a squeezed CPU Breakdown")
        try check(squeezed.parts.allSatisfy { $0.value >= 0 } && abs(squeezed.parts.reduce(0) { $0 + $1.value } - 100) < 0.0001,
                  "a spike between reads still adds up to 100 with no negative part")
        try check(squeezed.slot(of: squeezed.parts[0]) == 0 && squeezed.slot(of: squeezed.parts.last!) == nil, "parts take hues in order; Idle is grey")
        try check(LookBreakdown.cpu(nil) == nil, "no list read, no Breakdown")
    }

    private static func memoryBreakdownAddsUpToTheRAM() throws {
        // AC-G8's Memory twin: apps that report more than is used are scaled to it; Free is the rest of the RAM.
        let split = StatsSplit(parts: [(.apps, 14), (.compressed, 2), (.macOS, 3)], total: 14.8, remainder: .macOS)
        let breakdown = try unwrap(LookBreakdown.memory(split, totalGiB: 24), "a Memory Breakdown")
        try check(breakdown.parts.allSatisfy { $0.value >= 0 }, "no part is negative")
        try check(abs(breakdown.parts.reduce(0) { $0 + $1.value } - 24) < 0.0001, "the parts add up to the Mac's RAM")
        try check(breakdown.parts.last?.name == "Free" && abs((breakdown.parts.last?.value ?? 0) - 9.2) < 0.0001, "Free is total − used")
        try check(LookBreakdown.memory(split, totalGiB: 0) == nil, "no total, no Breakdown")
    }

    // MARK: Order

    private static func theOrderHoldsUnderThePointer() throws {
        try check(LookRowOrder.shown(["b", "a", "c"], held: nil) == ["b", "a", "c"], "without a hold the ranking shows")
        try check(LookRowOrder.shown(["b", "a", "c"], held: ["a", "b", "c"]) == ["a", "b", "c"], "a re-sort under the pointer holds")
        try check(LookRowOrder.shown(["b", "d", "a"], held: ["a", "b", "c"]) == ["a", "b", "d"], "a row that left goes, a new one joins below")
    }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw CheckFailure(message: "expected \(what)") }
        return value
    }
}
