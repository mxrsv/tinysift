import Foundation
import TinyEngine

/// The culprits per sample and the stats pages' extra series (DA1, DA10, CP5, AC-S11).
@MainActor enum CulpritRecordTests {
    private static let base = Date(timeIntervalSince1970: 1_000_000)

    static func run() async throws {
        try topFiveByCPUInOrder()
        try pruningKeepsTheMachineWindow()
        try extraReadsDoNotCutTheHour()
        try aHiddenStretchHasNoEntries()
        try theWindowRecordsCulpritsAndTheFoldedAgentsGroup()
        try theWindowedSampleRecordsOnlyWhileVisible()
        try withEveryRegionOffNothingNewIsKept()
        try eachStoreFollowsItsOwnRegion()
        try await anEditorsSeriesLeavesOutItsSessions()
        print("PASS: 9 culprit and extra series checks (top 5 order, pruning, extra reads keep the hour, hidden stretch, folded Agents group, visible only, release keeps nothing, per-region stores, an editor's series without its sessions)")
    }

    private static func at(_ seconds: TimeInterval) -> Date { base.addingTimeInterval(seconds) }

    private static func row(_ pid: UInt32, _ name: String, parent: UInt32? = nil, cpu: Float? = 1, memory: UInt64? = 1_000,
                            app: Bool = false) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: nil, isCurrentUser: true, parentPid: parent, startTime: 10, cpuPercent: cpu,
                       cpuMeasured: cpu != nil, memoryBytes: memory,
                       executablePath: app ? "/Applications/\(name).app/Contents/MacOS/\(name)" : nil, refusal: nil)
    }

    private static func group(_ name: String, cpu: Float?) -> AppGroup {
        AppGroup(id: "g:\(name)", name: name, bundlePath: nil, members: [row(1, name, cpu: cpu)])
    }

    private static func snapshot(_ seconds: UInt64, _ rows: [FfiProcessInfo], compressed: UInt64? = 777) -> FfiProcessSnapshot {
        FfiProcessSnapshot(processes: rows, sampledAt: 1_000 + seconds, cpuMeasured: true,
                           systemUsage: FfiSystemUsage(cpuPercent: 40, cpuWarmingUp: false, memoryUsedBytes: 5_000, memoryTotalBytes: 9_000,
                                                       memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: compressed,
                                                       cpuCores: [], cpuBrand: nil, logicalCores: nil, loadAverage: nil,
                                                       swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: nil))
    }

    /// A Safari app, an idle background process, and a Claude Code session of two processes (20 and its child 21).
    private static func rows(sessionCPU: Float = 50) -> [FfiProcessInfo] {
        [row(40, "Safari", cpu: 30, app: true), row(10, "zsh", cpu: 1), row(20, "claude", parent: 10, cpu: sessionCPU),
         row(21, "node", parent: 20, cpu: 20)]
    }

    private static func topFiveByCPUInOrder() throws {
        let groups = [group("a", cpu: 5), group("b", cpu: 90), group("c", cpu: nil), group("d", cpu: 0), group("e", cpu: 40),
                      group("f", cpu: 40), group("g", cpu: 12), group("h", cpu: 7), group("i", cpu: 1)]
        let ranked = CulpritRecord.ranked(groups)
        try check(ranked.map(\.name) == ["b", "e", "f", "g", "h"], "five groups, highest CPU first, ties by id")
        try check(ranked.map(\.cpu) == [90, 40, 40, 12, 7], "each keeps its CPU")
        try check(CulpritRecord.ranked([group("idle", cpu: 0), group("none", cpu: nil)]).isEmpty, "no reading and no CPU name nobody")
        var record = CulpritRecord()
        record.record(ranked, at: at(0))
        try check(record.culprits(at: at(0))?.map(\.name) == ["b", "e", "f", "g", "h"], "the sample returns its five")
        try check(record.culprits(at: at(0), limit: 3)?.map(\.name) == ["b", "e", "f"], "a hover asks for the top three")
    }

    private static func pruningKeepsTheMachineWindow() throws {
        var record = CulpritRecord()
        let one = [Culprit(id: "x", name: "x", cpu: 10)]
        let step = ResourceSeries.sampleInterval
        for tick in 0...(Int(CulpritRecord.window / step) + 100) { record.record(one, at: at(TimeInterval(tick) * step)) }
        let newest = record.samples.last!.at
        try check(newest.timeIntervalSince(record.samples.first!.at) == MachineRecord.window, "exactly the machine record's window is kept")
        try check(record.samples.count == Int(CulpritRecord.window / step) + 1, "time prunes: one sample per read over the window")
        record.record(one, at: newest)
        record.record(one, at: newest.addingTimeInterval(-step))
        try check(record.samples.last?.at == newest, "a timestamp at or before the newest is ignored")
        record.record(one, at: newest.addingTimeInterval(-ResourceSeries.gapThreshold - 1))
        try check(record.samples.count == 1, "a clock stepped far back starts a new record")
        record.record(nil, at: newest)
        try check(record.samples.count == 1, "nil (region off) records nothing")
    }

    /// On-demand list reads (opening a page, an action) land between the 25 s ones: the record still spans the whole window.
    private static func extraReadsDoNotCutTheHour() throws {
        var record = CulpritRecord()
        let one = [Culprit(id: "x", name: "x", cpu: 10)]
        let step = ResourceSeries.sampleInterval
        let ticks = Int(CulpritRecord.window / step) + 20
        let extras = CulpritRecord.capacityMargin / 2
        for tick in 0...ticks {
            let start = TimeInterval(tick) * step
            record.record(one, at: at(start))
            // Extra reads a few seconds after a read, spread over the hour.
            if tick % (ticks / extras) == 0 { record.record(one, at: at(start + 3)) }
        }
        let newest = record.samples.last!.at
        try check(newest.timeIntervalSince(record.samples.first!.at) >= MachineRecord.window - step, "the record still spans the window")
        try check(record.samples.count <= CulpritRecord.capacity, "the count cap still bounds a flood")
    }

    private static func aHiddenStretchHasNoEntries() throws {
        var record = CulpritRecord()
        let busy = [Culprit(id: "x", name: "Xcode", cpu: 80)]
        record.record(busy, at: at(0)); record.record(busy, at: at(2))
        // The window was hidden for ten minutes, then shown again.
        record.record(busy, at: at(602))
        try check(record.culprits(at: at(1)) != nil && record.culprits(at: at(603)) != nil, "sampled moments name their culprits")
        try check(record.culprits(at: at(300)) == nil, "the hidden stretch names nobody, however close the neighbours")
        try check(record.culprits(at: at(2 + CulpritRecord.matchTolerance + 1)) == nil, "past the tolerance there is no match")
        try check(CulpritRecord().culprits(at: at(0)) == nil, "an empty record names nobody")
    }

    private static func theWindowRecordsCulpritsAndTheFoldedAgentsGroup() throws {
        let state = AppState()
        state.statsRegions = [.cpu, .ram]
        state.apply(snapshot(0, rows()))
        state.apply(snapshot(2, rows(sessionCPU: 60)))
        let latest = state.culprits.samples.last!
        try check(latest.culprits.map(\.name) == ["Agents · 1", "Safari", "zsh"], "the session folds into one Agents group that leads")
        try check(latest.culprits.map(\.cpu) == [80, 30, 1], "the group carries its members' summed CPU, and the session is not counted twice")
        try check(state.culprits.samples.count == 2, "one entry per process sample")
        try check(state.history.appCPU["agents"]?.latest == 80 && state.history.appMemory["agents"]?.latest == 2_000,
                  "the folded Agents group has its own CPU and memory series")
        try check(state.history.memoryCompressed.samples.map(\.value) == [777, 777], "compressed memory has a series")
        state.apply(snapshot(4, [row(40, "Safari", cpu: 30, app: true)]))
        try check(state.history.appCPU["agents"] == nil && state.history.appMemory["agents"] == nil, "the series ends with the last session")
        try check(state.culprits.samples.last?.culprits.map(\.name) == ["Safari"], "no session, no Agents entry")
    }

    private static func theWindowedSampleRecordsOnlyWhileVisible() throws {
        let state = AppState()
        state.statsRegions = [.cpu, .ram]
        state.apply(snapshot(0, rows()))
        state.visible = false
        state.apply(snapshot(2, rows()))
        try check(state.culprits.samples.count == 1 && state.history.memoryCompressed.samples.count == 1,
                  "a popover-only read, window hidden, records no culprit and no series")
    }

    private static func withEveryRegionOffNothingNewIsKept() throws {
        let state = AppState()
        state.statsRegions = []
        state.apply(snapshot(0, rows()))
        state.apply(snapshot(2, rows()))
        try check(state.culprits.samples.isEmpty, "no culprit is kept")
        try check(state.history.memoryCompressed.samples.isEmpty, "no compressed series is kept, not even a run of gaps")
        try check(state.history.appCPU["agents"] == nil && state.history.appMemory["agents"] == nil, "no folded Agents series is kept")
        let tracked = state.lookTrackedRows(apps: state.groups).map(\.id)
        try check(state.history.cpu.samples.count == 2
                      && Set(state.history.appCPU.keys) == Set(state.groups.map(\.id) + tracked),
                  "every app's series and the CPU table's own rows record, nothing more")
        var history = ResourceHistory()
        history.record(at: at(0), cpu: 1, memoryUsed: 1, groups: state.groups)
        try check(history.memoryCompressed.samples.isEmpty && history.appCPU["agents"] == nil, "record without extras adds no series")
    }

    private static func eachStoreFollowsItsOwnRegion() throws {
        let cpuOnly = AppState()
        cpuOnly.statsRegions = [.cpu]
        cpuOnly.apply(snapshot(0, rows()))
        try check(cpuOnly.culprits.samples.count == 1 && cpuOnly.history.memoryCompressed.samples.isEmpty
                  && cpuOnly.history.appCPU["agents"]?.latest == 70, "CPU: culprits and the Agents series, no compressed series")
        let ramOnly = AppState()
        ramOnly.statsRegions = [.ram]
        ramOnly.apply(snapshot(0, rows()))
        try check(ramOnly.culprits.samples.isEmpty && ramOnly.history.memoryCompressed.latest == 777
                  && ramOnly.history.appMemory["agents"]?.latest == 2_000, "RAM: compressed and the Agents series, no culprits")
        let others = AppState()
        others.statsRegions = [.overview, .agents, .search]
        others.apply(snapshot(0, rows()))
        try check(others.culprits.samples.isEmpty && others.history.memoryCompressed.samples.isEmpty
                  && others.history.appCPU["agents"] == nil, "Overview, Agents and Search record none of these")
    }

    /// Claude Code started from an editor's terminal sits in the editor's app group; the stats pages show the editor without it
    /// (`ResourceTable.withoutSessions`), so the editor's series, and the group RAM's popover reads, must leave it out too.
    private static func anEditorsSeriesLeavesOutItsSessions() async throws {
        func owned(_ pid: UInt32, _ name: String, parent: UInt32? = nil, cpu: Float, memory: UInt64, app: Bool = false) -> FfiProcessInfo {
            FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(pid), cpuPercent: cpu,
                           cpuMeasured: true, memoryBytes: memory,
                           executablePath: app ? "/Applications/\(name).app/Contents/MacOS/\(name)" : "/bin/\(name)", refusal: nil)
        }
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        state.readsAgents = true
        state.statsRegions = [.cpu, .ram]
        await engine.next(.success(snapshot(0, [owned(50, "Editor", cpu: 10, memory: 1_000, app: true),
                                                owned(51, "claude", parent: 50, cpu: 60, memory: 4_000)])))
        state.requestRefresh()
        await state.waitForRefresh()
        state.stop()
        guard let editor = state.groups.first(where: { $0.name == "Editor" }), editor.members.count == 2, state.agentSessions.count == 1 else {
            throw CheckFailure(message: "the editor's group holds the session it started")
        }
        try check(state.history.appCPU[editor.id]?.latest == 10 && state.history.appMemory[editor.id]?.latest == 1_000,
                  "the editor's series is the editor's own, as its row is")
        try check(state.history.appCPU["agents"]?.latest == 60 && state.history.appMemory["agents"]?.latest == 4_000,
                  "the session's use is in the Agents series only")
        try check(state.ramGroup(editor.id)?.memoryBytes == 1_000, "RAM's popover reads the editor without its session, as its series does")
    }
}
