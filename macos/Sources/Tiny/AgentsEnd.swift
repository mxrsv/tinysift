import Foundation
import TinyEngine

/// What asking one process of an End to quit came back with.
enum EndOutcome: Sendable {
    case outcome(FfiTerminateOutcome)
    case failed(FfiError)
    /// A bridge failure: the signal may or may not have been sent.
    case unknown
}

/// Which sessions an End covers, for the words of its confirmation (PO4, AG5).
enum AgentsEndScope: Equatable, Sendable {
    /// One session: a repo popover's `End…` or `End session…`.
    case session
    /// Every idle session of one repo: the popover's `End all N…`.
    case repo(String)
    /// Every idle session: the Idle header's `End idle sessions…`.
    case idle
}

/// The confirmation of ending sessions (UX4, PO5): it names how many and which, and what it costs, and it carries each session's
/// root as a copied process, so the action stays bound to the PID plus start time it was shown for.
enum AgentsEnd {
    /// Names listed in the sentence before `and N more`.
    static let namedLimit = 3

    /// The sessions an End can reach: a root in this sample that core does not refuse.
    static func eligible(_ sessions: [AgentSession]) -> [AgentSession] {
        sessions.filter { session in session.rootProcess.map { $0.refusal == nil } ?? false }
    }

    /// Quit or Force Quit on one session's root, named by the session so the dialog says what stops (PO3).
    static func quitRequest(_ session: AgentSession, kind: FfiTerminateKind) -> ActionRequest? {
        guard let root = session.rootProcess, root.refusal == nil else { return nil }
        let who = "\(session.tool.displayName) (PID \(root.pid))"
        switch kind {
        case .graceful:
            return ActionRequest(target: .process(root, kind), title: "Quit “\(session.label)”?",
                                 message: "\(who). Unsaved work in it may be lost.", confirmLabel: "Quit", isDestructive: false,
                                 summary: "Quit session “\(session.label)” (PID \(root.pid))")
        case .force:
            return ActionRequest(target: .process(root, kind), title: "Force Quit “\(session.label)”?",
                                 message: "\(who) stops at once and can’t save. Unsaved work in it is lost.", confirmLabel: "Force Quit",
                                 isDestructive: true, summary: "Force Quit session “\(session.label)” (PID \(root.pid))")
        }
    }

    /// Said when an End resolves to no session: asked for `asked`, `found` still live, `idle` of them still idle. Nothing was sent.
    static func nothingSent(asked: Int, found: Int, idle: Int) -> ActionNotice {
        let why: String
        if found == 0 { why = asked == 1 ? "That session is gone." : "Those sessions are gone." }
        else if idle == 0 { why = found == 1 ? "It is working again." : "Every one of them is working again." }
        else { why = idle == 1 ? "It cannot be ended." : "None of them can be ended." }
        return ActionNotice(tone: .info, text: "\(why) Nothing was sent.")
    }

    /// `nil` when none of `sessions` can be ended, so there is no button to press.
    /// `leftOut` counts the sessions the caller dropped before asking (busy again, or gone), so the dialog says so.
    static func request(_ sessions: [AgentSession], scope: AgentsEndScope, leftOut: Int = 0) -> ActionRequest? {
        let ending = eligible(sessions)
        let roots = ending.compactMap(\.rootProcess)
        guard let first = ending.first, !roots.isEmpty else { return nil }
        let skipped = sessions.count - ending.count
        let rest = (skipped > 0 ? " \(skipped) more cannot be ended and keep running." : "")
            + (leftOut > 0 ? " \(leftOut) more are busy again or gone and are left out." : "")
        let pids = roots.map { String($0.pid) }.joined(separator: ", ")
        if ending.count == 1 {
            return ActionRequest(
                target: .processes(roots), title: "End “\(first.label)”?",
                message: "Asks \(first.tool.displayName) (PID \(first.root.pid)) to quit. Unsaved work in it may be lost.\(rest)",
                confirmLabel: "End session", isDestructive: false, summary: "End session “\(first.label)” (PID \(pids))")
        }
        let count = ending.count
        let place: String
        switch scope {
        case .session, .idle: place = ""
        case .repo(let repo): place = " in “\(repo)”"
        }
        let noun = "\(count) idle sessions\(place)"
        return ActionRequest(
            target: .processes(roots), title: "End \(noun)?",
            message: "Each is asked to quit by its own PID: \(names(ending)). Unsaved work in them may be lost.\(rest)",
            confirmLabel: "End \(count) sessions", isDestructive: false, summary: "End \(noun) (PIDs \(pids))")
    }

    /// `a, b, c and 4 more`; names repeat when a repo holds several sessions, so each is followed by nothing more than its label.
    static func names(_ sessions: [AgentSession]) -> String {
        let shown = sessions.prefix(namedLimit).map(\.label)
        let more = sessions.count - shown.count
        switch (shown.count, more) {
        case (_, 0) where shown.count > 1: return shown.dropLast().joined(separator: ", ") + " and " + (shown.last ?? "")
        case (_, 0): return shown.joined()
        default: return shown.joined(separator: ", ") + " and \(more) more"
        }
    }
}

/// The ways an End's process can end other than leaving at once, each with the sentence that counts it.
private enum EndShortfall: CaseIterable {
    case alreadyExited, stillRunning, identityChanged, denied, refused, failed

    func sentence(_ count: Int) -> String {
        let one = count == 1
        switch self {
        case .alreadyExited: return "\(count) had already exited."
        case .stillRunning: return "\(count) \(one ? "is" : "are") still running 2 seconds later."
        case .identityChanged: return "\(count) now \(one ? "belongs" : "belong") to a different process, so nothing was sent to \(one ? "it" : "them")."
        case .denied: return "macOS denied \(count)."
        case .refused: return "TinySift refused \(count)."
        case .failed: return "\(count) failed before anything was sent."
        }
    }

    var tone: ActionNotice.Tone {
        switch self {
        case .alreadyExited: .info
        case .stillRunning, .identityChanged: .warning
        case .denied, .refused, .failed: .failure
        }
    }

    /// The loudest of the tones a notice covers wins: failure over warning over info over success.
    static func worse(_ a: ActionNotice.Tone, _ b: ActionNotice.Tone) -> ActionNotice.Tone {
        let order: [ActionNotice.Tone] = [.success, .info, .warning, .failure]
        return (order.firstIndex(of: a) ?? 0) >= (order.firstIndex(of: b) ?? 0) ? a : b
    }
}

extension ActionCopy {
    /// One notice for the whole End: how many left, and what each of the others did, in words that never claim more than core said.
    static func endAllNotice(_ results: [EndOutcome]) -> ActionNotice {
        var exited = 0
        var unknown = false
        var counts: [EndShortfall: Int] = [:]
        for result in results {
            switch result {
            case .outcome(.exited): exited += 1
            case .outcome(.alreadyExited): counts[.alreadyExited, default: 0] += 1
            case .outcome(.stillRunning): counts[.stillRunning, default: 0] += 1
            case .outcome(.identityChanged): counts[.identityChanged, default: 0] += 1
            case .outcome(.permissionDenied): counts[.denied, default: 0] += 1
            case .outcome(.refused): counts[.refused, default: 0] += 1
            case .failed: counts[.failed, default: 0] += 1
            case .unknown: unknown = true
            }
        }
        var parts = ["Ended \(exited) of \(results.count) \(results.count == 1 ? "session" : "sessions")."]
        var tone = ActionNotice.Tone.success
        for shortfall in EndShortfall.allCases {
            guard let count = counts[shortfall] else { continue }
            parts.append(shortfall.sentence(count))
            tone = EndShortfall.worse(tone, shortfall.tone)
        }
        if unknown {
            parts.append("TinySift could not confirm some results; check before trying again.")
            tone = .unknown
        }
        return ActionNotice(tone: tone, text: parts.joined(separator: " "))
    }
}
