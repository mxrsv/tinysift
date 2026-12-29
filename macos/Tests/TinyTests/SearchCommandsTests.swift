import Foundation
import TinyEngine

/// Search that acts (widget-board D340): the verbs, what an empty field, a name, a verb and nothing found list, what the detail offers, what each
/// command opens, and that none of them deletes, quits or updates by itself. The switch is off in every other suite.
@MainActor enum SearchCommandsTests {
    static func run() async throws {
        SearchCommandsSwitch.override = true
        defer { SearchCommandsSwitch.override = nil }
        try aVerbIsAWholeWord()
        try anEmptyFieldSuggestsWhatThereIsToDo()
        try smartCleanSaysWhereItStands()
        try anAppBringsWhatTheMacHoldsOfIt()
        try aVerbListsTheAppsItCanTake()
        try aSwitchTurnsInItsRow()
        try nothingFoundOffersWordsThatFind()
        try theDetailListsEachActionOnce()
        try theArrowsReachTheActions()
        try returnIsWhatWasDrawn()
        try whatIsNotKnownIsNotSaid()
        try anAppIsNotChargedForAnAgent()
        try aVerbNeverTakesALookalike()
        try figuresKeepTheirMarks()
        try theRowAPersonIsOnStays()
        try theFieldMakesRoomOnTheBoard()
        try aCommandOpensWhatItsButtonOpens()
        try whatNeedsAnAnswerAsksFirst()
        try searchStandsOnTheBoardAlone()
        try offKeepsTheOldSearch()
        print("PASS: 20 search command checks (whole-word verbs, suggestions, Smart Clean's phases, an app with its scans and processes, a verb's apps, a switch in its row, words for no answer, actions once each with Force Quit last, the arrows' way into them, Return as it was drawn or nothing, no state that is not known, an app without its agents' use, no lookalike for a verb, figures with their marks, the row a person is on, the window's room, what each command opens, nothing done without its own review or question, closed by a sheet or a tab, unchanged while off)")
    }

    // MARK: Sources

    private typealias Sources = SearchCommandSources

    private static let xcode = "/Applications/Xcode.app", notion = "/Applications/Notion.app", safari = "/Applications/Safari.app"

    private static func sources() -> Sources {
        var sources = Sources()
        sources.smartClean = .init(phase: .results, found: "7.4 GB", groups: (1...6).map { SearchFact(label: "Group \($0)", value: "1 GB") }, age: "scanned 2 hours ago", cleanable: true)
        sources.trash = .init(size: "3.1 GB", items: 214)
        sources.apps = [
            .init(name: "Xcode", path: xcode, bytes: 12_000_000_000, lastUsed: "Now", running: true, update: "27.2"),
            .init(name: "Notion", path: notion, bytes: 1_100_000_000, lastUsed: "3 months ago"),
            .init(name: "Safari", path: safari, bytes: 10_000_000, blocked: "Part of macOS"),
        ]
        sources.files = [.init(name: "xcode-backup.zip", path: "/Users/me/Downloads/xcode-backup.zip", size: "up to 840 MB")]
        sources.logins = [.init(id: "one", name: "Xcode helper", owner: "Xcode", on: true, running: false, starts: "On a schedule"),
                          .init(id: "two", name: "Notion agent", owner: "Notion", on: true, running: false, starts: "At login", locked: "Only System Settings can turn it off.")]
        // One Homebrew updates that the list does not show.
        sources.updates = [SearchFact(label: "Xcode", value: "27.2"), SearchFact(label: "wget", value: "1.25")]
        sources.browsers = [.init(name: "Google Chrome", size: "1.2 GB", profiles: 3, extensions: 14)]
        sources.tools = [.init(screen: .largeFiles, title: "Large Files", scanning: false), .init(screen: .projects, title: "Projects", scanning: true)]
        sources.toggles = [.openAtLogin: false, .sharesUsage: true]
        return sources
    }

    private static func results(_ query: String, _ sources: Sources? = nil) -> SearchResults {
        SearchCommands.results(SearchSampleData.sources(), sources ?? self.sources(), query: query)
    }

    private static func group(_ results: SearchResults, _ group: SearchGroup) -> [SearchItem] { results.sections.first { $0.group == group }?.items ?? [] }

    private static func item(_ query: String, _ id: String, _ sources: Sources? = nil) throws -> SearchItem {
        let items = results(query, sources).items
        guard let item = items.first(where: { $0.id == id }) else { throw CheckFailure(message: "“\(query)” lists no \(id): \(items.map(\.id))") }
        return item
    }

    // MARK: What it lists

    private static func aVerbIsAWholeWord() throws {
        func parsed(_ query: String) -> String? { SearchVerb.parse(query).map { "\($0.verb):\($0.rest)" } }
        try check(parsed("uninstall spot") == "uninstall:spot" && parsed("  Remove   Final Cut ") == "uninstall:final cut", "a verb and the words after it")
        try check(parsed("quit") == "quit:" && parsed("force quit chrome") == "forceQuit:chrome", "alone, and the longer verb first")
        try check(parsed("quite") == nil && parsed("updater") == nil && parsed("") == nil, "a longer word is no verb")
    }

    private static func anEmptyFieldSuggestsWhatThereIsToDo() throws {
        let found = results("  ")
        try check(found.sections.map(\.group) == [.suggested, .busy], "two groups: \(found.sections.map(\.group))")
        try check(group(found, .suggested).map(\.title) == ["Smart Clean…", "Empty Trash…", "Update apps…", "Scan Everything"], "\(group(found, .suggested).map(\.title))")
        try check(group(found, .busy).map(\.title) == ["Xcode", "Google Chrome", "Figma"], "the three busiest apps, no lone process: \(group(found, .busy).map(\.title))")
        try check(group(found, .busy)[0].value?.hasSuffix(" CPU") == true && group(found, .busy)[1].detail?.hasSuffix(" of memory") == true, "with their figures")
        let bare = results("", Sources())
        try check(group(bare, .suggested).map(\.title) == ["Scan this Mac", "Scan Everything"], "an empty Trash and no update are not offered: \(group(bare, .suggested).map(\.title))")
    }

    private static func smartCleanSaysWhereItStands() throws {
        let ready = try item("clean", "command:smart-clean")
        try check(ready.value == "7.4 GB" && ready.opens == .run(.reviewSmartClean, "Review and Clean…"), "it opens the review, which a Clean starts from")
        let facts = ready.about?.facts.map(\.label) ?? []
        try check(facts == ["Group 1", "Group 2", "Group 3", "Group 4", "2 more groups", "Total"], "its largest groups and the total: \(facts)")
        func at(_ phase: Sources.SmartClean.Phase) throws -> SearchItem {
            var sources = Sources()
            sources.smartClean.phase = phase
            sources.smartClean.cleanable = phase == .results
            return try item("smart clean", "command:smart-clean", sources)
        }
        let never = try at(.never), scanning = try at(.scanning), cleaning = try at(.cleaning), empty = try at(.results)
        try check(never.opens == .run(.scanSmartClean, "Scan"), "never scanned: a scan")
        try check(scanning.sideActions.contains(.run(.stopSmartClean, "Stop Scanning")), "scanning: Stop")
        try check(cleaning.opens == .run(.reviewSmartClean, "Open Smart Clean"), "cleaning: its sheet, no second Clean")
        try check(empty.detail == "Nothing to clean" && empty.value == nil && empty.title == "Smart Clean", "nothing found promises nothing")
        var sources = sources()
        sources.smartClean.cleanable = false
        let kept = try item("clean", "command:smart-clean", sources)
        try check(kept.opens == .run(.scanSmartClean, "Scan Again") && kept.value == "7.4 GB" && kept.title == "Smart Clean", "a scan kept from before a relaunch cannot be cleaned")
        try check(!results("scan", sources).items.contains { $0.id == "command:scan-smart-clean" }, "and its own row is the one Scan Again")
        sources.smartClean.failed = true
        sources.smartClean.cleanable = true
        let failed = try item("clean", "command:smart-clean", sources)
        try check(failed.detail == "Scan failed" && failed.about?.status == "Scan failed" && failed.opens == .run(.scanSmartClean, "Scan Again"), "a failed scan says so")
        sources.smartClean.found = nil
        sources.smartClean.phase = .never
        let first = try item("clean", "command:smart-clean", sources)
        try check(first.about?.status == "Scan failed", "a first one too, never “not scanned yet”")
        sources.smartClean.failed = false
        sources.smartClean.waiting = true
        let waiting = try item("clean", "command:smart-clean", sources)
        try check(waiting.detail == "Scan starts after what is running" && !waiting.sideActions.contains { if case .run(.scanSmartClean, _) = $0 { true } else { false } },
                  "one that waits is not offered again: \(waiting.sideActions.map(\.title))")
    }

    private static func anAppBringsWhatTheMacHoldsOfIt() throws {
        let found = results("xcode")
        try check(found.items.first?.title == "Xcode" && found.sections.first?.group == .apps, "the app comes first: \(found.items.map(\.title))")
        try check(Set(group(found, .onThisMac).map(\.id)) == ["login:one", "file:/Users/me/Downloads/xcode-backup.zip"], "then what the scans hold: \(group(found, .onThisMac).map(\.id))")
        let app = found.items[0]
        try check(app.detail == "Running · update ready" && app.value?.hasSuffix(" CPU") == true, "its line and figure: \(app.detail ?? "none")")
        try check(app.about?.facts.map(\.label) == ["CPU", "Memory", "App size", "Last used", "Update"], "its facts: \(app.about?.facts.map(\.label) ?? [])")
        try check(app.sideActions == [.open("CPU"), .quit, .run(.updateApp(path: xcode), "Update…"), .revealInFinder,
                                      .run(.uninstall(path: xcode, name: "Xcode"), "Uninstall…"), .forceQuit], "its actions: \(app.sideActions.map(\.title))")
        let browser = try item("chrome", "browser:Google Chrome")
        try check(browser.value == "1.2 GB" && browser.detail == "3 profiles, 14 extensions", "what Browsers holds: \(browser.detail ?? "none")")
        let quiet = try item("notion", "installed:\(notion)")
        try check(!quiet.sideActions.contains(.quit) && quiet.sideActions.contains(.run(.uninstall(path: notion, name: "Notion"), "Uninstall…")), "an app that is not running has no Quit")
    }

    private static func aVerbListsTheAppsItCanTake() throws {
        let all = group(results("uninstall"), .actions).map(\.title)
        try check(all == ["Uninstall Xcode…", "Uninstall Notion…"], "the largest first, and none macOS keeps: \(all)")
        let one = results("uninstall noti")
        try check(one.items.first?.opens == .run(.uninstall(path: notion, name: "Notion"), "Review and Uninstall…"), "↵ opens its review: \(one.items.map(\.title))")
        try check(group(one, .actions).count == 1, "that app alone")
        let quit = group(results("quit"), .actions)
        try check(quit.first?.title == "Quit Xcode…" && quit.allSatisfy { $0.opens == .quit && $0.canQuit }, "Quit lists what runs, the busiest first: \(quit.map(\.title))")
        try check(!quit.contains { $0.title.contains("WindowServer") }, "and nothing core refuses")
        try check(group(results("force quit figma"), .actions).first?.opens == .forceQuit, "Force Quit is its own verb")
        try check(group(results("update"), .actions).first?.opens == .run(.updateApp(path: xcode), "Review Update…"), "Update lists what has one")
        try check(results("open large files").items.contains { $0.id == "page:\(AppState.Screen.largeFiles.rawValue)" }, "Open finds a place")
        let ids = results("uninstall").items.map(\.id)
        try check(Set(ids).count == ids.count, "no row twice: \(ids)")
    }

    private static func aSwitchTurnsInItsRow() throws {
        let setting = results(SearchWords.openAtLogin).items.first { $0.isOn != nil && $0.group == .settings }
        try check(setting?.isOn == false && setting?.opens == .run(.turn(.openAtLogin), "Turn On"), "a setting turns where it stands")
        try check(setting?.sideActions.contains(.openSettings) == true, "and still opens Settings")
        let login = try item("xcode", "login:one"), locked = try item("notion", "login:two")
        try check(login.isOn == true && login.opens == .run(.turnLoginItem("one"), "Turn Off"), "so does a login item")
        try check(locked.isOn == nil && locked.opens == .openPage(AppState.Screen.loginItems.title), "one macOS holds only opens its sheet")
    }

    private static func whatIsNotKnownIsNotSaid() throws {
        let locked = try item("notion", "login:two"), free = try item("xcode", "login:one")
        try check(locked.about?.note == "Only System Settings can turn it off." && locked.about?.facts.map(\.label) == ["Running"], "a locked login item's state is not claimed")
        try check(free.about?.facts.first == SearchFact(label: "Starts", value: "On a schedule"), "one that starts on a schedule says so")
        var sources = sources()
        sources.apps[1].update = "4.0"
        for query in ["uninstall notion", "update notion"] {
            let row = try item(query, "\(query.prefix { $0 != " " }):\(notion)", sources)
            try check(row.about?.status == nil, "\(query): whether it runs is left out until that is known")
        }
        sources.apps[1].running = true
        let open = try item("uninstall notion", "uninstall:\(notion)", sources)
        try check(open.about?.status == "Open now" && open.about?.note?.hasPrefix("Notion is open.") == true, "and said once it is")
        let updates = try item("", "command:update-apps")
        try check(updates.value == "2" && updates.detail == "Xcode and wget", "the count is the sheet's, one the list does not show included")
    }

    /// An agent started in an app's terminal has its own row: the app's figures and processes leave it out, as its own row on Monitor does.
    private static func anAppIsNotChargedForAnAgent() throws {
        var search = SearchSampleData.sources()
        let plain = try item("xcode", "group:\(search.groups.first { $0.name == "Xcode" }?.id ?? "")")
        search.groups = search.groups.map { group in
            guard group.name == "Xcode" else { return group }
            return AppGroup(id: group.id, name: group.name, bundlePath: group.bundlePath, members: group.members + search.sessions.flatMap(\.members), kind: group.kind)
        }
        let found = SearchCommands.results(search, sources(), query: "xcode")
        try check(found.items.first { $0.id == plain.id }?.about == plain.about, "the same figures: \(String(describing: found.items.first?.about))")
        try check(group(found, .processes).isEmpty, "and none of the agent's processes under it")
    }

    /// A verb on an app that cannot take it never offers another app with a similar name, and what the app says is shown instead.
    private static func aVerbNeverTakesALookalike() throws {
        var sources = sources()
        sources.apps.append(.init(name: "Sigma", path: "/Applications/Sigma.app", bytes: 1))
        try check(results("quit sigma", sources).items.allSatisfy { $0.opens != .quit }, "Sigma is closed: Figma is not offered: \(results("quit sigma", sources).items.map(\.title))")
        try check(results("quit figna").items.first?.opens == .quit, "a typo no app goes by still finds Figma")
        let safari = results("uninstall safari")
        try check(safari.items.allSatisfy { if case .run(.uninstall, _) = $0.opens { false } else { true } }, "an app that cannot go has no uninstall")
        try check(results("delete trash").items.first?.id == "command:empty-trash", "a verb before a command finds it: \(results("delete trash").items.map(\.id))")
    }

    /// Figures as their own sheets write them, a least and a most included.
    private static func figuresKeepTheirMarks() throws {
        var sources = sources()
        sources.updatesPartly = true
        let updates = try item("", "command:update-apps", sources)
        try check(updates.value == "2+" && updates.about?.status == "At least 2 apps", "a source that has not answered: \(updates.value ?? "none")")
        sources.trash = .init(size: nil, items: 3)
        let trash = try item("trash", "command:empty-trash", sources)
        try check(trash.value == nil && trash.detail == "3 items" && trash.about?.facts.map(\.label) == ["Items"], "a Trash that takes no space says no size")
        let archive = try item("xcode", "file:/Users/me/Downloads/xcode-backup.zip")
        try check(archive.value == "up to 840 MB", "a ceiling stays one")
        sources.files = [.init(name: "disk.iso", path: "/Users/me/disk.iso", size: nil, onDisk: "4.2 GB, shared with UTM")]
        let shared = try item("disk.iso", "file:/Users/me/disk.iso", sources)
        try check(shared.value == nil && shared.about?.facts.map(\.value) == ["Nothing", "4.2 GB, shared with UTM"], "a file that frees nothing says why")
    }

    /// The busy list changes with every sample: the row a person is on stays, and once its app quits no other takes its place.
    private static func theRowAPersonIsOnStays() throws {
        let apps = SearchIndex.items(SearchSampleData.sources()).filter { $0.group == .apps && $0.isApp }
        let last = try unwrap(apps.last)
        try check(apps.count > SearchCommands.busiest, "more apps than the list shows")
        let kept = SearchCommands.results(SearchSampleData.sources(), sources(), query: "", keep: last.id)
        try check(group(kept, .busy).count == SearchCommands.busiest && group(kept, .busy).last?.id == last.id, "kept in the last place: \(group(kept, .busy).map(\.title))")
        var selection = SearchSelection()
        selection.point(at: last.id)
        try check(selection.chosen(in: kept.items)?.id == last.id && selection.chosen(in: Array(apps.prefix(1))) == nil, "gone, nothing is chosen")
        selection.queryChanged()
        try check(selection.chosen(in: apps)?.id == apps[0].id, "new words start from the best match")
        selection.redrawn(apps, shown: nil)
        try check(selection.chosen(in: Array(apps.dropFirst())) == nil, "the best match is held too once it was shown")
        // Its Force Quit under the keys, the app exits: ↓ is back in the list, and Return is the new row's own.
        selection.enterActions(of: apps[0])
        let left = Array(apps.dropFirst())
        selection.redrawn(left, shown: apps[0].id)
        selection.step(1, in: left)
        try check(!selection.actionsOpen && selection.chosen(in: left)?.id == left[0].id, "↓ goes to the first row")
        let answer = selection.answer(in: left)
        try check(answer?.item.id == left[0].id && answer?.action == left[0].opens, "Return does what the row is lit for")
        // Nothing was found until the apps were read: the first of them is chosen, not an offered word that is gone.
        selection.queryChanged()
        selection.redrawn(SearchCommands.tries, shown: nil)
        selection.redrawn(apps, shown: SearchCommands.tries[0].id)
        try check(selection.chosen(in: apps)?.id == apps[0].id, "what arrives late is chosen")
    }

    private static func unwrap<T>(_ value: T?) throws -> T {
        guard let value else { throw CheckFailure(message: "missing value") }
        return value
    }

    private static func nothingFoundOffersWordsThatFind() throws {
        try check(results("wifi password").sections.isEmpty, "nothing found")
        for offer in SearchCommands.tries { try check(!results(offer.title).sections.isEmpty, "“\(offer.title)” finds something") }
    }

    private static func theDetailListsEachActionOnce() throws {
        for query in ["", "xcode", "uninstall", "quit", "tiny", "scan", "clean", "settings", "3001"] {
            for item in results(query).items {
                let actions = item.sideActions
                try check(actions.first == item.opens, "\(item.id): ↵'s own first")
                try check(actions.indices.allSatisfy { !actions[..<$0].contains(actions[$0]) }, "\(item.id): none twice: \(actions.map(\.title))")
                try check(actions.firstIndex(of: .forceQuit).map { $0 == 0 || $0 == actions.count - 1 } ?? true, "\(item.id): Force Quit last")
            }
        }
    }

    private static func theArrowsReachTheActions() throws {
        let app = try item("xcode", "group:\(SearchSampleData.groups.first { $0.name == "Xcode" }?.id ?? "")")
        var selection = SearchSelection()
        selection.enterActions(of: app)
        try check(selection.actionsOpen && selection.actionIndex == 1 && selection.action == app.sideActions[1], "→ starts on what ↵ does not already do")
        selection.moveAction(-1, of: app)
        try check(selection.actionIndex == 0 && selection.action == app.opens, "↑ reaches it")
        try check(!selection.escape() && !selection.actionsOpen, "← and Escape go back to the list")
        try check(selection.escape(), "Escape then closes Search")
    }

    /// The list and its actions change under the hand with every sample: Return is what was drawn, or nothing.
    private static func returnIsWhatWasDrawn() throws {
        let rows = results("xcode").items, app = rows[0]
        var selection = SearchSelection()
        selection.redrawn(rows, shown: nil)
        try check(selection.selected == app.id && selection.moved == nil, "the best match is held once it shows, and VoiceOver says a row only once the person moves")
        selection.redrawn(rows.reversed(), shown: app.id)
        try check(selection.answer(in: rows.reversed())?.item.id == app.id, "a new order keeps it")
        try check(selection.answer(in: Array(rows.dropFirst())) == nil && selection.answer(in: Array(rows.dropFirst()))?.item.id == rows[1].id,
                  "gone: the first Return does nothing, the next is what is drawn")
        try check(selection.moved == rows[1].id, "which VoiceOver says")

        selection = SearchSelection()
        selection.enterActions(of: app)
        while selection.action?.title != "Uninstall…" { selection.moveAction(1, of: app) }
        var updated = app
        updated.extra.removeAll { $0.title == "Update…" }
        selection.redrawn([updated], shown: app.id)
        try check(updated.sideActions[selection.actionIndex].title == "Uninstall…" && selection.answer(in: [updated])?.action.title == "Uninstall…", "an action that moved is still the one")
        updated.extra = []
        selection.redrawn([updated], shown: app.id)
        try check(!updated.sideActions.indices.contains(selection.actionIndex), "one that is gone lights no other")
        try check(selection.answer(in: [updated]) == nil && !selection.actionsOpen, "and Return does nothing but leave the actions")

        var sources = Sources()
        sources.smartClean.phase = .scanning
        let scanning = try item("smart clean", "command:smart-clean", sources), stop = SearchAction.run(.stopSmartClean, "Stop Scanning")
        sources.smartClean.phase = .never
        let stopped = try item("smart clean", "command:smart-clean", sources)
        selection = SearchSelection()
        selection.ran(stop, of: scanning)
        try check(stopped.opens == .run(.scanSmartClean, "Scan") && selection.answer(in: [stopped]) == nil, "a second Return after Stop starts no scan")
    }

    private static func theFieldMakesRoomOnTheBoard() throws {
        typealias Search = BoardLayout.Search
        for tabs in [true, false] {
            BoardTabsSwitch.override = tabs
            defer { BoardTabsSwitch.override = nil }
            let with = BoardLayout.defaultWindow(listed: BoardLayout.toolScreens)
            SearchCommandsSwitch.override = false
            defer { SearchCommandsSwitch.override = true }
            let without = BoardLayout.defaultWindow(listed: BoardLayout.toolScreens)
            try check(with.width == without.width && with.height - without.height == Search.top + Search.height + Search.gap - BoardLayout.boardPadding,
                      "tabs \(tabs): the window is taller by the field alone: \(without) to \(with)")
        }
        try check(Search.results(in: CGSize(width: 1000, height: 900)) == CGSize(width: Search.width, height: Search.results), "the results are as wide as the field")
        try check(Search.results(in: CGSize(width: 500, height: 500)) == CGSize(width: 452, height: 410), "they give way to a small window")
        let window = BoardLayout.defaultWindow(listed: BoardLayout.toolScreens)
        try check(Search.results(in: CGSize(width: window.width, height: window.height - BoardLayout.topBar)).height == Search.results, "whole in the window it opens with")
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)
        let grown = Search.frame(from: CGRect(x: 100, y: 200, width: 800, height: 700), needed: 760, in: screen)
        try check(grown == CGRect(x: 100, y: 140, width: 800, height: 760), "a kept window grows from its top edge: \(grown)")
        try check(Search.frame(from: grown, needed: 760, in: screen) == grown, "once")
        let tall = CGRect(x: 0, y: 0, width: 800, height: 900)
        try check(Search.frame(from: tall, needed: 760, in: screen) == tall, "a taller one stays")
        try check(screen.contains(Search.frame(from: CGRect(x: 0, y: 0, width: 800, height: 700), needed: 2000, in: screen)), "whole on its screen")
    }

    // MARK: What it does

    private static func aCommandOpensWhatItsButtonOpens() throws {
        func after(_ command: SearchCommand, _ verify: (AppState) throws -> Void) throws {
            let (state, cleanup) = make()
            defer { cleanup() }
            state.statsSearchOpen = true
            try check(state.run(command) && !state.statsSearchOpen, "\(command): Search closes")
            try verify(state)
        }
        try after(.reviewSmartClean) { try check($0.boardSheet?.kind == .review && !$0.clean.isBusy, "the Smart Clean sheet, with nothing started") }
        try after(.updateApps) { try check($0.boardSheet?.kind == .applications && $0.boardUpdateAsk == .all, "the update review") }
        try after(.updateApp(path: notion)) { try check($0.boardUpdateAsk == .app(path: notion), "one app's") }
        try after(.uninstall(path: notion, name: "Notion")) {
            try check($0.boardSheet?.kind == .applications && $0.boardUninstallAsk == BoardUninstallAsk(path: notion, name: "Notion"), "the uninstall review")
            $0.boardSheet = nil
            try check($0.boardUninstallAsk == nil, "an ask goes with its sheet")
        }
        try after(.editBoard) { try check($0.boardEditor.editing, "Edit Board") }
        try after(.settings(.clean)) { try check($0.settingsShowing && SettingsRoute.shared.section == .clean, "Settings at its section") }
        SettingsRoute.shared.section = nil
    }

    private static func whatNeedsAnAnswerAsksFirst() throws {
        let (state, cleanup) = make()
        defer { cleanup() }
        state.statsSearchOpen = true
        let before = state.settings.sharesUsage
        try check(!state.run(.turn(.sharesUsage)) && state.settings.sharesUsage != before && state.statsSearchOpen, "a switch turns and Search stays")
        state.settings.sharesUsage = before
        // An app that ended since it was listed has nothing to send a Quit to.
        let gone = try item("quit figma", "quit:group:\(SearchSampleData.groups.first { $0.name == "Figma" }?.id ?? "")")
        try check(state.searchTarget(of: gone.subject) == nil, "no target for an app that is gone")
        for action in results("xcode").items[0].sideActions + results("").items.flatMap(\.sideActions) {
            guard case .run(let command, let title) = action else { continue }
            let asks: Bool = switch command {
            case .emptyTrash, .uninstall, .updateApp, .updateApps: true
            default: false
            }
            if asks { try check(title.hasSuffix("…"), "\(title) says a question follows") }
        }
    }

    private static func searchStandsOnTheBoardAlone() throws {
        let (state, cleanup) = make()
        defer { cleanup() }
        BoardTabsSwitch.override = true
        defer { BoardTabsSwitch.override = nil }
        state.statsRegions = StatsPagesSwitch.built
        try check(state.searchFits, "the board alone has it")
        state.statsSearchOpen = true
        state.pick(.page(.monitor))
        try check(!state.statsSearchOpen && state.boardPage == .monitor, "a tab closes it")
        state.boardSheet = .agents
        try check(!state.searchFits, "not over a sheet")
        state.boardSheet = nil
        state.showSettings()
        try check(!state.searchFits, "nor on Settings")
        state.showBoard()
        state.boardEditor.begin()
        try check(!state.searchFits, "nor while the tiles are edited")
    }

    private static func offKeepsTheOldSearch() throws {
        let (state, cleanup) = make()
        defer { cleanup() }
        SearchCommandsSwitch.override = false
        defer { SearchCommandsSwitch.override = true }
        try check(!state.searchHasCommands && BoardLayout.Search.room(over: 20) == 0, "off: no field and no room for one")
        let old = SearchIndex.results(for: SearchIndex.items(SearchSampleData.sources()), query: "")
        try check(old.sections.allSatisfy { ![.suggested, .actions, .onThisMac, .processes, .busy].contains($0.group) }, "and no command in the old list")
    }

    private static func make() -> (AppState, () -> Void) {
        let name = "tinysift-search-commands-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        return (AppState(cleanEngine: FakeCleanEngine(), markerDirectory: directory, cleanDefaults: defaults), {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        })
    }
}
