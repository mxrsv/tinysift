import AppKit
import Foundation
import TinyEngine

/// Quitting the search's picked app from the popover (UG-PO8, AC-PO5).
/// Quit runs only through fakes: `Recorder` stands for core's terminate and a closure for the app Quit; nothing reaches a real process.
@MainActor enum MenuBarPopoverActTests {
    static func run() async throws {
        try quitShowsTheWindowsConfirmationAboveThePopover()
        try aRefusedAppHasNoQuit()
        try await oneQuitForThePickedProcessAndNoForceQuit()
        try await theResultLineShowsAfterTheQuit()
        try await oneQuestionAtATime()
        try await theResultLineIsThePopoversOwn()
        try theListIsBuiltOncePerSample()
        print("PASS: 7 popover Quit checks (window's confirmation above the popover, refused apps, one Quit and no Force Quit, result line, one question at a time, the popover's own line, the list once per sample)")
    }

    private static let path = "/Applications/Editor.app"
    private static let launch = Date(timeIntervalSince1970: 10.4)

    private static func process(_ pid: UInt32, name: String = "Editor", start: UInt64 = 10, cpu: Float = 20,
                                refusal: FfiRefusal? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "alice", isCurrentUser: refusal != .otherUser, parentPid: nil, startTime: start,
                       cpuPercent: cpu, cpuMeasured: true, memoryBytes: 1024, executablePath: nil, refusal: refusal)
    }

    /// Editor's app process (PID 40, started at 10) with a helper started later.
    private static func editor(pid: UInt32 = 40, start: UInt64 = 10, cpu: Float = 20) -> AppGroup {
        AppGroup(id: "app:\(path)", name: "Editor", bundlePath: path,
                 members: [process(pid + 1, start: start + 2, cpu: 1), process(pid, start: start, cpu: cpu)])
    }

    private static func other(_ name: String, pid: UInt32, cpu: Float) -> AppGroup {
        let bundle = "/Applications/\(name).app"
        return AppGroup(id: "app:\(bundle)", name: name, bundlePath: bundle, members: [process(pid, name: name, cpu: cpu)])
    }

    private static func candidate(_ pid: Int32 = 40, at date: Date = launch) -> AppCandidate {
        AppCandidate(pid: pid, bundleURL: URL(fileURLWithPath: path), launchDate: date)
    }

    private static func readings(_ groups: [AppGroup], visit: Int = 1) -> PopoverReadings {
        var readings = PopoverReadings(usage: nil, groups: groups, sessions: [], disk: nil, diskAlmostFull: false, lastScan: nil)
        readings.visit = visit
        return readings
    }

    private static func pick(_ group: AppGroup) -> PopoverPick {
        PopoverPick(row: .group(group.id), name: group.name, key: group.popoverLead)
    }

    private static func actions(quits: @escaping (AppQuitTarget) -> AppQuitOutcome, recorder: Recorder) -> (ActionState, () -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-checks-\(UUID().uuidString)")
        let actions = ActionState(terminate: recorder.terminate, quitApp: { quits($0) }, marker: InFlightMarker(directory: directory))
        return (actions, { try? FileManager.default.removeItem(at: directory) })
    }

    /// AC-PO5, UG-PO8: the popover's Quit opens the window's request with the window's copy, marked as the popover's so the window does
    /// not show it too; its panel stands one level above the popover, centred on it, never its child, takes the keys without bringing the
    /// app forward and stays on screen when focus goes to another app.
    private static func quitShowsTheWindowsConfirmationAboveThePopover() throws {
        let (actions, cleanup) = actions(quits: { _ in .exited }, recorder: Recorder(result: .exited))
        defer { cleanup() }
        guard case .ready(let target) = AppQuit.resolve(editor(), candidates: [candidate()]),
              let request = PopoverAppQuit.ask(.ready(target), actions: actions) else { throw CheckFailure(message: "a quit question opens") }
        try check(request.copy == ActionCopy.request(app: target).copy && request.title == "Quit “Editor”?"
                  && request.message == "It may ask you to save documents first." && request.confirmLabel == "Quit" && !request.isDestructive,
                  "the window's confirmation: same title, consequence and plain Quit")
        try check(actions.pending?.id == request.id && request.asker == .popover && ActionCopy.request(app: target).asker == .window,
                  "the popover's own question, through the shared ActionState; the window's stay the window's")
        let popover = CGRect(x: 900, y: 300, width: 480, height: 660)
        let placed = ConfirmDialogPanel.standing(CGSize(width: 344, height: 260), over: popover, level: .popUpMenu)
        try check(placed.level.rawValue > NSWindow.Level.popUpMenu.rawValue && placed.frame.midX == popover.midX
                  && placed.frame.midY == popover.midY && popover.contains(placed.frame),
                  "the question sits above the popover's level, centred on it")
        try check(ConfirmDialogPanel.standing(CGSize(width: 344, height: 260), over: popover, level: .normal).level == .modalPanel,
                  "never below a modal panel")
        let anchor = NSPanel(contentRect: popover, styleMask: [.borderless], backing: .buffered, defer: true)
        let panel = ConfirmDialogPanel(above: anchor) { _ in }
        try check(!panel.hidesOnDeactivate && panel.styleMask.contains(.nonactivatingPanel) && panel.canBecomeKey && panel.parent == nil,
                  "it stays when another app takes focus, takes the keys without activating, and is not the popover's child")
        try check(panel.collectionBehavior.contains(.canJoinAllSpaces) && panel.collectionBehavior.contains(.fullScreenAuxiliary)
                  && ConfirmDialogPanel(above: nil) { _ in }.collectionBehavior == ConfirmDialogPanel.standingBehavior,
                  "it shows on the Space the user is on, over a full-screen app too")
        let host = NSWindow(contentRect: popover, styleMask: [.titled], backing: .buffered, defer: true)
        try check(ConfirmDialogPanel(host: host) { _ in }.collectionBehavior == NSWindow(contentRect: .zero, styleMask: [.borderless],
                  backing: .buffered, defer: true).collectionBehavior, "the window's own confirmation keeps its behaviour")
    }

    /// AC-PO5, UG-PO8: TinySift, a protected app and another user's app show no Quit; Details stays. A session row has no Quit. While
    /// another action runs, Quit shows and cannot act.
    private static func aRefusedAppHasNoQuit() throws {
        let refusals: [FfiRefusal] = [.ownProcess, .protected(name: "Finder"), .otherUser, .systemProcess]
        for refusal in refusals {
            let group = AppGroup(id: "app:\(path)", name: "Editor", bundlePath: path, members: [process(40, refusal: refusal)])
            let resolution = AppQuit.resolve(group, candidates: [candidate()])
            let model = PopoverActionRowModel(pick: pick(group), resolution: resolution, blocker: nil)
            try check(model?.name == "Editor" && model?.quit == nil, "a refused app (\(refusal)) shows its name and Details, and no Quit")
        }
        let ready = AppQuit.resolve(editor(), candidates: [candidate()])
        let model = PopoverActionRowModel(pick: pick(editor()), resolution: ready, blocker: nil)
        try check(model?.quit?.pid == 40 && model?.quitTitle == "Quit Editor" && model?.busy == false, "an app that may quit shows Quit <app>")
        try check(PopoverActionRowModel(pick: pick(editor()), resolution: ready, blocker: ActionCopy.busy)?.busy == true, "busy: Quit shows, cannot act")
        let session = PopoverPick(row: .session("s1"), name: "Claude Code · tinysift", key: nil)
        try check(PopoverActionRowModel(pick: session, resolution: ready, blocker: nil)?.quit == nil, "a session row has no Quit")
        try check(PopoverActionRowModel(pick: nil, resolution: ready, blocker: nil) == nil, "nothing picked, an empty action row")
        let (actions, cleanup) = actions(quits: { _ in .exited }, recorder: Recorder(result: .exited))
        defer { cleanup() }
        let finder = AppGroup(id: "app:\(path)", name: "Finder", bundlePath: path, members: [process(40, refusal: .protected(name: "Finder"))])
        try check(PopoverAppQuit.ask(AppQuit.resolve(finder, candidates: [candidate()]), actions: actions) == nil && actions.pending == nil
                  && actions.notice?.text == ActionCopy.refusal(.protected(name: "Finder")), "refused at the click: no question, the reason posted")
    }

    /// AC-PO5: confirmed, the fake records exactly one app Quit, for the picked process's PID and start time, and core's terminate (Force
    /// Quit's path) is never called; a second answer cannot run it again; Cancel sends nothing.
    private static func oneQuitForThePickedProcessAndNoForceQuit() async throws {
        let recorder = Recorder(result: .exited)
        var quits: [AppQuitTarget] = []
        let (actions, cleanup) = actions(quits: { quits.append($0); return .exited }, recorder: recorder)
        defer { cleanup() }
        let picked = pick(editor())
        guard case .ready(let target) = AppQuit.resolve(editor(), candidates: [candidate()]),
              let request = PopoverAppQuit.ask(.ready(target), actions: actions) else { throw CheckFailure(message: "question") }
        ConfirmDialog.finish(.cancel, request: request, actions: actions)
        try check(quits.isEmpty && recorder.calls.isEmpty && actions.pending == nil, "Cancel sends nothing")
        guard let again = PopoverAppQuit.ask(.ready(target), actions: actions) else { throw CheckFailure(message: "asked again") }
        await ConfirmDialog.finish(.confirm, request: again, actions: actions)?.value
        await ConfirmDialog.finish(.confirm, request: again, actions: actions)?.value
        try check(quits.count == 1 && UInt32(exactly: quits[0].pid) == picked.key?.pid && picked.key?.startTime == 10
                  && quits[0].launchDate == launch && quits[0].bundlePath == path, "one Quit, for the picked PID and its start time")
        try check(recorder.calls.isEmpty, "no Force Quit: core's terminate is never called from the popover")
    }

    /// AC-PO5, UG-PO8: the window's result line shows in the popover once the question is answered: running, then the outcome; not
    /// while the question is up, not after Cancel, not in the next open.
    private static func theResultLineShowsAfterTheQuit() async throws {
        let recorder = Recorder(result: .exited)
        let (actions, cleanup) = actions(quits: { _ in .exited }, recorder: recorder)
        defer { cleanup() }
        guard case .ready(let target) = AppQuit.resolve(editor(), candidates: [candidate()]),
              let request = PopoverAppQuit.ask(.ready(target), actions: actions) else { throw CheckFailure(message: "question") }
        var asked = PopoverQuitAsk(visit: 3, request: request.id)
        try check(asked.banner(actions, visit: 3) == nil, "no line while the question is up")
        asked.answered = true
        let running = ConfirmDialog.finish(.confirm, request: request, actions: actions)
        guard case .running(let line)? = asked.banner(actions, visit: 3) else { throw CheckFailure(message: "the running line shows") }
        try check(line.summary == "Quit app “Editor”", "the running line names the app")
        await running?.value
        try check(asked.banner(actions, visit: 3) == .notice(ActionCopy.notice(.exited, app: target))
                  && ActionCopy.notice(.exited, app: target).text == "“Editor” quit.", "then the window's outcome line")
        try check(asked.banner(actions, visit: 4) == nil, "the next open does not show it")
        actions.post(ActionCopy.busy)
        let refused = PopoverQuitAsk(visit: 3, line: actions.notice)
        try check(refused.answered && refused.banner(actions, visit: 3) == .notice(ActionCopy.busy), "a reason posted at the click shows at once")
    }

    /// UG-PO8, one question at a time across the window and the popover: a second Quit while a question waits opens nothing, says why,
    /// and leaves the first question able to answer for what it names; the popover's Quit cannot act meanwhile; a window Quit while the
    /// popover's question is up is refused the same way; and with another confirmation on screen (a Clean question) nothing opens.
    private static func oneQuestionAtATime() async throws {
        var quits: [AppQuitTarget] = []
        let (actions, cleanup) = actions(quits: { quits.append($0); return .exited }, recorder: Recorder(result: .exited))
        defer { cleanup() }
        let ready = AppQuit.resolve(editor(), candidates: [candidate()])
        var shown: [ActionRequest] = []
        let first = PopoverAppQuit.quit(ready, visit: 1, actions: actions, dialogFree: true) { shown.append($0) }
        guard let question = shown.first, first.request == question.id else { throw CheckFailure(message: "the first Quit asks") }
        try check(actions.blocker == ActionCopy.questionOpen
                  && PopoverActionRowModel(pick: pick(editor()), resolution: ready, blocker: actions.blocker)?.busy == true,
                  "while the question waits, the popover's Quit cannot act")
        let second = PopoverAppQuit.quit(ready, visit: 1, actions: actions, dialogFree: true) { shown.append($0) }
        try check(shown.count == 1 && actions.pending?.id == question.id && second.request == nil
                  && second.banner(actions, visit: 1) == .notice(ActionCopy.questionOpen), "a second Quit opens nothing and says why")
        guard case .ready(let target) = ready else { throw CheckFailure(message: "ready") }
        actions.request(app: target)
        try check(actions.pending?.id == question.id && actions.notice == ActionCopy.questionOpen,
                  "a window Quit while the popover's question is up is refused visibly, never put in its place")
        await ConfirmDialog.finish(.confirm, request: question, actions: actions)?.value
        try check(quits.count == 1, "the first question still answers for what it names")
        try check(actions.blocker == nil, "answered, the next Quit can ask")
        let covered = PopoverAppQuit.quit(ready, visit: 1, actions: actions, dialogFree: false) { shown.append($0) }
        try check(shown.count == 1 && actions.pending == nil && covered.banner(actions, visit: 1) == .notice(ActionCopy.questionOpen),
                  "another confirmation on screen: nothing opens, the line says why")
        let unshown = PopoverAppQuit.quit(ready, visit: 1, actions: actions, dialogFree: true, confirm: nil)
        try check(actions.pending == nil && unshown.banner(actions, visit: 1) == .notice(ActionCopy.confirmationUnavailable),
                  "no popover to stand over: the request is dropped visibly")
    }

    /// UG-PO8: the popover's line shows only its own Quit: the running line and its outcome; a notice posted elsewhere afterwards, or
    /// the launch's "Tiny stopped during…" notice that comes back once the outcome is dismissed, never shows there.
    private static func theResultLineIsThePopoversOwn() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-checks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let marker = InFlightMarker(directory: directory)
        try marker.begin(UUID(), summary: "Quit app “Old”")
        let actions = ActionState(terminate: Recorder(result: .exited).terminate, quitApp: { _ in .exited }, marker: marker)
        try check(actions.notice?.tone == .unknown, "the launch found an interrupted action")
        var shown: [ActionRequest] = []
        var asked = PopoverAppQuit.quit(AppQuit.resolve(editor(), candidates: [candidate()]), visit: 5, actions: actions,
                                        dialogFree: true) { shown.append($0) }
        guard let request = shown.first else { throw CheckFailure(message: "question") }
        try check(asked.banner(actions, visit: 5) == nil, "the interrupted notice does not show while the question is up")
        asked.answered = true
        await ConfirmDialog.finish(.confirm, request: request, actions: actions)?.value
        guard case .notice(let outcome)? = asked.banner(actions, visit: 5), outcome.text == "“Editor” quit." else {
            throw CheckFailure(message: "the popover's own outcome shows")
        }
        actions.dismissNotice()
        try check(actions.notice?.tone == .unknown && asked.banner(actions, visit: 5) == nil,
                  "dismissed, the interrupted notice that comes back never shows in the popover's line")
        actions.post(ActionNotice(tone: .info, text: "Moved 3 items to the Trash."))
        try check(asked.banner(actions, visit: 5) == nil, "a notice from elsewhere never shows there either")
    }

    /// The popover's list is built once per sample, not per redraw; it carries every group's lead process for the search's Quit.
    private static func theListIsBuiltOncePerSample() throws {
        let groups = [editor(), other("Slack", pid: 70, cpu: 5)]
        let shown = readings(groups)
        try check(shown.searchList?.map(\.name) == ["Editor", "Slack"] && shown.searchList?.first?.key == editor().popoverLead,
                  "busiest first, each held by its lead process")
        let cache = PopoverListsCache()
        let key = PopoverListsKey(generation: 4, sessions: [])
        for _ in 0..<3 { _ = cache.lists(key) { PopoverLists(groups: groups, sessions: []) } }
        try check(cache.builds == 1, "redraws of one sample build the list once")
        _ = cache.lists(PopoverListsKey(generation: 5, sessions: [])) { PopoverLists(groups: groups, sessions: []) }
        _ = cache.lists(PopoverListsKey(generation: 5, sessions: ["s1"])) { PopoverLists(groups: groups, sessions: []) }
        try check(cache.builds == 3, "a new sample, or new sessions with it, builds it again")
    }
}
