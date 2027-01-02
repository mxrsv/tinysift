import Foundation

// The board's strips after SYSTEM (spec 2026-12-13-widget-board, build step 2; D13, D15, D17, D32, D35 to D37, D45 to D48), and the top
// bar's disk chip. Logic only: each strip is derived from plain values the window already holds, so a scene and a check feed the same
// derivation the window does. Every figure is one the code already produces, in its unit; no figure yet is a state, never a number.
//
// Public API
//   BoardClean(phase:cards:lastScan:pills:now:)      Smart Clean, 240 pt: the found total, its bar and its arrow
//   BoardTools(...)                                  Projects, Large Files, Duplicates, Docker, Browsers: CLEAN's tiles with a scan of their own
//   BoardApps(installed:updates:loginItemsOn:)       Applications 2x, Login Items 1x
//   BoardAgents(limits:)                             each tool account's limit
//   BoardChip.diskFull(...)                          the chip's words while the `diskFull` alert would fire (D45)

/// What a tile opens. Until each sheet is designed, a tile opens the page that holds the same thing (step 2).
enum BoardTarget: Equatable, Sendable {
    case screen(AppState.Screen)
    /// Smart Clean's Review sheet, at its top (D30).
    case smartClean
    /// Smart Clean's scan, from a tile that says `Scan this Mac` (never scanned, or a result older than 7 days): what it says is what
    /// it does. It opens the Smart Clean sheet and scans there; while the first scan's Full Disk Access question stands, the sheet asks it
    /// first.
    case smartCleanScan
    /// Stops Smart Clean's running scan, from its tile's Stop (D34, the scanning draft). Read-only: stopping changes nothing.
    case smartCleanStop
    /// A SYSTEM tile's popover, under the tile (D27).
    case popover(BoardPopoverKind)
    /// A Monitor tile's own popover, under the tile (D363).
    case detail(BoardMonitorDetail)
    /// The disk's sheet (D31): the Disk tile and the disk chip.
    case diskSheet
    /// The Applications sheet on its Leftovers list.
    case leftovers
    /// The Trash tile's Empty Trash: its confirmation first (D275).
    case emptyTrash
    /// The Full Disk Access guide, from a Trash tile macOS refuses (D274).
    case trashAccess
    /// A failed or unavailable tile's reason popover, under the tile (D150, D151; `AppState.boardReason(for:)`): never D68's toast.
    case reason
}

// MARK: CLEAN

/// Smart Clean's tile, first in the CLEAN strip (D273, D295): the found total, one green bar of its groups and the
/// arrow to its Review, which lists every group.
struct BoardClean: Equatable {
    var smart: BoardTileContent
    /// The sum of every found group: Smart Clean's value.
    let foundBytes: UInt64?
    /// How old the scan is (`scanned 2 days ago`); nil with no scan kept.
    let age: String?

    /// The found figure without the tile's word after it (`39.92 GB`, `up to 13.6 MB`), for a line that says `found` itself; nil while there
    /// is no total to clean. After a Clean it is what is left, whatever the tile leads with (D272).
    private(set) var foundAmount: String?

    /// The groups with a part of their own in the green bar; the rest share one.
    static let segmentCount = 4

    /// Smart Clean's own Clean while it runs (D78): what it has processed so far, `Cleaning… 3 of 12 · 25%`, the meter's level, and
    /// whether Stop is off, with the caption saying why: macOS's password dialog holds the run, or Stop was pressed and the run has not
    /// ended yet (`Stopping…`).
    struct Cleaning: Equatable {
        let processed: String
        let caption: String
        let level: Double
        let stopHeld: Bool
        /// The sheet lists this run's groups (`SmartCleanRunList`), so the tile beside its Stop opens it (D315).
        var listed = false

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
    /// (`SmartCleanMode.results`), which its Review can clean: the caption then says `Review and clean` (B13, D260).
    /// `heldTicks`: a scheduled scan ticked nothing yet and holds what opening the Review will tick (`CleanState.holdsUnshownStart`).
    /// `locked`: these results cannot be cleaned as they stand (`CleanState.locksCleanTile`), so the tile does not stand out.
    /// `freed` is what Smart Clean's own last Clean deleted for good (`BoardFreed.of`).
    /// `places` is what a scan names now, less the groups turned off.
    /// `list` is the running scan's groups (`SmartCleanScanList.of`): what they hold so far is a first scan's figure.
    /// `held` is what open apps hold back of this session's scan (`FoundMore.heldBytes`): part of the total beside the groups, never without
    /// one listed, one that counts only once ticked included. A kept scan has its own (`CleanLastScan.held`).
    init(phase: OverviewCleanLists.Phase, cards: [SmartCleanCard], lastScan: CleanLastScan?, pills: [String: String],
         failed: Bool = false, scan: SmartCleanScanLine? = nil, waiting: Bool = false, cleaning: Cleaning? = nil, cleanable: Bool = false,
         heldTicks: Bool = false, locked: Bool = false, freed: BoardFreed? = nil, list: SmartCleanScanList? = nil,
         places: Int = SmartCleanPlaces.placeCount, held: UInt64 = 0, now: Date) {
        age = lastScan.map { "scanned \($0.age(at: now))" }
        var smart = BoardTileContent(id: Self.smartCleanID, label: "Smart Clean", glyph: .broom, width: .two,
                                     state: .neverScanned, target: .smartClean)
        smart.graphic = .go
        smart.barLane = true
        if let cleaning {
            // D78: a running Clean looks like the scan: what it has processed so far in white, its count and percent, the white bar,
            // and the round button is Stop (D265), off while macOS's password dialog waits and once pressed.
            let groups = Self.ordered(cards.map { (id: $0.id, bytes: $0.foundBytes, mark: $0.foundMark) })
            smart.graphic = .stop
            // D315: beside Stop the tile opens the sheet, and while Stop is held all of it does.
            smart.target = cleaning.stopHeld ? (cleaning.listed ? .smartClean : nil) : .smartCleanStop
            if cleaning.listed, !cleaning.stopHeld { smart.faceTarget = .smartClean }
            smart.state = .value(cleaning.processed)
            smart.caption = cleaning.caption
            smart.progress = cleaning.level
            self.smart = smart
            foundBytes = groups.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
            return
        }
        if phase == .scanning {
            // The scanning draft: the arrow becomes Stop, the caption names the place and the count, a white bar fills (D34).
            smart.graphic = .stop
            smart.target = .smartCleanStop
            smart.faceTarget = .smartClean
            smart.caption = Self.scanningCaption(scan)
            smart.middleCaption = Self.scanningPlace(scan)
            smart.shortCaption = Self.scanningCaption(scan, place: false)
            smart.progress = scan.flatMap { $0.total > 0 ? min(1, Double($0.completed) / Double($0.total)) : nil } ?? 0
            // D35: a rescan keeps the last figures dimmed (filtered to the active catalogue); a first scan has none.
            let kept = Self.keptGroups(from: lastScan, activeIDs: pills)
            if !kept.isEmpty {
                let total = Self.total(kept, held: Self.keptHeld(lastScan))
                smart.state = .rescanning(CleanFigure.amount(total, mark: Self.mark(kept)))
                self.smart = smart
                foundBytes = total
            } else {
                smart.state = list?.figure.map { .rescanning($0) } ?? .scanning
                smart.soFar = list?.figure != nil
                smart.spokenFigure = list?.figure.map(CleanSizeMark.spoken(written:))
                self.smart = smart
                foundBytes = nil
            }
            return
        }
        if failed {
            // D38: a failed scan shows on its own tile, keeping the last figure dimmed if any, with the orange triangle and "Scan failed".
            // Its arrow stays and opens the reason popover, with Scan Again and, while figures are kept, Review Last Scan (D151).
            smart.target = .reason
            let previous = cards.isEmpty ? Self.keptGroups(from: lastScan, activeIDs: pills)
                : Self.ordered(cards.map { (id: $0.id, bytes: $0.foundBytes, mark: $0.foundMark) })
            if !previous.isEmpty {
                let total = Self.total(previous, held: cards.isEmpty ? Self.keptHeld(lastScan) : held)
                smart.state = .failed(CleanFigure.amount(total, mark: Self.mark(previous)))
                self.smart = smart
                foundBytes = total
            } else {
                smart.state = .failed(nil)
                self.smart = smart
                foundBytes = nil
            }
            return
        }
        if phase == .never {
            // D32 and the draft's never-scanned copy: "Scan this Mac" over the place count the scan names, read-only.
            smart.state = .value(Self.scanThisMac)
            smart.target = .smartCleanScan
            smart.caption = waiting ? Self.waitingToScan : "\(places) places · read-only"
            self.smart = smart
            foundBytes = nil
            return
        }
        let groups = Self.ordered(cards.map { (id: $0.id, bytes: $0.foundBytes, mark: $0.foundMark) })
        let heldBeside = cards.isEmpty ? 0 : held
        let total = Self.total(groups, held: heldBeside)
        foundBytes = total
        let fromLastScan = !cleanable && lastScan != nil
        let amount = CleanFigure.amount(total, mark: Self.mark(groups))
        if total > 0 { foundAmount = amount }
        if let freed, freed.bytes == 0 {
            // D276: a Clean that only moved things to the Trash freed nothing yet, so its figure is never green.
            smart.state = .value("\(CleanFigure.amount(freed.moved, mark: .exact)) \(Self.moved)")
            smart.emphasis = .done
            smart.caption = Self.toTheTrash
            self.smart = smart
            return
        }
        if let freed {
            // D272: after a Clean the tile leads with what it freed, then what is left, so the rest never reads as a Clean that failed.
            smart.state = .value("\(CleanFigure.amount(freed.bytes, mark: freed.mark)) \(BoardResult.freedWord)")
            smart.valueTone = .cleanable
            smart.emphasis = .done
            smart.caption = total > 0 ? "\(amount) \(Self.leftToReview)" : Self.nothingLeft
            smart.shortCaption = total > 0 ? "\(amount) \(Self.left)" : nil
            // D276: what it moved still takes space, which matters before what is left.
            if freed.moved > 0 {
                smart.caption = "\(CleanFigure.amount(freed.moved, mark: .exact)) \(Self.inTheTrash)"
                smart.shortCaption = nil
            }
            self.smart = smart
            return
        }
        guard total > 0 else {
            // D37: Smart Clean alone, "Nothing to clean".
            smart.state = .value(Self.nothing)
            smart.caption = age
            if fromLastScan { Self.showLastScan(&smart, lastScan, waiting: waiting, now: now) }
            self.smart = smart
            return
        }
        // P2 Tidy (owner, 2026-12-21, D250): `found` follows the figure as the Startup disk's `free` does, the caption keeps the age.
        smart.state = .value("\(amount) \(Self.found)")
        smart.valueTone = .cleanable
        smart.caption = age
        let ready = Self.ready(cards)
        let bar = Self.segments(cards, held: heldBeside, total: total)
        smart.segments = bar.shares
        smart.solidSegments = bar.solid
        smart.detail = .rows(groups.prefix(BoardGrid.detailRows).map { group in
            BoardTileContent.Row(symbol: SmartCleanGroupSymbol.of(group.id), name: CleanCatalog.cardNames[group.id] ?? group.id,
                                 amount: CleanFigure.sizeText(group.bytes), spoken: CleanFigure(bytes: group.bytes, mark: group.mark).spoken)
        })
        let sinceScan = lastScan?.age(at: now)
        // A measured total needs no word: the caption says what is ready, or the way on (D366). Any other keeps how sure it is.
        let mark = Self.mark(groups)
        let large = cleanable && mark == .exact ? ready.map { "\($0) \(Self.readyToClean)" } ?? Self.reviewAndClean
            : [Self.foundWords(mark), cleanable ? ready.map { "\($0) ready" } ?? Self.reviewAndClean.lowercased() : sinceScan]
                .compactMap { $0 }.joined(separator: " · ")
        smart.largeWords = .init(figure: CleanFigure.sizeText(total), caption: large)
        // B13, D260: this session's results say what the arrow does, in the caption, since the words do not fit beside it. A scan kept
        // from before a relaunch says its age alone: its Review lists figures and asks for a new scan before anything is cleaned.
        if cleanable {
            // The second figure, while something is ticked: what the total holds beside it is not ready.
            let words = ready.map { "\($0) \(Self.readyToClean)" } ?? Self.reviewAndClean
            smart.caption = BoardTools.caption(words, age: lastScan?.age(at: now))
            smart.shortCaption = words
            // D271: it stands out only while its Review has something ticked, so an untouched leftover never asks for attention.
            if !locked, heldTicks || cards.contains(where: { $0.selectedBytes > 0 }) { smart.emphasis = .ready }
        } else if fromLastScan {
            Self.showLastScan(&smart, lastScan, waiting: waiting, now: now)
        }
        self.smart = smart
    }

    /// D353: a scan from before this launch is gray, says when it ran, and its round button scans again; a click beside it opens its list.
    private static func showLastScan(_ smart: inout BoardTileContent, _ scan: CleanLastScan?, waiting: Bool, now: Date) {
        guard let age = scan?.age(at: now) else { return }
        smart.fromLastScan = true
        // Nothing is ready to clean before a new scan: the bar is one gray.
        smart.solidSegments = nil
        smart.captionDates = !waiting
        smart.caption = waiting ? waitingToScan : age
        smart.shortCaption = nil
        if !waiting {
            smart.graphic = .rescan
            smart.target = .smartCleanScan
            smart.faceTarget = .smartClean
        }
    }

    typealias Group = (id: String, bytes: UInt64, mark: CleanSizeMark)

    /// Largest first; ties keep the catalogue's order (the spec's "CLEAN adds up"). Empty groups drop. Projects in use come last
    /// whatever is ticked of them (`SmartCleanCard.isInUse`). The cards the Projects page takes out leave the order of the rest as it is.
    static func ordered(_ groups: [Group]) -> [Group] {
        let order = Dictionary(CleanCatalog.smartCards(projectsOn: false).enumerated().map { ($1.card.id, $0) },
                               uniquingKeysWith: { first, _ in first })
        // A group whose figure comes and goes with its tick keeps its place under one.
        let rank = { (id: String) -> Int in id == CleanCatalog.recentProjectsID ? 2 : FoundMore.countsOnlyTicks(id) ? 1 : 0 }
        return groups.filter { $0.bytes > 0 }.sorted {
            if rank($0.id) != rank($1.id) { return rank($0.id) < rank($1.id) }
            return $0.bytes != $1.bytes ? $0.bytes > $1.bytes : (order[$0.id] ?? .max) < (order[$1.id] ?? .max)
        }
    }

    private static func total(_ groups: [Group], held: UInt64) -> UInt64 {
        groups.reduce(held) { $0.saturatingAdd($1.bytes) }
    }

    /// What open apps held at the last scan, part of the total.
    private static func keptHeld(_ lastScan: CleanLastScan?) -> UInt64 { lastScan?.held ?? 0 }

    /// `2.8 GB`: what is ticked now; nil while nothing is.
    private static func ready(_ cards: [SmartCleanCard]) -> String? {
        let ticked = cards.filter { $0.selectedBytes > 0 }
        guard !ticked.isEmpty else { return nil }
        return CleanFigure.amount(ticked.reduce(UInt64(0)) { $0.saturatingAdd($1.selectedBytes) }, mark: CleanSizeMark.combined(ticked.map(\.selected.mark)))
    }

    /// The bar: what is ticked as one solid part, then what is not, the largest `segmentCount` parts and the
    /// rest as one, faded.
    static func segments(_ cards: [SmartCleanCard], held: UInt64, total: UInt64) -> (shares: [Double], solid: Int) {
        let ticked = cards.reduce(UInt64(0)) { $0.saturatingAdd(min($1.selectedBytes, $1.foundBytes)) }
        let left = (cards.map { $0.foundBytes - min($0.selectedBytes, $0.foundBytes) } + [held]).filter { $0 > 0 }.sorted(by: >)
        let faded = segments(left.map { (id: "", bytes: $0, mark: .exact) }, total: total)
        guard ticked > 0, total > 0 else { return (faded, 0) }
        return ([Double(ticked) / Double(total)] + faded, 1)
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

    /// The green bar's parts (D56): the four largest groups' shares of the found total, then the rest's as one.
    static func segments(_ groups: [Group], total: UInt64) -> [Double] {
        guard total > 0 else { return [] }
        let rest = groups.dropFirst(segmentCount).reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
        let parts = groups.prefix(segmentCount).map(\.bytes) + (rest > 0 ? [rest] : [])
        return parts.map { Double($0) / Double(total) }
    }

    /// `Scanning · Xcode · 21 of 54 places` (the scanning draft), `Scanning · 21 of 37 places` without the place, `Scanning…` before core's
    /// first count.
    static func scanningCaption(_ scan: SmartCleanScanLine?, place: Bool = true) -> String {
        guard let scan, scan.completed > 0 || scan.place != nil else { return BoardTileContent.scanning }
        return (["Scanning", place ? scan.place : nil, scan.count].compactMap { $0 }).joined(separator: " · ")
    }

    /// `Xcode · 21 of 54`: the place and the count without their words, where the full line does not fit the tile, whose Stop and bar already
    /// say it scans.
    static func scanningPlace(_ scan: SmartCleanScanLine?) -> String? {
        guard let scan, let place = scan.place else { return nil }
        return "\(place) · \(scan.completed) of \(scan.total)"
    }

    /// After the ticked amount (`2.8 GB ready to clean`).
    static let readyToClean = "ready to clean"
    static let nothing = "Nothing to clean"
    /// The word after Smart Clean's total (`up to 13.6 MB found`), drawn at the unit's step (D250).
    static let found = "found"
    /// A large tile's, under a number that stands alone (D350).
    static func foundWords(_ mark: CleanSizeMark) -> String {
        switch mark {
        case .exact: found
        case .atLeast: "found at least"
        case .upTo: "found at most"
        case .both: "found, estimated"
        }
    }

    /// The caption after a Clean (D272): what its scan still lists.
    static let leftToReview = "left to review"
    static let left = "left"
    static let nothingLeft = "Nothing left to clean"
    /// After a Clean that moved things to the Trash (D276).
    static let moved = "moved"
    static let toTheTrash = "to the Trash"
    static let inTheTrash = "in the Trash"
    static let smartCleanID = "smart-clean"

    /// Smart Clean's caption once this session's scan found something (B13, D260): 0.16.4's Overview button.
    static let reviewAndClean = "Review and clean"
    /// A press that waits behind another scan or a clean (SN6; the scanning draft's "Waiting").
    static let waitingToScan = "Waiting to scan"
    static let scanThisMac = CleanStageCopy.idleTitle
}

// MARK: CLEAN's tools

/// The features with a scan of their own (D13), each with its own page. Smart Clean's total counts part of two of them too: Projects'
/// idle build output, and Browsers' caches and offline data. They stand in the CLEAN strip after Smart Clean (D295). A tile is listed
/// only where its page is (`NavigationSections.listed`). Figures are each page's found total, as the sidebar keeps it for 7 days; the
/// age joins the caption (D47).
struct BoardTools: Equatable {
    var tiles: [BoardTileContent]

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

    /// `dockerApp` is the bundle id of the app whose icon stands on Docker's tile (D12); nil draws the page's symbol. `runs`: the tools at
    /// work now (`AppState.boardRuns`), whose tiles say so in place of their standing (D290). `marks`: what a tool's last scan found, as icons (D366).
    init(listed: [AppState.Screen], found: [AppState.Screen: Found], docker: Docker?, dockerApp: String? = nil, largeFilesFloor: String,
         runs: [AppState.Screen: BoardRun] = [:], marks: [AppState.Screen: BoardTileMarks] = [:], now: Date) {
        var tiles: [BoardTileContent] = []
        /// What each tile's figure stands for, by tile (D292).
        var sizes: [String: UInt64] = [:]
        for screen in BoardLayout.toolScreens where listed.contains(screen) {
            if screen == .docker {
                if var tile = docker.map({ Self.docker($0, app: dockerApp) }) {
                    tile.barLane = true
                    if let run = runs[screen] { tile.show(run, target: .screen(screen)) }
                    tiles.append(tile)
                }
                if case .found(let bytes, _)? = docker { sizes[screen.rawValue] = bytes }
                continue
            }
            var tile = BoardTileContent(id: screen.rawValue, label: screen.title, glyph: .symbol(screen.icon),
                                        width: BoardLayout.toolWidth(for: screen, listed: listed), state: .neverScanned, target: .screen(screen))
            tile.marks = marks[screen]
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
                tile.caption = Self.door(Self.scanStopped)
            case .needsAccess:
                // The scan found nothing and macOS kept a browser from it (D332): a door again, whose sheet asks for the permission, never `Nothing to clean`.
                tile.caption = Self.door(Self.needsAccess)
            case .found(let total):
                let age = found[screen]?.kept.map { $0.age(at: now) }
                if let total, total.bytes > 0 || total.mark == .atLeast || total.mark == .both {
                    tile.state = .value(BoardFigure.written(total.bytes, mark: total.mark, width: tile.width))
                    tile.describeSize(total.bytes, mark: total.mark)
                    sizes[tile.id] = total.bytes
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
                    sizes[tile.id] = kept.bytes
                    // D353: not this launch's scan, so its age is the caption, after a clock.
                    tile.fromLastScan = true
                    tile.captionDates = true
                    tile.caption = kept.age(at: now)
                } else if let kept {
                    // Older than 7 days, or a kept scan that found nothing (D353: what was clean then may not be now): a door that says when the tool last ran, never that it never did (D251).
                    tile.caption = Self.door("\(Self.scanned) \(kept.age(at: now))")
                    tile.shortCaption = kept.age(at: now)
                } else {
                    tile.caption = Self.door(Self.notScannedYet)
                }
            }
            tile.barLane = true
            if let run = runs[screen] { tile.show(run, target: .screen(screen)) }
            tiles.append(tile)
        }
        let shares = FoundFill.shares(of: sizes)
        // A tool at work stays gray, as one that scans does (D290, D292).
        for index in tiles.indices where !tiles[index].dimmed { tiles[index].foundFill = shares[tiles[index].id] }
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
    static let needsAccess = "needs access"
    static let scanned = "scanned"
    /// Alone on its tile's caption line, where every other state starts with a capital (D366).
    static func door(_ words: String) -> String { words.prefix(1).uppercased() + words.dropFirst() }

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
        case .idle: tile.caption = Self.door(Self.notScannedYet)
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

/// The APPS strip (D13): Applications 2x with the installed count and the updates ready, Login Items 1x with the items turned on.
struct BoardApps: Equatable {
    let tiles: [BoardTileContent]
    /// Leftovers, after the tab's own tiles (D310).
    let manage: [BoardTileContent]

    static let applicationsID = "applications"
    /// The Applications tile's caption when an app's name does not fit.
    static let updating = "Updating…"
    static let installing = "Installing…"

    /// A list read on its own: not read yet, failed, or its count.
    enum Count: Equatable {
        case reading, failed, count(Int)
    }

    /// Homebrew changes apps now: `3 of 11`, `Updating Slack…` and how far it is. No count or level for one app.
    struct Run: Equatable {
        var count: String?
        let caption: String
        var level: Double?
        var short = BoardApps.updating
    }

    /// The updates ready from every source, as the Updates tile says them.
    enum Updates: Equatable {
        case reading, failed, unchecked, count(Int)
    }

    /// `updates` is nil until a source was read. `run` shows over all of it, so a run whose
    /// sheet is closed is still on the board (spec 2026-12-24-waiting-states).
    /// `outdated` is the same count for the Updates tile, which only the Apps tab has.
    /// `partly`: a source was not asked yet or did not answer, so a count is the least there is and says so (`8+`).
    /// `updateMarks`: the apps that have one, for the Updates tile (D366).
    init(installed: Count, updates: Int?, loginItemsOn: Count, run: Run? = nil, outdated: Updates = .reading, partly: Bool = false,
         updateMarks: BoardTileMarks? = nil, leftovers: Leftovers = Leftovers()) {
        let apps = AppState.Screen.apps
        var applications = BoardTileContent(id: Self.applicationsID, label: apps.title, glyph: .symbol(apps.icon), width: .two,
                                            state: .warming, target: .screen(.apps))
        switch installed {
        case .reading: break
        case .failed:
            // D150: `Unavailable` opens the list's own failure with Try Again.
            applications.state = .unavailable
            applications.target = .reason
        case .count(let count):
            let noun = count == 1 ? "app" : "apps"
            let more = partly ? CleanSizeMark.trailMark : ""
            let waiting = updates.flatMap { $0 > 0 ? "\($0)\(more) \($0 == 1 && !partly ? "update" : "updates")" : nil }
            // D311: the figure says what it counts, and the caption only what it adds.
            applications.state = .value("\(count) \(noun)")
            applications.caption = waiting
            applications.captionSaidBy = Self.updatesID
        }
        // A run's bar comes and goes: the strip keeps its room, so no value moves.
        applications.barLane = true
        if let run {
            if let count = run.count { applications.state = .value(count) }
            applications.caption = run.caption
            applications.captionSaidBy = nil
            applications.shortCaption = run.short
            applications.target = .screen(.apps)
            applications.progress = run.level
            applications.barLane = true
            // A list not read yet has no value to stand over the caption.
            if run.count == nil, applications.figure == nil { applications.state = .value(run.short) }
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
            // Items on, not apps that open at login: the count holds background items too (D242).
            items.state = .value("\(count) \(BoardFigure.on)")
        }
        tiles = [applications, Self.updatesTile(outdated, partly: partly, marks: updateMarks), items]
        manage = [Self.leftoversTile(leftovers)]
    }

    /// The updates ready from any source, on the Apps tab; it opens the Applications sheet, which lists them and says why a check failed.
    private static func updatesTile(_ outdated: Updates, partly: Bool, marks: BoardTileMarks?) -> BoardTileContent {
        var tile = BoardTileContent(id: updatesID, label: "Updates", glyph: .symbol("arrow.down.circle"), width: .one, state: .warming,
                                    target: .screen(.apps))
        switch outdated {
        case .reading: break
        case .failed: tile.state = .unavailable
        // A door: the sources are asked when the sheet opens, never in the background.
        case .unchecked:
            tile.state = .neverScanned
            tile.caption = notCheckedYet
        case .count(0): tile.state = .value(upToDate)
        case .count(let count) where partly:
            tile.state = .value("\(count)\(CleanSizeMark.trailMark) \(BoardFigure.ready)")
            tile.spokenFigure = "at least \(count) \(BoardFigure.ready)"
        case .count(let count): tile.state = .value("\(count) \(BoardFigure.ready)")
        }
        tile.marks = marks
        return tile
    }

    static let updatesID = "updates"
    static let upToDate = "Up to date"
    static let notCheckedYet = "Not checked yet"

    /// Where the Leftovers list stands. The sheet forgets its list when it closes, so the tile reads the total kept of the last scan.
    struct Leftovers: Equatable {
        /// This launch's scan: no app left anything, some did, or nothing was found without Full Disk Access.
        enum Listed: Equatable { case nothing, apps, needsAccess }

        var kept: CleanLastScan?
        var listed: Listed?
        var now = Date()
    }

    static let leftoversID = "leftovers"
    static let ofRemovedApps = "of removed apps"
    static let noLeftovers = "No leftovers"
    /// How long this launch's figure is current; after it the tile says how old it is, as for a scan from before this launch.
    private static let currentFor: TimeInterval = 86_400

    /// What the last scan found that a tick could take, for 7 days; else a door that says where the list stands (D251).
    private static func leftoversTile(_ leftovers: Leftovers) -> BoardTileContent {
        var tile = BoardTileContent(id: leftoversID, label: "Leftovers", glyph: .symbol("shippingbox"), width: .one, state: .neverScanned,
                                    target: .leftovers)
        let now = leftovers.now
        guard let kept = leftovers.kept else {
            tile.caption = BoardTools.door(leftovers.listed == .needsAccess ? BoardTools.needsAccess : BoardTools.notScannedYet)
            return tile
        }
        let age = kept.age(at: now)
        let isCurrent = leftovers.listed != nil && now.timeIntervalSince(kept.finishedAt) < currentFor
        // D353: a zero from before this launch, or over a day old, may no longer be true: more files reach 14 days each day.
        if kept.standing(at: now) == .stale || (kept.bytes == 0 && !isCurrent) {
            tile.caption = BoardTools.door("\(BoardTools.scanned) \(age)")
            tile.shortCaption = age
            return tile
        }
        // `0 KB+`, as the other tools: a part nobody read may hold some.
        if kept.bytes == 0, kept.mark != .atLeast {
            tile.state = .nothing
            tile.caption = leftovers.listed == .nothing ? noLeftovers : BoardClean.nothing
            return tile
        }
        tile.state = .value(BoardFigure.written(kept.bytes, mark: kept.mark, width: tile.width))
        tile.describeSize(kept.bytes, mark: kept.mark)
        if isCurrent {
            tile.caption = ofRemovedApps
        } else {
            tile.fromLastScan = true
            tile.captionDates = true
            tile.caption = age
        }
        return tile
    }
}

// MARK: AGENTS

/// The AGENTS strip (D13, D48, D261): one 2x limit tile per tool account with a limit source, then one 1x tile for all live sessions.
/// Claude's limit comes only while the board is on (D128, D141):
/// `AppState.boardLimits` leaves it out otherwise. A tool with no limit source is in the sessions' count only.
struct BoardAgents: Equatable {
    let tiles: [BoardTileContent]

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

        /// At or under the share that warns (D259).
        var isLow: Bool { share <= AttentionRules.lowLimit / 100 }

        /// D136: the window in lower case and the time, `of 5-hour limit left · resets 15:30` or `· out ~13:50`.
        var caption: String? {
            guard let window else { return nil }
            return windowWords(window) + (time.map { " · \($0)" } ?? "")
        }

        /// `out ~13:50` or `resets 15:30`; nil when only the time left is known.
        var time: String? { runsOut.map { "out ~\($0)" } ?? resets.map { "resets \($0)" } }

        /// What the caption falls back to where the time does not fit: the window alone.
        var shortCaption: String? { window.map(windowWords) }

        private func windowWords(_ window: String) -> String { "of \(window.lowercased()) limit left" }
    }

    /// A live session: its tool, its folder's name, its CPU as a percent of one core (nil while unmeasured), and whether it is at work
    /// (`AppState.workingAgentIDs`).
    struct Session: Equatable {
        let id: String
        let tool: AgentTool
        let label: String
        let cpu: Double?
        var working = false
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
            // An unreadable limit opens its reason (D150); the menu bar popover keeps its Agents page (`MenuBarBoard.limitsRow`).
            var tile = BoardTileContent(id: id, label: label, glyph: .tool(limit.tool), width: .two,
                                        state: limit.waiting ? .warming : .unavailable, target: limit.waiting ? .screen(.agents) : .reason)
            tile.labelMayCut = limit.account != nil
            tile.limit = limit
            tile.barLane = true
            if limit.offerHidesHints != nil {
                tile.state = .notInstalled("Show limits")
                tile.target = .screen(.agents)
            } else if limit.window != nil {
                tile.low = limit.isLow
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

    /// The sessions have a tile of their own (`BoardMonitor.sessions`).
    init(limits: [Limit]) { tiles = Self.limitTiles(limits, tab: false) }

    /// Every live session as one 1x tile (D261), named `Agents` like the sheet it opens: `5 sessions`, then how many of them work now or `all idle`; it opens the Agents sheet. Its mark
    /// is the tool's while one tool runs them all.
    static func sessionsTile(_ sessions: [Session]) -> BoardTileContent {
        let tools = Set(sessions.map(\.tool))
        let glyph: BoardTileContent.Glyph = tools.count == 1 ? .tool(sessions[0].tool) : .symbol(AppState.Screen.agents.icon)
        var tile = BoardTileContent(id: "sessions", label: AppState.Screen.agents.title, glyph: glyph, width: .one,
                                    state: .value("\(sessions.count) \(sessions.count == 1 ? BoardFigure.session : BoardFigure.sessions)"),
                                    target: .screen(.agents))
        let working = sessions.filter(\.working).count
        tile.caption = working > 0 ? "\(working) working" : allIdle
        return tile
    }

    static let allIdle = "all idle"

    /// No limit and no session: `0` over `No agents running`.
    static let none: BoardTileContent = {
        var none = BoardTileContent(id: "agents-none", label: AppState.Screen.agents.title, glyph: .symbol(AppState.Screen.agents.icon),
                                    width: .two, state: .value("0"), target: .screen(.agents))
        none.caption = LookAgentsStatus.noAgents
        return none
    }()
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
