import Foundation
import TinyEngine

@MainActor enum ResourceHistoryTests {
    private static let base = Date(timeIntervalSince1970: 1_000)

    static func run() async throws {
        // These checks were written at a 2 s step; the rules are relative to the pace, which `timeRulesKeepTheirMeaningAtEveryPace`
        // checks at the app's own 25 s.
        ResourceSeries.setSampleIntervalForChecks(2)
        defer { ResourceSeries.setSampleIntervalForChecks(ResourceSeries.processPace) }
        try gapsStayNilAndSkipStats()
        try pruneByTimeAndCount()
        try sameTimestampReplaces()
        try runsSplitAtGapsAndSilence()
        try spanUsesTimestamps()
        try changeNeedsSixtySeconds()
        try currentChangeRequiresCurrentMeasurement()
        try incompleteTotalsAreChartGaps()
        try liveSamplesRecordWholeMachine()
        try leavingAppsAreDropped()
        try shareAndGrowth()
        try partialEndpointsAreNotComparable()
        try growthListsApplicationsOnly()
        try latestMeasuredSurvivesTrailingGap()
        try await failedRefreshRecordsNothing()
        try await resumeDiscardsPausedSample()
        try await pauseRestartsHistory()
        try await overviewHealthRequiresCompleteFreshReadings()
        try await preHideRefreshCannotRestoreFreshness()
        try await obsoleteProbesCannotCrossVisibleIntervals()
        try await hiddenRefreshRequestsWaitForResume()
        try bucketsAverageWithoutBridgingBreaks()
        try overviewRanksEveryGroupAndOpensItsScreen()
        try shortRunsAreDrawnRaw()
        try cpuCeilingIgnoresTabAndSearch()
        try statsSeriesAreOptInAndRestartWithTheHistory()
        ResourceSeries.setSampleIntervalForChecks(ResourceSeries.processPace)
        try timeRulesKeepTheirMeaningAtEveryPace()
        print("PASS: 27 history checks (gaps, pruning, replacement, runs, span, change, current change, partial chart gaps, whole machine, dropped apps, share/change, partial change, apps-only change, latest measured, failed refresh, resume after hiding, restart after a pause, Overview coverage, late pre-hide response, 6 s buckets, Overview ranking, short runs, shared CPU ceiling, the stats pages' Agents and compressed series are opt-in, the 5-minute window, gap rule and capacity at the 25 s process pace)")
    }

    private static func at(_ seconds: TimeInterval) -> Date { base.addingTimeInterval(seconds) }

    /// SP96: the history moves with the 25 s process reads, and every rule derived from that pace keeps its meaning: the window holds 5
    /// minutes of samples, a silence is a gap past three reads, and what counts "5 minutes" or the gap follows.
    private static func timeRulesKeepTheirMeaningAtEveryPace() throws {
        for pace in [Int(ResourceSeries.sampleInterval)] {
            let step = TimeInterval(pace)
            try check(ResourceSeries.sampleInterval == 25 && ResourceSeries.gapThreshold == 3 * step, "the process pace is 25 s and the gap three reads")
            try check(ResourceSeries.capacity >= Int(ResourceSeries.window / step) + 1, "\(pace) s: the capacity holds a full window of samples")

            var series = ResourceSeries()
            for tick in 0...Int(7 * 60 / step) { series.append(1, at: at(TimeInterval(tick) * step)) }
            try check(series.span == ResourceSeries.window && series.samples.count == Int(ResourceSeries.window / step) + 1 && series.runs.count == 1,
                      "\(pace) s: 5 minutes of samples, one unbroken run, nothing cut by the count")
            var silent = ResourceSeries()
            silent.append(1, at: at(0))
            silent.append(1, at: at(3 * step))
            silent.append(1, at: at(6 * step + 1))
            try check(silent.runs.map(\.count) == [2, 1], "\(pace) s: three intervals still join, more break")

            try check(AgentIdleTracker.gap == 3 * step && OverCoreStreaks.gap == 3 * step, "\(pace) s: the idle and over-core gaps follow")
            try check(CulpritRecord.capacity >= Int(CulpritRecord.window / step) + CulpritRecord.capacityMargin, "\(pace) s: the culprit record keeps its window")
            var streaks = OverCoreStreaks()
            for tick in 0...Int(5 * 60 / step) {
                streaks.observe([OverCoreStreaks.Reading(subject: .group("busy"), name: "busy", cpu: 150)], at: at(TimeInterval(tick) * step))
            }
            try check(streaks.streaks.map(\.seconds) == [5 * 60], "\(pace) s: five minutes over a core count as 300 s, with no gap in them")
            var culprits = CulpritRecord()
            let one = [Culprit(id: "x", name: "x", cpu: 10)]
            for tick in 0...(Int(CulpritRecord.window / step) + 100) { culprits.record(one, at: at(TimeInterval(tick) * step)) }
            try check(culprits.samples.count == Int(CulpritRecord.window / step) + 1 && culprits.samples.last!.at.timeIntervalSince(culprits.samples.first!.at) == CulpritRecord.window,
                      "\(pace) s: the culprit record spans its whole window")
        }
    }

    private static func gapsStayNilAndSkipStats() throws {
        var series = ResourceSeries()
        series.append(10, at: at(0))
        series.append(nil, at: at(2))
        series.append(.nan, at: at(4))
        series.append(30, at: at(6))
        try check(series.samples.map(\.value) == [10, nil, nil, 30], "gaps stay nil, NaN is a gap")
        try check(series.peak == 30 && series.average == 20 && series.latest == 30, "peak/average skip gaps")
        series.append(nil, at: at(8))
        try check(series.latest == nil, "latest is the newest sample, even a gap")
    }

    private static func pruneByTimeAndCount() throws {
        var series = ResourceSeries()
        for second in stride(from: 0, through: 400, by: ResourceSeries.sampleInterval) { series.append(1, at: at(second)) }
        try check(series.samples.first?.at == at(100) && series.samples.last?.at == at(400), "older than 5 min pruned")
        var dense = ResourceSeries()
        for index in 0..<300 { dense.append(1, at: at(TimeInterval(index) * 0.5)) }
        try check(dense.samples.count == ResourceSeries.capacity && dense.samples.last?.at == at(149.5), "count cap keeps newest")
    }

    private static func sameTimestampReplaces() throws {
        var series = ResourceSeries()
        series.append(1, at: at(10))
        series.append(2, at: at(10))
        series.append(3, at: at(5))
        try check(series.samples == [ResourceSample(at: at(10), value: 3)], "same or older timestamp replaces last")
        series.append(4, at: at(12))
        series.append(5, at: at(-100))
        try check(series.samples == [ResourceSample(at: at(-100), value: 5)], "a clock step back restarts instead of freezing")
        series.append(6, at: at(-48))
        try check(series.samples.map(\.value) == [5, 6], "the restarted series keeps recording")
    }

    private static func runsSplitAtGapsAndSilence() throws {
        var series = ResourceSeries()
        for (second, value) in [(0.0, 1.0), (2, 2), (4, 3)] as [(TimeInterval, Double?)] { series.append(value, at: at(second)) }
        series.append(nil, at: at(6))
        series.append(5, at: at(8))
        series.append(6, at: at(14)) // exactly 6 s: still contiguous
        series.append(7, at: at(21)) // 7 s of silence: breaks
        try check(series.runs.map { $0.compactMap(\.value) } == [[1, 2, 3], [5, 6], [7]], "runs break at nil and over threshold")
    }

    private static func spanUsesTimestamps() throws {
        var series = ResourceSeries()
        series.append(1, at: at(0))
        try check(series.span == nil, "span nil below two samples")
        series.append(1, at: at(3))
        series.append(1, at: at(47))
        try check(series.span == 47, "span from irregular timestamps")
    }

    private static func changeNeedsSixtySeconds() throws {
        var series = ResourceSeries()
        series.append(nil, at: at(0))
        series.append(100, at: at(2))
        series.append(150, at: at(61))
        try check(series.change == .collecting, "change collecting under 60 s")
        series.append(130, at: at(62))
        try check(series.change == .value(ResourceChange(delta: 30, since: at(2), until: at(62), membersThen: 1, membersNow: 1)),
                  "change at 60 s from oldest measured")
        series.append(nil, at: at(64))
        try check(series.change == .partial, "a trailing gap cannot present an old change as current")
    }

    static func currentChangeRequiresCurrentMeasurement() throws {
        let state = AppState()
        state.apply(snapshot(0, [process(1, name: "A", memory: 100, app: true)]))
        state.apply(snapshot(60, [process(1, name: "A", memory: 200, app: true)]))
        state.apply(snapshot(62, [process(1, name: "A", memory: nil, app: true)]))
        try check(state.memoryChange(of: state.groups[0]) == .partial,
                  "an unreadable current sample cannot reuse the last good Change endpoint")
        try check(state.changeLeaders().isEmpty, "Change leaves out an app with no current memory reading")
        state.apply(snapshot(64, [process(1, name: "A", memory: 200, app: true),
                                  process(2, name: "A", memory: nil, app: true)]))
        try check(state.groups[0].memoryBytes == 200 && state.groups[0].memoryIsPartial,
                  "the labelled current partial total remains available outside the chart")
        try check(state.memoryChange(of: state.groups[0]) == .partial && state.changeLeaders().isEmpty,
                  "a current partial total is not a comparable Change endpoint")
        state.apply(snapshot(66, [process(1, name: "A", memory: 220, app: true),
                                  process(2, name: "A", memory: 100, app: true)]))
        guard case .value(let change) = state.memoryChange(of: state.groups[0]) else {
            throw CheckFailure(message: "a fully read current sample restores Change")
        }
        try check(change.delta == 220 && change.until == Date(timeIntervalSince1970: 66)
                  && change.membersThen == 1 && change.membersNow == 2, "restored Change uses the real current total")
        var cold = ResourceSeries()
        cold.append(nil, at: at(0), complete: false)
        cold.append(nil, at: at(60), complete: false)
        try check(cold.change == .collecting, "without any measured baseline Change is still collecting")
    }

    static func incompleteTotalsAreChartGaps() throws {
        let state = AppState()
        func rows(_ cpu: Float, _ memory: UInt64, secondCPU: Float?, secondMemory: UInt64?) -> [FfiProcessInfo] {
            [process(1, name: "A", cpu: cpu, memory: memory, app: true),
             process(2, name: "A", cpu: secondCPU, memory: secondMemory, app: true)]
        }
        state.apply(snapshot(0, rows(10, 100, secondCPU: 20, secondMemory: 200)))
        state.apply(snapshot(2, rows(100, 1_000, secondCPU: nil, secondMemory: nil)))
        state.apply(snapshot(4, rows(20, 200, secondCPU: 20, secondMemory: 200)))
        let group = state.groups[0]
        let cpu = state.cpuSeries(of: group)!, memory = state.memorySeries(of: group)!
        try check(cpu.runs.map { $0.compactMap(\.value) } == [[30], [40]]
                  && memory.runs.map { $0.compactMap(\.value) } == [[300], [400]],
                  "an incomplete app total leaves a gap rather than a connected CPU or RAM dip")
        try check(cpu.bucketedRuns().map { $0.compactMap(\.value) } == [[30], [40]],
                  "smoothing must not reconnect either side of a partial read")
        try check(cpu.peak == 40 && cpu.average == 35 && memory.peak == 400 && memory.average == 350,
                  "Peak and Avg exclude lower bounds from partial totals")
        state.apply(snapshot(6, rows(200, 2_000, secondCPU: nil, secondMemory: nil)))
        let current = state.groups[0], currentCPU = state.cpuSeries(of: current)!
        try check(currentCPU.latest == nil && currentCPU.latestMeasured?.value == 40
                  && currentCPU.latestMeasured?.at == Date(timeIntervalSince1970: 4),
                  "a partial newest sample is a chart gap; the last complete reading retains its own time")
        try check(currentCPU.samples.last?.value == 200 && current.cpuPercent == 200 && current.cpuIsPartial,
                  "partial raw readings and explicitly labelled current totals are preserved")
        var onlyPartial = ResourceSeries()
        onlyPartial.append(10, at: at(0), complete: false)
        onlyPartial.append(20, at: at(2), complete: false)
        try check(onlyPartial.latestMeasured == nil && onlyPartial.peak == nil && onlyPartial.average == nil
                  && onlyPartial.runs.isEmpty, "all-partial history never becomes a complete chart or statistic")
    }

    private static func liveSamplesRecordWholeMachine() throws {
        let state = AppState()
        state.apply(snapshot(12, [process(1, cpu: 5, memory: 100)], cpu: 40, used: 500))
        try check(state.history.cpu.latest == 40 && state.history.memoryUsed.latest == 500, "live records whole machine")
        state.apply(snapshot(14, [process(1, cpu: 5, memory: 100)], cpu: 50, used: 500, warming: true))
        try check(state.history.cpu.samples.last?.value == nil, "warming up is a gap")
    }

    /// The new look's CPU page also records folded `name:` rows (`lookTrackedRows`); these checks are about the per-process series.
    private static func leavingAppsAreDropped() throws {
        let state = AppState()
        func processKeys(_ series: [String: ResourceSeries]) -> [String] { series.keys.filter { $0.hasPrefix("process:") }.sorted() }
        state.apply(snapshot(10, [process(1, name: "A"), process(2, name: "B", cpu: nil, memory: nil)]))
        try check(processKeys(state.history.appCPU).count == 2 && state.history.appCPU["process:2:10"]?.latest == nil, "unmeasured app is a gap")
        state.apply(snapshot(12, [process(1, name: "A")]))
        try check(processKeys(state.history.appCPU) == ["process:1:10"], "left app dropped (cpu)")
        try check(processKeys(state.history.appMemory) == ["process:1:10"], "left app dropped (memory)")
        try check(state.history.appMemory["process:1:10"]?.samples.count == 2, "remaining app keeps history")
    }

    private static func shareAndGrowth() throws {
        let state = AppState()
        let rows: (UInt64, UInt64, UInt64) -> [FfiProcessInfo] = { a, b, c in
            [process(1, name: "A", memory: a, app: true), process(2, name: "B", memory: b, app: true),
             process(3, name: "C", memory: c, app: true)]
        }
        state.apply(snapshot(0, rows(100, 100, 100)))
        try check(state.memoryShare(of: state.groups[0]) == nil, "share nil without total")
        state.apply(snapshot(0, rows(100, 100, 100), total: 150))
        state.apply(snapshot(30, rows(100, 100, 100), total: 150))
        state.apply(snapshot(60, rows(400, 50, 300), total: 150))
        let byName = Dictionary(uniqueKeysWithValues: state.groups.map { ($0.members[0].name, $0) })
        let shares = byName.values.compactMap { state.memoryShare(of: $0) }
        try check(shares.count == 3 && shares.reduce(0, +) > 1, "shares may sum past 100%")
        guard case .value(let change) = state.memoryChange(of: byName["A"]!) else { throw CheckFailure(message: "A has a change") }
        try check(change.delta == 300 && change.membersThen == 1 && change.membersNow == 1, "change at 60 s")
        let leaders = state.changeLeaders()
        try check(leaders.map(\.group.name) == ["A", "C", "B"] && leaders.map(\.change.delta) == [300, 200, -50],
                  "change: rises and falls, largest first")
        try check(state.changeLeaders(limit: 1).map(\.group.name) == ["A"], "change honours limit")
        let young = AppState()
        young.apply(snapshot(0, rows(1, 1, 1), total: 150))
        young.apply(snapshot(30, rows(9, 9, 9), total: 150))
        try check(young.changeLeaders().isEmpty, "no change list under 60 s of history")
    }

    private static func partialEndpointsAreNotComparable() throws {
        let state = AppState()
        // Two members: the second one is unmeasurable at the start and at the end, never in between.
        func rows(_ second: UInt64?, _ a: UInt64 = 100) -> [FfiProcessInfo] {
            [process(1, name: "A", memory: a, app: true), process(2, name: "A", memory: second, app: true)]
        }
        state.apply(snapshot(0, rows(nil)))
        state.apply(snapshot(30, rows(50)))
        state.apply(snapshot(60, rows(50, 400)))
        let id = state.groups[0].id
        try check(state.history.appMemory[id]?.samples.map(\.complete) == [false, true, true], "partial sample flagged")
        try check(state.history.appMemory[id]?.samples.map(\.members) == [2, 2, 2], "member count recorded")
        try check(state.memoryChange(of: state.groups[0]) == .partial, "partial start endpoint -> partial")
        state.apply(snapshot(90, rows(50, 400)))
        state.apply(snapshot(120, rows(nil, 400)))
        try check(state.memoryChange(of: state.groups[0]) == .partial, "partial end endpoint -> partial")
        try check(state.changeLeaders().isEmpty, "partial change is excluded")
        let steady = AppState()
        steady.apply(snapshot(0, [process(1, name: "A", memory: 100, app: true)]))
        steady.apply(snapshot(60, rows(50, 100)))
        guard case .value(let change) = steady.memoryChange(of: steady.groups[0]) else { throw CheckFailure(message: "complete endpoints") }
        try check(change.membersThen == 1 && change.membersNow == 2 && change.delta == 50, "member counts then and now")
        try check(AppState().memoryChange(of: state.groups[0]) == .collecting, "unknown app is collecting")
    }

    private static func growthListsApplicationsOnly() throws {
        let state = AppState()
        let rows: (UInt64, UInt64) -> [FfiProcessInfo] = { app, daemon in
            [process(1, name: "App", memory: app, app: true), process(2, name: "daemon", memory: daemon)]
        }
        state.apply(snapshot(0, rows(100, 100)))
        state.apply(snapshot(60, rows(200, 900)))
        try check(state.groups.count == 2 && state.changeLeaders().map(\.group.name) == ["App"], "background change is not listed")
    }

    private static func latestMeasuredSurvivesTrailingGap() throws {
        var series = ResourceSeries()
        try check(series.latestMeasured == nil, "no samples, no latest measured")
        series.append(nil, at: at(0))
        try check(series.latestMeasured == nil, "only gaps, no latest measured")
        series.append(7, at: at(2))
        series.append(nil, at: at(4))
        try check(series.latest == nil && series.latestMeasured?.value == 7 && series.latestMeasured?.at == at(2),
                  "latest measured skips the trailing gap")
    }

    /// A refresh whose sample fails records the error and nothing else; the next good sample records normally.
    private static func failedRefreshRecordsNothing() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        await engine.next(.success(snapshot(10, [process(1, name: "A", memory: 100, app: true)], cpu: 40, used: 500)))
        state.requestRefresh()
        await state.waitForRefresh()
        let before = state.history
        await engine.next(.failure(FfiError.Io(detail: "The process sampler is unavailable.")))
        state.requestRefresh()
        await state.waitForRefresh()
        try check(state.history == before && state.listError?.contains("The process sampler is unavailable.") == true,
                  "failed refresh leaves history untouched and preserves the reported cause")
        await engine.next(.success(snapshot(12, [process(1, name: "A", memory: 100, app: true)], cpu: 50, used: 600)))
        state.requestRefresh()
        await state.waitForRefresh()
        try check(state.history.cpu.samples.map(\.value) == [40, 50] && state.history.memoryUsed.latest == 600
                  && state.listError == nil, "next successful refresh records normally")
        state.stop()
    }

    /// Showing the window again discards one sample, whose CPU would average the whole hidden pause.
    private static func resumeDiscardsPausedSample() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        await engine.next(.success(snapshot(10, [process(1, name: "A", memory: 100, app: true)], cpu: 40, used: 500)))
        state.requestRefresh()
        await state.waitForRefresh()
        state.visible = false
        try check(!state.snapshotIsCurrent && state.overviewRefreshStatus == "Sampling paused.", "hiding invalidates the visible sample")
        state.visible = true
        try check(!state.snapshotIsCurrent && state.overviewRefreshStatus == "Updating readings…", "resume labels retained data until the new sample")
        await state.waitForRefresh()
        let calls = await engine.listCalls
        try check(calls == 3 && state.listError == nil && state.snapshotIsCurrent, "resume samples twice: one discarded, one applied as current")
        state.stop()
    }

    /// A pause long enough to break the line starts every series again, so no chart shows an old run, a gap and a lone
    /// dot from a moment the window flashed up; a silence while sampling (a slow refresh) stays a gap.
    private static func pauseRestartsHistory() async throws {
        var history = ResourceHistory()
        for second in [0, 2, 4] { history.record(at: at(TimeInterval(second)), cpu: 10, memoryUsed: 5, groups: []) }
        history.record(at: at(34), cpu: 20, memoryUsed: 6, groups: [])
        try check(history.cpu.runs.count == 2, "a silence while sampling stays a gap")
        history.pause()
        history.record(at: at(38), cpu: 30, memoryUsed: 7, groups: [])
        try check(history.cpu.samples.count == 5, "a pause shorter than the gap threshold keeps the line")
        history.pause()
        history.record(at: at(90), cpu: 40, memoryUsed: 8, groups: [])
        try check(history.cpu.samples.map(\.value) == [40] && history.memoryUsed.samples.map(\.value) == [8],
                  "a pause that breaks the line restarts the history")

        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        state.apply(snapshot(10, [process(1, name: "A", memory: 100, app: true)], cpu: 40, used: 500))
        state.apply(snapshot(12, [process(1, name: "A", memory: 100, app: true)], cpu: 45, used: 500))
        state.visible = false
        await engine.next(.success(snapshot(60, [process(1, name: "A", memory: 120, app: true)], cpu: 50, used: 600)))
        state.visible = true
        await state.waitForRefresh()
        try check(state.history.cpu.samples.map(\.at) == [Date(timeIntervalSince1970: 60)]
                  && state.history.appMemory.values.allSatisfy { $0.samples.count == 1 },
                  "showing the window after a long hide restarts whole-machine and app series")
        state.stop()
    }

    private static func overviewHealthRequiresCompleteFreshReadings() async throws {
        let engine = ScriptedProcessEngine()
        let disk = FakeStorageEngine()
        let state = AppState(processEngine: engine, storageEngine: disk)
        let normal = snapshot(10, [process(1)], cpu: 10, used: 50, total: 100, pressure: .normal)
        try check(state.overviewHealth == .checking, "no readings means checking, never Healthy")
        await disk.use(capacity: FfiDiskCapacity(name: "Fixture", mountPoint: "/", totalBytes: 1_000, availableBytes: 500))
        await state.storage.refreshCapacity().value
        state.apply(normal)
        try check(state.overviewHealth == .healthy, "fresh all-normal CPU, RAM and valid disk means Healthy")
        state.apply(snapshot(12, [], cpu: 10, used: 50, total: 100, warming: true, pressure: .normal))
        try check(state.overviewHealth == .incomplete, "warming CPU is not a measured healthy reading")
        state.apply(snapshot(14, [], cpu: 10, used: 50, total: 100))
        try check(state.overviewHealth == .incomplete, "unknown memory pressure is incomplete")
        state.apply(snapshot(16, [], cpu: nil, used: nil, total: nil))
        try check(state.overviewHealth == .incomplete, "successful but missing readings are incomplete")
        state.apply(normal)
        await disk.use(capacity: nil)
        await state.storage.refreshCapacity().value
        try check(state.overviewHealth == .incomplete, "unavailable disk cannot be Healthy")
        state.apply(snapshot(18, [], cpu: 80, used: 50, total: 100, pressure: .normal))
        try check(state.overviewHealth == .attention(count: 1, severity: .warning, incomplete: true),
                  "known CPU warning survives alongside incomplete disk coverage")
        await disk.use(capacity: FfiDiskCapacity(name: "Fixture", mountPoint: "/", totalBytes: 100, availableBytes: 101))
        await state.storage.refreshCapacity().value
        state.apply(normal)
        try check(state.overviewHealth == .incomplete, "invalid disk capacity cannot be Healthy")
        await disk.use(capacity: FfiDiskCapacity(name: "Fixture", mountPoint: "/", totalBytes: 1_000, availableBytes: 500))
        await state.storage.refreshCapacity().value
        state.recordListError(CocoaError(.fileReadNoPermission))
        try check(state.overviewHealth == .incomplete, "last-known all-normal readings are not Healthy after failure")
        await engine.next(.success(normal))
        state.requestRefresh()
        await state.waitForRefresh()
        try check(state.overviewHealth == .healthy, "a successful retry restores complete coverage")
        state.requestRefresh()
        try check(state.overviewHealth == .healthy, "an in-flight refresh may retain a still-valid snapshot")
        await state.waitForRefresh()
        state.stop()
    }

    private static func preHideRefreshCannotRestoreFreshness() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        state.apply(snapshot(5, [process(1)], cpu: 10))
        await engine.next(.success(snapshot(10, [process(2)], cpu: 20)))
        await engine.hold(call: 1)
        state.requestRefresh()
        await engine.waitForCall(1)
        state.visible = false
        state.visible = true
        await engine.next(.success(snapshot(20, [process(3)], cpu: 30)))
        await engine.hold(call: 2)
        await engine.release(call: 1)
        await engine.waitForCall(2)
        try check(state.sampledAt == Date(timeIntervalSince1970: 5) && !state.snapshotIsCurrent,
                  "the late pre-hide read cannot replace retained data or clear the updating state")
        await engine.release(call: 2)
        await state.waitForRefresh()
        try check(state.sampledAt == Date(timeIntervalSince1970: 20) && state.snapshotIsCurrent,
                  "the new visible interval becomes current only after its own warm-up and successful sample")
        state.stop()
    }

    /// The chart line is drawn from 6 s means; a break between runs must survive, even inside one bucket.
    private static func bucketsAverageWithoutBridgingBreaks() throws {
        var series = ResourceSeries()
        for (second, value) in [(0.0, 10.0), (2, 20), (4, 30), (6, 40), (8, 50)] { series.append(value, at: at(second)) }
        let buckets = series.bucketedRuns(width: 6)
        try check(buckets.count == 1 && buckets[0].map(\.value) == [10, 30, 50], "one run, three buckets (10 | 20 30 40 | 50)")
        try check(buckets[0].map(\.at) == [at(0), at(4), at(8)], "bucket time is the mean sample time, and the run keeps its ends")
        var short = ResourceSeries()
        for (second, value) in [(0.0, 10.0), (2, 20), (4, 30), (6, 40)] { short.append(value, at: at(second)) }
        try check(short.bucketedRuns(width: 6)[0].map(\.at) == [at(0), at(6)] && short.bucketedRuns(width: 6)[0].map(\.value) == [10, 30],
                  "first and last buckets are pinned to the first and newest sample")
        try check(series.bucketedRuns(width: 0) == series.runs, "no width, no smoothing")
        var broken = ResourceSeries()
        broken.append(10, at: at(2))
        broken.append(nil, at: at(4))
        broken.append(40, at: at(6)) // same 1002...1008 bucket as the first sample, across a gap
        let split = broken.bucketedRuns(width: 6)
        try check(split.map { $0.map(\.value) } == [[10], [40]], "a gap inside one bucket keeps two runs")
        var silent = ResourceSeries()
        silent.append(10, at: at(2))
        silent.append(20, at: at(9)) // 7 s of silence breaks the run
        try check(silent.bucketedRuns(width: 6).count == 2, "silence over the threshold keeps two runs")
        try check(ResourceSeries().bucketedRuns().isEmpty, "empty series, no buckets")
    }

    private static func overviewRanksEveryGroupAndOpensItsScreen() throws {
        // A background row's popover selects its process, which asks for a refresh: never the real sampler here.
        let state = AppState(processEngine: ScriptedProcessEngine())
        state.apply(snapshot(0, [process(1, name: "A", cpu: 5, memory: 900, app: true), process(2, name: "B", cpu: 90, memory: 100, app: true),
                                 process(3, name: "C", cpu: nil, memory: nil, app: true), process(4, name: "daemon", cpu: 99, memory: 500)]))
        try check(state.overviewGroups.map(\.name) == ["daemon", "B", "A", "C"], "Overview ranks apps and background together by CPU, unread last")
        state.sort = .name
        try check(state.overviewSort == .cpu, "a name sort ranks Overview by CPU")
        state.sort = .memory
        try check(state.overviewGroups.map(\.name) == ["A", "daemon", "B", "C"], "by memory, unread last")
        state.query = "zzz"
        state.openFromOverview(state.overviewGroups[1])
        try check(state.screen == .memory && state.listTab == .background && state.query.isEmpty, "a memory-ranked row opens RAM on its tab, search cleared")
        try check(state.inspectorOpen && state.selectedGroup?.name == "daemon", "its popover is open")
        state.screen = .overview
        state.sort = .cpu
        state.openFromOverview(state.overviewGroups[1])
        try check(state.screen == .cpu && state.listTab == .apps && state.selectedGroup?.name == "B", "a CPU-ranked app opens CPU on Apps")
    }

    private static func obsoleteProbesCannotCrossVisibleIntervals() async throws {
        for detailProbe in [false, true] {
            for fails in [false, true] {
                let engine = ScriptedProcessEngine()
                let row = process(10)
                let state = AppState(processEngine: engine)
                state.apply(snapshot(5, [row], cpu: 10))
                await engine.next(.success(snapshot(10, [row], cpu: 20)))
                await engine.delayProbe(detail: detailProbe, fails: fails, process: row)
                if detailProbe { state.select(row.identity) } else { state.requestRefresh(includingPorts: true) }
                await engine.waitForProbe()
                await engine.hold(call: 2)
                state.visible = false
                state.visible = true
                await engine.releaseProbe()
                await engine.waitForCall(2)
                try check(state.detail == nil && state.detailError == nil && state.detailSampledAt == nil,
                          "obsolete detail success/error cannot install readings or timestamp in the resumed interval")
                try check(state.listeners == nil && state.listenersError == nil,
                          "obsolete listener success/error cannot install a tile result in the resumed interval")
                if detailProbe {
                    let probes = await engine.listenerCalls
                    try check(probes == 0, "an obsolete detail chain cannot start a port probe")
                }
                await engine.release(call: 2)
                await state.waitForRefresh()
                state.stop()
            }
        }
    }

    private static func hiddenRefreshRequestsWaitForResume() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        await engine.next(.success(snapshot(10, [process(1)], cpu: 20)))
        await engine.hold(call: 1)
        state.requestRefresh()
        await engine.waitForCall(1)
        state.requestRefresh(includingPorts: true)
        state.visible = false
        await engine.release(call: 1)
        await state.waitForRefresh()
        // This is the production callback used when Quit/Clean finishes while hidden.
        state.actions.onFinish()
        await state.waitForRefresh()
        let hiddenCalls = await engine.listCalls
        try check(hiddenCalls == 1 && state.sampledAt == nil && !state.refreshing,
                  "hidden pending and action-finish requests do not sample or install old data")
        state.visible = true
        await state.waitForRefresh()
        let resumedCalls = await engine.listCalls
        try check(resumedCalls == 3 && state.snapshotIsCurrent,
                  "resume consumes the queued request with one discarded warm-up and one current sample")
        state.stop()
    }

    /// A run that fills fewer than two 6 s buckets must stay visible, with its newest sample at its true time.
    private static func shortRunsAreDrawnRaw() throws {
        var series = ResourceSeries()
        for (second, value) in [(0.0, 10.0), (1, 20), (1.8, 30)] { series.append(value, at: at(second)) }
        try check(series.bucketedRuns(width: 6) == [series.runs[0]] && series.bucketedRuns(width: 6)[0].map(\.value) == [10, 20, 30],
                  "three samples in one bucket are drawn raw, not collapsed to one mean")
        series.append(nil, at: at(3))
        series.append(50, at: at(5.5))
        let runs = series.bucketedRuns(width: 6)
        try check(runs.count == 2 && runs[1].map(\.at) == [at(5.5)] && runs[1][0].value == 50, "a lone newest sample keeps its own time")
        var long = ResourceSeries()
        for index in 0..<10 { long.append(Double(index), at: at(TimeInterval(index) * 2)) }
        try check(long.bucketedRuns(width: 6)[0].count == 4 && long.bucketedRuns(width: 6)[0].last?.at == at(18),
                  "a run over two buckets is still smoothed, and reaches its newest sample")
    }

    /// Overview and the lists share one CPU scale from current values; a tab, a search or a past peak must not rescale it.
    private static func cpuCeilingIgnoresTabAndSearch() throws {
        let state = AppState()
        state.apply(snapshot(0, [process(1, name: "Hot", cpu: 250, app: true), process(2, name: "Cool", cpu: 5, app: true),
                                 process(3, name: "daemon", cpu: 160)]))
        state.apply(snapshot(2, [process(1, name: "Hot", cpu: 20, app: true), process(2, name: "Cool", cpu: 5, app: true),
                                 process(3, name: "daemon", cpu: 120)]))
        state.screen = .cpu
        try check(state.cpuBarCeiling == 120, "current values only: the past peak (250) does not count")
        state.query = "Cool"
        try check(state.cpuBarCeiling == 120, "a search does not rescale")
        state.listTab = .background
        try check(state.cpuBarCeiling == 120, "a tab does not rescale")
        let quiet = AppState()
        quiet.apply(snapshot(0, [process(1, name: "A", cpu: 3, app: true)]))
        try check(quiet.cpuBarCeiling == 100, "never below one core")
    }

    /// DA10: the folded Agents group and compressed memory are extra series that exist only when a caller passes them.
    private static func statsSeriesAreOptInAndRestartWithTheHistory() throws {
        let agents = AppGroup(id: "agents", name: "Agents · 2", bundlePath: nil,
                              members: [process(1, name: "claude", cpu: 30, memory: 100), process(2, name: "node", cpu: 20, memory: 50)])
        var history = ResourceHistory()
        history.record(at: at(0), cpu: 1, memoryUsed: 1, groups: [], extras: StatsSeriesInput(agents: agents, compressed: 900, recordsCompressed: true))
        history.record(at: at(2), cpu: 1, memoryUsed: 1, groups: [], extras: StatsSeriesInput(agents: agents, compressed: nil, recordsCompressed: true))
        try check(history.memoryCompressed.samples.map(\.value) == [900, nil], "compressed memory is a series with an unreadable sample as a gap")
        try check(history.appCPU["agents"]?.latest == 50 && history.appMemory["agents"]?.latest == 150, "the folded group sums its members")
        history.record(at: at(4), cpu: 1, memoryUsed: 1, groups: [], extras: StatsSeriesInput(agents: nil, compressed: 5, recordsCompressed: false))
        try check(history.memoryCompressed.samples.count == 2 && history.appCPU.isEmpty, "no compressed flag, no sample; no session, no Agents series")
        history.record(at: at(6), cpu: 1, memoryUsed: 1, groups: [])
        try check(history.memoryCompressed.samples.count == 2, "a record without extras adds nothing")
        history.pause()
        history.record(at: at(600), cpu: 1, memoryUsed: 1, groups: [], extras: StatsSeriesInput(agents: agents, compressed: 7, recordsCompressed: true))
        try check(history.memoryCompressed.samples.count == 1 && history.appCPU["agents"]?.samples.count == 1,
                  "a pause restarts the new series with the others")
    }

    static func process(_ pid: UInt32, name: String = "sample", cpu: Float? = 10,
                                memory: UInt64? = 1024, app: Bool = false) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "alice", isCurrentUser: true, parentPid: nil, startTime: 10,
                       cpuPercent: cpu, cpuMeasured: cpu != nil, memoryBytes: memory,
                       executablePath: app ? "/Applications/\(name).app/Contents/MacOS/\(name)" : nil, refusal: nil)
    }

    static func snapshot(_ sampledAt: UInt64, _ rows: [FfiProcessInfo], cpu: Float? = nil, used: UInt64? = nil,
                                 total: UInt64? = nil, warming: Bool = false, pressure: FfiMemoryPressure? = nil) -> FfiProcessSnapshot {
        FfiProcessSnapshot(processes: rows, sampledAt: sampledAt, cpuMeasured: true,
                           systemUsage: FfiSystemUsage(cpuPercent: cpu, cpuWarmingUp: warming, memoryUsedBytes: used,
                                                       memoryTotalBytes: total, memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil,
                                                       logicalCores: nil, loadAverage: nil,
                                                       swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: pressure))
    }
}

/// Answers each `list()` with the result set last and counts the calls; detail and port probes always fail.
actor ScriptedProcessEngine: ProcessEngine {
    private var result: Result<FfiProcessSnapshot, any Error> = .failure(CancellationError())
    func next(_ result: Result<FfiProcessSnapshot, any Error>) { self.result = result }
    private var totalsReading: FfiSystemUsage?
    private(set) var totalsCalls = 0
    func nextTotals(_ usage: FfiSystemUsage?) { totalsReading = usage }
    private var totalsHeld = false
    private var totalsGate: CheckedContinuation<Void, Never>?
    private var totalsStarted: CheckedContinuation<Void, Never>?
    /// The next totals read answers only after `releaseTotals()`, with the reading set when it began.
    func holdTotals() { totalsHeld = true }
    func releaseTotals() { totalsHeld = false; totalsGate?.resume(); totalsGate = nil }
    func waitForTotalsCall(_ call: Int) async {
        guard totalsCalls < call else { return }
        await withCheckedContinuation { totalsStarted = $0 }
    }
    func totals() async -> FfiSystemUsage? {
        totalsCalls += 1
        let reading = totalsReading
        totalsStarted?.resume(); totalsStarted = nil
        if totalsHeld { await withCheckedContinuation { totalsGate = $0 } }
        return reading
    }
    private var pidReadings: [FfiProcessInfo] = []
    /// The PIDs each `listFor` was asked for, in order.
    private(set) var listForCalls: [[UInt32]] = []
    func nextPIDReadings(_ rows: [FfiProcessInfo]) { pidReadings = rows }
    func listFor(_ pids: [UInt32]) async -> [FfiProcessInfo] { listForCalls.append(pids); return pidReadings.filter { pids.contains($0.pid) } }
    private(set) var listCalls = 0
    private var heldCalls: Set<Int> = []
    private var holds: [Int: CheckedContinuation<Void, Never>] = [:]
    private var starts: [Int: CheckedContinuation<Void, Never>] = [:]
    func hold(call: Int) { heldCalls.insert(call) }
    func release(call: Int) { heldCalls.remove(call); holds.removeValue(forKey: call)?.resume() }
    func waitForCall(_ call: Int) async {
        guard listCalls < call else { return }
        await withCheckedContinuation { starts[call] = $0 }
    }
    func list() async throws -> FfiProcessSnapshot {
        listCalls += 1
        let call = listCalls, captured = result
        starts.removeValue(forKey: call)?.resume()
        if heldCalls.contains(call) { await withCheckedContinuation { holds[call] = $0 } }
        return try captured.get()
    }
    private var probe: (detail: Bool, fails: Bool, process: FfiProcessInfo)?
    private var probeStarted = false
    private var probeStart: CheckedContinuation<Void, Never>?
    private var probeHold: CheckedContinuation<Void, Never>?
    private(set) var listenerCalls = 0
    private(set) var detailCalls = 0
    private(set) var folderCalls: [[UInt32]] = []
    private var folders: [UInt32: String] = [:]
    func setFolders(_ folders: [UInt32: String]) { self.folders = folders }
    func workingDirectories(_ pids: [UInt32]) async -> [UInt32: String] {
        folderCalls.append(pids)
        return folders.filter { pids.contains($0.key) }
    }
    func delayProbe(detail: Bool, fails: Bool, process: FfiProcessInfo) {
        probe = (detail, fails, process)
    }
    func waitForProbe() async {
        if !probeStarted { await withCheckedContinuation { probeStart = $0 } }
    }
    func releaseProbe() { probeHold?.resume(); probeHold = nil }
    private func delayed(detail: Bool) async throws -> FfiProcessInfo {
        guard let configured = probe, configured.detail == detail else { throw CocoaError(.featureUnsupported) }
        probe = nil
        probeStarted = true
        probeStart?.resume(); probeStart = nil
        await withCheckedContinuation { probeHold = $0 }
        if configured.fails { throw CocoaError(.fileReadNoPermission) }
        return configured.process
    }
    func detail(_ identity: ProcessIdentity) async throws -> FfiProcessDetail {
        detailCalls += 1
        let row = try await delayed(detail: true)
        return FfiProcessDetail(process: row, parent: .none, children: [], ports: [], portsError: nil)
    }
    func listeners() async throws -> FfiListeners {
        listenerCalls += 1
        _ = try await delayed(detail: false)
        return FfiListeners(listeners: [], visibilityCaveat: "Fixture", sampledAt: 10)
    }
}
