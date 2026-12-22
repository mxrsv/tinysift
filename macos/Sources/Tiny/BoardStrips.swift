import Foundation

// The board's strips after SYSTEM (spec 2026-12-13-widget-board, build step 2; D13, D15, D17, D32, D35 to D37, D45 to D48), and the top
// bar's disk chip. Logic only: each strip is derived from plain values the window already holds, so a scene and a check feed the same
// derivation the window does. Every figure is one the code already produces, in its unit; no figure yet is a state, never a number.
//
// Public API
//   BoardClean(phase:cards:lastScan:pills:now:)      Smart Clean 3x, the four largest groups and More, adding up to the found total
//   BoardTools(...)                                  Large files, Duplicates, Projects, Docker, Browsers: each its own scan
//   BoardApps(installed:updates:loginItemsOn:)       Applications 2x, Login Items 1x
//   BoardAgents(limits:sessions:)                    each tool account's limit 2x, then the sessions
//   BoardChip.diskFull(...)                          the chip's words while the `diskFull` alert would fire (D45)

/// What a tile opens. Until each sheet is designed, a tile opens the page that holds the same thing (step 2).
enum BoardTarget: Equatable, Sendable {
    case screen(AppState.Screen)
    /// Smart Clean's Review sheet, at its top (D30).
    case smartClean
    /// Smart Clean's scan, from a tile that says `Scan this Mac` (never scanned, or a result older than 7 days): what it says is what
    /// it does. It scans in place on the board; while the first scan's Full Disk Access question stands, the tile's popover asks it first
    /// (D32).
    case smartCleanScan
    /// Stops Smart Clean's running scan, from its tile's Stop (D34, the scanning draft). Read-only: stopping changes nothing.
    case smartCleanStop
    /// The Review sheet at one group's row (a CLEAN child).
    case cleanGroup(String)
    /// The Review sheet at the groups after the board's four (CLEAN's More, D29).
    case cleanMore
    /// The Agents page on one session.
    case session(String)
    /// A SYSTEM tile's popover, under the tile (D27); Pressure opens Memory's (D22).
    case popover(BoardPopoverKind)
    /// The Startup disk sheet (D31): the Startup disk tile and the disk chip.
    case diskSheet
    /// A failed or unavailable tile's reason popover, under the tile (D150, D151; `AppState.boardReason(for:)`): never D68's toast.
    case reason
}

// MARK: CLEAN

/// The CLEAN strip (D13, D15): Smart Clean 3x, then the four largest groups (1x each) and a More summing the rest, so the strip adds up to
/// Smart Clean's found total. Never scanned and a scan that found nothing leave Smart Clean alone (D32, D37).
struct BoardClean: Equatable {
    let tiles: [BoardTileContent]
    /// The sum of every found group: Smart Clean's value, and what the children and More add up to.
    let foundBytes: UInt64?

    static let label = "Clean"
    static let childCount = 4

    /// Smart Clean's own Clean while it runs (D78): what it has processed so far, `Cleaning… 3 of 12 · 25%`, the meter's level, and
    /// whether Stop is off, with the caption saying why: macOS's password dialog holds the run, or Stop was pressed and the run has not
    /// ended yet (`Stopping…`).
    struct Cleaning: Equatable {
        let processed: String
        let caption: String
        let level: Double
        let stopHeld: Bool

        init(processed: String, caption: String, level: Double, stopHeld: Bool) {
            self.processed = processed
            self.caption = caption
            self.level = level
            self.stopHeld = stopHeld
        }

        /// From the run's band figures (`SmartCleanRefreshRun`), as the Smart Clean page's Cleaning reads them. `stopping` is
        /// `CleanState.runStopping`.
        init(run: SmartCleanRefreshRun, waitingForAuthentication: Bool, stopping: Bool) {
            let caption = SmartCleanRefreshRun.caption(run, waitingForAuthentication: waitingForAuthentication)
            self.init(processed: run.processedText, caption: stopping && !waitingForAuthentication ? PageCleanRunNotice.stopping : caption,
                      level: run.level, stopHeld: waitingForAuthentication || stopping)
        }
    }

    /// `phase`, `cards` (found groups, largest first) and the kept `lastScan` come from `OverviewCleanLists.source`, which already reads
    /// this session's scan or, after a relaunch, the last one kept for 7 days. `pills` maps each active catalogue group's id to its
    /// safety pill (D46). `failed` is `CleanState.scanFailed` (a scan error that was not a user stop, D38). `scan` is the running scan's
    /// place and count (`SmartCleanScanTracker.line`): the tile's caption and its white bar while it scans (D34). `waiting` is
    /// `SmartCleanStatus.isWaiting`: Scan was pressed while another scan or a clean ran, and starts when it ends (SN6). `cleaning` is
    /// Smart Clean's own Clean while it runs (D78): it wins over every other state. `cleanable` is this session's results
    /// (`SmartCleanMode.results`), which its Review can clean: the arrow then carries `Review and clean` (B13).
    init(phase: OverviewCleanLists.Phase, cards: [SmartCleanCard], lastScan: CleanLastScan?, pills: [String: String],
         failed: Bool = false, scan: SmartCleanScanLine? = nil, waiting: Bool = false, cleaning: Cleaning? = nil, cleanable: Bool = false,
         now: Date) {
        let age = lastScan.map { "scanned \($0.age(at: now))" }
        var smart = BoardTileContent(id: "smart-clean", label: "Smart Clean", glyph: .broom, width: .three,
                                     state: .neverScanned, target: .smartClean)
        smart.graphic = .go
        smart.barLane = true
        if let cleaning {
            // D78: a running Clean looks like the scan: what it has processed so far in white, its count and percent, the white bar,
            // and the whole tile is Stop, off while macOS's password dialog waits and once pressed. The groups keep their figures dimmed
            // until the report.
            let groups = Self.ordered(cards.map { (id: $0.id, bytes: $0.availableBytes, mark: $0.available.mark) })
            smart.graphic = .stop
            smart.target = cleaning.stopHeld ? nil : .smartCleanStop
            smart.state = .value(cleaning.processed)
            smart.caption = cleaning.caption
            smart.progress = cleaning.level
            tiles = [smart] + Self.children(groups, pills: pills, dimmed: true)
            foundBytes = groups.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
            return
        }
        if phase == .scanning {
            // The scanning draft: the arrow becomes Stop, the caption names the place and the count, a white bar fills (D34).
            smart.graphic = .stop
            smart.target = .smartCleanStop
            smart.caption = Self.scanningCaption(scan)
            smart.shortCaption = Self.scanningCaption(scan, place: false)
            smart.progress = scan.flatMap { $0.total > 0 ? min(1, Double($0.completed) / Double($0.total)) : nil } ?? 0
            // D35: a rescan keeps the last figures dimmed (filtered to the active catalogue); a first scan has none.
            let kept = Self.keptGroups(from: lastScan, activeIDs: pills)
            if !kept.isEmpty {
                let total = kept.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
                smart.state = .rescanning(CleanFigure.amount(total, mark: Self.mark(kept)))
                tiles = [smart] + Self.children(kept, pills: pills, dimmed: true)
                foundBytes = total
            } else {
                smart.state = .scanning
                tiles = [smart]
                foundBytes = nil
            }
            return
        }
        if failed {
            // D38: a failed scan shows on its own tile, keeping the last figure dimmed if any, with the orange triangle and "Scan failed".
            // Its arrow stays and opens the reason popover, with Scan Again and, while figures are kept, Review Last Scan (D151).
            smart.target = .reason
            let previous = cards.isEmpty ? Self.keptGroups(from: lastScan, activeIDs: pills)
                : Self.ordered(cards.map { (id: $0.id, bytes: $0.availableBytes, mark: $0.available.mark) })
            if !previous.isEmpty {
                let total = previous.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
                smart.state = .failed(CleanFigure.amount(total, mark: Self.mark(previous)))
                tiles = [smart] + Self.children(previous, pills: pills, dimmed: true)
                foundBytes = total
            } else {
                smart.state = .failed(nil)
                tiles = [smart]
                foundBytes = nil
            }
            return
        }
        if phase == .never {
            // D32 and the draft's never-scanned copy: "Scan this Mac" over the place count the scan names, read-only.
            smart.state = .value(Self.scanThisMac)
            smart.target = .smartCleanScan
            smart.caption = waiting ? Self.waitingToScan : "\(SmartCleanPlaces.placeCount) places · read-only"
            tiles = [smart]
            foundBytes = nil
            return
        }
        let groups = Self.ordered(cards.map { (id: $0.id, bytes: $0.availableBytes, mark: $0.available.mark) })
        let total = groups.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
        foundBytes = total
        guard total > 0 else {
            // D37: Smart Clean alone, "Nothing to clean".
            smart.state = .value(Self.nothing)
            smart.caption = age
            tiles = [smart]
            return
        }
        // P2 Tidy (owner, 2026-12-21, D250): `found` follows the figure as the Startup disk's `free` does, the caption keeps the age.
        smart.state = .value("\(CleanFigure.amount(total, mark: Self.mark(groups))) \(Self.found)")
        smart.valueTone = .cleanable
        smart.caption = age
        smart.segments = Self.segments(groups, total: total)
        // B13: this session's results say what to press, as 0.16.4's Overview did. A scan kept from before a relaunch keeps the bare
        // arrow: its Review lists figures and asks for a new scan before anything is cleaned.
        if cleanable { smart.graphic = .review(Self.reviewAndClean) }
        tiles = [smart] + Self.children(groups, pills: pills, dimmed: false)
    }

    typealias Group = (id: String, bytes: UInt64, mark: CleanSizeMark)

    private static let orderWithProjects = Dictionary(CleanCatalog.smartCards(projectsOn: true).enumerated().map { ($1.card.id, $0) },
                                                      uniquingKeysWith: { first, _ in first })
    private static let orderWithoutProjects = Dictionary(CleanCatalog.smartCards(projectsOn: false).enumerated().map { ($1.card.id, $0) },
                                                         uniquingKeysWith: { first, _ in first })

    /// Largest first; ties keep the catalogue's order (the spec's "CLEAN adds up"). Empty groups drop.
    static func ordered(_ groups: [Group]) -> [Group] {
        let order = ProjectsPageSwitch.isOn ? orderWithProjects : orderWithoutProjects
        return groups.filter { $0.bytes > 0 }.sorted {
            $0.bytes != $1.bytes ? $0.bytes > $1.bytes : (order[$0.id] ?? .max) < (order[$1.id] ?? .max)
        }
    }

    /// Kept groups from a previous scan, dropping any id no longer in the active catalogue.
    private static func keptGroups(from lastScan: CleanLastScan?, activeIDs: [String: String]) -> [Group] {
        guard let saved = lastScan?.cards else { return [] }
        let eligible = activeIDs.isEmpty ? saved : saved.filter { activeIDs[$0.id] != nil }
        return ordered(eligible.map { (id: $0.id, bytes: $0.found, mark: $0.foundMark ?? .exact) })
    }

    /// A sum is a floor when a part is, a ceiling when one is (`CleanSizeMark.combined`).
    static func mark(_ groups: [Group]) -> CleanSizeMark {
        CleanSizeMark.combined(groups.map(\.mark))
    }

    /// The green bar's parts (D56): each child's share of the found total, then More's, in the strip's order, so a part sits above the
    /// tile it stands for.
    static func segments(_ groups: [Group], total: UInt64) -> [Double] {
        guard total > 0 else { return [] }
        let rest = groups.dropFirst(childCount).reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
        let parts = groups.prefix(childCount).map(\.bytes) + (rest > 0 ? [rest] : [])
        return parts.map { Double($0) / Double(total) }
    }

    /// The four largest groups, then More with the rest's sum and count.
    private static func children(_ groups: [Group], pills: [String: String], dimmed: Bool) -> [BoardTileContent] {
        let shown = groups.prefix(childCount).map { group -> BoardTileContent in
            let figure = BoardFigure.written(group.bytes, mark: group.mark, width: .one)
            let name = CleanCatalog.cardNames[group.id] ?? group.id
            var tile = BoardTileContent(id: "clean-\(group.id)", label: CleanCatalog.boardNames[group.id] ?? name,
                                        glyph: .symbol(SmartCleanGroupSymbol.of(group.id)), width: .one,
                                        state: dimmed ? .rescanning(figure) : .value(figure), target: .cleanGroup(group.id))
            // D46: the catalogue's safety pill; a tool-run group's figure is a ceiling and says so after its unit (`2.1 MB max`, D55,
            // D250), since `up to · Downloads again` never fits a 1x caption.
            tile.caption = pills[group.id]
            tile.describeSize(group.bytes, mark: group.mark)
            tile.captionDot = !dimmed
            // VoiceOver says the group's whole name, not the board's short one (D51).
            tile.spokenLabel = name
            return tile
        }
        let rest = groups.dropFirst(childCount)
        guard !rest.isEmpty else { return Array(shown) }
        let bytes = rest.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
        let mark = Self.mark(Array(rest))
        let figure = BoardFigure.written(bytes, mark: mark, width: .one)
        var more = BoardTileContent(id: "clean-more", label: "More", glyph: .symbol("ellipsis"), width: .one,
                                    state: dimmed ? .rescanning(figure) : .value(figure), target: .cleanMore)
        more.describeSize(bytes, mark: mark)
        more.caption = "+\(rest.count) \(rest.count == 1 ? "group" : "groups")"
        more.captionDot = !dimmed
        return Array(shown) + [more]
    }

    /// `Scanning · Xcode · 21 of 54 places` (the scanning draft), `Scanning · 21 of 37 places` without the place, `Scanning…` before core's
    /// first count.
    static func scanningCaption(_ scan: SmartCleanScanLine?, place: Bool = true) -> String {
        guard let scan, scan.completed > 0 || scan.place != nil else { return BoardTileContent.scanning }
        return (["Scanning", place ? scan.place : nil, scan.count].compactMap { $0 }).joined(separator: " · ")
    }

    static let nothing = "Nothing to clean"
    /// The word after Smart Clean's total (`up to 13.6 MB found`), drawn at the unit's step (D250).
    static let found = "found"
    /// Smart Clean's words beside its arrow once this session's scan found something (B13): 0.16.4's Overview button.
    static let reviewAndClean = "Review and clean"
    /// A press that waits behind another scan or a clean (SN6; the scanning draft's "Waiting").
    static let waitingToScan = "Waiting to scan"
    static let scanThisMac = CleanStageCopy.idleTitle
}

// MARK: TOOLS

/// The TOOLS strip (D13): the features with a scan of their own, each with its own page; none is in Smart Clean's total. A tile is
/// listed only where its page is (`NavigationSections.listed`). Figures are each page's found total, as the sidebar keeps it for 7
/// days; the age joins the caption (D47).
struct BoardTools: Equatable {
    let tiles: [BoardTileContent]

    static let label = "Tools"

    /// One scan-backed page's standing: its live phase, the total kept with its finish time, and while it scans the entries its scan has
    /// checked so far (Large Files, Duplicates; nil for a scan that reports no count, or before its first).
    struct Found: Equatable {
        let page: PageFound
        let kept: CleanLastScan?
        var checked: UInt64? = nil
    }

    /// Docker's own standing (`DockerState.Phase`), reduced to what the tile shows.
    enum Docker: Equatable {
        case idle, scanning, failed
        case found(UInt64, runtime: String)
        /// Not installed, not running or remote: the page's own words (D36).
        case unavailable(String)
    }

    /// `dockerApp` is the bundle id of the app whose icon stands on Docker's tile (D12); nil draws the page's symbol.
    init(listed: [AppState.Screen], found: [AppState.Screen: Found], docker: Docker?, dockerApp: String? = nil, largeFilesFloor: String, now: Date) {
        var tiles: [BoardTileContent] = []
        for screen in BoardLayout.toolScreens where listed.contains(screen) {
            if screen == .docker {
                if let docker { tiles.append(Self.docker(docker, app: dockerApp)) }
                continue
            }
            var tile = BoardTileContent(id: screen.rawValue, label: screen.title, glyph: .symbol(screen.icon),
                                        width: BoardLayout.toolWidth(for: screen), state: .neverScanned, target: .screen(screen))
            let words = screen == .largeFiles ? "over \(largeFilesFloor)" : nil
            let freshKept = found[screen]?.kept.flatMap { $0.bytes > 0 && $0.standing(at: now) != .stale ? $0 : nil }
            switch found[screen]?.page ?? .notScanned {
            case .scanning:
                // D153: the scan's words and count as the caption, under the dimmed last figure (D35); no bar, since the code knows no
                // total, and no Stop, which the tool's sheet holds. A 1x tile falls back to the count alone (build line (1)).
                let count = found[screen]?.checked.flatMap { $0 > 0 ? $0 : nil }
                tile.caption = Self.scanningCaption(count.map(LargeFilesCopy.checked))
                tile.shortCaption = count.map(Self.checkedShort)
                if let kept = freshKept {
                    tile.state = .rescanning(BoardFigure.written(kept.bytes, mark: kept.mark, width: tile.width))
                    tile.describeSize(kept.bytes, mark: kept.mark)
                } else {
                    tile.state = .scanning
                }
            case .lost:
                // D38: a failed scan keeps the last fresh figure dimmed, if any, with the orange triangle and "Scan failed".
                tile.state = .failed(freshKept.map { BoardFigure.written($0.bytes, mark: $0.mark, width: tile.width) })
                if let kept = freshKept { tile.describeSize(kept.bytes, mark: kept.mark) }
                // D150: a click says why, with Scan Again, in a popover under the tile.
                tile.target = .reason
            case .stopped:
                // A scan the person stopped is no failure (D150): it keeps no result, so the tile is a door again, and says the scan
                // stopped, in the sheet's words (D251).
                tile.caption = Self.scanStopped
            case .found(let total):
                let age = found[screen]?.kept.map { $0.age(at: now) }
                if let total, total.bytes > 0 || total.mark == .atLeast || total.mark == .both {
                    tile.state = .value(BoardFigure.written(total.bytes, mark: total.mark, width: tile.width))
                    tile.describeSize(total.bytes, mark: total.mark)
                    tile.caption = Self.caption(words, age: age)
                    tile.shortCaption = words
                } else {
                    // A finished scan that found nothing says Smart Clean's words (D37), never `0 KB`. A floor (`0 KB+`, part unreadable)
                    // keeps its figure, since it does not say nothing is there.
                    tile.state = .nothing
                    tile.caption = Self.caption(BoardClean.nothing, age: age)
                    tile.shortCaption = BoardClean.nothing
                }
            case .notScanned:
                // Not scanned this session: the kept total while it is fresh, else a door that says where the tool stands (D251).
                let kept = found[screen]?.kept
                if let kept = freshKept {
                    tile.state = .value(BoardFigure.written(kept.bytes, mark: kept.mark, width: tile.width))
                    tile.describeSize(kept.bytes, mark: kept.mark)
                    tile.caption = Self.caption(words, age: kept.age(at: now))
                    tile.shortCaption = words
                } else if let kept, kept.standing(at: now) != .stale {
                    // A fresh scan that found nothing, kept at zero across a relaunch (`recordFound`): Smart Clean's words (D37), never
                    // `not scanned yet`.
                    tile.state = .nothing
                    tile.caption = Self.caption(BoardClean.nothing, age: kept.age(at: now))
                    tile.shortCaption = BoardClean.nothing
                } else if let kept {
                    // Older than 7 days: a door that says when the tool last ran, never that it never did (D251).
                    tile.caption = "\(Self.scanned) \(kept.age(at: now))"
                    tile.shortCaption = kept.age(at: now)
                } else {
                    tile.caption = Self.notScannedYet
                }
            }
            tiles.append(tile)
        }
        self.tiles = tiles
    }

    /// A 1x tile's scan caption (build line (1)): the count alone, `41,203 checked`, and from 100,000 on in the compact form the disk
    /// sheet's walk uses (`1.3M checked`), so a home's millions of entries still fit 84 pt (`999,999 checked` takes all of it).
    static func checkedShort(_ count: UInt64) -> String {
        guard count >= 100_000 else { return LargeFilesCopy.checked(count) }
        return "\(count.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))) checked"
    }

    /// `Scanning · 41,203 checked` (D153), or `Scanning…` for a scan that reports no count, or before its first.
    static func scanningCaption(_ checked: String?) -> String {
        checked.map { "Scanning · \($0)" } ?? BoardTileContent.scanning
    }

    /// `over 100 MB · 2 days ago` (D47): the tile's words, then how old the figure is.
    /// A door's words (D251), the sheets' own: a tool with no scan kept, one the person stopped, and the start of a stale scan's age.
    static let notScannedYet = "not scanned yet"
    static let scanStopped = "scan stopped"
    static let scanned = "scanned"

    static func caption(_ words: String?, age: String?) -> String? {
        let parts = [words, age].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func docker(_ docker: Docker, app: String?) -> BoardTileContent {
        let screen = AppState.Screen.docker
        let glyph: BoardTileContent.Glyph = app.map { .app(bundleID: $0, fallback: screen.icon) } ?? .symbol(screen.icon)
        var tile = BoardTileContent(id: screen.rawValue, label: screen.title, glyph: glyph, width: .one, state: .neverScanned,
                                    target: .screen(screen))
        switch docker {
        // Docker keeps no scan across a relaunch: its door says what its sheet says (D251).
        case .idle: tile.caption = Self.notScannedYet
        case .scanning: tile.state = .scanning
        case .failed:
            tile.state = .failed(nil)
            tile.target = .reason
        case .found(let bytes, let runtime) where bytes == 0:
            // As the other tools (D37): a scan that found nothing says so, never `0 KB`.
            tile.state = .nothing
            tile.caption = "\(BoardClean.nothing) · \(runtime)"
            tile.shortCaption = BoardClean.nothing
        case .found(let bytes, let runtime):
            tile.state = .value(CleanFigure.sizeText(bytes))
            tile.caption = runtime
        case .unavailable(let words): tile.state = .notInstalled(words)
        }
        return tile
    }
}

// MARK: APPS

/// The APPS strip (D13): Applications 2x with the installed count and Homebrew's updates, Login Items 1x with the items turned on.
struct BoardApps: Equatable {
    let tiles: [BoardTileContent]

    static let label = "Apps"

    /// A list read on its own: not read yet, failed, or its count.
    enum Count: Equatable {
        case reading, failed, count(Int)
    }

    /// `updates` is nil when Homebrew's outdated list is not read (no Homebrew, or not yet).
    init(installed: Count, updates: Int?, loginItemsOn: Count) {
        let apps = AppState.Screen.apps
        var applications = BoardTileContent(id: "applications", label: apps.title, glyph: .symbol(apps.icon), width: .two,
                                            state: .warming, target: .screen(.apps))
        switch installed {
        case .reading: break
        case .failed:
            // D150: `Unavailable` opens the list's own failure with Try Again.
            applications.state = .unavailable
            applications.target = .reason
        case .count(let count):
            applications.state = .value("\(count)")
            let noun = count == 1 ? "app" : "apps"
            applications.caption = updates.map { $0 > 0 ? "\(noun) · \($0) \($0 == 1 ? "update" : "updates")" : noun } ?? noun
        }
        let login = AppState.Screen.loginItems
        var items = BoardTileContent(id: "login-items", label: login.title, glyph: .symbol(login.icon), width: .one, state: .warming,
                                     target: .screen(.loginItems))
        switch loginItemsOn {
        case .reading: break
        case .failed:
            items.state = .unavailable
            items.target = .reason
        case .count(let count):
            items.state = .value("\(count)")
            // The sheet's words (D242): the figure counts background items too, so it is not only what opens at login.
            items.caption = LoginItemsCopy.itemsOn(count)
        }
        tiles = [applications, items]
    }
}

// MARK: AGENTS

/// The AGENTS strip (D13, D48): one 2x limit tile per tool account with a limit source, then one 1x tile per live session, most CPU
/// first (`AgentSessions.tileOrder`), the rest in a More. Claude's limit comes only while the board is on (D128, D141):
/// `AppState.boardLimits` leaves it out otherwise. A tool with no limit source shows its sessions only.
struct BoardAgents: Equatable {
    let tiles: [BoardTileContent]

    static let label = "Agents"
    /// Sessions shown before More takes the rest.
    static let sessionCount = 3

    /// A tool's limit as the board reads it: its shortest window, or no reading.
    struct Limit: Equatable {
        let tool: AgentTool
        /// Account discriminator when more than one account shares a tool (D48); nil for a single account.
        var account: String? = nil
        /// `5-hour`; nil when the tool's limits could not be read or are still waiting.
        let window: String?
        let percentLeft: Int
        let share: Double
        /// True while the limit source is waiting for its first reading, rather than unavailable.
        var waiting = false
        /// The reset's clock time (`15:30`, `Mon 09:00`); nil when only the time left is known.
        var resets: String? = nil
        /// The projected run-out's clock time when it comes before the reset (`LimitHistory.runOut`); nil without a projection.
        var runsOut: String? = nil
        var age: String?
        var removable = false
        var note: String?
        var offerHidesHints: Bool?
        var missingReading = false

        /// D136: the window in lower case and the time, `of 5-hour limit left · resets 15:30` or `· out ~13:50`.
        var caption: String? {
            guard let window else { return nil }
            let time = runsOut.map { " · out ~\($0)" } ?? resets.map { " · resets \($0)" } ?? ""
            return windowWords(window) + time
        }

        /// What the caption falls back to where the time does not fit: the window alone.
        var shortCaption: String? { window.map(windowWords) }

        private func windowWords(_ window: String) -> String { "of \(window.lowercased()) limit left" }
    }

    /// A live session: its tool, its folder's name and its CPU as a percent of one core (nil while unmeasured).
    struct Session: Equatable {
        let id: String
        let tool: AgentTool
        let label: String
        let cpu: Double?
    }

    static func limitTiles(_ limits: [Limit], tab: Bool) -> [BoardTileContent] {
        var seenLimitIDs: [String: Int] = [:]
        return limits.map { limit -> BoardTileContent in
            let baseID = "limit-\(limit.tool.rawValue)" + (limit.account.map { "-\($0)" } ?? "")
            let count = seenLimitIDs[baseID, default: 0]
            seenLimitIDs[baseID] = count + 1
            let key = count == 0 ? baseID : "\(baseID)-\(count)"
            let id = tab ? key + "-" + (limit.window ?? "source") : key
            let label = limit.account.map { "\(limit.tool.displayName) (\($0))" } ?? limit.tool.displayName
            // An unreadable limit opens its reason (D150); the menu bar popover keeps its Agents page (`MenuBarBoard.agentTiles`).
            var tile = BoardTileContent(id: id, label: label, glyph: .tool(limit.tool), width: .two,
                                        state: limit.waiting ? .warming : .unavailable, target: limit.waiting ? .screen(.agents) : .reason)
            tile.labelMayCut = limit.account != nil
            tile.limit = limit
            tile.barLane = true
            if limit.offerHidesHints != nil {
                tile.state = .notInstalled("Show limits")
                tile.target = .screen(.agents)
            } else if limit.window != nil {
                tile.lowLimit = tab && limit.share <= AttentionRules.lowLimit / 100
                tile.state = .value("\(limit.percentLeft)%")
                tile.target = .screen(.agents)
                // Beside the value, in the released popover, only the window's words fit.
                if BoardLayout.limitCaptionUnder {
                    tile.caption = limit.caption
                    tile.shortCaption = limit.shortCaption
                } else if let window = limit.window {
                    tile.caption = "of \(window) limit left"
                }
                tile.graphic = .bar(limit.share)
            }
            return tile
        }
    }

    init(limits: [Limit], sessions: [Session]) {
        var tiles = Self.limitTiles(limits, tab: false)
        let ranked = AgentSessions.tileOrder(sessions, cpu: \.cpu, id: \.id)
        let shown = ranked.count > Self.sessionCount + 1 ? Array(ranked.prefix(Self.sessionCount)) : ranked
        tiles += shown.map { session in
            var tile = BoardTileContent(id: "session-\(session.id)", label: session.label, glyph: .tool(session.tool), width: .one,
                                        state: .warming, target: .session(session.id))
            tile.labelMayCut = true
            // The glyph alone shows the tool, so VoiceOver says its name.
            tile.spokenLabel = "\(session.tool.displayName), \(session.label)"
            if let cpu = session.cpu {
                tile.state = .value(ResourceFormat.decimal(cpu / 100, digits: 1))
                tile.caption = "cores"
            }
            return tile
        }
        let rest = ranked.count - shown.count
        if rest > 0 {
            var more = BoardTileContent(id: "sessions-more", label: "More", glyph: .symbol("ellipsis"), width: .one, state: .value("+\(rest)"),
                                        target: .screen(.agents))
            more.caption = "sessions"
            tiles.append(more)
        }
        if tiles.isEmpty {
            var none = BoardTileContent(id: "agents-none", label: AppState.Screen.agents.title, glyph: .symbol(AppState.Screen.agents.icon),
                                        width: .two, state: .value("0"), target: .screen(.agents))
            none.caption = LookAgentsStatus.noAgents
            tiles = [none]
        }
        self.tiles = tiles
    }
}

// MARK: Top bar chip

/// The top bar's warning chip (D45): the `diskFull` alert's words while that alert would fire, from the same capacity reading as the
/// Startup disk tile (`StorageState.usedBytes`). Turned off in Settings › Alerts, no chip.
enum BoardChip {
    static func diskFull(used: UInt64?, total: UInt64?, alertOn: Bool, level: Int?) -> String? {
        guard alertOn, let used, let total, total > 0, let spec = AlertKind.diskFull.level else { return nil }
        return Double(used) / Double(total) * 100 >= Double(spec.clamped(level ?? spec.standard)) ? AlertKind.diskFull.title : nil
    }
}
