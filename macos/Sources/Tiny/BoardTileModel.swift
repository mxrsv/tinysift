import Foundation
import TinyEngine

/// What one board tile shows (spec 2026-12-13-widget-board, D11, D17, D32 to D38): its label and glyph, its width class, and either
/// one value with one caption or a state in the app's words. A logic type: `BoardTile` draws it.
struct BoardTileContent: Equatable, Identifiable {
    /// The context row's 14 pt glyph (D12, D18).
    enum Glyph: Equatable {
        /// A monochrome white SF Symbol.
        case symbol(String)
        /// A ring showing a level from 0 to 1 in a reading's tone; nil while the level is unknown (the track alone).
        case ring(BoardRingTone, level: Double?)
        /// The tool's own mark (`ToolLogo`), where the tile is one agent tool or session (D12).
        case tool(AgentTool)
        /// Smart Clean's broom (`BroomGlyph`): SF Symbols has none, and `paintbrush.pointed` only stood in for it (owner, 2026-12-17).
        case broom
        /// An installed app's own icon, where the tile is one app (Docker, D12); `fallback` is the SF Symbol while it is not on this Mac.
        case app(bundleID: String, fallback: String)
    }

    /// What the value slot holds. A figure only when the code produced one (D17); otherwise a state.
    enum State: Equatable {
        /// The figure (`36%`, `69.5 GB free`).
        case value(String)
        /// A live reading not in yet (two CPU samples, the first disk read): the app's `Collecting…`, never a zero.
        case warming
        /// A live reading that could not be read (D38).
        case unavailable
        /// A scan-backed tile with no figure to show: a door (D251), which says where it stands on the caption's line (`Not scanned yet`,
        /// `Scanned 9 days ago`, `Scan stopped`), never a reading.
        case neverScanned
        /// Its scan is running and there is no figure to keep.
        case scanning
        /// A rescan is running: the last figure stays, dimmed, until the scan ends (D35).
        case rescanning(String)
        /// The scan failed: the last figure dimmed, if any, and a small orange triangle with `Scan failed` (D38).
        case failed(String?)
        /// The tile's tool is not on this Mac, in the app's words (`Docker isn’t on this Mac`, D36).
        case notInstalled(String)
        /// A finished scan found nothing: no figure, and Smart Clean's `Nothing to clean` (D37) on the caption's line, as `Unavailable`
        /// sits there, since the words are wider than a 1x tile's value slot (owner, 2026-12-17: never `0 KB`).
        case nothing
    }

    /// A tile's one graphic beside its value group (D11).
    enum Graphic: Equatable {
        /// The startup disk's dots: `used` of `BoardLayout.dotColumns × dotRows` white, the rest free.
        case dots(used: Int)
        /// The startup disk's dots in a 2x tile (the menu bar popover): the same count, drawn smaller.
        case halfDots(used: Int)
        /// Smart Clean's round blue arrow: the tile opens its Review, or its first scan (the spec's "Smart Clean arrow").
        case go
        /// Smart Clean's round gray Stop while its scan or its clean runs (D34, D78): a click on it stops, one beside it opens the sheet (D280, D315).
        case stop
        /// Smart Clean's round gray Scan Again over a scan from before this launch (D353): a click on it scans, one beside it opens the list.
        case rescan
        /// A limit's bar under the value: the share left, 0 to 1.
        case bar(Double)
        /// A reading's last hour as a small line (Network).
        case line(LookLine)

        /// A dot grid, whose last row stands on the caption's baseline.
        var isDots: Bool {
            switch self {
            case .dots, .halfDots: true
            case .go, .stop, .rescan, .bar, .line: false
            }
        }
    }

    /// The value's colour: white, or green for Smart Clean's found total only (D8).
    enum Tone: Equatable { case plain, cleanable }

    /// How far Smart Clean's tile stands out (D271, D272): `ready` fills it with blue, all its words and marks white; `done` turns its
    /// arrow gray after a Clean, since the work is over.
    enum Emphasis: Equatable { case none, ready, done }

    let id: String
    let label: String
    var glyph: Glyph
    var width: BoardLayout.Width
    var state: State
    /// What a click opens; nil for a tile that opens nothing yet.
    var target: BoardTarget? = nil
    /// What a click beside the round Stop opens, and Return, Space and VoiceOver on the tile: a running scan's sheet (D280). Nil where only
    /// the Stop takes a click.
    var faceTarget: BoardTarget?
    /// The dimmed figure is what the running scan found so far, not the last scan's.
    var soFar = false
    /// The figure is of a scan from before this launch (D353): gray.
    var fromLastScan = false
    /// The caption is that scan's age, after a clock; VoiceOver hears `Last scan` before it.
    var captionDates = false
    /// The apps or files the figure stands for (D366).
    var marks: BoardTileMarks?
    /// The tile whose own figure this caption is: where the board shows that one, this tile does not repeat it (D366).
    var captionSaidBy: String?
    /// The line under the value (`4.3 of 12 cores`); nil when the tile has none.
    var caption: String?
    var graphic: Graphic?
    var valueTone: Tone = .plain
    /// Only Smart Clean's tile sets it; the menu bar popover's follows it (M33).
    var emphasis: Emphasis = .none
    /// How much of Smart Clean's blue a tool's tile takes for what its scan found (D292); nil for the plain tile.
    var foundFill: Double?
    /// What VoiceOver calls the tile when its label is a short form ; nil says the label.
    var spokenLabel: String?
    /// What VoiceOver says for the figure when the tile writes it short (`2.1 MB max` is `up to 2.1 MB`); nil says the figure.
    var spokenFigure: String?
    /// The figure's short form, drawn only when the whole one does not fit at the smallest step (`988 GB max`, `BoardFigure.compact`).
    var compactFigure: String?
    /// The caption's short form, when the whole one does not fit the tile (D47: `over 100 MB` without its age).
    var shortCaption: String?
    /// A form between the two, tried before the short one (`Xcode · 21 of 54` while Smart Clean scans).
    var middleCaption: String?
    /// A running scan's share done, drawn as a white bar along the tile's foot (D34: white while scanning, green is for results): 0,
    /// an empty bar, before core's first count; nil when no scan runs.
    var progress: Double?
    /// Smart Clean's found total as one full green bar along the tile's foot (D56): each part's share of it, the largest groups then
    /// the rest, split by `BoardLayout.segmentGap`; nil with no result to draw. A running scan's white bar (`progress`) takes its place.
    var segments: [Double]?
    /// The Disk's coloured bar over its parts' names, in place of its dots (D323); the caption then stands across from the label.
    var diskBar: BoardDiskBar?
    /// How many of `segments`, from the first, are what is ready to clean; the others are drawn faded. Nil draws them all alike.
    var solidSegments: Int?
    /// The tile can draw a bar along its foot in some state (Smart Clean, a limit): a strip holding it keeps `BoardLayout.barLane` under
    /// every value, so the values do not move when a bar comes or goes (D231).
    var barLane = false
    /// True only when the label comes from user data whose length the app does not choose (an agent session's folder name).
    /// App-chosen labels leave this false so `check-scene-text.py` catches accidental truncation.
    var labelMayCut = false
    /// A reading in warning says so on its tile (menu bar spec M14): the value in the warning or critical tone and a small triangle after
    /// the label. Only the menu bar popover sets it; the board's tiles use `low`.
    var severity = Severity.normal
    var limit: BoardAgents.Limit?
    /// The menu bar popover's limit tiles only (M32): the tool's sessions at the end of the label's row, and the limit's reset time at the
    /// end of the caption's.
    var sessions: SessionsMark?
    var resetMark: String?
    /// What the tile counts down is running out (D259): the disk from 85% used, a limit at 10% left or less. A small orange triangle follows
    /// its label, on the board and in the Agents sheet.
    var low = false
    /// The figure is orange too, but not the Disk's: its triangle warns, and Smart Clean's blue tile beside it is the board's one accent (D366).
    var lowFigure: Bool { low && id != BoardGrid.diskID }
    /// The board's lead figure (D258): the Disk's tries the `hero` step before the steps every tile tries.
    var lead = false

    /// Two rows high (`BoardGrid`), with `detail` under the figure and the caption.
    var tall = false
    var detail: Detail?
    /// The figure is read and what stands under it is still on its way (the Applications tile's icons, D356).
    var awaitsDetail = false
    var largeWords: LargeWords?
    /// The tile's mark on the Monitor tab in grains (D362), which then draws it with `GrainTileFace`; nil keeps the board's own face.
    var grain: Grain?
    /// What a tile in grains writes beside its figure; nil writes its caption under it.
    var aside: Aside?

    /// The width of the cells it stands on: a tab's are wider (D373, `BoardGrid.place`), a strip's are not.
    var unit = BoardLayout.unit
    /// Its own width, in its own points.
    var points: CGFloat { width.points(unit: unit) }

    /// A tool's sessions in a few words beside a dot: green while any works, else an empty ring.
    struct SessionsMark: Equatable {
        let count: Int
        let working: Bool

        var words: String { "\(count) \(working ? "working" : "idle")" }
        var spoken: String { "\(count) \(count == 1 ? "session" : "sessions") \(working ? "working" : "idle")" }
    }

    /// Only the round button takes a click (D265): a stray click on a running scan or clean must not end it. Return, Space and VoiceOver
    /// still act on the tile, which is one control named Stop. With a `faceTarget` the rest of the tile opens that instead (D280).
    var clicksOnButton: Bool { graphic == .stop && target == .smartCleanStop && faceTarget == nil }

    /// Smart Clean's arrow or Stop, which its bar ends before.
    var hasRoundButton: Bool { graphic == .go || graphic == .stop || graphic == .rescan }

    /// A limit's share left while it has a figure; its bar takes the tile's bottom inset on the board, the caption's line in the released
    /// popover (`BoardLayout.limitCaptionUnder`).
    var barShare: Double? {
        guard figure != nil, case .bar(let share) = graphic else { return nil }
        return share
    }

    /// The value slot's text, nil when the slot holds a state with no figure.
    var figure: String? {
        switch state {
        case .value(let text), .rescanning(let text): text
        case .failed(let last): last
        case .warming, .unavailable, .neverScanned, .scanning, .notInstalled, .nothing: nil
        }
    }

    /// The figure is the last one kept, not a current one (D35, D38, D353).
    var dimmed: Bool {
        switch state {
        case .rescanning, .failed: true
        case .value: fromLastScan
        default: false
        }
    }

    /// The figure stands in for one still being read.
    var figureWaits: Bool { if case .rescanning = state { true } else { false } }

    /// The line under the value slot: the caption, or the state's words where the state has them.
    var captionText: String? {
        switch state {
        case .value, .rescanning, .neverScanned: caption
        case .warming: LookRegionStatus.collecting
        case .unavailable: LookRegionStatus.unavailable
        case .scanning: caption ?? BoardTileContent.scanning
        case .failed: BoardTileContent.scanFailed
        case .notInstalled(let words): words
        case .nothing: caption ?? BoardClean.nothing
        }
    }

    /// What VoiceOver says for the tile, one button (DESIGN.md "Board › Tiles"): `Disk, 69.5 GB free, of 494.4 GB`.
    var spoken: String {
        var parts = [spokenLabel ?? label]
        if let shown = figure {
            let said = spokenFigure ?? shown
            parts.append(soFar ? "\(said) \(SmartCleanScanList.foundSoFar)" : dimmed && !fromLastScan ? "last \(said)" : said)
        }
        // Named only while the tile can stop: held behind the password dialog, or once pressed, the caption says what it waits for.
        // With a face of its own, Stop is the tile's named action instead.
        if clicksOnButton { parts.append(BoardTileContent.stop) }
        if let captionText { parts.append(captionDates ? LastScanLook.caption(captionText) : captionText) }
        if let spokenDetail { parts.append(spokenDetail) }
        if let diskBar { parts += diskBar.spoken }
        if let resetMark { parts.append("resets \(resetMark)") }
        if let sessions { parts.append(sessions.spoken) }
        // A failed or unavailable tile's click opens why (D150); Smart Clean's arrow is named for it, never `Run` (build line (3)).
        if let age = limit?.age { parts.append("read \(age)") }
        if low { parts.append(BoardTileContent.warning) }
        if target == .reason { parts.append(BoardReason.showWhy) }
        if severity != .normal { parts.append(severity == .critical ? BoardTileContent.critical : BoardTileContent.warning) }
        return parts.joined(separator: ", ")
    }

    /// A size and its mark for VoiceOver and the short form, beside the figure the state already holds (`BoardFigure.written`).
    mutating func describeSize(_ bytes: UInt64, mark: CleanSizeMark) {
        spokenFigure = BoardFigure.spoken(bytes, mark: mark)
        compactFigure = BoardFigure.compact(bytes, mark: mark, width: width)
    }

    static let scanning = "Scanning…"
    static let stop = "Stop"
    static let scanFailed = "Scan failed"
    static let warning = "warning"
    static let critical = "critical"
}

extension BoardTileContent.State {
    /// A tool that is not on this Mac says so in the app's words, which may need two lines in a 1x tile; it has no value to
    /// keep on the baseline.
    var wraps: Bool {
        if case .notInstalled = self { return true }
        return false
    }
}

/// A figure's words before it, its number and its size unit with what follows (`up to ` `13.6` ` MB found`, `12.1` ` GB`, `69.5`
/// ` GB free`): the words and the unit draw at the figure's unit step, so only the number is large.
enum BoardFigure {
    static let units = ["KB", "MB", "GB", "TB", "KiB", "MiB", "GiB", "TiB"]
    /// A speed's, in bits.
    private static let rates = ["bps", "Kbps", "Mbps", "Gbps"]
    /// What a count counts, beside its number (D311): `60 apps`, `10 ready`, `55 on`, `6 open`.
    static let ready = "ready"
    static let on = "on"
    static let open = "open"
    private static let counted: Set<String> = ["app", "apps", ready, on, open]
    /// The steps a value tries, largest first, until one fits its tile: the board's figure (D41), then two smaller text steps.
    static let steps: [TypeScale.Step] = [.figure, .title, .subfigure]
    /// The lead tile's first try (D258), above `steps`.
    static let leadStep = TypeScale.Step.hero

    /// A ceiling's word in a 1x tile, after the unit (`2.1 MB max`): `up to` before the number never fits 84 pt (owner, 2026-12-21, D250).
    static let ceilingWord = "max"
    /// An estimate's mark in a 1x tile, before the number (`~4.4 GB`), as the board writes a projected run-out (`out ~13:50`, D136).
    static let estimateMark = "~"

    /// The words a figure may lead with: a ceiling's and an estimate's (`CleanSizeMark.lead`), and the 1x estimate mark.
    private static let leads = [CleanSizeMark.upTo.lead + " ", CleanSizeMark.both.lead + " ", estimateMark]

    /// Splits off the leading words and at the space before a unit; nil for a figure with none (`36%`, `142`).
    static func split(_ figure: String) -> (lead: String, number: String, unit: String)? {
        let lead = leads.first { figure.hasPrefix($0) } ?? ""
        let measure = figure.dropFirst(lead.count)
        guard let space = measure.firstIndex(where: \.isWhitespace) else { return nil }
        let rest = measure[measure.index(after: space)...]
        guard (units + rates).contains(where: { rest.hasPrefix($0) }) || counted.contains(String(rest)) else { return nil }
        return (lead, String(measure[..<space]), String(measure[space...]))
    }

    /// A size with its mark as a tile of `width` writes it. A wider tile writes the app's words (`up to 2.1 MB`, `about 2.1 MB`,
    /// `2.1 MB+`); a 1x tile has 84 pt, so a ceiling says `max` after its unit and an estimate takes `~` (`2.1 MB max`, `~2.1 MB`).
    static func written(_ bytes: UInt64, mark: CleanSizeMark, width: BoardLayout.Width) -> String {
        let size = CleanFigure.sizeText(bytes)
        guard width == .one else { return mark.write(size) }
        switch mark {
        case .exact, .atLeast: return mark.write(size)
        case .upTo: return "\(size) \(ceilingWord)"
        case .both: return estimateMark + size
        }
    }

    /// What VoiceOver says for a size with its mark, whatever the tile writes: `up to 2.1 MB`, `at least 2.1 MB`; nil for a measured size,
    /// which the tile's figure already says.
    static func spoken(_ bytes: UInt64, mark: CleanSizeMark) -> String? {
        mark == .exact ? nil : CleanFigure(bytes: bytes, mark: mark).spoken
    }

    /// A 1x ceiling's short form, for when `written` does not fit even at the smallest step (`987.6 GB max` needs 94 pt): UR-S2's whole
    /// GB, rounded up so it stays a ceiling (`988 GB max`). Nil where `written` always fits.
    static func compact(_ bytes: UInt64, mark: CleanSizeMark, width: BoardLayout.Width) -> String? {
        guard width == .one, mark == .upTo else { return nil }
        return "\(SmartCleanBand.sidebarSize(bytes, mark: mark)) \(ceilingWord)"
    }
}

/// The two readings that draw a ring glyph (D18): CPU cyan, Memory purple.
enum BoardRingTone: Equatable, Sendable {
    case cpu, memory
}

/// The machine's live tiles, with no scan (D13, D18, D258; spec "Tiles and their data"): the SYSTEM strip's CPU and Memory, 1x each, and the
/// STORAGE strip's Disk, 3x beside the Trash (2x in the menu bar's popover, which has no Trash). Derived from the readings the window
/// already holds, so a scene and a check feed the same derivation the window does. A reading not in yet is `warming`, one that could not be read `unavailable`: never a zero (D17).
struct BoardSystem: Equatable {
    private(set) var cpu: BoardTileContent
    private(set) var memory: BoardTileContent
    private(set) var disk: BoardTileContent
    /// The Trash beside the Disk (D273); nil in the menu bar's popover.
    private(set) var trash: BoardTileContent?

    /// The SYSTEM strip's.
    var tiles: [BoardTileContent] { [cpu, memory] + extras }
    /// Battery and Heat on the Monitor tab (D312); empty elsewhere.
    private let extras: [BoardTileContent]
    /// The STORAGE strip's.
    var storage: [BoardTileContent] { [disk] + [trash].compactMap { $0 } }

    /// `usage` is the last machine sample (`AppState.systemUsage`), `capacity` the startup disk's (`storage.diskCapacity`, else the
    /// machine record's); `sampling` is true until the first sample arrives or fails, and `awaitsDisk` until the disk was read once.
    /// `trash` is the Trash tile where the board has one, `diskBar` the Disk's bar where it takes the dots' place.
    init(usage: FfiSystemUsage?, capacity: FfiDiskCapacity?, sampling: Bool, awaitsDisk: Bool, trash: BoardTileContent? = nil,
         extras: [BoardTileContent] = [], measuring: BoardRun? = nil, diskBar: BoardDiskBar? = nil) {
        self.extras = extras
        let missing: BoardTileContent.State = sampling ? .warming : .unavailable
        cpu = Self.cpu(usage, missing: missing)
        memory = Self.memory(usage, missing: missing)
        disk = Self.disk(capacity, missing: awaitsDisk ? .warming : .unavailable)
        // CPU and Memory open their popovers (D27); the disk opens its sheet (D31).
        cpu.target = .popover(.cpu)
        memory.target = .popover(.memory)
        disk.target = .diskSheet
        // On the tabs' board only a strip that can show a bar keeps its lane (D311): without it the figure would jump when a measurement starts.
        disk.barLane = !extras.isEmpty
        // D290: the measurement's words and bar under the live figure, which it does not change. A disk not read yet keeps its own state.
        if var bar = diskBar, case .value = disk.state {
            bar.measuring = measuring?.caption
            disk.diskBar = bar
            disk.graphic = nil
            disk.lead = false
        } else if let measuring, case .value = disk.state {
            disk.caption = measuring.caption
            disk.middleCaption = measuring.middle
            disk.shortCaption = measuring.short
            disk.progress = measuring.share
        }
        self.trash = trash
        // A Mac with no battery: CPU takes its room, so the strip is as wide as the others.
        if !extras.isEmpty, !extras.contains(where: { $0.id == BoardMonitor.batteryID }) { cpu.width = .two }
    }

    /// `36%` and `4.3 of 12 cores` (`LookOverviewModel.cpu`, `coresLine`); warming until two samples (`cpuWarmingUp`).
    static func cpu(_ usage: FfiSystemUsage?, missing: BoardTileContent.State) -> BoardTileContent {
        var tile = BoardTileContent(id: "cpu", label: "CPU", glyph: .ring(.cpu, level: nil), width: .one, state: missing)
        guard let usage else { return tile }
        let reading = LookOverviewModel.cpu(usage, line: .empty)
        if let figure = reading.figure, let percent = usage.cpuPercent {
            tile.state = .value(figure)
            tile.caption = reading.second
            tile.glyph = .ring(.cpu, level: min(max(Double(percent), 0), 100) / 100)
        } else {
            tile.state = reading.unavailable ? .unavailable : .warming
        }
        return tile
    }

    /// `14.8 GB` and `62% of 24 GB` (`LookMemoryModel.reading`, as the Processes sheet writes them): the amount leads (D253), the ring
    /// keeps the share.
    static func memory(_ usage: FfiSystemUsage?, missing: BoardTileContent.State) -> BoardTileContent {
        var tile = BoardTileContent(id: "memory", label: "Memory", glyph: .ring(.memory, level: nil), width: .one, state: missing)
        guard let usage else { return tile }
        let (reading, _) = LookMemoryModel.reading(usage, line: .empty)
        guard let ram = OverviewRAM(usage: usage), let figure = reading.figure else {
            tile.state = .unavailable
            return tile
        }
        tile.state = .value(figure)
        tile.caption = reading.second
        tile.glyph = .ring(.memory, level: min(Double(ram.used) / Double(ram.total), 1))
        return tile
    }

    /// `69.5 GB free` over `of 494.4 GB` and one dot per 2% of the disk, all from one capacity reading (AGENTS.md); low from
    /// 85% used, the level the menu bar's Disk warns at (D259).
    static func disk(_ capacity: FfiDiskCapacity?, missing: BoardTileContent.State) -> BoardTileContent {
        var tile = BoardTileContent(id: "disk", label: "Disk", glyph: .symbol("internaldrive"), width: .three, state: missing)
        tile.lead = true
        guard let capacity else { return tile }
        guard capacity.totalBytes > 0 else {
            tile.state = .unavailable
            return tile
        }
        let free = min(capacity.availableBytes, capacity.totalBytes)
        tile.state = .value("\(size(free)) free")
        tile.caption = "of \(size(capacity.totalBytes))"
        tile.graphic = .dots(used: BoardLayout.usedDots(used: capacity.totalBytes - free, total: capacity.totalBytes))
        tile.detail = .dots(used: BoardLayout.usedDots(used: capacity.totalBytes - free, total: capacity.totalBytes, dots: 100))
        tile.low = Severity.disk(usedBytes: capacity.totalBytes - free, totalBytes: capacity.totalBytes) != .normal
        return tile
    }

    /// A disk size as the board writes it (`ResourceFormat.diskSize`): `69.5 GB free`, `of 494.4 GB`.
    static func size(_ bytes: UInt64) -> String { ResourceFormat.diskSize(bytes) }
}
