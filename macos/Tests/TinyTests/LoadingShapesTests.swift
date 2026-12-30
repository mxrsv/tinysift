import Foundation
import TinyEngine

/// What stands in for a figure not read yet (spec 2026-12-13-widget-board, D356). The switch is off in every other suite.
@MainActor enum LoadingShapesTests {
    static func run() throws {
        LoadingShapesSwitch.override = true
        defer {
            LoadingShapesSwitch.override = nil
        }
        try onlyAFirstReadingLoads()
        try aLargeTileLoadsWhatItWillShow()
        try theCountComesBeforeTheIcons()
        try theWordsStayWithTheSwitchOff()
        print("PASS: 4 loading shape checks (only a first reading loads, VoiceOver keeps the words, a large tile's foot, the app count before its icons, the switch off)")
    }

    private static func tile(_ id: String, _ state: BoardTileContent.State, tall: Bool = false) -> BoardTileContent {
        var tile = BoardTileContent(id: id, label: id, glyph: .symbol("doc"), width: .two, state: state)
        tile.tall = tall
        return tile
    }

    private static func applications(_ installed: BoardApps.Count, icons: [String] = [], sizing: Bool = false) throws -> BoardTileContent {
        let tiles = BoardGrid.apps(BoardApps(installed: installed, updates: nil, loginItemsOn: .reading), icons: icons, sizing: sizing)
        guard let tile = BoardGrid.place(tiles).map(\.tile).first(where: { $0.id == BoardApps.applicationsID }) else {
            throw CheckFailure(message: "no Applications tile")
        }
        return tile
    }

    private static func onlyAFirstReadingLoads() throws {
        let first = tile("ports", .warming)
        try check(first.loads && first.spoken == "ports, Collecting…", "a first reading is a shape, and VoiceOver hears the words")
        try check(BoardTrash.tile(.reading).loads, "the Trash's first count")
        try check(!tile("projects", .scanning).loads, "a tool's scan says how far it is")
        for state in [BoardTileContent.State.unavailable, .neverScanned, .value("5 open"), .rescanning("5 GB"), .failed(nil), .nothing] {
            try check(!tile("ports", state).loads, "\(state) has nothing on its way")
        }
        try check(LoadingShapes.replaces(LookRegionStatus.collecting), "a chart or a list before its first sample")
        try check(!LoadingShapes.replaces(LookRegionStatus.unavailable) && !LoadingShapes.replaces(nil), "Unavailable keeps its words")
    }

    private static func aLargeTileLoadsWhatItWillShow() throws {
        try check(tile("cpu", .warming, tall: true).loadingFoot == .line, "CPU's hour")
        try check(tile("disk", .warming, tall: true).loadingFoot == nil, "the disk's foot has no shape")
        var limit = tile("limit-claude", .warming, tall: true)
        limit.limit = BoardAgents.Limit(tool: .claudeCode, window: nil, percentLeft: 0, share: 0, waiting: true)
        try check(!limit.loads && limit.loadingFoot == nil, "Claude Code's next reply may be days away, so its limit keeps the words")
        var kept = tile("cpu", .warming, tall: true)
        kept.detail = .chart(.empty)
        try check(kept.loadingFoot == nil, "CPU keeps the hour it already has")
        try check(tile(BoardApps.applicationsID, .warming).loadingFoot == nil, "one row high has no foot")
        try check(tile("cpu", .unavailable, tall: true).loadingFoot == nil, "nothing comes to a reading that failed")
    }

    private static func theCountComesBeforeTheIcons() throws {
        let reading = try applications(.reading)
        try check(reading.loads && reading.loadingFoot == .icons, "no app is named yet")
        try check(LoadingShapes.counted(nil) == .reading, "nothing to count before the names")
        let sizing = try applications(LoadingShapes.counted(60), sizing: true)
        try check(!sizing.loads && sizing.figure == "60 apps" && sizing.loadingFoot == .icons, "the names are read, the sizes are not")
        let read = try applications(.count(60), icons: ["/Applications/A.app"])
        try check(read.loadingFoot == nil && read.detail == .apps(["/Applications/A.app"]), "the icons take the shapes' place")
        let failed = try applications(.failed)
        try check(failed.loadingFoot == nil, "a list that failed waits for nothing")
    }

    private static func theWordsStayWithTheSwitchOff() throws {
        LoadingShapesSwitch.override = false
        defer { LoadingShapesSwitch.override = true }
        try check(!tile("ports", .warming).loads && !LoadingShapes.replaces(LookRegionStatus.collecting), "the words stand")
        let sizing = try applications(LoadingShapes.counted(60), sizing: true)
        try check(sizing.state == .warming && sizing.loadingFoot == nil, "the tile waits for the sizes, in words, with no foot")
    }
}
