import Foundation
import ServiceManagement
import TinyEngine

/// Core's Login Items calls, answered from memory: nothing is read from this Mac and nothing is switched. `holdChanges` keeps a switch
/// press waiting until `release()`, so a check can look at the pending state.
final class FakeLoginItemsEngine: LoginItemsEngine, @unchecked Sendable {
    private let lock = NSLock()
    private var report: FfiLoginItemsReport
    private var checks: [FfiLoginItemCheck] = []
    private var answer: (String, LoginItemsState.Direction) -> FfiLoginItemChange
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private(set) var reads = 0
    /// Whether each signature step was a background one, and the items reads leave unopened.
    private(set) var backgroundChecks: [Bool] = []
    var defers: [String] = []
    private(set) var calls: [String] = []
    private var holdChanges = false
    var readError: FfiError?

    func hold() { lock.withLock { holdChanges = true } }

    init(items: [FfiLoginItem]) {
        report = FfiLoginItemsReport(items: items, openAtLoginAvailable: true, warnings: [], deferred: [])
        answer = { id, direction in
            FfiLoginItemChange(id: id, outcome: direction == .off ? .offAndStopped : .on, succeeded: true, enabled: direction == .on,
                               loaded: direction == .on, pid: nil, refusal: nil, detail: nil, recordError: nil)
        }
    }

    func set(items: [FfiLoginItem], available: Bool = true, warnings: [String] = []) {
        lock.withLock { report = FfiLoginItemsReport(items: items, openAtLoginAvailable: available, warnings: warnings, deferred: []) }
    }

    func set(checks: [FfiLoginItemCheck]) { lock.withLock { self.checks = checks } }

    func answer(_ make: @escaping (String, LoginItemsState.Direction) -> FfiLoginItemChange) { lock.withLock { answer = make } }

    /// Lets every held change answer, and the next ones answer at once.
    func release() {
        let held = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            holdChanges = false
            defer { waiting = [] }
            return waiting
        }
        for continuation in held { continuation.resume() }
    }

    func loginItems(startupFiles: Bool) async throws -> FfiLoginItemsReport {
        try lock.withLock {
            reads += 1
            if let readError { throw readError }
            var report = report
            report.deferred = defers
            return report
        }
    }

    func loginItemSignatures(background: Bool) async -> [FfiLoginItemCheck] {
        lock.withLock {
            backgroundChecks.append(background)
            return checks
        }
    }

    func loginItemTurnOff(_ id: String) async throws -> FfiLoginItemChange { await change(id, .off) }

    func loginItemTurnOn(_ id: String) async throws -> FfiLoginItemChange { await change(id, .on) }

    /// What a move answers; the preview it takes is the last one made.
    var moveReport: FfiStartupFilesReport?
    var startupError: (any Error)?
    private(set) var previewed: [[String]] = []
    private(set) var moved: [String] = []

    func loginItemsStartupPreview(_ ids: [String]) async throws -> FfiStartupFilesPreview {
        try lock.withLock {
            if let startupError { throw startupError }
            previewed.append(ids)
            return FfiStartupFilesPreview(previewId: "s\(previewed.count)", files: ids.map { FfiStartupFile(id: $0, app: "Gone", path: "/test/\($0).plist") })
        }
    }

    func loginItemsMoveStartupFiles(_ previewId: String) async throws -> FfiStartupFilesReport {
        try lock.withLock {
            moved.append(previewId)
            if let startupError { throw startupError }
            let results = (previewed.last ?? []).map {
                FfiStartupFileResult(id: $0, path: "/test/\($0).plist", outcome: .movedToTrash, stillLoaded: false)
            }
            return moveReport ?? FfiStartupFilesReport(results: results, movedCount: UInt64(results.count), stopped: nil)
        }
    }

    private func change(_ id: String, _ direction: LoginItemsState.Direction) async -> FfiLoginItemChange {
        lock.withLock { calls.append("\(direction == .off ? "off" : "on") \(id)") }
        // Held under the lock with the check, so a `release()` that comes first is never missed.
        await withCheckedContinuation { continuation in
            let held = lock.withLock { () -> Bool in
                if holdChanges { waiting.append(continuation) }
                return holdChanges
            }
            if !held { continuation.resume() }
        }
        return lock.withLock { answer(id, direction) }
    }
}

private final class OwnLoginItem: LoginItem {
    var status: SMAppService.Status = .enabled
    var nextRegisterStatus: SMAppService.Status = .enabled
    func register() throws { status = nextRegisterStatus }
    func unregister() throws { status = .notRegistered }
}

/// The Login Items page (spec 2026-12-04-login-items-page): every build lists Login Items, the table's order and groups, the
/// hero's counts, a switch press through the app's guard with its pending, done and Undo notices, locked presses, the real state read
/// back, a Refresh during a change, the signature step and TinySift's own row. On `FakeLoginItemsEngine`: nothing real is touched.
@MainActor enum LoginItemsTests {
    static func run() async throws {
        try everyBuildListsLoginItemsRow()
        try theTableGroupsAndOrdersAsTheMock()
        try await turningOffShowsPendingThenDoneWithUndo()
        try await aLockedPressSaysWhyAndRunsNothing()
        try await theSwitchFollowsTheRealStateReadBack()
        try await aRefreshDuringAChangeWaitsAndKeepsTheMarker()
        try await aBusyGuardRefusesVisibly()
        try await tinySiftsOwnRowIsAddedOnce()
        try await aFailedFirstReadIsSaidAndALaterOneKeepsTheList()
        try await onlyTheSheetChecksWhatTheLaunchLeft()
        print(
            "PASS: 10 Login Items checks (listed in every build, groups and order, owner notes, pending/done/Undo, locked press, "
                + "real state read back, Refresh during a change, busy guard, signature step, TinySift's own row, failed reads, launch check)")
    }

    // MARK: Fixtures

    static func owner(_ name: String?, _ state: FfiLoginItemOwnerState = .installed) -> FfiLoginItemOwner {
        FfiLoginItemOwner(state: state, name: name, bundleId: name.map { "test.\($0)" }, appPath: name.map { "/Applications/\($0).app" })
    }

    static func item(_ id: String, _ name: String, kind: FfiLoginItemKind = .launchAgent, owner: FfiLoginItemOwner? = nil,
                     control: FfiLoginItemControl = .switchable, on: Bool = true, pid: UInt32? = nil, tinysift: Bool = false,
                     removable: Bool = false) -> FfiLoginItem {
        FfiLoginItem(id: id, kind: kind, location: kind == .openAtLogin ? .loginItemsList : .userLaunchAgents, domain: kind == .openAtLogin ? .session : .gui,
                     name: name, label: kind == .openAtLogin ? nil : "test.\(name)", plistPath: nil, program: nil,
                     appPath: kind == .openAtLogin ? "/Applications/\(name).app" : nil, owner: owner ?? Self.owner(name), start: .atLogin,
                     keepAlive: false, enabled: on, loaded: on, pid: pid, control: control, unreadable: control == .unreadable ? "mode 600" : nil,
                     notAppleSigned: false, signatureChecked: false, runsAppExecutable: false, turnedOffByTinysift: false, turnedBackOn: false,
                     isTinysift: tinysift, removable: removable)
    }

    static let fixture: [FfiLoginItem] = [
        item("login:zen", "Zen", kind: .openAtLogin, pid: nil),
        item("login:better", "BetterDisplay", kind: .openAtLogin, pid: 10),
        item("gui:alt", "AltTab", pid: 11),
        item("gui:g1", "Google Updater", owner: owner("Google Chrome")),
        item("system:g2", "Google Updater for all users", owner: owner("Google Chrome"), control: .admin),
        item("system:dock", "com.docker.vmnetd", owner: owner("Docker", .gone), control: .admin, pid: 12),
        item("system:sock", "com.docker.socket", owner: owner("Docker", .gone), control: .admin),
        item("system:px", "Proxyman helper", owner: owner("Proxyman", .gone), control: .admin),
        item("gui:cc", "ccblocks", owner: owner(nil, .unknown)),
        item("gui:scout", "tool-scout", owner: owner(nil, .unknown), on: false),
    ]

    private static func state(_ engine: FakeLoginItemsEngine) -> (LoginItemsState, ActionState) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-login-items-\(UUID().uuidString)")
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: directory))
        let state = LoginItemsState(engine: engine, actions: actions)
        state.openSystemSettings = {}
        return (state, actions)
    }

    private static func loaded(_ items: [FfiLoginItem] = fixture) async -> (LoginItemsState, ActionState, FakeLoginItemsEngine) {
        let engine = FakeLoginItemsEngine(items: items)
        let (state, actions) = state(engine)
        await state.refresh()?.value
        return (state, actions, engine)
    }

    private static func row(_ state: LoginItemsState, _ id: String) -> LoginItemRow? { state.rows.first { $0.id == id } }

    // MARK: Checks

    private static func everyBuildListsLoginItemsRow() throws {
        try check(NavigationSections.listed.contains(.loginItems) && NavigationSections.listed.contains(.duplicates), "every build's sidebar lists Login Items and Duplicates")
        try check(AppState.Screen.listed.contains(.loginItems), "and its search lists the page")
        let development = NavigationSections.sections(developmentPages: true)
        try check(development.last?.title == NavigationSections.cleanTitle
                  && development.last?.screens == [.smartClean, .largeFiles, .duplicates, .projects, .browsers, .storage, .loginItems],
                  "Login Items sits last in CLEAN, after Storage (D7)")
        try check(AppState.Screen.loginItems.title == "Login Items", "the row and the page read Login Items (D1)")
        try check(SceneSurface.window(.loginItems).unreachable == nil, "its scenes draw a page the app reaches")
    }

    private static func theTableGroupsAndOrdersAsTheMock() throws {
        let page = LoginItemsPage(rows: fixture.map { LoginItemRow($0) })
        try check(page.total == 10 && page.on == 9 && page.running == 3 && page.waiting == 6 && page.off == 1,
                  "the hero counts on, running, waiting and off (\(page.on), \(page.running), \(page.waiting), \(page.off))")
        let ids = page.lines.map(\.id)
        let expected = ["group:0", "login:better", "login:zen", "group:1", "gui:alt", "owner:test.Google Chrome", "gui:g1", "system:g2",
                        "owner:test.Docker", "system:sock", "system:dock", "system:px", "owner:unknown", "gui:cc", "gui:scout"]
        try check(ids == expected, "Open at login by name; owners by name, gone and unknown last, one-item owners as rows: \(ids)")
        try check(page.lines.contains(.group(.background, count: 8, locked: 4)), "In the background counts its items and its locked ones")
        guard case .owner(let docker) = page.lines[8] else { throw CheckFailure(message: "Docker is a sub-header") }
        try check(docker.state == .gone && !docker.actionable, "a gone owner over locked items alone is not a warning")
        let off = page.rows.first { $0.id == "gui:scout" }
        try check(off?.on == false && LoginItemsCopy.starts(.atLogin, on: false) == "Off", "an item off when read is drawn off in place")
    }

    private static func turningOffShowsPendingThenDoneWithUndo() async throws {
        let (state, actions, engine) = await loaded()
        engine.hold()
        let task = state.toggle("gui:alt")
        try check(state.changing["gui:alt"] == .off && actions.isRunning, "the press claims the app's guard and marks the row")
        try check(state.notice?.running == true && state.notice?.text == "Turning off AltTab…", "the pending toast names the item")
        try check(row(state, "gui:alt")?.running == true, "the row keeps Running until the result")
        try check(state.toggle("gui:alt") == nil, "one change at a time per item")
        engine.release()
        await task?.value
        try check(!actions.isRunning && state.changing.isEmpty, "the guard and the marker go when the change ends")
        try check(row(state, "gui:alt")?.on == false && row(state, "gui:alt")?.running == false, "the row reads back off and stopped")
        try check(state.notice?.text == "AltTab is off and stopped." && state.notice?.undoID == "gui:alt", "done says so and offers Undo")
        try check(state.sidebarFigure == String(state.rows.count), "the sidebar counts the items the page lists")
        await state.undo()?.value
        try check(row(state, "gui:alt")?.on == true && state.notice?.text == "AltTab is on again." && state.notice?.undoID == nil,
                  "Undo turns it on through the same path")
        try check(engine.calls == ["off gui:alt", "on gui:alt"], "core ran one turn off and one turn on")
        await state.toggle("login:zen")?.value
        try check(state.notice?.text == "Zen is off and stopped.", "the fake's outcome words an app")
        engine.answer { id, _ in
            FfiLoginItemChange(id: id, outcome: .off, succeeded: true, enabled: false, loaded: false, pid: nil, refusal: nil, detail: nil, recordError: nil)
        }
        await state.toggle("login:better")?.value
        try check(state.notice?.text == "BetterDisplay won’t open at login.", "an app that opens at login says it won’t")
    }

    /// D268: the launch checks in the background; opening the sheet checks once what that left, and never reads the list again (D94).
    private static func onlyTheSheetChecksWhatTheLaunchLeft() async throws {
        func settle(_ engine: FakeLoginItemsEngine, checks: Int) async throws {
            for _ in 0..<500 where engine.backgroundChecks.count < checks { try await Task.sleep(for: .milliseconds(2)) }
        }
        let engine = FakeLoginItemsEngine(items: fixture)
        engine.defers = ["login:zen"]
        let (state, _) = state(engine)
        state.readIfNeeded()
        try await settle(engine, checks: 1)
        try check(engine.backgroundChecks == [true], "launch checks in the background: \(engine.backgroundChecks)")
        await state.sheetOpened()?.value
        try check(engine.backgroundChecks == [true, false] && engine.reads == 1, "the sheet checks what launch left: \(engine.backgroundChecks)")
        try check(row(state, "login:zen")?.name == "Zen", "with no answer the row stays as listed")
        try check(row(state, "login:zen")?.unchecked == true && row(state, "login:better")?.unchecked == false, "and only it is unchecked")
        func zen(checked: Bool) -> FfiLoginItemCheck {
            FfiLoginItemCheck(id: "login:zen", checked: checked, apple: false, notAppleSigned: false, teamId: nil,
                              owner: owner("Zen Browser"), pid: 9)
        }
        engine.set(checks: [zen(checked: false)])
        await state.sheetOpened()?.value
        try check(engine.backgroundChecks == [true, false, false], "an item with no verdict is checked at the next opening")
        try check(row(state, "login:zen")?.name == "Zen Browser" && row(state, "login:zen")?.running == true, "the opened app’s name and process show")
        engine.set(checks: [zen(checked: true)])
        await state.sheetOpened()?.value
        try check(state.sheetOpened() == nil && engine.backgroundChecks.count == 4, "judged once, a later opening checks nothing new")

        let early = FakeLoginItemsEngine(items: fixture)
        early.defers = ["login:zen"]
        let (racing, _) = Self.state(early)
        racing.readIfNeeded()
        racing.sheetOpened()
        try await settle(early, checks: 2)
        try check(early.backgroundChecks == [true, false] && early.reads == 1, "a sheet opened during the launch read is served by it, other rows first: \(early.backgroundChecks)")

        let plain = FakeLoginItemsEngine(items: fixture)
        let (calm, _) = Self.state(plain)
        calm.readIfNeeded()
        try await settle(plain, checks: 1)
        try check(calm.sheetOpened() == nil && plain.reads == 1, "with nothing left unchecked the sheet runs nothing")
    }

    private static func aLockedPressSaysWhyAndRunsNothing() async throws {
        let (state, actions, engine) = await loaded()
        try check(state.toggle("system:g2") == nil && engine.calls.isEmpty && !actions.isRunning, "a locked switch runs nothing")
        try check(state.notice?.text == "Turn off Google Updater for all users in System Settings. It asks for an administrator."
                  && state.notice?.opensSettings == true, "a daemon's press names the administrator and offers Open Login Items")
        var opened = false
        state.openSystemSettings = { opened = true }
        state.openLoginItems()
        try check(opened && state.notice == nil, "Open Login Items opens System Settings and closes the toast")
        try check(LoginItemsCopy.lockedHelp(.systemSettings).hasSuffix("System Settings shows its current state."),
                  "a locked tooltip ends with what System Settings shows")
        let unavailable = LoginItemRow(item("login:a", "A", kind: .openAtLogin), listAvailable: false)
        try check(unavailable.lock == .listUnavailable, "without the Open at Login list its switches lock")
        try check(LoginItemsCopy.lockedPress("Daemon", lock: .admin, on: false) == "Change Daemon in System Settings. It asks for an administrator.",
                  "an already-off locked item says Change rather than Turn off")
    }

    private static func theSwitchFollowsTheRealStateReadBack() async throws {
        let (state, _, engine) = await loaded()
        engine.answer { id, _ in
            FfiLoginItemChange(id: id, outcome: .offButStillRunning, succeeded: false, enabled: false, loaded: true, pid: 77, refusal: nil,
                               detail: "bootout failed", recordError: nil)
        }
        await state.toggle("gui:alt")?.value
        let alt = row(state, "gui:alt")
        try check(alt?.on == false && alt?.running == true, "a half state draws disabled and still running")
        try check(state.notice?.tone == .warning && state.notice?.undoID != nil
                  && state.notice?.text == "AltTab won’t start next time, but macOS did not stop it. It is still running. Bootout failed.",
                  "its orange toast says the real state and the reason")
        engine.answer { id, direction in
            FfiLoginItemChange(id: id, outcome: .notChanged, succeeded: false, enabled: direction == .off, loaded: false, pid: nil,
                               refusal: nil, detail: nil, recordError: nil)
        }
        await state.toggle("gui:alt")?.value
        try check(row(state, "gui:alt")?.on == false && state.notice?.text == "Couldn’t turn on AltTab. Nothing changed.",
                  "a turn on that failed leaves the switch off with an orange toast")
        engine.answer { id, _ in
            FfiLoginItemChange(id: id, outcome: .unconfirmed, succeeded: false, enabled: false, loaded: false, pid: nil,
                               refusal: nil, detail: nil, recordError: nil)
        }
        await state.toggle("gui:g1")?.value
        try check(row(state, "gui:g1")?.on == true, "an unconfirmed change leaves the row's switch untouched")
        for text in [LoginItemsCopy.emptyLine, LoginItemsCopy.lockedHelp(.admin), LoginItemsCopy.turnedBackOn] {
            try check(!text.contains("—"), "no em dash in product copy")
        }
    }

    private static func aRefreshDuringAChangeWaitsAndKeepsTheMarker() async throws {
        let (state, _, engine) = await loaded()
        engine.hold()
        let task = state.toggle("gui:alt")
        try check(state.refresh() == nil && engine.reads == 1, "a Refresh during a change waits: core's gate refuses a read beside a write")
        try check(state.changing["gui:alt"] == .off, "the in-flight row keeps its marker")
        engine.release()
        await task?.value
        for _ in 0..<50 where engine.reads < 2 || state.isReading { try await Task.sleep(for: .milliseconds(10)) }
        try check(engine.reads == 2, "the waiting Refresh reads once the change ends")
    }

    private static func aBusyGuardRefusesVisibly() async throws {
        let (state, actions, engine) = await loaded()
        let other = UUID()
        _ = actions.beginTracked(other, summary: "Clean")
        try check(state.toggle("gui:alt") == nil && engine.calls.isEmpty, "another write holds the guard: nothing is sent")
        try check(state.notice?.text == ActionCopy.busy.text, "and the toast says why")
        actions.endTracked(other)
    }

    private static func tinySiftsOwnRowIsAddedOnce() async throws {
        let (state, actions, engine) = await loaded()
        let own = OwnLoginItem()
        state.ownItem = LaunchAtLogin(item: own)
        try check(state.rows.filter(\.isTinySift).count == 1 && row(state, LoginItemsState.ownID)?.lock == nil,
                  "TinySift's own item is listed, switchable")
        await state.toggle(LoginItemsState.ownID)?.value
        try check(own.status == .notRegistered && row(state, LoginItemsState.ownID)?.on == false && !actions.isRunning,
                  "its switch is the same setting as Settings › General, through the guard")
        try check(state.notice?.undoID == LoginItemsState.ownID, "and it has Undo")
        try check(engine.calls.isEmpty, "core is not asked to switch it")
        own.nextRegisterStatus = .requiresApproval
        await state.toggle(LoginItemsState.ownID)?.value
        try check(row(state, LoginItemsState.ownID)?.lock == .needsApproval
                  && state.notice?.tone == .warning && state.notice?.opensSettings == true && state.notice?.undoID == nil,
                  "turning TinySift on when macOS requires approval warns and offers Open Login Items")
        engine.set(items: fixture + [item("login:tiny", "TinySift", kind: .openAtLogin, tinysift: true)])
        await state.refresh()?.value
        try check(state.rows.filter(\.isTinySift).count == 1 && row(state, LoginItemsState.ownID) == nil,
                  "when core lists TinySift itself, its row is not drawn twice")
        await state.toggle("login:tiny")?.value
        try check(engine.calls == ["off login:tiny"],
                  "a core-discovered TinySift item switches through core, not SMAppService")
    }

    private static func aFailedFirstReadIsSaidAndALaterOneKeepsTheList() async throws {
        let engine = FakeLoginItemsEngine(items: fixture)
        engine.readError = .Busy
        let (state, _) = state(engine)
        await state.refresh()?.value
        guard case .failed = state.phase else { throw CheckFailure(message: "a failed first read is said") }
        engine.readError = nil
        await state.refresh()?.value
        try check(state.phase == .loaded && state.rows.count == fixture.count, "Refresh reads again")
        engine.set(items: fixture, warnings: ["launchctl print system failed (exit 1)"])
        await state.refresh()?.value
        try check(state.notice?.tone == .warning && (state.notice?.text.contains("Some login items could not be read.") == true),
                  "partial read warnings surface as a warning toast")
        engine.readError = .Busy
        await state.refresh()?.value
        try check(state.phase == .loaded && state.rows.count == fixture.count && state.notice?.tone == .warning,
                  "a later failed read keeps the list and says why")
    }
}
