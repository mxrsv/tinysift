import Foundation
import TinyEngine

// Search that acts (widget-board D340): the commands beside the places, what a person can type to reach them, and what the detail beside the
// list says. Pure logic: it reads values the app already holds and starts nothing. `AppState.run(_: SearchCommand)` runs a command, through
// the same sheet, review or confirmation its own button on the board opens.
//
// Public API
//   SearchCommand                 what a command does
//   SearchDetail / SearchFact     the head and the facts beside the list
//   SearchVerb                    a verb typed before an app's name, `uninstall spot`, or alone
//   SearchCommandSources          what the commands and the details are built from
//   SearchCommands.results(...)   the grouped answer to a query

/// A switch in Settings that Search turns where it stands. One that starts deleting for good, sends a sign-in token or asks macOS for something
/// stays in Settings, beside the words that say so.
enum SearchToggle: Equatable, Hashable, Sendable {
    case openAtLogin, sharesUsage
}

enum SearchCommand: Equatable, Sendable {
    /// The Smart Clean sheet, where a Clean starts.
    case reviewSmartClean
    /// The same sheet at one group, its items open.
    case reviewGroup(String)
    case scanSmartClean, stopSmartClean
    /// The sheet with this much free space as its goal, and the scan that fills it first (D371). Neither ticks nor cleans.
    case reviewForGoal(UInt64, more: UInt64? = nil), scanForGoal(UInt64, more: UInt64? = nil)
    /// The Trash tile's own press: its red confirmation first.
    case emptyTrash
    /// The Applications sheet's update review: every app, or one by its bundle path.
    case updateApps, updateApp(path: String)
    /// The Applications sheet's uninstall review.
    case uninstall(path: String, name: String)
    case scanEverything
    /// One tool's sheet, and its scan.
    case scan(AppState.Screen)
    case editBoard
    /// Settings at one section, or where it was left.
    case settings(SettingsSection?)
    case turn(SearchToggle)
    case turnLoginItem(String)
    /// Puts a word in the field: what an empty answer offers.
    case type(String)
}

struct SearchFact: Equatable, Sendable {
    let label: String
    let value: String
    /// Before the label, for a cleanup group.
    var symbol: String?
}

/// A bar of free space: shares of its width.
struct SearchMeter: Equatable, Sendable {
    let now: Double
    let gain: Double
    let goal: Double
    /// Under its two ends.
    let from: String
    let to: String
}

/// What the side beside the list says of the chosen result, over its actions.
struct SearchDetail: Equatable, Sendable {
    var title: String
    var status: String?
    var meter: SearchMeter?
    var facts: [SearchFact] = []
    var note: String?
}

/// A verb that takes an app: `uninstall spot`, or alone, which lists the apps it can take.
enum SearchVerb: CaseIterable, Sendable {
    case forceQuit, quit, uninstall, update, open

    private var words: [String] {
        switch self {
        case .forceQuit: ["force quit", "kill"]
        case .quit: ["quit", "close", "exit"]
        case .uninstall: ["uninstall", "remove", "delete"]
        case .update: ["update", "upgrade"]
        case .open: ["open", "show", "go to"]
        }
    }

    /// The verb `query` starts with and the words after it; nil when it starts with none. `quite` is no verb: the verb is a whole word.
    static func parse(_ query: String) -> (verb: SearchVerb, rest: String)? {
        let typed = SearchIndex.fold(query).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for verb in allCases {
            for word in verb.words {
                if typed == word { return (verb, "") }
                if typed.hasPrefix(word + " ") { return (verb, String(typed.dropFirst(word.count + 1))) }
            }
        }
        return nil
    }
}

/// What the app holds that a command or a detail names, read when Search draws. Nothing here starts a scan or a read.
struct SearchCommandSources: Equatable, Sendable {
    struct SmartClean: Equatable, Sendable {
        enum Phase: Equatable, Sendable { case never, scanning, cleaning, results }

        var phase = Phase.never
        /// What the last scan found, as the tile writes it; nil when there is nothing to clean.
        var found: String?
        /// Its groups, largest first.
        var groups: [SearchFact] = []
        /// `scanned 2 hours ago`.
        var age: String?
        /// The last scan failed; `found` is then the figure before it.
        var failed = false
        /// Scan was pressed while something else ran, and starts after it.
        var waiting = false
        /// This session's results, which the review can clean; a scan kept from before a relaunch only shows its figures.
        var cleanable = false
    }

    struct Trash: Equatable, Sendable {
        /// Nil when its items take no space.
        let size: String?
        let items: UInt64
    }

    /// An installed app, by its bundle path.
    struct App: Equatable, Sendable {
        let name: String
        let path: String
        /// Nil while it is still being read, or could not be.
        var bytes: UInt64?
        var lastUsed: String?
        /// Why it can never be uninstalled, in the Applications sheet's words.
        var blocked: String?
        /// Nil until the running apps are known.
        var running: Bool?
        /// The newer version.
        var update: String?
    }

    struct Browser: Equatable, Sendable {
        let name: String
        let size: String?
        let profiles: Int
        let extensions: Int
    }

    struct File: Equatable, Sendable {
        let name: String
        let path: String
        /// What moving it frees, as its own row writes it; nil when that is nothing, or could not be read.
        let size: String?
        /// `4.2 GB, shared with UTM`, for one that frees nothing.
        var onDisk: String?
        /// A device backup's glyph and its caption: it goes by its device's name, and its size is not said to be space to win.
        var backup: Backup?

        struct Backup: Equatable, Sendable {
            let symbol: String
            let caption: String
            let caution: String
        }
    }

    struct Login: Equatable, Sendable {
        let id: String
        let name: String
        let owner: String?
        /// Its label as macOS keeps it, which finds it too.
        var identifier: String?
        let on: Bool
        let running: Bool
        /// `At login`, `On a schedule`, as its own row says it.
        let starts: String
        /// Why TinySift cannot switch it, in its own row's words. Its state is then not known for sure either.
        var locked: String?
    }

    /// A tool with a scan of its own.
    struct Tool: Equatable, Sendable {
        let screen: AppState.Screen
        let title: String
        let scanning: Bool
    }

    /// A cleanup group on offer (`SearchWords.cleanup`); one the person turned off is left out.
    struct Cleanup: Equatable, Sendable {
        let id: String
        /// What the last scan found in it, as its own row writes it; nil when that is nothing, or is not known.
        var found: String?
    }

    /// What a goal in free space (`40 GB`) is answered from.
    struct Goal: Equatable, Sendable {
        /// Where else space is, each with what its last scan found.
        struct Place: Equatable, Sendable {
            let screen: AppState.Screen
            let title: String
            let found: String?
        }

        let free: UInt64
        let total: UInt64
        /// The results were dropped (a setting they depend on changed), so they say nothing until a new scan.
        var needsScan = false
        /// Core's answers so far.
        var readings: [SpaceGoal: SpaceGoalReading] = [:]
        var places: [Place] = []
    }

    /// Nil when no goal was typed, its switch is off, or the disk was not read.
    var goal: Goal?
    var smartClean = SmartClean()
    var cleanup: [Cleanup] = []
    /// Nil when it is empty, was not read, or is being emptied.
    var trash: Trash?
    var apps: [App] = []
    var browsers: [Browser] = []
    var files: [File] = []
    var logins: [Login] = []
    var tools: [Tool] = []
    var toggles: [SearchToggle: Bool] = [:]
    var scansEverything = false

    /// Every newer version the Applications sheet offers, each app with the version it goes to.
    var updates: [SearchFact] = []
    /// They are the least there are: a source has not answered yet.
    var updatesPartly = false
}

enum SearchCommands {
    /// What an empty field lists of the apps that run.
    static let busiest = 3
    /// The apps a verb alone lists.
    static let appsForVerb = 8
    /// The groups of a scan its detail names before the rest is counted.
    static let groupsShown = 4
    /// The processes of the best app a query lists.
    static let processesShown = 3

    // MARK: Results

    @MainActor static func results(_ search: SearchSources, _ sources: SearchCommandSources, query: String, keep: String? = nil) -> SearchResults {
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let places = placeItems(search, sources)
        guard !typed.isEmpty else { return unasked(places, sources, keep: keep) }
        let all = commandItems(sources) + places + cleanupItems(sources) + loginItems(sources) + fileItems(sources) + browserItems(sources)
        // Before the verbs: `delete 40 GB` names no app.
        if let goal = sources.goal, let goals = SpaceGoal.parse(typed) { return goalResults(goals, goal, sources, others: all, typed: typed) }
        guard let (verb, rest) = SearchVerb.parse(typed) else { return ranked(all, search: search, query: typed, keep: keep) }
        if verb == .open { return ranked(all, search: search, query: rest.isEmpty ? typed : rest, keep: keep) }
        let own = verbItems(verb, rest: rest, places: places, sources, keep: keep)
        guard !own.isEmpty else {
            // The verb takes nothing of that name: what does have it, Empty Trash for `delete trash`, or the app itself, which says why.
            let named = rest.isEmpty ? .init(sections: []) : ranked(all, search: search, query: rest, keep: keep)
            return named.sections.isEmpty ? ranked(all, search: search, query: typed, keep: keep) : named
        }
        // The words may be a name after all (`Update Assistant`), so what they find as typed stays under the verb's own answer.
        let others = ranked(all, search: search, query: typed, keep: keep).sections
        let taken = Set(own.map(\.id))
        return SearchResults(sections: [.init(group: .actions, items: own)] + others.compactMap { section in
            let items = section.items.filter { !taken.contains($0.id) }
            guard !items.isEmpty else { return nil }
            return .init(group: section.group == .actions ? .suggested : section.group, items: items)
        })
    }

    /// Rows an empty answer offers: each puts its word in the field.
    static let tries: [SearchItem] = [
        attempt("clean", "Free up space", .broom), attempt("uninstall", "Remove an app and its leftovers", .symbol("trash")),
        attempt("quit", "Close an app that uses too much", .symbol("power")), attempt("settings", "Change how TinySift works", .symbol("slider.horizontal.3")),
    ]

    private static func attempt(_ word: String, _ line: String, _ glyph: Glyph) -> SearchItem {
        SearchItem(id: "try:\(word)", group: .suggested, mark: .command(glyph), title: word, detail: line, landing: .page(.overview), destination: "",
                   opening: .run(.type(word), "Search “\(word)”"))
    }

    /// The best match's group first, but what else the Mac holds of a name (`onThisMac`, `processes`) never stands above the app itself.
    @MainActor private static func ranked(_ items: [SearchItem], search: SearchSources, query: String, keep: String?) -> SearchResults {
        SearchIndex.results(for: items + processItems(search, query: query, keep: keep), query: query, keep: keep) { group, best in
            switch group {
            case .onThisMac, .processes: 0
            default: best
            }
        }
    }

    @MainActor private static func unasked(_ places: [SearchItem], _ sources: SearchCommandSources, keep: String?) -> SearchResults {
        let commands = [smartCleanItem(sources.smartClean), trashItem(sources), updatesItem(sources), everythingItem(sources)].compactMap { $0 }
            .map { item in
                var item = item
                item.group = .suggested
                return item
            }
        let busy = SearchIndex.cut(places.filter { $0.group == .apps && $0.isApp }, to: busiest, keep: keep).map { item in
            var item = item
            item.group = .busy
            return item
        }
        return SearchResults(sections: [.init(group: .suggested, items: commands), .init(group: .busy, items: busy)].filter { !$0.items.isEmpty })
    }

    // MARK: A verb and an app

    @MainActor private static func verbItems(_ verb: SearchVerb, rest: String, places: [SearchItem], _ sources: SearchCommandSources, keep: String?) -> [SearchItem] {
        let candidates: [SearchItem] = switch verb {
        case .quit, .forceQuit: places.filter { $0.group == .apps && $0.isApp && $0.canQuit }.map { quitItem($0, force: verb == .forceQuit) }
        // The largest first: a listing with no size yet stands last.
        case .uninstall: sources.apps.filter { $0.blocked == nil }.sorted { ($0.bytes ?? 0) > ($1.bytes ?? 0) }.map { uninstallItem($0, places: places) }
        case .update: sources.apps.filter { $0.update != nil }.map(updateItem)
        case .open: []
        }
        guard !rest.isEmpty else { return SearchIndex.cut(candidates, to: appsForVerb, keep: keep) }
        // By the app's name alone: the row's own title starts with the verb.
        func matched(typos: Bool) -> [SearchItem] {
            let found = candidates.enumerated().map { (index: $0.offset, item: $0.element, score: $0.element.names.map { SearchIndex.score($0, query: rest, typos: typos) }.max() ?? 0) }
                .filter { $0.score > 0 }.sorted { ($1.score, $0.index) < ($0.score, $1.index) }.map(\.item)
            return SearchIndex.cut(found, to: SearchIndex.itemsPerGroup, keep: keep)
        }
        let exact = matched(typos: false)
        guard exact.isEmpty else { return exact }
        // `quit word` with Word closed must not offer WorkFlowy: a typo is forgiven only when no app this Mac has goes by what was typed.
        let known = sources.apps.map(\.name) + places.filter { $0.group == .apps || $0.group == .installed }.flatMap(\.names)
        return known.contains { SearchIndex.score($0, query: rest) > 0 } ? [] : matched(typos: true)
    }

    private static func quitItem(_ app: SearchItem, force: Bool) -> SearchItem {
        var item = app
        item.id = (force ? "force-quit:" : "quit:") + app.id
        item.group = .actions
        item.title = "\(force ? "Force Quit" : "Quit") \(app.title)…"
        item.detail = app.about?.facts.first { $0.label == memoryLabel }.map { "\($0.value) of memory" } ?? app.detail
        item.opening = force ? .forceQuit : .quit
        item.subjectName = app.title
        return item
    }

    private static func uninstallItem(_ app: SearchCommandSources.App, places: [SearchItem]) -> SearchItem {
        let size = app.bytes.map(ResourceFormat.fileBytes)
        var item = SearchItem(
            id: "uninstall:\(app.path)", group: .actions, mark: .app(bundlePath: app.path), title: "Uninstall \(app.name)…", names: [app.name],
            detail: "And what it leaves behind", value: size, landing: .installed(path: app.path), destination: AppState.Screen.apps.title,
            opening: .run(.uninstall(path: app.path, name: app.name), "Review and Uninstall…"), revealPath: app.path)
        item.subjectName = app.name
        item.about = SearchDetail(title: "Uninstall \(app.name)", status: openNow(app), facts: appFacts(app),
                                  note: (app.running == true ? "\(app.name) is open. TinySift asks it to quit first. " : "") + "You see every file before anything moves to the Trash.")
        // An app that runs is quit from its own row, by what it is now.
        if let running = places.first(where: { $0.group == .apps && $0.revealPath == app.path }), running.canQuit {
            item.subject = running.subject
            item.canQuit = true
        }
        return item
    }

    /// Nil while the running apps are not known.
    private static func openNow(_ app: SearchCommandSources.App) -> String? { app.running.map { $0 ? "Open now" : "Not running" } }

    private static func updateItem(_ app: SearchCommandSources.App) -> SearchItem {
        var item = SearchItem(
            id: "update:\(app.path)", group: .actions, mark: .app(bundlePath: app.path), title: "Update \(app.name)…", names: [app.name],
            detail: openNow(app), value: app.update, landing: .installed(path: app.path), destination: AppState.Screen.apps.title,
            opening: .run(.updateApp(path: app.path), "Review Update…"), revealPath: app.path)
        item.subjectName = app.name
        item.about = SearchDetail(title: "Update \(app.name)", status: openNow(app), facts: appFacts(app))
        return item
    }

    // MARK: Commands

    @MainActor static func commandItems(_ sources: SearchCommandSources) -> [SearchItem] {
        [smartCleanItem(sources.smartClean), scanItem(sources.smartClean), trashItem(sources), updatesItem(sources), everythingItem(sources)].compactMap { $0 }
            + sources.tools.map(toolItem)
            + [SearchItem(id: "command:edit-board", group: .actions, mark: .command(.symbol("square.grid.2x2")), title: "Edit Board", names: ["Edit Board"],
                          words: ["hide tiles", "move tiles", "customize", "arrange"], detail: "Move, hide and show tiles", landing: .page(.overview),
                          destination: "", opening: .run(.editBoard, "Edit Board")),
               SearchItem(id: "command:settings", group: .actions, mark: .command(.symbol("slider.horizontal.3")), title: "Open Settings",
                          names: ["Settings", "Open Settings"], words: ["preferences", "options"], detail: "Change how TinySift works",
                          landing: .page(.overview), destination: "", opening: .run(.settings(nil), "Open Settings"))]
    }

    private static func smartCleanItem(_ clean: SearchCommandSources.SmartClean) -> SearchItem {
        var item = SearchItem(id: "command:smart-clean", group: .actions, mark: .command(.broom), title: "Smart Clean…", names: ["Clean with Smart Clean"],
                              words: ["clean", "clean up", "cleanup", "free up space", "free space", "junk"], landing: .page(.smartClean), destination: "Smart Clean",
                              opening: .run(.reviewSmartClean, "Open Smart Clean"))
        let age = clean.age.map { $0.prefix(1).uppercased() + $0.dropFirst() }
        item.about = SearchDetail(title: "Smart Clean", status: age)
        switch clean.phase {
        case .never:
            item.title = "Scan this Mac"
            item.names.append("Scan this Mac")
            item.detail = "Looks for space, removes nothing"
            item.opening = .run(.scanSmartClean, "Scan")
            item.about?.status = "Not scanned yet"
            item.about?.note = "A scan only reads. You choose what to clean."
            if clean.failed { item.about?.status = scanFailed }
        case .scanning:
            item.title = "Smart Clean is scanning"
            item.detail = "A scan only reads"
            item.extra = [.run(.stopSmartClean, "Stop Scanning")]
            item.about?.status = "Scanning now"
        case .cleaning:
            item.title = "Smart Clean is cleaning"
            item.about?.status = "Cleaning now"
        case .results:
            guard clean.cleanable, !clean.failed else {
                // Its sheet has nothing to tick: the figures are from before, so the way on is a new scan.
                item.title = "Smart Clean"
                item.detail = clean.failed ? scanFailed : age
                item.value = clean.found
                item.opening = .run(.scanSmartClean, "Scan Again")
                item.extra = [.run(.reviewSmartClean, "Open Smart Clean")]
                item.about?.status = clean.failed ? scanFailed : age
                item.about?.facts = facts(clean)
                item.about?.note = clean.found == nil ? nil : "These are the figures of the last scan that finished. Scan again to clean."
                break
            }
            item.extra = [.run(.scanSmartClean, "Scan Again")]
            guard clean.found != nil else {
                item.title = "Smart Clean"
                item.detail = "Nothing to clean"
                break
            }
            item.detail = age
            item.value = clean.found
            item.opening = .run(.reviewSmartClean, "Review and Clean…")
            item.about?.facts = facts(clean)
            item.about?.note = "You see the full list before anything is cleaned."
        }
        if clean.waiting, clean.phase == .never || clean.phase == .results {
            item.detail = "Scan starts after what is running"
            item.about?.status = item.detail
            item.extra.removeAll { $0 == .run(.scanSmartClean, "Scan Again") }
            if case .run(.scanSmartClean, _) = item.opens {
                item.extra.removeAll { $0 == .run(.reviewSmartClean, "Open Smart Clean") }
                item.opening = .run(.reviewSmartClean, "Open Smart Clean")
            }
        }
        item.extra.append(.run(.settings(.clean), "Scan Automatically"))
        return item
    }

    private static let scanFailed = "Scan failed"

    private static func facts(_ clean: SearchCommandSources.SmartClean) -> [SearchFact] {
        let left = clean.groups.count - groupsShown
        return Array(clean.groups.prefix(groupsShown)) + (left > 0 ? [SearchFact(label: left == 1 ? "1 more group" : "\(left) more groups", value: "")] : [])
            + (clean.found.map { [SearchFact(label: "Total", value: $0)] } ?? [])
    }

    /// Listed beside the review once there is one to open; before that the first row is the scan itself.
    private static func scanItem(_ clean: SearchCommandSources.SmartClean) -> SearchItem? {
        guard clean.phase == .results, clean.cleanable, !clean.failed, !clean.waiting else { return nil }
        return SearchItem(id: "command:scan-smart-clean", group: .actions, mark: .command(.broom), title: "Scan Smart Clean Again",
                          names: ["Scan Smart Clean Again"], words: ["scan", "rescan"], detail: clean.age.map { $0.prefix(1).uppercased() + $0.dropFirst() },
                          landing: .page(.smartClean), destination: "Smart Clean", opening: .run(.scanSmartClean, "Scan Again"))
    }

    static func trashItem(_ sources: SearchCommandSources) -> SearchItem? {
        guard let trash = sources.trash else { return nil }
        let count = trash.items == 1 ? "1 item" : "\(ResourceFormat.count(Int(clamping: trash.items))) items"
        var item = SearchItem(id: "command:empty-trash", group: .actions, mark: .command(.symbol("trash")), title: "Empty Trash…", names: ["Empty Trash"],
                              words: ["trash", "bin", "empty bin"], detail: count, value: trash.size, landing: .page(.overview), destination: "",
                              opening: .run(.emptyTrash, "Empty Trash…"))
        item.about = SearchDetail(title: "Trash", status: count, facts: (trash.size.map { [SearchFact(label: "Size", value: $0)] } ?? []) + [SearchFact(label: "Items", value: ResourceFormat.count(Int(clamping: trash.items)))],
                                  note: "TinySift asks before it empties the Trash. What is in it is then gone for good.")
        return item
    }

    private static func updatesItem(_ sources: SearchCommandSources) -> SearchItem? {
        let updates = sources.updates
        guard let first = updates.first else { return nil }
        let line = switch updates.count {
        case 1: first.label
        case 2: "\(first.label) and \(updates[1].label)"
        default: "\(first.label), \(updates[1].label) and \(updates.count - 2) more"
        }
        var item = SearchItem(id: "command:update-apps", group: .actions, mark: .command(.symbol("arrow.down.circle")), title: "Update apps…", names: ["Update apps"],
                              words: ["updates", "upgrade", "outdated", "homebrew"], detail: line, value: ResourceFormat.count(updates.count) + (sources.updatesPartly ? CleanSizeMark.trailMark : ""), landing: .page(.apps),
                              destination: AppState.Screen.apps.title, opening: .run(.updateApps, "Review Updates…"),
                              extra: [.openPage(AppState.Screen.apps.title)])
        let left = updates.count - groupsShown
        item.about = SearchDetail(title: "App updates", status: (sources.updatesPartly ? "At least " : "") + (updates.count == 1 ? "1 app" : "\(updates.count) apps"),
                                  facts: updates.prefix(groupsShown)
                                      + (left > 0 ? [SearchFact(label: "\(left) more", value: "")] : []),
                                  note: "You pick which apps to update first.")
        return item
    }

    private static func everythingItem(_ sources: SearchCommandSources) -> SearchItem {
        SearchItem(id: "command:scan-everything", group: .actions, mark: .command(.symbol("viewfinder")), title: "Scan Everything", names: ["Scan Everything"],
                   words: ["scan", "scan all", "full scan"], detail: sources.scansEverything ? "Scanning now" : "Every tool in turn, removes nothing",
                   landing: .page(.overview), destination: "", opening: .run(.scanEverything, sources.scansEverything ? "Show Progress" : "Scan Everything"))
    }

    private static func toolItem(_ tool: SearchCommandSources.Tool) -> SearchItem {
        SearchItem(id: "command:scan-\(tool.screen.rawValue)", group: .actions, mark: .command(tool.screen.glyph), title: "Scan \(tool.title)",
                   names: ["Scan \(tool.title)"], detail: tool.scanning ? "Scanning now" : SearchWords.page(tool.screen)?.line, landing: .page(tool.screen),
                   destination: tool.title, opening: tool.scanning ? .openPage(tool.title) : .run(.scan(tool.screen), "Scan"),
                   extra: tool.scanning ? [] : [.openPage(tool.title)])
    }

    // MARK: Places, with what is known of them

    static let memoryLabel = "Memory"

    /// The apps as their rows count them: without what a listed agent session runs.
    @MainActor private static func listed(_ search: SearchSources) -> [AppGroup] {
        ResourceTable.withoutSessions(search.groups, sessions: search.sessionsLocked ? [] : search.sessions)
    }

    /// Search's own items, each with its detail and the actions it gains.
    @MainActor static func placeItems(_ search: SearchSources, _ sources: SearchCommandSources) -> [SearchItem] {
        let apps = Dictionary(sources.apps.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let groups = Dictionary(listed(search).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let sessions = Dictionary(search.sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return SearchIndex.items(search).map { found in
            var item = found
            switch (found.group, found.subject) {
            case (.apps, .group(let id)):
                guard let group = groups[id] else { break }
                let app = group.bundlePath.flatMap { apps[$0] }
                let cpu = AgentsFormat.cpuText(group), memory = AgentsFormat.memoryText(group)
                item.value = cpu.map { "\($0) CPU" }
                item.detail = app?.update == nil ? memory.map { "\($0) of memory" } ?? found.detail : "Running · update ready"
                item.about = SearchDetail(title: found.title, status: found.detail.map { "Running · \($0)" } ?? "Running",
                                          facts: usage(cpu, memory) + (app.map(appFacts) ?? []), note: app?.blocked)
                item.extra = app.map(appActions) ?? []
            case (.sessions, .session(let id)):
                guard let session = sessions[id] else { break }
                item.about = SearchDetail(title: found.title, status: found.detail, facts: usage(AgentsFormat.cpuText(session.usage), AgentsFormat.memoryText(session.usage))
                    + [SearchFact(label: "Processes", value: ResourceFormat.count(session.members.count))])
            case (.installed, _):
                guard let path = found.revealPath, let app = apps[path] else { break }
                if app.update != nil { item.detail = "Not running · update ready" }
                item.value = app.bytes.map(ResourceFormat.fileBytes)
                if app.update == nil { item.detail = "Not running" }
                item.about = SearchDetail(title: app.name, status: "Not running", facts: appFacts(app), note: app.blocked)
                item.extra = appActions(app)
            case (.settings, _):
                guard let toggle = toggle(of: found), let on = sources.toggles[toggle] else { break }
                item.isOn = on
                item.opening = .run(.turn(toggle), on ? "Turn Off" : "Turn On")
                item.extra = [.openSettings]
                item.about = SearchDetail(title: found.title, status: found.detail, facts: [SearchFact(label: "Now", value: on ? "On" : "Off")],
                                          note: toggle == .sharesUsage ? UsageSharingCopy.settingNote : nil)
            default: break
            }
            return item
        }
    }

    private static func toggle(of setting: SearchItem) -> SearchToggle? {
        switch setting.title {
        case SearchWords.openAtLogin: .openAtLogin
        case UsageSharingCopy.settingTitle: .sharesUsage
        default: nil
        }
    }

    private static func usage(_ cpu: String?, _ memory: String?) -> [SearchFact] {
        [cpu.map { SearchFact(label: "CPU", value: $0) }, memory.map { SearchFact(label: memoryLabel, value: $0) }].compactMap { $0 }
    }

    private static func appFacts(_ app: SearchCommandSources.App) -> [SearchFact] {
        [app.bytes.map { SearchFact(label: "App size", value: ResourceFormat.fileBytes($0)) }, app.lastUsed.map { SearchFact(label: "Last used", value: $0) },
         app.update.map { SearchFact(label: "Update", value: $0) }].compactMap { $0 }
    }

    private static func appActions(_ app: SearchCommandSources.App) -> [SearchAction] {
        (app.update == nil ? [] : [.run(.updateApp(path: app.path), "Update…")])
            + (app.blocked == nil ? [.run(.uninstall(path: app.path, name: app.name), "Uninstall…")] : [])
    }

    /// The other processes of the app a query names best, by CPU: a browser's helpers, which its row counts together.
    @MainActor private static func processItems(_ search: SearchSources, query: String, keep: String?) -> [SearchItem] {
        let best = listed(search).filter { $0.isApplication && $0.members.count > 1 }
            .map { (group: $0, score: SearchIndex.score($0.name, query: query)) }.filter { $0.score > 1 }
            .max { ($0.score, $0.group.cpuPercent ?? 0) < ($1.score, $1.group.cpuPercent ?? 0) }
        guard let group = best?.group, let main = SearchIndex.mainProcess(of: group) else { return [] }
        let items = group.members.filter { $0.identity != main.identity }
            .sorted { (($0.cpuPercent ?? 0), $1.pid) > (($1.cpuPercent ?? 0), $0.pid) }.map { process in
                let cpu = AgentsFormat.cpu(process).map { ResourceFormat.percent($0) }
                return SearchItem(
                    id: "process:\(process.pid):\(process.startTime)", group: .processes, mark: .process, title: process.name, names: [process.name],
                    detail: "PID \(process.pid)", value: cpu, pids: [process.pid], owner: group.name, landing: .item(.cpu, .group(group.id, process: process.identity)),
                    destination: AppState.Screen.cpu.title, subject: .process(process.identity), pid: process.pid, revealPath: process.executablePath,
                    canQuit: process.refusal == nil,
                    about: SearchDetail(title: process.name, status: "Part of \(group.name)", facts: usage(cpu, process.memoryBytes.map { ResourceFormat.bytes(Double($0)) })
                        + [SearchFact(label: "PID", value: String(process.pid))]))
            }
        return SearchIndex.cut(items, to: processesShown, keep: keep)
    }

    // MARK: Cleanup groups

    /// What Xcode leaves, each opened where it is cleaned (D370).
    private static func cleanupItems(_ sources: SearchCommandSources) -> [SearchItem] {
        let held = Dictionary(sources.cleanup.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return SearchWords.cleanup.compactMap { told in held[told.id].map { cleanupItem(told, found: $0.found, sources.smartClean) } }
    }

    private static func cleanupItem(_ told: SearchWords.Cleanup, found: String?, _ clean: SearchCommandSources.SmartClean) -> SearchItem {
        let inProjects = told.id == SearchWords.derivedData
        let screen = inProjects ? AppState.Screen.projects : .smartClean
        var item = SearchItem(id: "cleanup:\(told.id)", group: .cleanup, mark: .command(.symbol(SmartCleanGroupSymbol.of(inProjects ? "xc" : told.id))),
                              title: told.name, names: [told.name], words: told.words, detail: told.line, value: found, landing: .page(screen),
                              destination: screen.title, opening: inProjects ? .openPage(screen.title) : .run(.reviewGroup(told.id), "Show in \(screen.title)"))
        item.about = SearchDetail(title: told.name, status: told.line, facts: found.map { [SearchFact(label: "Found", value: $0)] } ?? [])
        guard !inProjects else { return item }
        switch clean.phase {
        case .scanning: item.about?.note = "Smart Clean is scanning now."
        case .cleaning: item.about?.note = "Smart Clean is cleaning now."
        case .results where clean.cleanable && !clean.failed:
            // Never "clean": an open app, or a folder macOS kept from the scan, looks the same from here.
            item.about?.note = found == nil ? "Nothing to tick here now." : "You see the full list before anything is cleaned."
        case .never, .results:
            // The sheet has nothing to tick before a scan of this session.
            if clean.waiting { break }
            let first = clean.phase == .never && !clean.failed
            item.about?.note = first ? "Not scanned yet. A scan only reads." : clean.failed ? "\(scanFailed). Scan again to clean." : "Scan again to clean."
            item.extra = [.run(.scanSmartClean, first ? "Scan" : "Scan Again")]
        }
        return item
    }

    // MARK: What the last scans hold

    private static func loginItems(_ sources: SearchCommandSources) -> [SearchItem] {
        sources.logins.map { login in
            let title = AppState.Screen.loginItems.title
            return SearchItem(
                id: "login:\(login.id)", group: .onThisMac, mark: .command(.symbol("power")), title: login.name, names: [login.name, login.owner, login.identifier].compactMap { $0 },
                detail: title, landing: .page(.loginItems), destination: title,
                opening: login.locked != nil ? .openPage(title) : .run(.turnLoginItem(login.id), login.on ? "Turn Off" : "Turn On"),
                about: SearchDetail(title: login.name, status: login.owner.map { "From \($0)" },
                                    facts: (login.locked == nil ? [SearchFact(label: "Starts", value: login.starts)] : [])
                                        + [SearchFact(label: "Running", value: login.running ? "Yes" : "No")],
                                    note: login.locked),
                extra: login.locked == nil ? [.openPage(title)] : [], isOn: login.locked == nil ? login.on : nil)
        }
    }

    private static func fileItems(_ sources: SearchCommandSources) -> [SearchItem] {
        sources.files.map { file in
            let title = AppState.Screen.largeFiles.title, folder = URL(fileURLWithPath: file.path).deletingLastPathComponent().lastPathComponent
            let onDisk = URL(fileURLWithPath: file.path).lastPathComponent
            if let backup = file.backup {
                return SearchItem(
                    id: "file:\(file.path)", group: .onThisMac, mark: .command(.symbol(backup.symbol)), title: file.name, names: [file.name, onDisk],
                    detail: "\(title) · \(backup.caption)", value: file.size, landing: .page(.largeFiles), destination: title, opening: .openPage(title),
                    revealPath: file.path, about: SearchDetail(title: file.name, status: backup.caption,
                                                               facts: file.size.map { [SearchFact(label: "Size", value: $0)] } ?? [], note: backup.caution))
            }
            let name = onDisk
            let facts = file.size.map { [SearchFact(label: "Frees", value: $0)] } ?? file.onDisk.map { [SearchFact(label: "Frees", value: "Nothing"), SearchFact(label: "On disk", value: $0)] } ?? []
            return SearchItem(
                id: "file:\(file.path)", group: .onThisMac, mark: .command(.symbol("doc")), title: name, names: [name, file.name], detail: "\(title) · \(folder)", value: file.size,
                landing: .page(.largeFiles), destination: title, opening: .openPage(title), revealPath: file.path,
                about: SearchDetail(title: name, status: folder, facts: facts, note: "From the last \(title) scan."))
        }
    }

    private static func browserItems(_ sources: SearchCommandSources) -> [SearchItem] {
        sources.browsers.map { browser in
            let title = AppState.Screen.browsers.title
            let held = [browser.profiles == 1 ? "1 profile" : "\(browser.profiles) profiles", browser.extensions == 1 ? "1 extension" : "\(browser.extensions) extensions"]
            return SearchItem(
                id: "browser:\(browser.name)", group: .onThisMac, mark: .command(AppState.Screen.browsers.glyph), title: "\(browser.name) in \(title)", names: [browser.name],
                detail: held.joined(separator: ", "), value: browser.size, landing: .page(.browsers), destination: title, opening: .openPage(title),
                about: SearchDetail(title: browser.name, status: "What it keeps on this Mac",
                                    facts: (browser.size.map { [SearchFact(label: "Cache", value: $0)] } ?? [])
                                        + [SearchFact(label: "Profiles", value: String(browser.profiles)), SearchFact(label: "Extensions", value: String(browser.extensions))],
                                    note: "From the last \(title) scan."))
        }
    }
}
