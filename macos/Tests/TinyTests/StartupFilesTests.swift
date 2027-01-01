import Foundation
import TinyEngine

/// The startup files of removed apps on the Login Items sheet (spec 2027-01-01-startup-files-of-removed-apps, `StartupFilesSwitch`): off,
/// the sheet is as it was; on, they come first with a tick each and none ticked, only ticked files are asked for, the dialog names what
/// core froze, and one confirmed move runs once. `FakeLoginItemsEngine` stands in for core: no file moves.
@MainActor enum StartupFilesTests {
    static func run() async throws {
        let before = StartupFilesSwitch.override
        defer { StartupFilesSwitch.override = before }
        StartupFilesSwitch.override = false
        try await offTheSheetIsAsItWas()
        StartupFilesSwitch.override = true
        try await theyComeFirstAndNoneIsTicked()
        try await onlyTickedFilesMoveAndOnlyOnce()
        try await aNoOrARefusalMovesNothing()
        try await aTickEndsWithItsRow()
        try theResultSaysWhatStayed()
        print("PASS: 6 startup file checks (off as before, first in the list with nothing ticked, only ticked files and one run, cancel and refusals, "
              + "ticks dropped with their row, the result's words)")
    }

    private static let gone = LoginItemsTests.owner("Paint Box", .gone)
    private static let items: [FfiLoginItem] = LoginItemsTests.fixture + [
        LoginItemsTests.item("gui:b", "com.acme.paint.updater", owner: gone, removable: true),
        LoginItemsTests.item("gui:a", "com.acme.paint.helper", owner: gone, removable: true),
        // Its app is gone and its program is not, so core does not offer it.
        LoginItemsTests.item("gui:kept", "com.acme.tune", owner: LoginItemsTests.owner("Tune", .gone)),
    ]

    private static func loaded() async -> (LoginItemsState, FakeLoginItemsEngine, ActionState, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-startup-\(UUID().uuidString)")
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: directory))
        let engine = FakeLoginItemsEngine(items: items)
        let state = LoginItemsState(engine: engine, actions: actions)
        await state.refresh()?.value
        return (state, engine, actions, directory)
    }

    private static func groups(_ state: LoginItemsState) throws -> [BoardLoginItemsSheet.Group] {
        guard case .list(let list) = BoardLoginItemsSheet.make(items: state, now: Date()).body else { throw CheckFailure(message: "no list") }
        return list.groups
    }

    private static func offTheSheetIsAsItWas() async throws {
        let (state, engine, _, folder) = await loaded()
        defer { try? FileManager.default.removeItem(at: folder) }
        let shown = try groups(state)
        try check(shown == BoardLoginItemsSheet.groups(state.page) && shown.map(\.title) == ["Open at login", "In the background"], "the two groups of before")
        try check(shown[1].rows.first { $0.id == "gui:a" }?.warning == "App is gone" && shown.allSatisfy { $0.move == nil }, "a switch and a warning, no tick")
        state.toggleStartupTick("gui:a")
        let asked = await state.requestStartupMove()
        try check(state.startupTicks.isEmpty && asked == nil && engine.previewed.isEmpty, "nothing can be ticked or asked for")
    }

    private static func theyComeFirstAndNoneIsTicked() async throws {
        let (state, _, _, folder) = await loaded()
        defer { try? FileManager.default.removeItem(at: folder) }
        let shown = try groups(state)
        try check(shown.map(\.title) == ["From apps no longer on this Mac", "Open at login", "In the background"] && Set(shown.map(\.id)).count == 3,
                  "first in the list: \(shown.map(\.title))")
        try check(shown[0].rows.map(\.id) == ["gui:a", "gui:b"] && shown[0].figure == "2" && shown[0].rows.allSatisfy { $0.leftBehind == "At login · its app is gone" },
                  "what core offers, by name: \(shown[0].rows)")
        try check(!shown[2].rows.contains { ["gui:a", "gui:b"].contains($0.id) } && shown[2].rows.contains { $0.id == "gui:kept" && $0.warning == "App is gone" },
                  "each file is listed once, and one core does not offer keeps its switch")
        try check(shown[0].move == .init(words: "0 selected · startup files only", title: "Move to Trash…", enabled: false, help: LoginItemsCopy.startupNothing),
                  "nothing is ticked and the button waits")
        state.toggleStartupTick("gui:kept")
        state.toggleStartupTick("login:zen")
        try check(state.startupTicks.isEmpty, "only an offered file takes a tick")
        state.toggleStartupTick("gui:a")
        let move = try groups(state)[0].move
        try check(move?.words == "1 selected · startup files only" && move?.title == "Move 1 to Trash…" && move?.enabled == true, "one ticked: \(String(describing: move))")
        state.sheetOpened()
        try check(state.startupTicks.isEmpty, "a new visit starts with nothing ticked")
    }

    private static func onlyTickedFilesMoveAndOnlyOnce() async throws {
        let (state, engine, actions, folder) = await loaded()
        defer { try? FileManager.default.removeItem(at: folder) }
        state.toggleStartupTick("gui:b")
        let copy = await state.requestStartupMove()
        try check(engine.previewed == [["gui:b"]] && copy?.paths == ["/test/gui:b.plist"] && copy?.isDestructive == false && engine.moved.isEmpty,
                  "core is asked for the ticked file alone and the dialog names what it froze: \(String(describing: copy))")
        state.toggleStartupTick("gui:a")
        let again = await state.requestStartupMove()
        try check(state.startupTicks == ["gui:b"] && again == nil && engine.previewed.count == 1, "the ticks hold still while the dialog asks")
        engine.set(items: items.filter { $0.id != "gui:b" }, warnings: ["launchctl print system failed (exit 1)"])
        let task = state.finishStartupConfirmation(true)
        try check(state.movesStartupFiles && state.isChanging && actions.isRunning && state.notice?.running == true, "the app's one guard holds the move")
        try check(state.finishStartupConfirmation(true) == nil, "an answer is taken once")
        await task?.value
        try check(engine.moved == ["s1"] && !actions.isRunning && !state.isChanging && state.startupTicks.isEmpty, "it ran once and let go")
        try check(engine.reads == 2 && state.startupRows.map(\.id) == ["gui:a"], "the list is read again")
        try check(state.notice?.text == "1 startup file moved to the Trash." && state.notice?.tone == .success, "over the read's warning: \(String(describing: state.notice))")
    }

    private static func aNoOrARefusalMovesNothing() async throws {
        let (state, engine, actions, folder) = await loaded()
        defer { try? FileManager.default.removeItem(at: folder) }
        state.toggleStartupTick("gui:a")
        _ = await state.requestStartupMove()
        try check(state.finishStartupConfirmation(false) == nil && state.startupTicks == ["gui:a"] && state.canMoveStartupFiles, "Cancel keeps the ticks")
        _ = await state.requestStartupMove()
        state.startupConfirmationUnavailable()
        try check(state.finishStartupConfirmation(true) == nil && state.notice?.tone == .warning, "no window for the dialog, no move")
        _ = await state.requestStartupMove()
        try check(actions.beginTracked(UUID(), summary: "another"), "another action starts")
        try check(state.finishStartupConfirmation(true) == nil && engine.moved.isEmpty && state.notice?.text == UninstallCopy.busy, "the guard refuses visibly")
        try check(!state.canMoveStartupFiles, "and the button waits for it")

        let (other, refusing, _, second) = await loaded()
        defer { try? FileManager.default.removeItem(at: second) }
        other.toggleStartupTick("gui:a")
        refusing.startupError = FfiError.InvalidInput(detail: "gui:a")
        let refused = await other.requestStartupMove()
        try check(refused == nil && !other.startupAsks && other.notice?.text == "The list changed, so nothing was moved.", "core refuses the preview")
        for _ in 0..<50 where other.isReading { try await Task.sleep(for: .milliseconds(10)) }
        refusing.startupError = nil
        _ = await other.requestStartupMove()
        refusing.startupError = FfiError.Busy
        await other.finishStartupConfirmation(true)?.value
        try check(other.startupTicks == ["gui:a"] && other.notice?.text == UninstallCopy.busy, "core was busy: nothing ran and the tick is kept")
        refusing.startupError = nil
        _ = await other.requestStartupMove()
        StartupFilesSwitch.override = false
        try check(other.finishStartupConfirmation(true) == nil && !other.movesStartupFiles, "turned off while it asks, nothing moves")
        StartupFilesSwitch.override = true
        _ = await other.requestStartupMove()
        refusing.startupError = CheckFailure(message: "bridge")
        await other.finishStartupConfirmation(true)?.value
        try check(other.notice?.tone == .unknown && refusing.moved == ["s1", "s3"], "a bridge failure is an unknown result, and nothing runs again")
    }

    private static func aTickEndsWithItsRow() async throws {
        let (state, engine, _, folder) = await loaded()
        defer { try? FileManager.default.removeItem(at: folder) }
        for id in ["gui:a", "gui:b"] { state.toggleStartupTick(id) }
        // The app is back for one of them; the signature step finds an installed owner for the other.
        engine.set(items: items.map { item in
            var item = item
            if item.id == "gui:a" { item.removable = false }
            return item
        })
        engine.set(checks: [FfiLoginItemCheck(id: "gui:b", checked: true, apple: false, notAppleSigned: false, teamId: "T", owner: LoginItemsTests.owner("Paint Box"), pid: nil)])
        await state.refresh()?.value
        try check(state.startupTicks.isEmpty && state.startupRows.isEmpty && !state.canMoveStartupFiles, "no tick outlives its row: \(state.startupTicks)")
    }

    private static func theResultSaysWhatStayed() throws {
        func said(_ outcomes: [FfiItemOutcome], loaded: Bool = false, stopped: FfiStopReason? = nil) -> (tone: ActionNotice.Tone, text: String) {
            LoginItemsCopy.startupOutcome(FfiStartupFilesReport(
                results: outcomes.enumerated().map { FfiStartupFileResult(id: "\($0)", path: "/x/\($0).plist", outcome: $1, stillLoaded: loaded && $0 == 0) },
                movedCount: UInt64(outcomes.filter { $0 == .movedToTrash }.count), stopped: stopped))
        }
        let back = said([.movedToTrash, .skipped(reason: .changed, detail: nil)])
        try check(back.tone == .warning && back.text == "1 of 2 startup files moved to the Trash. 1.plist changed or its app is back, so TinySift left it.", back.text)
        let two = said([.skipped(reason: .changed, detail: nil), .movedToTrash, .skipped(reason: .changed, detail: nil)])
        try check(two.text.hasSuffix("so TinySift left it. 1 more did not move."), two.text)
        let failed = said([.failed(reason: .trashFailed, detail: "no permission", sourceStillPresent: true)])
        try check(failed.text == "Nothing was moved. macOS did not move 0.plist. No permission.", failed.text)
        let held = said([.movedToTrash], loaded: true)
        try check(held.tone == .success && held.text == "1 startup file moved to the Trash. macOS may keep what it had loaded until you log out.", held.text)
        let stopped = said([.notAttempted], stopped: .protectionChanged)
        try check(stopped.text == "Nothing was moved. The list of kept paths changed.", stopped.text)
    }
}
