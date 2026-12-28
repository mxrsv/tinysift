import Foundation
import TinyEngine

/// Which running app a name on a line about open apps is. No app is ever asked to quit.
@MainActor enum SmartCleanHeldQuitTests {
    static func run() throws {
        try mapsProcessesToRunningApps()
        print("PASS: 1 smart clean held quit check (a name resolves to an app only through a member whose executable is in that app's own "
              + "bundle, so a command-line tool run from a terminal never names the terminal; one name that is no such app leaves no Quit)")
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
}
