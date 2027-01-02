import Foundation

// One file can sit in several tools' lists: what one tool takes leaves the others, and what its Undo puts back is listed there again. Only
// the lists and their figures follow; nothing here scans or moves a file.

/// Paths, asked whether they hold another one (the path itself or anything inside it) or reach into it.
struct PathSet: Equatable, Sendable {
    private var paths: Set<String> = []
    /// Every folder above one of `paths`.
    private var above: Set<String> = []

    init(_ paths: [String] = []) { insert(paths) }

    var isEmpty: Bool { paths.isEmpty }
    mutating func insert(_ new: [String]) {
        let new = new.map(Self.clean)
        paths.formUnion(new)
        above.formUnion(new.flatMap(Self.folders))
    }

    mutating func remove(_ old: [String]) {
        paths.subtract(old.map(Self.clean))
        above = Set(paths.flatMap(Self.folders))
    }

    func holds(_ path: String) -> Bool {
        guard !isEmpty else { return false }
        let path = Self.clean(path)
        return paths.contains(path) || Self.folders(above: path).contains(where: paths.contains)
    }

    /// It holds `path`, or something inside `path`: a folder that lost a file is no longer what the scan compared.
    func touches(_ path: String) -> Bool { above.contains(Self.clean(path)) || holds(path) }

    private static func folders(above path: String) -> [String] {
        var folders: [String] = [], rest = path[...]
        while let slash = rest.lastIndex(of: "/"), slash > rest.startIndex {
            rest = rest[..<slash]
            folders.append(String(rest))
        }
        return folders
    }

    private static func clean(_ path: String) -> String {
        var path = path[...]
        while path.count > 1, path.hasSuffix("/") { path = path.dropLast() }
        return String(path)
    }
}

extension AppState {
    private var everyLargeFilesState: [LargeFilesState] { [largeFiles, largeFilesFolder?.files].compactMap { $0 } }
    private var everyDuplicatesState: [DuplicatesState] { [duplicates, duplicatesFolder?.state].compactMap { $0 } }

    /// `origin` took `paths`: every other list drops them. `origin` is the state that moved them, which followed its own report.
    func filesMoved(_ paths: [String], by origin: AnyObject?) {
        guard !paths.isEmpty else { return }
        for state in everyCleanState where state !== origin { state.removedElsewhere(paths: paths) }
        for state in everyLargeFilesState where state !== origin { state.removedElsewhere(paths: paths) }
        for state in everyDuplicatesState where state !== origin { state.removedElsewhere(paths: paths) }
    }

    /// The Undo of `origin` put `paths` back.
    func filesReturned(_ paths: [String], by origin: AnyObject?) {
        guard !paths.isEmpty else { return }
        for state in everyCleanState where state !== origin { state.returnedElsewhere(paths: paths) }
        for state in everyLargeFilesState where state !== origin { state.returnedElsewhere(paths: paths) }
        for state in everyDuplicatesState where state !== origin { state.returnedElsewhere(paths: paths) }
    }

    func shareMoves(of files: LargeFilesState) {
        files.movedPaths = { [weak self, weak files] in self?.filesMoved($0, by: files) }
        files.returnedPaths = { [weak self, weak files] in self?.filesReturned($0, by: files) }
    }

    func shareMoves(of copies: DuplicatesState) {
        copies.movedPaths = { [weak self, weak copies] in self?.filesMoved($0, by: copies) }
        copies.returnedPaths = { [weak self, weak copies] in self?.filesReturned($0, by: copies) }
    }
}
