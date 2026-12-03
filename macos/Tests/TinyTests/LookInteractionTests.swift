import AppKit
import Foundation
import TinyEngine

/// The second build review of the new look (session 7): what a row opens and what its
/// `⋯` acts on, the window's dark rule outside the page, the `⋯` as a focusable control, the arrow keys, the sorts' edge cases, the
/// hold across focus moves and app deactivation, a range step's speech and the CPU page's recorded rows. Each check names the defect.
@MainActor enum LookInteractionTests {
    static func run() async throws {
        try aRowAndItsPanelShareOneIdentity()
        try anEndedRowPicksNothingAndItsMenuIsOff()
        try await theDarkWindowKeepsItsSheetsAndDialogs()
        try theMenuHoldsHoweverItOpened()
        try arrowsMoveWithinControlsAndLists()
        try sortsKeepUnreadLastAndTiesStable()
        try focusMovingRowToRowKeepsTheHold()
        try theWindowLettingGoEndsThePointerHold()
        try aDimmedStepSaysWhenItOpens()
        try theCPUPageReusesTheSamplesSessions()
        try await aSessionRowOpensItsPanelInPlace()
        print("PASS: 11 new-look interaction checks (a row, its pick, its panel and its ⋯ are one id for a lone daemon, a folded group and two sessions of one tool; an ended row picks nothing and its ⋯ is off; every window, its sheets and dialogs and Settings are dark, the menu bar item's is not; the ⋯ holds the order without the pointer; arrows skip dimmed steps and clamp in a list; unread rows last and ties stable in every sort; focus moving row to row keeps the order in either report order; deactivating ends the pointer's hold; a dimmed step says when it opens; the CPU page's recorded rows reuse the sample's sessions; a session's row opens its panel on the page, not Agents)")
    }

    private static let claude = NSHomeDirectory() + "/.local/bin/claude"

    /// One process as the list reads it.
    private static func process(_ pid: UInt32, _ name: String, _ path: String, user: String = "me", parent: UInt32? = 1, cpu: Float = 1,
                                memory: UInt64 = 1 << 20) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: user, isCurrentUser: user == "me", parentPid: parent, startTime: 1_763_000_000 + UInt64(pid),
                       cpuPercent: cpu, cpuMeasured: true, memoryBytes: memory, executablePath: path, refusal: nil)
    }

    /// The rows the review named: Safari first by CPU, `kernel_task` and `WindowServer` alone, `node` twice under one owner (core's
    /// `folded:` group) and once under another, and two Claude Code sessions in one folder.
    private static func read(without: Set<UInt32> = []) -> (groups: [AppGroup], ranked: [AppGroup], sessions: [AgentSession]) {
        let rows = [
            process(100, "Safari", "/Applications/Safari.app/Contents/MacOS/Safari", cpu: 60),
            process(0, "kernel_task", "/kernel_task", user: "root", parent: nil, cpu: 12),
            process(150, "WindowServer", "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer", user: "_windowserver", cpu: 9),
            process(200, "node", "/opt/homebrew/bin/node", cpu: 2),
            process(201, "node", "/opt/homebrew/bin/node", cpu: 2),
            process(202, "node", "/opt/homebrew/bin/node", user: "root", cpu: 2),
            process(300, "claude", claude, cpu: 3),
            process(301, "claude", claude, cpu: 3),
        ].filter { !without.contains($0.pid) }
        let folders: [UInt32: String] = [300: NSHomeDirectory() + "/Developer/tinysift", 301: NSHomeDirectory() + "/Developer/tinysift"]
        let sessions = AgentSessions.make(rows, workingDirectories: folders)
        let groups = AppGroups.make(rows, catalog: [:])
        return (groups, LookTableRows.ranked(groups: groups, sessions: sessions), sessions)
    }

    // MARK: 1. One identity

    private static func group(_ target: LookTableActions.Target) -> AppGroup? {
        if case .group(let group) = target { group } else { nil }
    }

    /// The review: a `kernel_task` row is keyed `name:kernel_task`, but a click opened the panel on `process:<pid>:<start>` from
    /// `cpuGroups`; the table was given that id, matched no row, and drew the first row (Safari) as picked; `⋯` then acted on Safari.
    private static func aRowAndItsPanelShareOneIdentity() throws {
        let (groups, ranked, sessions) = read()
        let rows = LookTableRows.byCPU(ranked, sessions: sessions, cores: 8)
        let ids = rows.map(\.id)
        try check(rows.first?.name == "Safari", "Safari is the first row, the one a wrong fallback lands on")
        let kernel = try unwrap(rows.first { $0.name == "kernel_task" }, "kernel_task row")
        let node = try unwrap(rows.first { $0.name == "node" }, "node row")
        let server = try unwrap(rows.first { $0.name == "WindowServer" }, "WindowServer row")

        // The defect was real: the old panel opened on a group whose id is no row's.
        let oldPanel = try unwrap(ResourceTable.withoutSessions(groups, sessions: sessions).first { $0.name == "kernel_task" }, "old group")
        try check(oldPanel.id != kernel.id && !ids.contains(oldPanel.id), "the old panel id \(oldPanel.id) matches no row")
        try check(LookRowHold().picked(oldPanel.id, in: ids, panelOpen: true) == nil, "a panel id the table lacks draws no pick, never Safari")

        // Now the panel opens on the row's own group, so its id is the row's and the table draws that row picked.
        for row in [kernel, node, server] {
            let opened = try unwrap(group(LookTableActions.target(of: row.id, groups: ranked, sessions: sessions)), "\(row.name)'s group")
            try check(opened.id == row.id, "\(row.name): the panel opens on \(opened.id), the row's id")
            try check(LookRowHold().picked(opened.id, in: ids, panelOpen: true) == row.id, "\(row.name) is drawn picked beside its panel")
        }
        let nodeGroup = try unwrap(group(LookTableActions.target(of: node.id, groups: ranked, sessions: sessions)), "node group")
        try check(nodeGroup.members.count == 3, "the folded node row's panel holds all three processes, both owners: \(nodeGroup.members.count)")

        // `⋯` acts on the row the panel shows: View Details opens kernel_task, Reveal shows kernel_task's program.
        var opened: [String] = []
        let items = LookTableActions.menu(for: kernel, groups: ranked, sessions: sessions) { opened.append($0.id) }
        try check(items.map(\.title) == ["View Details", "Reveal in Finder"] && items.allSatisfy(\.enabled), "both items act on kernel_task")
        LookPopUpMenu(items: items).perform(0)
        try check(opened == [kernel.id], "View Details opens kernel_task, not Safari: \(opened)")
        try check(LookTableActions.revealPath(nodeGroup) == "/opt/homebrew/bin/node", "Reveal shows the row's program")

        // Two sessions of one tool in one folder: two rows, each opening its own session.
        let agentRows = rows.filter { $0.category == .agents }
        try check(agentRows.count == 2 && Set(agentRows.map(\.id)).count == 2, "two sessions, two ids: \(agentRows.map(\.name))")
        for (row, session) in zip(agentRows.sorted { $0.id < $1.id }, sessions.sorted { $0.usage.id < $1.usage.id }) {
            guard case .session(let opened) = LookTableActions.target(of: row.id, groups: ranked, sessions: sessions) else {
                throw CheckFailure(message: "\(row.name) opens no session")
            }
            try check(opened.id == session.id, "\(row.name) opens its own session, not the other")
            try check(LookRowHold().picked(row.id, in: ids, panelOpen: false) == row.id, "\(row.name) is drawn picked")
        }
    }

    /// The first pass left this: View Details on a row whose process just ended did nothing, silently. NL-F89: the pick clears.
    private static func anEndedRowPicksNothingAndItsMenuIsOff() throws {
        let before = read()
        let server = try unwrap(LookTableRows.byCPU(before.ranked, sessions: before.sessions, cores: 8).first { $0.name == "WindowServer" }, "row")
        let after = read(without: [150])
        let ids = LookTableRows.byCPU(after.ranked, sessions: after.sessions, cores: 8).map(\.id)
        guard case .gone = LookTableActions.target(of: server.id, groups: after.ranked, sessions: after.sessions) else {
            throw CheckFailure(message: "an ended process still has a target")
        }
        var opened = 0
        let items = LookTableActions.menu(for: server, groups: after.ranked, sessions: after.sessions) { _ in opened += 1 }
        try check(items.allSatisfy { !$0.enabled }, "View Details and Reveal are off for an ended process")
        LookPopUpMenu(items: items).perform(0)
        try check(opened == 0, "a disabled item never runs")
        try check(LookRowHold().picked(server.id, in: ids) == nil, "the ended pick draws no row, not the first (Safari)")
        try check(LookRowHold().picked(nil, in: ids) == ids.first, "with nothing picked the first row, as the mock draws it")
        try check(LookTableActions.menu(for: nil, groups: after.ranked, sessions: after.sessions) { _ in }.allSatisfy { !$0.enabled },
                  "no row drawn picked: the ⋯ acts on nothing")
    }

    // MARK: 2. Dark window

    private static func window() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        return window
    }

    /// The review: under `Light` the search modal, the sheets and the confirmation drew light over the dark window, and the rule set only
    /// SwiftUI's colour scheme, so AppKit's menus and scrollers followed the Mac. Since DS91 every window takes the dark appearance, the
    /// main window, its sheets, the confirmation and Settings alike; the menu bar item's window keeps following the menu bar.
    private static func theDarkWindowKeepsItsSheetsAndDialogs() async throws {
        let appearance = WindowAppearance()
        _ = NSApplication.shared
        let main = window(), sheet = window(), dialog = window(), settingsWindow = window(), status = window()
        appearance.statusItemWindow = { status }
        for each in [main, sheet, dialog, settingsWindow, status] { appearance.apply(to: each) }
        try check(main.appearance?.name == .darkAqua, "the main window is dark, so its menus and scrollers are")
        try check(sheet.appearance?.name == .darkAqua && dialog.appearance?.name == .darkAqua, "a sheet and the confirmation are dark")
        try check(settingsWindow.appearance?.name == .darkAqua, "the Settings window is dark")
        try check(status.appearance == nil, "the menu bar item's window never takes it")
        for each in [main, settingsWindow, status, sheet, dialog] { each.close() }
    }

    // MARK: 3. Menu

    /// The review: the `.menu` reason was added only while `.pointer` held, so a `⋯` opened from the keyboard let rows re-rank under it.
    /// The `⋯` now reports its own opening and closing; the hold takes it alone.
    private static func theMenuHoldsHoweverItOpened() throws {
        let first = ["a", "b", "c"], next = ["c", "a", "b"]
        let opened = LookRowHold().adding(.menu, shown: first)
        try check(opened.isHolding && opened.reasons == [.menu], "a menu opened from the keyboard holds with no pointer")
        try check(opened.shown(next) == first, "a list read under the open menu moves no row")
        try check(opened.removing(.menu).shown(next) == next, "the menu closes: the order catches up")
        let items = [LookMenuItem(title: "One") {}, LookMenuItem(title: "Two", enabled: false) {}]
        let menu = LookPopUpMenu(items: items).menu
        try check(menu.items.map(\.title) == ["One", "Two"] && menu.items.map(\.isEnabled) == [true, false] && !menu.autoenablesItems,
                  "the menu shows the items as given, off where they cannot act")
    }

    // MARK: 4. Arrows

    private static func arrowsMoveWithinControlsAndLists() throws {
        let minute: TimeInterval = 60
        let steps = LookRange.allCases.map { ($0, $0.isOpen(covered: 20 * minute)) }
        try check(LookKeyboard.step(from: LookRange.quarter, in: steps, forward: true) == .hour, "Right from 15m picks 1h")
        try check(LookKeyboard.step(from: LookRange.hour, in: steps, forward: true) == nil, "Right from 1h stops: 6h and 24h are dimmed")
        try check(LookKeyboard.step(from: LookRange.quarter, in: steps, forward: false) == nil, "Left from the first step does nothing")
        let skipping: [(id: String, enabled: Bool)] = [("All", true), ("Apps", false), ("Agents", true)]
        try check(LookKeyboard.step(from: "All", in: skipping, forward: true) == "Agents", "a dimmed step is skipped")
        try check(LookKeyboard.step(from: "Agents", in: skipping, forward: false) == "All", "both ways")
        let rows = ["a", "b", "c"]
        try check(LookKeyboard.row(from: nil, in: rows, down: true) == "a", "Down with nothing picked picks the first row")
        try check(LookKeyboard.row(from: "a", in: rows, down: true) == "b" && LookKeyboard.row(from: "b", in: rows, down: false) == "a", "Up and Down")
        try check(LookKeyboard.row(from: "c", in: rows, down: true) == "c", "the last row holds")
        try check(LookKeyboard.row(from: "gone", in: rows, down: true) == "a", "a pick not shown starts from the first row")
    }

    // MARK: 5. Sorts

    private static func row(_ id: String, _ name: String, cpu: Double?, memory: Double?) -> LookTableRow {
        var row = LookTableRow(id: id, name: name, processes: 1, icon: .agent(.claudeCode), category: .apps, figure: cpu.map { "\($0)" },
                               share: nil, last: .text(nil), value: cpu ?? -1, lastValue: memory)
        row.rank = cpu
        return row
    }

    /// The review: CPU ascending was `rows.reversed()`, so unread rows came first; the name sort had no tie-break, so two
    /// `Claude Code · tinysift` sessions swapped whenever their CPU order flipped.
    private static func sortsKeepUnreadLastAndTiesStable() throws {
        let ranked = LookRowOrder.ranked([row("w", "Warm", cpu: 5, memory: 3), row("u", "Unread", cpu: nil, memory: nil),
                                          row("x", "Xcode", cpu: 1, memory: 9), row("b", "Busy", cpu: 1, memory: 1)])
        try check(ranked.map(\.id) == ["w", "b", "x", "u"], "descending: unread last, equal figures by name")
        let ascending = LookTableSort.main.picking(.main).apply(to: ranked)
        try check(ascending.map(\.id) == ["b", "x", "w", "u"], "CPU ascending: lowest first, ties by name, unread still last: \(ascending.map(\.id))")
        let byMemory = LookTableSort.main.picking(.last)
        try check(byMemory.apply(to: ranked).map(\.id) == ["x", "w", "b", "u"], "last column descending, unread last")
        try check(byMemory.picking(.last).apply(to: ranked).map(\.id) == ["b", "w", "x", "u"], "and ascending, unread last")

        let one = row("agent:300:1", "Claude Code · tinysift", cpu: 2, memory: 1), two = row("agent:301:1", "Claude Code · tinysift", cpu: 3, memory: 1)
        let byName = LookTableSort.main.picking(.name)
        try check(byName.apply(to: [one, two]).map(\.id) == byName.apply(to: [two, one]).map(\.id), "two sessions of one name keep one order")
        let reversed = byName.picking(.name)
        try check(reversed.apply(to: [one, two]).map(\.id) == reversed.apply(to: [two, one]).map(\.id), "Z to A too")
        let sameMemory = byMemory.apply(to: [one, two]).map(\.id)
        try check(sameMemory == byMemory.apply(to: [two, one]).map(\.id), "equal last figures keep one order")
    }

    // MARK: 6. Focus

    /// Hypothesis 6, settled: each row reports its own focus change, so moving from row to row can report the loss first. With the old
    /// rule the set was empty for that instant, the hold ended and re-took the live order. Now an empty set ends it only once settled.
    private static func focusMovingRowToRowKeepsTheHold() throws {
        let first = ["a", "b", "c"], live = ["c", "b", "a"]
        let held = LookRowHold().focusing(["a"], settled: false, shown: first)
        try check(held.isHolding && held.shown(live) == first, "a focused row holds the order")
        // The old rule, to show the case is real: the loss first released, the gain re-took the live order.
        let old = held.removing(.focus).adding(.focus, shown: live)
        try check(old.shown(live) == live, "the old rule let the rows jump between the two reports")

        // The loss reported first, then the gain, then the run loop turns.
        let lost = held.focusing([], settled: false, shown: live)
        try check(lost.shown(live) == first, "the loss alone does not let go")
        let moved = lost.focusing(["b"], settled: false, shown: live)
        try check(moved.focusing(["b"], settled: true, shown: live).shown(live) == first, "loss then gain: the order holds")
        // The gain reported first, then the loss.
        let both = held.focusing(["a", "b"], settled: false, shown: live)
        try check(both.focusing(["b"], settled: false, shown: live).shown(live) == first, "gain then loss: the order holds")
        // Focus leaves the table: once settled the order catches up.
        let left = held.focusing([], settled: false, shown: live)
        try check(!left.focusing([], settled: true, shown: live).isHolding, "focus gone and settled: the hold ends")
        try check(LookRowHold().adding(.pointer, shown: first).focusing([], settled: true, shown: live).reasons == [.pointer],
                  "settling with no focus leaves the pointer's hold alone")
    }

    // MARK: 7. Deactivating

    /// Hypothesis 7: `onHover` may report no exit while the app is inactive (Reveal in Finder, Cmd-Tab, Cmd-H), so the pointer's reason
    /// stuck. The table now lets go when the window stops reading the pointer, as the live dot stops.
    private static func theWindowLettingGoEndsThePointerHold() throws {
        let first = ["a", "b"], live = ["b", "a"]
        let pointer = LookRowHold().adding(.pointer, shown: first)
        try check(!LookRowHold.pointerCounts(visible: true, active: false) && !LookRowHold.pointerCounts(visible: false, active: true),
                  "an inactive app or a hidden window does not count the pointer")
        try check(LookRowHold.pointerCounts(visible: true, active: true), "an active, visible window does")
        try check(!pointer.windowLetGo().isHolding && pointer.windowLetGo().shown(live) == live, "the pointer's hold ends; rows catch up")
        let focused = pointer.adding(.focus, shown: first).windowLetGo()
        try check(focused.reasons == [.focus] && focused.shown(live) == first, "a focus or menu hold stays")
    }

    // MARK: 8. VoiceOver

    /// The review: `accessibilityLabel("Range")` on the steps' container without `.contain` named every step `Range`. Each step now
    /// speaks its own name; a dimmed one adds `unavailable` and when it opens.
    private static func aDimmedStepSaysWhenItOpens() throws {
        let open = LookKeyboard.spoken(title: LookRange.quarter.title, enabled: true, opens: LookRange.quarter.opensAfter)
        try check(open.label == "15m" && open.hint == nil, "an open step reads its own name: \(open.label)")
        let dimmed = LookKeyboard.spoken(title: LookRange.sixHours.title, enabled: false, opens: LookRange.sixHours.opensAfter)
        try check(dimmed.label == "6h, unavailable" && dimmed.hint == "Available after 1 hour of running",
                  "a dimmed step says it is unavailable and when it opens: \(dimmed.label), \(dimmed.hint ?? "")")
    }

    // MARK: 9. Recording

    /// The review: `lookTrackedRows` found the sessions again on every window sample though the sample had just found them. It is kept
    /// on every page (the CPU page draws five minutes the moment it opens) and reuses the sample's sessions.
    private static func theCPUPageReusesTheSamplesSessions() throws {
        let (groups, _, sessions) = read()
        let state = AppState()
        let tracked = state.lookTrackedRows(apps: groups, sessions: sessions).map(\.id)
        try check(Set(sessions.map(\.usage.id)).isSubset(of: tracked), "the sample's sessions are recorded as given")
        try check(tracked.contains("name:node") && tracked.contains("name:kernel_task"), "folded background rows are recorded: \(tracked)")
        try check(!state.lookTrackedRows(apps: groups).contains { $0.id.hasPrefix("agent:") }, "without them the state's own (none here) are used")
    }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw CheckFailure(message: "expected \(what)") }
        return value
    }

    /// A session's row on Overview, CPU or Memory opens the session panel Agents draws, on the page the row is on: the screen stays,
    /// the panel is bound to the session's root, a second click reopens nothing, and an app's row switches back to the app's panel.
    private static func aSessionRowOpensItsPanelInPlace() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        defer { state.stop() }
        let busy = ResourceHistoryTests.process(7, name: "claude", cpu: 30)
        await engine.next(.success(ResourceHistoryTests.snapshot(10, [busy, ResourceHistoryTests.process(1)], cpu: 40, used: 500)))
        state.readsAgents = true
        state.requestRefresh()
        await state.waitForRefresh()
        let session = try unwrap(state.agentSessions.first, "one session")
        let ranked = LookTableRows.ranked(groups: state.groups, sessions: state.agentSessions)
        guard case .session(let target) = LookTableActions.target(of: session.usage.id, groups: ranked, sessions: state.agentSessions) else {
            throw CheckFailure(message: "the session's row targets its session")
        }
        state.screen = .memory
        var selection = StatsDetailSelection()
        try check(selection.choose(session: target, in: state), "a session's row opens a panel")
        try check(state.screen == .memory && state.agentsOpening == nil, "the page stays: nothing sends the user to Agents")
        try check(selection.session?.id == session.id && selection.opened == nil && selection.tile == session.usage.id && state.detailBound == session.root,
                  "the panel is the session's, bound to its root")
        let owner = state.detailOwner
        try check(!selection.choose(session: target, in: state) && state.detailOwner == owner, "a click on the open row reopens nothing")
        let board = AgentsBoardModel(state.agentsBoardInputs(held: nil, pinned: target, locked: false, now: Date()))
        let panel = try unwrap(state.agentsSessionPanel(board, id: session.id, now: Date()), "the page draws the panel Agents draws")
        try check(panel.subject == .session(session.id) && panel.bound == session.root, "the panel names the session and its root")
        let app = try unwrap(ranked.first { $0.id != session.usage.id }, "an app row")
        try check(selection.choose(app, in: state) && selection.session == nil && selection.opened?.id == app.id, "an app's row switches to the app's panel")
        selection.close(in: state)
        try check(!selection.isOpen && state.detailOwner == nil, "closing clears the panel")
    }
}
