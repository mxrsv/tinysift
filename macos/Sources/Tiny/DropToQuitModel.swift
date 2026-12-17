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

