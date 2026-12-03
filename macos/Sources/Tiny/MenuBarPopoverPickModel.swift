import Foundation
import TinyEngine

/// Picking a row in the redrawn popover and acting on it (UG-PO6 to UG-PO8, plan task 09).
/// Logic types only: the page content and the action row draw them, and the checks feed them without a view.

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

/// The pages whose rows are picked (UG-PO7): CPU, RAM and Battery.
extension PopoverPage {
    var picksRows: Bool { self == .cpu || self == .ram || self == .battery }
}

/// The row a page holds picked (UG-PO6, `[I 7]`): an app by its group and its lead process's PID plus start time, so a relaunched app is
/// another app; a Battery session or the folded agents row by its row only.
struct PopoverPick: Equatable, Sendable {
    let row: ResourceRowID
    let name: String
    /// `nil` for a session or the agents row.
    let key: PopoverProcessKey?

    /// An app group's id, the one `Details` opens and Quit resolves; `nil` for a session or the agents row.
    var group: String? { if case .group(let id) = row { id } else { nil } }
}

/// The pick on the page shown, through one open of the popover (UG-PO6, UG-PO7): a page that opens picks its top row once it has one; a
/// click picks another; the pick stays while its app does, whatever new samples bring, and clears when the app leaves. A new page or a
/// new open starts over.
struct PopoverPicking: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        /// The page opened and has no row yet: the first list's top row is picked.
        case waiting
        case picked(PopoverPick)
        /// The picked app left: the action row stays empty until a click picks again.
        case cleared
    }

    private(set) var page: PopoverPage?
    private(set) var visit: Int?
    private(set) var phase = Phase.waiting

    init() {}

    var pick: PopoverPick? { if case .picked(let pick) = phase { pick } else { nil } }

    /// After the page's rows changed. `rows` is `nil` while the page has no list of the popover's own (the first open): nothing moves.
    func updated(page: PopoverPage, visit: Int, rows: [PopoverPick]?) -> PopoverPicking {
        var next = page == self.page && visit == self.visit ? self : PopoverPicking(page: page, visit: visit)
        guard let rows else { return next }
        switch next.phase {
        case .waiting:
            if let top = rows.first { next.phase = .picked(top) }
        case .picked(let pick):
            if !Self.present(pick, in: rows) { next.phase = .cleared }
        case .cleared:
            break
        }
        return next
    }

    /// A click on a row.
    func picking(_ pick: PopoverPick, page: PopoverPage, visit: Int) -> PopoverPicking {
        var next = PopoverPicking(page: page, visit: visit)
        next.phase = .picked(pick)
        return next
    }

    /// The same row with the same process: an app that quit and opened again under a new PID is not the one picked.
    static func present(_ pick: PopoverPick, in rows: [PopoverPick]) -> Bool {
        rows.contains { $0.row == pick.row && $0.key == pick.key }
    }

    private init(page: PopoverPage, visit: Int) {
        self.page = page
        self.visit = visit
    }
}

extension PopoverReadings {
    /// A picking page's rows as picks, in the order shown (`apps` is the held list for CPU and RAM); `nil` while the popover's own sample
    /// has not listed the processes, so a pick is never taken or cleared on a reading that cannot tell.
    func pickRows(_ page: PopoverPage, apps: [PopoverApp]?) -> [PopoverPick]? {
        guard let leads else { return nil }
        switch page {
        case .cpu, .ram:
            return apps?.map { PopoverPick(row: .group($0.id), name: $0.name, key: leads[$0.id]) }
        case .battery:
            guard case .rows(let rows) = energyList else { return nil }
            // An app that quit can stay in the energy ranking: without a lead in the sample it is no longer present.
            return rows.map { row in
                if case .group(let id) = row.id { PopoverPick(row: row.id, name: row.name, key: leads[id] ?? Self.gone) }
                else { PopoverPick(row: row.id, name: row.name, key: nil) }
            }
        case .agents, .network, .disk:
            return nil
        }
    }

    /// A key no process has: a Battery app missing from the sample never matches a pick.
    private static let gone = PopoverProcessKey(pid: 0, startTime: 0)

    /// Every group's lead process, by group id, from the popover's own sample.
    static func leads(_ groups: [AppGroup]) -> [String: PopoverProcessKey] {
        Dictionary(groups.compactMap { group in group.popoverLead.map { (group.id, $0) } }, uniquingKeysWith: { first, _ in first })
    }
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

/// What a page holds through one open of the popover (UG-PO6): each list's order and the pick. Every open starts over from the rows shown
/// at that moment, whether or not they differ from the last open's, so the lists are frozen and the top row is picked on every open; the
/// view only feeds it.
struct PopoverPageHold: Equatable, Sendable {
    private(set) var lists = PopoverListHold()
    private(set) var picking = PopoverPicking()

    init(picking: PopoverPicking = PopoverPicking()) { self.picking = picking }

    /// The popover opened again (`readings.visit` changed): every list held afresh in its order now, and the pick back to the top row.
    func opened(page: PopoverPage, readings: PopoverReadings, picks: Bool) -> PopoverPageHold {
        var next = PopoverPageHold()
        next.lists = PopoverListHold(visit: readings.visit)
        for kind in [PopoverListKind.cpu, .memory, .largest] {
            if let ids = readings.list(kind)?.map(\.id) { next.lists = next.lists.holding(ids, kind: kind, visit: readings.visit) }
        }
        next.picking = picks ? PopoverPicking().updated(page: page, visit: readings.visit, rows: next.pickRows(page, readings: readings))
            : picking
        return next
    }

    /// A list's ids changed during an open: rows it did not know join at the end.
    func listed(_ ids: [String]?, kind: PopoverListKind, visit: Int) -> PopoverPageHold {
        guard let ids else { return self }
        var next = self
        next.lists = lists.holding(ids, kind: kind, visit: visit)
        return next
    }

    /// The page's rows changed: the pick stays while its app does.
    func repicked(page: PopoverPage, readings: PopoverReadings) -> PopoverPageHold {
        var next = self
        next.picking = picking.updated(page: page, visit: readings.visit, rows: pickRows(page, readings: readings))
        return next
    }

    /// A click on a row.
    func picked(_ pick: PopoverPick, page: PopoverPage, visit: Int) -> PopoverPageHold {
        var next = self
        next.picking = picking.picking(pick, page: page, visit: visit)
        return next
    }

    /// A list in its held order.
    func list(_ kind: PopoverListKind, readings: PopoverReadings) -> [PopoverApp]? {
        readings.list(kind).map { lists.shown($0, kind: kind) }
    }

    /// A picking page's rows as picks, in the order shown.
    func pickRows(_ page: PopoverPage, readings: PopoverReadings) -> [PopoverPick]? {
        readings.pickRows(page, apps: page == .cpu ? list(.cpu, readings: readings) : page == .ram ? list(.memory, readings: readings) : nil)
    }
}
