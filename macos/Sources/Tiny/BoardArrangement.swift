import CoreGraphics
import Foundation
import Observation

// Edit Board's layout (spec 2026-12-13-widget-board, D4, D24 to D26, D57, D58, D120 to D123, AC7): the order of the rows, the order of the
// tiles inside each strip and the tiles that are hidden. A logic file: the board's strips draw what `arranged` answers, and Edit Board's
// controls call `BoardEditor`.
//
// Public API
//   BoardArrangement.arranged(_:in:)   a strip's tiles as drawn and the ones waiting in the HIDDEN tray
//   BoardEditor                        the window's arrangement, saved on every change, and the edit session
//   BoardDragMath                      where a dragged tile would drop
//   BoardTrayLayout                    the HIDDEN tray's lines

/// One strip of the board.
enum BoardStripID: String, CaseIterable, Sendable {
    case storage, apps, clean, system, agents

    var label: String {
        switch self {
        case .storage: BoardSystem.storageLabel
        case .system: BoardSystem.label
        case .clean: BoardClean.label
        case .apps: BoardApps.label
        case .agents: BoardAgents.label
        }
    }

    /// The row the strip is drawn in: CLEAN alone, the others in pairs (D26, D295).
    var row: BoardRowID {
        switch self {
        case .storage, .apps: .storageAndApps
        case .clean: .clean
        case .system, .agents: .systemAndAgents
        }
    }
}

/// One row of the board, the unit that moves up and down (D26). A layout saved with earlier rows keeps its tiles
/// (`BoardArrangement.init(from:)`).
enum BoardRowID: String, CaseIterable, Sendable {
    case storageAndApps, clean, systemAndAgents

    /// The row's strips, in order, and its name to VoiceOver and in the arrows' help.
    var strips: [BoardStripID] { BoardStripID.allCases.filter { $0.row == self } }
    var name: String { strips.map(\.label).joined(separator: " and ") }
}

struct BoardArrangement: Equatable, Codable, Sendable {
    /// Rows by raw value, as saved; empty is the default order.
    private(set) var rows: [String] = []
    /// Tile keys per strip's raw value, hidden ones included, so a restored tile returns to its place.
    private(set) var order: [String: [String]] = [:]
    private(set) var hidden: Set<String> = []

    static let standard = BoardArrangement()

    /// The rows D295 replaced, each with the one that took its place.
    private static let earlierRows = ["storageAndClean": BoardRowID.storageAndApps.rawValue, "toolsAndApps": BoardRowID.clean.rawValue]
    /// The strip whose tiles D295 moved into CLEAN, after CLEAN's own.
    private static let earlierTools = "tools"

    init() {}

    /// A layout saved before D295 opens in today's strips: its rows keep their order and TOOLS' tiles the order the person gave them.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        rows = try saved.decode([String].self, forKey: .rows).map { Self.earlierRows[$0] ?? $0 }
        order = try saved.decode([String: [String]].self, forKey: .order)
        hidden = try saved.decode(Set<String>.self, forKey: .hidden)
        if let tools = order.removeValue(forKey: Self.earlierTools) {
            let clean = order[BoardStripID.clean.rawValue] ?? [Self.key(of: .projects)]
            order[BoardStripID.clean.rawValue] = clean + tools.filter { !clean.contains($0) }
        }
    }

    /// A tile's key in the saved layout. A tool's tile id is its page's title, which can be renamed, so its key is the page's case name;
    /// every other tile's id is stable already (a limit tile's holds its tool and account, D122). The tile that says no agent runs stands
    /// in for Sessions, so it hides and comes back with it.
    static func key(_ tileID: String) -> String {
        if tileID == "agents-none" { return "sessions" }
        return BoardLayout.toolScreens.first { $0.rawValue == tileID }.map(key(of:)) ?? tileID
    }

    static func key(of tool: AppState.Screen) -> String { "tool.\(String(describing: tool))" }

    /// A tile with no hide control and no drag: Smart Clean (D58).
    static func isLocked(_ tileID: String) -> Bool { tileID == "smart-clean" }

    /// The tiles whose sidebar page was hidden in Settings, for the board's first opening (D123).
    static func keys(hiding page: AppState.Screen) -> [String] {
        switch page {
        case .cpu: ["cpu"]
        case .memory: ["memory"]
        case .storage: ["disk"]
        case .apps: ["applications"]
        case .loginItems: ["login-items"]
        case .agents: AgentTool.allCases.map { "limit-\($0.rawValue)" } + ["sessions"]
        case .largeFiles, .duplicates, .projects, .docker, .browsers: [key(of: page)]
        default: []
        }
    }

    var rowOrder: [BoardRowID] {
        Self.merged(saved: rows.filter { BoardRowID(rawValue: $0) != nil }, defaults: BoardRowID.allCases.map(\.rawValue))
            .compactMap(BoardRowID.init)
    }

    /// The saved order with every key of `defaults` in it: a key the save does not know goes after the key it follows by default, so a
    /// tile new to the board appears in its default place. A saved key that is absent today keeps its place for when it comes back.
    static func merged(saved: [String], defaults: [String]) -> [String] {
        var seen = Set<String>()
        var result = saved.filter { seen.insert($0).inserted }
        var previous: String?
        for key in defaults {
            if !seen.contains(key) {
                seen.insert(key)
                let at = previous.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
                result.insert(key, at: at)
            }
            previous = key
        }
        return result
    }

    /// `tiles` as the strip draws them: the tiles that can move in the saved order without the hidden ones, then the locked ones as
    /// derived, or the locked ones first where the strip derives them first (Smart Clean beside the Trash, D273); and the hidden ones, for
    /// the tray.
    func arranged(_ tiles: [BoardTileContent], in strip: BoardStripID) -> (shown: [BoardTileContent], hidden: [BoardTileContent]) {
        let free = tiles.filter { !Self.isLocked($0.id) }
        let full = fullOrder(free, in: strip)
        let rank = Dictionary(uniqueKeysWithValues: full.enumerated().map { ($1, $0) })
        let sorted = free.sorted { rank[Self.key($0.id), default: 0] < rank[Self.key($1.id), default: 0] }
        let movable = sorted.filter { !hidden.contains(Self.key($0.id)) }, locked = tiles.filter { Self.isLocked($0.id) }
        let leads = tiles.first.map { Self.isLocked($0.id) } ?? false
        return (leads ? locked + movable : movable + locked, sorted.filter { hidden.contains(Self.key($0.id)) })
    }

    private func fullOrder(_ free: [BoardTileContent], in strip: BoardStripID) -> [String] {
        Self.merged(saved: order[strip.rawValue] ?? [], defaults: free.map { Self.key($0.id) })
    }

    /// The ids of the strip's tiles that can move and are shown, in drawn order.
    func movable(_ tiles: [BoardTileContent], in strip: BoardStripID) -> [String] {
        arranged(tiles, in: strip).shown.map(\.id).filter { !Self.isLocked($0) }
    }

    /// Puts `tileID` at `index` among the strip's other shown tiles that can move. A tile that is not one of this strip's, is locked,
    /// is hidden or stands alone moves nowhere (D4: never to another strip).
    mutating func move(_ tileID: String, to index: Int, in strip: BoardStripID, tiles: [BoardTileContent]) {
        let visible = movable(tiles, in: strip)
        guard visible.contains(tileID), visible.count > 1 else { return }
        let others = visible.filter { $0 != tileID }.map(Self.key)
        let key = Self.key(tileID)
        var full = fullOrder(tiles.filter { !Self.isLocked($0.id) }, in: strip)
        full.removeAll { $0 == key }
        let at = min(max(index, 0), others.count)
        if at < others.count, let before = full.firstIndex(of: others[at]) {
            full.insert(key, at: before)
        } else if let last = others.last, let after = full.firstIndex(of: last) {
            full.insert(key, at: after + 1)
        } else {
            full.append(key)
        }
        order[strip.rawValue] = full
    }

    /// Whether Move Left (`-1`) or Move Right (`1`) has somewhere to go (D26).
    func canMove(_ tileID: String, by step: Int, in strip: BoardStripID, tiles: [BoardTileContent]) -> Bool {
        let visible = movable(tiles, in: strip)
        guard let index = visible.firstIndex(of: tileID) else { return false }
        return visible.indices.contains(index + step)
    }

    mutating func move(_ tileID: String, by step: Int, in strip: BoardStripID, tiles: [BoardTileContent]) {
        guard canMove(tileID, by: step, in: strip, tiles: tiles), let index = movable(tiles, in: strip).firstIndex(of: tileID) else { return }
        move(tileID, to: index + step, in: strip, tiles: tiles)
    }

    mutating func hide(_ tileID: String) {
        guard !Self.isLocked(tileID) else { return }
        hidden.insert(Self.key(tileID))
    }

    mutating func show(_ tileID: String) {
        hidden.remove(Self.key(tileID))
    }

    mutating func hide(keys: [String]) {
        hidden.formUnion(keys)
    }

    func canMove(_ row: BoardRowID, by step: Int) -> Bool {
        guard let index = rowOrder.firstIndex(of: row) else { return false }
        return rowOrder.indices.contains(index + step)
    }

    mutating func move(_ row: BoardRowID, by step: Int) {
        guard canMove(row, by: step) else { return }
        var next = rowOrder
        guard let index = next.firstIndex(of: row) else { return }
        next.swapAt(index, index + step)
        rows = next.map(\.rawValue)
    }
}

/// The window's board layout and its edit session. Every change is saved at once; there is no Cancel.
@MainActor @Observable
final class BoardEditor {
    static let storageKey = "board.arrangement"

    private(set) var arrangement: BoardArrangement
    private(set) var editing = false
    /// The layout Reset Board replaced, while Undo Reset is offered: until Done (D57, D121).
    private(set) var beforeReset: BoardArrangement?
    /// The tile a click selected while editing: its ring, and nothing opens.
    var selected: String?
    /// The tile under the pointer's drag and how far it has gone; nil when nothing is dragged.
    private(set) var drag: Drag?
    /// The edit controls that hold keyboard focus: while there is one, Return is that control's and not Done.
    private(set) var keyboardFocus: Set<String> = []

    struct Drag: Equatable {
        let tileID: String
        var translation: CGSize
        /// The pointer, from the leading top corner of the strip's first tile.
        var location: CGPoint
        /// Esc ended this drag: the rest of the gesture moves nothing.
        var cancelled = false
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        arrangement = defaults.data(forKey: Self.storageKey).flatMap { try? JSONDecoder().decode(BoardArrangement.self, from: $0) } ?? .standard
    }

    /// The board's first opening takes the pages hidden in Settings › Monitor into the HIDDEN tray, once: with a layout saved, the
    /// setting is not read again (D123).
    func seed(hiddenPages: @autoclosure () -> Set<AppState.Screen>) {
        guard defaults.object(forKey: Self.storageKey) == nil else { return }
        var first = BoardArrangement.standard
        first.hide(keys: hiddenPages().flatMap(BoardArrangement.keys(hiding:)))
        arrangement = first
        save()
    }

    func begin() {
        editing = true
        selected = nil
        drag = nil
        keyboardFocus = []
    }

    func keyboardFocus(_ control: String, _ focused: Bool) {
        if focused { keyboardFocus.insert(control) } else { keyboardFocus.remove(control) }
    }

    func done() {
        guard editing else { return }
        editing = false
        beforeReset = nil
        selected = nil
        drag = nil
        keyboardFocus = []
    }

    /// Esc: a drag under way is put back; otherwise Edit Board closes.
    func escape() {
        if let drag, !drag.cancelled {
            self.drag?.cancelled = true
        } else {
            done()
        }
    }

    func change(_ edit: (inout BoardArrangement) -> Void) {
        var next = arrangement
        edit(&next)
        guard next != arrangement else { return }
        arrangement = next
        save()
    }

    func reset() {
        guard arrangement != .standard else { return }
        beforeReset = arrangement
        arrangement = .standard
        save()
    }

    func undoReset() {
        guard let previous = beforeReset else { return }
        beforeReset = nil
        arrangement = previous
        save()
    }

    func dragged(_ tileID: String, by translation: CGSize, at location: CGPoint) {
        if drag?.tileID == tileID {
            drag?.translation = translation
            drag?.location = location
        } else {
            drag = Drag(tileID: tileID, translation: translation, location: location)
            selected = tileID
        }
    }

    /// The gesture ended: the tile drops where its insertion line stood, or stays put after Esc or outside its strip.
    func dropped(_ tileID: String, in strip: BoardStripID, tiles: [BoardTileContent]) {
        defer { drag = nil }
        guard let drag, drag.tileID == tileID, !drag.cancelled, let target = dropTarget(in: strip, tiles: tiles) else { return }
        change { $0.move(tileID, to: target, in: strip, tiles: tiles) }
    }

    /// Where the drag under way would put its tile among the strip's other tiles; nil with no drag in this strip, or outside it.
    func dropTarget(in strip: BoardStripID, tiles: [BoardTileContent]) -> Int? {
        guard let drag, !drag.cancelled else { return nil }
        let visible = arrangement.arranged(tiles, in: strip).shown.filter { !BoardArrangement.isLocked($0.id) }
        guard let from = visible.firstIndex(where: { $0.id == drag.tileID }) else { return nil }
        let widths = arrangement.arranged(tiles, in: strip).shown.map(\.width)
        guard BoardDragMath.isInside(drag.location, widths: widths) else { return nil }
        return BoardDragMath.target(widths: visible.map(\.width.points), from: from, translation: drag.translation)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(arrangement) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}

/// Where a dragged tile drops among its strip's tiles that can move, which stand together with `BoardLayout.gap` between them.
enum BoardDragMath {
    /// How far the first tile that can move stands from the strip's first: the locked tiles before it.
    static func lead(_ shown: [BoardTileContent]) -> CGFloat {
        shown.prefix { BoardArrangement.isLocked($0.id) }.reduce(0) { $0 + $1.width.points + BoardLayout.gap }
    }

    /// Whether `point`, from the leading top corner of the strip's first tile, is on the strip, its padding included. A drop anywhere
    /// else puts the tile back.
    static func isInside(_ point: CGPoint, widths: [BoardLayout.Width]) -> Bool {
        let pad = BoardLayout.stripPadding
        return CGRect(x: -pad, y: -pad, width: BoardLayout.stripWidth(widths), height: BoardLayout.stripHeight).contains(point)
    }

    /// The index among the other tiles: how many of them have their middle left of the dragged tile's.
    static func target(widths: [CGFloat], from: Int, translation: CGSize) -> Int? {
        guard widths.indices.contains(from) else { return nil }
        let middle = left(of: from, widths: widths) + widths[from] / 2 + translation.width
        return widths.indices.filter { $0 != from && left(of: $0, widths: widths) + widths[$0] / 2 < middle }.count
    }

    /// The insertion line's x from the first movable tile's left edge, in the middle of a gap; nil where the drop would change nothing.
    static func line(widths: [CGFloat], from: Int, target: Int) -> CGFloat? {
        guard widths.indices.contains(from), target != from else { return nil }
        let others = widths.indices.filter { $0 != from }
        guard !others.isEmpty, (0...others.count).contains(target) else { return nil }
        if target < others.count { return left(of: others[target], widths: widths) - BoardLayout.gap / 2 }
        let last = others[others.count - 1]
        return left(of: last, widths: widths) + widths[last] + BoardLayout.gap / 2
    }

    private static func left(of index: Int, widths: [CGFloat]) -> CGFloat {
        widths[..<index].reduce(0, +) + CGFloat(index) * BoardLayout.gap
    }
}

/// The HIDDEN tray's lines: tiles in order at their width classes, a new line where the next one would pass `room`.
enum BoardTrayLayout {
    static func lines(_ tiles: [BoardTileContent], room: CGFloat) -> [[BoardTileContent]] {
        var lines: [[BoardTileContent]] = []
        var used: CGFloat = 0
        for tile in tiles {
            let width = tile.width.points
            if let last = lines.indices.last, used + BoardLayout.gap + width <= room {
                lines[last].append(tile)
                used += BoardLayout.gap + width
            } else {
                lines.append([tile])
                used = width
            }
        }
        return lines
    }
}
