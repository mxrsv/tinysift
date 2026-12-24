import CoreGraphics
import Foundation

/// Edit Board (spec 2026-12-13-widget-board, AC7): what can hide and move, where it lands, the rows, Reset Board with Undo, the saved
/// layout and its keys, the first opening's hidden pages, a drag's drop and the HIDDEN tray's lines.
@MainActor enum BoardEditTests {
    static func run() throws {
        try smartCleanHasNoHideControl()
        try generatedTilesAreLocked()
        try aTileReordersInsideItsStrip()
        try aTileNeverCrossesStrips()
        try aHiddenTileComesBackToItsPlace()
        try aTileNewToTheBoardTakesItsDefaultPlace()
        try rowsReorderWithToolsAndAppsAsOne()
        try resetIsUndoneUntilDone()
        try theLayoutSurvivesARelaunch()
        try keysAreNotPageTitles()
        try hiddenPagesSeedTheTrayOnce()
        try aDragDropsWhereItsLineStands()
        try escapePutsADragBack()
        try theTrayWraps()
        try aRetiredTileLeavesTheSavedLayoutWorking()
        print("PASS: 15 Edit Board checks (Smart Clean cannot hide, locked tiles, reorder in a strip, no cross-strip move, a hidden tile's place, a new tile's place, rows, Reset with Undo, the saved layout, stable keys, hidden pages once, drag, Esc, tray lines, a retired tile's saved place)")
    }

    private static func tile(_ id: String, _ width: BoardLayout.Width = .one) -> BoardTileContent {
        BoardTileContent(id: id, label: id, glyph: .symbol("circle"), width: width, state: .value("1"))
    }

    /// Four ids, so a tile has two others to move between; `pressure` is the tile SYSTEM no longer has (D253).
    private static let system = ["cpu", "memory", "pressure", "disk"].map { tile($0) }

    private static func shown(_ layout: BoardArrangement, _ tiles: [BoardTileContent], _ strip: BoardStripID = .system) -> [String] {
        layout.arranged(tiles, in: strip).shown.map(\.id)
    }

    private static func smartCleanHasNoHideControl() throws {
        var layout = BoardArrangement.standard
        try check(BoardArrangement.isLocked("smart-clean"), "Smart Clean has no hide control (D58)")
        layout.hide("smart-clean")
        try check(layout == .standard, "and hiding it changes nothing")
    }

    private static func generatedTilesAreLocked() throws {
        for id in ["clean-xc", "clean-more", "session-42", "sessions-more", "agents-none"] {
            try check(BoardArrangement.isLocked(id), "\(id) is generated, so it is locked (D25)")
        }
        for id in ["cpu", "disk", "applications", "login-items", "limit-codex", "limit-claudeCode-work"] {
            try check(!BoardArrangement.isLocked(id), "\(id) is a fixed tile (D25, D122)")
        }
        let agents = [tile("limit-claudeCode"), tile("limit-codex"), tile("session-1"), tile("sessions-more")]
        var layout = BoardArrangement.standard
        layout.move("session-1", to: 0, in: .agents, tiles: agents)
        try check(layout == .standard, "a session tile does not move")
        layout.move("limit-codex", to: 0, in: .agents, tiles: agents)
        try check(shown(layout, agents, .agents) == ["limit-codex", "limit-claudeCode", "session-1", "sessions-more"],
                  "a limit tile moves ahead of the other, the sessions stay last")
        try check(!layout.canMove("limit-claudeCode", by: 1, in: .agents, tiles: agents), "the last fixed tile cannot move right onto a session")
    }

    private static func aTileReordersInsideItsStrip() throws {
        var layout = BoardArrangement.standard
        layout.move("disk", to: 0, in: .system, tiles: system)
        try check(shown(layout, system) == ["disk", "cpu", "memory", "pressure"], "to the front")
        layout.move("disk", by: 1, in: .system, tiles: system)
        try check(shown(layout, system) == ["cpu", "disk", "memory", "pressure"], "Move Right")
        layout.move("pressure", by: -1, in: .system, tiles: system)
        try check(shown(layout, system) == ["cpu", "disk", "pressure", "memory"], "Move Left")
        try check(!layout.canMove("cpu", by: -1, in: .system, tiles: system) && !layout.canMove("memory", by: 1, in: .system, tiles: system),
                  "an edge tile's Move Left or Move Right is off (D26)")
    }

    private static func aTileNeverCrossesStrips() throws {
        var layout = BoardArrangement.standard
        let apps = ["applications", "login-items"].map { tile($0) }
        layout.move("cpu", to: 0, in: .apps, tiles: apps)
        try check(layout == .standard, "a tile that is not the strip's moves nowhere (D4)")
    }

    private static func aHiddenTileComesBackToItsPlace() throws {
        var layout = BoardArrangement.standard
        layout.move("disk", to: 1, in: .system, tiles: system)
        layout.hide("disk")
        try check(shown(layout, system) == ["cpu", "memory", "pressure"], "hidden tiles leave the strip")
        try check(layout.arranged(system, in: .system).hidden.map(\.id) == ["disk"], "and wait in the tray")
        layout.move("pressure", to: 0, in: .system, tiles: system)
        layout.show("disk")
        try check(shown(layout, system) == ["pressure", "cpu", "disk", "memory"], "it returns after the tile it followed: \(shown(layout, system))")
    }

    private static func aTileNewToTheBoardTakesItsDefaultPlace() throws {
        var layout = BoardArrangement.standard
        let before = [tile("cpu"), tile("memory"), tile("disk")]
        layout.move("disk", to: 0, in: .system, tiles: before)
        try check(shown(layout, system) == ["disk", "cpu", "memory", "pressure"], "a new tile goes after the tile it follows by default")
        layout.hide("memory")
        try check(shown(layout, before) == ["disk", "cpu"] && shown(layout, system) == ["disk", "cpu", "pressure"], "and a hidden one stays hidden")
    }

    private static func rowsReorderWithToolsAndAppsAsOne() throws {
        var layout = BoardArrangement.standard
        try check(layout.rowOrder == [.system, .clean, .toolsAndApps, .agents], "the default order")
        try check(BoardStripID.tools.row == BoardStripID.apps.row, "TOOLS and APPS are one row (D26)")
        try check(!layout.canMove(.system, by: -1) && !layout.canMove(.agents, by: 1), "the first row cannot go up, nor the last down")
        layout.move(.toolsAndApps, by: -1)
        try check(layout.rowOrder == [.system, .toolsAndApps, .clean, .agents], "the pair moves up together")
        layout.move(.system, by: -1)
        try check(layout.rowOrder == [.system, .toolsAndApps, .clean, .agents], "an edge move changes nothing")
    }

    private static func defaults() -> UserDefaults {
        let name = "board-edit-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private static func resetIsUndoneUntilDone() throws {
        let store = defaults()
        let editor = BoardEditor(defaults: store)
        editor.begin()
        editor.change { $0.hide("cpu"); $0.move(.clean, by: -1) }
        let mine = editor.arrangement
        editor.reset()
        try check(editor.arrangement == .standard && editor.beforeReset == mine, "Reset Board acts at once and offers Undo (D57)")
        editor.reset()
        try check(editor.beforeReset == mine, "a second reset of a standard board keeps what Undo brings back")
        editor.undoReset()
        try check(editor.arrangement == mine && editor.beforeReset == nil, "Undo Reset restores the layout")
        editor.reset()
        editor.done()
        editor.begin()
        try check(editor.beforeReset == nil && editor.arrangement == .standard, "Done forgets the Undo (D121)")
    }

    /// D253: a layout saved while SYSTEM had Pressure, moved or hidden there, still draws and moves the three tiles left.
    private static func aRetiredTileLeavesTheSavedLayoutWorking() throws {
        let now = ["cpu", "memory", "disk"].map { tile($0) }
        var moved = BoardArrangement.standard
        moved.move("pressure", to: 0, in: .system, tiles: system)
        try check(shown(moved, now) == ["cpu", "memory", "disk"], "Pressure's old place leaves no hole: \(shown(moved, now))")
        moved.move("disk", by: -1, in: .system, tiles: now)
        try check(shown(moved, now) == ["cpu", "disk", "memory"], "and the tiles left still move: \(shown(moved, now))")
        var hidden = BoardArrangement.standard
        hidden.hide("pressure")
        try check(shown(hidden, now) == ["cpu", "memory", "disk"] && hidden.arranged(now, in: .system).hidden.isEmpty,
                  "a hidden Pressure does not wait in the HIDDEN tray")
    }

    private static func theLayoutSurvivesARelaunch() throws {
        let store = defaults()
        let editor = BoardEditor(defaults: store)
        editor.change { $0.hide("pressure"); $0.move(.agents, by: -1); $0.move("disk", to: 0, in: .system, tiles: system) }
        try check(BoardEditor(defaults: store).arrangement == editor.arrangement, "every change is saved at once")
        store.set(Data("not json".utf8), forKey: BoardEditor.storageKey)
        try check(BoardEditor(defaults: store).arrangement == .standard, "a layout that does not read is the default one")
    }

    private static func keysAreNotPageTitles() throws {
        for screen in BoardLayout.toolScreens {
            let key = BoardArrangement.key(screen.rawValue)
            try check(key == "tool.\(String(describing: screen))", "\(screen.rawValue) is saved as \(key)")
        }
        try check(BoardArrangement.key("Large Files") == "tool.largeFiles", "by case name, not title")
        try check(BoardArrangement.key("limit-claudeCode-work") == "limit-claudeCode-work", "a limit tile is keyed by tool and account (D122)")
    }

    private static func hiddenPagesSeedTheTrayOnce() throws {
        let store = defaults()
        let editor = BoardEditor(defaults: store)
        editor.seed(hiddenPages: [.cpu, .storage, .duplicates, .agents, .overview, .smartClean])
        let hidden = editor.arrangement.hidden
        try check(hidden.isSuperset(of: ["cpu", "disk", "tool.duplicates", "limit-claudeCode", "limit-codex"]) && !hidden.contains("memory"),
                  "a hidden sidebar page's tile starts hidden (D123): \(hidden)")
        try check(!hidden.contains("smart-clean"), "Smart Clean never")
        editor.change { $0.show("cpu") }
        let again = BoardEditor(defaults: store)
        again.seed(hiddenPages: [.cpu, .memory])
        try check(!again.arrangement.hidden.contains("cpu") && !again.arrangement.hidden.contains("memory"), "the setting is read once")
        let fresh = defaults()
        let none = BoardEditor(defaults: fresh)
        none.seed(hiddenPages: [])
        let later = BoardEditor(defaults: fresh)
        later.seed(hiddenPages: [.cpu])
        try check(!later.arrangement.hidden.contains("cpu"), "with nothing hidden on the first opening too")
    }

    private static func aDragDropsWhereItsLineStands() throws {
        let widths: [CGFloat] = [100, 100, 210, 430]
        try check(BoardDragMath.target(widths: widths, from: 0, translation: .zero) == 0, "no movement, no change")
        try check(BoardDragMath.line(widths: widths, from: 0, target: 0) == nil, "and no line")
        try check(BoardDragMath.target(widths: widths, from: 0, translation: CGSize(width: 120, height: 0)) == 1, "past the next tile's middle")
        try check(BoardDragMath.line(widths: widths, from: 0, target: 1) == 215, "the line stands in the gap before the third tile")
        try check(BoardDragMath.line(widths: widths, from: 0, target: 3) == 875, "and half a gap after the last tile")
        try check(BoardDragMath.line(widths: widths, from: 3, target: 0) == -5, "and half a gap before the first")
        let classes: [BoardLayout.Width] = [.one, .one, .two, .four]
        try check(BoardDragMath.isInside(CGPoint(x: 50, y: 105), widths: classes), "the strip's padding is the strip")
        for outside in [CGPoint(x: 50, y: 150), CGPoint(x: 50, y: -30), CGPoint(x: -40, y: 50), CGPoint(x: 1400, y: 50)] {
            try check(!BoardDragMath.isInside(outside, widths: classes), "\(outside) is outside the strip")
        }

        let editor = BoardEditor(defaults: defaults())
        editor.begin()
        editor.dragged("cpu", by: CGSize(width: 120, height: 0), at: CGPoint(x: 170, y: 50))
        editor.dropped("cpu", in: .system, tiles: system)
        try check(shown(editor.arrangement, system) == ["memory", "cpu", "pressure", "disk"] && editor.drag == nil, "a drop moves the tile")
        editor.dragged("cpu", by: CGSize(width: 120, height: 99), at: CGPoint(x: 280, y: 190))
        editor.dropped("cpu", in: .system, tiles: system)
        try check(shown(editor.arrangement, system) == ["memory", "cpu", "pressure", "disk"], "a drop outside the strip puts it back")
    }

    private static func escapePutsADragBack() throws {
        let editor = BoardEditor(defaults: defaults())
        editor.begin()
        editor.dragged("cpu", by: CGSize(width: 120, height: 0), at: CGPoint(x: 170, y: 50))
        editor.escape()
        try check(editor.editing && editor.dropTarget(in: .system, tiles: system) == nil, "Esc cancels the drag, Edit Board stays")
        editor.dragged("cpu", by: CGSize(width: 130, height: 0), at: CGPoint(x: 180, y: 50))
        editor.dropped("cpu", in: .system, tiles: system)
        try check(editor.arrangement == .standard, "the rest of that gesture moves nothing")
        editor.escape()
        try check(!editor.editing, "Esc with no drag is Done")
    }

    private static func theTrayWraps() throws {
        let tiles = [tile("a", .two), tile("b", .two), tile("c", .two), tile("d"), tile("e", .four)]
        let lines = BoardTrayLayout.lines(tiles, room: 650).map { $0.map(\.id) }
        try check(lines == [["a", "b", "c"], ["d"], ["e"]] || lines == [["a", "b", "c"], ["d", "e"]], "lines break where the next tile would pass the room: \(lines)")
        try check(BoardTrayLayout.lines([], room: 650).isEmpty, "no tiles, no lines")
    }
}
