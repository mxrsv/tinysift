import Foundation
import TinyEngine

/// What the search modal finds, ranks and groups (SR2, mock `search.html`): agent sessions, apps and processes, ports and pages.
/// Pure: the modal hands it what the app already holds and draws what comes back. Nothing here reads the Mac.
enum SearchGroup: Int, CaseIterable, Sendable {
    /// Declaration order is the tie order of two groups with an equally good match.
    case suggested, actions, sessions, apps, onThisMac, processes, installed, ports, pages, settings, busy

    var title: String {
        switch self {
        case .suggested: "Suggested"
        case .actions: "Actions"
        case .onThisMac: "Also on this Mac"
        case .processes: "Processes"
        case .busy: "Using the most now"
        case .sessions: "Agent sessions"
        case .apps: "Apps & processes"
        case .installed: "Apps on this Mac"
        case .ports: "Ports"
        case .pages: "Board"
        case .settings: "Settings"
        }
    }

    /// Listed before anything is typed. Installed apps and settings answer a query only; the commands' groups (D340) are not the ⌘K list's.
    var showsUnasked: Bool { [.sessions, .apps, .ports, .pages].contains(self) }
}

/// Where ↵ goes (SR3, SR4): a page, or a page with one item's popover.
enum SearchLanding: Equatable, Sendable {
    /// A page, or a port, which lands on Network's list with nothing opened (Network is out of scope, SP13).
    case page(AppState.Screen)
    case item(AppState.Screen, StatsOpenRequest.Item)
    /// The Applications sheet at the app of this bundle path (D284).
    case installed(path: String)
    /// Settings at one section (D284).
    case settings(SettingsSection)
}

/// The mark in front of a result.
enum SearchMark: Equatable, Sendable {
    case tool(AgentTool), process, port, page(AppState.Screen)
    /// An application: its own icon, from its bundle.
    case app(bundlePath: String)
    case settings(SettingsSection)
    /// A command (D340): its glyph on a flat grey tile, as only an app's own logo has colour.
    case command(Glyph)
}

/// What ⌘K lists for a result (SR5). Quit and Force Quit only ask: `ConfirmDialog` shows first (PO5).
enum SearchAction: Equatable, Sendable {
    /// `Open in <page>`, named by the page it opens.
    case open(String)
    /// The same opening in the words of a page, an installed app and a setting (D284): `Open Applications`, `Show in Applications`,
    /// `Open Settings`.
    case openPage(String), showIn(String), openSettings
    case quit, forceQuit, copyPID, revealInFinder, openRepo
    /// A command and the words its button says (D340).
    case run(SearchCommand, String)

    var title: String {
        switch self {
        case .open(let page): "Open in \(page)"
        case .openPage(let page): "Open \(page)"
        case .showIn(let page): "Show in \(page)"
        case .openSettings: "Open Settings"
        case .quit: "Quit…"
        case .forceQuit: "Force Quit…"
        case .copyPID: "Copy PID"
        case .revealInFinder: "Show in Finder"
        case .openRepo: "Open repo"
        case .run(_, let title): title
        }
    }

    var isDestructive: Bool { self == .forceQuit }
    var isUninstall: Bool { if case .run(.uninstall, _) = self { true } else { false } }
}

/// What an action acts on, by identity: it is looked up again when the action runs, so an app or session that ended, or a PID
/// the system gave to another process, never receives it (PO5).
enum SearchSubject: Equatable, Sendable {
    case group(String), session(String), process(ProcessIdentity)
    /// A port or a page: nothing to quit.
    case none
}

struct SearchItem: Identifiable, Equatable, Sendable {
    var id: String
    var group: SearchGroup
    let mark: SearchMark
    var title: String
    /// Matched against the query, each at its full strength: the title's own words and any alternate (a session's folder).
    var names: [String] = []
    /// Everyday words that lead here (`SearchWords`); the row does not show which one matched.
    var words: [String] = []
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
    /// ↵'s action where its words are not `Open in <page>`.
    var opening: SearchAction?
    var subject = SearchSubject.none
    /// The PID Copy PID copies.
    var pid: UInt32?
    var revealPath: String?
    var repoPath: String?
    /// Core does not refuse the bound process: Quit and Force Quit are listed only then (PO2). `AppQuit` and core decide again when
    /// the action runs.
    var canQuit = false
    /// What the side beside the list says (D340); nil says the row's own title and line.
    var about: SearchDetail?
    /// Its own commands, after ↵'s and Quit (D340).
    var extra: [SearchAction] = []
    /// A switch at the row's end; nil for a row with none (D340).
    var isOn: Bool?

    /// One running app, not a lone process.
    var isApp: Bool { if case .app = mark { true } else { false } }

    /// What the side beside the list offers (D340): ↵'s own first, Force Quit last, none twice.
    var sideActions: [SearchAction] {
        var list = [opens]
        if canQuit { list.append(.quit) }
        list += extra.filter { !$0.isUninstall }
        if revealPath != nil { list.append(.revealInFinder) }
        if repoPath != nil { list.append(.openRepo) }
        list += extra.filter(\.isUninstall)
        // An app is many processes: each one's own row copies its PID.
        if pid != nil, !isApp { list.append(.copyPID) }
        if canQuit { list.append(.forceQuit) }
        return list.enumerated().filter { index, action in !list[..<index].contains(action) }.map(\.element)
    }

    /// What ↵ and a click do.
    var opens: SearchAction { opening ?? .open(destination) }

    /// What ⌘K lists, ↵'s own first.
    var actions: [SearchAction] {
        var list: [SearchAction] = [opens]
        if canQuit { list += [.quit, .forceQuit] }
        if pid != nil { list.append(.copyPID) }
        if revealPath != nil { list.append(.revealInFinder) }
        if repoPath != nil { list.append(.openRepo) }
        return list
    }

    /// Whether ⌘K has more than ↵'s own action. A page or a setting (D284) has none, so the bar names no `Actions` for it.
    var offersActions: Bool { opening == nil || actions.count > 1 }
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
    /// The installed apps that are not running; a running one is in `groups`.
    var installed: [InstalledApp] = []
    var settings: [SearchWords.Setting] = []

    struct InstalledApp: Equatable, Sendable {
        let name: String
        let path: String
        /// Nil while it is still being read, or could not be.
        let bytes: UInt64?
    }

    /// When true, omits agent sessions and the processes they started.
    var sessionsLocked = false
}

enum SearchIndex {
    static let itemsPerGroup = 4

    // MARK: Building

    @MainActor static func items(_ sources: SearchSources) -> [SearchItem] {
        let sessions = sources.sessionsLocked ? [] : sources.sessions
        let listed = ResourceTable.withoutSessions(sources.groups, sessions: sessions)
        var items = sessionItems(sessions) + appItems(listed) + sessionProcessItems(sessions) + portItems(sources.ports, sessions: sessions)
        items += sources.pages.map(pageItem)
        items += sources.installed.map(installedItem)
        items += sources.settings.map(settingItem)
        return items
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
        let told = SearchWords.page(page.screen)
        return SearchItem(
            id: "page:\(page.screen.rawValue)", group: .pages, mark: .page(page.screen), title: page.title, names: [page.title],
            words: told?.words ?? [], detail: told?.line, landing: .page(page.screen), destination: page.title,
            opening: .openPage(page.title))
    }

    private static func installedItem(_ app: SearchSources.InstalledApp) -> SearchItem {
        let applications = AppState.Screen.apps.title
        return SearchItem(
            id: "installed:\(app.path)", group: .installed, mark: .app(bundlePath: app.path), title: app.name, names: [app.name],
            detail: (["Not running"] + (app.bytes.map { [ResourceFormat.fileBytes($0)] } ?? [])).joined(separator: " · "),
            landing: .installed(path: app.path), destination: applications, opening: .showIn(applications), revealPath: app.path)
    }

    private static func settingItem(_ setting: SearchWords.Setting) -> SearchItem {
        SearchItem(
            id: "setting:\(setting.section.rawValue):\(setting.title)", group: .settings, mark: .settings(setting.section), title: setting.title,
            names: [setting.title], words: setting.words, detail: setting.place, landing: .settings(setting.section), destination: "Settings",
            opening: .openSettings)
    }

    /// The process a row's PID describes: the group's oldest, which started the others.
    static func mainProcess(of group: AppGroup) -> FfiProcessInfo? {
        group.members.min { ($0.startTime, $0.pid) < ($1.startTime, $1.pid) }
    }

    /// A process name written with a double space, as `node  (mcp: playwright)`, reads with one.
    private static func collapsed(_ name: String) -> String {
        name.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }

    // MARK: Ranking

    /// Exact 4, prefix 3, the start of a word or the words' initials 2, anywhere 1, none 0. Case and accents never matter.
    /// A query of several words matches when every word does: 2 when each starts a word of `text`, else 1. A word of four letters or
    /// more also matches a word of `text` one typo away (a letter missing, extra, wrong or two swapped) when `typos` is on: 1. The
    /// lists turn it on only when nothing matched without it, so `code` never lists `Coda`. Digits never take a typo: a PID is
    /// matched as typed.
    static func score(_ text: String, query: String, typos: Bool = false) -> Int {
        score(text, query: Query(query), typos: typos)
    }

    /// A query folded once per keystroke, not once per name it is matched against.
    struct Query: Sendable {
        let folded: String
        let tokens: [String]

        init(_ typed: String) {
            folded = SearchIndex.fold(typed.trimmingCharacters(in: .whitespaces))
            tokens = folded.split(whereSeparator: \.isWhitespace).map(String.init)
        }
    }

    static func score(_ text: String, query prepared: Query, typos: Bool = false) -> Int {
        let query = prepared.folded
        guard !query.isEmpty else { return 0 }
        let (folded, words) = FoldCache.shared.read(text)
        if folded == query { return 4 }
        if folded.hasPrefix(query) { return 3 }
        if wordScore(words, text: folded, token: query, typos: false) == 2 { return 2 }
        if folded.contains(query) { return 1 }
        let tokens = prepared.tokens
        guard tokens.count > 1 else { return wordScore(words, text: folded, token: query, typos: typos) }
        let each = tokens.map { wordScore(words, text: folded, token: $0, typos: typos) }
        return each.contains(0) ? 0 : each.min() ?? 0
    }

    /// One folded word of the query against folded `text`: 2 at the start of a word or as the words' initials, 1 inside the text or
    /// one typo away.
    private static func wordScore(_ words: [String], text: String, token: String, typos: Bool) -> Int {
        if words.contains(where: { $0.hasPrefix(token) }) { return 2 }
        if token.count > 1, words.count > 1, String(words.compactMap(\.first)).hasPrefix(token) { return 2 }
        if text.contains(token) { return 1 }
        return typos && words.contains { oneTypoAway($0, token) } ? 1 : 0
    }

    /// `text` folded, and its words: split at spaces, `-_.()/` and a capital after a small letter (`WindowServer` is `window` and
    /// `server`), read from `text` and taken from the folded letters, so the fold runs once per name rather than once per word.
    static func foldedWords(_ text: String) -> (folded: String, words: [String]) {
        let folded = fold(text)
        let original = Array(text), letters = Array(folded)
        // A letter that folds to two (a ligature) breaks the one-to-one walk: fold each word on its own then.
        let same = original.count == letters.count
        var words: [String] = [], current = "", previous: Character?
        for index in original.indices {
            let character = original[index]
            if character.isWhitespace || wordSeparators.contains(character) {
                if !current.isEmpty { words.append(current) }
                current = ""
            } else {
                if character.isUppercase, previous?.isLowercase == true, !current.isEmpty {
                    words.append(current)
                    current = ""
                }
                current.append(same ? letters[index] : character)
            }
            previous = character
        }
        if !current.isEmpty { words.append(current) }
        return (folded, same ? words : words.map(fold))
    }

    /// What every comparison reads: case, accents and full width gone, and `đ` as `d` (Vietnamese `đ` is its own letter to Unicode,
    /// so dropping accents alone leaves it, and `dien` would never find `Điện`).
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).replacingOccurrences(of: "đ", with: "d")
    }

    /// The least query a typo is forgiven in: three letters one typo away match far too much.
    private static let typoLength = 4

    /// Whether the start of `word` is one edit from `query` (optimal string alignment, so a swap of two neighbours is one edit).
    private static func oneTypoAway(_ word: String, _ query: String) -> Bool {
        let query = Array(query)
        guard query.count >= typoLength, query.contains(where: \.isLetter) else { return false }
        let word = Array(word)
        guard word.count >= query.count - 1 else { return false }
        return (query.count - 1...query.count + 1).contains { length in
            length <= word.count && withinOneEdit(word[..<length], query)
        }
    }

    /// The edit distance is at most one, on three rows of the table rather than all of it: this runs for every word of every item
    /// on a keystroke that matched nothing as typed.
    private static func withinOneEdit(_ a: ArraySlice<Character>, _ b: [Character]) -> Bool {
        guard abs(a.count - b.count) <= 1 else { return false }
        let a = Array(a)
        var before = [Int](repeating: 0, count: b.count + 1), above = Array(0...b.count), row = before
        for i in 1...a.count {
            row[0] = i
            var least = i
            for j in stride(from: 1, through: b.count, by: 1) {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                row[j] = min(above[j] + 1, row[j - 1] + 1, above[j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { row[j] = min(row[j], before[j - 2] + 1) }
                least = min(least, row[j])
            }
            if least > 1 { return false }
            (before, above, row) = (above, row, before)
        }
        return above[b.count] <= 1
    }

    private static let wordSeparators: Set<Character> = ["-", "_", ".", "(", ")", "/"]
    /// Matching an owner lists a session's ports and processes, always below a real hit.
    private static let ownerScore = 1

    static func rank(_ item: SearchItem, query: String, typos: Bool = false) -> Int {
        rank(item, query: query, prepared: Query(query), typos: typos)
    }

    private static func rank(_ item: SearchItem, query: String, prepared: Query, typos: Bool) -> Int {
        guard !query.isEmpty else { return item.group.showsUnasked ? 1 : 0 }
        var best = item.names.map { score($0, query: prepared, typos: typos) }.max() ?? 0
        best = max(best, SearchWords.score(item.words, query: prepared, typos: typos))
        if query.allSatisfy(\.isNumber) {
            let digits = item.pids.map(String.init)
            if digits.contains(where: { $0.hasPrefix(query) }) {
                best = max(best, 3)
            } else if digits.contains(where: { $0.contains(query) }) {
                best = max(best, 1)
            }
        }
        if let owner = item.owner { best = max(best, min(score(owner, query: prepared), ownerScore)) }
        return best
    }

    /// Groups with the best match first (equal matches keep the declared order), each with its four best items (equal matches keep the
    /// index's order, which is by CPU). A typo is forgiven only when nothing matched as typed. `keep`: see `cut`. `weigh` changes how good a group's best
    /// match counts as when the groups are put in order.
    static func results(for items: [SearchItem], query: String, keep: String? = nil, weigh: (SearchGroup, Int) -> Int = { $1 }) -> SearchResults {
        let query = query.trimmingCharacters(in: .whitespaces)
        let exact = results(for: items, query: query, typos: false, keep: keep, weigh: weigh)
        return exact.sections.isEmpty ? results(for: items, query: query, typos: true, keep: keep, weigh: weigh) : exact
    }

    private static func results(for items: [SearchItem], query: String, typos: Bool, keep: String?, weigh: (SearchGroup, Int) -> Int) -> SearchResults {
        let prepared = Query(query)
        let sections = SearchGroup.allCases.compactMap { group -> (section: SearchResults.Section, best: Int)? in
            let ranked = items.filter { $0.group == group }.enumerated().map { (index: $0.offset, item: $0.element, score: rank($0.element, query: query, prepared: prepared, typos: typos)) }
                .filter { $0.score > 0 }.sorted { ($1.score, $0.index) < ($0.score, $1.index) }
            guard let best = ranked.first?.score else { return nil }
            return (SearchResults.Section(group: group, items: cut(ranked.map(\.item), to: itemsPerGroup, keep: keep)), weigh(group, best))
        }
        // `sorted` is not stable, so the declared order breaks a tie explicitly.
        let ordered = sections.enumerated().sorted { ($1.element.best, $0.offset) < ($0.element.best, $1.offset) }
        return SearchResults(sections: ordered.map(\.element.section))
    }

    /// The first `count`, with `keep` in the last place when it stands further down: the row a person is on stays while others pass it.
    static func cut(_ items: [SearchItem], to count: Int, keep: String?) -> [SearchItem] {
        guard let kept = items.dropFirst(count).first(where: { $0.id == keep }) else { return Array(items.prefix(count)) }
        return items.prefix(count - 1) + [kept]
    }

    /// The stretches of `text` a result draws in bold: the whole query where it is found, else each word of it where found.
    /// Initials and a typo bold nothing: the row still shows, with no false bold. Found on the folded text, as the score matches.
    static func matchRanges(in text: String, query: String) -> [Range<String.Index>] {
        let query = fold(query.trimmingCharacters(in: .whitespaces))
        guard !query.isEmpty else { return [] }
        if let whole = range(of: query, in: text) { return [whole] }
        return query.split(whereSeparator: \.isWhitespace).compactMap { range(of: String($0), in: text) }
            .sorted { $0.lowerBound < $1.lowerBound }
            .reduce(into: []) { kept, range in if kept.last.map({ $0.upperBound <= range.lowerBound }) ?? true { kept.append(range) } }
    }

    /// Where folded `query` is in `text`, as a range of `text`. Each letter folds to one letter in every name seen, so the offsets
    /// carry over; a name where one does not is searched without the fold.
    private static func range(of query: String, in text: String) -> Range<String.Index>? {
        let letters = text.map { fold(String($0)) }
        guard letters.allSatisfy({ $0.count == 1 }) else {
            return text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive])
        }
        guard let found = letters.joined().range(of: query) else { return nil }
        let joined = letters.joined()
        let start = joined.distance(from: joined.startIndex, to: found.lowerBound), length = joined.distance(from: found.lowerBound, to: found.upperBound)
        let lower = text.index(text.startIndex, offsetBy: start)
        return lower..<text.index(lower, offsetBy: length)
    }
}

/// The folded text and words of each name searched, kept across keystrokes: the same names are matched on every key, and folding is
/// most of a keystroke's cost (5,000 names took about 50 ms a key without it). Emptied whole once it holds more names than a list has.
final class FoldCache: @unchecked Sendable {
    static let shared = FoldCache()
    private static let limit = 20_000
    private let lock = NSLock()
    private var entries: [String: (folded: String, words: [String])] = [:]

    func read(_ text: String) -> (folded: String, words: [String]) {
        lock.lock()
        defer { lock.unlock() }
        if let hit = entries[text] { return hit }
        if entries.count >= Self.limit { entries.removeAll(keepingCapacity: true) }
        let made = SearchIndex.foldedWords(text)
        entries[text] = made
        return made
    }
}
