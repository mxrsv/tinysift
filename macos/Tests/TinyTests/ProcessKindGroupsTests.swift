import Foundation
import TinyEngine

/// The detail panel's kinds and groups (PD-U02, PD-U03, A2, `[I 1]` to `[I 5]`): every
/// row's figure is its members' sum, the rows add up to the lead, an app groups from five processes and a fold or session never, a
/// browser's renderers are tabs and another app's are windows, and a process without a readable role is background work.
@MainActor enum ProcessKindGroupsTests {
    static func run() throws {
        try rolesNameTheirKind()
        try aBrowserIsAnAppThatOpensWebLinks()
        try sumsEqualTheMembersAndTheLead()
        try groupingStartsAtFiveAndNeverForAFoldOrSession()
        try theAppsOwnProcessStaysItsOwnLine()
        try orderHoldsWhileThePointerIsInsideAndOpenGroupsSurvive()
        try theCardAndRowsFollowTheSpec()
        try rolesComeFromTheFirstReadAndOutliveListReads()
        try theCPUFigureNamesItsScale()
        print("PASS: 9 process kind checks (roles, browser, sums, thresholds, the app's line, held order, card and rows, roles from the first read, the CPU scale)")
    }

    /// UR-C5: the lead reads `% of one core` and the same app's share of the Mac beside it, the figure the CPU table draws for that group.
    private static func theCPUFigureNamesItsScale() throws {
        let group = app([process(40, "Editor", megabytes: 300, cpu: 100), process(41, "Editor Helper", megabytes: 100, cpu: 50)])
        let panel = StatsDetailPanelModel.make(opened: group, current: group, page: .cpu, cpu: nil, memory: nil, totalMemory: 16 << 30, ports: [],
                                               live: group.members)
        let cpuModel = ProcessDetailClustersModel.app(panel, group: group, roles: roles(group), cpu: nil, memory: nil, totalMemory: 16 << 30,
                                                      browser: false, cores: 12)
        try check(cpuModel.unit == "% of one core" && cpuModel.figure == "150", "150 on 12 cores leads as `150 % of one core`")
        guard let table = LookTableRows.byCPU([group], sessions: [], cores: 12).first?.figure else { throw CheckFailure("the table draws the group") }
        try check(cpuModel.scale == table + " of this Mac", "the panel and the table write the same share (\(table)) for the same group")
        try check(CPUScale.macFigure(cpuPercent: 150, cores: 12, locale: Locale(identifier: "en_US")) == "12.5%", "150 on 12 cores is 12.5%")
        try check(CPUScale.macLine(cpuPercent: 150, cores: 12, partial: true, locale: Locale(identifier: "de_DE")) == "12,5%" + CleanSizeMark.atLeast.trail + " of this Mac",
                  "a floor reads ≥ and the decimal follows the locale")
        let unknownCores = ProcessDetailClustersModel.app(panel, group: group, roles: roles(group), cpu: nil, memory: nil, totalMemory: 16 << 30,
                                                          browser: false, cores: 0)
        try check(unknownCores.scale == nil, "no core count, nothing extra")
        let unmeasured = app([process(42, "Quiet", megabytes: 10, cpu: nil)])
        let unmeasuredPanel = StatsDetailPanelModel.make(opened: unmeasured, current: unmeasured, page: .cpu, cpu: nil, memory: nil,
                                                         totalMemory: 16 << 30, ports: [], live: unmeasured.members)
        let none = ProcessDetailClustersModel.app(unmeasuredPanel, group: unmeasured, roles: roles(unmeasured), cpu: nil, memory: nil,
                                                  totalMemory: 16 << 30, browser: false, cores: 12)
        try check(none.scale == nil, "an unavailable figure draws nothing extra")
        let memoryPanel = StatsDetailPanelModel.make(opened: group, current: group, page: .memory, cpu: nil, memory: nil, totalMemory: 16 << 30,
                                                     ports: [], live: group.members)
        let memory = ProcessDetailClustersModel.app(memoryPanel, group: group, roles: roles(group), cpu: nil, memory: nil, totalMemory: 16 << 30,
                                                    browser: false, cores: 12)
        try check(memory.scale == nil && memory.unit != "% of one core", "the Memory page's panel is untouched")
    }

    // MARK: Fixtures

    private static let mebibyte: UInt64 = 1 << 20
    private static let bundle = "/Applications/Browser.app"

    private static func process(_ pid: UInt32, _ name: String, megabytes: UInt64?, cpu: Float? = 1, role: FfiProcessRole? = nil,
                                refusal: FfiRefusal? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: 1, startTime: 1_000 + UInt64(pid), cpuPercent: cpu,
                       cpuMeasured: cpu != nil, memoryBytes: megabytes.map { $0 * mebibyte }, executablePath: "\(bundle)/Contents/MacOS/\(name)",
                       responsiblePid: nil, responsibleStartTime: nil, role: role, refusal: refusal)
    }

    /// The app's own process, three renderers, a GPU, a network service, an extension and one without a role: eight.
    private static var rows: [FfiProcessInfo] {
        [process(10, "Browser", megabytes: 400, cpu: 3),
         process(11, "Browser Helper (Renderer)", megabytes: 800, cpu: 4, role: .renderer),
         process(12, "Browser Helper (Renderer)", megabytes: 300, cpu: 1, role: .renderer),
         process(13, "Browser Helper (Renderer)", megabytes: nil, cpu: nil, role: .renderer),
         process(14, "Browser Helper", megabytes: 350, cpu: 7, role: .gpu),
         process(15, "Browser Helper", megabytes: 80, cpu: 0.5, role: .network),
         process(16, "Browser Helper (Renderer)", megabytes: 120, cpu: 0.2, role: .extensionRenderer),
         process(17, "crashpad_handler", megabytes: 3, cpu: 0)]
    }

    private static func app(_ rows: [FfiProcessInfo]) -> AppGroup {
        AppGroup(id: "app:\(bundle)", name: "Browser", bundlePath: bundle, members: rows)
    }

    private static func model(_ group: AppGroup, page: PopoverLead = .memory, browser: Bool = true, live: [FfiProcessInfo]? = nil,
                              memory: ResourceSeries? = nil, rolesKnown: [ProcessIdentity: FfiProcessRole?]? = nil) -> ProcessDetailClustersModel {
        let live = live ?? group.members
        let panel = StatsDetailPanelModel.make(opened: group, current: group, page: page, cpu: nil, memory: memory, totalMemory: 16 << 30,
                                               ports: [], live: live)
        return .app(panel, group: group, roles: rolesKnown ?? roles(group), cpu: nil, memory: memory, totalMemory: 16 << 30, browser: browser, cores: 0)
    }

    /// What the panel's first PID read said each member is.
    private static func roles(_ group: AppGroup) -> [ProcessIdentity: FfiProcessRole?] {
        Dictionary(group.members.map { ($0.identity, $0.role) }, uniquingKeysWith: { first, _ in first })
    }

    private static func members(_ group: AppGroup, page: PopoverLead = .memory) -> [ProcessKindMember] {
        let panel = StatsDetailPanelModel.make(opened: group, current: group, page: page, cpu: nil, memory: nil, totalMemory: nil, ports: [],
                                               live: group.members)
        let byID = Dictionary(group.members.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        return panel.lines.map { line in
            ProcessKindMember(line: line, role: byID[line.identity]?.role, value: byID[line.identity].flatMap { ProcessDetailClustersModel.measure($0, page) })
        }
    }

    private static func row(_ model: ProcessDetailClustersModel, _ key: ProcessKindGroup.Key) throws -> ProcessDetailRow {
        guard let row = model.rows.first(where: { $0.key == key }) else { throw CheckFailure("no row \(key) in \(model.rows.map(\.key))") }
        return row
    }

    private struct CheckFailure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    // MARK: Checks

    private static func rolesNameTheirKind() throws {
        try check(ProcessKind.of(.renderer, browser: true) == .tabs && ProcessKind.of(.webContent, browser: true) == .tabs, "a browser's renderers are tabs")
        try check(ProcessKind.of(.renderer, browser: false) == .windows && ProcessKind.of(.webContent, browser: false) == .windows,
                  "another app's renderers draw its windows")
        try check(ProcessKind.of(.extensionRenderer, browser: true) == .extensions, "extension renderers")
        try check(ProcessKind.of(.gpu, browser: false) == .graphics && ProcessKind.of(.webGpu, browser: true) == .graphics, "GPU processes")
        try check(ProcessKind.of(.audioVideo, browser: true) == .audioVideo && ProcessKind.of(.videoDecoder, browser: false) == .audioVideo,
                  "audio, video and the video decoder")
        for role: FfiProcessRole? in [.network, .storage, .webNetworking, .utility, nil] {
            try check(ProcessKind.of(role, browser: true) == .background, "\(String(describing: role)) is background work ([I 3])")
        }
        try check(Set(ProcessKind.allCases.map(\.label)).count == ProcessKind.allCases.count, "each kind has its own name")
        try check(Set(ProcessKind.allCases.map(\.symbol)).count == ProcessKind.allCases.count, "each kind has its own symbol")
    }

    private static func aBrowserIsAnAppThatOpensWebLinks() throws {
        try check(BrowserBundle.declaresWeb(["CFBundleURLTypes": [["CFBundleURLSchemes": ["HTTP", "https"]]]]), "http in any case is a browser")
        try check(!BrowserBundle.declaresWeb(["CFBundleURLTypes": [["CFBundleURLSchemes": ["vscode"]]]]), "another scheme is not")
        try check(!BrowserBundle.declaresWeb([:]), "no URL types is not a browser")
        try check(!BrowserBundle.isBrowser(nil), "no bundle is not a browser")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-browser-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        for (name, schemes) in [("Web.app", ["http"]), ("Editor.app", ["editor"])] {
            let contents = root.appendingPathComponent(name).appendingPathComponent("Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let info: NSDictionary = ["CFBundleURLTypes": [["CFBundleURLSchemes": schemes]]]
            try check(info.write(to: contents.appendingPathComponent("Info.plist"), atomically: true), "write the fixture Info.plist")
        }
        let web = root.appendingPathComponent("Web.app").path
        try check(BrowserBundle.isBrowser(web), "a bundle whose Info.plist declares http is a browser")
        try check(!BrowserBundle.isBrowser(root.appendingPathComponent("Editor.app").path), "one that declares another scheme is not")
        try FileManager.default.removeItem(at: root.appendingPathComponent("Web.app"))
        try check(BrowserBundle.isBrowser(web), "the answer is read once per bundle and kept")
        try check(!BrowserBundle.isBrowser(root.appendingPathComponent("Missing.app").path), "an unreadable bundle is not a browser")
    }

    private static func sumsEqualTheMembersAndTheLead() throws {
        let group = app(rows)
        for page in [PopoverLead.memory, .cpu] {
            let groups = ProcessKindGroups.make(members(group, page: page), context: .app(browser: true))
            for kindGroup in groups {
                let sum = kindGroup.members.compactMap(\.value).reduce(0, +)
                try check(kindGroup.value == (kindGroup.members.allSatisfy { $0.value == nil } ? nil : sum), "\(kindGroup.key) is its members' sum")
            }
            let total = groups.compactMap(\.value).reduce(0, +)
            let lead = page == .memory ? group.memoryBytes.map { Double($0) } : group.cpuPercent
            try check(lead.map { abs($0 - total) < 0.001 } == true, "the rows add up to the lead on \(page): \(total) vs \(String(describing: lead))")
            try check(groups.map(\.count).reduce(0, +) == rows.count, "every process is in exactly one row on \(page)")
        }
        let tabs = try row(model(group), .kind(.tabs))
        try check(tabs.count == 3 && tabs.figureText == ProcessDetailClustersModel.memoryText(1_100 * Double(mebibyte)) + "+" && tabs.figureMark == .atLeast,
                  "a row's figure is its members' sum, a floor when one was unread: \(tabs.figure)")
        try check(tabs.children.map(\.line.pid) == [11, 12, 13], "an open row lists its processes largest first, unread last")
        let background = try row(model(group), .kind(.background))
        try check(background.count == 2, "network and a process without a role fold into Background ([I 3])")
    }

    private static func groupingStartsAtFiveAndNeverForAFoldOrSession() throws {
        let four = members(app(Array(rows.prefix(4))))
        try check(ProcessKindGroups.make(four, context: .app(browser: true)).allSatisfy { if case .process = $0.key { true } else { false } },
                  "an app of four processes keeps one line per process ([I 1])")
        let five = members(app(Array(rows.prefix(5))))
        try check(ProcessKindGroups.make(five, context: .app(browser: true)).contains { $0.key == .kind(.tabs) && $0.count == 3 },
                  "an app of five groups by kind")
        let many = members(app(rows))
        for context in [ProcessKindGroups.Context.fold, .session] {
            let groups = ProcessKindGroups.make(many, context: context)
            try check(groups.count == many.count && groups.allSatisfy { $0.count == 1 }, "a \(context) is never grouped")
        }
        try check(ProcessKindGroups.make(many, context: .session).map(\.members[0].line.pid) == many.map(\.line.pid), "a session keeps its tree order")
        let fold = AppGroup(id: "folded:worker", name: "worker", bundlePath: nil,
                            members: (0..<6).map { process(200 + UInt32($0), "worker", megabytes: 10 + UInt64($0)) }, folded: 6)
        let folded = model(fold)
        try check(folded.rows.count == 6 && folded.rows.map(\.title) == (0..<6).reversed().map { "PID \(200 + $0)" },
                  "a fold reads its processes by PID, largest first")
        try check(folded.badge == "×6" && folded.strong == [.forceQuitAll(6), .quitAll(6)], "a fold keeps its count and Quit all")
    }

    private static func theAppsOwnProcessStaysItsOwnLine() throws {
        let built = model(app(rows))
        let own = try row(built, .app)
        try check(own.count == 1 && own.title == "Browser" && own.note == "the app" && own.icon == .mark, "the app's own line reads `the app`")
        try check(own.line?.actions.isEmpty == true, "the app's own line offers no `⋯`")
        let graphics = try row(built, .kind(.graphics))
        try check(graphics.count == 1 && graphics.line?.actions == [.quit, .forceQuit, .copyPID] && graphics.tooltip == "Browser Helper\nPID 14",
                  "a kind of one process is a plain line with its `⋯` and the real name in its tooltip")
        try check(built.rows.map(\.key).first == .kind(.tabs), "rows are ordered by the measure")
        try check(!built.rows.contains { $0.title.contains("Helper") }, "no row names a raw helper (A3)")
        let windows = model(app(rows), browser: false)
        try check(windows.rows.contains { $0.key == .kind(.windows) } && !windows.rows.contains { $0.key == .kind(.tabs) },
                  "another app's renderers are its windows")
        let ended = model(app(rows), live: [])
        try check(ended.ended && ended.quiet.isEmpty && ended.strong.isEmpty && ended.rows.allSatisfy { $0.line?.actions.isEmpty ?? true },
                  "an ended app offers nothing")
        var refusedRows = rows
        refusedRows[4] = process(14, "Browser Helper", megabytes: 350, cpu: 7, role: .gpu, refusal: .otherUser)
        let refused = try row(model(app(refusedRows)), .kind(.graphics))
        try check(refused.line?.actions == [.copyPID], "a refused process offers Copy PID only")
        let system = AppGroup(id: "process:WindowServer", name: "WindowServer", bundlePath: nil,
                              members: [process(148, "WindowServer", megabytes: 600, refusal: .systemProcess)])
        let protected = model(system)
        try check(protected.strong.isEmpty && protected.refusal != nil && protected.rows.first?.title == "WindowServer"
                  && protected.rows.first?.icon == .process, "a protected process says why, offers no Quit and keeps its own name")
    }

    private static func orderHoldsWhileThePointerIsInsideAndOpenGroupsSurvive() throws {
        let keys: [ProcessKindGroup.Key] = [.kind(.tabs), .app, .kind(.graphics)]
        let now: [ProcessKindGroup.Key] = [.kind(.graphics), .kind(.audioVideo), .kind(.tabs)]
        try check(ProcessKindGroups.holding(now, key: { $0 }, order: keys) == [.kind(.tabs), .kind(.graphics), .kind(.audioVideo)],
                  "held rows keep their order, a new one follows and an emptied one is gone ([I 4])")
        try check(ProcessKindGroups.holding(now, key: { $0 }, order: nil) == now, "outside the panel the measure orders the rows")
        let built = model(app(rows))
        let open = ProcessKindGroups.expanded([.kind(.tabs), .kind(.graphics), .kind(.extensions)], in: built.rows, key: \.key, count: \.count)
        try check(open == [.kind(.tabs)], "an open group survives a refresh by kind; one of a single process or gone closes ([I 5])")
        var grown = rows
        grown[2] = process(12, "Browser Helper (Renderer)", megabytes: 900, cpu: 1, role: .renderer)
        let refreshed = model(app(grown))
        let held = ProcessDetailHeldOrder(built.rows)
        let tabs = { (rows: [ProcessDetailRow]) in rows.first { $0.key == .kind(.tabs) }?.children.map(\.line.pid) }
        try check(tabs(refreshed.rows) == [12, 11, 13], "outside the panel an open group's processes follow the measure")
        try check(tabs(ProcessDetailHeldOrder.apply(held, to: refreshed.rows)) == [11, 12, 13],
                  "inside the panel an open group's processes keep their order, so the line under the pointer keeps its PID")
        try check(ProcessDetailHeldOrder.apply(held, to: refreshed.rows).map(\.key) == built.rows.map(\.key), "and the rows keep theirs")
    }

    private static func theCardAndRowsFollowTheSpec() throws {
        var growing = ResourceSeries()
        let start = Date(timeIntervalSince1970: 1_000_000)
        growing.append(1_000 * Double(mebibyte), at: start)
        growing.append(1_160 * Double(mebibyte), at: start.addingTimeInterval(120))
        let memory = model(app(rows), memory: growing)
        try check(memory.stats.map(\.label) == ["Of total", "5 min", "CPU", "CPU peak"], "the Memory page's card (PD-U05)")
        try check(memory.stats[1].critical, "5 min takes the critical colour at +150 MB (SP95)")
        var slow = ResourceSeries()
        slow.append(1_000 * Double(mebibyte), at: start)
        slow.append(1_100 * Double(mebibyte), at: start.addingTimeInterval(120))
        try check(!model(app(rows), memory: slow).stats[1].critical, "below +150 MB 5 min stays in the default ink")
        let cpu = model(app(rows), page: .cpu)
        try check(cpu.stats.map(\.label) == ["5 min peak", "Memory", "5 min", "Of total"] && cpu.unit == "% of one core", "the CPU page's card")
        try check(memory.unit == "GB" && memory.figure == ResourceFormat.decimal(2_053 / 1_024, digits: 1) && memory.figureMark == .atLeast,
                  "the lead is the group's memory, a floor (a + after the unit) when a member was unread: \(memory.figure)")
        let whole = model(app(rows.filter { $0.pid != 13 }))
        try check(whole.figureMark == .exact, "a lead every member adds to has no floor mark")
        let shares = memory.rows.map(\.share)
        try check(shares.first == 1 && shares.allSatisfy { $0 >= ProcessDetailClustersModel.minimumShare }, "bars share one scale, the largest full")
    }

    /// Roles are kept from the panel's first PID read, measured or not, and outlive a list read while the process lives; figures are kept
    /// only from measured reads, as before. Before any read the app keeps one line per process instead of one `Background` row.
    private static func rolesComeFromTheFirstReadAndOutliveListReads() throws {
        let group = app(rows)
        let unread = model(group, rolesKnown: [:])
        try check(unread.rows.count == rows.count && !unread.rows.contains { $0.key == .kind(.background) },
                  "before the first read the app is not drawn as Background ×N")
        let listRows = rows.map { process($0.pid, $0.name, megabytes: $0.memoryBytes.map { $0 / mebibyte }, cpu: $0.cpuPercent) }
        let state = AppState(markerDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("tiny-checks-\(UUID().uuidString)"))
        let snapshot = FfiProcessSnapshot(processes: listRows, sampledAt: 100, cpuMeasured: true, systemUsage: FfiSystemUsage(
            cpuPercent: 38, cpuWarmingUp: false, memoryUsedBytes: 1, memoryTotalBytes: 2, memoryAppsBytes: nil, memoryWiredBytes: nil,
            memoryCompressedBytes: nil, cpuCores: [10, 20], cpuBrand: nil, logicalCores: 12,
            loadAverage: FfiLoadAverage(one: 6, five: 5, fifteen: 4), swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: .normal,
            network: nil, networkWarmingUp: false))
        state.apply(snapshot)
        state.openDetailPanel(bound: listRows[0].identity)
        let firstRead = rows.map { row in
            FfiProcessInfo(pid: row.pid, name: row.name, user: row.user, isCurrentUser: true, parentPid: 1, startTime: row.startTime, cpuPercent: nil,
                           cpuMeasured: false, memoryBytes: 1, executablePath: row.executablePath, responsiblePid: nil, responsibleStartTime: nil,
                           role: row.role, refusal: nil)
        }
        state.applyDetailReads(firstRead, keepRoles: false)
        try check(state.detailRoles.isEmpty, "a release keeps no roles")
        state.applyDetailReads(firstRead, keepRoles: true)
        try check(state.detailReads.isEmpty, "an unmeasured read keeps no figures")
        try check(state.detailRoles.count == rows.count && state.detailRoles[rows[1].identity] == .some(.renderer)
                  && state.detailRoles.index(forKey: rows[7].identity) != nil && state.detailRoles[rows[7].identity] == .some(nil),
                  "every member's role is kept from the first read, a process without one as read")
        state.apply(snapshot)
        try check(state.detailRoles.count == rows.count, "a list read keeps the roles of processes that live")
        state.apply(FfiProcessSnapshot(processes: Array(listRows.dropLast()), sampledAt: 101, cpuMeasured: true, systemUsage: snapshot.systemUsage))
        try check(state.detailRoles.index(forKey: rows[7].identity) == nil && state.detailRoles.count == rows.count - 1, "an ended process's role goes")
        let grouped = model(state.groups.first { $0.id == group.id } ?? group, rolesKnown: state.detailRoles)
        try check(grouped.rows.contains { $0.key == .kind(.tabs) && $0.count == 3 }, "the kept roles group the list before any CPU measurement")
    }
}
