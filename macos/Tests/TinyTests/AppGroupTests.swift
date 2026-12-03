import Foundation
import TinyEngine

@MainActor enum AppGroupTests {
    static func run() throws {
        try bundleAndAncestryBoundaries()
        try unknownOwnersCyclesAndConservation()
        try partialAggregatesAndZero()
        try nativeMetadataPriorityAndIdentity()
        try groupSelectionSurvivesMemberChurn()
        try movedMemberCannotKeepForeignDetail()
        try inspectorFactsFollowMembers()
        try responsibleProcessJoinsItsApp()
        try kindsAndMarks()
        try sameNameGroupsFold()
        print("PASS: 10 app-group checks (boundaries, conservation, partial totals, metadata, churn, regrouping, inspector facts, inspector stats, "
            + "responsible process, kinds, same-name folding)")
    }

    private static func bundleAndAncestryBoundaries() throws {
        let rows = [row(1, path: "/Applications/Browser.app/Contents/MacOS/Browser"),
                    row(2, parent: 1, path: "/Applications/Browser.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper"),
                    row(3, parent: 2, path: "/usr/bin/tool"),
                    row(4, parent: 1, path: "/Applications/Editor.app/Contents/MacOS/Editor"),
                    row(5, path: "/Users/alice/Browser.app/Contents/MacOS/Browser")]
        let groups = AppGroups.make(rows)
        let browser = groups.first { $0.bundlePath == "/Applications/Browser.app" }
        try check(browser?.members.map(\.pid) == [1, 2, 3], "nested helpers and command descendants group with outer app")
        try check(groups.count == 3, "independent child apps and same-named different paths remain separate")
        try check(groups.first { $0.bundlePath == "/Applications/Editor.app" }?.members.map(\.pid) == [4], "child app overrides parent")
        try check(AppGroups.bundlePath(for: "/tmp/not.app-data/worker") == nil, "app-like names do not seed groups")
        try check(AppGroups.bundlePath(for: "relative.app/tool") == nil, "relative paths rejected")
    }

    private static func unknownOwnersCyclesAndConservation() throws {
        let rows = [row(1, path: "/Applications/Editor.app/Contents/MacOS/Editor"),
                    row(2, parent: 1, user: nil), row(3, parent: 1, user: "bob"),
                    row(4, parent: 1, start: 1), row(5, parent: 6), row(6, parent: 5),
                    row(7, parent: 999), row(8, parent: 1, start: 0)]
        let groups = AppGroups.make(rows)
        try check(groups.count == rows.count, "unknown owner, cross-owner, invalid time and cycle remain unresolved")
        let identities = groups.flatMap(\.members).map(\.identity)
        try check(identities.count == rows.count && Set(identities) == Set(rows.map(\.identity)), "every process appears exactly once")
    }

    private static func partialAggregatesAndZero() throws {
        let members = [row(1, cpu: 120, memory: 1000), row(2, cpu: 0, memory: 2000), row(3, cpu: nil, memory: nil)]
        let group = AppGroup(id: "app", name: "Example", bundlePath: "/Example.app", members: members)
        try check(group.cpuPercent == 120 && group.cpuText.contains("partial"), "per-core CPU not clamped; partial labeled")
        try check(group.memoryBytes == 3000 && group.memoryText.contains("partial"), "available memory sum labeled partial")
        let missing = AppGroup(id: "missing", name: "Missing", bundlePath: nil, members: [row(4, cpu: nil, memory: nil)])
        try check(missing.cpuPercent == nil && missing.memoryBytes == nil && missing.cpuText == "Unavailable", "all unavailable not zero")
        let zero = AppGroup(id: "zero", name: "Zero", bundlePath: nil, members: [row(5, cpu: 0, memory: 0)])
        try check(zero.cpuPercent == 0 && zero.memoryBytes == 0 && !zero.cpuText.contains("partial"), "measured zero retained")
    }

    private static func nativeMetadataPriorityAndIdentity() throws {
        let root = URL(fileURLWithPath: "/Applications/Browser.app")
        let helper = root.appendingPathComponent("Contents/Helpers/Helper.app")
        try check(AppCatalog.descriptor(bundleURL: root, localizedName: "Browser Localized", knownName: nil)?.name == "Browser Localized", "root localized metadata")
        try check(AppCatalog.descriptor(bundleURL: helper, localizedName: "Wrong Helper", knownName: "Browser Localized")?.name == "Browser Localized", "helper cannot overwrite root name")
        try check(AppCatalog.descriptor(bundleURL: helper, localizedName: "Wrong Helper", knownName: nil)?.name == "Browser", "helper fallback uses outer name")
        try check(AppCatalog.matches(row(1), launchDate: Date(timeIntervalSince1970: 10.5)), "same identity launch second")
        try check(AppCatalog.matches(row(1), launchDate: Date(timeIntervalSince1970: 9.99)), "launch recorded just before the start second")
        try check(!AppCatalog.matches(row(1), launchDate: Date(timeIntervalSince1970: 8.99)), "earlier PID identity rejected")
        try check(!AppCatalog.matches(row(1), launchDate: Date(timeIntervalSince1970: 11)), "later PID identity rejected")
        try check(!AppCatalog.matches(row(1), launchDate: nil), "unknown launch identity not trusted")
    }

    private static func groupSelectionSurvivesMemberChurn() throws {
        let state = AppState()
        let root = row(1, path: "/Applications/Editor.app/Contents/MacOS/Editor")
        let helper = row(2, parent: 1, path: "/Applications/Editor.app/Contents/Helpers/Helper")
        state.apply(snapshot([root, helper]))
        let groupID = state.groups[0].id
        state.selectGroup(groupID)
        state.select(helper.identity)
        state.stop()
        state.apply(snapshot([root, row(3, parent: 1)]))
        try check(state.groupSelection == groupID && state.selectedGroup?.members.count == 2, "group selection stable across membership churn")
        try check(state.selection == nil && state.detail == nil, "exited member detail cleared")
        state.apply(snapshot([]))
        try check(state.selectedGroup == nil && state.detail == nil && state.detailError != nil, "disappeared group explicit")
    }

    private static func movedMemberCannotKeepForeignDetail() throws {
        let state = AppState()
        let root = row(1, path: "/Applications/Editor.app/Contents/MacOS/Editor")
        let member = row(2, parent: 1)
        state.apply(snapshot([root, member]))
        state.select(member.identity)
        state.acceptDetail(FfiProcessDetail(process: member, parent: .none, children: [], ports: [], portsError: nil),
                           for: member.identity, generation: 1)
        try check(state.detail != nil, "initial member detail accepted")
        state.stop()
        state.apply(snapshot([root, row(2, parent: nil)]))
        try check(state.selectedGroup?.members.map(\.pid) == [1], "old app survives regrouping")
        try check(state.selection == nil && state.detail == nil && !state.detailLoading, "foreign member/detail discarded")
    }

    private static func inspectorFactsFollowMembers() throws {
        let members = [row(1, start: 50, cpu: 5, memory: 10), row(2, start: 0, cpu: nil, memory: 30), row(3, start: 40, cpu: 9, memory: nil)]
        let group = AppGroup(id: "app:/Applications/Editor.app", name: "Editor", bundlePath: "/Applications/Editor.app", members: members)
        try check(group.earliestStart == 40, "STARTED is the earliest known start; a missing one (0) never wins")
        try check(group.members(sortedBy: .cpu).map(\.pid) == [3, 1, 2], "busiest first, unmeasured last")
        try check(group.members(sortedBy: .memory).map(\.pid) == [2, 1, 3], "largest first, unreadable last")
        let none = AppGroup(id: "process:7:0", name: "p", bundlePath: nil, members: [row(7, start: 0)])
        try check(none.earliestStart == nil, "no known start reads as unavailable")
        try check(group.hasUnknownStart && !none.members.isEmpty && none.hasUnknownStart, "a member with no start is flagged")
        let known = AppGroup(id: "known", name: "k", bundlePath: nil, members: [row(8, start: 5), row(9, start: 7)])
        try check(!known.hasUnknownStart && known.earliestStart == 5, "every start known: no caveat")
    }

    private static func row(_ pid: UInt32, parent: UInt32? = nil, start: UInt64 = 10, user: String? = "alice",
                            path: String? = nil, cpu: Float? = 20, memory: UInt64? = 1024, name: String? = nil,
                            responsible: (pid: UInt32, start: UInt64)? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name ?? "process-\(pid)", user: user, isCurrentUser: user == "alice", parentPid: parent,
                       startTime: start, cpuPercent: cpu, cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: path,
                       responsiblePid: responsible?.pid, responsibleStartTime: responsible?.start, refusal: nil)
    }

    private static let chrome = "/Applications/Google Chrome.app"
    private static let decoder = "/System/Library/Frameworks/VideoToolbox.framework/Versions/A/XPCServices/VTDecoderXPCService.xpc/Contents/MacOS/VTDecoderXPCService"

    /// SP85: an XPC service's parent is launchd, so only its responsible process can name the app it works for.
    private static func responsibleProcessJoinsItsApp() throws {
        let browser = row(10, start: 5, path: chrome + "/Contents/MacOS/Google Chrome", cpu: 25)
        let joined = row(20, parent: 1, start: 9, path: decoder, cpu: 3.8, responsible: (10, 5))
        var groups = AppGroups.make([browser, joined])
        let app = groups.first { $0.bundlePath == chrome }
        try check(app?.members.map(\.pid) == [10, 20] && abs((app?.cpuPercent ?? 0) - 28.8) < 0.01 && groups.count == 1,
                  "a decoder with ppid 1 whose responsible process is Chrome adds to Chrome")
        groups = AppGroups.make([browser, row(20, parent: 1, start: 9, path: decoder)])
        try check(groups.count == 2 && groups.first { $0.bundlePath == chrome }?.members.map(\.pid) == [10],
                  "no responsible process: the parent chain decides, as before")
        groups = AppGroups.make([browser, row(20, parent: 1, start: 9, path: decoder, responsible: (10, 4))])
        try check(groups.count == 2, "a responsible PID whose start time differs (a reused PID) keeps its own group")
        groups = AppGroups.make([browser, row(20, parent: 1, start: 9, user: "root", path: decoder, responsible: (10, 5))])
        try check(groups.count == 2, "another user's process never joins the user's app")
        let tool = row(30, start: 5, path: "/Users/alice/actions-runner/bin/Runner.Listener")
        groups = AppGroups.make([tool, row(31, parent: 1, start: 9, responsible: (30, 5))], home: "/Users/alice")
        try check(groups.count == 2, "a responsible process that seeds no app adds nobody")
        let helper = row(40, parent: 1, start: 9, path: "/Applications/Other.app/Contents/MacOS/Other", responsible: (10, 5))
        groups = AppGroups.make([browser, helper])
        try check(groups.first { $0.bundlePath == "/Applications/Other.app" }?.members.map(\.pid) == [40],
                  "a process with a bundle of its own keeps its app, whoever is responsible")
    }

    private static func kindsAndMarks() throws {
        let home = "/Users/alice"
        let groups = AppGroups.make([
            row(1, path: chrome + "/Contents/MacOS/Google Chrome"),
            row(2, path: "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow"),
            row(3, path: "/System/Applications/Notes.app/Contents/MacOS/Notes"),
            row(4, path: home + "/actions-runner/bin/Runner.Listener"),
            row(5, path: home + "/loose-binary"),
            row(6, path: "/usr/libexec/trustd"),
            row(7, path: nil)], home: home)
        let kind = { (pid: UInt32) in groups.first { $0.members.contains { $0.pid == pid } }?.kind }
        try check(kind(1) == .app && kind(2) == .system && kind(3) == .system, "a bundle under the system folders is a system app")
        try check(kind(4) == .tool(folder: "actions-runner"), "a command-line tool is named by its first folder under home")
        try check(kind(5) == .unknown && kind(6) == .unknown && kind(7) == .unknown, "anything else wears the neutral mark")
        let mark = { (pid: UInt32) in groups.first { $0.members.contains { $0.pid == pid } } }
        try check(mark(2)?.tag == "macOS" && mark(4)?.tag == "actions-runner" && mark(1)?.tag == nil && mark(6)?.tag == nil, "tags")
        try check(mark(1)?.mark == .item(.app(bundlePath: chrome)), "an app wears its own icon")
        try check(mark(6)?.mark == .item(.symbol(AppGroup.serviceSymbol)) && mark(7)?.mark == .item(.symbol(AppGroup.serviceSymbol)),
                  "no blank mark: a macOS service, and a process nothing can be read of, wears the gear (SP86)")
        try check(mark(4)?.mark == .item(.symbol(AppGroup.neutralSymbol)) && mark(5)?.mark == .item(.symbol(AppGroup.neutralSymbol)),
                  "a command-line tool and a binary outside the system folders wear the command line")
        try check(AppGroup.serviceSymbol.hasSuffix(".fill") && AppGroup.neutralSymbol.hasSuffix(".fill"), "both marks are filled")
        try check(AppGroupKind.of(bundlePath: nil, executable: "/Users/alicex/tool/bin/x", home: home) == .unknown, "home is a folder boundary")
    }

    /// SP86: same-name processes without a bundle fold into one tile with a count, and every process still counts once.
    private static func sameNameGroupsFold() throws {
        let rows = [row(1, cpu: 1.6, name: "com.apple.WebKit.WebContent"), row(2, cpu: 0.9, name: "com.apple.WebKit.WebContent"),
                    row(3, cpu: 2, name: "Dock"), row(4, path: chrome + "/Contents/MacOS/Google Chrome", name: "Google Chrome"),
                    row(5, path: "/Users/alice/Google Chrome.app/Contents/MacOS/Google Chrome", name: "Google Chrome")]
        let folded = AppGroups.make(rows)
        let web = folded.first { $0.name == "com.apple.WebKit.WebContent" }
        try check(web?.folded == 2 && web?.members.map(\.pid) == [1, 2] && abs((web?.cpuPercent ?? 0) - 2.5) < 0.01, "two same-name processes fold to ×2")
        try check(folded.first { $0.name == "Dock" }?.folded == 1, "a lone process is not folded")
        try check(folded.filter { $0.name == "Google Chrome" }.count == 2, "apps with a bundle never fold, even with the same name")
        try check(folded.flatMap(\.members).count == rows.count, "every process still counts once")
        let owners = AppGroups.make([row(1, name: "mdworker"), row(2, user: "root", name: "mdworker")])
        try check(owners.count == 2 && owners.allSatisfy { $0.folded == 1 }, "another owner's process of the same name is not folded in")
    }
    private static func snapshot(_ rows: [FfiProcessInfo]) -> FfiProcessSnapshot {
        FfiProcessSnapshot(processes: rows, sampledAt: 100, cpuMeasured: true,
            systemUsage: FfiSystemUsage(cpuPercent: 25, cpuWarmingUp: false, memoryUsedBytes: 1000, memoryTotalBytes: 4000, memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil, loadAverage: nil, swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: nil))
    }
}
