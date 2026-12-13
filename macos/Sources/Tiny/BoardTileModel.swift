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
        /// An agent tool's mark (`ToolLogo`): the tile is one tool's (D12).
        case tool(AgentTool)
        /// The real icon of the one app the tile is about (Xcode, D12), read from the Mac; `symbol` where the app is not installed.
        case app(bundleID: String, symbol: String)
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
        /// The tile's tool is not on this Mac, in the app's words (`Docker isn't on this Mac`, D36).
        case notInstalled(String)
        /// No figure to show, and the app's sentence for why, on the caption line (`No coding agents running`).
        case message(String)
    }

    /// A tile's one graphic beside its value group (D11).
    enum Graphic: Equatable {
        /// The startup disk's dots: `used` of `BoardLayout.dotColumns × dotRows` white, the rest free.
        case dots(used: Int)
        /// A thin bar filled to `share` (0 to 1): a limit's part left, or a scan's progress, in white (D34).
        case bar(share: Double)
        /// Smart Clean's bar: one part per CLEAN child and More, in their order, each `share` of the found total, in green with 2 pt
        /// gaps (Q21's recommendation, inferred).
        case segments([Double])
    }

    let id: String
    let label: String
    var glyph: Glyph
    let width: BoardLayout.Width
    var state: State
    /// The line under the value (`4.3 of 12 cores`); nil when the tile has none.
    var caption: String?
    var graphic: Graphic?
    /// A 6 pt green dot before the caption: the figure is cleanable (CLEAN's children and More, D8).
    var dot = false
    /// The figure is the Smart Clean total, the one figure drawn in green (D8).
    var cleanable = false
    /// The round System Blue button's accessible name (`Review Smart Clean`, `Scan this Mac`); nil for a tile without one.
    var arrow: String?
    /// What a click on the tile opens; nil for a tile that opens nothing yet (SYSTEM until step 3).
    var destination: BoardDestination?

    /// The value slot's text, nil when the slot holds a state with no figure.
    var figure: String? {
        switch state {
        case .value(let text), .rescanning(let text): text
        case .failed(let last): last
        case .warming, .unavailable, .neverScanned, .scanning, .notInstalled, .message: nil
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
        case .scanning: BoardTileContent.scanning
        case .failed: BoardTileContent.scanFailed
        case .notInstalled(let words), .message(let words): words
        }
    }

    /// What VoiceOver says for the tile, one button (DESIGN.md "Board › Tiles"): `Startup disk, 69.5 GB free, of 494.4 GB`.
    var spoken: String {
        var parts = [label]
        if let figure { parts.append(dimmed ? "last \(figure)" : figure) }
        if state == .neverScanned { parts.append(BoardTileContent.scan) }
        if let captionText { parts.append(captionText) }
        return parts.joined(separator: ", ")
    }

    static let scan = "Scan"
    static let scanning = "Scanning…"
    static let scanFailed = "Scan failed"
}

/// A figure in two sizes, as Stitch draws it (`9.42<span class="text-caption"> GB</span>`): the number in the figure step, the words
/// around it (`up to`, ` GB`, ` GB free`, the floor's `+`) a step smaller, so a 1x tile holds `12.1 GB`. A figure with no space after
/// its number (`36%`, `+18`) or with no number (`Normal`) stays whole.
enum BoardFigure {
    static func parts(_ figure: String) -> (lead: String, number: String, unit: String)? {
        guard let start = figure.firstIndex(where: \.isNumber) else { return nil }
        var end = start
        while end < figure.endIndex, figure[end].isNumber || figure[end] == "." || figure[end] == "," { end = figure.index(after: end) }
        guard end < figure.endIndex, figure[end] == " " else { return nil }
        return (String(figure[..<start]), String(figure[start..<end]), String(figure[end...]))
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
    let cpu: BoardTileContent
    let memory: BoardTileContent
    let pressure: BoardTileContent
    let disk: BoardTileContent

    var tiles: [BoardTileContent] { [cpu, memory, pressure, disk] }

    static let label = "System"

    /// `usage` is the last machine sample (`AppState.systemUsage`), `capacity` the startup disk's (`storage.diskCapacity`, else the
    /// machine record's); `sampling` is true until the first sample arrives or fails, and `awaitsDisk` until the disk was read once.
    init(usage: FfiSystemUsage?, capacity: FfiDiskCapacity?, sampling: Bool, awaitsDisk: Bool) {
        let missing: BoardTileContent.State = sampling ? .warming : .unavailable
        cpu = Self.cpu(usage, missing: missing)
        memory = Self.memory(usage, missing: missing)
        pressure = Self.pressure(usage, missing: missing)
        disk = Self.disk(capacity, missing: awaitsDisk ? .warming : .unavailable)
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
        tile.caption = "\(LookOverviewModel.gigabytes(Double(ram.used))) of \(LookOverviewModel.gigabytes(Double(ram.total), digits: 0)) GB"
        tile.glyph = .ring(.memory, level: min(share, 1))
        return tile
    }

    /// macOS's pressure word (`LookMemoryModel.word`) and the swap in use; no pressure history exists, so no line yet.
    static func pressure(_ usage: FfiSystemUsage?, missing: BoardTileContent.State) -> BoardTileContent {
        var tile = BoardTileContent(id: "pressure", label: "Pressure", glyph: .symbol("gauge.medium"), width: .two, state: missing)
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

    /// A disk size with one rounding rule per unit (Visual axes rule 6), so the free figure and the whole match: whole MB under
    /// 1 GB, one decimal in GB and in TB, decimal units as Finder counts (`69.5 GB free`, `of 494.4 GB`).
    static func size(_ bytes: UInt64) -> String {
        let value = Double(bytes)
        if value >= 999.95e9 { return ResourceFormat.decimal(value / 1e12, digits: 1) + " TB" }
        if value >= 999.5e6 { return ResourceFormat.decimal(value / 1e9, digits: 1) + " GB" }
        return ResourceFormat.decimal(value / 1e6, digits: 0) + " MB"
    }
}
