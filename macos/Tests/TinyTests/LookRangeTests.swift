import Foundation

/// The range rule of Overview, Memory and CPU (NL-F02, NL-F03; DS68; AC-G3) once the 24 h
/// file holds an earlier run, and the 24 h record under a clock set back. The history is built from values; nothing is read from disk.
@MainActor enum LookRangeTests {
    static func run() async throws {
        try aRelaunchAfterADayOffFillsTheWidth()
        try aShortQuitInsideTheWindowIsAGap()
        try theThreeCasesOfACG3()
        try theDayRecordRestartsWhenTheClockGoesBack()
        try aRelaunchUnderThreeMinutesJoinsEveryLine()
        try overviewsLinesShareOneTimeAxis()
        try aFullWindowStartsAtItsLeftEdge()
        try aRelaunchDrawsTheEarlierRunAtItsOwnPace()
        try aLongRangeIsOnePace()
        print("PASS: 9 range checks (relaunch after 20 h fills 1h with Since, short Quit inside 1h is a gap, AC-G3 at 5 min, 58 min and across a Quit, day record under a clock set back, a 30 s relaunch joins every line, Overview's lines share one time axis, a full window starts at its left edge, the earlier run at 10 s after a relaunch, 6h a point a minute)")
    }

    private static let start = Date(timeIntervalSince1970: 1_763_000_000)
    private static let minute: TimeInterval = 60

    private static func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    /// 10 s samples from `from` to `to` seconds after `start`.
    private static func machine(_ from: TimeInterval, _ to: TimeInterval) -> MachineRecord {
        var record = MachineRecord()
        for second in stride(from: from, through: to, by: MachineRecord.sampleInterval) {
            record.append(MachineSample(at: at(second), cpu: 20, memoryUsed: 8 << 30))
        }
        return record
    }

    /// One sample a minute from `from` to `to` seconds after `start`, as an earlier run left them on disk.
    private static func minutes(_ from: TimeInterval, _ to: TimeInterval, into day: LookDayRecord = LookDayRecord()) -> LookDayRecord {
        var day = day
        for second in stride(from: from, through: to, by: LookDayRecord.sampleInterval) {
            day.append(LookDaySample(at: at(second), cpu: 20, memoryUsed: 1, networkReceived: 1))
        }
        return day
    }

    /// 10 s samples as a run really leaves them: its first has memory but no CPU and no network, which are still warming up.
    private static func launched(_ from: TimeInterval, _ to: TimeInterval) -> MachineRecord {
        var record = MachineRecord()
        for second in stride(from: from, through: to, by: MachineRecord.sampleInterval) {
            let warm = second > from
            record.append(MachineSample(at: at(second), cpu: warm ? 20 : nil, memoryUsed: 8 << 30, networkReceived: warm ? 1000 : nil,
                                        networkSent: warm ? 500 : nil))
        }
        return record
    }

    private static func line(_ history: LookHistory, _ range: LookRange) -> LookLine {
        let span = history.drawnSpan(for: range)
        return LookLine(runs: history.runs(last: span, of: .cpu), span: span, newest: history.newest, ceiling: 100)
    }

    /// Ran yesterday for two hours, relaunched 20 hours later, running 5 minutes: every step is open (the history reaches back 22 hours),
    /// and `1h` draws the 5 minutes across the width with `Since` the relaunch, never a stub at the right edge.
    private static func aRelaunchAfterADayOffFillsTheWidth() throws {
        let relaunch = 22 * 3600.0
        let history = LookHistory(machine(relaunch, relaunch + 5 * minute), day: minutes(0, 2 * 3600))
        try check(LookRange.allCases.allSatisfy { $0.isOpen(covered: history.covered) }, "the history reaches back 22 hours: every step is open")
        try check(history.since(for: .hour) == at(relaunch), "1h: Since the relaunch, \(String(describing: history.since(for: .hour)))")
        try check(abs(history.drawnSpan(for: .hour) - 5 * minute) < 1, "1h spans the 5 minutes inside its window: \(history.drawnSpan(for: .hour))")
        let drawn = line(history, .hour)
        try check(drawn.runs.count == 1 && drawn.runs.first?.first?.x == 0 && drawn.live?.x == 1, "the line fills the width")
        try check(history.since(for: .day) == at(0) && line(history, .day).runs.count == 2, "24h starts at yesterday's run, a gap for the 20 hours off")
        // DS83: the 20 hours off are cut out of 24h's axis, so the two hours and the 5 minutes share the width at one seam.
        let day = line(history, .day)
        try check(day.seams.count == 1 && day.runs.first?.first?.x == 0 && day.live?.x == 1, "24h fills the width with one seam: \(day.seams)")
        try check((day.seams.first?.x ?? 0) > 0.9, "the two hours take most of the width, not 9% of it: \(day.seams)")
    }

    /// Ran from three hours ago, quit, relaunched 10 minutes later: `1h`'s window is full of samples, so it draws the whole hour from its
    /// left edge, with no `Since` and a gap for the 10 minutes; a run that began inside the window starts the line there.
    private static func aShortQuitInsideTheWindowIsAGap() throws {
        let quit = 3 * 3600.0, relaunch = quit + 10 * minute
        let full = LookHistory(machine(relaunch, relaunch + 5 * minute), day: minutes(0, quit))
        try check(full.since(for: .hour) == nil && full.drawnSpan(for: .hour) == LookRange.hour.span, "a full window: no Since, the whole hour")
        let drawn = line(full, .hour)
        try check(drawn.runs.count == 2, "the 10 minutes off is a gap: \(drawn.runs.count) runs")
        try check((drawn.runs.first?.first?.x ?? 1) < 0.02, "the line starts at the old samples, at the left edge")
        let partly = LookHistory(machine(30 * minute, 35 * minute), day: minutes(0, 20 * minute))
        try check(partly.since(for: .hour) == at(0) && abs(partly.drawnSpan(for: .hour) - 35 * minute) < 1,
                  "a run that began inside the window: Since its first sample, the line from there")
        try check(line(partly, .hour).runs.count == 2 && line(partly, .hour).runs.first?.first?.x == 0, "drawn across the width, with its gap")
    }

    /// AC-G3: after 5 minutes `1h`, `6h` and `24h` are dimmed, the line fills its width and `Since` is the launch; after 58 minutes `1h`
    /// is open; after a Quit and relaunch the earlier history is drawn with a gap.
    private static func theThreeCasesOfACG3() throws {
        let five = LookHistory(machine(0, 5 * minute))
        try check([LookRange.hour, .sixHours, .day].allSatisfy { !$0.isOpen(covered: five.covered) }, "after 5 minutes only 15m is open")
        try check(five.since(for: .quarter) == at(0) && line(five, .quarter).runs.first?.first?.x == 0 && line(five, .quarter).live?.x == 1,
                  "the line fills its width, Since the launch")
        try check(five.since(for: .sixHours) == at(0), "a closed pick draws the open step under it, with its Since")
        let fiftyEight = LookHistory(machine(0, 58 * minute))
        try check(LookRange.hour.isOpen(covered: fiftyEight.covered) && !LookRange.sixHours.isOpen(covered: fiftyEight.covered), "after 58 minutes 1h, not 6h")
        try check(fiftyEight.since(for: .hour) == at(0), "1h after 58 minutes: Since the launch, 2 minutes short of the hour")
        let relaunched = LookHistory(machine(40 * minute, 45 * minute), day: minutes(0, 20 * minute))
        try check(line(relaunched, .hour).runs.count == 2 && relaunched.since(for: .hour) == at(0),
                  "after a Quit and relaunch the earlier history is drawn, with a gap for the time off")
    }

    /// The clock is set back two hours: the record restarts there at the next minute, as its comment says, instead of waiting two hours.
    private static func theDayRecordRestartsWhenTheClockGoesBack() throws {
        var day = LookDayRecord()
        try check(day.roll(machine(0, 120), now: at(60)) && day.roll(machine(0, 120), now: at(120)), "two minutes kept")
        let back = -2 * 3600.0
        try check(day.roll(machine(back - 60, back), now: at(back)), "the first minute after the clock went back is kept")
        try check(day.samples.map(\.at) == [at(back)], "the record restarted there: \(day.samples.map { $0.at.timeIntervalSince(start) })")
        try check(!day.roll(machine(back - 60, back + 30), now: at(back + 30)), "then a minute at a time, as before")
        try check(day.roll(machine(back - 60, back + 60), now: at(back + 60)) && day.samples.count == 2, "a minute later, the next one")
        try check(!day.roll(machine(back, back + 60), now: at(back + 30)), "a clock set back by less than a minute waits for it, as before")
    }

    /// The owner's capture of 2026-11-24: ran, quit for half a minute to rebuild, running 6 minutes. CPU and Network broke at the
    /// relaunch and Memory did not, because a launch's first sample has memory only.
    private static func aRelaunchUnderThreeMinutesJoinsEveryLine() throws {
        let quit = 20 * minute, relaunch = quit + 30
        let history = LookHistory(launched(relaunch, relaunch + 6 * minute), day: minutes(0, quit))
        for measure in [LookHistory.Measure.cpu, .memoryUsed, .download] {
            let runs = history.runs(last: LookRange.quarter.span, of: measure)
            try check(runs.count == 1, "\(measure) is one line across a 30 s relaunch: \(runs.count) runs")
        }
    }

    /// The same capture: the minutes on disk held no upload, so the upload line spanned this run only and was drawn across the whole
    /// width, on another time scale than the download line it sits on.
    private static func overviewsLinesShareOneTimeAxis() throws {
        // Off for half a minute (joined), and for ten (cut out of the axis at a seam, DS83).
        for off in [30, 10 * minute] {
            let quit = 20 * minute, relaunch = quit + off, now = relaunch + 6 * minute
            var inputs = OverviewBoardInputs(usage: OverviewBoardFixtureValues.usage(cpu: 20, cores: 12), now: at(now))
            inputs.record = launched(relaunch, now)
            let model = LookOverviewModel(inputs, day: minutes(0, quit), range: .quarter, sessions: [], working: [])
            let moment = at(relaunch + 3 * minute)
            let lines = [model.cpu.line, model.memory.line, model.network.downLane, model.network.upLane]
            let places = lines.map { line in line.runs.joined().first { $0.at == moment }?.x }
            try check(places.allSatisfy { $0 != nil && $0 == places[0] }, "off \(Int(off)) s: one moment sits at one x in every lane: \(places)")
            try check(lines.allSatisfy { $0.seams == lines[0].seams }, "off \(Int(off)) s: every lane cuts the same time off")
        }
    }

    /// The window's left edge falls between two minutes on disk: the line starts at the edge, not up to a minute inside it.
    private static func aFullWindowStartsAtItsLeftEdge() throws {
        // Minutes at 20 s past, the newest sample on the minute: the first minute inside 15m's window is 20 s after its start.
        let history = LookHistory(launched(40 * minute, 45 * minute), day: minutes(20, 39 * minute + 20))
        try check(history.since(for: .quarter) == nil, "the window is full: no Since")
        let first = line(history, .quarter).runs.first?.first
        try check(first?.x == 0, "the line starts at the left edge: \(String(describing: first?.x))")
    }

    /// The day record as a run leaves it: a minute rolled at every minute of `record`, from its first to `until`.
    private static func kept(_ record: MachineRecord, from: TimeInterval, until: TimeInterval) -> LookDayRecord {
        var day = LookDayRecord()
        for second in stride(from: from + minute, through: until, by: minute) { day.roll(record, now: at(second)) }
        return day
    }

    /// The other half of the capture of 2026-11-24: the earlier run was drawn from its one-minute means, a smooth line beside this
    /// run's 10 s samples. The day record keeps the last hour at 10 s, so both sides of a relaunch are drawn at one pace.
    private static func aRelaunchDrawsTheEarlierRunAtItsOwnPace() throws {
        let quit = 20 * minute, relaunch = quit + 30
        let day = kept(launched(0, quit), from: 0, until: quit)
        try check(day.samples.count == 20 && day.recent.count == Int(quit / MachineRecord.sampleInterval),
                  "20 minutes and their 10 s samples, the warm-up sample left out: \(day.samples.count), \(day.recent.count)")
        let history = LookHistory(launched(relaunch, relaunch + 6 * minute), day: day)
        let runs = history.runs(last: LookRange.quarter.span, of: .cpu)
        try check(runs.count == 1, "one line across the relaunch: \(runs.count) runs")
        let times = runs.joined().map(\.at)
        let wide = zip(times, times.dropFirst()).map { $1.timeIntervalSince($0) }.filter { $0 > MachineRecord.sampleInterval }
        try check(wide == [40], "10 s apart on both sides; only the time off and the warm-up sample are wider: \(wide)")
        let reloaded = LookDayRecord(samples: day.samples, recent: day.recent).kept(at: at(relaunch))
        try check(reloaded == day, "the record a relaunch reads back is the one the run kept")
        try check(day.kept(at: at(quit + 2 * 3600)).recent.isEmpty, "two hours later the 10 s samples are past their hour and dropped")
    }

    /// `6h` and `24h` draw the minutes from edge to edge: the 10 s record beside an earlier run's minutes was two paces in one chart,
    /// and 2,160 points in a lane 600 pt wide.
    private static func aLongRangeIsOnePace() throws {
        let run = launched(0, 2 * 3600)
        let history = LookHistory(run, day: kept(run, from: 0, until: 2 * 3600))
        let long = history.runs(last: LookRange.sixHours.span, of: .cpu)
        try check(long.count == 1 && (long.first?.count ?? 0) <= 2 * 60 + 1, "6h draws a point a minute and the live end: \(long.first?.count ?? 0)")
        try check(long.first?.last?.at == at(2 * 3600), "its live end is the newest sample")
        let short = history.runs(last: LookRange.quarter.span, of: .cpu)
        try check((short.first?.count ?? 0) >= 90, "15m keeps the 10 s samples: \(short.first?.count ?? 0)")
        let bare = LookHistory(run).runs(last: LookRange.sixHours.span, of: .cpu)
        try check((bare.first?.count ?? 0) >= 700, "without a day record the 10 s record draws every range: \(bare.first?.count ?? 0)")
    }
}
