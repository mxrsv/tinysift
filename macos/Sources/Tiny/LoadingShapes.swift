import CoreGraphics
import Foundation

// What stands where a figure, a chart or a list will be while the app still reads it (spec 2026-12-13-widget-board, D356): gray shapes in
// the place and at the size of what comes, in place of `Collecting…`. Logic only; the views are in `LoadingShapeView.swift`.
//
// Public API
//   LoadingShapesSwitch              whether the shapes stand in for the words
//   LoadingShapes.replaces(_:)       whether a state's words are ones the shapes stand in for
//   LoadingShapes.counted(_:)        the Applications tile's count while its list is still being read
//   BoardTileContent.loads           whether a tile draws them, and `loadingFoot` what stands along a large tile's foot

/// Whether gray shapes stand in for `Collecting…`: on in development and canary builds, where the Develop menu turns it off and on; off in a
/// release until the owner says it is on. Checks set `override`.
enum LoadingShapesSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.loadingShapes) }
}

enum LoadingShapes {
    /// Only what is on its way: `Unavailable` keeps its words, since nothing will take a shape's place.
    static func replaces(_ words: String?) -> Bool { LoadingShapesSwitch.isOn && words == LookRegionStatus.collecting }

    /// The rows a list draws before its first reading.
    static let rows = 5
    /// The Applications tile's count while its list is still being read: the names come first and the sizes one by one, and the count needs
    /// only the names. `named`: how many are named, nil before that.
    static func counted(_ named: Int?) -> BoardApps.Count {
        guard LoadingShapesSwitch.isOn, let named else { return .reading }
        return .count(named)
    }

    /// How wide row `index`'s name is, as a share of the widest: names differ in length, so the shapes do.
    static func nameShare(_ index: Int) -> CGFloat { [0.9, 0.65, 1, 0.75, 0.85][index % 5] }
}

extension BoardTileContent {
    enum LoadingFoot: Equatable {
        case icons, line
    }

    /// The tile's first reading is on its way: the Mac's figures and lists, and the Trash's first count. A tool's scan keeps its words, which
    /// say how far it is, and so does Claude Code's limit before its next reply, which may be days away.
    var loads: Bool {
        guard LoadingShapesSwitch.isOn, limit?.waiting != true else { return false }
        return state == .warming || (id == BoardTrash.id && state == .scanning)
    }

    /// What a large tile will show along its foot; nil where it already has it (CPU's kept hour) or shows nothing there.
    var loadingFoot: LoadingFoot? {
        guard loads || (LoadingShapesSwitch.isOn && awaitsDetail), tall, detail == nil else { return nil }
        switch id {
        case BoardApps.applicationsID: return .icons
        case "cpu": return .line
        default: return nil
        }
    }
}
