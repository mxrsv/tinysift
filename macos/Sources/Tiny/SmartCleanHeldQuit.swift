import Foundation
import TinyEngine

// UR-M3: the Quit button on Smart Clean's held line (`Quit Safari and Arc to scan Browser Caches.`). Pure rules: which running apps the
// line names, and when the scan starts again by itself. The button that calls them is `SmartCleanHeldQuitButton`.
//
// Public API
//   SmartCleanHeldQuitRules.groups(named:in:)   the running app groups for core's process names
//   SmartCleanHeldQuitRules.run(...)            quit them all and, when every one is gone, scan again

enum SmartCleanHeldQuitRules {
    /// The running apps behind the process names core reported as open, in the line's order, each once; `nil` unless EVERY name is such an
    /// app. A name matches a group only through a member whose executable lies in that group's own bundle (`<bundle>/Contents/MacOS/`), by
    /// that executable's name or the member's name. A command-line tool (`cargo`, `uv`) is grouped under the app that started it (a
    /// terminal), so a child or helper outside the bundle never counts: asking that terminal to quit would be the wrong app. One name with
    /// no bundle of its own, or none in the sample, means no Quit at all and the line reads as it did.
    static func groups(named processes: [String], in running: [AppGroup]) -> [AppGroup]? {
        guard !processes.isEmpty else { return nil }
        var found: [AppGroup] = []
        for process in processes {
            guard let match = running.first(where: { group in group.members.contains { runs(process, member: $0, in: group) } }) else { return nil }
            if !found.contains(where: { $0.id == match.id }) { found.append(match) }
        }
        return found
    }

    private static func runs(_ process: String, member: FfiProcessInfo, in group: AppGroup) -> Bool {
        guard let bundle = group.bundlePath, let path = member.executablePath, path.hasPrefix(bundle + "/Contents/MacOS/") else { return false }
        return URL(fileURLWithPath: path).lastPathComponent == process || member.name == process
    }

    /// Asks each named app to quit and scans again once every one is gone. It does nothing when the names do not all resolve to running
    /// apps, and never scans after a refusal, a Cancel, an app still open, a question already open, or without having asked an app at all.
    /// `quit` asks for each group in turn (`AppQuitControl.quit`); the notice for a refusal is the shared control's. Returns whether the
    /// scan was started.
    @MainActor @discardableResult
    static func run(processes: [String], running: [AppGroup], quit: ([AppGroup]) async -> [AppQuitResult], rescan: () -> Void) async -> Bool {
        guard let groups = groups(named: processes, in: running) else { return false }
        let results = await quit(groups)
        guard !results.isEmpty, results.count == groups.count, results.allSatisfy(\.appIsGone) else { return false }
        rescan()
        return true
    }
}
