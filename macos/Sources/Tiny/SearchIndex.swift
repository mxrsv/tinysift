import Foundation
import TinyEngine

/// What the search modal finds, ranks and groups (SR2, mock `search.html`): agent sessions, apps and processes, ports and pages.
/// Pure: the modal hands it what the app already holds and draws what comes back. Nothing here reads the Mac.
enum SearchGroup: Int, CaseIterable, Sendable {
    /// Declaration order is the tie order of two groups with an equally good match.
    case sessions, apps, ports, pages

    var title: String {
        switch self {
        case .sessions: "Agent sessions"
        case .apps: "Apps & processes"
        case .ports: "Ports"
        case .pages: "Pages"
        }
    }
}

/// Where ↵ goes (SR3, SR4): a page, or a page with one item's popover.
enum SearchLanding: Equatable, Sendable {
    /// A page, or a port, which lands on Network's list with nothing opened (Network is out of scope, SP13).
    case page(AppState.Screen)
    case item(AppState.Screen, StatsOpenRequest.Item)

    var screen: AppState.Screen {
        switch self {
        case .page(let screen), .item(let screen, _): screen
        }
    }
}

/// The mark in front of a result.
enum SearchMark: Equatable, Sendable {
    case tool(AgentTool), process, port, page(AppState.Screen)
    /// An application: its own icon, from its bundle.
    case app(bundlePath: String)
}

/// What ⌘K lists for a result (SR5). Quit and Force Quit only ask: `ConfirmDialog` shows first (PO5).
enum SearchAction: Equatable, Sendable {
    /// `Open in <page>`, named by the page it opens.
    case open(String)
    case quit, forceQuit, copyPID, revealInFinder, openRepo

    var title: String {
        switch self {
        case .open(let page): "Open in \(page)"
        case .quit: "Quit…"
        case .forceQuit: "Force Quit…"
        case .copyPID: "Copy PID"
        case .revealInFinder: "Reveal in Finder"
        case .openRepo: "Open repo"
        }
    }

    var isDestructive: Bool { self == .forceQuit }
}

/// What an action acts on, by identity: it is looked up again when the action runs, so an app or session that ended, or a PID
/// the system gave to another process, never receives it (PO5).
enum SearchSubject: Equatable, Sendable {
    case group(String), session(String), process(ProcessIdentity)
    /// A port or a page: nothing to quit.
    case none
}

struct SearchItem: Identifiable, Equatable, Sendable {
    let id: String
    let group: SearchGroup
    let mark: SearchMark
    let title: String
    /// Matched against the query, each at its full strength: the title's own words and any alternate (a session's folder).
    var names: [String] = []
    /// `PID 59953`, or the owner of a port.
    var detail: String?
    /// The reading at the row's end: CPU now.
    var value: String?
    /// Every PID that digits in the query may match (an app's helpers count).
    var pids: [UInt32] = []
    /// The session or app a port or a session's process belongs to: matching it lists the item below real hits.
    var owner: String?
    let landing: SearchLanding
    /// The page's name for `Open in <page>`.
    let destination: String
    var subject = SearchSubject.none
    /// The PID Copy PID copies.
    var pid: UInt32?
    var revealPath: String?
    var repoPath: String?
    /// Core does not refuse the bound process: Quit and Force Quit are listed only then (PO2). `AppQuit` and core decide again when
    /// the action runs.
    var canQuit = false

    /// What ⌘K lists, `Open in` first.
    var actions: [SearchAction] {
        var list: [SearchAction] = [.open(destination)]
        if canQuit { list += [.quit, .forceQuit] }
        if pid != nil { list.append(.copyPID) }
        if revealPath != nil { list.append(.revealInFinder) }
        if repoPath != nil { list.append(.openRepo) }
        return list
    }
}

/// The ranked, grouped answer to a query: groups with the best match first, at most four items each.
struct SearchResults: Equatable, Sendable {
    struct Section: Equatable, Sendable {
        let group: SearchGroup
        let items: [SearchItem]
    }

    let sections: [Section]
    /// Every item in the order it is drawn, which is the order ↑↓ moves through.
    var items: [SearchItem] { sections.flatMap(\.items) }
}

/// What the index is built from: the app's own state at the moment the modal draws.
struct SearchSources {
    /// Apps and lone processes as the pages list them.
    var groups: [AppGroup] = []
    var sessions: [AgentSession] = []
    var ports: [PortRow] = []
    /// The pages, in sidebar order, with the name the sidebar gives them.
    var pages: [(screen: AppState.Screen, title: String)] = []
    /// When true, omits agent sessions and the processes they started.
    var sessionsLocked = false
}

enum SearchIndex {
    static let itemsPerGroup = 4

    // MARK: Building

    @MainActor static func items(_ sources: SearchSources) -> [SearchItem] {
        let sessions = sources.sessionsLocked ? [] : sources.sessions
        let listed = ResourceTable.withoutSessions(sources.groups, sessions: sessions)
        return sessionItems(sessions) + appItems(listed) + sessionProcessItems(sessions) + portItems(sources.ports, sessions: sessions)
            + sources.pages.map(pageItem)
    }

    private static func sessionItems(_ sessions: [AgentSession]) -> [SearchItem] {
        sessions.map { session in
            let root = session.rootProcess
            return SearchItem(
                id: "session:\(session.id)", group: .sessions, mark: .tool(session.tool), title: session.label,
                names: [session.label, session.folder].compactMap { $0 }, detail: "PID \(session.root.pid)",
                value: AgentsFormat.cpuText(session.usage), pids: [session.root.pid],
                landing: .item(.agents, .session(session.id, directory: session.directory)), destination: AppState.Screen.agents.title,
                subject: .session(session.id), pid: session.root.pid, revealPath: root?.executablePath, repoPath: session.directory,
                canQuit: root.map { $0.refusal == nil } ?? false)
        }
    }

    @MainActor private static func appItems(_ groups: [AppGroup]) -> [SearchItem] {
        AppState.sortedGroups(groups, sort: .cpu).map { group in
            let main = mainProcess(of: group)
            return SearchItem(
                id: "group:\(group.id)", group: .apps, mark: group.bundlePath.map { .app(bundlePath: $0) } ?? .process, title: group.name, names: [group.name],
                detail: main.map { "PID \($0.pid)" }, value: AgentsFormat.cpuText(group), pids: group.members.map(\.pid),
                landing: .item(.cpu, .group(group.id, process: main?.identity)), destination: AppState.Screen.cpu.title,
                subject: .group(group.id), pid: main?.pid, revealPath: group.bundlePath ?? main?.executablePath,
                canQuit: main.map { $0.refusal == nil } ?? false)
        }
    }

    /// What a session started, except its root: the CPU page folds it into `Agents · N`, so choosing it lands on its session (SR4).
    private static func sessionProcessItems(_ sessions: [AgentSession]) -> [SearchItem] {
        sessions.flatMap { session in
            session.members.filter { $0.identity != session.root }.map { process in
                SearchItem(
                    id: "process:\(process.pid):\(process.startTime)", group: .apps, mark: .process, title: collapsed(process.name),
                    names: [process.name], detail: "PID \(process.pid)", value: AgentsFormat.cpu(process).map { ResourceFormat.percent($0) },
                    pids: [process.pid], owner: session.label,
                    landing: .item(.agents, .session(session.id, directory: session.directory)),
                    destination: AppState.Screen.agents.title, subject: .process(process.identity), pid: process.pid,
                    revealPath: process.executablePath, canQuit: process.refusal == nil)
            }
        }
    }

    private static func portItems(_ ports: [PortRow], sessions: [AgentSession]) -> [SearchItem] {
        let owners = Dictionary(
            sessions.flatMap { session in session.members.map { ($0.pid, session.label) } }, uniquingKeysWith: { first, _ in first })
        return ports.sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }.map { row in
            let owner = owners[row.pid] ?? row.ownerName
            return SearchItem(
                id: "port:\(row.id)", group: .ports, mark: .port, title: "Port \(row.port)", names: [String(row.port)], detail: owner,
                owner: owner, landing: .page(.network), destination: AppState.Screen.network.title)
        }
    }

    private static func pageItem(_ page: (screen: AppState.Screen, title: String)) -> SearchItem {
        SearchItem(
            id: "page:\(page.screen.rawValue)", group: .pages, mark: .page(page.screen), title: page.title, names: [page.title],
            landing: .page(page.screen), destination: page.title)
    }

    /// The process a row's PID describes: the group's oldest, which started the others.
    private static func mainProcess(of group: AppGroup) -> FfiProcessInfo? {
        group.members.min { ($0.startTime, $0.pid) < ($1.startTime, $1.pid) }
    }

    /// A process name written with a double space, as `node  (mcp: playwright)`, reads with one.
    private static func collapsed(_ name: String) -> String {
        name.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }

    // MARK: Ranking

    /// Exact 4, prefix 3, the start of a word 2, anywhere 1, none 0. Case and accents never matter.
    static func score(_ text: String, query: String) -> Int {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if text.compare(query, options: options) == .orderedSame { return 4 }
        if text.range(of: query, options: options.union(.anchored)) != nil { return 3 }
        if text.split(whereSeparator: { $0.isWhitespace || wordSeparators.contains($0) }).contains(where: {
            $0.range(of: query, options: options.union(.anchored)) != nil
        }) {
            return 2
        }
        return text.range(of: query, options: options) == nil ? 0 : 1
    }

    private static let wordSeparators: Set<Character> = ["-", "_", ".", "(", ")"]
    /// Matching an owner lists a session's ports and processes, always below a real hit.
    private static let ownerScore = 1

    static func rank(_ item: SearchItem, query: String) -> Int {
        guard !query.isEmpty else { return 1 }
        var best = item.names.map { score($0, query: query) }.max() ?? 0
        if query.allSatisfy(\.isNumber) {
            let digits = item.pids.map(String.init)
            if digits.contains(where: { $0.hasPrefix(query) }) {
                best = max(best, 3)
            } else if digits.contains(where: { $0.contains(query) }) {
                best = max(best, 1)
            }
        }
        if let owner = item.owner { best = max(best, min(score(owner, query: query), ownerScore)) }
        return best
    }

    /// Groups with the best match first (equal matches keep the declared order), each with its four best items (equal matches keep the
    /// index's order, which is by CPU).
    static func results(for items: [SearchItem], query: String) -> SearchResults {
        let query = query.trimmingCharacters(in: .whitespaces)
        let sections = SearchGroup.allCases.compactMap { group -> (section: SearchResults.Section, best: Int)? in
            let ranked = items.filter { $0.group == group }.enumerated().map { (index: $0.offset, item: $0.element, score: rank($0.element, query: query)) }
                .filter { $0.score > 0 }.sorted { ($1.score, $0.index) < ($0.score, $1.index) }
            guard let best = ranked.first?.score else { return nil }
            return (SearchResults.Section(group: group, items: ranked.prefix(itemsPerGroup).map(\.item)), best)
        }
        // `sorted` is not stable, so the declared order breaks a tie explicitly.
        let ordered = sections.enumerated().sorted { ($1.element.best, $0.offset) < ($0.element.best, $1.offset) }
        return SearchResults(sections: ordered.map(\.element.section))
    }

    /// The first stretch of `text` the query matches, which a result draws in bold.
    static func matchRange(in text: String, query: String) -> Range<String.Index>? {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return nil }
        return text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive])
    }
}
