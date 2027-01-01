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

    /// As `AppState.searchPages`: no Overview, and Applications beside the listed pages.
    static var pages: [(screen: AppState.Screen, title: String)] {
        (AppState.Screen.listed.filter { $0 != .overview } + [.apps]).map { (screen: $0, title: $0.title) }
    }

    /// Two apps that are not running, one whose size is still being read.
    static let installed = [
        SearchSources.InstalledApp(name: "Notion", path: "/Applications/Notion.app", bytes: 1_100_000_000),
        SearchSources.InstalledApp(name: "Sketch", path: "/Applications/Sketch.app", bytes: nil),
    ]

    static func sources(locked: Bool = false) -> SearchSources {
        SearchSources(groups: groups, sessions: sessions, ports: ports, pages: pages, installed: installed,
                      settings: SearchWords.settings, sessionsLocked: locked)
    }

    /// A disk with 14.9 GB free, and what Smart Clean would take toward 40 and 100 GB (D371).
    static var goal: SearchCommandSources.Goal {
        let free: UInt64 = 14_900_000_000
        func reading(_ target: UInt64) -> SpaceGoalReading {
            SpaceGoalReading(target: target, free: free, ticked: 21_500_000_000, whole: 28_900_000_000, adds: ["simulators"], groups: [
                .init(id: "user-caches", name: "App Caches", bytes: 9_400_000_000), .init(id: "out", name: "Project Output", bytes: 8_200_000_000),
                .init(id: FoundMore.simulatorsID, name: "Simulators", bytes: 7_400_000_000, suggested: true), .init(id: "pkg", name: "Package Caches", bytes: 3_900_000_000),
            ])
        }
        var goal = SearchCommandSources.Goal(free: free, total: 494_400_000_000)
        for asked in [SpaceGoal.free(40_000_000_000), .more(40_000_000_000), .free(100_000_000_000), .more(100_000_000_000)] {
            goal.readings[asked] = reading(asked.target(free: free))
        }
        goal.places = [.init(screen: .largeFiles, title: "Large Files", found: "48.3 GB"), .init(screen: .projects, title: "Projects", found: "8.4 GB"),
                       .init(screen: .duplicates, title: "Duplicates", found: "3.4 GB")]
        return goal
    }

    /// What the board already holds for the commands beside them (D340).
    static var commands: SearchCommandSources {
        var held = SearchCommandSources()
        held.smartClean = .init(phase: .results, found: "up to 992 MB", groups: [
            SearchFact(label: "App caches", value: "612 MB"), SearchFact(label: "Developer caches", value: "240 MB"),
            SearchFact(label: "Downloaded packages", value: "110 MB"), SearchFact(label: "Logs", value: "30 MB"),
        ], age: "scanned 2 hours ago", cleanable: true)
        held.trash = .init(size: "3.1 GB", items: 214)
        held.apps = [
            .init(name: "Google Chrome", path: "/Applications/Google Chrome.app", bytes: 1_400_000_000, lastUsed: "Now", running: true, update: "144.0"),
            .init(name: "Figma", path: "/Applications/Figma.app", bytes: 412_000_000, lastUsed: "Now", running: true, update: "126.2"),
            .init(name: "Notion", path: "/Applications/Notion.app", bytes: 1_100_000_000, lastUsed: "3 months ago"),
        ]
        held.browsers = [.init(name: "Google Chrome", size: "1.2 GB", profiles: 3, extensions: 14)]
        held.files = [.init(name: "chrome-profile-backup.zip", path: "/Users/me/Downloads/chrome-profile-backup.zip", size: "840 MB")]
        held.logins = [.init(id: "chrome", name: "Chrome updater", owner: "Google Chrome", on: true, running: false, starts: "On a schedule")]
        held.updates = held.apps.compactMap { app in app.update.map { SearchFact(label: app.name, value: $0) } }
        held.tools = [.init(screen: .projects, title: AppState.Screen.projects.title, scanning: false),
                      .init(screen: .largeFiles, title: AppState.Screen.largeFiles.title, scanning: false)]
        held.toggles = [.openAtLogin: true, .sharesUsage: false]
        return held
    }
}
#endif
