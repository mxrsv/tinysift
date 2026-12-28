import Foundation
import TinyEngine

/// The search modal's rules (SR1-SR6, SP15-SP18, SP40, AC-S5, AC-S8, AC-S11): groups and
/// their order for the mock's `tiny`, PID and owner matches, the four-item limit, where each item lands, which actions it offers,
/// the keys' state, the open request, and the off path where a release has no modal and a 0.5.1 list keeps its field.
@MainActor enum SearchIndexTests {
    static func run() async throws {
        try theMockQueryGroupsAndOrdersAsTheMockDoes()
        try anAppResultCarriesItsOwnIcon()
        try theBestGroupComesFirstAndTheCountPerGroupIsFour()
        try aPIDMatchesDigitsAndAnOwnerMatchRanksBelowARealHit()
        try eachItemLandsWhereSR3AndSR4Say()
        try actionsFollowTheItemAndCoreRefusal()
        try theKeysMoveTheChoiceAndEscapeClosesLayersInOrder()
        try theOffPathHasNoModalAndKeepsTheOldList()
        try initialsTyposAndSeveralWordsMatch()
        try everydayWordsFindPagesAndSettings()
        try installedAppsAnswerAQueryAndOpenTheirRow()
        try await theAppsOwnListIsSearchedWithoutTheRunningOnes()
        print(
            "PASS: 12 search checks (mock order for tiny, app icon, best group and four per group, PID and owner ranking, landings, actions, keys, open request, 0.5.1 fallback, off path, initials typos and words, everyday words and settings, installed apps, the app list without running apps)"
        )
    }

    private static func results(_ query: String, locked: Bool = false) -> SearchResults {
        SearchIndex.results(for: SearchIndex.items(SearchSampleData.sources(locked: locked)), query: query)
    }

    private static func titles(_ results: SearchResults, _ group: SearchGroup) -> [String] {
        results.sections.first { $0.group == group }?.items.map(\.title) ?? []
    }

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }

    private static func theMockQueryGroupsAndOrdersAsTheMockDoes() throws {
        let found = results("tiny")
        try check(found.sections.map(\.group) == [.sessions, .apps, .ports], "sessions lead, then processes, then ports: no page matches")
        try check(titles(found, .sessions) == ["tinysift (2)", "tinysift"], "both sessions, the busier first")
        try check(titles(found, .apps) == ["node (mcp: playwright)", "swift-build", "swift-frontend"],
                  "what the first session started, by index order, root left out")
        try check(titles(found, .ports) == ["Port 3001", "Port 52993"], "its ports by number, another session's port left out")
        let session = found.items[0]
        try check(session.detail == "PID 59953" && session.value == "112%", "a session shows its PID and the CPU of everything it runs")
        try check(found.items[2].detail == "PID 60110" && found.items[2].value == "22%", "a process shows its PID and its own CPU")
        try check(SearchIndex.matchRanges(in: "tinysift (2)", query: "TINY").map { String("tinysift (2)"[$0]) } == ["tiny"], "the match is found without case")
        try check(SearchIndex.matchRanges(in: "swift", query: "").isEmpty, "no query matches nothing")
    }

    private static func anAppResultCarriesItsOwnIcon() throws {
        let items = SearchIndex.items(SearchSampleData.sources())
        let chrome = try require(items.first { $0.title == "Google Chrome" }, "Chrome is an app result")
        try check(chrome.mark == .app(bundlePath: "/Applications/Google Chrome.app"), "an app result is marked with the app's own bundle, not the process glyph")
        try check(items.first { $0.title == "swift-build" }?.mark == .process && items.first { $0.title == "tinysift (2)" }?.mark == .tool(.claudeCode),
                  "a process keeps the glyph and a session its tool's logo")
    }

    private static func theBestGroupComesFirstAndTheCountPerGroupIsFour() throws {
        let helper = AppGroup(id: "helper", name: "Overview helper", bundlePath: nil, members: Array(SearchSampleData.processes.prefix(1)))
        let crowded = SearchIndex.results(
            for: SearchIndex.items(SearchSources(groups: [helper], pages: [(screen: .overview, title: "Overview")])), query: "overview")
        try check(crowded.sections.map(\.group) == [.pages, .apps], "an exact page beats a worse group that sorts earlier, which still follows")
        let wide = results("")
        try check(wide.sections.map(\.group) == [.sessions, .apps, .ports, .pages], "no query lists every group in its own order")
        try check(wide.sections.allSatisfy { $0.items.count <= SearchIndex.itemsPerGroup }, "at most four items per group")
        try check(titles(wide, .apps).count == 4 && titles(wide, .apps).first == "Xcode", "apps are listed by CPU, busiest first")
        try check(SearchIndex.score("Visual Studio Code", query: "code") == 2 && SearchIndex.score("swift-build", query: "build") == 2,
                  "the start of a word scores above a match inside one")
        try check(SearchIndex.score("Xcode", query: "xcode") == 4 && SearchIndex.score("Xcode", query: "xc") == 3 && SearchIndex.score("Xcode", query: "code") == 1,
                  "exact 4, prefix 3, inside 1")
        try check(results("zzqx").sections.isEmpty && results("zzqx").items.isEmpty, "nothing matches nonsense")
    }

    private static func initialsTyposAndSeveralWordsMatch() throws {
        try check(SearchIndex.score("Visual Studio Code", query: "vsc") == 2 && SearchIndex.score("Visual Studio Code", query: "VS") == 2,
                  "the words' initials, or their start, match as the start of a word")
        try check(SearchIndex.score("WindowServer", query: "server") == 2 && SearchIndex.score("WindowServer", query: "ws") == 2,
                  "a capital after a small letter starts a word")
        try check(SearchIndex.score("Google Chrome", query: "chorme", typos: true) == 1 && SearchIndex.score("Spotify", query: "spotfy", typos: true) == 1
                  && SearchIndex.score("Safari", query: "sfari", typos: true) == 1, "a swapped, missing or wrong letter is one typo and still matches")
        try check(SearchIndex.score("Xcode", query: "xcde", typos: true) == 1 && SearchIndex.score("Slack", query: "slck", typos: true) == 1,
                  "a typo in a short name matches")
        try check(SearchIndex.score("Safari", query: "sfr", typos: true) == 0 && SearchIndex.score("Slack", query: "stack", typos: true) == 1
                  && SearchIndex.score("Slack", query: "stuck", typos: true) == 0, "under four letters no typo is forgiven, and two typos never")
        try check(SearchIndex.score("Google Chrome", query: "chorme") == 0, "the lists forgive a typo only when asked")
        try check(SearchIndex.score("node 60110", query: "60111", typos: true) == 0, "digits take no typo: a PID is matched as typed")
        try check(SearchIndex.score("Google Chrome Helper (Renderer)", query: "chrome render") == 2
                  && SearchIndex.score("Google Chrome Helper", query: "helper chrome") == 2, "several words match in any order")
        try check(SearchIndex.score("Google Chrome Helper", query: "chrome safari") == 0, "every word must match")
        try check(SearchIndex.score("Café", query: "cafe") == 4 && SearchIndex.score("Zalo", query: "ZALO") == 4, "case and accents never matter")
        try check(SearchIndex.score("Điện Biên", query: "dien") == 3 && SearchIndex.score("du-an-đep", query: "dep") == 2
                  && SearchIndex.score("Dien", query: "điện") == 4, "Vietnamese đ reads as d, both ways")
        try check(SearchIndex.score("Code", query: "ｃｏｄｅ") == 4, "full-width letters read as their plain ones")
        try check(SearchIndex.matchRanges(in: "Dự án Điện", query: "dien").map { String("Dự án Điện"[$0]) } == ["Điện"],
                  "the bold stretch is the original letters a folded match found")
        let helper = "Google Chrome Helper"
        try check(SearchIndex.matchRanges(in: helper, query: "helper chrome").map { String(helper[$0]) } == ["Chrome", "Helper"],
                  "each word found is bold, in reading order")
        try check(SearchIndex.matchRanges(in: "Visual Studio Code", query: "vsc").isEmpty, "initials bold nothing")
        try check(titles(results("xcde"), .apps).first == "Xcode", "the window finds Xcode through a typo")
    }

    private static func everydayWordsFindPagesAndSettings() throws {
        let items = SearchIndex.items(SearchSampleData.sources(words: true))
        func found(_ query: String) -> SearchResults { SearchIndex.results(for: items, query: query) }
        let leads: [(query: String, screen: AppState.Screen)] = [
            ("uninstall", .apps), ("cache", .smartClean), ("trash", .smartClean), ("node_modules", .projects), ("disk space", .storage),
            ("free up space", .smartClean), ("unistall", .apps),
        ]
        for (query, screen) in leads {
            let first = found(query).sections.first { $0.group == .pages }?.items.first
            try check(first?.landing == .page(screen), "“\(query)” leads to \(screen.title)")
        }
        for name in ["code", "activity monitor", "chrome"] {
            try check(found(name).sections.allSatisfy { $0.group != .pages }, "“\(name)” is an app’s name, so it leads to no page")
        }
        try check(results("cache").sections.allSatisfy { $0.group != .pages }, "with the switch off a page answers to its name only")
        let schedule = found("schedule")
        try check(schedule.sections.map(\.group) == [.settings], "a setting is found by an everyday word")
        for name in ["tiny", "app"] {
            try check(found(name).sections.allSatisfy { $0.group != .settings }, "“\(name)” leads to no setting: every setting is the app’s")
        }
        let scan = schedule.items.first
        try check(scan?.title == "Scan automatically" && scan?.detail == "Settings › Clean" && scan?.landing == .settings(.clean),
                  "named as Settings names it, with its section, where it lands")
        try check(scan?.actions == [.openSettings] && scan?.offersActions == false && scan?.opens.title == "Open Settings",
                  "a setting can only be opened: nothing is changed from search")
        let page = items.first { $0.id == "page:Smart Clean" }
        try check(page?.opens.title == "Open Smart Clean" && page?.offersActions == false && page?.detail != nil, "a page says what it is for")
        try check(found("").sections.allSatisfy { $0.group.showsUnasked }, "installed apps and settings wait for a query")
        let query = SearchIndex.Query("cache")
        try check(SearchWords.score(["cache"], query: query) == 4 && SearchWords.score(["web cache"], query: query) == 2, "a whole word leads, a part follows")
        try check(SearchWords.score(["cache"], query: SearchIndex.Query("ca")) == 0, "two letters start no everyday word")
        try check(SearchWords.score(["cache"], query: SearchIndex.Query("cahce")) == 0
                  && SearchWords.score(["cache"], query: SearchIndex.Query("cahce"), typos: true) == 1, "a typo counts only when asked")
        for screen in AppState.Screen.listed where screen != .overview {
            try check(SearchWords.page(screen) != nil, "\(screen.title) has its line and words")
        }
        try check(Set(SearchWords.settings.map(\.title)).count == SearchWords.settings.count, "no setting is listed twice")
    }

    private static func installedAppsAnswerAQueryAndOpenTheirRow() throws {
        let items = SearchIndex.items(SearchSampleData.sources(words: true))
        let notion = try require(SearchIndex.results(for: items, query: "notion").items.first, "an app that is not running is found")
        try check(notion.group == .installed && notion.detail == "Not running · \(ResourceFormat.fileBytes(1_100_000_000))", "with its state and size")
        try check(notion.landing == .installed(path: "/Applications/Notion.app"), "it lands on its row in Applications")
        try check(notion.actions == [.showIn("Applications"), .revealInFinder] && notion.subject == .none, "shown there or in Finder, never uninstalled or quit")
        try check(items.first { $0.title == "Sketch" }?.detail == "Not running", "a size still being read is left out, not drawn as 0")
        let state = AppState()
        state.statsSearchOpen = true
        state.open(notion.landing)
        try check(!state.statsSearchOpen && state.boardSheet == .applications && state.boardAppShown == "/Applications/Notion.app",
                  "the Applications sheet opens and is told which app")
        state.boardSheet = .largeFiles
        try check(state.boardAppShown == nil, "a request the sheet never took goes with it")
        SettingsRoute.shared.section = nil
        state.open(.settings(.clean))
        let asked = SettingsRoute.shared.section
        SettingsRoute.shared.section = nil
        try check(asked == .clean && state.settingsShowing && state.boardSheet == .largeFiles, "a setting opens Settings at its section and leaves the board as it is")
    }

    private static func theAppsOwnListIsSearchedWithoutTheRunningOnes() async throws {
        SearchWordsSwitch.override = true
        defer { SearchWordsSwitch.override = nil }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-search-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let state = AppState(uninstallEngine: FakeUninstallEngine(marker: InFlightMarker(directory: directory)), markerDirectory: directory)
        state.searchRunning = { SearchRunning() }
        await state.uninstall.list()?.value
        try check(state.searchSources().installed.isEmpty, "until the running apps are known none is called not running")
        let safari = FfiProcessInfo(pid: 7, name: "Safari", user: "alice", isCurrentUser: true, parentPid: nil, startTime: 10, cpuPercent: 1,
                                    cpuMeasured: true, memoryBytes: 1024, executablePath: "/Applications/Safari.app/Contents/MacOS/Safari", refusal: nil)
        state.apply(snapshot([safari]))
        try check(state.searchSources().installed.map(\.name) == ["Discord"], "Safari runs, so it is under Apps & processes only")
        state.searchRunning = { SearchRunning(apps: [.init(id: "com.hnc.Discord", path: "/Elsewhere/Discord.app")]) }
        try check(state.searchSources().installed.isEmpty, "an app macOS runs from another path is running too")
        state.searchRunning = { SearchRunning(apps: [.init(id: nil, path: "/Applications/Discord.app")]) }
        try check(state.searchSources().installed.isEmpty, "so is one it runs from the listed path")
        state.searchRunning = { SearchRunning(apps: [.init(id: "com.hnc.Discord", path: "/Applications/Safari.app")]) }
        try check(state.searchSources().installed.map(\.name) == ["Discord"], "another listed app with the same bundle id is not this one")
        state.searchRunning = { SearchRunning() }
        try check(state.searchSources().settings.contains { $0.section == .clean } && state.searchSources().words, "settings and words come with the switch")
        SearchWordsSwitch.override = false
        let off = state.searchSources()
        try check(off.installed.isEmpty && off.settings.isEmpty && !off.words, "with the switch off search is as it was")
    }

    private static func aPIDMatchesDigitsAndAnOwnerMatchRanksBelowARealHit() throws {
        try check(titles(results("601"), .apps) == ["node (mcp: playwright)"], "digits match the start of a PID")
        try check(titles(results("59953"), .sessions) == ["tinysift (2)"], "a session is found by its PID")
        try check(titles(results("0488"), .apps) == ["swift-frontend"], "digits inside a PID rank, below a prefix")
        let items = SearchIndex.items(SearchSampleData.sources())
        let node = items.first { $0.title == "node (mcp: playwright)" }
        let session = items.first { $0.title == "tinysift (2)" }
        try check(node.map { SearchIndex.rank($0, query: "tiny") } == 1 && session.map { SearchIndex.rank($0, query: "tiny") } == 3,
                  "matching the owning session lists its process below a real hit")
        try check(node.map { SearchIndex.rank($0, query: "playwright") } == 2, "its own name still ranks at full strength")
        let port = items.first { $0.title == "Port 3001" }
        try check(port?.owner == "tinysift (2)" && port.map { SearchIndex.rank($0, query: "tinysift") } == 1, "a port is owned by the session that holds it")
        let other = items.first { $0.title == "Port 5173" }
        try check(other?.owner == "sample-deck", "a port of a session shows that session, not its process")
    }

    private static func eachItemLandsWhereSR3AndSR4Say() throws {
        let items = SearchIndex.items(SearchSampleData.sources())
        func item(_ title: String) -> SearchItem? { items.first { $0.title == title } }
        guard case .item(.agents, .session(let id, let directory))? = item("tinysift (2)")?.landing else {
            throw CheckFailure(message: "a session lands on Agents with its session")
        }
        try check(id.contains(":59953:") && directory == "/Users/me/Documents/Development/Personal/tinysift", "by its id, with its repo")
        try check(item("tinysift (2)")?.destination == "Agents", "and the bar says so")
        guard case .item(.agents, .session(let folded, _))? = item("swift-build")?.landing else {
            throw CheckFailure(message: "a process folded into Agents · N lands on its session")
        }
        try check(folded == id && item("swift-build")?.destination == "Agents", "SR4: its session on Agents, not CPU")
        guard case .item(.cpu, .group(_, let process))? = item("Xcode")?.landing else { throw CheckFailure(message: "an app lands on CPU with its popover") }
        try check(process == ProcessIdentity(pid: 900, startTime: 1_762_400_010), "bound to the app's main process by PID and start time")
        try check(item("Port 3001")?.landing == .page(.network) && item("Port 3001")?.destination == "Network", "a port lands on Network with nothing opened")
        try check(item("Agents")?.landing == .page(.agents) && item("CPU")?.landing == .page(.cpu), "a page lands on that page")
    }

    private static func actionsFollowTheItemAndCoreRefusal() throws {
        let items = SearchIndex.items(SearchSampleData.sources())
        func actions(_ title: String) -> [SearchAction]? { items.first { $0.title == title }?.actions }
        try check(actions("tinysift (2)") == [.open("Agents"), .quit, .forceQuit, .copyPID, .revealInFinder, .openRepo],
                  "a session: open, quit, force quit, copy PID, reveal, open repo")
        try check(actions("Xcode") == [.open("CPU"), .quit, .forceQuit, .copyPID, .revealInFinder], "an app: no repo")
        try check(actions("WindowServer") == [.open("CPU"), .copyPID], "a process core refuses has no Quit or Force Quit, and no file to reveal")
        try check(actions("Port 3001") == [.open("Network")] && actions("Overview")?.count == 1, "a port or a page can only be opened (question 13: no Copy port)")
        try check(SearchAction.forceQuit.isDestructive && !SearchAction.quit.isDestructive, "only Force Quit is destructive")
        let state = AppState()
        try check(state.searchTarget(of: .process(ProcessIdentity(pid: 60_110, startTime: 1))) == nil
                  && state.searchTarget(of: .session("gone")) == nil && state.searchTarget(of: .group("gone")) == nil,
                  "an app, session or process that is gone has no target, so nothing is sent")
    }

    private static func theKeysMoveTheChoiceAndEscapeClosesLayersInOrder() throws {
        let ids = ["a", "b", "c"]
        var selection = SearchSelection()
        try check(selection.index(in: ids) == 0 && selection.index(in: []) == nil, "the first result is chosen, none when empty")
        selection.move(-1, in: ids)
        try check(selection.selected == "c", "↑ from the first wraps to the last")
        selection.move(1, in: ids)
        try check(selection.selected == "a", "↓ from the last wraps to the first")
        selection.point(at: "b")
        try check(selection.index(in: ids) == 1 && selection.index(in: ["x", "y"]) == 0, "the pointer chooses, and a result that went falls back to the first")
        selection.toggleActions(hasResult: true)
        selection.moveAction(-1, count: 3)
        try check(selection.actionsOpen && selection.actionIndex == 2, "⌘K opens the list and ↑ wraps inside it")
        try check(!selection.escape() && !selection.actionsOpen, "Esc closes ⌘K's list first")
        try check(selection.escape(), "and the next Esc closes the modal")
        selection.toggleActions(hasResult: false)
        try check(!selection.actionsOpen, "⌘K with no result opens nothing")
        selection.toggleActions(hasResult: true)
        selection.queryChanged()
        try check(selection == SearchSelection(), "a new query starts again from the best match with ⌘K closed")
    }

    private static func state(regions: Set<StatsRegion>) -> AppState {
        let state = AppState()
        state.statsRegions = regions
        state.statsSearchOpen = true
        state.apply(snapshot(SearchSampleData.processes))
        return state
    }

    private static func snapshot(_ processes: [FfiProcessInfo]) -> FfiProcessSnapshot {
        FfiProcessSnapshot(processes: processes, sampledAt: 100, cpuMeasured: true,
                           systemUsage: FfiSystemUsage(cpuPercent: nil, cpuWarmingUp: true, memoryUsedBytes: nil, memoryTotalBytes: nil,
                                                       memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [],
                                                       cpuBrand: nil, logicalCores: nil, loadAverage: nil, swapUsedBytes: nil,
                                                       swapTotalBytes: nil, memoryPressure: nil))
    }

    private static func theOffPathHasNoModalAndKeepsTheOldList() throws {
        let state = AppState()
        state.statsRegions = []
        state.statsSearchOpen = true
        try check(!state.searchIsShowing, "with the search region off no modal draws even if the flag is set")
        state.statsRegions = [.search]
        try check(state.searchIsShowing, "the modal shows while search is on and open")
        state.statsSearchOpen = false
        try check(!state.searchIsShowing, "and not while closed")
        for page in [ResourcePage.cpu, .memory] {
            try check(!StatsPagesSwitch.removesListSearch(of: page, regions: []), "a release's list keeps its field")
            try check(StatsPagesSwitch.removesListSearch(of: page), "every build drops the list field, as search lives in the modal")
        }
        let all = StatsPagesSwitch.built
        try check(StatsPagesSwitch.removesListSearch(of: .cpu, regions: all) && StatsPagesSwitch.removesListSearch(of: .memory, regions: all),
                  "CPU and RAM lose their field when the modal and their region are on")
        try check(!StatsPagesSwitch.removesListSearch(of: .cpu, regions: all.subtracting([.cpu])) && StatsPagesSwitch.removesListSearch(of: .memory, regions: all.subtracting([.cpu])),
                  "each page follows its own region")
        try check(!StatsPagesSwitch.removesListSearch(of: .cpu, regions: [.cpu, .ram]), "without the modal the field stays: nowhere else to search")
        try check(state.statsOpenRequest == nil, "nothing was recorded")
    }
}
