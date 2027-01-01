import Foundation
import TinyEngine

/// The board's Login Items sheet (spec 2026-12-13-widget-board, D94, D104, D108, D150, D201, D242 to D248; `BoardLoginItemsSheet`): the
/// head counts what is on of what starts on its own, in three parts; the two groups are flat lists in the page's order; a row leads with
/// its app's name (D364), its identifier in the tooltip, with when it starts and `Running` in columns; the result line keeps Undo with no × until the next Refresh or switch;
/// the states with no list say the page's words; and every way in opens the sheet, never D68's toast. `FakeLoginItemsEngine` stands in
/// for core: nothing on this Mac is read or switched.
@MainActor enum BoardLoginItemsSheetTests {
    static func run() async throws {
        try await theCardCountsWhatStartsOnItsOwn()
        try await theGroupsAreFlatInThePagesOrder()
        try aRowSaysItsAppItsPieceAndWhenItStarts()
        try identifiersReadAsNames()
        try await theResultLineKeepsUndoWithNoDismiss()
        try await aRefreshEndsTheLineButNotAChangesOwn()
        try await theStatesWithNoListSayThePagesWords()
        try await everyWayInOpensTheSheetAndSwitchesNothing()
        print("PASS: 8 board Login Items sheet checks (the head's on of total and its three parts, two flat groups in the page's order "
              + "with ten rows before Show N more, a row's app, piece, start, Running and warnings, identifiers read as names, the result line's Undo with no ×, "
              + "a Refresh ending the line but not a change's own, the words with no list, every way in opening the sheet with no toast)")
    }

    private static func loaded(_ items: [FfiLoginItem] = LoginItemsTests.fixture) async -> (LoginItemsState, FakeLoginItemsEngine, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-board-login-\(UUID().uuidString)")
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: directory))
        let engine = FakeLoginItemsEngine(items: items)
        let state = LoginItemsState(engine: engine, actions: actions)
        state.openSystemSettings = {}
        await state.refresh()?.value
        return (state, engine, directory)
    }

    /// The fixture as core reads it after `ids` were turned off: the fake's report never follows its own changes.
    private static func turnedOff(_ ids: Set<String>) -> [FfiLoginItem] {
        LoginItemsTests.fixture.map { item in
            guard ids.contains(item.id) else { return item }
            var off = item
            off.enabled = false
            off.pid = nil
            return off
        }
    }

    private static func list(_ state: LoginItemsState, now: Date = Date()) throws -> BoardLoginItemsSheet.List {
        guard case .list(let list) = BoardLoginItemsSheet.make(items: state, now: now).body else { throw CheckFailure(message: "no list") }
        return list
    }

    private static func theCardCountsWhatStartsOnItsOwn() async throws {
        let (state, _, folder) = await loaded()
        defer { try? FileManager.default.removeItem(at: folder) }
        let readAt = try unwrap(state.readAt, "a read")
        let sheet = BoardLoginItemsSheet.make(items: state, now: readAt.addingTimeInterval(125))
        try check(sheet.caption == "Checked 2 minutes ago", "the header says when the list was read and holds no figure: \(sheet.caption)")
        let card = try list(state).summary
        try check(card.figure == "9" && card.figure == "\(state.rows.filter(\.on).count)",
                  "the card's figure is the items on, the figure the tile writes: \(card.figure)")
        try check(card.counts == "on, of 10" && card.running == "3 running now", "what the figure counts: \(card.counts)")
        try check(card.parts.map(\.name) == ["Running now", "Waiting", "Off"] && card.parts.map(\.count) == [3, 6, 1],
                  "one bar of three parts, the page's three counts: \(card.parts.map(\.count))")
        try check(card.parts.map(\.fill) == [.running, .waiting, .off], "each part its own fill, running the green of its dot")
        try check(card.spoken.contains("Running now 3") && card.spoken.contains("Off 1"), "VoiceOver reads the parts: \(card.spoken)")
    }

    private static func theGroupsAreFlatInThePagesOrder() async throws {
        let (state, _, folder) = await loaded()
        defer { try? FileManager.default.removeItem(at: folder) }
        let groups = try list(state).groups
        try check(groups.map(\.title) == ["Open at login", "In the background"], "two groups: \(groups.map(\.title))")
        try check(groups[0].rows.map(\.id) == ["login:better", "login:zen"] && groups[0].figure == "2",
                  "Open at login by name")
        try check(groups[1].rows.map(\.id) == ["gui:alt", "gui:g1", "system:g2", "system:sock", "system:dock", "system:px", "gui:cc", "gui:scout"],
                  "In the background flat, by owner with gone and unknown last, no owner's sub-header: \(groups[1].rows.map(\.id))")
        try check(groups[1].figure == "8", "the group counts its items")
        // Twelve agents of one owner: the view lists ten, then `Show 2 more` (D108); the logic keeps every row for it.
        let many = (0..<12).map { LoginItemsTests.item("gui:m\($0)", "helper-\($0 < 10 ? "0" : "")\($0)", owner: LoginItemsTests.owner("Many")) }
        let (crowded, _, other) = await loaded(many)
        defer { try? FileManager.default.removeItem(at: other) }
        let background = try list(crowded).groups
        try check(background.count == 1 && background[0].rows.count == 12 && BoardLoginItemsSheet.rowLimit == 10
                  && BoardLoginItemsSheet.more(background[0].rows.count - BoardLoginItemsSheet.rowLimit) == "Show 2 more",
                  "ten rows, then `Show 2 more` with no size")
    }

    private static func aRowSaysItsAppItsPieceAndWhenItStarts() throws {
        func row(_ item: FfiLoginItem) -> BoardLoginItemsSheet.Row { .of(LoginItemRow(item)) }
        let updater = row(LoginItemsTests.item("gui:g1", "Google Updater", owner: LoginItemsTests.owner("Google Chrome")))
        try check(updater.name == "Google Chrome" && updater.part == "Google Updater" && updater.starts == "At login" && !updater.running
                  && updater.warning == nil && updater.note == nil, "the app leads and its piece follows: \(updater)")
        try check(updater.whole == "Google Updater\ntest.Google Updater", "the tooltip has the item's own name and label: \(updater.whole)")
        let alt = row(LoginItemsTests.item("gui:alt", "AltTab", pid: 11))
        try check(alt.name == "AltTab" && alt.part == nil && alt.running, "an item that is its own app says its name once, and Running: \(alt)")
        let gone = row(LoginItemsTests.item("gui:lt", "LogiTuneAgent", owner: LoginItemsTests.owner("LogiTune", .gone)))
        try check(gone.name == "LogiTune" && gone.warning == "App is gone" && gone.note == nil, "a gone app's switchable item warns")
        let goneDaemon = row(LoginItemsTests.item("system:dock", "com.docker.vmnetd", owner: LoginItemsTests.owner("Docker", .gone), control: .admin))
        try check(goneDaemon.name == "Docker" && goneDaemon.part == "vmnetd" && goneDaemon.warning == nil && goneDaemon.note == "App is gone"
                  && goneDaemon.lock == .admin && goneDaemon.lockedHelp != nil,
                  "a gone app's locked daemon is a quiet note, and its switch says why it is locked")
        let unknown = row(LoginItemsTests.item("gui:cc", "dev.fixture.ccblocks", owner: LoginItemsTests.owner(nil, .unknown)))
        try check(unknown.name == "ccblocks" && unknown.part == nil && unknown.note == "No app owns it" && !unknown.named
                  && unknown.whole.hasPrefix("dev.fixture.ccblocks"), "no owner: its own name, a quiet note and the question-mark logo: \(unknown)")
        let off = row(LoginItemsTests.item("gui:scout", "tool-scout", owner: LoginItemsTests.owner(nil, .unknown), on: false))
        try check(off.starts == "Off" && !off.on, "an item off says Off where it would say when it starts")
        let unreadable = row(LoginItemsTests.item("gui:bad", "Broken", control: .unreadable))
        try check(unreadable.note == "Can’t read this item", "an unreadable item says so")
        var signed = LoginItemRow(LoginItemsTests.item("gui:x", "Unsigned"))
        signed.notAppleSigned = true
        try check(BoardLoginItemsSheet.Row.of(signed).warning == "Not signed by Apple", "a com.apple item Apple did not sign warns")
        var unchecked = LoginItemRow(LoginItemsTests.item("gui:y", "Mine"))
        unchecked.unchecked = true
        try check(BoardLoginItemsSheet.Row.of(unchecked).note == "Not checked" && BoardLoginItemsSheet.Row.of(unchecked).warning == nil,
                  "an item whose signature was not judged says so, with no warning")
        try check(alt.spoken == "AltTab, At login, Running, test.AltTab", "VoiceOver reads the columns, then its label: \(alt.spoken)")
        // Core names a launch item by its label: the tooltip says the program, else the plist, after it.
        var ghub = LoginItemsTests.item("gui:ghub", "com.logi.ghub", owner: LoginItemsTests.owner("Logitech G HUB"))
        ghub.label = "com.logi.ghub"
        ghub.program = "/Applications/lghub.app/Contents/MacOS/lghub_agent"
        ghub.plistPath = "/Library/LaunchAgents/com.logi.ghub.plist"
        try check(row(ghub).whole == "com.logi.ghub\n/Applications/lghub.app/Contents/MacOS/lghub_agent", "the label, then the program: \(row(ghub).whole)")
        ghub.program = nil
        try check(row(ghub).whole == "com.logi.ghub\n/Library/LaunchAgents/com.logi.ghub.plist", "with no program, the plist path: \(row(ghub).whole)")
        ghub.plistPath = nil
        try check(row(ghub).name == "Logitech G HUB" && row(ghub).part == nil && LoginItemRow(ghub).said == "Logitech G HUB", "a label that only repeats the app")
    }

    /// Labels as apps write them, and names no word can be taken from.
    private static func identifiersReadAsNames() throws {
        for (label, owner, part) in [("com.apphousekitchen.aldente-pro-setapp.helper", "AlDente Pro", "helper"), ("com.lwouis.alt-tab-macos", "AltTab", nil),
                                     ("com.google.GoogleUpdater.wake.system", "GoogleUpdater", "wake.system"), ("com.logi.dev-mgr", "Logi Options+", "dev-mgr"),
                                     ("com.logi.optionsplus.updater", "Logi Options+", "updater"), ("com.logi.ghub.updater", "Logitech G HUB", "updater"),
                                     ("com.paintbox.PaintBox.Daemon", "PaintBox", "Daemon"), ("Google Updater", "Google Chrome", "Google Updater"),
                                     ("alttab", "AltTab", nil), ("com.spotify.client", "Spotify", nil), ("com.spotify.client.startuphelper", "Spotify", "startuphelper"),
                                     ("com.docker", "Docker", nil), ("/usr/local/bin/tool", "Tool", "/usr/local/bin/tool")] as [(String, String, String?)] {
            try check(ReadableName.part(of: label, owner: owner) == part, "\(label) of \(owner): \(ReadableName.part(of: label, owner: owner) ?? "nil")")
        }
        for (name, short) in [("com.acme.paint-tools-app", "paint-tools-app"), ("com.raycast", "raycast"), ("homebrew.mxcl.redis", "redis"),
                              ("com.acme.paint.helper", "paint.helper"), ("Paint", "Paint"), ("Notes.app", "Notes.app"), ("My App 2.0", "My App 2.0"),
                              ("com.spotify.client", "spotify.client"), ("us.zoom.xos", "zoom.xos"), ("com.acme.helper", "acme.helper"),
                              ("Acme.Paint.2024", "Acme.Paint.2024"), ("com..odd", "com..odd"), ("", "")] {
            try check(ReadableName.short(name) == short, "\(name): \(ReadableName.short(name))")
        }
        // Two of one app that read alike say which is which.
        let twins = ["com.acme.paint", "com.acme.Paint"].enumerated().map { index, label in
            LoginItemRow(LoginItemsTests.item("gui:t\(index)", label, owner: LoginItemsTests.owner("Paint")))
        }
        let rows = BoardLoginItemsSheet.groups(LoginItemsPage(rows: twins))[0].rows
        try check(Set(rows.compactMap(\.part)) == ["com.acme.paint", "com.acme.Paint"], "rows alike give their whole name: \(rows.map(\.part))")
    }

    private static func theResultLineKeepsUndoWithNoDismiss() async throws {
        let (state, engine, folder) = await loaded()
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = try list(state).result
        try check(before == nil, "no line before a switch")
        engine.hold()
        let task = state.toggle("gui:alt")
        let pending = try unwrap(try list(state).result, "the pending line")
        try check(pending.mark == .running && !pending.dismissable && !pending.undo && pending.title == "Turning off AltTab…",
                  "while the change runs the line spins and has no ×")
        engine.release()
        await task?.value
        let done = try unwrap(try list(state).result, "the done line")
        try check(done.undo && !done.dismissable && done.mark == .symbol("checkmark") && done.title == "AltTab is off and stopped.",
                  "done offers Undo and no ×, so a dismiss never drops Undo (D104)")
        await state.undo()?.value
        let back = try unwrap(try list(state).result, "the Undo line")
        try check(back.title == "AltTab is on again." && !back.undo && back.dismissable, "Undo turns it back on; that line has a ×")
        _ = state.toggle("system:g2")
        let locked = try unwrap(try list(state).result, "the locked press's line")
        try check(locked.opensSettings && locked.dismissable && locked.mark == .symbol("info.circle") && engine.calls == ["off gui:alt", "on gui:alt"],
                  "a locked press runs nothing and offers Open Login Items, with a ×")
        state.dismissNotice()
        let after = try list(state).result
        try check(after == nil, "the × ends a line without Undo")
    }

    private static func aRefreshEndsTheLineButNotAChangesOwn() async throws {
        let (state, engine, folder) = await loaded()
        defer { try? FileManager.default.removeItem(at: folder) }
        await state.toggle("gui:alt")?.value
        try check(state.notice?.undoID == "gui:alt", "Undo stands after the switch")
        engine.set(items: turnedOff(["gui:alt"]))
        await state.refresh()?.value
        try check(state.notice == nil && engine.reads == 2, "Refresh reads again and ends the line and its Undo, as a new scan does (D246)")
        try check(state.rows.first { $0.id == "gui:alt" }?.on == false, "the switch stays the way back")
        // A Refresh asked during a change waits for it; the read it waited for keeps the change's line, warnings and all.
        engine.hold()
        let task = state.toggle("gui:g1")
        try check(state.refresh() == nil, "a Refresh during a change waits for it")
        engine.set(items: turnedOff(["gui:alt", "gui:g1"]), warnings: ["launchctl print system failed (exit 1)"])
        engine.release()
        await task?.value
        for _ in 0..<50 where engine.reads < 3 || state.isReading { try await Task.sleep(for: .milliseconds(10)) }
        let kept = try unwrap(try list(state).result, "the change's line")
        try check(engine.reads == 3 && state.notice?.undoID == "gui:g1" && kept.undo && !kept.dismissable,
                  "the read it waited for keeps the change's own line and Undo over a read warning: \(String(describing: state.notice))")
        // An item its app turned back on reads on: its line keeps its words but has nothing to undo, so it takes a ×.
        engine.set(items: turnedOff(["gui:alt"]))
        engine.hold()
        let third = state.toggle("login:zen")
        try check(state.refresh() == nil, "a Refresh waits for this change too")
        engine.release()
        await third?.value
        for _ in 0..<50 where engine.reads < 4 || state.isReading { try await Task.sleep(for: .milliseconds(10)) }
        let back = try unwrap(try list(state).result, "the line after the item came back on")
        try check(state.notice?.undoID == "login:zen" && state.rows.first { $0.id == "login:zen" }?.on == true && !back.undo && back.dismissable,
                  "Undo shows only while its item reads off; the line then has a ×")
    }

    private static func theStatesWithNoListSayThePagesWords() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-board-login-states-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: directory))
        let engine = FakeLoginItemsEngine(items: [])
        let state = LoginItemsState(engine: engine, actions: actions)
        try check(BoardLoginItemsSheet.make(items: state, now: Date()).body == .message(.init(title: "Reading…", spinning: true)),
                  "before the first read the sheet says it reads")
        engine.readError = .Busy
        await state.refresh()?.value
        guard case .message(let failed) = BoardLoginItemsSheet.make(items: state, now: Date()).body else { throw CheckFailure(message: "a failed read") }
        try check(failed.title == LoginItemsCopy.readFailedTitle && failed.retries && failed.text == ActionCopy.describe(FfiError.Busy),
                  "a failed first read says why in the code's words and offers Try Again (D150)")
        engine.readError = nil
        await state.refresh()?.value
        try check(BoardLoginItemsSheet.make(items: state, now: Date()).body
                  == .message(.init(title: "Nothing starts on its own", text: LoginItemsCopy.emptyLine)), "nothing starts on its own")
    }

    private static func everyWayInOpensTheSheetAndSwitchesNothing() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-board-login-state-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let engine = FakeLoginItemsEngine(items: LoginItemsTests.fixture)
        let state = AppState(loginItemsEngine: engine, markerDirectory: directory)
        state.openDiskSheet()
        state.boardFollow(.largeFiles)
        state.screen = .loginItems
        try check(state.screen == .overview && state.boardSheet == .loginItems && state.boardTrail.isEmpty && state.actions.notice == nil,
                  "the tile and Search open the sheet as a new trail, with no toast: \(String(describing: state.boardSheet))")
        try check(engine.calls.isEmpty && engine.reads == 0, "opening it switches nothing and starts no read of its own (D94)")
        state.boardSheet = nil
        state.openFromPopoverBoard(.screen(.loginItems))
        try check(state.boardSheet == .loginItems && state.actions.notice == nil, "the menu bar popover's tile opens it too")
        state.boardFollow(.largeFiles)
        try check(state.boardCrumb(now: Date()).map(\.name) == ["Login Items"], "a sheet opened from it names it in the crumb")
        // The result line lives in the window's state: closing the sheet and opening it again keeps its Undo (D104).
        await state.loginItems.refresh()?.value
        state.screen = .loginItems
        await state.loginItems.toggle("gui:alt")?.value
        state.boardSheet = nil
        state.screen = .loginItems
        try check(state.boardSheet == .loginItems && state.loginItems.notice?.undoID == "gui:alt" && engine.calls == ["off gui:alt"],
                  "a close and a reopen keep the line and its Undo")
        // The tile opens the sheet while it has a count, and its reason popover while the list is unavailable (D150).
        let tiles = BoardApps(installed: .count(1), updates: nil, loginItemsOn: .count(9)).tiles
        let failed = BoardApps(installed: .count(1), updates: nil, loginItemsOn: .failed).tiles
        try check(tiles.first { $0.id == "login-items" }?.target == .screen(.loginItems) && failed.first { $0.id == "login-items" }?.target == .reason,
                  "the tile's target is the sheet, or the reason while unavailable")
    }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw CheckFailure(message: "missing \(what)") }
        return value
    }
}
