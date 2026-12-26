import Foundation
import Observation

/// UR-X1: the one rule for the label of a Quit control that quits another app. A surface that already names the app right beside the
/// control (a sentence such as `Quit Google Chrome to scan Browser Caches.`) passes `namesApp` and gets `Quit`; every other gets
/// `Quit <name>`. Never a trailing `…`: every Quit asks through `ConfirmDialog` anyway (DESIGN.md), so the label is no promise of a dialog.
enum AppQuitLabel {
    static let bare = "Quit"

    /// The words on the control.
    static func title(for name: String, namesApp: Bool = false) -> String {
        full(for: name, bare: namesApp)
    }

    /// What the tooltip and VoiceOver say: always the app's name, also when the face shows `Quit` alone.
    static func spoken(for name: String) -> String { full(for: name, bare: false) }

    private static func full(for name: String, bare shortened: Bool) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return shortened || trimmed.isEmpty ? bare : "\(bare) \(trimmed)"
    }
}

/// How one Quit ended, for the caller that does something after it (Smart Clean scans again once the app is gone).
enum AppQuitResult: Equatable {
    /// The app quit, or had already gone.
    case gone
    /// Asked to quit and still open after the wait: it may show a save dialog. The notice says so.
    case stillOpen
    /// The app could not be resolved or core would refuse it; `AppQuit.Resolution.unavailable`'s reason, posted as a warning notice.
    case refused(String)
    /// The person answered Cancel (or the confirmation could not be shown): nothing was sent.
    case declined
    /// Another action or question was open, so nothing was asked; its notice says so.
    case blocked
    /// Asked, but the outcome is not one of the above (the app was replaced, macOS did not accept it, another notice covered it).
    case unconfirmed

    var appIsGone: Bool { self == .gone }
}

/// UR-X1's one path from a click to a quit of another app: resolve the app, ask through the app's own confirmation (`ActionState`), and
/// answer with how it ended. Callers never build their own request or notice.
@MainActor enum AppQuitControl {
    typealias Resolve = @MainActor (AppGroup) -> AppQuit.Resolution

    static let live: Resolve = { AppQuit.resolve($0) }

    /// Quits `group`. A refusal posts the warning notice and returns without asking. Returns once the confirmation is answered and,
    /// when it was confirmed, once the quit has ended. `ask` words the question; a Quit that is a step of another flow (Uninstall… on a
    /// running app) says why it asks.
    static func quit(_ group: AppGroup, actions: ActionState, resolve: Resolve = live,
                     ask: (AppQuitTarget) -> ActionRequest = ActionCopy.request(app:)) async -> AppQuitResult {
        await quit(resolve(group), actions: actions, ask: ask)
    }

    /// The same Quit for a caller that already resolved the app (the board's Applications sheet reads it from the process list first).
    /// `postsRefusal: false` for a caller that says a refusal on a line of its own (the board's Applications sheet): no toast for it.
    static func quit(_ resolution: AppQuit.Resolution, actions: ActionState, postsRefusal: Bool = true,
                     ask: (AppQuitTarget) -> ActionRequest = ActionCopy.request(app:)) async -> AppQuitResult {
        switch resolution {
        case .unavailable(let why):
            if postsRefusal { actions.post(ActionNotice(tone: .warning, text: why)) }
            return .refused(why)
        case .ready(let target):
            let request = ask(target)
            actions.request(request)
            // A question or an action already open refuses this one visibly (`ActionState.blocker`); nothing waits.
            guard actions.pending?.id == request.id else { return .blocked }
            await wait { actions.pending?.id != request.id }
            guard actions.running?.id == request.id else {
                // Answered Cancel, or answered at once and already finished (the fakes of a check).
                return result(of: request, target: target, actions: actions) ?? .declined
            }
            await wait { actions.running?.id != request.id }
            return result(of: request, target: target, actions: actions) ?? .unconfirmed
        }
    }

    /// The Applications table's `Uninstall…` on a running app: the same quit as `quit`, sent at
    /// once with no confirmation. The press is the ask, and the uninstall review that the next press opens is the confirmation. The
    /// one place that skips the dialog; every other Quit asks (DESIGN.md).
    static func quitWithoutAsking(_ resolution: AppQuit.Resolution, actions: ActionState) async -> AppQuitResult {
        switch resolution {
        case .unavailable(let why):
            actions.post(ActionNotice(tone: .warning, text: why))
            return .refused(why)
        case .ready(let target):
            let request = ActionCopy.request(app: target)
            actions.request(request)
            guard actions.pending?.id == request.id else { return .blocked }
            guard actions.confirm(request) != nil else { return result(of: request, target: target, actions: actions) ?? .blocked }
            await wait { actions.running?.id != request.id }
            return result(of: request, target: target, actions: actions) ?? .unconfirmed
        }
    }

    /// Quits each named app one after another, one confirmation per app, in order. One that is refused or declined never stops the
    /// others; an open question or action does (`.blocked` for it and every app after it). One result per group, in the groups' order.
    static func quit(_ groups: [AppGroup], actions: ActionState, resolve: Resolve = live) async -> [AppQuitResult] {
        var results: [AppQuitResult] = []
        for group in groups {
            if Task.isCancelled { break }
            let outcome = await quit(group, actions: actions, resolve: resolve)
            results.append(outcome)
            if outcome == .blocked { break }
        }
        return results + Array(repeating: .blocked, count: groups.count - results.count)
    }

    /// Stops a background tool through the same confirmation: gone once none of it is left, else the notice's words.
    static func stop(tool: String, actions: ActionState) async -> AppQuitResult {
        let request = ActionCopy.request(stopping: tool)
        actions.request(request)
        guard actions.pending?.id == request.id else { return .blocked }
        await wait { actions.pending?.id != request.id }
        await wait { actions.running?.id != request.id }
        guard let notice = actions.outcome(of: request.id) else { return .declined }
        if notice == ActionCopy.busy { return .blocked }
        return notice == ActionCopy.notice(.stopped, tool: tool) ? .gone : .refused(notice.text)
    }

    /// What the request ended with, read from the notice `ActionState` kept for it; nil when it ended with none.
    private static func result(of request: ActionRequest, target: AppQuitTarget, actions: ActionState) -> AppQuitResult? {
        guard let notice = actions.outcome(of: request.id) else { return nil }
        if notice == ActionCopy.notice(.exited, app: target) || notice == ActionCopy.notice(.alreadyExited, app: target) { return .gone }
        if notice == ActionCopy.notice(.stillRunning, app: target) { return .stillOpen }
        if notice == ActionCopy.busy { return .blocked }
        return .unconfirmed
    }

    /// Suspends until `done` holds, waking only when something it reads changes (no polling: a confirmation may stay open for minutes).
    private static func wait(until done: @MainActor () -> Bool) async {
        while !done(), !Task.isCancelled {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                withObservationTracking { _ = done() } onChange: { continuation.resume() }
            }
            // `onChange` fires before the new value lands: let the change finish first.
            await Task.yield()
        }
    }
}
