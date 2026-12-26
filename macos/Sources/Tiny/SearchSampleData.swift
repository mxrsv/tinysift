#if TINY_SNAPSHOTS || TINY_LOGIC_CHECKS
import Foundation
import TinyEngine

/// The search mock's Mac as the process list, sessions and listeners
/// the app would hold: two `tinysift` sessions, the first with a playwright server and a build under it, five apps and background
/// processes, and the ports those sessions listen on. The scenes draw it and the checks rank it, so the order the mock shows for
/// `tiny` is asserted against the same data. Never compiled into a release.
@MainActor enum SearchSampleData {
    private static let mebibyte: UInt64 = 1 << 20
    private static let base: UInt64 = 1_762_400_000
    private static let home = "/Users/me/Documents/Development/"

    private static func process(_ pid: UInt32, _ name: String, parent: UInt32 = 1, start: UInt64, cpu: Float, megabytes: UInt64,
                                path: String? = nil, refusal: FfiRefusal? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: base + start, cpuPercent: cpu,
                       cpuMeasured: true, memoryBytes: megabytes * mebibyte, executablePath: path, refusal: refusal)
    }

    static let processes: [FfiProcessInfo] = [
        process(58_101, "zsh", start: 100, cpu: 0, megabytes: 4),
        process(58_112, "claude", parent: 58_101, start: 110, cpu: 2, megabytes: 952, path: "/Users/me/.local/bin/claude"),
        process(59_584, "zsh", start: 900, cpu: 0, megabytes: 4),
        process(59_953, "claude", parent: 59_584, start: 910, cpu: 61, megabytes: 2_150, path: "/Users/me/.local/bin/claude"),
        process(60_110, "node  (mcp: playwright)", parent: 59_953, start: 920, cpu: 22, megabytes: 210,
                path: "/opt/homebrew/bin/node"),
        process(60_412, "swift-build", parent: 59_953, start: 930, cpu: 12, megabytes: 160, path: "/usr/bin/swift-build"),
        process(60_488, "swift-frontend", parent: 60_412, start: 940, cpu: 17, megabytes: 40, path: "/usr/bin/swift-frontend"),
        process(61_190, "zsh", start: 500, cpu: 0, megabytes: 4),
        process(61_204, "claude", parent: 61_190, start: 510, cpu: 4, megabytes: 976, path: "/Users/me/.local/bin/claude"),
        process(64_402, "zsh", start: 600, cpu: 0, megabytes: 4),
        process(64_410, "codex", parent: 64_402, start: 610, cpu: 6, megabytes: 515, path: "/opt/homebrew/bin/codex"),
        process(900, "Xcode", start: 10, cpu: 112, megabytes: 3_480, path: "/Applications/Xcode.app/Contents/MacOS/Xcode"),
        process(910, "Google Chrome", start: 20, cpu: 31, megabytes: 4_120, path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"),
        process(920, "Figma", start: 30, cpu: 12, megabytes: 1_630, path: "/Applications/Figma.app/Contents/MacOS/Figma"),
        process(930, "WindowServer", start: 1, cpu: 11, megabytes: 920, refusal: .systemProcess),
        process(940, "Slack", start: 40, cpu: 3, megabytes: 780, path: "/Applications/Slack.app/Contents/MacOS/Slack"),
    ]

    private static let folders: [UInt32: String] = [
        58_112: home + "Personal/tinysift", 59_953: home + "Personal/tinysift", 61_204: home + "weather-api", 64_410: home + "sample-deck",
    ]

    static var sessions: [AgentSession] { AgentSessions.make(processes, workingDirectories: folders) }
    static var groups: [AppGroup] { AppGroups.make(processes) }

    /// The listeners of the mock's sessions: both `tinysift (2)` ports, and the Codex session's dev server.
    static var ports: [PortRow] {
        func row(_ port: UInt16, _ pid: UInt32) -> PortRow {
            PortRow(port: port, pid: pid, addresses: ["127.0.0.1"], process: processes.first { $0.pid == pid }, blockedReason: nil)
        }
        return [row(3_001, 60_110), row(52_993, 59_953), row(5_173, 64_410)]
    }

    /// The sidebar's pages, as a development build lists them.
    static var pages: [(screen: AppState.Screen, title: String)] {
        AppState.Screen.listed.map { (screen: $0, title: $0.title) }
    }

    /// Two apps that are not running, one whose size is still being read.
    static let installed = [
        SearchSources.InstalledApp(name: "Notion", path: "/Applications/Notion.app", bytes: 1_100_000_000),
        SearchSources.InstalledApp(name: "Sketch", path: "/Applications/Sketch.app", bytes: nil),
    ]

    static func sources(locked: Bool = false, words: Bool = false) -> SearchSources {
        // As `AppState.searchPages`: no Overview, and Applications beside the listed pages.
        let board = pages.filter { $0.screen != .overview } + [(screen: .apps, title: AppState.Screen.apps.title)]
        return SearchSources(groups: groups, sessions: sessions, ports: ports, pages: words ? board : pages, installed: words ? installed : [],
                      settings: words ? SearchWords.settings : [], words: words, sessionsLocked: locked)
    }
}
#endif
