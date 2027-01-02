import CoreGraphics
import Foundation

// The tabs' tiles in three sizes on one grid (spec 2026-12-13-widget-board, D350): four columns, a page's tiles in one strip, and a tile's size set by what
// it is for, never by its figure. A logic file: `BoardGridStrip` and Edit Board draw what `place` answers.
//
// Public API
//   BoardGrid.clean, apps, monitor   a page's tiles in their first order, with what a large one shows under its figure
//   BoardGrid.place(_:)              the shown tiles at their sizes, and where each stands
//   BoardGrid.drop(...)              where a dragged tile would land

extension BoardTileContent {
    /// What a large tile shows under its figure.
    enum Detail: Equatable {
        /// The largest things its figure adds up, each with its own.
        case rows([Row])
        /// The disk's dots, one per 1%: `used` of 100 white.
        case dots(used: Int)
        /// The last hour in CPU's colour.
        case chart(LookLine)
        /// The tool's limits, a bar each.
        case limits([BoardAgents.Limit])
        /// Installed apps by bundle path, drawn as their own icons.
        case apps([String])
    }

    struct Row: Equatable {
        let symbol: String
        let name: String
        /// The size alone: whether it is a floor or a ceiling is the tile's caption to say.
        let amount: String
        /// With its own mark, for VoiceOver.
        let spoken: String
    }

    /// What a large tile writes in place of its figure and its caption: the number with its unit alone, and in the caption the words that stand
    /// around it on a smaller tile.
    struct LargeWords: Equatable {
        let figure: String
        let caption: String
    }

    /// The tile on cells `unit` wide.
    func standing(on unit: CGFloat) -> BoardTileContent {
        var tile = self
        tile.unit = unit
        return tile
    }

    /// What VoiceOver adds for a large tile: what its detail says that its figure and caption do not.
    var spokenDetail: String? {
        guard tall, let detail else { return nil }
        switch detail {
        case .rows(let rows): return rows.isEmpty ? nil : rows.map { "\($0.name) \($0.spoken)" }.joined(separator: ", ")
        case .limits(let limits):
            let others = limits.dropFirst().compactMap { limit in
                limit.window.map { "\(limit.isLow && !(grain != nil && limit.isOld) ? "warning, " : "")\(limit.percentLeft)% of \($0.lowercased()) limit left\(limit.runsOut.map { " · out ~\($0)" } ?? "")" }
            }
            let said = [limits.first?.time].compactMap { $0 } + others
            return said.isEmpty ? nil : said.joined(separator: ", ")
        case .dots, .chart, .apps: return nil
        }
    }
}

enum BoardGrid {
    static let columns = 4
    /// The rows the tabs' window holds.
    static let rows = 4
    /// How many rows, limits and app icons a large tile holds.
    static let detailRows = 3
    static let detailLimits = 2
    static let detailApps = 8

    /// A tile's place in cells.
    struct Cell: Equatable {
        var column: Int
        var row: Int
        var width: Int
        var height: Int
    }

    struct Placed: Equatable, Identifiable {
        /// At the size it is drawn at.
        let tile: BoardTileContent
        let cell: Cell
        /// In the tiles' own points, before the board enlarges them (`BoardTileSize`), from the grid's leading top corner.
        var frame: CGRect { BoardGrid.frame(cell, unit: tile.unit) }
        /// Its line can show a bar, so every value on it keeps the bar's lane (D231).
        let lane: Bool

        var id: String { tile.id }
    }

    // MARK: The pages' tiles

    static func clean(storage: [BoardTileContent], smart: BoardTileContent, tools: [BoardTileContent]) -> [BoardTileContent] {
        let lead: [AppState.Screen] = [.projects, .largeFiles], last: [AppState.Screen] = [.duplicates, .browsers, .docker]
        func pick(_ screens: [AppState.Screen]) -> [BoardTileContent] { screens.compactMap { screen in tools.first { $0.id == screen.rawValue } } }
        let disk = storage.filter { $0.id == diskID }
        return [smart] + disk + pick(lead) + storage.filter { $0.id != diskID } + pick(last)
    }

    /// `icons`: the installed apps' bundle paths, the largest app first. `sizing`: the apps are counted and their sizes, which order the
    /// icons, are still being read.
    static func apps(_ apps: BoardApps, icons: [String], sizing: Bool = false) -> [BoardTileContent] {
        (apps.tiles + apps.manage).map { tile in
            guard tile.id == BoardApps.applicationsID else { return tile }
            var tile = tile
            tile.awaitsDetail = sizing && icons.isEmpty
            if !icons.isEmpty { tile.detail = .apps(Array(icons.prefix(detailApps))) }
            return tile
        }
    }

    /// `windows`: every window of each tool's limits, the shortest first; a tile holds the first one alone. The first limit stands beside CPU.
    static func monitor(system: [BoardTileContent], limits: [BoardTileContent], activity: [BoardTileContent], cpuLine: LookLine,
                        windows: [BoardAgents.Limit]) -> [BoardTileContent] {
        let cpu = system.filter { $0.id == cpuID }.map { tile in
            var tile = tile
            if !cpuLine.isEmpty { tile.detail = .chart(cpuLine) }
            return tile
        }
        let limits = limits.map { tile in
            guard let limit = tile.limit, limit.window != nil else { return tile }
            var tile = tile
            let own = windows.filter { $0.tool == limit.tool && $0.account == limit.account && $0.window != nil && $0.window != limit.window }
            tile.detail = .limits(Array(([limit] + own).prefix(detailLimits)))
            return tile
        }
        // Heat goes to the last line, so Memory and Battery share theirs with a second limit.
        let heat = system.filter { $0.id == BoardMonitor.heatID }
        let rest = system.filter { $0.id != cpuID && $0.id != BoardMonitor.heatID }
        let network = activity.filter { $0.id == BoardMonitor.networkID }
        return cpu + Array(limits.prefix(1)) + rest + Array(limits.dropFirst()) + network + heat + activity.filter { $0.id != BoardMonitor.networkID }
    }

    static let diskID = "disk"
    private static let cpuID = "cpu"

    // MARK: Sizes

    /// How many columns and rows a tile takes when it has its own size (D350): what a tab leads with is large, a figure with a longer line
    /// under it is medium, the rest small. `firstLimit`: it is the page's first limit, and in grains the only one.
    static func size(_ tile: BoardTileContent, firstLimit: Bool) -> (width: Int, height: Int) {
        switch tile.id {
        case BoardClean.smartCleanID, diskID, cpuID, BoardApps.applicationsID: return (2, 2)
        case AppState.Screen.projects.rawValue, AppState.Screen.largeFiles.rawValue, BoardApps.updatesID: return (2, 1)
        // In grains a chart over time is wide (D362).
        case "memory", BoardMonitor.networkID: return (tile.grain == nil ? 1 : 2, 1)
        default: return tile.limit == nil ? (1, 1) : (2, firstLimit && tile.grain != .bare ? 2 : 1)
        }
    }

    /// The tiles on the grid, in their order: each at the first place it fits, then the short lines widened, so the grid has no hole. Large
    /// tiles give up a row, the last one first, while something would stand empty, a small tile would be wider than two columns, or the page
    /// would pass its rows. `unit`: a cell's width, a tab's own (D373).
    static func place(_ tiles: [BoardTileContent], unit: CGFloat = BoardLayout.Tabs.unit) -> [Placed] {
        let tiles = tiles.map { $0.standing(on: unit) }
        let first = tiles.firstIndex { $0.limit != nil }
        let several = tiles.filter { $0.limit != nil && $0.grain != nil }.count > 1
        var sizes = tiles.indices.map { size(tiles[$0], firstLimit: $0 == first && !several) }
        while true {
            let packed = pack(sizes)
            let large = sizes.lastIndex { $0.height > 1 }
            if let cells = widened(packed) {
                let stretched = zip(cells, sizes).contains { $0.width > 2 && $1.width == 1 }
                let tooTall = (cells.map { $0.row + $0.height }.max() ?? 0) > rows
                if large == nil || !stretched && !tooTall { return placed(tiles, cells) }
            }
            // Tiles one row high always fill their lines, so this ends with no large tile left at the latest.
            guard let large else { return placed(tiles, packed) }
            sizes[large].height = 1
        }
    }

    private static func pack(_ sizes: [(width: Int, height: Int)]) -> [Cell] {
        var taken: Set<[Int]> = []
        return sizes.map { size in
            var at = 0
            while true {
                let row = at / columns, column = at % columns
                at += 1
                guard column + size.width <= columns else { continue }
                let cells = (row..<row + size.height).flatMap { row in (column..<column + size.width).map { [row, $0] } }
                guard taken.isDisjoint(with: cells) else { continue }
                taken.formUnion(cells)
                return Cell(column: column, row: row, width: size.width, height: size.height)
            }
        }
    }

    /// The cells with every hole given to the tiles on its line, the narrowest first; nil where a hole has no tile to give it to.
    private static func widened(_ cells: [Cell]) -> [Cell]? {
        var cells = cells
        for row in 0..<(cells.map { $0.row + $0.height }.max() ?? 0) {
            let tall = cells.filter { $0.height > 1 && ($0.row..<$0.row + $0.height).contains(row) }
            var start = 0
            while start < columns {
                if let block = tall.first(where: { $0.column == start }) {
                    start += block.width
                    continue
                }
                let end = tall.map(\.column).filter { $0 > start }.min() ?? columns
                let line = cells.indices.filter { cells[$0].height == 1 && cells[$0].row == row && (start..<end).contains(cells[$0].column) }
                    .sorted { cells[$0].column < cells[$1].column }
                guard !line.isEmpty else { return nil }
                for _ in 0..<(end - start - line.reduce(0) { $0 + cells[$1].width }) {
                    let narrowest = line.map { cells[$0].width }.min() ?? 0
                    if let index = line.last(where: { cells[$0].width == narrowest }) { cells[index].width += 1 }
                }
                for index in line {
                    cells[index].column = start
                    start += cells[index].width
                }
            }
        }
        return cells
    }

    private static func placed(_ tiles: [BoardTileContent], _ cells: [Cell]) -> [Placed] {
        let figures = Set(tiles.filter { $0.figure != nil }.map(\.id))
        return zip(tiles, cells).map { tile, cell in
            var tile = tile
            if let other = tile.captionSaidBy, figures.contains(other) { tile.caption = nil }
            let line = zip(tiles, cells).filter { $1.height == 1 && $1.row == cell.row }.map(\.0)
            return Placed(tile: fitted(tile, cell), cell: cell, lane: cell.height == 1 && line.contains(where: \.barLane))
        }
    }

    /// The tile at its size: a small one keeps what its width holds.
    private static func fitted(_ tile: BoardTileContent, _ cell: Cell) -> BoardTileContent {
        var tile = tile
        tile.width = [.one, .two, .three, .four][cell.width - 1]
        tile.tall = cell.height > 1
        if tile.tall, let words = tile.largeWords {
            if tile.fromLastScan {
                // The caption says when that scan ran (D353), so VoiceOver alone keeps how sure the size is.
                tile.spokenFigure = tile.spokenFigure ?? tile.figure
            } else {
                tile.caption = words.caption
                tile.shortCaption = nil
            }
            tile.state = .value(words.figure)
        }
        // A limit's time stands over its own bar.
        if tile.tall, case .limits? = tile.detail { tile.caption = tile.shortCaption ?? tile.caption }
        if case .dots(let used)? = tile.graphic {
            tile.lead = cell.width > 2
            if cell.width < 3 { tile.graphic = .halfDots(used: used) }
        }
        if !tile.tall, cell.width < 3 {
            // Two cells hold the free figure alone on its line; VoiceOver still says the week's change.
            tile.diskBar?.change = nil
        }
        if tile.id == BoardMonitor.networkID, cell.width == 1 {
            // `2.4 MB/s` over `120 KB/s up`: no room for the line, nor for the word its caption already implies.
            tile.graphic = nil
            if case .value(let rate) = tile.state, rate.hasSuffix(BoardMonitor.down) {
                tile.spokenFigure = rate
                tile.state = .value(String(rate.dropLast(BoardMonitor.down.count)))
            }
        }
        return tile
    }

    // MARK: Points

    static func frame(_ cell: Cell, unit: CGFloat = BoardLayout.Tabs.unit) -> CGRect {
        let step = unit + BoardLayout.gap
        return CGRect(x: CGFloat(cell.column) * step, y: CGFloat(cell.row) * (BoardLayout.tileHeight + BoardLayout.gap), width: CGFloat(cell.width) * step - BoardLayout.gap,
                      height: height(tall: cell.height > 1))
    }

    /// The part of a tile its popover hangs from, in the drawn tile's own points: the whole tile, or near the strip's ends a part far enough
    /// in that the popover stays inside the window around a strip `strip` wide (D362, D373). It keeps the tile's height, so a popover with no room under it still opens over it.
    static func popoverAnchor(_ frame: CGRect, scale: CGFloat, strip: CGFloat = BoardLayout.Tabs.strip) -> CGRect {
        let drawn = CGRect(x: frame.minX * scale, y: 0, width: frame.width * scale, height: frame.height * scale)
        let pad = BoardLayout.stripPadding * scale
        let first = BoardLayout.Popover.width / 2 + BoardLayout.Popover.shadow - BoardLayout.Tabs.sides - pad
        let last = strip - 2 * pad - first
        let middle = min(max(drawn.midX, first), last)
        let half = min(middle - drawn.minX, drawn.maxX - middle)
        return CGRect(x: middle - half - drawn.minX, y: 0, width: 2 * half, height: drawn.height)
    }

    static func height(tall: Bool) -> CGFloat { tall ? 2 * BoardLayout.tileHeight + BoardLayout.gap : BoardLayout.tileHeight }

    /// A drop on the grid: the tile's new index among the others that can move, and where the insertion line stands; no line where the drop
    /// changes nothing.
    struct Drop: Equatable {
        let index: Int
        var line: CGRect?
    }

    /// Before or after the tile under the pointer, or the nearest one; nil off the grid, its padding included.
    static func drop(_ dragged: String, at point: CGPoint, on placed: [Placed]) -> Drop? {
        let pad = BoardLayout.stripPadding
        guard placed.reduce(CGRect.null, { $0.union($1.frame) }).insetBy(dx: -pad, dy: -pad).contains(point) else { return nil }
        let movable = placed.filter { !BoardArrangement.isLocked($0.id) }
        guard let from = movable.firstIndex(where: { $0.id == dragged }) else { return nil }
        func distance(_ frame: CGRect) -> CGFloat {
            hypot(max(frame.minX - point.x, 0, point.x - frame.maxX), max(frame.minY - point.y, 0, point.y - frame.maxY))
        }
        guard let over = movable.indices.min(by: { distance(movable[$0].frame) < distance(movable[$1].frame) }) else { return nil }
        guard over != from else { return Drop(index: from) }
        let frame = movable[over].frame, after = point.x > frame.midX
        let index = (over > from ? over - 1 : over) + (after ? 1 : 0)
        guard index != from else { return Drop(index: from) }
        let x = after ? frame.maxX + BoardLayout.gap / 2 : frame.minX - BoardLayout.gap / 2
        return Drop(index: index, line: CGRect(x: x - BoardLayout.Edit.line / 2, y: frame.minY, width: BoardLayout.Edit.line, height: frame.height))
    }
}
