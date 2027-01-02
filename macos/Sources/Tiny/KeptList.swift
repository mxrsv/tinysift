import Foundation
import TinyEngine

// The last list of Large Files, Duplicates, Projects and Browsers, kept on this Mac so a tile's figure still opens onto what made it after
// a relaunch (spec 2026-12-24-kept-lists-and-group-reasons, Part A). Logic only. A kept list is for reading: it holds no core ID, so
// nothing can be ticked, moved or cleaned from it. Never sent anywhere.
//
// Public API
//   KeptList                        what the rows draw, and the scan's time
//   KeptListStore                   one file per page in the app's own folder, readable by the person alone, left out of backups
//   AppState.keepLists(in:)         reads the stored lists and keeps every finished scan's from then on
//   AppState.keptList(_:now:)       the list a sheet with none of its own shows
//   AppState.forgetKeptLists()      Reset all settings: the lists and their figures go

struct KeptList: Codable, Equatable, Sendable {
    /// One row in the words it had on the sheet; a project's size also holds its worktrees (`rows(of:)`). `id` is its place in the list.
    struct Row: Codable, Equatable, Identifiable, Sendable {
        let id: Int
        let name: String
        var reason: String?
        /// Nil for a browser's profile, which is no file to show.
        var path: String?
        let bytes: UInt64
        var mark = CleanSizeMark.exact
        /// The heading it stood under; nil in a list with none.
        var group: String?
    }

    /// Raised when the stored form changes: another version's file is deleted, never guessed at.
    static let currentVersion = 1
    static let limit = 500

    let version: Int
    /// The scan's own time, equal to its kept figure's: the two are one scan or neither is shown.
    let finishedAt: Date
    let rows: [Row]
    /// The scan found more rows than `limit`.
    let cut: Bool

    /// The `limit` largest of `rows`, in the order the sheet had them.
    init(rows all: [Row], finishedAt: Date, limit: Int = KeptList.limit) {
        version = Self.currentVersion
        self.finishedAt = finishedAt
        cut = all.count > limit
        let kept = cut ? Set(all.sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.id < $1.id }.prefix(limit).map(\.id)) : nil
        rows = kept.map { kept in all.filter { kept.contains($0.id) } } ?? all
    }

    func isStale(at now: Date) -> Bool { now.timeIntervalSince(finishedAt) >= CleanLastScan.freshFor }

    // MARK: Words

    static let note = "From your last scan. Scan again to choose what to clean."
    static let scanningNote = "Checking what changed since your last scan"
    static let allGone = "Nothing from your last scan is left"
    /// Under `allGone`: what to press, or what already comes by itself, so the sheet never asks for a scan that is on its way.
    static func allGoneText(scanning: Bool, queued: Bool) -> String {
        if scanning { return "The new list shows here when the scan finishes." }
        return queued ? "\(WaitingCopy.nextTitle). \(WaitingCopy.nextText)" : "Scan again to see what’s there now."
    }
    static var cutNote: String { "Showing the \(limit) largest" }

    static func size(_ row: Row) -> String { row.mark.write(amount(row)) }
    /// A row that frees nothing reads `0 MB`, as on the Large Files sheet, the one list that has such rows.
    private static func amount(_ row: Row) -> String { row.bytes == 0 ? "0 \(ResourceFormat.mb)" : CleanFigure.sizeText(row.bytes) }
    static func spokenSize(_ row: Row) -> String {
        [row.mark.spokenLead, amount(row)].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The Projects list, whatever its chip shows: each project's folder, its output and what its Clean could take.
    @MainActor static func rows(of projects: ProjectsState) -> [Row] {
        rows(of: ProjectsModel.rows(projects.shownProjects, ticked: [], filter: .all, worktrees: projects.attached))
    }

    /// A row counts what the tile's figure does (`ProjectsModel.totals`): the project's build folders and the worktrees that can be
    /// ticked under it. It says how many worktrees are in its size, never how many were ticked: a kept list ticks nothing.
    static func rows(of projects: [ProjectsModel.Row]) -> [Row] {
        let sized = projects.map { project in
            let worktrees = project.worktrees.filter { !$0.locked && ($0.bytes ?? 0) > 0 }
            let count = worktrees.isEmpty ? "" : " · \(worktrees.count) worktree\(worktrees.count == 1 ? "" : "s")"
            return (project: project, reason: project.keptDetail + count, bytes: worktrees.reduce(project.bytes) { $0 + ($1.bytes ?? 0) })
        }
        let order = sized.enumerated().filter { $0.element.bytes > 0 }
            .sorted { a, b in a.element.bytes != b.element.bytes ? a.element.bytes > b.element.bytes : a.offset < b.offset }
        return order.enumerated().map { index, item in
            Row(id: index, name: item.element.project.name, reason: item.element.reason, path: item.element.project.id, bytes: item.element.bytes)
        }
    }

    /// A Large Files row's sentence as it still reads right days later. Core counts a file's age from its scan ("Video · changed today",
    /// `only_copy_reason` in `row_words.rs`), so a kept row names the day instead, as the locale's short date (D214).
    static func lasting(_ reason: String, changed: Int64?) -> String {
        guard let changed, let age = reason.range(of: " · changed ", options: .backwards) else { return reason }
        let day = Date(timeIntervalSince1970: TimeInterval(changed)).formatted(.dateTime.day().month(.defaultDigits).year(.twoDigits))
        return reason[..<age.upperBound] + day
    }

    // MARK: What is still there

    /// The rows' headings in order, each with its rows, without the rows whose path is in `gone`.
    func sections(without gone: Set<String> = []) -> [(group: String?, rows: [Row])] {
        var sections: [(group: String?, rows: [Row])] = []
        for row in rows where row.path.map({ !gone.contains($0) }) ?? true {
            if let last = sections.indices.last, sections[last].group == row.group {
                sections[last].rows.append(row)
            } else {
                sections.append((row.group, [row]))
            }
        }
        return sections
    }

    /// The paths that no longer exist. It reads each path's own metadata, so a dangling link still exists, and only an answer of "no such
    /// file" counts: a path macOS refuses to read stays in the list.
    static func gone(_ paths: [String]) -> Set<String> {
        Set(paths.filter { path in
            var info = stat()
            guard lstat(path, &info) != 0 else { return false }
            return errno == ENOENT || errno == ENOTDIR
        })
    }
}

/// `~/Library/Application Support/<bundle id>/last-lists/`, one file per page and one for the board
/// (`LaunchMemory`). Only the files it names are ever read or removed.
struct KeptListStore: Equatable {
    static let folderName = "last-lists"

    let directory: URL

    /// Beside the Clean run reports, in the app's own folder; nil when that folder cannot be named.
    static func standard() -> KeptListStore? {
        CleanRunReportStore.standard().map {
            KeptListStore(directory: $0.directory.deletingLastPathComponent().appendingPathComponent(folderName, isDirectory: true))
        }
    }

    func file(_ screen: AppState.Screen) -> URL { directory.appendingPathComponent("\(screen.rawValue).json") }

    /// The stored list, when it is `figure`'s own scan and still fresh. Any other file is deleted: damaged, another version, too old, or
    /// left without its figure.
    func load(_ screen: AppState.Screen, figure: CleanLastScan?, now: Date) -> KeptList? {
        guard let data = try? Data(contentsOf: file(screen)) else { return nil }
        if let list = try? JSONDecoder().decode(KeptList.self, from: data), list.version == KeptList.currentVersion, !list.rows.isEmpty,
           !list.isStale(at: now), let figure, figure.bytes > 0, figure.finishedAt == list.finishedAt {
            return list
        }
        remove(screen)
        return nil
    }

    /// The folder is made for the person alone before anything is written into it, so the file is never readable by another account.
    func save(_ list: KeptList, for screen: AppState.Screen) throws { try write(JSONEncoder().encode(list), to: file(screen)) }

    func write(_ data: Data, to target: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try data.write(to: target, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
    }

    func remove(_ screen: AppState.Screen) { try? FileManager.default.removeItem(at: file(screen)) }
}

extension AppState {
    /// Reads the stored lists and keeps every finished scan's from now on. The app calls it at launch; checks pass a folder of their own
    /// and scenes keep nothing.
    func keepLists(in store: KeptListStore) {
        keptListStore = store
        for screen in Self.foundScreens {
            keptLists[screen.rawValue] = store.load(screen, figure: foundTotals[screen.rawValue], now: folderClock())
        }
        scheduleKeptExpiry()
    }

    /// What `screen`'s sheet shows while it has no list of its own: the last finished scan's rows, for 7 days.
    func keptList(_ screen: Screen, now: Date) -> KeptList? {
        guard let list = keptLists[screen.rawValue], !list.isStale(at: now) else { return nil }
        return list
    }

    /// A finished scan's rows take the kept list's place, dated as its figure; no figure or no rows keeps none. A list that cannot be
    /// written is not shown either, so what stands on the sheet is what a relaunch would show.
    func keepList(_ screen: Screen, figure: CleanLastScan?) {
        guard let store = keptListStore else { return }
        let key = screen.rawValue
        let rows = figure.map { $0.bytes > 0 } == true ? currentRows(screen) : []
        guard let figure, !rows.isEmpty, folderClock().timeIntervalSince(figure.finishedAt) < CleanLastScan.freshFor else {
            dropKeptList(screen)
            return
        }
        let list = KeptList(rows: rows, finishedAt: figure.finishedAt)
        guard keptLists[key] != list else { return }
        do {
            try store.save(list, for: screen)
            keptLists[key] = list
        } catch {
            dropKeptList(screen)
        }
        scheduleKeptExpiry()
    }

    /// When `screen`'s list was scanned, also while a scan runs that may give it back, so neither a move, an Undo nor a stopped rescan gives an old list 7 more days. Nil while nothing is
    /// kept: the figure alone is then dated by `recordFound`.
    func keptScanDate(_ screen: Screen) -> Date? {
        guard keptListStore != nil else { return nil }
        return switch screen {
        case .largeFiles: largeFiles.listDate
        case .duplicates: duplicates.scannedAt
        case .projects: projects.scannedAt
        case .browsers: browsers.scannedAt
        default: nil
        }
    }

    func dropKeptList(_ screen: Screen) {
        guard let store = keptListStore else { return }
        keptLists[screen.rawValue] = nil
        store.remove(screen)
    }

    /// `Reset all settings`: the four lists, the figures they belong to and what the board said last, on disk and in this run.
    func forgetKeptLists() {
        guard keptListStore != nil else { return }
        for screen in Self.foundScreens {
            dropKeptList(screen)
            foundTotals[screen.rawValue] = nil
            foundForgotten[screen.rawValue] = keptScanDate(screen)
        }
        SidebarFoundStore.save(foundTotals, to: defaults)
        forgetMemory()
    }

    /// Deletes the lists that reached 7 days, at launch and while the app stays open.
    func expireKeptLists() {
        let now = folderClock()
        for screen in Self.foundScreens where keptLists[screen.rawValue]?.isStale(at: now) == true { dropKeptList(screen) }
        scheduleKeptExpiry()
    }

    private func scheduleKeptExpiry() {
        keptListExpiry?.cancel()
        keptListExpiry = nil
        guard let oldest = keptLists.values.map(\.finishedAt).min() else { return }
        let wait = max(1, oldest.addingTimeInterval(CleanLastScan.freshFor).timeIntervalSince(folderClock()))
        keptListExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.expireKeptLists()
        }
    }

    // MARK: Rows

    /// The rows of `screen`'s list now, in its order and its words.
    private func currentRows(_ screen: Screen) -> [KeptList.Row] {
        switch screen {
        case .largeFiles:
            let files = LargeFilesSection.sections(of: largeFiles.found, picked: []).flatMap { section in
                section.files.map { (section.group.title, $0) }
            }
            return files.enumerated().map { index, item in
                let (group, file) = item
                return KeptList.Row(id: index, name: file.title, reason: KeptList.lasting(file.displayReason, changed: file.lastChanged), path: file.path, bytes: file.freesBytes,
                                    mark: file.freesIsExact ? .exact : .upTo, group: group)
            }
        case .duplicates:
            return duplicates.groups.enumerated().map { index, group in
                let row = BoardDuplicatesSheet.row(group, page: duplicates)
                return KeptList.Row(id: index, name: group.name, reason: "\(row.files) · \(row.keeps)\(row.reason)", path: group.keeperMember?.path,
                                    bytes: group.extra, mark: group.isExact ? .exact : .upTo)
            }
        case .projects:
            return KeptList.rows(of: projects)
        case .browsers:
            // The browser, the profile's name and its size: never the account, a site or a count of what was visited.
            let sized = browsers.settledProfiles.compactMap { profile -> (BrowserProfileModel, UInt64, Bool)? in
                let parts = [profile.space.bytes, profile.offline.bytes].compactMap { $0 }
                let bytes = parts.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
                return bytes > 0 ? (profile, bytes, parts.contains(where: \.isFloor)) : nil
            }
            return sized.enumerated().map { index, item in
                let (profile, bytes, floor) = item
                return KeptList.Row(id: index, name: profile.solo ? profile.browser.shortName : profile.name, bytes: bytes,
                                    mark: floor ? .atLeast : .exact, group: profile.browser.shortName)
            }
        default:
            return []
        }
    }
}
