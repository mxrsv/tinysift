import AppKit
import TinyEngine

// Which running app a name on Smart Clean's lines about open apps is (`SmartCleanHeldCaches`), so its Quit asks the right one.
//
// Public API
//   SmartCleanHeldQuitRules.groups(named:in:)   the running app groups for core's process names
//   RunningApp                                  an app macOS lists as open now, for one the last process sample missed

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

/// An app macOS lists as open now. The process sample can be older than the scan that found the app's caches (Chrome opened since, or the
/// window was covered), and an app missing from it would leave the line about open apps without a word.
struct RunningApp {
    let pid: UInt32
    let name: String
    let executablePath: String

    /// Its group, enough to name it and find its bundle. Its process has no start time and no refusal: a Quit reads both at the press
    /// (`AppState.resolveUninstallQuit`). `nil` for a helper inside another app, as in the process sample.
    var group: AppGroup? {
        guard let bundle = AppGroups.bundlePath(for: executablePath),
              (executablePath as NSString).deletingLastPathComponent == bundle + "/Contents/MacOS" else { return nil }
        let process = FfiProcessInfo(pid: pid, name: URL(fileURLWithPath: executablePath).lastPathComponent, user: nil, isCurrentUser: true,
                                     parentPid: nil, startTime: 0, cpuPercent: nil, cpuMeasured: false, memoryBytes: nil,
                                     executablePath: executablePath, refusal: nil)
        return AppGroup(id: "app:\(bundle)", name: name, bundlePath: bundle, members: [process])
    }

    @MainActor static func now() -> [RunningApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard !app.isTerminated, let pid = UInt32(exactly: app.processIdentifier), let executable = app.executableURL else { return nil }
            let path = executable.path
            return RunningApp(pid: pid, name: app.localizedName ?? executable.lastPathComponent, executablePath: path)
        }
    }
}
