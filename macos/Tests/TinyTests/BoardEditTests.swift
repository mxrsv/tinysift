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
        try rowsReorderAsPairs()
        try anEarlierLayoutKeepsItsTiles()
        try aRowWrapsStripByStrip()
        try theTrayNeverMovesTheRows()
        try resetIsUndoneUntilDone()
        try theLayoutSurvivesARelaunch()
        try keysAreNotPageTitles()
        try hiddenPagesSeedTheTrayOnce()
        try aDragDropsWhereItsLineStands()
        try escapePutsADragBack()
        try theTrayWraps()
        try aRetiredTileLeavesTheSavedLayoutWorking()
        print("PASS: 18 Edit Board checks (Smart Clean cannot hide, locked tiles, reorder in a strip, no cross-strip move, a hidden tile's place, a new tile's place, rows as pairs, an earlier layout, a row's wrap, the rows' place in a taller window, Reset with Undo, the saved layout, stable keys, hidden pages once, drag, Esc, tray lines, a retired tile's saved place)")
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
        try check(BoardArrangement.isLocked("smart-clean"), "Smart Clean has no controls (D58)")
        for id in ["agents-none", "cpu", "disk", "tool.projects", "sessions", "applications", "login-items", "limit-codex", "limit-claudeCode-work"] {
            try check(!BoardArrangement.isLocked(id), "\(id) is a fixed tile (D25, D122)")
        }
        let agents = [tile("limit-claudeCode"), tile("limit-codex"), tile("sessions")]
        var layout = BoardArrangement.standard
        layout.move("sessions", to: 0, in: .agents, tiles: agents)
        try check(shown(layout, agents, .agents) == ["sessions", "limit-claudeCode", "limit-codex"], "the Sessions tile moves as a limit does (D261)")
        // CLEAN: Projects hides, Smart Clean stays, last and in place.
        let clean = [tile(AppState.Screen.projects.rawValue, .two), tile("smart-clean", .two)]
        layout.move("smart-clean", to: 0, in: .clean, tiles: clean)
        try check(shown(layout, clean, .clean) == clean.map(\.id), "Smart Clean does not move")
        layout.hide(AppState.Screen.projects.rawValue)
        try check(shown(layout, clean, .clean) == ["smart-clean"], "Projects hides, by its saved key")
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

    private static func rowsReorderAsPairs() throws {
        var layout = BoardArrangement.standard
        try check(layout.rowOrder == [.storageAndApps, .clean, .systemAndAgents], "the default order (D295)")
        try check(BoardRowID.allCases.map(\.strips) == [[.storage, .apps], [.clean], [.system, .agents]], "CLEAN alone, the others in pairs")
        try check(BoardRowID.storageAndApps.name == "Storage and Apps" && BoardRowID.clean.name == "Clean", "the rows' names in their arrows' help")
        try check(!layout.canMove(.storageAndApps, by: -1) && !layout.canMove(.systemAndAgents, by: 1), "the first row cannot go up, nor the last down")
        layout.move(.clean, by: -1)
        try check(layout.rowOrder == [.clean, .storageAndApps, .systemAndAgents], "a row moves up whole")
        layout.move(.clean, by: -1)
        try check(layout.rowOrder == [.clean, .storageAndApps, .systemAndAgents], "an edge move changes nothing")
    }

    private static func saved(_ json: String) throws -> BoardArrangement {
        try JSONDecoder().decode(BoardArrangement.self, from: Data(json.utf8))
    }

    /// D258, D295: a layout saved with earlier rows and strips keeps its hidden tiles and the order the person gave.
    private static func anEarlierLayoutKeepsItsTiles() throws {
        let oldest = try saved(#"{"rows":["agents","system","clean","toolsAndApps"],"order":{"system":["disk","memory","cpu"]},"hidden":["tool.docker"]}"#)
        try check(Set(oldest.rowOrder) == Set(BoardRowID.allCases) && oldest.rowOrder.count == 3, "every row once: \(oldest.rowOrder)")
        try check(shown(oldest, [tile("cpu"), tile("memory")]) == ["memory", "cpu"], "SYSTEM keeps the order of the tiles it still has")
        try check(shown(oldest, [tile("disk")], .storage) == ["disk"], "the Disk is shown in its new strip")
        try check(oldest.hidden == ["tool.docker"], "and a hidden tile stays hidden")

        // 0.17.1's: a pair of strips a row, Projects in CLEAN and the other tools in TOOLS.
        let clean = [tile("smart-clean", .wide)] + BoardLayout.toolScreens.map { tile($0.rawValue) }
        func tools(_ layout: BoardArrangement) -> [String] { shown(layout, clean, .clean).map(BoardArrangement.key) }
        let moved = try saved(#"{"rows":["systemAndAgents","toolsAndApps","storageAndClean"],"order":{"clean":["tool.projects"],"tools":["tool.browsers","tool.largeFiles","tool.duplicates"]},"hidden":["tool.duplicates"]}"#)
        try check(moved.rowOrder == [.systemAndAgents, .clean, .storageAndApps], "the rows keep the person's order: \(moved.rowOrder)")
        try check(tools(moved) == ["smart-clean", "tool.projects", "tool.browsers", "tool.largeFiles", "tool.docker"],
                  "Smart Clean, Projects, then TOOLS' tiles as they stood, Docker in after the tile it follows: \(tools(moved))")
        let toolsOnly = try saved(#"{"rows":[],"order":{"tools":["tool.browsers","tool.largeFiles","tool.duplicates","tool.docker"]},"hidden":[]}"#)
        try check(tools(toolsOnly) == ["smart-clean", "tool.projects", "tool.browsers", "tool.largeFiles", "tool.duplicates", "tool.docker"],
                  "Projects stays beside Smart Clean where it never moved: \(tools(toolsOnly))")
        let untouched = try saved(#"{"rows":[],"order":{},"hidden":[]}"#)
        try check(untouched == .standard, "a board never arranged is the default one")
        let again = try JSONDecoder().decode(BoardArrangement.self, from: JSONEncoder().encode(moved))
        try check(again == moved, "what is saved again reads back the same")
    }

    /// D42, D258: a row's strips stand side by side while they fit, else one under the other, centred; an empty strip takes no room.
    private static func aRowWrapsStripByStrip() throws {
        let sizes = [CGSize(width: 340, height: 140), CGSize(width: 450, height: 140)]
        let beside = BoardLayout.rowFrames(sizes, width: 810)
        try check(beside.size == CGSize(width: 810, height: 140) && beside.frames.map(\.minX) == [0, 360] && beside.frames.map(\.minY) == [0, 0],
                  "side by side at exactly their width: \(beside)")
        let stacked = BoardLayout.rowFrames(sizes, width: 809)
        try check(stacked.size == CGSize(width: 450, height: 300) && stacked.frames.map(\.minX) == [55, 0] && stacked.frames.map(\.minY) == [0, 160],
                  "one under the other when a point short: \(stacked)")
        try check(BoardLayout.rowFrames([.zero, sizes[1]], width: 810).frames[1].origin == .zero, "a strip with nothing to show leaves no gap")
        try check(BoardLayout.rowFrames([.zero, .zero], width: 810).size == .zero, "and two leave no row")
    }

    private static func defaults() -> UserDefaults {
        let name = "tinysift-board-edit-\(UUID().uuidString)"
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

    /// D253: a layout saved while SYSTEM had Pressure, moved or hidden there, still draws and moves the tiles left.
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
        editor.change { $0.hide("pressure"); $0.move(.systemAndAgents, by: -1); $0.move("disk", to: 0, in: .system, tiles: system) }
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
        try check(hidden.isSuperset(of: ["cpu", "disk", "tool.duplicates", "limit-claudeCode", "limit-codex", "sessions"]) && !hidden.contains("memory"),
                  "a hidden sidebar page's tile starts hidden (D123): \(hidden)")
        try check(!hidden.contains("smart-clean"), "Smart Clean never")
        let idle = BoardAgents(limits: [], sessions: []).tiles
        try check(editor.arrangement.arranged(idle, in: .agents).shown.isEmpty
                  && editor.arrangement.arranged(idle, in: .agents).hidden.map(\.id) == ["agents-none"],
                  "with no agent running, the tile that says so waits in the tray with Sessions")
        var alone = BoardArrangement.standard
        alone.move("agents-none", to: 0, in: .agents, tiles: idle)
        try check(alone == .standard, "alone in its strip, a drag that drops it where it stood saves nothing")
        var restored = editor.arrangement
        restored.show("agents-none")
        try check(!restored.hidden.contains("sessions") && restored.arranged(idle, in: .agents).shown.map(\.id) == ["agents-none"],
                  "its + brings Sessions back")
        restored.hide("agents-none")
        try check(restored.hidden.contains("sessions") && restored.arranged(idle, in: .agents).shown.isEmpty, "and its − hides both again")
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

    /// D258, D262: the rows stand in the middle of a taller window by their own height, so the tray opening under them moves nothing; a
    /// window shorter than they are, or a scene with a popover, starts them at the top.
    private static func theTrayNeverMovesTheRows() throws {
        try check(BoardLayout.boardTop(rows: 460, room: 600) == 70, "the middle of a taller window")
        try check(BoardLayout.boardTop(rows: 460, room: 400) == 0 && BoardLayout.boardTop(rows: 460, room: nil) == 0, "else the top")
    }
}
