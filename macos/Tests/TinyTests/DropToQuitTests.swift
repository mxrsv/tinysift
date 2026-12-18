import Foundation
import TinyEngine

/// Drag to quit's rules (PO5, SP89, AC-S23): a payload carries an identity only; the drop's
/// target is the dragged tile's or line's own process (or all of a fold); a process core refuses greys the zone and drops nothing; one
/// that ended or was renumbered resolves to nothing; the label names the target.
@MainActor enum DropToQuitTests {
    static func run() throws {
        try aPayloadCarriesAnIdentityOnly()
        try aDropTargetsTheDraggedTileOrLine()
        try aTileDropAsksWhatThePanelsQuitAsks()
        try aRefusedProcessDropsNothing()
        try anEndedOrRenumberedProcessResolvesToNothing()
        try aDropAsksOnlyForTheDraggedLiveTarget()
        try aTableRowDragsItsOwnGroupOnly()
        try aSessionDropAsksWhatItsPanelsQuitAsks()
        try aRepoDropEndsOnlyItsIdleSessions()
        try anAppsOwnLineDropsTheWholeApp()
        print("PASS: 10 drag to quit checks (an app's own line drops the whole app, a session drop asks the session panel's Quit, a repo drop ends only its idle sessions, a table row drags its own group or session, the drop asks once for the dragged live target and nothing else, identity-only payload, target is the dragged tile or line, same ask as the panel, refused drops nothing, ended or renumbered resolves to nothing)")
    }

    // MARK: Fixtures

    private static func process(_ pid: UInt32, _ name: String, refusal: FfiRefusal? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: 1, startTime: 1_000 + UInt64(pid), cpuPercent: 1,
                       cpuMeasured: true, memoryBytes: 100 << 20, executablePath: "/usr/local/bin/\(name)",
                       responsiblePid: nil, responsibleStartTime: nil, refusal: refusal)
    }

    private static func group(_ name: String, _ rows: [FfiProcessInfo]) -> AppGroup {
        AppGroup(id: "folded:\(name)", name: name, bundlePath: nil, members: rows, folded: rows.count)
    }

    private static func session(_ root: FfiProcessInfo, folder: String, directory: String, label: String) -> AgentSession {
        AgentSession(id: "claude:\(root.pid)", tool: .claudeCode, root: root.identity, folder: folder, directory: directory, label: label,
                     usage: AppGroup(id: "agent:\(root.pid):\(root.startTime)", name: label, bundlePath: nil, members: [root]))
    }

    private static func zone(_ payload: QuitDragPayload, _ groups: [AppGroup], live: [FfiProcessInfo]) -> DropToQuit.Zone {
        DropToQuit.zone(for: payload, groups: groups, live: live)
    }

    // MARK: Checks

    private static func aTableRowDragsItsOwnGroupOnly() throws {
        let node = group("node", [process(820, "node"), process(821, "node")])
        try check(LookTableActions.quitPayload(of: node.id, groups: [node], sessions: []) == .tile(node.id), "a listed row drags its group as a tile")
        try check(LookTableActions.quitPayload(of: "folded:gone", groups: [node], sessions: []) == nil, "a row whose app has left drags nothing")
        let agent = session(process(900, "claude"), folder: "tinysift", directory: "/p/tinysift", label: "tinysift")
        try check(LookTableActions.quitPayload(of: agent.usage.id, groups: [node, agent.usage], sessions: [agent]) == .session(agent.id),
                  "an agent session's row drags its session")
    }

    /// A session's drop asks what its panel's Quit asks: the root only, by PID plus start time; one whose root left asks nothing.
    private static func aSessionDropAsksWhatItsPanelsQuitAsks() throws {
        let root = process(900, "claude")
        let agent = session(root, folder: "tinysift", directory: "/p/tinysift", label: "tinysift (2)")
        let sessions = QuitDropSessions(live: [agent])
        let dropped = DropToQuit.zone(for: .session(agent.id), groups: [], live: [root], sessions: sessions)
        let panelAsk = try require(AgentsEnd.quitRequest(agent, kind: .graceful))
        try check(dropped.request?.target == panelAsk.target && dropped.request?.title == panelAsk.title, "a session drop asks the panel's Quit")
        try check(dropped.label == "Drop to quit tinysift (2)", "the label names the session: \(dropped.label)")
        let gone = DropToQuit.zone(for: .session(agent.id), groups: [], live: [], sessions: QuitDropSessions())
        try check(!gone.enabled && gone.label == DropToQuit.sessionEnded, "a session that ended drops nothing")
        let refused = session(process(901, "claude", refusal: .otherUser), folder: "x", directory: "/p/x", label: "x")
        try check(!DropToQuit.zone(for: .session(refused.id), groups: [], live: [], sessions: QuitDropSessions(live: [refused])).enabled,
                  "a session core refuses drops nothing")
        let payload = QuitDragPayload.session(agent.id), repo = QuitDragPayload.repo("/p/a:b")
        try check(QuitDragPayload(encoded: payload.encoded) == payload && QuitDragPayload(encoded: repo.encoded) == repo, "agent payloads survive their text")
        try check(QuitDragPayload(encoded: "tiny-quit:session:") == nil && QuitDragPayload(encoded: "tiny-quit:repo:") == nil, "an empty id is no payload")
    }

    /// The app's own line (`the app`) asks what the tile and the panel's Quit ask, the whole app, never its process alone; a bundle macOS
    /// does not list as running says `Can't quit` in one line.
    private static func anAppsOwnLineDropsTheWholeApp() throws {
        let main = process(700, "Notes"), helper = process(701, "Notes Helper")
        let app = AppGroup(id: "app:/Applications/Notes.app", name: "Notes", bundlePath: "/Applications/Notes.app", members: [main, helper])
        let fromLine = zone(.app(main.identity), [app], live: [main, helper])
        let fromTile = zone(.tile(app.id), [app], live: [main, helper])
        try check(fromLine == fromTile, "the app's line resolves as its tile: \(fromLine.label)")
        try check(fromLine.label == "Can't quit Notes", "a bundle macOS does not list as running says so in one line: \(fromLine.label)")
        try check(zone(.app(helper.identity), [app], live: [main, helper]).label == DropToQuit.ended, "a helper's identity is not the app's line")
        // A session panel's root line (`the session`) is draggable the same way and asks the session panel's Quit, not "ended".
        let root = process(920, "claude")
        let agent = session(root, folder: "tinysift", directory: "/p/tinysift", label: "tinysift")
        let fromRoot = DropToQuit.zone(for: .app(root.identity), groups: [], live: [root], sessions: QuitDropSessions(live: [agent]))
        let fromSession = DropToQuit.zone(for: .session(agent.id), groups: [], live: [root], sessions: QuitDropSessions(live: [agent]))
        try check(fromRoot.enabled && fromRoot.label == fromSession.label && fromRoot.request?.target == fromSession.request?.target
                  && fromRoot.request?.title == fromSession.request?.title, "a session's root line asks what its session asks: \(fromRoot.label)")
        let fromRepoLine = DropToQuit.zone(for: .line(root.identity), groups: [], live: [root], sessions: QuitDropSessions(live: [agent]))
        try check(fromRepoLine.label == fromSession.label && fromRepoLine.request?.title == fromSession.request?.title,
                  "a session's line in a repo panel asks what its session asks: \(fromRepoLine.label)")
        let payload = QuitDragPayload.app(main.identity)
        try check(QuitDragPayload(encoded: payload.encoded) == payload && payload != .line(main.identity), "an app payload survives its text")
    }

    /// A repo's drop ends what its panel's End ends: the idle sessions of that repo, never one at work and never another repo's.
    private static func aRepoDropEndsOnlyItsIdleSessions() throws {
        let idle = session(process(910, "claude"), folder: "tinysift", directory: "/p/tinysift", label: "tinysift")
        let busy = session(process(911, "claude"), folder: "tinysift", directory: "/p/tinysift", label: "tinysift (2)")
        let idle2 = session(process(912, "claude"), folder: "tinysift", directory: "/p/tinysift", label: "tinysift (3)")
        let elsewhere = session(process(913, "claude"), folder: "reins", directory: "/p/reins", label: "reins")
        let all = [idle, busy, idle2, elsewhere]
        let sessions = QuitDropSessions(live: all, endable: { $0.id != busy.id })
        let dropped = DropToQuit.zone(for: .repo("/p/tinysift"), groups: [], live: [], sessions: sessions)
        guard case .processes(let roots)? = dropped.request?.target else { throw CheckFailure(message: "a repo drop asks to end sessions") }
        try check(roots.map(\.pid) == [910, 912], "a repo drop ends its idle sessions only: \(roots.map(\.pid))")
        try check(dropped.label == "Drop to end 2 idle sessions in tinysift", "the label counts them: \(dropped.label)")
        let one = DropToQuit.zone(for: .repo("/p/reins"), groups: [], live: [], sessions: sessions)
        try check(one.label == "Drop to end reins", "one idle session is named: \(one.label)")
        let working = DropToQuit.zone(for: .repo("/p/tinysift"), groups: [], live: [], sessions: QuitDropSessions(live: all, endable: { _ in false }))
        try check(!working.enabled && working.label == "No idle session in tinysift to end", "a repo with none idle drops nothing")
        try check(!DropToQuit.zone(for: .repo("/p/gone"), groups: [], live: [], sessions: sessions).enabled, "a repo that left drops nothing")
    }

    private static func aPayloadCarriesAnIdentityOnly() throws {
        let line = QuitDragPayload.line(ProcessIdentity(pid: 820, startTime: 1_820))
        let tile = QuitDragPayload.tile("app:/Applications/Google Chrome.app")
        try check(QuitDragPayload(encoded: line.encoded) == line && QuitDragPayload(encoded: tile.encoded) == tile, "a payload survives its text")
        try check(line.encoded == "tiny-quit:process:820:1820", "a line is its PID and start time, nothing more")
        for text in ["", "820", "tiny-quit:process:820", "tiny-quit:process:x:1", "tiny-quit:process:1:2:3", "tiny-quit:group:", "other:group:a"] {
            try check(QuitDragPayload(encoded: text) == nil, "text that is not a payload resolves to none: \(text)")
        }
    }

    private static func aDropTargetsTheDraggedTileOrLine() throws {
        let rows = [process(300, "mdworker_shared"), process(301, "mdworker_shared"), process(302, "mdworker_shared")]
        let fold = group("mdworker_shared", rows)
        let lone = process(400, "node")
        let single = group("node", [lone])
        let groups = [fold, single]
        let live = rows + [lone]

        let tile = zone(.tile(fold.id), groups, live: live)
        guard case .group(let asked, .graceful)? = tile.request?.target else { throw CheckFailure(message: "a fold's tile asks about the fold") }
        try check(tile.enabled && asked.map(\.pid) == [300, 301, 302], "dropping a fold's tile asks about all of its members, no others")
        try check(tile.label == "Drop to quit all 3 mdworker_shared", "the label names the fold and its count: \(tile.label)")

        let one = zone(.tile(single.id), groups, live: live)
        try check(one.request?.target == .process(lone, .graceful) && one.label == "Drop to quit node", "dropping a process's tile asks about that process")

        let middle = try require(rows.first { $0.pid == 301 })
        let line = zone(.line(middle.identity), groups, live: live)
        try check(line.request?.target == .process(middle, .graceful), "dropping a line asks about that PID only, not its fold")
        try check(line.label == "Drop to quit mdworker_shared (PID 301)", "the label names the process and its PID: \(line.label)")
    }

    /// The zone builds the request the panel's Quit builds, so a drop and a click ask the same thing.
    private static func aTileDropAsksWhatThePanelsQuitAsks() throws {
        let lone = process(400, "node")
        let single = group("node", [lone])
        let probe = AppState(markerDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("tiny-checks-\(UUID().uuidString)"))
        probe.apply(FfiProcessSnapshot(processes: [lone], sampledAt: 100, cpuMeasured: true, systemUsage: FfiSystemUsage(
            cpuPercent: 38, cpuWarmingUp: false, memoryUsedBytes: 1, memoryTotalBytes: 2, memoryAppsBytes: nil, memoryWiredBytes: nil,
            memoryCompressedBytes: nil, cpuCores: [10, 20], cpuBrand: nil, logicalCores: 12,
            loadAverage: FfiLoadAverage(one: 6, five: 5, fifteen: 4), swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: .normal,
            network: nil, networkWarmingUp: false)))
        RAMGroupActions.quit(single, state: probe)
        let panelAsk = try require(probe.actions.pending)
        let dropAsk = try require(zone(.tile(single.id), [single], live: [lone]).request)
        try check(dropAsk.target == panelAsk.target && dropAsk.title == panelAsk.title && dropAsk.message == panelAsk.message,
                  "a drop asks with the panel's own Quit request")
        try check(probe.actions.running == nil, "asking sends nothing")
    }

    private static func aRefusedProcessDropsNothing() throws {
        let system = process(1, "launchd", refusal: .systemProcess)
        let refusedTile = group("launchd", [system])
        let tile = zone(.tile(refusedTile.id), [refusedTile], live: [system])
        try check(!tile.enabled && tile.request == nil && tile.label == "Can't quit launchd", "a refused tile greys the zone: \(tile.label)")
        let line = zone(.line(system.identity), [refusedTile], live: [system])
        try check(!line.enabled && line.request == nil, "a refused line drops nothing")

        let rows = [process(300, "mdworker_shared"), process(301, "mdworker_shared", refusal: .otherUser), process(302, "mdworker_shared")]
        let fold = group("mdworker_shared", rows)
        let mixed = zone(.tile(fold.id), [fold], live: rows)
        guard case .group(let asked, _)? = mixed.request?.target else { throw CheckFailure(message: "a fold with a refused member still asks") }
        try check(asked.map(\.pid) == [300, 302] && mixed.label == "Drop to quit all 2 mdworker_shared", "a fold's drop leaves the refused member out")
        let allRefused = group("mdworker_shared", rows.map { process($0.pid, $0.name, refusal: .systemProcess) })
        try check(!zone(.tile(allRefused.id), [allRefused], live: allRefused.members).enabled, "a fold with every member refused drops nothing")
    }

    private static func anEndedOrRenumberedProcessResolvesToNothing() throws {
        let rows = [process(300, "mdworker_shared"), process(301, "mdworker_shared")]
        let fold = group("mdworker_shared", rows)
        // The dragged line's process ended.
        let ended = zone(.line(rows[1].identity), [fold], live: [rows[0]])
        try check(!ended.enabled && ended.request == nil && ended.label == DropToQuit.ended, "a process that ended resolves to nothing")
        // Its PID was reused by another process (other start time).
        let reused = process(301, "other")
        let renumbered = FfiProcessInfo(pid: 301, name: reused.name, user: "me", isCurrentUser: true, parentPid: 1, startTime: rows[1].startTime + 1,
                                        cpuPercent: 1, cpuMeasured: true, memoryBytes: 1, executablePath: nil, responsiblePid: nil,
                                        responsibleStartTime: nil, refusal: nil)
        try check(!zone(.line(rows[1].identity), [fold], live: [rows[0], renumbered]).enabled, "a renumbered PID is not the process dragged")
        // The tile left the list, or its bound process is gone.
        try check(!zone(.tile("folded:gone"), [fold], live: rows).enabled, "a tile that left the list resolves to nothing")
        try check(!zone(.tile(fold.id), [fold], live: []).enabled, "a tile whose processes all ended resolves to nothing")
    }

    /// The drop's decision (decode, match the drag, resolve again, ask, end) runs in `QuitDropContext.drop`, not in the view.
    private static func aDropAsksOnlyForTheDraggedLiveTarget() throws {
        let dragged = process(400, "Helper"), other = process(401, "Other"), system = process(1, "launchd", refusal: .systemProcess)
        let groups = [group("Helper", [dragged]), group("Other", [other]), group("launchd", [system])]
        func context(dragging payload: QuitDragPayload?, live: [FfiProcessInfo]) -> (QuitDropContext, () -> Int) {
            final class Asked: @unchecked Sendable { var count = 0 }
            let asked = Asked()
            let drag = QuitDragState(active: payload)
            return (QuitDropContext(drag: drag, zone: { DropToQuit.zone(for: $0, groups: groups, live: live) }, ask: { _ in asked.count += 1 }),
                    { asked.count })
        }
        let line = QuitDragPayload.line(dragged.identity)
        var (matching, count) = context(dragging: line, live: [dragged, other])
        try check(matching.drop([line.encoded]) && count() == 1 && matching.drag.active == nil, "a matching payload asks once and ends the drag")
        (matching, count) = context(dragging: line, live: [dragged, other])
        try check(!matching.drop([QuitDragPayload.line(other.identity).encoded]) && count() == 0 && matching.drag.active == nil,
                  "a payload other than the one dragged asks nothing")
        (matching, count) = context(dragging: line, live: [dragged, other])
        try check(!matching.drop(["not a payload", ""]) && count() == 0, "undecodable text asks nothing")
        (matching, count) = context(dragging: line, live: [other])
        try check(!matching.drop([line.encoded]) && count() == 0 && matching.drag.active == nil, "a target that ended asks nothing and the drag still ends")
        let locked = QuitDragPayload.line(system.identity)
        (matching, count) = context(dragging: locked, live: [system])
        try check(!matching.drop([locked.encoded]) && count() == 0, "a target core refuses asks nothing")
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw CheckFailure(message: "an expected value was missing") }
        return value
    }
}
