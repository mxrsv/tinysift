import Foundation
import TinyEngine

/// UR-X1: the shared Quit control for another app. The label rule, and the one path from a click to a quit: resolve, ask through
/// `ActionState`, answer with how it ended; several apps one after another, one confirmation each. Fakes only: `quitApp` records what it
/// is asked and never signals an app, and `resolve` never reads the running apps.
@MainActor enum AppQuitControlTests {
    static func run() async throws {
        try labelRule()
        try await confirmedQuitEndsGone()
        try await cancelAndRefusalSendNothing()
        try await stillOpenAndUnconfirmedAreSaid()
        try await openActionBlocksTheQuit()
        try await severalAppsAreAskedOneAfterAnother()
        try await aQuitThatIsStillRunningIsWaitedFor()
        print("PASS: 7 app quit control checks (the label rule, a confirmed quit ends gone, Cancel and a refusal send nothing, still open and an outcome that is not confirmed, an open action blocks it, several apps one after another with one question each, a quit still under way is waited for)")
    }

    /// What the fake `quitApp` was asked, and what it answers.
    @MainActor private final class Quits {
        var asked: [AppQuitTarget] = []
        var outcome = AppQuitOutcome.exited
    }

    private static func group(_ name: String) -> AppGroup {
        AppGroup(id: name, name: name, bundlePath: "/Applications/\(name).app", members: [])
    }

    private static func target(_ name: String) -> AppQuitTarget {
        AppQuitTarget(name: name, bundlePath: "/Applications/\(name).app", pid: 100, launchDate: Date(timeIntervalSince1970: 1))
    }

    /// Every app resolves to its target, except the ones named in `refused`.
    private static func resolver(refused: Set<String> = []) -> AppQuitControl.Resolve {
        { group in refused.contains(group.name) ? .unavailable("\(group.name) is a helper.") : .ready(target(group.name)) }
    }

    private static func makeActions(_ quits: Quits) -> (ActionState, () -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-checks-\(UUID().uuidString)")
        let recorder = Recorder(result: .exited)
        let actions = ActionState(terminate: recorder.terminate, quitApp: { quits.asked.append($0); return quits.outcome },
                                  marker: InFlightMarker(directory: directory))
        return (actions, { try? FileManager.default.removeItem(at: directory) })
    }

    /// Waits for the question to open, then answers it the way the confirmation sheet would.
    private static func answer(_ actions: ActionState, confirm: Bool) async throws {
        var turns = 0
        while actions.pending == nil, turns < 1_000 {
            await Task.yield()
            turns += 1
        }
        guard let request = actions.pending else { throw CheckFailure(message: "the quit opened no question") }
        if confirm { await actions.confirm(request)?.value } else { actions.cancel() }
    }

    private static func labelRule() throws {
        try check(AppQuitLabel.title(for: "Discord") == "Quit Discord", "a card names the app")
        try check(AppQuitLabel.title(for: "Google Chrome", namesApp: true) == "Quit", "a line that names the app says Quit alone")
        try check(AppQuitLabel.title(for: "  Mail \n") == "Quit Mail", "the name is trimmed")
        try check(AppQuitLabel.title(for: "") == "Quit" && AppQuitLabel.title(for: "   ") == "Quit", "no name, no trailing space")
        let long = String(repeating: "A name long enough ", count: 6)
        try check(AppQuitLabel.title(for: long).hasPrefix("Quit A name") && AppQuitLabel.title(for: long).count > 100, "a long name is not cut here: the face truncates it")
        try check(AppQuitLabel.spoken(for: "Google Chrome") == "Quit Google Chrome", "the tooltip names the app even when the face does not")
        for name in ["Discord", "Google Chrome", "", long, "Xcode"] {
            for namesApp in [true, false] {
                try check(!AppQuitLabel.title(for: name, namesApp: namesApp).hasSuffix("…"), "no label ends with …")
            }
            try check(!AppQuitLabel.spoken(for: name).hasSuffix("…"), "no spoken label ends with …")
        }
    }

    private static func confirmedQuitEndsGone() async throws {
        let quits = Quits()
        let (actions, cleanup) = makeActions(quits)
        defer { cleanup() }
        let task = Task { await AppQuitControl.quit(group("Discord"), actions: actions, resolve: resolver()) }
        try await answer(actions, confirm: true)
        let result = await task.value
        try check(result == .gone && result.appIsGone, "a confirmed quit that exits is gone")
        try check(quits.asked == [target("Discord")], "the app was asked once, by the target the resolver gave")
        try check(actions.notice == ActionCopy.notice(.exited, app: target("Discord")), "the notice is the app's own")
        quits.outcome = .alreadyExited
        let again = Task { await AppQuitControl.quit(group("Discord"), actions: actions, resolve: resolver()) }
        try await answer(actions, confirm: true)
        let gone = await again.value
        try check(gone == .gone, "an app that had already gone counts as gone")
    }

    private static func cancelAndRefusalSendNothing() async throws {
        let quits = Quits()
        let (actions, cleanup) = makeActions(quits)
        defer { cleanup() }
        let cancelled = Task { await AppQuitControl.quit(group("Mail"), actions: actions, resolve: resolver()) }
        try await answer(actions, confirm: false)
        let declined = await cancelled.value
        try check(declined == .declined && quits.asked.isEmpty && actions.pending == nil && !actions.isRunning, "Cancel sends nothing")
        let refused = await AppQuitControl.quit(group("Helper"), actions: actions, resolve: resolver(refused: ["Helper"]))
        try check(refused == .refused("Helper is a helper.") && !refused.appIsGone, "a refusal returns its reason")
        try check(actions.notice == ActionNotice(tone: .warning, text: "Helper is a helper.") && actions.pending == nil && quits.asked.isEmpty,
                  "a refusal posts the warning notice and asks nothing")
    }

    private static func stillOpenAndUnconfirmedAreSaid() async throws {
        let quits = Quits()
        let (actions, cleanup) = makeActions(quits)
        defer { cleanup() }
        quits.outcome = .stillRunning
        let open = Task { await AppQuitControl.quit(group("Pages"), actions: actions, resolve: resolver()) }
        try await answer(actions, confirm: true)
        let still = await open.value
        try check(still == .stillOpen && !still.appIsGone, "an app that stays open is not gone")
        try check(actions.notice?.text.contains("save dialog") == true, "and the notice says why")
        quits.outcome = .identityChanged
        let replaced = Task { await AppQuitControl.quit(group("Pages"), actions: actions, resolve: resolver()) }
        try await answer(actions, confirm: true)
        let result = await replaced.value
        try check(result == .unconfirmed && !result.appIsGone, "an app replaced since is not reported gone")
    }

    private static func openActionBlocksTheQuit() async throws {
        let quits = Quits()
        let (actions, cleanup) = makeActions(quits)
        defer { cleanup() }
        let busy = UUID()
        try check(actions.beginTracked(busy, summary: "Current cleanup"), "an action is running")
        let result = await AppQuitControl.quit(group("Notes"), actions: actions, resolve: resolver())
        try check(result == .blocked && quits.asked.isEmpty && actions.pending == nil, "a running action blocks the quit and nothing is asked")
        try check(actions.notice == ActionCopy.busy, "the notice says another operation runs")
        actions.endTracked(busy)
    }

    /// The fake quit suspends until the check lets it go: the control must not answer while the quit is still running.
    @MainActor private final class QuitGate {
        var reached = false, released = false, finished = false

        func hold() async {
            reached = true
            while !released { await Task.yield() }
        }
    }

    private static func aQuitThatIsStillRunningIsWaitedFor() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-checks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let gate = QuitGate()
        let actions = ActionState(terminate: Recorder(result: .exited).terminate, quitApp: { _ in
            await gate.hold()
            return .exited
        }, marker: InFlightMarker(directory: directory))
        let task = Task {
            let result = await AppQuitControl.quit(group("Pages"), actions: actions, resolve: resolver())
            gate.finished = true
            return result
        }
        var turns = 0
        while actions.pending == nil, turns < 1_000 { await Task.yield(); turns += 1 }
        guard let request = actions.pending else { throw CheckFailure(message: "the quit opened no question") }
        _ = actions.confirm(request)
        turns = 0
        while !gate.reached, turns < 1_000 { await Task.yield(); turns += 1 }
        try check(gate.reached && actions.running?.id == request.id, "the confirmed quit is under way")
        for _ in 0..<50 { await Task.yield() }
        try check(!gate.finished, "the control has not answered while the quit is still running")
        gate.released = true
        let result = await task.value
        try check(result == .gone && gate.finished, "it answers gone only after the quit ended")
    }

    private static func severalAppsAreAskedOneAfterAnother() async throws {
        let quits = Quits()
        let (actions, cleanup) = makeActions(quits)
        defer { cleanup() }
        let names = ["Safari", "Mail", "Helper", "Notes"]
        let task = Task { await AppQuitControl.quit(names.map(group), actions: actions, resolve: resolver(refused: ["Helper"])) }
        // Safari is confirmed, Mail is cancelled, Helper is refused without a question, Notes is confirmed.
        try await answer(actions, confirm: true)
        try check(quits.asked == [target("Safari")], "the first app is quit before the second is asked")
        try await answer(actions, confirm: false)
        try await answer(actions, confirm: true)
        let results = await task.value
        try check(results == [.gone, .declined, .refused("Helper is a helper."), .gone], "one result per app, in order")
        try check(quits.asked == [target("Safari"), target("Notes")], "only the confirmed apps were asked, one after another")

        // An action that opens meanwhile blocks the one asked next and every one after it.
        let blocked = Quits()
        let (second, secondCleanup) = makeActions(blocked)
        defer { secondCleanup() }
        let busy = UUID()
        try check(second.beginTracked(busy, summary: "Current cleanup"), "an action is running")
        let all = await AppQuitControl.quit(["Safari", "Mail"].map(group), actions: second, resolve: resolver())
        try check(all == [.blocked, .blocked] && blocked.asked.isEmpty, "a blocked first app blocks the rest")
        second.endTracked(busy)
        let none = await AppQuitControl.quit([], actions: second, resolve: resolver())
        try check(none.isEmpty, "no apps, no results")
    }
}
