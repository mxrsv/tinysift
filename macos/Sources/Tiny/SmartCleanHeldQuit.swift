import Foundation
import TinyEngine

// Which running app a name on Smart Clean's lines about open apps is (`SmartCleanHeldCaches`), so its Quit asks the right one.
//
// Public API
//   SmartCleanHeldQuitRules.groups(named:in:)   the running app groups for core's process names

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
}
