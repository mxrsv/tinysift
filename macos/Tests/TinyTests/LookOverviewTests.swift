import Foundation
import TinyEngine

/// The new Overview (section 3.2, revised 2026-11-16): the table's rows that fit (NL-F12,
/// NL-F36), Storage in three parts that add up (NL-F13, AC-O3), Cleanup read-only (NL-F60, AC-G6), Active Agents from the table of
/// names with OpenCode and Antigravity and the window with least left (NL-F15, AC-O5, AC-O6; spec 2026-11-29-gemini-cli-agent AG-01, AG-04), the 24 h store across a Quit and a gap (NL-F02, AC-G3),
/// and the table's sort and CPU share (AC-C3). Cleanup runs against `FakeCleanEngine`; nothing is removed.
@MainActor enum LookOverviewTests {
    private typealias T = CleanTests

    static func run() async throws {
        try theTableShowsElevenRowsAtEverySize()
        try storageAddsUpToUsed()
        try await appsFollowTheListAfterWaitingAndRuns()
        try systemVolumesAreTheContainersOwn()
        try await theSystemReadIsBounded()
        try agentsComeFromTheTableOfNames()
        try antigravityIsRecognisedByItsProcess()
        try agentsShowTheWindowWithLeastLeft()
        try await theSidebarCountsWhatTheCardCounts()
        try theDayRecordKeepsAMinuteAndBreaksAtGaps()
        try await theDayRecordOutlivesAQuit()
        try theRangeOpensTwentyFourHoursAfterSix()
        try tableRowsReadAShareOfTheMacAndSort()
        try readingCardsSayCoresAndNeverZero()
        print(
            "PASS: 13 new Overview checks (eleven rows, Storage parts add up with Apps as read, Apps asked again once a Waiting list can be read and after an update, system volumes, bounded diskutil, tool table with OpenCode, Antigravity by its agy process, least-left window, sidebar counts what the card counts, day record minutes and gaps, day record across Quit, 24h opens after 6h, table share and sort, reading cards)"
        )
    }

    // MARK: Table

    private static let footer: CGFloat = 38.4

    /// The area under the title and above the footer that `rowsThatFit` measures, for a table drawn `height` tall.
    private static func body(_ height: CGFloat) -> CGFloat { height - LookTableLayout.titleHeight - footer }

    private static func theTableShowsElevenRowsAtEverySize() throws {
        // Overview draws its table as tall as eleven rows and `N more` (NL-F12), whatever the window: the page scrolls at 1024 × 640.
        let eleven = LookTableLayout.height(rows: 11, more: true, footer: footer)
        try check(LookTableLayout.rowsThatFit(height: body(eleven), total: 24, cap: 11) == 11, "eleven rows and `13 more` in the table's own height")
        let exact = LookTableLayout.height(rows: 11, more: false, footer: footer)
        try check(LookTableLayout.rowsThatFit(height: body(exact), total: 11, cap: 11) == 11, "eleven rows with nothing left over: no `N more`")
        try check(LookTableLayout.rowsThatFit(height: body(eleven + 200), total: 24, cap: 11) == 11, "a taller card still shows at most eleven")
        let five = LookTableLayout.height(rows: 5, more: false, footer: footer)
        try check(LookTableLayout.rowsThatFit(height: body(five), total: 5, cap: 11) == 5, "five apps, five rows")
        // Before the fix the table took the right column's height when Cleanup was short: 316 pt drew five rows and `19 more` (at
        // 30.7-pt rows; four at today's 34).
        try check(LookTableLayout.rowsThatFit(height: body(316), total: 24, cap: 11) < 11, "the old height drew too few: the table must not take it")
        try check(eleven >= 316 + 5 * 30, "the table's own height is far above it")
    }

    // MARK: Storage

    private static func storageAddsUpToUsed() throws {
        let disk = FfiDiskCapacity(name: "HD", mountPoint: "/", totalBytes: 494_384_795_648, availableBytes: 40_500_000_000)
        let storage = try unwrap(LookStorage(disk, apps: 22_900_000_000, system: 27_800_000_000), "storage")
        let parts = try unwrap(storage.parts, "three parts and Free")
        try check(parts.map(\.name) == ["Apps", "System", "Files", "Free"], "the legend's order: \(parts.map(\.name))")
        let used = disk.totalBytes - disk.availableBytes
        try check(storage.usedBytes == used, "used = total − available")
        try check(parts.prefix(3).reduce(0) { $0 + $1.bytes } == used, "Apps + System + Files = used")
        try check(parts.reduce(0) { $0 + $1.bytes } == disk.totalBytes, "with Free, the whole disk")
        try check(parts[0].bytes == 22_900_000_000 && parts[1].bytes == 27_800_000_000, "Apps and System as read")
        try check(parts.allSatisfy { $0.drawn == $0.bytes }, "while they fit, the bar draws what the legend says")
        // APFS counts purgeable space as available, so the two read parts can exceed used: the bar shrinks them together into used and
        // Files is empty, but the legend says each as read, so Apps is the Applications page's total (AC-O3).
        let tight = try unwrap(LookStorage(FfiDiskCapacity(name: "HD", mountPoint: "/", totalBytes: 100, availableBytes: 70), apps: 25, system: 15)?.parts, "parts")
        try check(tight.prefix(3).reduce(0) { $0 + $1.drawn } == 30 && tight[2].drawn == 0, "the bar is scaled to used: \(tight.map(\.drawn))")
        try check(tight.reduce(0) { $0 + $1.drawn } == 100, "the bar still adds up to the disk")
        try check(tight[0].bytes == 25 && tight[1].bytes == 15 && tight[2].bytes == 0, "the legend says Apps and System as read: \(tight.map(\.bytes))")
        try check(LookStorage(disk, apps: nil, system: 27_800_000_000)?.parts == nil, "Apps unread: no split, never a guess")
        try check(LookStorage(disk, apps: 1, system: nil)?.parts == nil, "System unread: no split")
        let app = { (path: String, size: UInt64) in
            FfiInstalledApp(appId: path, name: path, bundleId: nil, path: path, sizeBytes: size, lastUsedDays: nil, blockedReason: nil)
        }
        try check(LookStorage.appsBytes([app("/Applications/A.app", 5), app("/Applications/Utilities/B.app", 7), app("/Users/me/Applications/C.app", 100)]) == 12,
                  "Apps counts what /Applications holds, as the Applications page lists it")
        try check(LookStorage.appsBytes([]) == nil, "no list read: unknown, never zero")
        let listed = [app("/Applications/A.app", 440_000_000_000)]
        let shown = try unwrap(LookStorage(disk, apps: LookStorage.appsBytes(listed), system: 27_800_000_000)?.parts?.first, "Apps")
        try check(shown.text == "\(LookOverviewModel.decimalGB(440_000_000_000)) GB" && shown.drawn < shown.bytes,
                  "Apps reads the Applications list's total even when the bar has to shrink it: \(shown.text)")
    }

    /// A `diskutil` that never answers is stopped after the timeout; the reading clears and is tried again at the normal interval.
    private static func theSystemReadIsBounded() async throws {
        // The caller must never go on while the tool is still to be stopped: 200 short waits, each read the moment it ends.
        var unstopped = 0
        for _ in 0..<200 {
            let tool = HungTool()
            let data = await LookToolRunner.output(of: tool, timeout: 0.005)
            if data != nil || !tool.stopped { unstopped += 1 }
        }
        try check(unstopped == 0, "a timed-out tool is stopped before its caller goes on: \(unstopped) of 200 waits ended first")
        let hung = HungTool()
        defer { hung.release() }
        let started = Date()
        let answer = await LookSystemVolumes.read(timeout: 0.2, device: { "disk3s5" }, run: { hung })
        try check(answer == nil && hung.stopped, "no answer after the timeout: unknown, and the tool is stopped")
        try check(Date().timeIntervalSince(started) < 3, "the wait is bounded: \(Date().timeIntervalSince(started)) s")
        let deaf = HungTool(stopReleases: false)
        defer { deaf.release() }
        let split = LookStorageSplitState(defaults: UserDefaults(suiteName: "tinysift-look-storage-split") ?? .standard) {
            await LookSystemVolumes.read(timeout: 0.2, device: { "disk3s5" }, run: { deaf })
        }
        let now = Date()
        await split.refreshIfNeeded(now: now)?.value
        try check(split.systemBytes == nil && deaf.stopped, "a tool that ignores the stop still ends the wait")
        try check(split.refreshIfNeeded(now: now.addingTimeInterval(60)) == nil, "not again before the interval")
        let retry = split.refreshIfNeeded(now: now.addingTimeInterval(LookStorageSplitState.interval))
        try check(retry != nil, "the reading cleared: tried again at the normal interval")
        await retry?.value
        let plist = try PropertyListSerialization.data(fromPropertyList: ["Containers": [["Volumes": [
            ["DeviceIdentifier": "disk3s5", "Roles": ["Data"], "CapacityInUse": NSNumber(value: 9)],
            ["DeviceIdentifier": "disk3s1", "Roles": ["System"], "CapacityInUse": NSNumber(value: 7)]]]]], format: .xml, options: 0)
        let read = await LookSystemVolumes.read(timeout: 2, device: { "disk3s5" }, run: { AnsweringTool(plist) })
        try check(read == 7, "a tool that answers is parsed: \(String(describing: read))")
        try check(LookProcessRun.environment == ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"], "a fixed, minimal environment")
    }

    /// A tool that writes nothing until it is stopped (or, with `stopReleases` off, until the check ends).
    private final class HungTool: LookToolRun, @unchecked Sendable {
        private let gate = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var wasStopped = false
        let stopReleases: Bool
        init(stopReleases: Bool = true) { self.stopReleases = stopReleases }
        var stopped: Bool { lock.withLock { wasStopped } }
        func start() throws {}
        func output() -> Data {
            gate.wait()
            return Data()
        }
        func exitStatus() -> Int32 { 15 }
        func stop() {
            lock.withLock { wasStopped = true }
            if stopReleases { gate.signal() }
        }
        func release() { gate.signal() }
    }

    private final class AnsweringTool: LookToolRun, @unchecked Sendable {
        let data: Data
        init(_ data: Data) { self.data = data }
        func start() throws {}
        func output() -> Data { data }
        func exitStatus() -> Int32 { 0 }
        func stop() {}
    }

    private static func systemVolumesAreTheContainersOwn() throws {
        let volume = { (device: String, roles: [String], used: UInt64) -> [String: Any] in
            ["DeviceIdentifier": device, "Roles": roles, "CapacityInUse": NSNumber(value: used)]
        }
        let plist: [String: Any] = ["Containers": [
            ["Volumes": [volume("disk1s1", ["Recovery"], 2_500_000_000)]],
            ["Volumes": [volume("disk3s1", ["System"], 13_946_662_912), volume("disk3s2", ["Preboot"], 11_176_767_488),
                         volume("disk3s3", ["Recovery"], 1_516_220_416), volume("disk3s4", ["Update"], 84_262_912),
                         volume("disk3s5", ["Data"], 425_922_117_632), volume("disk3s6", ["VM"], 1_073_766_400),
                         volume("disk3s7", [], 9_000_000_000)]],
        ]]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        let system = try unwrap(LookSystemVolumes.systemBytes(plist: data, dataDevice: "disk3s5"), "the Data volume's container")
        try check(system == 13_946_662_912 + 11_176_767_488 + 1_516_220_416 + 84_262_912 + 1_073_766_400,
                  "System, Preboot, Recovery, Update and VM of the startup container; not Data, not a user volume, not another container")
        try check(LookSystemVolumes.systemBytes(plist: data, dataDevice: "disk9s9") == nil, "no such volume: unknown")
        try check(LookSystemVolumes.systemBytes(plist: Data("junk".utf8), dataDevice: "disk3s5") == nil, "a broken answer: unknown")
    }

    // MARK: Agents

    /// The build review's finding: the Applications list answered Waiting as Overview opened and Overview never asked again, so Apps kept
    /// the saved total until the Applications page was opened. Now Overview asks once more when it can be read, never in a loop, and a
    /// run that changes the apps lists again. Fakes only: nothing is installed, updated or listed from the disk.
    private static func appsFollowTheListAfterWaitingAndRuns() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-look-apps-\(UUID().uuidString)")
        let suite = "tinysift-look-apps-\(UUID().uuidString)"
        let defaults = try unwrap(UserDefaults(suiteName: suite), "defaults")
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let marker = InFlightMarker(directory: directory)
        let uninstall = FakeUninstallEngine(marker: marker), cask = FakeCaskEngine(marker: marker)
        let state = AppState(uninstallEngine: uninstall, caskEngine: cask, markerDirectory: directory, cleanDefaults: defaults)
        defer { state.stop() }
        state.appUpdatesOn = true
        state.appUpdates.installedRetry = .milliseconds(5)
        func lists() async -> Int { await uninstall.calls.filter { $0 == "list" }.count }
        func waitFor(_ what: String, _ condition: () async -> Bool) async throws {
            for _ in 0..<2_000 where !(await condition()) { try await Task.sleep(for: .milliseconds(1)) }
            let reached = await condition()
            try check(reached, "timed out waiting for \(what)")
        }
        await state.startAppUpdates(tick: nil)?.value
        try await waitFor("the first list") { state.uninstall.apps.count == 2 }

        // Overview opens while something core knows of holds the gate and the app knows of nothing: one ask after a moment.
        await uninstall.failList(with: .Busy)
        await state.uninstall.list()?.value
        try check(state.uninstall.isWaitingToList && LookStorage.appsBytes(state.uninstall.apps) == nil, "Waiting: Apps falls back to the saved total")
        let unknown = state.overviewAppsRetry
        try check(unknown == LookAppsRetry(waiting: true, held: false) && unknown.asksAgain, "no known holder: ask once more")
        let before = await lists()
        await state.retryAppsListForOverview(after: .milliseconds(1))
        let afterOne = await lists()
        try check(afterOne == before + 1 && state.overviewAppsRetry == unknown,
                  "Waiting again: one ask, and the same key, so the page's task does not run again (no loop)")

        // An update runs and holds the gate: nothing is asked until it ends, and its end changes the key.
        await cask.holdExecute()
        await state.cask.openUpdate(["ghostty"])?.value
        let run = state.cask.update()
        try await waitFor("the update to run") { state.cask.isExecuting }
        try check(state.overviewAppsRetry == LookAppsRetry(waiting: true, held: true) && !state.overviewAppsRetry.asksAgain, "a known write holds the gate")
        let held = await lists()
        await state.retryAppsListForOverview(after: .milliseconds(1))
        let whileHeld = await lists()
        try check(whileHeld == held, "nothing is asked while the update holds the gate")
        let ghostty = FfiInstalledApp(appId: "a-ghostty", name: "Ghostty", bundleId: "com.mitchellh.ghostty", path: "/Applications/Ghostty.app",
                                      sizeBytes: 900, lastUsedDays: 0, blockedReason: nil)
        let discord = FfiInstalledApp(appId: "a-discord", name: "Discord", bundleId: "com.hnc.Discord", path: "/Applications/Discord.app",
                                      sizeBytes: 400, lastUsedDays: 0, blockedReason: nil)
        await uninstall.failList(with: nil)
        await uninstall.useApps([discord, ghostty])
        await cask.release(report: CaskRunReport(done: ["ghostty"], failed: [], skipped: []))
        await run?.value
        try check(!state.overviewAppsRetry.held, "the update ended: the key changed, so the page asks again")
        await state.retryAppsListForOverview(after: .milliseconds(1))
        try await waitFor("Apps to follow the list") { LookStorage.appsBytes(state.uninstall.apps) == 1_300 }
        try check(!state.overviewAppsRetry.asksAgain, "loaded: nothing more to ask")

        // A later update in this run changes the apps again: the list is read again when it finishes, and Apps follows.
        let grown = FfiInstalledApp(appId: "a-ghostty", name: "Ghostty", bundleId: "com.mitchellh.ghostty", path: "/Applications/Ghostty.app",
                                    sizeBytes: 1_100, lastUsedDays: 0, blockedReason: nil)
        await uninstall.useApps([discord, grown])
        await state.cask.close()?.value
        await state.cask.openUpdate(["ghostty"])?.value
        await state.cask.update()?.value
        try await waitFor("Apps after the second update") { LookStorage.appsBytes(state.uninstall.apps) == 1_500 }
    }

    private static func process(_ pid: UInt32, _ name: String, parent: UInt32? = 1, path: String? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(pid), cpuPercent: 1, cpuMeasured: true,
                       memoryBytes: 1_000_000, executablePath: path, refusal: nil)
    }

    private static func agentsComeFromTheTableOfNames() throws {
        try check(AgentTool.names.map(\.name) == ["Claude Code", "Codex", "Antigravity", "OpenCode"], "one table of names, OpenCode among them")
        let opencode = process(30, "opencode", path: NSHomeDirectory() + "/.opencode/bin/opencode")
        try check(AgentTool.detect(opencode, among: AgentTool.names.map(\.tool)) == .openCode, "OpenCode by its process name, like the others")
        try check(AgentTool.allCases == [.claudeCode, .codex, .antigravity, .openCode], "every build recognises the four tools")
        let rows = [process(10, "zsh"), process(11, "claude", parent: 10), process(12, "node", parent: 11), process(20, "codex", parent: 10),
                    process(21, "codex", parent: 10), opencode]
        let all: Set<AgentTool> = [.claudeCode, .codex, .openCode]
        let sessions = AgentSessions.make(rows, workingDirectories: [11: "/w/tinysift", 20: "/w/core", 21: "/w/hub", 30: "/w/tinysift"], tools: all)
        try check(sessions.count == 4 && sessions.contains { $0.tool == .openCode }, "four sessions, one OpenCode: \(sessions.map(\.tool))")
        let claude = AgentLimitTile(tool: .claudeCode, windows: [AgentLimitWindow(label: "5 h", percentLeft: 50, resetsIn: "2 h")])
        // The case the build review found: the title read 3 over rows of 1 + 2 + 1 sessions. Now each row says how many of its sessions
        // work, and the title adds those up.
        let codexAtWork = try unwrap(sessions.first { $0.tool == .codex }, "a Codex session").id
        let claudeAtWork = try unwrap(sessions.first { $0.tool == .claudeCode }, "the Claude Code session").id
        let agents = LookAgents(sessions: sessions, tiles: [claude, AgentLimitTile(tool: .codex, content: .waiting)], working: [claudeAtWork, codexAtWork])
        try check(agents.rows.map(\.tool) == [.claudeCode, .codex, .openCode], "a row per running tool, in the table's order")
        try check(agents.rows.map(\.sessions) == [1, 2, 1], "each with its count of sessions")
        try check(agents.rows.map(\.working) == [1, 1, 0], "and how many of them work: \(agents.rows.map(\.working))")
        try check(agents.working == agents.rows.reduce(0) { $0 + ($1.working ?? 0) } && agents.working == 2, "the title is the rows' working sessions added up")
        try check(agents.rows.map(\.second) == ["1 session · 1 working", "2 sessions · 1 working", "1 session · 0 working"],
                  "each row says both, so the title reconciles by reading: \(agents.rows.map(\.second))")
        try check(agents.rows[2].figure == .none && agents.rows[2].window == nil, "OpenCode has no limit to read: sessions, no bar")
        try check(agents.rows[1].figure == .waiting, "Codex before its first reading: no bar, no figure")
        try check(agents.rows[0].window == "5 h", "the shown window is named, under its figure")
        let unknown = LookAgents(sessions: sessions, tiles: [], working: nil)
        try check(unknown.working == nil && unknown.rows.map(\.second) == ["1 session", "2 sessions", "1 session"],
                  "no count in the title (sample not current): the rows say sessions only")
        try check(LookAgents(sessions: sessions.filter { $0.tool != .codex }, tiles: [], working: []).rows.map(\.tool) == [.claudeCode, .openCode],
                  "a tool that is not running has no row")
        try check(LookAgents(sessions: [], tiles: [claude], working: []).rows.isEmpty, "no running tool: No agents")
    }

    /// Antigravity CLI (spec 2026-11-29-gemini-cli-agent, AG-01, AG-04): the rows recorded on 2026-11-29 from a real `agy` 1.5.18 started in
    /// a terminal in `probe-folder` (PID 47434, its parent 47393, `~/.local/bin/agy`, no child while idle), beside the other three tools.
    private static func antigravityIsRecognisedByItsProcess() throws {
        let home = NSHomeDirectory()
        let shell = process(47_393, "zsh", path: "/bin/zsh")
        let agy = process(47_434, "agy", parent: 47_393, path: home + "/.local/bin/agy")
        try check(AgentTool.detect(agy) == .antigravity, "agy is Antigravity, by its process name")
        try check(AgentTool.detect(process(47_435, "agy-helper", path: "/opt/agy/bin/agy")) == .antigravity, "or by the file it was started from")
        // Gemini CLI runs as node, and a process row carries no command line: not recognised (AG-D1).
        try check(AgentTool.detect(process(47_436, "node", path: home + "/.nvm/versions/node/v24.16.0/bin/node")) == nil, "node is no agent")
        let tool = process(47_500, "node", parent: 47_434, path: "/opt/homebrew/bin/node")
        let rows = [shell, agy, tool, process(47_600, "claude", parent: 47_393, path: home + "/.local/bin/claude"),
                    process(47_700, "codex", parent: 47_393, path: "/opt/homebrew/bin/codex"),
                    process(47_800, "opencode", parent: 47_393, path: home + "/.opencode/bin/opencode")]
        let directories: [UInt32: String] = [47_434: home + "/scratch/probe-folder", 47_600: "/w/tinysift", 47_700: "/w/core", 47_800: "/w/hub"]
        let sessions = AgentSessions.make(rows, workingDirectories: directories)
        try check(sessions.map(\.tool).sorted { $0.rawValue < $1.rawValue } == [.antigravity, .claudeCode, .codex, .openCode],
                  "one session for each of the four tools: \(sessions.map(\.tool))")
        let session = try unwrap(sessions.first { $0.tool == .antigravity }, "the Antigravity session")
        try check(session.label == "probe-folder" && session.members.map(\.pid) == [47_434, 47_500],
                  "named by its folder, with what it started: \(session.label) \(session.members.map(\.pid))")
        let off = AgentSessions.make(rows, workingDirectories: directories, tools: AgentTool.all.subtracting([.antigravity]))
        try check(off.count == 3 && !off.contains { $0.tool == .antigravity }, "switched off, agy starts no session (AT1, AG-03)")
        try check(AgentTool.antigravity.displayName == "Antigravity" && AgentTool.antigravity.sentenceName == "Antigravity", "its name (AG-D2)")
    }

    private static func agentsShowTheWindowWithLeastLeft() throws {
        let rows = [process(11, "claude"), process(20, "codex")]
        let sessions = AgentSessions.make(rows, workingDirectories: [:], tools: [.claudeCode, .codex])
        let claude = AgentLimitTile(tool: .claudeCode, windows: [AgentLimitWindow(label: "5 h", percentLeft: 12, resetsIn: "2 h"),
                                                                 AgentLimitWindow(label: "weekly", percentLeft: 9, resetsIn: "3 d")])
        let codex = AgentLimitTile(tool: .codex, windows: [AgentLimitWindow(label: "5 h", percentLeft: 77, resetsIn: "4 h")])
        let agents = LookAgents(sessions: sessions, tiles: [claude, codex], working: Set(sessions.map(\.id)))
        try check(agents.rows[0].figure == .left(percent: 9, share: 0.09, window: "weekly", severity: .critical),
                  "the weekly window, with less left, is the one shown, and named")
        try check(agents.rows[1].figure == .left(percent: 77, share: 0.77, window: "5 h", severity: .normal), "N% left = 100 − used; a bar filled to it")
        try check(agents.working == 2, "the title counts working sessions")
    }

    /// The sidebar's Agents item and the Active Agents card count the same thing, the sessions at work.
    private static func theSidebarCountsWhatTheCardCounts() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        defer { state.stop() }
        let busy = ResourceHistoryTests.process(7, name: "claude", cpu: 30), idle = ResourceHistoryTests.process(8, name: "claude", cpu: 0)
        await engine.next(.success(ResourceHistoryTests.snapshot(10, [busy, idle, ResourceHistoryTests.process(1)], cpu: 40, used: 500)))
        state.readsAgents = true
        state.requestRefresh()
        await state.waitForRefresh()
        try check(state.agentSessions.count == 2 && state.workingAgentCount == 1, "two sessions, one at work: \(state.agentSessions.count)")
        let card = LookAgents(sessions: state.agentSessions, tiles: [], working: state.workingAgentIDs)
        try check(state.sidebarValue(of: .agents) == "\(card.working ?? -1) working", "the item says the card's count, and what it counts: \(state.sidebarValue(of: .agents) ?? "nil")")
        try check(card.rows.map(\.second) == ["2 sessions · 1 working"], "the card's row reconciles with both: \(card.rows.map(\.second))")
    }

    // MARK: 24 hours

    private static let start = Date(timeIntervalSince1970: 1_763_000_000)

    private static func machine(_ seconds: ClosedRange<Int>, every step: Int = 10, cpu: Double = 30) -> MachineRecord {
        var record = MachineRecord()
        for second in stride(from: seconds.lowerBound, through: seconds.upperBound, by: step) {
            record.append(MachineSample(at: start.addingTimeInterval(Double(second)), cpu: cpu + Double(second % 60) / 10,
                                        memoryUsed: 8 << 30, networkReceived: 1000))
        }
        return record
    }

    private static func theDayRecordKeepsAMinuteAndBreaksAtGaps() throws {
        var day = LookDayRecord()
        let record = machine(0...120)
        // A run's first tick holds one sample, taken while CPU and the network warm up: no minute is written from it alone.
        try check(!day.roll(record, now: start), "the first tick of a run writes no minute")
        try check(!day.roll(record, now: start.addingTimeInterval(30)), "nothing before a minute has passed")
        try check(day.roll(record, now: start.addingTimeInterval(60)), "a minute later, one more sample")
        let minute = try unwrap(day.samples.last, "the minute")
        let inMinute = record.samples.filter { $0.at > start && $0.at <= start.addingTimeInterval(60) }.compactMap(\.cpu)
        try check(abs((minute.cpu ?? 0) - inMinute.reduce(0, +) / Double(inMinute.count)) < 1e-9, "a minute is the mean of its 10 s samples")
        // Asleep: no machine samples, so no minute; the line breaks there.
        try check(!day.roll(machine(0...60), now: start.addingTimeInterval(600)), "nothing sampled in the minute (asleep): no sample, never zero")
        var long = LookDayRecord()
        for minute in 0..<30 { long.append(LookDaySample(at: start.addingTimeInterval(Double(minute) * 60), cpu: 10, memoryUsed: 1, networkReceived: 1)) }
        for minute in 60..<90 { long.append(LookDaySample(at: start.addingTimeInterval(Double(minute) * 60), cpu: 10, memoryUsed: 1, networkReceived: 1)) }
        let history = LookHistory(MachineRecord(), day: long)
        try check(history.runs(last: LookRange.day.span, of: .cpu).count == 2, "a half-hour silence is a break, never bridged")
        var old = LookDayRecord()
        old.append(LookDaySample(at: start, cpu: 1, memoryUsed: 1, networkReceived: 1))
        old.append(LookDaySample(at: start.addingTimeInterval(25 * 3600), cpu: 1, memoryUsed: 1, networkReceived: 1))
        try check(old.samples.count == 1, "kept 24 hours: the day-old minute is dropped")
    }

    private static func theDayRecordOutlivesAQuit() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-day-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LookDayRecordStore(file: folder.appendingPathComponent(LookDayRecordStore.fileName))
        let clock = Clock(start)
        let first = MachineRecorder(engine: SteadyMachine(), now: { clock.now }, battery: { .absent }, regions: [], diskStore: nil, dayStore: store)
        for _ in 0..<19 {
            await first.sampleOnce()
            clock.now = clock.now.addingTimeInterval(10)
        }
        try check(first.dayRecord.samples.count >= 2, "three minutes of running wrote minutes: \(first.dayRecord.samples.count)")
        // The write runs off the main actor; give it a moment, then Quit (drop the recorder) and launch two hours later.
        var loaded = store.load(now: clock.now)
        for _ in 0..<50 where loaded.samples.count < first.dayRecord.samples.count {
            try await Task.sleep(for: .milliseconds(20))
            loaded = store.load(now: clock.now)
        }
        try check(loaded == first.dayRecord, "the file holds what the run kept")
        clock.now = clock.now.addingTimeInterval(2 * 3600)
        let second = MachineRecorder(engine: SteadyMachine(), now: { clock.now }, battery: { .absent }, regions: [], diskStore: nil, dayStore: store)
        try check(second.dayRecord.samples.count == loaded.samples.count, "after the relaunch the earlier history is still there")
        for _ in 0..<12 {
            await second.sampleOnce()
            clock.now = clock.now.addingTimeInterval(10)
        }
        let history = LookHistory(second.record, day: second.dayRecord)
        let runs = history.runs(last: LookRange.sixHours.span, of: .cpu)
        try check(runs.count == 2, "the time the app was not running is a gap: \(runs.count) runs")
        try check(history.covered > 2 * 3600 && history.since(for: .sixHours) == second.dayRecord.samples.first?.at,
                  "the history reaches back across the Quit; `Since` names its start")
        let none = MachineRecorder(engine: SteadyMachine(), now: { clock.now }, battery: { .absent }, regions: [], diskStore: nil, dayStore: nil)
        for _ in 0..<12 { await none.sampleOnce(); clock.now = clock.now.addingTimeInterval(10) }
        try check(none.dayRecord.samples.isEmpty, "without the new look (a release) nothing is kept or written")
    }

    private static func theRangeOpensTwentyFourHoursAfterSix() throws {
        try check(LookRange.allCases.map(\.title) == ["15m", "1h", "6h", "24h"], "four steps, 24h among them (DS77)")
        try check(!LookRange.day.isOpen(covered: 6 * 3600) && LookRange.day.isOpen(covered: 6 * 3600 + 1), "24h opens after six hours")
        try check(LookRange.effective(.day, covered: 2 * 3600) == .sixHours, "a closed 24h draws the longest open step")
        var day = LookDayRecord()
        for minute in 0..<(8 * 60) { day.append(LookDaySample(at: start.addingTimeInterval(Double(minute) * 60), cpu: 20, memoryUsed: 1, networkReceived: 1)) }
        let history = LookHistory(machine(8 * 3600 - 300...8 * 3600), day: day)
        let runs = history.runs(last: LookRange.day.span, of: .cpu)
        try check(runs.count == 1 && (runs.first?.count ?? 0) >= 8 * 60, "24h draws the minutes on disk and the live end, one run")
        try check(history.since(for: .day) == start, "eight hours of a day: `Since` its start")
    }

    private static func tableRowsReadAShareOfTheMacAndSort() throws {
        try check(LookTableRows.macShare(380, cores: 12).map { ($0 * 10).rounded() / 10 } == 31.7, "380% of one core on 12 cores is 31.7% of the Mac")
        try check(LookTableRows.macShare(5000, cores: 12) == 100, "no row reads more than the Mac")
        try check(LookTableRows.macShare(nil, cores: 12) == nil, "unmeasured stays unmeasured, never zero")
        let row = { (id: String, value: Double, last: Double?) in
            LookTableRow(id: id, name: id, processes: 1, icon: .none, category: .apps, figure: nil, share: nil, last: .text(nil), value: value, lastValue: last)
        }
        let ranked = [row("b", 30, 100), row("a", 20, nil), row("c", 10, 300)]
        try check(LookTableSort.main.apply(to: ranked).map(\.id) == ["b", "a", "c"], "by CPU: the page's ranking as it is")
        let byMemory = LookTableSort.main.picking(.last)
        try check(byMemory.apply(to: ranked).map(\.id) == ["c", "b", "a"], "by Memory: largest first, an unread figure last")
        try check(byMemory.picking(.last).apply(to: ranked).map(\.id) == ["b", "c", "a"], "a second click turns it round; unread stays last")
        try check(LookTableSort.main.picking(.name).apply(to: ranked).map(\.id) == ["a", "b", "c"], "by name: A to Z first")
        try check(LookTableRows.tabs([row("t", 1, nil)]) == [nil, .apps, .agents, .macOS], "no Tools tab without a Tools row; never System or Containers")
    }

    // MARK: Table and readings

    private static func readingCardsSayCoresAndNeverZero() throws {
        let usage = OverviewBoardFixtureValues.usage(cpu: 36, cores: 12)
        let cpu = LookOverviewModel.cpu(usage, line: .empty)
        try check(cpu.figure == ResourceFormat.percent(36) && cpu.second == "\(ResourceFormat.decimal(4.32, digits: 1)) of 12 cores",
                  "N of M cores = percent × M ÷ 100: \(cpu.second ?? "nil")")
        try check(LookOverviewModel.cpu(nil, line: .empty).figureText == "—", "no reading yet: a dash, never 0")
        try check(LookOverviewModel.disk(FfiDiskCapacity(name: "HD", mountPoint: "/", totalBytes: 494_000_000_000, availableBytes: 248_000_000_000),
                                         record: DiskRecord(), span: 3600, now: Date()).second == "246 of 494 GB", "used = total − available")
        // Memory's line sits on 0 to the Mac's RAM: 8 of 16 GiB draws at half height.
        var record = MachineRecord()
        for second in stride(from: 0, through: 120, by: 10) {
            record.append(MachineSample(at: start.addingTimeInterval(Double(second)), cpu: 50, memoryUsed: UInt64(8) << 30))
        }
        var sixteen = usage
        sixteen.memoryTotalBytes = 16 << 30
        let line = LookOverviewModel.memoryLine(LookHistory(record), span: 120, usage: sixteen)
        try check(line.runs.first?.allSatisfy { abs($0.y - 0.5) < 1e-9 } == true, "memory at half its scale: \(line.runs.first?.first?.y ?? -1)")
    }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw CheckFailure(message: "expected \(what)") }
        return value
    }

    @MainActor private final class Clock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    private final class SteadyMachine: MachineEngine, @unchecked Sendable {
        func machineUsage() async -> FfiSystemUsage { OverviewBoardFixtureValues.usage(cpu: 25, cores: 8) }
        func diskCapacity() async -> FfiDiskCapacity? { nil }
    }
}

/// A usage reading for the checks, without the Overview board's snapshot fixture (scenes only).
enum OverviewBoardFixtureValues {
    static func usage(cpu: Float, cores: UInt32) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: cpu, cpuWarmingUp: false, memoryUsedBytes: 14_800_000_000, memoryTotalBytes: 24 << 30, memoryAppsBytes: 0,
                       memoryWiredBytes: 0, memoryCompressedBytes: 0, cpuCores: [], cpuBrand: "", logicalCores: cores,
                       loadAverage: FfiLoadAverage(one: 0, five: 0, fifteen: 0), swapUsedBytes: 0, swapTotalBytes: 0, memoryPressure: .normal,
                       network: FfiNetworkThroughput(receivedBytesPerSecond: 0, sentBytesPerSecond: 0), networkWarmingUp: false)
    }
}
