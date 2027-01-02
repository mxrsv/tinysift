import CoreGraphics
import Foundation
import Observation

// Edit Board's layout (spec 2026-12-13-widget-board, D4, D24 to D26, D57, D58, D120 to D123, AC7): the order of the tiles on each page
// and the tiles that are hidden. A logic file: the board's pages draw what `arranged` answers, and Edit Board's
// controls call `BoardEditor`.
//
// Public API
//   BoardArrangement.arranged(_:in:)   a strip's tiles as drawn and the ones waiting in the HIDDEN tray
//   BoardEditor                        the window's arrangement, saved on every change, and the edit session
//   BoardTrayLayout                    the HIDDEN tray's lines

/// A page's tiles: its raw value is the key their order is saved under.
enum BoardStripID: String, CaseIterable, Sendable {
    case cleanPage, appsPage, monitorPage

    var label: String {
        switch self {
        case .cleanPage: BoardPage.clean.rawValue
        case .appsPage: BoardPage.apps.rawValue
        case .monitorPage: BoardPage.monitor.rawValue
        }
    }
}

struct BoardArrangement: Equatable, Codable, Sendable {
    /// Tile keys per strip's raw value, hidden ones included, so a restored tile returns to its place.
    private(set) var order: [String: [String]] = [:]
    private(set) var hidden: Set<String> = []

    static let standard = BoardArrangement()

    init() {}

    /// A layout saved before the tabs keeps what it hides; the order of its strips' tiles means nothing on a page's grid.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        order = try saved.decode([String: [String]].self, forKey: .order).filter { BoardStripID(rawValue: $0.key) != nil }
        hidden = try saved.decode(Set<String>.self, forKey: .hidden)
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
        case .network: [BoardMonitor.networkID]
        case .battery: [BoardMonitor.batteryID]
        case .largeFiles, .duplicates, .projects, .docker, .browsers: [key(of: page)]
        default: []
        }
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
        destination(tileID, by: step, in: strip, tiles: tiles) != nil
    }

    /// The nearest index that way where the board looks different: the grid fills a gap with the next tile that fits, so two orders can draw
    /// the same board, and a move between them would seem to do nothing.
    private func destination(_ tileID: String, by step: Int, in strip: BoardStripID, tiles: [BoardTileContent]) -> Int? {
        let visible = movable(tiles, in: strip), now = cells(tiles, in: strip)
        guard step != 0, var index = visible.firstIndex(of: tileID).map({ $0 + step }) else { return nil }
        while visible.indices.contains(index) {
            var moved = self
            moved.move(tileID, to: index, in: strip, tiles: tiles)
            if moved.cells(tiles, in: strip) != now { return index }
            index += step
        }
        return nil
    }

    private func cells(_ tiles: [BoardTileContent], in strip: BoardStripID) -> [String: BoardGrid.Cell] {
        Dictionary(BoardGrid.place(arranged(tiles, in: strip).shown).map { ($0.id, $0.cell) }, uniquingKeysWith: { first, _ in first })
    }

    mutating func move(_ tileID: String, by step: Int, in strip: BoardStripID, tiles: [BoardTileContent]) {
        guard let index = destination(tileID, by: step, in: strip, tiles: tiles) else { return }
        move(tileID, to: index, in: strip, tiles: tiles)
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
    func dropped(_ tileID: String, in strip: BoardStripID, tiles: [BoardTileContent], unit: CGFloat = BoardLayout.Tabs.unit) {
        defer { drag = nil }
        guard let drag, drag.tileID == tileID, !drag.cancelled, let target = drop(in: strip, tiles: tiles, unit: unit)?.index else { return }
        change { $0.move(tileID, to: target, in: strip, tiles: tiles) }
    }

    /// Where the drag under way would put its tile among the page's other tiles, with its insertion line; nil with no drag on this page, or
    /// off its grid. `unit`: the width of the cells it is dragged over.
    func drop(in strip: BoardStripID, tiles: [BoardTileContent], unit: CGFloat = BoardLayout.Tabs.unit) -> BoardGrid.Drop? {
        guard let drag, !drag.cancelled else { return nil }
        return BoardGrid.drop(drag.tileID, at: drag.location, on: BoardGrid.place(arrangement.arranged(tiles, in: strip).shown, unit: unit))
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(arrangement) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}

/// The HIDDEN tray's lines: tiles in order at their width classes, a new line where the next one would pass `room`.
enum BoardTrayLayout {
    static func lines(_ tiles: [BoardTileContent], room: CGFloat) -> [[BoardTileContent]] {
        var lines: [[BoardTileContent]] = []
        var used: CGFloat = 0
        for tile in tiles {
            let width = tile.points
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
