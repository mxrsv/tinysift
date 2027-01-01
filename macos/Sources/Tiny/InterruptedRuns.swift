import Foundation
import TinyEngine

// What a run the app was closed in the middle of left behind: the list it was about to take (`InFlightMarker`), each item looked for on
// the disk again. Logic only; nothing here removes, moves or repeats anything.
//
// Public API
//   InterruptedRuns.planned(_:categories:)     a confirmed Clean's items as its marker keeps them
//   InterruptedRuns.sections(_:home:exists:)   the sheet's rows, one section a run, what is still there first
//   InterruptedRuns.caption(_:)                the sheet's one line of counts

enum InterruptedRuns {
    static let title = "Interrupted"
    static let show = "Show Items"
    static let checking = "Checking what is still there…"
    /// A folder the run was in the middle of is still at its path, so its row cannot promise that nothing in it went.
    static let partly = "A folder that is still there may be partly removed, or made again by its app."

    /// Where a path would show its folder. It says how the item is cleaned, never that it was.
    static let byItsTool = "Cleaned only by its own tool"

    enum Place: Equatable {
        case there, gone
        /// macOS does not let TinySift look, or the path does not say what happened to the item.
        case unknown
    }

    struct Row: Equatable, Identifiable {
        let id: String
        let name: String
        /// The folder that holds it, with `~` for the home.
        let folder: String
        let path: String
        let place: Place
        let state: String
        let size: String
        /// It names a file, and there may be one to show in Finder.
        var opens: Bool { place != .gone && path.hasPrefix("/") }
    }

    struct Section: Equatable, Identifiable {
        let id: String
        let title: String
        let rows: [Row]
    }

    /// Some of a Clean's items are not files at their path: Homebrew, Docker and simulator runtimes have a placeholder (`<homebrew:cleanup>`),
    /// and the Trash and a cache its own tool prunes keep their folder when they are emptied.
    static func planned(_ preview: FfiPreview, categories: [FfiCleanCategory]) -> [PlannedRemoval] {
        let byID = Dictionary(categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let names = CleanCopy.runtimeNames(categories)
        return preview.items.map { item in
            let category = byID[item.categoryId]
            let isTrash = category?.desktopAction == .emptyTrash
            let name = names[item.candidateId] ?? (isTrash ? category?.label : item.path.hasPrefix("/") ? nil : placeholderName(item.path))
            return PlannedRemoval(path: item.path, bytes: item.sizeBytes, toTrash: !item.permanent, name: name,
                                  pathTells: !isTrash && !(item.permanent && category?.prunes == true))
        }
    }

    /// `<docker:build-cache>` as "Docker build cache".
    static func placeholderName(_ path: String) -> String {
        let words = path.trimmingCharacters(in: CharacterSet(charactersIn: "<>")).replacing(":", with: " ").replacing("-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// Looks for every item once. It touches the disk, so it runs off the main actor, and only once the person opened the sheet: looking
    /// inside Documents or Desktop at launch would make macOS ask for them.
    static func sections(_ runs: [InFlightMarker.Entry], home: String = NSHomeDirectory(),
                         exists: (String) -> Bool? = CleanHistory.exists) -> [Section] {
        runs.map { run in
            let rows = run.items.enumerated().map { index, item in
                let onDisk = item.path.hasPrefix("/")
                let place: Place = switch onDisk ? exists(item.path) : nil {
                case true?: item.pathTells ? .there : .unknown
                case false?: .gone
                case nil: .unknown
                }
                let url = URL(fileURLWithPath: item.path)
                return (bytes: item.bytes ?? 0, row: Row(id: "\(run.id)-\(index)", name: item.name ?? (onDisk ? url.lastPathComponent : item.path),
                                                         folder: onDisk ? short(url.deletingLastPathComponent().path, home: home) : byItsTool,
                                                         path: item.path, place: place, state: state(place, toTrash: item.toTrash),
                                                         size: item.bytes.map(CleanCopy.bytes) ?? "–"))
            }
            let sorted = rows.enumerated().sorted { a, b in
                let (left, right) = (rank(a.element.row.place), rank(b.element.row.place))
                if left != right { return left < right }
                return a.element.bytes != b.element.bytes ? a.element.bytes > b.element.bytes : a.offset < b.offset
            }
            return Section(id: run.id.uuidString, title: run.summary, rows: sorted.map(\.element.row))
        }
    }

    /// `52 still there · 148 gone`, with what could not be looked at when there is any.
    static func caption(_ sections: [Section]) -> String {
        let places = sections.flatMap(\.rows).map(\.place)
        let count = { (place: Place) in places.count { $0 == place } }
        var parts = ["\(count(.there)) still there", "\(count(.gone)) gone"]
        if count(.unknown) > 0 { parts.append("\(count(.unknown)) can’t be checked") }
        return parts.joined(separator: " · ")
    }

    private static func state(_ place: Place, toTrash: Bool) -> String {
        switch place {
        case .there: "Still there"
        case .gone: toTrash ? "Moved" : "Removed"
        case .unknown: "Can’t check"
        }
    }

    private static func rank(_ place: Place) -> Int {
        switch place {
        case .there: 0
        case .unknown: 1
        case .gone: 2
        }
    }

    private static func short(_ path: String, home: String) -> String {
        path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}
