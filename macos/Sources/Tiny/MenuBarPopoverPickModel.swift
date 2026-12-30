import Foundation
import TinyEngine

/// Acting on the search's picked app (QS-U04, UG-PO8): the popover's Quit.
/// Logic types only: the action row draws them, and the checks feed them without a view.

/// A process across samples: its PID and start time, the identity every action holds.
struct PopoverProcessKey: Hashable, Sendable {
    let pid: UInt32
    let startTime: UInt64

    init(pid: UInt32, startTime: UInt64) {
        self.pid = pid
        self.startTime = startTime
    }

    init(_ process: FfiProcessInfo) { self.init(pid: process.pid, startTime: process.startTime) }
}

extension AppGroup {
    /// The process a pick holds the app by: its first started member (the app's own process starts before its helpers), the lower
    /// PID on a tie. `nil` for a group with no member.
    var popoverLead: PopoverProcessKey? {
        members.min { ($0.startTime, $0.pid) < ($1.startTime, $1.pid) }.map(PopoverProcessKey.init)
    }
}

/// The app the search holds picked (QS-U07): by its group and its lead process's PID plus start time, so a relaunched app is another app.
struct PopoverPick: Equatable, Sendable {
    let row: ResourceRowID
    let name: String
    /// `nil` for a session or the agents row.
    let key: PopoverProcessKey?

    /// An app group's id, the one `Details` opens and Quit resolves; `nil` for a session or the agents row.
    var group: String? { if case .group(let id) = row { id } else { nil } }
}

/// What the action row under a picked list says (UG-PO7, UG-PO8): the picked row's name, `Details ›`, and `Quit <app>` only for an app
/// the window would let quit; a refused app (TinySift, protected or system apps, other users' apps) shows no Quit. Force Quit stays in
/// the window (FU64).
struct PopoverActionRowModel: Equatable {
    let name: String
    /// The app as the window's Quit would ask for it; `nil` shows no Quit.
    let quit: AppQuitTarget?
    /// Why Quit cannot act now (`ActionState.blocker`): another action runs, or a question waits for its answer. Quit shows, unable to
    /// act, as the window's does.
    let blocker: ActionNotice?

    /// `resolution` is `AppQuit.resolve` of the picked app's group now; `nil` for a session, the agents row or an app that left.
    init?(pick: PopoverPick?, resolution: AppQuit.Resolution?, blocker: ActionNotice?) {
        guard let pick else { return nil }
        name = pick.name
        if pick.group != nil, case .ready(let target)? = resolution { quit = target } else { quit = nil }
        self.blocker = blocker
    }

    var busy: Bool { blocker != nil }
    var quitTitle: String { AppQuitLabel.title(for: name) }
}

/// The popover's Quit (UG-PO8): the window's request and confirmation copy, through the shared `ActionState`, marked as the popover's so
/// the window does not show it too.
@MainActor enum PopoverAppQuit {
    /// What a Top apps row's Quit says when its app closed or started again since the row was drawn (menu bar spec M34).
    static func gone(_ name: String) -> ActionNotice {
        ActionNotice(tone: .info, text: "\(name) closed or restarted since this list was read. Nothing was sent.")
    }

    /// The request to confirm, or `nil` when none opens: a refusal found at the click is posted as the window posts it, and another
    /// action running or another question waiting posts its line; nothing is sent either way.
    static func ask(_ resolution: AppQuit.Resolution, actions: ActionState) -> ActionRequest? {
        switch resolution {
        case .ready(let target):
            var request = ActionCopy.request(app: target)
            request.asker = .popover
            actions.request(request)
            return actions.pending?.id == request.id ? actions.pending : nil
        case .unavailable(let why):
            actions.post(ActionNotice(tone: .warning, text: why))
            return nil
        }
    }

    /// A click on the popover's Quit during open `visit`, end to end. One question at a time, across the window and the popover: while
    /// any confirmation is on screen (`dialogFree` false) or a request waits for its answer, nothing opens and the line says why, so the
    /// question already up still answers for what it names. Otherwise the request opens and `confirm` shows it; without `confirm` (no
    /// popover to stand over) the request is dropped visibly. The result says what the popover's line shows for this click.
    static func quit(_ resolution: @autoclosure () -> AppQuit.Resolution, visit: Int, actions: ActionState, dialogFree: Bool,
                     confirm: ((ActionRequest) -> Void)?) -> PopoverQuitAsk {
        guard dialogFree, actions.pending == nil else {
            actions.post(actions.blocker ?? ActionCopy.questionOpen)
            return PopoverQuitAsk(visit: visit, line: actions.notice)
        }
        guard let request = ask(resolution(), actions: actions) else { return PopoverQuitAsk(visit: visit, line: actions.notice) }
        guard let confirm else {
            actions.confirmationUnavailable()
            return PopoverQuitAsk(visit: visit, line: actions.notice)
        }
        confirm(request)
        return PopoverQuitAsk(visit: visit, request: request.id)
    }
}

/// The popover's last Quit, so its result line shows where it was asked (UG-PO8): in the same open, once answered, never for a
/// cancelled question, and only this Quit's own line, never a notice from elsewhere.
struct PopoverQuitAsk: Equatable, Sendable {
    let visit: Int
    /// `nil` when no question opened: `line` was posted at the click instead.
    let request: UUID?
    /// What was posted at the click in place of a question (a refusal, the busy line, another question waiting).
    let line: ActionNotice?
    var answered: Bool

    /// A question opened for `request`; nothing shows until it is answered.
    init(visit: Int, request: UUID) {
        self.visit = visit
        self.request = request
        line = nil
        answered = false
    }

    /// No question opened; `line`, posted at the click, shows at once.
    init(visit: Int, line: ActionNotice?) {
        self.visit = visit
        request = nil
        self.line = line
        answered = true
    }

    /// This Quit's line: its running line, then its own outcome, until it is dismissed, covered by another notice or the popover opens
    /// again.
    @MainActor func banner(_ actions: ActionState, visit: Int) -> ActionState.Banner? {
        guard visit == self.visit, answered else { return nil }
        if let request {
            if let running = actions.running, running.id == request { return .running(running) }
            return actions.outcome(of: request).map(ActionState.Banner.notice)
        }
        guard let line, actions.notice == line else { return nil }
        return .notice(line)
    }
}
