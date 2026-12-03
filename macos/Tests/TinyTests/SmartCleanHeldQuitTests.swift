import Foundation
import TinyEngine

/// UR-M3: which running apps the held line's Quit names, and when the scan starts again by itself. Fakes only: `quit` records the groups it
/// is asked for and answers what the check says; no app is ever asked to quit.
@MainActor enum SmartCleanHeldQuitTests {
    static func run() async throws {
        try mapsProcessesToRunningApps()
        try await rescansOnlyWhenEveryAppIsGone()
        print("PASS: 2 smart clean held quit checks (a name resolves to an app only through a member whose executable is in that app's own bundle, so a command-line tool run from a terminal never names the terminal; one name that is no such app leaves no Quit; the scan starts again only after at least one app was asked and every one is gone, never after a refusal, a Cancel, an app still open, an open question or an empty match)")
    }

    private static func process(_ pid: UInt32, _ name: String, executable: String?) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: nil, isCurrentUser: true, parentPid: nil, startTime: 1, cpuPercent: 0, cpuMeasured: true,
                       memoryBytes: 1, executablePath: executable, refusal: nil)
    }

    private static func group(_ name: String, _ members: [FfiProcessInfo]) -> AppGroup {
        AppGroup(id: name, name: name, bundlePath: "/Applications/\(name).app", members: members)
    }

    private static let running: [AppGroup] = [
        group("Visual Studio Code", [process(1, "Electron", executable: "/Applications/Visual Studio Code.app/Contents/MacOS/Code"),
                                     process(2, "Code Helper", executable: "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper")]),
        group("Safari", [process(3, "Safari", executable: "/Applications/Safari.app/Contents/MacOS/Safari"), process(5, "SafariNoPath", executable: nil)]),
        group("Arc", [process(4, "Arc", executable: "/Applications/Arc.app/Contents/MacOS/Arc")]),
        // `cargo` and `uv` run in a terminal belong to the terminal's group (`AppGroups.make`), outside its bundle.
        group("iTerm2", [process(6, "iTerm2", executable: "/Applications/iTerm2.app/Contents/MacOS/iTerm2"),
                         process(7, "cargo", executable: "/Users/me/.cargo/bin/cargo"), process(8, "uv", executable: nil)]),
    ]

    private static func mapsProcessesToRunningApps() throws {
        func names(_ processes: [String]) -> [String]? { SmartCleanHeldQuitRules.groups(named: processes, in: running)?.map(\.name) }
        try check(names(["Code", "Arc"]) == ["Visual Studio Code", "Arc"], "an executable name in the app's bundle finds its app, in the line's order")
        try check(names(["Electron"]) == ["Visual Studio Code"], "the member's own name finds it too")
        try check(names(["Code", "Code"]) == ["Visual Studio Code"], "an app named twice is asked once")
        try check(names(["Code Helper"]) == nil, "a helper outside Contents/MacOS never names its app")
        try check(names(["cargo"]) == nil && names(["uv"]) == nil, "a command-line tool never names the terminal that started it")
        try check(names(["Arc", "cargo"]) == nil, "one name that is no app bundle leaves no Quit for the whole line")
        try check(names(["iTerm2"]) == ["iTerm2"], "the terminal itself is an app when the line names it")
        try check(names(["Mail", "Arc"]) == nil, "a name not in the sample leaves no Quit")
        try check(names(["SafariNoPath"]) == nil, "a member with no executable path is not in a bundle")
        try check(names([]) == nil, "an empty line names nothing")
    }

    private static func rescansOnlyWhenEveryAppIsGone() async throws {
        func outcome(_ processes: [String], answers: [AppQuitResult]) async -> (rescanned: Bool, asked: [String]?) {
            var asked: [String]?
            var scans = 0
            _ = await SmartCleanHeldQuitRules.run(processes: processes, running: running, quit: { groups in
                asked = groups.map(\.name)
                return answers + Array(repeating: .blocked, count: max(0, groups.count - answers.count))
            }, rescan: { scans += 1 })
            return (scans == 1, asked)
        }
        let all = await outcome(["Code", "Arc"], answers: [.gone, .gone])
        try check(all.rescanned && all.asked == ["Visual Studio Code", "Arc"], "every named app quit: it asks for both, then scans again once")
        let tool = await outcome(["Arc", "cargo"], answers: [])
        try check(!tool.rescanned && tool.asked == nil, "a tool on the line: nobody is asked and nothing scans")
        let missing = await outcome(["Mail"], answers: [])
        try check(!missing.rescanned && missing.asked == nil, "no app matches: no scan from an empty match")
        let refused = await outcome(["Code", "Arc"], answers: [.gone, .refused("Not a macOS app bundle.")])
        try check(!refused.rescanned, "one refusal leaves the line as it is")
        let declined = await outcome(["Code", "Arc"], answers: [.declined, .gone])
        try check(!declined.rescanned, "a Cancel leaves the line as it is")
        let open = await outcome(["Code"], answers: [.stillOpen])
        try check(!open.rescanned, "an app that is still open after the wait leaves the line as it is")
        let blocked = await outcome(["Code", "Arc"], answers: [.blocked, .blocked])
        try check(!blocked.rescanned, "another question already open: nothing happens")
        var scans = 0
        _ = await SmartCleanHeldQuitRules.run(processes: ["Code", "Arc"], running: running, quit: { _ in [.gone] }, rescan: { scans += 1 })
        try check(scans == 0, "fewer answers than apps (the quit was cancelled part way): no scan")
        _ = await SmartCleanHeldQuitRules.run(processes: ["Code"], running: running, quit: { _ in [] }, rescan: { scans += 1 })
        try check(scans == 0, "no answer at all: no scan")
    }
}
