import Foundation
import TinyEngine

/// Which ports other machines can reach, what a port opens in the browser and the project its server runs in (spec 2026-12-13-widget-board,
/// D374).
@MainActor enum PortReachTests {
    static func run() throws {
        try onlyLoopbackStaysOnThisMac()
        try aPageOpensWhereItAnswers()
        try aSharedPortOpensItsOwnHolder()
        try whatServesNoPageHasNoGlobe()
        try aFolderIsAProjectOnlyWhereProjectsLive()
        try thePopoverGroupsByReach()
        try aTerminalsServerKeepsItsName()
        try aSessionsNameComesFirst()
        try theQuitNamesTheProcessAndItsFolder()
        try withoutTheSwitchTheListIsAsBefore()
        print("PASS: 10 port reach checks (loopback, pages, a shared port, no pages, projects, groups, a terminal's server, a session's name, the Quit's words, off)")
    }

    private static let home = "/Users/me"

    private static func process(_ pid: UInt32, _ name: String, path: String? = nil, parent: UInt32 = 1) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: 1, cpuPercent: 1, cpuMeasured: true,
                       memoryBytes: 1 << 20, executablePath: path, cpuTimeNs: nil, responsiblePid: nil, responsibleStartTime: nil, role: nil, refusal: nil)
    }

    private static func row(_ port: UInt16, _ owner: FfiProcessInfo?, _ addresses: [String] = ["*"], blocked: String? = nil) -> PortRow {
        PortRow(port: port, pid: owner?.pid ?? 99, addresses: addresses, process: owner, blockedReason: blocked)
    }

    private static func onlyLoopbackStaysOnThisMac() throws {
        for address in ["127.0.0.1", "127.0.0.53", "[::1]", "::1", "localhost", "[fe80::1%lo0]", "[::ffff:127.0.0.1]"] {
            try check(PortReach.isLoopback(address), "\(address) is this Mac's own")
        }
        for address in ["*", "0.0.0.0", "[::]", "192.168.1.5", "[fe80::1c2%en0]", "[fd00::1]", "[::ffff:10.0.0.2]", "[127::1]"] {
            try check(!PortReach.isLoopback(address), "\(address) is reachable")
        }
        let node = process(1, "node")
        try check(PortReach.isOpen(row(1, node, ["127.0.0.1", "*"])), "one open socket is enough")
        try check(!PortReach.isOpen(row(1, node, ["127.0.0.1", "[::1]"])), "both loopbacks stay here")
    }

    private static func aPageOpensWhereItAnswers() throws {
        func page(_ addresses: [String]) -> String? { PortReach.page(row(3000, process(1, "node"), addresses), in: [])?.absoluteString }
        for local in [["*"], ["127.0.0.1"], ["[::1]"], ["192.168.1.5", "*"]] { try check(page(local) == "http://localhost:3000", "\(local): \(page(local) ?? "none")") }
        try check(page(["192.168.1.5"]) == "http://192.168.1.5:3000", "bound to one address it answers only there")
        try check(page(["127.0.0.2"]) == "http://127.0.0.2:3000", "localhost is not every loopback address")
        try check(page(["[fd00::1]"]) == "http://[fd00::1]:3000", page(["[fd00::1]"]) ?? "none")
        try check(page(["[fe80::1%en0]"]) == nil, "a URL cannot name an interface")
    }

    private static func aSharedPortOpensItsOwnHolder() throws {
        func pages(_ one: [String], _ two: [String]) -> [String?] {
            let rows = [row(3000, process(1, "node"), one), row(3000, process(2, "node"), two)]
            return rows.map { PortReach.page($0, in: rows)?.absoluteString }
        }
        try check(pages(["127.0.0.1"], ["[::1]"]) == ["http://127.0.0.1:3000", "http://[::1]:3000"], "\(pages(["127.0.0.1"], ["[::1]"]))")
        try check(pages(["127.0.0.1"], ["*"]) == ["http://127.0.0.1:3000", nil], "the one on every address has no address of its own")
        try check(pages(["*"], ["*"]) == [nil, nil], "two servers may each hold every address, one of IPv4 and one of IPv6")
        try check(pages(["*"], ["192.168.1.5"]) == ["http://localhost:3000", "http://192.168.1.5:3000"], "one that localhost never reaches is no doubt")
        try check(pages(["*"], ["127.0.0.2"]) == ["http://localhost:3000", "http://127.0.0.2:3000"], "another loopback address takes nothing from localhost")
        try check(pages(["*"], ["[::ffff:127.0.0.1]"])[0] == nil, "an IPv4 loopback written as IPv6 answers localhost too")
    }

    private static func whatServesNoPageHasNoGlobe() throws {
        try check(PortReach.page(row(5433, process(1, "postgres")), in: []) == nil && PortReach.page(row(5432, process(1, "com.docker.backend")), in: []) == nil, "databases, by name and by port")
        try check(PortReach.page(row(5000, process(1, "ControlCenter", path: "/System/Library/CoreServices/ControlCenter.app/x")), in: []) == nil, "macOS's own")
        try check(PortReach.page(row(8000, process(1, "node"), blocked: "no"), in: []) == nil && PortReach.page(row(8000, nil), in: []) == nil, "nor an owner TinySift may not act on")
        try check(PortReach.page(row(8000, process(1, "php", path: "/usr/bin/php")), in: []) != nil, "a server run with a system tool has one")
    }

    private static func aFolderIsAProjectOnlyWhereProjectsLive() throws {
        for path in ["/Users/me/dev/landing", "/Users/me/landing", "/Volumes/Work/landing", "/Users/me/.codex/worktrees/1f2e/landing", "/Users/me/dev/app/.claude/worktrees/fix"] {
            try check(PortReach.holdsProjects(path, home: home), path)
        }
        for path in ["/", "/Users/me", "/Users/me/Library/Containers/x", "/Users/me/.postgres", "/Users/me/.codex/worktrees", "/opt/homebrew/var", "/Users/meg/dev",
                     "/Volumes/Work", "/private/var/folders/x"] {
            try check(!PortReach.holdsProjects(path, home: home), path)
        }
    }

    private static let code = process(11, "Code Helper (Plugin)", path: "/Applications/Code.app/Contents/Helper")
    private static let site = process(12, "node")
    private static let list = PortsDisplay.rows([row(3000, site, ["*"]), row(3000, process(13, "node"), ["127.0.0.1"]), row(4321, site, ["127.0.0.1"]), row(8081, code)], caveat: "c")
    private static let editor = AppGroup(id: "code", name: "VS Code", bundlePath: "/Applications/Code.app", members: [code])
    private static let reach = PortReach(folders: [11: "/Users/me/dev/winch", 12: "/Users/me/dev/tinycore", 13: "/"], home: home)

    private static func thePopoverGroupsByReach() throws {
        let detail = BoardPortsDetail(list, groups: [editor], sessions: [], reach: reach)
        try check(detail.figure == "3 open" && detail.caption == "2 can be reached from your network", "\(detail.caption ?? "none")")
        try check(detail.sections.map(\.title) == ["Open to your network", "This Mac only"] && detail.sections.map { $0.rows.map(\.id) } == [["3000:12", "8081:11"], ["3000:13", "4321:12"]],
                  "\(detail.sections)")
        try check(detail.sections[0].rows.map(\.name) == ["node", "VS Code"] && detail.sections[0].rows.map(\.folder) == ["tinycore", "winch"], "an app by its name, each with its project")
        try check(detail.sections[1].rows[0].folder == nil, "no project, no word")
        try check(detail.sections[0].rows[1].quitLabel == "Quit Code Helper (Plugin) on port 8081", "the Quit names what it stops")
        let local = PortsDisplay.rows([row(4321, site, ["127.0.0.1"])], caveat: "c")
        let one = BoardPortsDetail(local, groups: [], sessions: [], reach: reach)
        try check(one.caption == "Only this Mac can reach it" && one.sections.map(\.title) == ["This Mac only"], "an empty group is not drawn")
    }

    private static func aTerminalsServerKeepsItsName() throws {
        let server = process(30, "node", path: "/opt/homebrew/bin/node")
        let terminal = AppGroup(id: "t", name: "Terminal", bundlePath: "/System/Applications/Utilities/Terminal.app", members: [server])
        let shown = BoardPortsDetail(.rows([row(3000, server)], caveat: "c"), groups: [terminal], sessions: [], reach: reach).rows[0]
        try check(shown.name == "node" && shown.quitLabel == "Quit node on port 3000", "\(shown)")
        try check(!PortReach.isOwn(process(1, "x", path: "/Applications/Code.app.old/x"), of: "/Applications/Code.app"), "a name that only starts the same")
    }

    private static func aSessionsNameComesFirst() throws {
        let claude = process(20, "claude"), server = process(21, "node", parent: 20)
        let sessions = AgentSessions.make([claude, server], workingDirectories: [20: "/Users/me/dev/landing"])
        let ports = PortsDisplay.rows([row(3000, server)], caveat: "c"), reach = PortReach(folders: [21: "/Users/me/dev/landing/web"], home: home)
        let shown = BoardPortsDetail(ports, groups: [], sessions: sessions, reach: reach).rows[0]
        try check(shown.folder == "landing" && shown.icon == .tool(.claudeCode), "\(shown)")
        let asked = BoardPortsDetail.quitRequest("3000:21", in: ports, groups: [], sessions: sessions, reach: reach)?.message
        try check(asked?.contains("session “landing”") == true && asked?.contains("It runs in") == false, asked ?? "none")
    }

    private static func theQuitNamesTheProcessAndItsFolder() throws {
        let asked = BoardPortsDetail.quitRequest("8081:11", in: list, groups: [editor], sessions: [], reach: reach)
        try check(asked?.title == "Quit “Code Helper (Plugin)” on port 8081?"
            && asked?.message == "PID 11 holds port 8081. It is part of VS Code. It runs in ~/dev/winch. Unsaved work in it may be lost.", asked?.message ?? "none")
    }

    private static func withoutTheSwitchTheListIsAsBefore() throws {
        try check(!PortReachSwitch.isOn, "a release keeps it off")
        let detail = BoardPortsDetail(list, groups: [editor], sessions: [])
        try check(detail.sections.isEmpty && detail.caption == "Held by 3 processes" && detail.rows.allSatisfy { $0.page == nil && $0.folder == nil }
            && detail.rows[3].name == "Code Helper (Plugin)", "\(detail)")
    }
}
