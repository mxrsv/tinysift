import Foundation

/// The warning for a Claude Code that runs where session detection does not look (an install it does not know yet). Claude Code
/// writes every session's transcript to `~/.claude/projects/<project>/<session>.jsonl`; a transcript written in the last minute while
/// no `claude` session is seen means one runs unseen. Two such reads a minute apart are needed, so a session that just ended (its
/// last write still fresh) never warns. A session that waits for its user writes nothing and does not warn: missing one is better than
/// a false alarm.
struct UnseenClaudeCheck: Equatable {
    /// How old a transcript write may be to count as a running session.
    static let window: TimeInterval = 60
    /// The least time between two reads of the transcripts folder.
    static let interval: TimeInterval = 60

    private(set) var hits = 0
    private(set) var lastCheck: Date?

    /// The card shows the warning.
    var warns: Bool { hits >= 2 }

    func due(at now: Date) -> Bool { lastCheck.map { now.timeIntervalSince($0) >= Self.interval } ?? true }

    mutating func record(written: Bool, at now: Date) {
        lastCheck = now
        hits = written ? hits + 1 : 0
    }

    /// A Claude Code session is seen, or Claude Code is switched off: nothing to warn about.
    mutating func clear() { self = UnseenClaudeCheck() }

    /// Whether any transcript one folder below `projects` was written within `window` of `now`. Reads only file dates, never contents;
    /// a missing or unreadable folder is no write.
    static func recentlyWritten(projects: URL, now: Date, fileManager: FileManager = .default) -> Bool {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let folders = try? fileManager.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        else { return false }
        return folders.contains { folder in
            let files = (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)) ?? []
            return files.contains { file in
                guard file.pathExtension == "jsonl", let date = try? file.resourceValues(forKeys: Set(keys)).contentModificationDate
                else { return false }
                return now.timeIntervalSince(date) <= window
            }
        }
    }
}
