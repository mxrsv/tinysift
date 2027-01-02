import CoreGraphics
import Foundation

/// Edit Board (spec 2026-12-13-widget-board, AC7): what can hide and move, where it lands, Reset Board with Undo, the saved
/// layout and its keys, the first opening's hidden pages, a drag's drop and the HIDDEN tray's lines.
@MainActor enum BoardEditTests {
    static func run() throws {
        try smartCleanHasNoHideControl()
        try generatedTilesAreLocked()
        try aTileReordersInsideItsStrip()
        try aTileNeverCrossesStrips()
        try aHiddenTileComesBackToItsPlace()
        try aTileNewToTheBoardTakesItsDefaultPlace()
        try anEarlierLayoutKeepsWhatItHides()
        try resetIsUndoneUntilDone()
        try theLayoutSurvivesARelaunch()
        try keysAreNotPageTitles()
        try hiddenPagesSeedTheTrayOnce()
        try aDragDropsWhereItsLineStands()
        try escapePutsADragBack()
        try theTrayWraps()
        try aRetiredTileLeavesTheSavedLayoutWorking()
        print("PASS: 15 Edit Board checks (Smart Clean cannot hide, locked tiles, reorder in a strip, no cross-strip move, a hidden tile's place, a new tile's place, an earlier layout, Reset with Undo, the saved layout, stable keys, hidden pages once, drag, Esc, tray lines, a retired tile's saved place)")
    }

    private static func tile(_ id: String, _ width: BoardLayout.Width = .one) -> BoardTileContent {
        BoardTileContent(id: id, label: id, glyph: .symbol("circle"), width: width, state: .value("1"))
    }

    /// Four ids, so a tile has two others to move between; `pressure` is the tile SYSTEM no longer has (D253).
    private static let system = ["cpu", "memory", "pressure", "disk"].map { tile($0) }

    private static func shown(_ layout: BoardArrangement, _ tiles: [BoardTileContent], _ strip: BoardStripID = .monitorPage) -> [String] {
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
        layout.move("sessions", to: 0, in: .monitorPage, tiles: agents)
        try check(shown(layout, agents, .monitorPage) == ["sessions", "limit-claudeCode", "limit-codex"], "the Sessions tile moves as a limit does (D261)")
        // CLEAN: Projects hides, Smart Clean stays, last and in place.
        let clean = [tile(AppState.Screen.projects.rawValue, .two), tile("smart-clean", .two)]
        layout.move("smart-clean", to: 0, in: .cleanPage, tiles: clean)
        try check(shown(layout, clean, .cleanPage) == clean.map(\.id), "Smart Clean does not move")
        layout.hide(AppState.Screen.projects.rawValue)
        try check(shown(layout, clean, .cleanPage) == ["smart-clean"], "Projects hides, by its saved key")
    }

    private static func aTileReordersInsideItsStrip() throws {
        var layout = BoardArrangement.standard
        layout.move("disk", to: 0, in: .monitorPage, tiles: system)
        try check(shown(layout, system) == ["disk", "cpu", "memory", "pressure"], "to the front")
        layout.move("disk", by: 1, in: .monitorPage, tiles: system)
        try check(shown(layout, system) == ["cpu", "disk", "memory", "pressure"], "Move Right")
        layout.move("pressure", by: -1, in: .monitorPage, tiles: system)
        try check(shown(layout, system) == ["cpu", "disk", "pressure", "memory"], "Move Left")
        try check(!layout.canMove("cpu", by: -1, in: .monitorPage, tiles: system) && !layout.canMove("memory", by: 1, in: .monitorPage, tiles: system),
                  "an edge tile's Move Left or Move Right is off (D26)")
        // Two orders of Updates and Leftovers draw one board here: the move goes on to the next one that looks different, or is off.
        let apps = [tile("applications", .two), tile("login-items"), tile("updates", .two), tile("leftovers")]
        func cells(_ layout: BoardArrangement) -> [String: BoardGrid.Cell] {
            Dictionary(uniqueKeysWithValues: BoardGrid.place(layout.arranged(apps, in: .appsPage).shown).map { ($0.id, $0.cell) })
        }
        for id in apps.map(\.id) {
            for step in [-1, 1] {
                var moved = BoardArrangement.standard
                moved.move(id, by: step, in: .appsPage, tiles: apps)
                let can = BoardArrangement.standard.canMove(id, by: step, in: .appsPage, tiles: apps)
                try check(can == (cells(moved) != cells(.standard)), "\(id) by \(step): a move that is offered is seen")
            }
        }
    }

    private static func aTileNeverCrossesStrips() throws {
        var layout = BoardArrangement.standard
        let apps = ["applications", "login-items"].map { tile($0) }
        layout.move("cpu", to: 0, in: .appsPage, tiles: apps)
        try check(layout == .standard, "a tile that is not the strip's moves nowhere (D4)")
    }

    private static func aHiddenTileComesBackToItsPlace() throws {
        var layout = BoardArrangement.standard
        layout.move("disk", to: 1, in: .monitorPage, tiles: system)
        layout.hide("disk")
        try check(shown(layout, system) == ["cpu", "memory", "pressure"], "hidden tiles leave the strip")
        try check(layout.arranged(system, in: .monitorPage).hidden.map(\.id) == ["disk"], "and wait in the tray")
        layout.move("pressure", to: 0, in: .monitorPage, tiles: system)
        layout.show("disk")
        try check(shown(layout, system) == ["pressure", "cpu", "disk", "memory"], "it returns after the tile it followed: \(shown(layout, system))")
    }

    private static func aTileNewToTheBoardTakesItsDefaultPlace() throws {
        var layout = BoardArrangement.standard
        let before = [tile("cpu"), tile("memory"), tile("disk")]
        layout.move("disk", to: 0, in: .monitorPage, tiles: before)
        try check(shown(layout, system) == ["disk", "cpu", "memory", "pressure"], "a new tile goes after the tile it follows by default")
        layout.hide("memory")
        try check(shown(layout, before) == ["disk", "cpu"] && shown(layout, system) == ["disk", "cpu", "pressure"], "and a hidden one stays hidden")
    }

    private static func saved(_ json: String) throws -> BoardArrangement {
        try JSONDecoder().decode(BoardArrangement.self, from: Data(json.utf8))
    }

    /// D350: a layout saved while the board had strips keeps what it hides and starts in the pages' own order.
    private static func anEarlierLayoutKeepsWhatItHides() throws {
        let strips = try saved(#"{"rows":["systemAndAgents","clean","storageAndApps"],"order":{"system":["memory","cpu"],"clean":["tool.projects"]},"hidden":["memory","tool.docker"]}"#)
        try check(strips.hidden == ["memory", "tool.docker"], "a hidden tile stays hidden: \(strips.hidden)")
        try check(strips.order.isEmpty && shown(strips, system) == ["cpu", "pressure", "disk"], "and the strips' order is dropped: \(strips.order)")
        let page = try saved(#"{"order":{"monitorPage":["disk","cpu"],"system":["memory","cpu"]},"hidden":[]}"#)
        try check(shown(page, system).prefix(2) == ["disk", "cpu"], "a page's own order is kept: \(shown(page, system))")
        let untouched = try saved(#"{"rows":[],"order":{},"hidden":[]}"#)
        try check(untouched == .standard, "a board never arranged is the default one")
        for layout in [strips, page] {
            let again = try JSONDecoder().decode(BoardArrangement.self, from: JSONEncoder().encode(layout))
            try check(again == layout, "what is saved again reads back the same")
        }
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
        editor.change { $0.hide("cpu"); $0.move("disk", to: 0, in: .monitorPage, tiles: system) }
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
        moved.move("pressure", to: 0, in: .monitorPage, tiles: system)
        try check(shown(moved, now) == ["cpu", "memory", "disk"], "Pressure's old place leaves no hole: \(shown(moved, now))")
        moved.move("disk", by: -1, in: .monitorPage, tiles: now)
        try check(shown(moved, now) == ["cpu", "disk", "memory"], "and the tiles left still move: \(shown(moved, now))")
        var hidden = BoardArrangement.standard
        hidden.hide("pressure")
        try check(shown(hidden, now) == ["cpu", "memory", "disk"] && hidden.arranged(now, in: .monitorPage).hidden.isEmpty,
                  "a hidden Pressure does not wait in the HIDDEN tray")
    }

    private static func theLayoutSurvivesARelaunch() throws {
        let store = defaults()
        let editor = BoardEditor(defaults: store)
        editor.change { $0.hide("pressure"); $0.move("disk", to: 0, in: .monitorPage, tiles: system) }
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
        let idle = [BoardAgents.none]
        try check(editor.arrangement.arranged(idle, in: .monitorPage).shown.isEmpty
                  && editor.arrangement.arranged(idle, in: .monitorPage).hidden.map(\.id) == ["agents-none"],
                  "with no agent running, the tile that says so waits in the tray with Sessions")
        var alone = BoardArrangement.standard
        alone.move("agents-none", to: 0, in: .monitorPage, tiles: idle)
        try check(alone == .standard, "alone on its page, a drag that drops it where it stood saves nothing")
        var restored = editor.arrangement
        restored.show("agents-none")
        try check(!restored.hidden.contains("sessions") && restored.arranged(idle, in: .monitorPage).shown.map(\.id) == ["agents-none"],
                  "its + brings Sessions back")
        restored.hide("agents-none")
        try check(restored.hidden.contains("sessions") && restored.arranged(idle, in: .monitorPage).shown.isEmpty, "and its − hides both again")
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

    /// On Monitor's grid CPU stands two rows high, with Memory and Pressure over the Disk beside it.
    private static func aDragDropsWhereItsLineStands() throws {
        let editor = BoardEditor(defaults: defaults())
        editor.begin()
        editor.dragged("cpu", by: CGSize(width: 200, height: 0), at: CGPoint(x: 400, y: 50))
        try check(editor.drop(in: .monitorPage, tiles: system)?.line?.midX == 443.5, "the line stands after Memory: \(String(describing: editor.drop(in: .monitorPage, tiles: system)))")
        editor.dropped("cpu", in: .monitorPage, tiles: system)
        try check(shown(editor.arrangement, system) == ["memory", "cpu", "pressure", "disk"] && editor.drag == nil, "a drop moves the tile")
        editor.dragged("cpu", by: CGSize(width: 400, height: 0), at: CGPoint(x: 650, y: 50))
        try check(editor.drop(in: .monitorPage, tiles: system) == nil, "off the grid there is no line")
        editor.dropped("cpu", in: .monitorPage, tiles: system)
        try check(shown(editor.arrangement, system) == ["memory", "cpu", "pressure", "disk"], "and a drop there puts it back")
    }

    private static func escapePutsADragBack() throws {
        let editor = BoardEditor(defaults: defaults())
        editor.begin()
        editor.dragged("cpu", by: CGSize(width: 200, height: 0), at: CGPoint(x: 300, y: 50))
        editor.escape()
        try check(editor.editing && editor.drop(in: .monitorPage, tiles: system) == nil, "Esc cancels the drag, Edit Board stays")
        editor.dragged("cpu", by: CGSize(width: 210, height: 0), at: CGPoint(x: 310, y: 50))
        editor.dropped("cpu", in: .monitorPage, tiles: system)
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
