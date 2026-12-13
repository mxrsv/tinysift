import AppKit
import Foundation

// The widget board's strips other than SYSTEM, and its top bar's warning chip (spec 2026-12-13-widget-board, build step 2: D13, D15 to
// D17, D32, D35 to D38, D45 to D48). Logic only: no SwiftUI, no disk reads, no clock of its own. Every figure is handed in from a model
// the app already has (spec "Tiles and their data"); the window reads them in `BoardReadings` (`BoardView.swift`), a scene and a check
// hand plain values.
//
// Public API
//   BoardDestination                    what a tile's click opens: an existing page for now (step 2), never a clean
//   BoardClean.make(_:)                 CLEAN: Smart Clean 3x, the four largest groups 1x, More 1x; Smart Clean alone before a scan
//   BoardScanStanding / .tile(...)      a TOOLS tile from its own scan: never scanned, scanning, failed, a result with its age, absent
//   BoardCaption.joined(_:age:width:)   D47: the scan's age after the caption, or the caption alone when both do not fit
//   BoardApps                           APPS: Applications 2x, Login Items 1x
//   BoardAgents.make(...)               AGENTS: the Codex limit 2x, a 1x tile per session, More; no Claude limit (D48)
//   BoardChip.words(...)                the top bar's chip: `Startup disk almost full` exactly when the `diskFull` alert would fire (D45)
//   BoardStripContent                   one strip: its label and tiles, as the board lays it out

/// What a tile opens. Step 2 opens the page that feature has today, so nothing is lost while the sheets are designed (spec, build order).
enum BoardDestination: Equatable, Hashable, Sendable {
    /// Smart Clean's results, the Review the arrow names.
    case smartClean
    /// Smart Clean's page and its scan, as `Scan this Mac` starts it there (the Full Disk Access question included).
    case scanSmartClean
    /// One group's Review, or its own page (`Browser Caches` opens Browsers).
    case cleanGroup(String)
    case largeFiles, duplicates, projects, docker, browsers, applications, loginItems, agents, storage
}

/// One strip as the board lays it out: its label above it and its tiles in order.
struct BoardStripContent: Equatable, Identifiable {
    let id: String
    let label: String
    let tiles: [BoardTileContent]

    var width: CGFloat { BoardLayout.stripWidth(tiles.map(\.width)) }
}

// MARK: CLEAN

/// CLEAN (D13, D15, D32, D35, D37, D38): Smart Clean 3x with the found total, the only green figure (D8); then the four largest groups,
/// 1x each, and a 1x More summing the rest, so the strip adds up to the total for the same scan. Before a scan, or once the last result
/// is older than `CleanLastScan.freshFor`, Smart Clean stands alone. Docker and the Projects page's build output are never in it: the
/// groups are Smart Clean's cards (`CleanCatalog.smartCards`), which hold neither.
struct BoardClean: Equatable {
    /// One Smart Clean group with something found: its catalogue ID and found figure (`SmartCleanCard.availableBytes`).
    struct Group: Equatable {
        let id: String
        let bytes: UInt64
        var mark: CleanSizeMark = .exact
    }

    enum Phase: Equatable {
        /// No scan this session: the last result kept (`CleanLastScan`) while it is fresh, else never scanned.
        case idle
        /// A scan of every Smart Clean place runs; `fraction` is places checked over places (`SmartCleanScanTracker.fraction`).
        case scanning(fraction: Double)
        /// This session's scan has a result for every place.
        case results
    }

    struct Input: Equatable {
        var phase = Phase.idle
        /// This session's groups with something found, largest first (`SmartCleanCards.Layout.cards`); read only on `results`.
        var groups: [Group] = []
        /// The kept result: its age, and its groups while it is fresh (D17 of spec 2026-12-08-overview-dashboard).
        var lastScan: CleanLastScan?
        /// The groups Smart Clean offers now (`CleanState.smartCards`); a kept group outside them (Docker, Projects' output) is dropped.
        /// Nil reads the catalogue's (`offeredNow`).
        var offered: Set<String>?
        /// The last scan ended on an error that is not the user's stop (`CleanState.scanFailed`).
        var failed = false
        var now = Date()
    }

    static let label = "Clean"
    static let title = SmartCleanPlaces.title
    /// The groups drawn before More (D15).
    static let childCount = 4
    static let reviewName = "Review Smart Clean"
    static let scanName = "Scan this Mac"
    static let nothingToClean = "Nothing to clean"
    static let moreLabel = "More"

    let smartClean: BoardTileContent
    /// The four largest groups; empty while Smart Clean stands alone.
    let children: [BoardTileContent]
    let more: BoardTileContent?
    /// The found total the tile shows (children and More add up to it); nil before a result.
    let foundBytes: UInt64?

    var tiles: [BoardTileContent] { [smartClean] + children + (more.map { [$0] } ?? []) }
    var strip: BoardStripContent { BoardStripContent(id: "clean", label: Self.label, tiles: tiles) }

    /// Every group Smart Clean offers today, by catalogue ID.
    static var offeredNow: Set<String> { Set(CleanCatalog.smartCards.map(\.card.id)) }

    static func make(_ input: Input) -> BoardClean {
        var input = input
        if input.offered == nil { input.offered = offeredNow }
        let kept = keptGroups(input)
        switch input.phase {
        case .results:
            let age = input.lastScan?.age(at: input.now) ?? CleanLastScan(bytes: 0, isLowerBound: false, finishedAt: input.now).age(at: input.now)
            return result(groups: sorted(input.groups.filter { input.offered?.contains($0.id) == true && $0.bytes > 0 }), age: age)
        case .scanning(let fraction):
            // D35: the last result's figures stay, dimmed, until the scan ends; D34: the progress bar is white.
            var smart = smartTile(.scanning, caption: nil, arrow: reviewName, destination: .smartClean)
            smart.graphic = .bar(share: min(max(fraction, 0), 1))
            guard let kept, !kept.isEmpty else { return BoardClean(smartClean: smart, children: [], more: nil, foundBytes: nil) }
            let last = result(groups: kept, age: nil)
            smart.state = .rescanning(last.smartClean.figure ?? "")
            smart.caption = BoardTileContent.scanning
            return BoardClean(smartClean: smart, children: last.children.map(dimmed), more: last.more.map(dimmed), foundBytes: last.foundBytes)
        case .idle:
            guard let kept else {
                // Never scanned, or older than seven days: no ranking before a scan (D32).
                var smart = smartTile(.value(scanName), caption: SmartCleanPlaces.idleLine, arrow: scanName, destination: .scanSmartClean)
                if input.failed { smart.state = .failed(nil) }
                return BoardClean(smartClean: smart, children: [], more: nil, foundBytes: nil)
            }
            let last = result(groups: kept, age: input.lastScan?.age(at: input.now))
            guard input.failed else { return last }
            // D38: the scan failed; the last figure stays, dimmed, with `Scan failed`, and so do its groups.
            var smart = last.smartClean
            smart.state = .failed(last.smartClean.figure)
            smart.cleanable = false
            return BoardClean(smartClean: smart, children: last.children.map(dimmed), more: last.more.map(dimmed), foundBytes: last.foundBytes)
        }
    }

    /// The kept result's groups while it is fresh, largest first; nil when there is none (never scanned, stale or kept without groups).
    private static func keptGroups(_ input: Input) -> [Group]? {
        guard let cards = input.lastScan?.freshCards(at: input.now) else { return nil }
        return sorted(cards.filter { input.offered?.contains($0.id) == true && $0.found > 0 }.map { Group(id: $0.id, bytes: $0.found, mark: $0.foundMark ?? .exact) })
    }

    /// Largest first; equal sizes keep the order they came in (the catalogue's).
    private static func sorted(_ groups: [Group]) -> [Group] {
        groups.enumerated().sorted { $0.element.bytes != $1.element.bytes ? $0.element.bytes > $1.element.bytes : $0.offset < $1.offset }.map(\.element)
    }

    /// A result: the total in green with its age, the four largest groups and More; `Nothing to clean` alone when nothing was found (D37).
    private static func result(groups: [Group], age: String?) -> BoardClean {
        guard !groups.isEmpty else {
            let smart = smartTile(.value(nothingToClean), caption: age.map { "scanned \($0)" }, arrow: reviewName, destination: .smartClean)
            return BoardClean(smartClean: smart, children: [], more: nil, foundBytes: 0)
        }
        let total = groups.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
        let shown = Array(groups.prefix(childCount))
        let rest = Array(groups.dropFirst(childCount))
        let children = shown.map(child)
        let restBytes = rest.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
        let more = rest.isEmpty ? nil : BoardTileContent(
            id: "clean.more", label: moreLabel, glyph: .symbol("ellipsis.circle"), width: .one,
            state: .value(figure(restBytes, mark: mark(rest))), caption: "+\(rest.count) \(rest.count == 1 ? "group" : "groups")",
            dot: true, destination: .smartClean)
        var smart = smartTile(.value(figure(total, mark: mark(groups))), caption: (["found"] + (age.map { ["scanned \($0)"] } ?? [])).joined(separator: " · "),
                              arrow: reviewName, destination: .smartClean)
        smart.cleanable = true
        let parts = shown.map(\.bytes) + (rest.isEmpty ? [] : [restBytes])
        smart.graphic = .segments(parts.map { total > 0 ? Double($0) / Double(total) : 0 })
        return BoardClean(smartClean: smart, children: children, more: more, foundBytes: total)
    }

    private static func smartTile(_ state: BoardTileContent.State, caption: String?, arrow: String, destination: BoardDestination) -> BoardTileContent {
        BoardTileContent(id: "clean.smart", label: title, glyph: .symbol(AppState.Screen.smartClean.icon), width: .three, state: state,
                         caption: caption, arrow: arrow, destination: destination)
    }

    /// A child: the group's short name, its found figure in white, a green dot and its safety pill as the caption (D46), its glyph from
    /// `SmartCleanGroupSymbol`, or Xcode's own icon for the groups that are one app (D12).
    /// The dot shows where it fits beside the pill: `Downloads again` and `Large downloads` need 92 pt with it, a 1x tile has 84 at the
    /// 10 pt floor, and the pill is the owner's caption (D46) while a cut is not allowed on words the app chooses (inferred; open).
    private static func child(_ group: Group) -> BoardTileContent {
        let pill = catalogueCard(group.id)?.pill
        return BoardTileContent(id: "clean.\(group.id)", label: CleanCatalog.cardNames[group.id] ?? catalogueCard(group.id)?.title ?? group.id,
                                glyph: glyph(of: group.id), width: .one, state: .value(figure(group.bytes, mark: group.mark)),
                                caption: pill, dot: pill.map { BoardCaption.fits($0, width: .one, marked: true) } ?? true,
                                destination: .cleanGroup(group.id))
    }

    /// The groups that are one app, by the app's bundle ID: their tile shows its real icon (D12).
    static let oneAppGroups: [String: String] = ["xc": XcodePresence.bundleIdentifier, "xcode-previews": XcodePresence.bundleIdentifier]

    static func glyph(of id: String) -> BoardTileContent.Glyph {
        let symbol = SmartCleanGroupSymbol.of(id)
        return oneAppGroups[id].map { .app(bundleID: $0, symbol: symbol) } ?? .symbol(symbol)
    }

    /// The catalogue's card for a group ID, Recent Projects included.
    static func catalogueCard(_ id: String) -> CleanCatalog.Card? {
        if id == CleanCatalog.recentProjects.id { return CleanCatalog.recentProjects }
        return CleanCatalog.Screen.allCases.lazy.compactMap { CleanCatalog.cards[$0]?.first { $0.id == id } }.first
    }

    /// One rounding rule for every size on the board (Visual axes rule 6, `BoardSystem.size`), with the figure's bound.
    static func figure(_ bytes: UInt64, mark: CleanSizeMark) -> String { mark.write(BoardSystem.size(bytes)) }

    /// A sum is a floor when a part is, a ceiling when one is.
    static func mark(_ groups: [Group]) -> CleanSizeMark {
        CleanSizeMark(unreadable: groups.contains { $0.mark == .atLeast || $0.mark == .both },
                      upperBound: groups.contains { $0.mark == .upTo || $0.mark == .both })
    }

    private static func dimmed(_ tile: BoardTileContent) -> BoardTileContent {
        var tile = tile
        if let figure = tile.figure { tile.state = .rescanning(figure) }
        return tile
    }
}

// MARK: TOOLS

/// Where a feature with its own scan stands, as a TOOLS tile shows it (D17, D32, D36, D38).
enum BoardScanStanding: Equatable {
    case never
    /// Its scan runs; the last figure stays dimmed when there is one (D35).
    case scanning(last: String?)
    /// Its scan failed; the last figure stays dimmed when there is one (D38).
    case failed(last: String?)
    /// A figure in the code's unit, its caption and how old the scan is (`2 days ago`; nil when the code keeps no time).
    case result(figure: String, caption: String?, age: String?)
    /// The feature's tool is not on this Mac or cannot be reached, in the app's words (D36).
    case absent(String)
}

extension BoardScanStanding {
    /// The tile for a feature with its own scan. The age joins the caption when both fit the tile, else the caption stays alone (D47).
    func tile(id: String, label: String, glyph: BoardTileContent.Glyph, width: BoardLayout.Width, destination: BoardDestination) -> BoardTileContent {
        var tile = BoardTileContent(id: id, label: label, glyph: glyph, width: width, state: .neverScanned, destination: destination)
        switch self {
        case .never:
            tile.state = .neverScanned
            tile.caption = BoardTools.notScanned
        case .scanning(let last):
            tile.state = last.map { .rescanning($0) } ?? .scanning
            tile.caption = last == nil ? nil : BoardTileContent.scanning
        case .failed(let last):
            tile.state = .failed(last)
        case .result(let figure, let caption, let age):
            tile.state = .value(figure)
            tile.caption = BoardCaption.joined(caption, age: age, width: width)
        case .absent(let words):
            tile.state = .notInstalled(words)
        }
        return tile
    }
}

/// D47: a tile's caption and its scan's age on one line, `23 · 2 days ago`, when they fit the tile's width; otherwise the caption alone
/// (the age moves to the tile's popover once popovers exist, step 5).
enum BoardCaption {
    static func joined(_ caption: String?, age: String?, width: BoardLayout.Width) -> String? {
        guard let age else { return caption }
        guard let caption else { return age }
        let both = "\(caption) · \(age)"
        return fits(both, width: width) ? both : caption
    }

    /// The caption line's room: the tile less its side insets.
    static func room(_ width: BoardLayout.Width) -> CGFloat { width.points - 2 * BoardLayout.tileSideInset }

    /// The caption is drawn in `micro` (D41); measured as AppKit lays it out. `marked`: a 6 pt dot and its gap come first.
    static func fits(_ text: String, width: BoardLayout.Width, marked: Bool = false) -> Bool {
        let font = NSFont.systemFont(ofSize: TypeScale.size(.micro))
        let mark = marked ? BoardLayout.cleanableDot + BoardLayout.cleanableDotGap : 0
        return (text as NSString).size(withAttributes: [.font: font]).width + mark <= room(width)
    }
}

/// TOOLS (D13, D17, D47): features with their own scan and their own page, never in Smart Clean's total, and never green.
enum BoardTools {
    static let label = "Tools"
    /// A never-scanned tile's line under its `Scan` pill.
    static let notScanned = "not scanned"
    /// A total kept from a scan before this launch: the page's found size (the sidebar's figure, spec 2026-12-08-sidebar-figures).
    static let found = "found"
    /// Duplicates' size: what the extra copies hold (the page's `Found in extra copies`, shortened to fit a 1x tile).
    static let inExtraCopies = "in extra copies"

    struct Input: Equatable {
        var largeFiles = BoardScanStanding.never
        var duplicates = BoardScanStanding.never
        var projects = BoardScanStanding.never
        /// Nil while the Docker page is off (`DockerPageSwitch`): no tile.
        var docker: BoardScanStanding?
        var browsers = BoardScanStanding.never
    }

    /// Large files 1x, Duplicates 1x, Projects 2x, Docker 1x while its page is on, Browsers 1x.
    static func tiles(_ input: Input) -> [BoardTileContent] {
        var tiles = [
            input.largeFiles.tile(id: "tools.large-files", label: "Large files", glyph: .symbol(AppState.Screen.largeFiles.icon), width: .one,
                                  destination: .largeFiles),
            input.duplicates.tile(id: "tools.duplicates", label: "Duplicates", glyph: .symbol(AppState.Screen.duplicates.icon), width: .one,
                                  destination: .duplicates),
            input.projects.tile(id: "tools.projects", label: "Projects", glyph: .symbol(AppState.Screen.projects.icon), width: .two,
                                destination: .projects),
        ]
        if let docker = input.docker {
            tiles.append(docker.tile(id: "tools.docker", label: "Docker", glyph: .symbol(AppState.Screen.docker.icon), width: .one, destination: .docker))
        }
        tiles.append(input.browsers.tile(id: "tools.browsers", label: BrowsersCopy.title, glyph: .symbol(AppState.Screen.browsers.icon), width: .one,
                                         destination: .browsers))
        return tiles
    }

    static func strip(_ input: Input) -> BoardStripContent { BoardStripContent(id: "tools", label: label, tiles: tiles(input)) }

    /// `6 sleeping projects`.
    static func sleeping(_ count: Int) -> String { "\(count) sleeping \(count == 1 ? "project" : "projects")" }

    /// `3 browsers`' noun after the count.
    static func browsers(_ count: Int) -> String { count == 1 ? "browser" : "browsers" }
}

// MARK: APPS

/// APPS (D13, D16): Applications 2x and Login Items 1x, each read on its own at launch; no scan, so no `Scan` pill.
enum BoardApps {
    static let label = "Apps"

    /// A list read once: still reading, read with its count, or failed.
    enum Read: Equatable {
        case reading
        case read(Int)
        case failed
    }

    /// `142` and `apps · 3 updates available`: the Installed list's count, then Homebrew's updates when the check found any.
    static func applications(_ read: Read, updates: Int?) -> BoardTileContent {
        var tile = BoardTileContent(id: "apps.applications", label: "Applications", glyph: .symbol(AppState.Screen.apps.icon), width: .two,
                                    state: .warming, destination: .applications)
        switch read {
        case .reading: tile.state = .warming
        case .failed: tile.state = .unavailable
        case .read(let count):
            tile.state = .value(count.formatted())
            let noun = count == 1 ? "app" : "apps"
            tile.caption = ([noun] + (updates.flatMap { $0 > 0 ? [LookAppsStatus.available($0)] : nil } ?? [])).joined(separator: " · ")
        }
        return tile
    }

    /// `9` and `items on`: the items turned on, in the page's words (`LoginItemsCopy`).
    static func loginItems(_ read: Read) -> BoardTileContent {
        var tile = BoardTileContent(id: "apps.login-items", label: AppState.Screen.loginItems.rawValue, glyph: .symbol(AppState.Screen.loginItems.icon),
                                    width: .one, state: .warming, destination: .loginItems)
        switch read {
        case .reading: tile.state = .warming
        case .failed: tile.state = .unavailable
        case .read(let on):
            tile.state = .value(on.formatted())
            tile.caption = LoginItemsCopy.itemsOn(on)
        }
        return tile
    }

    static func strip(applications: BoardTileContent, loginItems: BoardTileContent) -> BoardStripContent {
        BoardStripContent(id: "apps", label: label, tiles: [applications, loginItems])
    }
}

// MARK: AGENTS

/// AGENTS (D13, D48): the Codex limit 2x when `CodexLimits` has a reading, then one 1x tile per running session, then More when the
/// sessions do not fit the widest row. No Claude limit tile until its server request sits behind a switch the user can see (D48).
enum BoardAgents {
    static let label = "Agents"
    static let sessionsLabel = "Sessions"

    /// One running session as the tile reads it (`AgentSession`): its tool, its folder (`label`, or `Unknown folder`) and its cores.
    struct Session: Equatable {
        let id: String
        let tool: AgentTool
        let label: String
        /// The cores' worth it uses (`OverviewSessions.cores`); nil while its CPU is not measured.
        let cores: Double?
    }

    /// `limit`: Codex's 5-hour window, nil without a reading. `sessions`: nil until the first process sample. `room`: how many 1x tiles
    /// fit beside the limit (`BoardLayout.sessionRoom`).
    static func tiles(limit: AgentLimitWindow?, sessions: [Session]?, room: Int) -> [BoardTileContent] {
        var tiles: [BoardTileContent] = []
        if let limit {
            tiles.append(BoardTileContent(id: "agents.limit.codex", label: AgentTool.codex.displayName, glyph: .tool(.codex), width: .two,
                                          state: .value("\(limit.percentText)%"), caption: "of \(limit.label) limit left",
                                          graphic: .bar(share: limit.leftShare), destination: .agents))
        }
        guard let sessions else {
            tiles.append(BoardTileContent(id: "agents.sessions", label: sessionsLabel, glyph: .symbol(StatsPagesSwitch.agentsSymbol), width: .one,
                                          state: .warming, destination: .agents))
            return tiles
        }
        guard !sessions.isEmpty else {
            // The smallest honest state: no figure, Overview's own sentence for no session (`OverviewAgentCard.emptyLine`).
            tiles.append(BoardTileContent(id: "agents.sessions", label: sessionsLabel, glyph: .symbol(StatsPagesSwitch.agentsSymbol), width: .two,
                                          state: .message(OverviewAgentCard.emptyLine), destination: .agents))
            return tiles
        }
        // The busiest first, so More folds the quietest; equal ones keep the sample's order.
        let ordered = sessions.enumerated().sorted { ($0.element.cores ?? -1, -$0.offset) > ($1.element.cores ?? -1, -$1.offset) }.map(\.element)
        let room = max(1, room)
        let shown = ordered.count <= room ? ordered : Array(ordered.prefix(room - 1))
        tiles += shown.map(tile)
        let rest = ordered.count - shown.count
        if rest > 0 {
            tiles.append(BoardTileContent(id: "agents.more", label: BoardClean.moreLabel, glyph: .symbol("ellipsis.circle"), width: .one,
                                          state: .value("+\(rest)"), caption: rest == 1 ? "session" : "sessions", destination: .agents))
        }
        return tiles
    }

    /// The folder in the label (it may be cut, `.mayCutOff()`), the cores as the value: `1.3` over `cores`.
    private static func tile(_ session: Session) -> BoardTileContent {
        var tile = BoardTileContent(id: "agents.session.\(session.id)", label: session.label, glyph: .tool(session.tool), width: .one,
                                    state: .warming, destination: .agents)
        if let cores = session.cores {
            tile.state = .value(ResourceFormat.decimal(cores, digits: 1))
            tile.caption = "cores"
        }
        return tile
    }

    static func strip(_ tiles: [BoardTileContent]) -> BoardStripContent { BoardStripContent(id: "agents", label: label, tiles: tiles) }

    /// The 5-hour window of a tool's limit reading, else its first window; nil without figures.
    static func shortWindow(_ tile: AgentLimitTile?) -> AgentLimitWindow? {
        guard case .windows(let windows) = tile?.content else { return nil }
        return windows.first { $0.label == AgentLimitWindow.label(minutes: 300) } ?? windows.first
    }
}

// MARK: The chip

/// The top bar's warning chip (D45): the `diskFull` alert's words, shown exactly when that alert would fire, at its level and only while
/// it is on in Settings › Alerts. The menu bar's 85% "getting full" never shows it.
enum BoardChip {
    /// `used` and `total` from one capacity reading; `on`: the alerts that notify; `levels`: the levels Settings › Alerts holds.
    static func words(used: UInt64?, total: UInt64?, on: Set<AlertKind>, levels: [AlertKind: Int]) -> String? {
        let kind = AlertKind.diskFull
        guard on.contains(kind), let spec = kind.level else { return nil }
        let level = Double(spec.clamped(levels[kind] ?? spec.standard))
        return AlertKind.diskIsFull(used: used, total: total, level: level) == true ? kind.title : nil
    }
}

// MARK: The board

/// The whole board's content: four rows of strips (TOOLS and APPS share the third, D16) and the chip. AGENTS takes as many sessions as
/// fit the widest of the other rows, so it never widens the board.
struct BoardContent: Equatable {
    let rows: [[BoardStripContent]]
    let chip: String?

    static func make(system: BoardSystem, clean: BoardClean, tools: BoardTools.Input, applications: BoardTileContent, loginItems: BoardTileContent,
                     codex: AgentLimitWindow?, sessions: [BoardAgents.Session]?, chip: String?) -> BoardContent {
        let above: [[BoardStripContent]] = [
            [BoardStripContent(id: "system", label: BoardSystem.label, tiles: system.tiles)],
            [clean.strip],
            [BoardTools.strip(tools), BoardApps.strip(applications: applications, loginItems: loginItems)],
        ]
        let widest = above.map { BoardLayout.rowWidth($0.map(\.width)) }.max() ?? 0
        let room = BoardLayout.sessionRoom(widest: widest, fixed: codex == nil ? [] : [.two])
        let agents = BoardAgents.tiles(limit: codex, sessions: sessions, room: room)
        return BoardContent(rows: above + [[BoardAgents.strip(agents)]], chip: chip)
    }

    var strips: [BoardStripContent] { rows.flatMap { $0 } }
}
