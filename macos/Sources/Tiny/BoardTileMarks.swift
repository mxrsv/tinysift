import Foundation
import TinyEngine

/// What a medium tile's figure stands for, as the things' own icons at the end of its line (spec 2026-12-13-widget-board, D366): the apps with
/// an update, the browsers with something to clean, the largest files. A logic type: `BoardTile` draws it, and VoiceOver hears the figure alone.
struct BoardTileMarks: Equatable {
    enum Mark: Hashable {
        /// An installed app, by its bundle's path.
        case app(String)
        /// An app by its bundle id.
        case bundle(String)
        /// A file by its extension. The board shows the icon of its kind, never its picture: the board is always in sight, and reading a file
        /// there would make macOS ask for its folder.
        case file(String)
    }

    /// The most a tile draws.
    static let shown = 3

    let marks: [Mark]
    /// How many things there are in all, for `+15` after the icons; nil where the figure does not count them.
    var total: Int?

    /// `+15` after `count` icons.
    func more(after count: Int) -> String? { total.flatMap { $0 > count ? "+\($0 - count)" : nil } }

    /// The apps with an update, the largest first as the Applications sheet lists them. `count` is the tile's figure: an update of something
    /// with no app in the list is counted, not drawn.
    static func updates(paths: [String], apps: [FfiInstalledApp], count: Int) -> BoardTileMarks? {
        let paths = Set(paths.map(AppsTableModel.key))
        let known = apps.filter { paths.contains(AppsTableModel.key($0.path)) }.sorted { ($1.sizeBytes, $0.path) < ($0.sizeBytes, $1.path) }
        return known.isEmpty ? nil : BoardTileMarks(marks: known.prefix(shown).map { .app($0.path) }, total: max(count, known.count))
    }

    /// The kinds of the last scan's files, the kind of the largest first and each once. `drawn`: whether macOS has a picture for files ending
    /// so; a blank sheet says nothing, and a row of them less.
    static func largeFiles(_ list: KeptList?, drawn: (String) -> Bool) -> BoardTileMarks? {
        var kinds: [String] = []
        for row in (list?.rows ?? []).sorted(by: { ($1.bytes, $0.id) < ($0.bytes, $1.id) }) where kinds.count < shown {
            let ending = ((row.path ?? "") as NSString).pathExtension.lowercased()
            if !ending.isEmpty, !kinds.contains(ending), drawn(ending) { kinds.append(ending) }
        }
        return kinds.isEmpty ? nil : BoardTileMarks(marks: kinds.map(Mark.file))
    }

    /// The browsers TinySift reads, by the name a kept list heads their profiles with (`BrowsersCopy.shortName`), so the list on disk stores no
    /// more for an icon and one kept by an earlier version has them too. The ids are core's (`BrowserKind::bundle_id`).
    static let browserIDs = [
        "Safari": "com.apple.Safari", "Chrome": "com.google.Chrome", "Firefox": "org.mozilla.firefox", "Arc": "company.thebrowser.Browser",
        "Brave": "com.brave.Browser", "Edge": "com.microsoft.edgemac", "Vivaldi": "com.vivaldi.Vivaldi", "Opera": "com.operasoftware.Opera",
    ]

    /// The browsers of the last scan, the one with the most to clean first.
    static func browsers(_ list: KeptList?) -> BoardTileMarks? {
        var sizes: [String: UInt64] = [:]
        for row in list?.rows ?? [] {
            if let bundleID = row.group.flatMap({ browserIDs[$0] }) { sizes[bundleID] = (sizes[bundleID] ?? 0).saturatingAdd(row.bytes) }
        }
        let largest = sizes.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { Mark.bundle($0.key) }
        return largest.isEmpty ? nil : BoardTileMarks(marks: Array(largest.prefix(shown)), total: largest.count)
    }
}

extension BoardTileContent {
    /// What the tile draws of its marks: only beside a figure that stands alone on its line, on a tile wide enough for both.
    var shownMarks: BoardTileMarks? {
        guard !tall, width != .one, graphic == nil, progress == nil else { return nil }
        switch state {
        case .value: return marks
        // The last launch's figure keeps its icons until the new one is in.
        case .rescanning where fromLastScan: return marks
        default: return nil
        }
    }
}
