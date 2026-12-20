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
        /// A scan-backed tile before its first scan: a gray `Scan` pill.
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
        /// The startup disk's dots in a 2x tile (the menu bar popover): `used` of `BoardLayout.halfDotColumns × dotRows`, one per 2%.
        case halfDots(used: Int)
        /// Smart Clean's round blue arrow: the tile opens its Review, or its first scan (the spec's "Smart Clean arrow").
        case go
        /// Smart Clean's round gray Stop while its scan runs (D34, the scanning draft): the tile stops the scan.
        case stop
        /// A limit's bar under the value: the share left, 0 to 1.
        case bar(Double)
        /// Pressure's swap line (D129): swap in use since launch, up to the machine record's six hours.
        case line(LookLine)
    }

    /// The value's colour: white, or green for Smart Clean's found total only (D8).
    enum Tone: Equatable { case plain, cleanable }

    let id: String
    let label: String
    var glyph: Glyph
    let width: BoardLayout.Width
    var state: State
    /// What a click opens; nil for a tile that opens nothing yet.
    var target: BoardTarget? = nil
    /// The line under the value (`4.3 of 12 cores`); nil when the tile has none.
    var caption: String?
    var graphic: Graphic?
    var valueTone: Tone = .plain
    /// A small green dot before the caption: a CLEAN group's cleanable mark (D8).
    var captionDot = false
    /// What VoiceOver calls the tile when its label is a short form (a CLEAN group's board name, D51); nil says the label.
    var spokenLabel: String?
    /// The caption's short form, when the whole one does not fit the tile (D47: `over 100 MB` without its age).
    var shortCaption: String?
    /// A running scan's share done, drawn as a white bar along the tile's foot (D34: white while scanning, green is for results): 0,
    /// an empty bar, before core's first count; nil when no scan runs.
    var progress: Double?
    /// Smart Clean's found total as one full green bar along the tile's foot (D56): each part's share of it, the children's order then
    /// More, split by `BoardLayout.segmentGap`; nil with no result to draw. A running scan's white bar (`progress`) takes its place.
    var segments: [Double]?
    /// The tile can draw a bar along its foot in some state (Smart Clean, a limit): a strip holding it keeps `BoardLayout.barLane` under
    /// every value, so the values do not move when a bar comes or goes (D231).
    var barLane = false
    /// True only when the label comes from user data whose length the app does not choose (an agent session's folder name).
    /// App-chosen labels leave this false so `check-scene-text.py` catches accidental truncation.
    var labelMayCut = false
    /// A reading in warning says so on its tile (menu bar spec M14): the value in the warning or critical tone and a small triangle after
    /// the label. Only the menu bar popover sets it; the board's tiles stay normal.
    var severity = Severity.normal
    var limit: BoardAgents.Limit?
    var lowLimit = false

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

    /// The figure is the last one kept, not a current one (D35, D38).
    var dimmed: Bool {
        switch state {
        case .rescanning, .failed: true
        default: false
        }
    }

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

    /// What VoiceOver says for the tile, one button (DESIGN.md "Board › Tiles"): `Startup disk, 69.5 GB free, of 494.4 GB`.
    var spoken: String {
        var parts = [spokenLabel ?? label]
        if let figure { parts.append(dimmed ? "last \(figure)" : figure) }
        if state == .neverScanned { parts.append(BoardTileContent.scan) }
        if graphic == .stop { parts.append(BoardTileContent.stop) }
        if let captionText { parts.append(captionText) }
        // A failed or unavailable tile's click opens why (D150); Smart Clean's arrow is named for it, never `Run` (build line (3)).
        if let age = limit?.age { parts.append("read \(age)") }
        if lowLimit { parts.append(BoardTileContent.warning) }
        if target == .reason { parts.append(BoardReason.showWhy) }
        if severity != .normal { parts.append(severity == .critical ? BoardTileContent.critical : BoardTileContent.warning) }
        return parts.joined(separator: ", ")
    }

    static let scan = "Scan"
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

/// A figure's number and its size unit (`12.1` and ` GB`, `69.5` and ` GB free`): the unit draws at the figure's unit step.
enum BoardFigure {
    static let units = ["KB", "MB", "GB", "TB"]
    /// The steps a value tries, largest first, until one fits its tile: the board's figure (D41), then two smaller text steps.
    static let steps: [TypeScale.Step] = [.figure, .title, .subfigure]

    /// Splits at the space before a size unit; nil for a figure with none (`36%`, `142`, `Normal`).
    static func split(_ figure: String) -> (number: String, unit: String)? {
        guard let space = figure.firstIndex(where: \.isWhitespace) else { return nil }
        let rest = figure[figure.index(after: space)...]
        guard units.contains(where: { rest.hasPrefix($0) }) else { return nil }
        return (String(figure[..<space]), String(figure[space...]))
    }
}

/// The two readings that draw a ring glyph (D18): CPU cyan, Memory purple.
enum BoardRingTone: Equatable, Sendable {
    case cpu, memory
}

/// The SYSTEM strip (D13, D18; spec "Tiles and their data"): CPU 1x, Memory 1x, Pressure 2x, Startup disk 4x, live, with no scan.
/// Derived from the readings the window already holds, so a scene and a check feed the same derivation the window does. A reading
/// not in yet is `warming`, one that could not be read `unavailable`: never a zero (D17).
struct BoardSystem: Equatable {
    private(set) var cpu: BoardTileContent
    private(set) var memory: BoardTileContent
    private(set) var pressure: BoardTileContent
    private(set) var disk: BoardTileContent

    var tiles: [BoardTileContent] { [cpu, memory, pressure, disk] }

    static let label = "System"

    /// `usage` is the last machine sample (`AppState.systemUsage`), `capacity` the startup disk's (`storage.diskCapacity`, else the
    /// machine record's); `sampling` is true until the first sample arrives or fails, and `awaitsDisk` until the disk was read once.
    init(usage: FfiSystemUsage?, capacity: FfiDiskCapacity?, sampling: Bool, awaitsDisk: Bool, swap: LookLine = .empty) {
        let missing: BoardTileContent.State = sampling ? .warming : .unavailable
        cpu = Self.cpu(usage, missing: missing)
        memory = Self.memory(usage, missing: missing)
        pressure = Self.pressure(usage, missing: missing)
        // Only beside a word, and only once a stretch has two readings to join. The board alone passes `swap`.
        if pressure.figure != nil, swap.runs.contains(where: { $0.count >= 2 }) { pressure.graphic = .line(swap) }
        disk = Self.disk(capacity, missing: awaitsDisk ? .warming : .unavailable)
        // CPU and Memory open their popovers, Pressure Memory's (D22, D27); the disk opens its sheet (D31).
        cpu.target = .popover(.cpu)
        memory.target = .popover(.memory)
        pressure.target = .popover(.memory)
        disk.target = .diskSheet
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

    /// `62%` and `14.8 of 24 GB`: the used share leads (spec, Memory 1x), from the same bytes `LookMemoryModel.reading` reads.
    static func memory(_ usage: FfiSystemUsage?, missing: BoardTileContent.State) -> BoardTileContent {
        var tile = BoardTileContent(id: "memory", label: "Memory", glyph: .ring(.memory, level: nil), width: .one, state: missing)
        guard let usage else { return tile }
        guard let ram = OverviewRAM(usage: usage) else {
            tile.state = .unavailable
            return tile
        }
        let share = Double(ram.used) / Double(ram.total)
        tile.state = .value(ResourceFormat.percent(share * 100))
        tile.caption = ResourceFormat.memoryOf(used: ram.used, total: ram.total)
        tile.glyph = .ring(.memory, level: min(share, 1))
        return tile
    }

    /// macOS's pressure word (`LookMemoryModel.word`) and the swap in use; no pressure history exists, so its line is the swap's (D129). Memory's chip, since
    /// the tile opens Memory's popover (D22; owner, 2026-12-17).
    static func pressure(_ usage: FfiSystemUsage?, missing: BoardTileContent.State) -> BoardTileContent {
        var tile = BoardTileContent(id: "pressure", label: "Pressure", glyph: .symbol("memorychip"), width: .two, state: missing)
        guard let usage else { return tile }
        guard let pressure = usage.memoryPressure else {
            tile.state = .unavailable
            return tile
        }
        tile.state = .value(LookMemoryModel.word(Severity.memory(pressure)))
        if let used = usage.swapUsedBytes, let total = usage.swapTotalBytes {
            tile.caption = total == 0 ? "No swap in use" : "\(OverviewRAM.text(used)) swap"
        }
        return tile
    }

    /// `69.5 GB free` over `of 494.4 GB` and one dot per hundredth of the disk, all from one capacity reading (AGENTS.md).
    static func disk(_ capacity: FfiDiskCapacity?, missing: BoardTileContent.State) -> BoardTileContent {
        var tile = BoardTileContent(id: "disk", label: "Startup disk", glyph: .symbol("internaldrive"), width: .four, state: missing)
        guard let capacity else { return tile }
        guard capacity.totalBytes > 0 else {
            tile.state = .unavailable
            return tile
        }
        let free = min(capacity.availableBytes, capacity.totalBytes)
        tile.state = .value("\(size(free)) free")
        tile.caption = "of \(size(capacity.totalBytes))"
        tile.graphic = .dots(used: BoardLayout.usedDots(used: capacity.totalBytes - free, total: capacity.totalBytes))
        return tile
    }

    /// A disk size as the board writes it (`ResourceFormat.diskSize`): `69.5 GB free`, `of 494.4 GB`.
    static func size(_ bytes: UInt64) -> String { ResourceFormat.diskSize(bytes) }
}
