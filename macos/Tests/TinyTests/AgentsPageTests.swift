import Foundation
import TinyEngine

@MainActor enum AgentsPageTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func run() throws {
        try rowsStayInStartOrder()
        try firstSampleChoosesOnlyWhenNothingIsChosen()
        try chosenSessionEndsWithoutTheSelectionJumping()
        try aSampleThatIsNotCurrentConcludesNothing()
        try aRenumberedLabelKeepsTheChoice()
        try anExitedProcessStaysChosenAndAReusedPidIsAnotherProcess()
        try figuresAreUnavailableNotZero()
        try spansAndParents()
        try openingASessionFromOutside()
        print("PASS: 9 Agents page checks (start order, first choice, ended session, stale sample, renumbering, process identity, unavailable figures, spans and parents, opening a session)")
    }

    private static func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw NSError(domain: "AgentsPageTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    }

    private static func row(_ pid: UInt32, _ name: String, parent: UInt32?, start: UInt64 = 100, cpu: Float? = 1, memory: UInt64? = 1_000,
                            path: String? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: nil, isCurrentUser: true, parentPid: parent, startTime: start,
                       cpuPercent: cpu, cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: path, refusal: nil)
    }

    private static let older = row(20, "claude", parent: 1, start: 100, cpu: 5)
    private static let olderChild = row(21, "node", parent: 20, start: 101, cpu: 2)
    private static let newer = row(30, "codex", parent: 1, start: 200, cpu: 90)

    private static func sessions(_ rows: [FfiProcessInfo]) -> [AgentSession] {
        AgentSessions.make(rows, workingDirectories: [20: "/dev/a", 30: "/dev/b", 40: "/dev/a"])
    }

    private static func rowsStayInStartOrder() throws {
        let live = sessions([older, olderChild, newer])
        try require(live.first?.root.pid == 30, "fixture: AgentSessions.make leads with the busiest")
        var model = AgentsPageModel()
        model.observe(live, at: now)
        try require(model.entries(live).map(\.root.pid) == [20, 30], "rows follow start order, not CPU")
        // The older one ends and is chosen, so it keeps its place above the newer one.
        model.observe(sessions([newer]), at: now + 2)
        try require(model.entries(sessions([newer])).map(\.root.pid) == [20, 30], "an ended session keeps its place")
    }

    private static func firstSampleChoosesOnlyWhenNothingIsChosen() throws {
        var model = AgentsPageModel()
        model.observe([], at: now)
        try require(model.selectedSession == nil, "no sessions, no choice")
        let live = sessions([older, olderChild, newer])
        model.observe(live, at: now)
        try require(model.selectedSession == live.first { $0.root.pid == 20 }?.id, "the first row is the default")
        try require(model.selectedProcess == older.identity, "a session opens on its own process")
        let other = live.first { $0.root.pid == 30 }!
        model.select(session: other.id, in: live, at: now)
        model.observe(live, at: now + 2)
        try require(model.selectedSession == other.id && model.selectedProcess == newer.identity, "a choice outlives later samples")
    }

    private static func chosenSessionEndsWithoutTheSelectionJumping() throws {
        var model = AgentsPageModel()
        let live = sessions([older, olderChild, newer])
        model.observe(live, at: now)
        let chosen = model.selectedSession
        let after = sessions([newer])
        model.observe(after, at: now + 180)
        try require(model.selectedSession == chosen, "the selection does not jump to another row")
        try require(model.chosen(in: after) == nil && model.ended?.label == "a", "the session shows as ended")
        try require(model.ended?.line(at: now + 180).hasPrefix("Ended 3 min ago") == true, "ended is counted from the last sample that held it")
        // A session nobody chose leaves the list at once (criterion 5).
        let chosenOther = after.first!
        model.select(session: chosenOther.id, in: after, at: now + 182)
        try require(model.ended == nil && model.entries(after).count == 1, "choosing another row drops the ended one")
        model.observe([], at: now + 184)
        try require(model.ended?.id == chosenOther.id && model.entries([]).count == 1, "the last session ending still shows as ended, not as no agents")
    }

    private static func aSampleThatIsNotCurrentConcludesNothing() throws {
        var model = AgentsPageModel()
        let live = sessions([older, olderChild])
        model.observe(live, at: now)
        let chosen = model.selectedSession
        model.observe(nil, at: now + 60)
        try require(model.ended == nil && model.selectedSession == chosen, "hiding the window marks nothing as ended")
        model.observe(live, at: now + 120)
        try require(model.ended == nil && model.chosen(in: live) != nil, "showing it again finds the session running")
        // Hidden while it exits: the list from before the hide arrives first and must not count as seeing it.
        model.observe(live, at: now + 140)
        model.observe(nil, at: now + 200)
        model.observe(live, at: now + 800)
        model.observe([], at: now + 802)
        try require(model.ended?.line(at: now + 802).hasPrefix("Ended 11 min ago") == true, "the old list after a gap does not refresh the last sighting: \(model.ended?.line(at: now + 802) ?? "")")
        // The screen observes on every sample, even when no process changed.
        try require(AgentsPageModel.sampleKey(live, sampledAt: now) != AgentsPageModel.sampleKey(live, sampledAt: now + 2), "a new sample changes the key")
        try require(AgentsPageModel.sampleKey(nil, sampledAt: now) == nil, "no key without a current sample")
    }

    private static func aRenumberedLabelKeepsTheChoice() throws {
        // Two sessions in one folder: the younger is "a (2)" until the older exits.
        let first = row(20, "claude", parent: 1, start: 100)
        let second = row(40, "claude", parent: 1, start: 150)
        let both = sessions([first, second])
        var model = AgentsPageModel()
        model.observe(both, at: now)
        let younger = both.first { $0.label == "a (2)" }!
        model.select(session: younger.id, in: both, at: now)
        let alone = sessions([second])
        try require(alone.first?.label == "a", "fixture: the label renumbers")
        model.observe(alone, at: now + 2)
        try require(model.selectedSession == younger.id && model.chosen(in: alone) != nil && model.ended == nil, "the id holds across a new label")
    }

    private static func anExitedProcessStaysChosenAndAReusedPidIsAnotherProcess() throws {
        let live = sessions([older, olderChild])
        var model = AgentsPageModel()
        model.observe(live, at: now)
        model.select(process: olderChild.identity, in: live[0])
        let without = sessions([older])
        model.observe(without, at: now + 2)
        try require(model.selectedProcess == olderChild.identity && model.lastProcess?.name == "node", "the row is gone, the choice is not")
        try require(without[0].members.first { $0.identity == model.selectedProcess } == nil, "nothing to act on")
        // The same PID started later is not the chosen process.
        let reused = sessions([older, row(21, "python", parent: 20, start: 900)])
        model.observe(reused, at: now + 4)
        try require(reused[0].members.first { $0.identity == model.selectedProcess } == nil && model.lastProcess?.name == "node", "a reused PID stays a different process")
    }

    private static func figuresAreUnavailableNotZero() throws {
        let unread = sessions([row(20, "claude", parent: 1, cpu: nil, memory: nil)])
        let rows = AgentsPresentation.sessionRows(unread.map(AgentsPageEntry.live), live: unread)
        try require(rows[0].value == nil && rows[0].share == nil && rows[0].other == nil, "an unread session shows as unavailable")
        let processRow = AgentsPresentation.processRows(unread[0])[0]
        try require(processRow.value == nil && processRow.share == nil, "an unread process shows as unavailable")
        let partial = sessions([older, row(21, "node", parent: 20, start: 101, cpu: nil)])
        try require(AgentsFormat.cpuText(partial[0].usage)?.hasSuffix("+") == true, "a partial total says it is a floor")
        let tree = AgentsPresentation.processRows(sessions([older, olderChild, row(22, "rg", parent: 20, start: 102, cpu: 9)])[0])
        try require(tree.map(\.name) == ["claude", "rg", "node"], "the root leads, then the busiest children")
        try require(tree[0].isChild == false && tree[1].isChild, "only children indent")
        let busy = sessions([row(20, "claude", parent: 1, cpu: 400), row(30, "codex", parent: 1, start: 200, cpu: 100)])
        let share = AgentsFormat.shares(of: busy)
        try require(share(busy[0]) == 1 && share(busy[1]) == 0.25, "past one core, bars scale to the busiest")
    }

    private static func openingASessionFromOutside() throws {
        let live = sessions([older, olderChild, newer])
        let target = live.first { $0.root.pid == 30 }!
        var model = AgentsPageModel()
        model.open(session: target.id)
        try require(model.selectedSession == target.id, "before any sample the page holds what it was sent to")
        model.observe(nil, at: now)
        try require(model.selectedSession == target.id && model.ended == nil, "a sample that is not current changes nothing")
        model.observe(live, at: now + 2)
        try require(model.selectedSession == target.id && model.selectedProcess == newer.identity, "the next sample opens it on its own process")
        var gone = AgentsPageModel()
        gone.open(session: "codex:99:1")
        gone.observe(live, at: now)
        try require(gone.ended == nil && gone.selectedSession == live.first { $0.root.pid == 20 }?.id, "a session already gone falls back to the first row, not to an empty page")
    }

    private static func spansAndParents() throws {
        try require(AgentsFormat.span(30) == "<1 min" && AgentsFormat.span(42 * 60) == "42 min", "minutes")
        try require(AgentsFormat.span(66 * 60) == "1h 06m" && AgentsFormat.span(123 * 3600) == "5d 3h", "hours and days")
        let digits = CharacterSet(charactersIn: "0123456789")
        for (bytes, unit) in [(UInt64(50 * 1_048_576), " MB"), (UInt64(640 * 1_048_576), " GB"), (UInt64(2_362_232_012), " GB")] {
            let text = AgentsFormat.memory(bytes)
            try require(text.hasSuffix(unit) && text.count <= 6 && text.unicodeScalars.first.map(digits.contains) == true, "memory fits its column: \(text)")
        }
        let child = row(21, "node", parent: 20, start: 150)
        try require(AgentsPresentation.parentText(child) { _ in older } == "claude (20)", "names a parent")
        try require(AgentsPresentation.parentText(child) { _ in row(20, "other", parent: 1, start: 900) } == "PID 20", "a reused PID gets no name")
        try require(AgentsPresentation.parentText(row(21, "node", parent: nil)) { _ in nil } == "Unavailable", "no parent read")
    }
}
