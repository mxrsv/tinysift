import AppKit
import Foundation
import TinyEngine

/// What a tile, a process line or an agent row carries while it is dragged to `Drop to quit` (PO5, SP89): an identity and nothing else.
/// A drop resolves it against the live state, so a payload never stands in for a process or session that has since ended or been renumbered.
enum QuitDragPayload: Hashable, Sendable {
    /// A tile, by `AppGroup.id`: the app, one process, or every process of a `×N` fold.
    case tile(String)
    /// One process line, by PID plus start time.
    case line(ProcessIdentity)
    /// The root line of a panel (`the app`, `the session`), by its PID plus start time: the whole app or the session, as the panel's
    /// Quit asks, never that process alone.
    case app(ProcessIdentity)
    /// One agent session, by `AgentSession.id`: its root, as the session panel's Quit asks.
    case session(String)
    /// The Agents page's repo row, by `AgentsSessionRow.id`: its idle sessions, as the repo panel's End asks.
    case repo(String)

    private static let tilePrefix = "tiny-quit:group:"
    private static let linePrefix = "tiny-quit:process:"
    private static let appPrefix = "tiny-quit:app:"
    private static let sessionPrefix = "tiny-quit:session:"
    private static let repoPrefix = "tiny-quit:repo:"

    /// The text a drag carries.
    var encoded: String {
        switch self {
        case .tile(let id): Self.tilePrefix + id
        case .line(let identity): "\(Self.linePrefix)\(identity.pid):\(identity.startTime)"
        case .app(let identity): "\(Self.appPrefix)\(identity.pid):\(identity.startTime)"
        case .session(let id): Self.sessionPrefix + id
        case .repo(let id): Self.repoPrefix + id
        }
    }

    init?(encoded: String) {
        if let id = Self.id(encoded, after: Self.tilePrefix) {
            self = .tile(id)
        } else if let id = Self.id(encoded, after: Self.sessionPrefix) {
            self = .session(id)
        } else if let id = Self.id(encoded, after: Self.repoPrefix) {
            self = .repo(id)
        } else if encoded.hasPrefix(Self.linePrefix) {
            guard let identity = Self.identity(encoded, after: Self.linePrefix) else { return nil }
            self = .line(identity)
        } else if encoded.hasPrefix(Self.appPrefix) {
            guard let identity = Self.identity(encoded, after: Self.appPrefix) else { return nil }
            self = .app(identity)
        } else {
            return nil
        }
    }

    /// `pid:startTime` after `prefix`, or nil when the rest is not exactly that.
    private static func identity(_ encoded: String, after prefix: String) -> ProcessIdentity? {
        let parts = encoded.dropFirst(prefix.count).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let pid = UInt32(parts[0]), let start = UInt64(parts[1]) else { return nil }
        return ProcessIdentity(pid: pid, startTime: start)
    }

    /// The non-empty id after `prefix`, or nil when `encoded` does not start with it.
    private static func id(_ encoded: String, after prefix: String) -> String? {
        guard encoded.hasPrefix(prefix) else { return nil }
        let id = String(encoded.dropFirst(prefix.count))
        return id.isEmpty ? nil : id
    }
}

/// The agent sessions a drop resolves against: the sampler's sessions now and which of them an End may take (`AppState.isEndable`).
struct QuitDropSessions {
    var live: [AgentSession] = []
    var endable: (AgentSession) -> Bool = { _ in false }
}

/// The `Drop to quit` zone's rules (PO5, SP89): what a payload resolves to now, whether the zone is enabled and what it says. A drop asks
/// with the same request the panel's Quit (or the line's Quit) builds; it never quits by itself.
@MainActor enum DropToQuit {
    struct Zone: Equatable {
        let label: String
        /// The confirmation a drop opens; `nil` greys the zone and a drop does nothing.
        let request: ActionRequest?

        var enabled: Bool { request != nil }
    }

    static let ended = "This process has ended"
    static let sessionEnded = "This session has ended"

    /// `groups` are the tiles the page draws from, `live` is the sampler's processes now and `sessions` its agent sessions now.
    static func zone(for payload: QuitDragPayload, groups: [AppGroup], live: [FfiProcessInfo],
                     sessions: QuitDropSessions = QuitDropSessions()) -> Zone {
        switch payload {
        // A session's root, wherever its line is drawn (a repo panel lists its sessions by their roots), asks as the session does.
        case .line(let identity): sessions.live.first { $0.root == identity }.map(session) ?? line(identity, live: live)
        case .tile(let id): groups.first { $0.id == id }.map { tile($0, live: live) } ?? Zone(label: ended, request: nil)
        case .app(let identity):
            // The root line of an app's panel is the app; the root line of a session's panel (`the session`) is the session.
            groups.first { $0.isApplication && RAMGroupActions.main(of: $0)?.identity == identity }.map { tile($0, live: live) }
                ?? sessions.live.first { $0.root == identity }.map(session)
                ?? Zone(label: ended, request: nil)
        case .session(let id): sessions.live.first { $0.id == id }.map(session) ?? Zone(label: sessionEnded, request: nil)
        case .repo(let id): repo(id, sessions: sessions)
        }
    }

    /// The session panel's Quit: the session's root, by PID plus start time.
    private static func session(_ session: AgentSession) -> Zone {
        guard session.rootProcess != nil else { return Zone(label: sessionEnded, request: nil) }
        guard let request = AgentsEnd.quitRequest(session, kind: .graceful) else { return refused(session.label) }
        return Zone(label: "Drop to quit \(session.label)", request: request)
    }

    /// The repo panel's End: its sessions that are idle now; one at work is never ended by a drop. The id is the row's
    /// (`AgentsBoardModel`): the whole working directory, or `AgentSessions.unknownFolder` for sessions with none read.
    private static func repo(_ id: String, sessions: QuitDropSessions) -> Zone {
        let members = sessions.live.filter { ($0.directory ?? AgentSessions.unknownFolder) == id }
        guard let first = members.first else { return Zone(label: sessionEnded, request: nil) }
        let name = first.folder ?? AgentSessions.unknownFolder
        let idle = members.filter(sessions.endable)
        let ending = AgentsEnd.eligible(idle)
        let scope: AgentsEndScope = ending.count == 1 ? .session : .repo(name)
        guard let request = AgentsEnd.request(idle, scope: scope) else {
            return Zone(label: "No idle session in \(name) to end", request: nil)
        }
        return Zone(label: ending.count == 1 ? "Drop to end \(ending[0].label)" : "Drop to end \(ending.count) idle sessions in \(name)",
                    request: request)
    }

    /// The zone's one line when Tiny cannot quit the target; the reason is the panel's to give.
    private static func refused(_ name: String) -> Zone { Zone(label: "Can't quit \(name)", request: nil) }

    private static func line(_ identity: ProcessIdentity, live: [FfiProcessInfo]) -> Zone {
        guard let process = PopoverBinding.live(identity, in: live) else { return Zone(label: ended, request: nil) }
        if ActionCopy.eligibility(process) != nil { return refused(process.name) }
        return Zone(label: "Drop to quit \(process.name) (PID \(process.pid))", request: ActionCopy.request(process, kind: .graceful))
    }

    /// The same request as the panel's Quit: all N members of a fold as they stand, the app through `AppQuit`, or the one process.
    private static func tile(_ group: AppGroup, live: [FfiProcessInfo]) -> Zone {
        guard let main = RAMGroupActions.main(of: group), let current = PopoverBinding.live(main.identity, in: live) else {
            return Zone(label: ended, request: nil)
        }
        if !group.isApplication && group.foldedCount > 1 {
            guard let request = StatsDetailActions.foldRequest(group, kind: .graceful, live: live) else { return refused(group.name) }
            let count = StatsDetailPanelModel.foldTargets(group, live: live).count
            return Zone(label: "Drop to quit all \(count) \(group.name)", request: request)
        }
        if ActionCopy.eligibility(current) != nil { return refused(group.name) }
        if group.isApplication {
            switch AppQuit.resolve(group) {
            case .ready(let target): return Zone(label: "Drop to quit \(group.name)", request: ActionCopy.request(app: target))
            case .unavailable: return refused(group.name)
            }
        }
        return Zone(label: "Drop to quit \(group.name)", request: ActionCopy.request(current, kind: .graceful))
    }
}

/// The drag in flight (SP89): set when a tile or a process line starts to be dragged, cleared by a drop or when the mouse button is
/// released. SwiftUI offers no signal for a drag that ends nowhere, so the button's state is watched while one is active.
@MainActor @Observable final class QuitDragState {
    private(set) var active: QuitDragPayload?
    @ObservationIgnored private var watcher: Task<Void, Never>?

    /// A snapshot scene passes `active` to draw the zone mid-drag without a real drag.
    init(active: QuitDragPayload? = nil) { self.active = active }

    func begin(_ payload: QuitDragPayload) {
        active = payload
        watcher?.cancel()
        watcher = Task {
            try? await Task.sleep(for: .milliseconds(250))
            while !Task.isCancelled && NSEvent.pressedMouseButtons != 0 { try? await Task.sleep(for: .milliseconds(100)) }
            if !Task.isCancelled { end() }
        }
    }

    func end() {
        watcher?.cancel()
        watcher = nil
        active = nil
    }
}

/// What a page gives its tiles, its panel and its foot for drag to quit: the drag in flight, the zone a payload resolves to now (against
/// live state) and how a drop asks.
struct QuitDropContext {
    let drag: QuitDragState
    let zone: (QuitDragPayload) -> DropToQuit.Zone
    let ask: (ActionRequest) -> Void

    /// The window's: resolved against the page's groups and the sampler's processes at the moment of asking; a drop only asks through `ConfirmDialog`.
    /// A drop of `items` on the zone: always ends the drag. Asks once, through `ConfirmDialog`, when the text decodes to the payload being
    /// dragged and that payload resolves now to something quittable; anything else (another payload, undecodable text, a target that has
    /// ended or that core refuses) asks nothing. The target is resolved again here, against the state of that moment.
    @MainActor func drop(_ items: [String]) -> Bool {
        defer { drag.end() }
        guard let dropped = items.lazy.compactMap({ QuitDragPayload(encoded: $0) }).first,
              drag.active == nil || drag.active == dropped,
              let request = zone(dropped).request else { return false }
        ask(request)
        return true
    }

    @MainActor static func live(_ drag: QuitDragState, state: AppState, groups: @escaping () -> [AppGroup]) -> QuitDropContext {
        QuitDropContext(drag: drag, zone: { payload in
            DropToQuit.zone(for: payload, groups: groups(), live: state.processes,
                            sessions: QuitDropSessions(live: state.agentSessions, endable: { state.isEndable($0) }))
        }, ask: { state.actions.request($0) })
    }
}
