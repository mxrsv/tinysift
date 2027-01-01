import Foundation
import TinyEngine

/// The Memory page's content (section 3.3): the usage card with the pressure word, the
/// Breakdown from one list read, the table by memory and the apps as areas. Derived once from the state's readings, so a scene and a
/// check feed the derivation the window does. A logic type: no view.
struct LookMemoryModel {
    let usage: LookReading
    /// `Normal`, `Warning` or `Critical` beside the title (NL-F20); nil while unread.
    let pressure: Severity?
    let breakdown: LookBreakdown?
    /// `(24 GB)` after the Breakdown's title.
    let whole: String
    let rows: [LookTableRow]
    let areas: LookMemoryAreas

    /// `ranked` are the table's rows (app groups and agent sessions) in the page's order; `apps` the groups without sessions and
    /// `sessions` the live sessions, for the Breakdown's split (`RAMComposition`, as the app's RAM page computes it).
    init(usage: FfiSystemUsage?, history: LookHistory, range: LookRange, ranked: [AppGroup], apps: [AppGroup], sessions: [AgentSession]) {
        let span = history.drawnSpan(for: range, of: .memoryUsed)
        let line = LookOverviewModel.memoryLine(history, span: span, usage: usage)
        (self.usage, pressure) = Self.reading(usage, line: line)
        let totalGiB = usage?.memoryTotalBytes.map { Double($0) / LookOverviewModel.gibibyte }
        whole = totalGiB.map { "(\(ResourceFormat.decimal($0, digits: 0)) \(ResourceFormat.gb))" } ?? ""
        let composition = OverviewRAM(usage: usage).flatMap { RAMComposition(ram: $0, apps: apps, agents: RAMAgents(sessions: sessions)) }
        breakdown = totalGiB.flatMap { LookBreakdown.memory(composition?.split, totalGiB: $0) }
        rows = LookTableRows.byMemory(ranked, sessions: sessions, totalBytes: usage?.memoryTotalBytes ?? 0)
        areas = LookMemoryAreas(rows)
    }

    /// NL-F20: GB used in `total` type, `P% of T GB`, the state of macOS's pressure; `—` while unread, `Unavailable` when refused.
    static func reading(_ usage: FfiSystemUsage?, line: LookLine) -> (LookReading, Severity?) {
        guard let usage else { return (LookReading(line: line), nil) }
        guard let used = usage.memoryUsedBytes, let total = usage.memoryTotalBytes, total > 0 else { return (LookReading(unavailable: true, line: line), nil) }
        let severity = Severity.memory(usage.memoryPressure)
        let second = "\(ResourceFormat.percent(Double(used) / Double(total) * 100)) of \(LookOverviewModel.gigabytes(Double(total), digits: 0)) \(ResourceFormat.gb)"
        return (LookReading(figure: "\(LookOverviewModel.gigabytes(Double(used))) \(ResourceFormat.gb)", second: second, severity: severity, line: line),
                usage.memoryPressure == nil ? nil : severity)
    }

    /// The pressure word (NL-F20).
    static func word(_ severity: Severity) -> String {
        switch severity {
        case .normal: "Normal"
        case .warning: "Warning"
        case .critical: "Critical"
        }
    }
}

/// `Memory by Application` (NL-F23, `[I 32]`): the largest and second largest apps each a full-width area, then a row of the third, the
/// fourth and `Other` (every other row's memory); each in proportion to its figure. A logic type.
struct LookMemoryAreas: Equatable {
    struct Area: Equatable, Identifiable {
        let id: String
        let name: String
        let figure: String
        let bytes: Double
        /// Every area has a mark: the app's logo, the neutral mark for an app with no icon, `Other`'s own glyph.
        let icon: StatsRowIcon
        /// The fill's slot in `Theme.Look.areas`; nil for `Other`, drawn in `well`.
        let slot: Int?
    }

    /// A tile of the row with the width it is drawn at.
    struct Tile: Equatable, Identifiable {
        let area: Area
        let width: Double
        var id: String { area.id }
    }

    /// The first two, full width.
    let wide: [Area]
    /// The third, the fourth and `Other`, side by side.
    let row: [Area]

    init(_ rows: [LookTableRow]) {
        let measured = rows.filter { $0.value > 0 }.sorted { $0.value > $1.value }
        let top = Array(measured.prefix(4))
        let names = Self.shortNames(top.map(\.name))
        let named = top.enumerated().map { index, row in
            Area(id: row.id, name: names[index], figure: row.figure ?? "—", bytes: row.value,
                 icon: row.icon == .none ? .item(.symbol(AppGroup.neutralSymbol)) : row.icon, slot: index)
        }
        let rest = measured.dropFirst(4).reduce(0) { $0 + $1.value }
        wide = Array(named.prefix(2))
        var row = Array(named.dropFirst(2))
        if rest > 0 { row.append(Area(id: Self.otherID, name: Self.otherName, figure: ResourceFormat.bytes(rest), bytes: rest, icon: Self.otherIcon, slot: nil)) }
        self.row = row
    }

    /// The whole the areas share, and each band's part of it: the two wide areas, then the row.
    var total: Double { (wide + row).reduce(0) { $0 + $1.bytes } }

    /// Look v2 (mock `.tm`, index.html:1319-1321): the areas in rows of two under the largest, which has a row to itself: `[1st]`,
    /// `[2nd, 3rd]`, `[4th, Other]`. Each row is as tall as its areas' bytes added up.
    var bands: [[Area]] {
        let all = wide + row
        guard let first = all.first else { return [] }
        let rest = Array(all.dropFirst())
        return [[first]] + stride(from: 0, to: rest.count, by: 2).map { Array(rest[$0..<min($0 + 2, rest.count)]) }
    }

    /// The heights of `bands` top to bottom sharing `height` in proportion to their bytes, none shorter than `floor` (as `bandHeights`).
    func heights(of bands: [[Area]], height: Double, floor: Double) -> [Double] {
        let bytes = bands.map { $0.reduce(0) { $0 + $1.bytes } }
        let total = max(bytes.reduce(0, +), 1)
        return Self.widths(bytes, room: height, floor: floor) ?? bytes.map { height * $0 / total }
    }

    /// The heights of the bands, top to bottom (each wide area, then the row), sharing `height` in proportion to their bytes, none
    /// shorter than `floor` (room for a name and figure): with one app far ahead, the second is still a named area, not a bare strip.
    /// In proportion without the floor when `height` cannot give every band its floor.
    func bandHeights(height: Double, floor: Double) -> [Double] {
        let bytes = wide.map(\.bytes) + (row.isEmpty ? [] : [row.reduce(0) { $0 + $1.bytes }])
        let total = max(bytes.reduce(0, +), 1)
        return Self.widths(bytes, room: height, floor: floor) ?? bytes.map { height * $0 / total }
    }

    /// The narrowest a tile of the row is drawn: room for its name and figure inside its padding (the mock's `Docker` · `1.1 GB`).
    static let tileFloor: Double = 72

    /// The row as drawn `width` wide with `gap` between tiles: each tile in proportion to its figure, none narrower than its floor
    /// (`floor`, at least `tileFloor`: the view passes what the tile's name and figure measure, so `675.8 MB` or `tinysift (2)` is
    /// not cut; the room a floored tile takes comes from the others, in proportion). When the tiles cannot all have their floor, the
    /// smallest app's tile gives its room to `Other`, as the mock folds the rest there.
    func fittedRow(width: Double, gap: Double, floor: (Area) -> Double = { _ in tileFloor }) -> [Tile] {
        Self.tilesFitting(row, width: width, gap: gap, floor: floor)
    }

    /// `fittedRow` for any row of areas (look v2's bands of two).
    static func tilesFitting(_ row: [Area], width: Double, gap: Double, floor: (Area) -> Double = { _ in tileFloor }) -> [Tile] {
        var tiles = row
        while !tiles.isEmpty {
            let room = max(0, width - gap * Double(tiles.count - 1))
            if let widths = Self.widths(tiles.map(\.bytes), room: room, floors: tiles.map { max(Self.tileFloor, floor($0)) }) {
                return zip(tiles, widths).map { Tile(area: $0.0, width: $0.1) }
            }
            guard let smallest = tiles.indices.filter({ tiles[$0].slot != nil }).min(by: { tiles[$0].bytes < tiles[$1].bytes }) else {
                return tiles.map { Tile(area: $0, width: room / Double(tiles.count)) }
            }
            let moved = tiles.remove(at: smallest)
            let other = tiles.firstIndex { $0.slot == nil }
            let bytes = moved.bytes + (other.map { tiles[$0].bytes } ?? 0)
            let folded = Area(id: Self.otherID, name: Self.otherName, figure: ResourceFormat.bytes(bytes), bytes: bytes, icon: Self.otherIcon, slot: nil)
            if let other { tiles[other] = folded } else { tiles.append(folded) }
        }
        return []
    }

    /// Widths in proportion to `values` that add up to `room`, none under `floor`; nil when `room` cannot give every one its floor.
    static func widths(_ values: [Double], room: Double, floor: Double) -> [Double]? {
        widths(values, room: room, floors: values.map { _ in floor })
    }

    /// Widths in proportion to `values` that add up to `room`, each at least its own floor; nil when `room` cannot hold the floors.
    static func widths(_ values: [Double], room: Double, floors: [Double]) -> [Double]? {
        guard room >= floors.reduce(0, +) else { return nil }
        var floored = Set<Int>()
        while true {
            let free = room - floored.reduce(0) { $0 + floors[$1] }
            let sum = values.indices.filter { !floored.contains($0) }.reduce(0) { $0 + max(values[$1], 0) }
            let widths = values.indices.map { index in
                floored.contains(index) ? floors[index] : sum > 0 ? free * max(values[index], 0) / sum : free / Double(values.count - floored.count)
            }
            let under = values.indices.filter { !floored.contains($0) && widths[$0] < floors[$0] }
            if under.isEmpty { return widths }
            floored.formUnion(under)
        }
    }

    static let otherID = "other"
    static let otherName = "Other"
    /// `Other`'s mark: the glyph a folded "N more" row draws.
    static let otherIcon = StatsRowIcon.item(.symbol("ellipsis"))

    /// An app's short name on an area: what comes before ` · ` (`Claude Code · tinysift` → `Claude Code`).
    static func short(_ name: String) -> String { name.components(separatedBy: " · ").first ?? name }

    /// Short names for rows shown side by side: the tool's name, but a session's own name (its folder, `tinysift (2)`) wherever two
    /// rows would read the same tool, so two Claude Code sessions are told apart.
    static func shortNames(_ names: [String]) -> [String] {
        let shorts = names.map(short)
        let counts = Dictionary(shorts.map { ($0, 1) }, uniquingKeysWith: +)
        return zip(names, shorts).map { name, short in
            guard counts[short, default: 0] > 1, let range = name.range(of: " · ") else { return short }
            return String(name[range.upperBound...])
        }
    }
}
