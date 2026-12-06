import Foundation
import Observation
import TinyEngine

// Smart Clean and Large Files on one folder of the home (FS4 to FS14). Mock
// approved 2026-11-28. Each page gets its own state for the folder, beside the
// whole home's, so a folder scan never replaces, clears or merges into the whole home's results, ticks, Undo or Last scan (FS10, FS11).
// Core checks the folder and keeps its scan in a slot of its own (`clean_discover_in`, `large_files_scan_in`); Swift hands it the path
// and never acts on one.
//
// Public API
//   FolderScopePath.display(_:), .isInsideHome(_:)   the chip's `~/` path; whether a picked folder may be scanned (core checks again)
//   FolderScopeEntry.of(path:isDirectory:opaque:held:) Storage's `Clean inside this folder`: its label and which rows can run
//   FolderScopeCopy                                   every line the flow adds, in the app's words
//   CleanFolderEngine, FolderCleanEngine              the calls a folder scan of Smart Clean adds; the `CleanEngine` its state uses
//   SmartCleanFolder, LargeFilesFolder                one page's folder: its path, where it began and its own state

enum FolderScopePath {
    /// The chip's text (FS7): the path from the home, `~/dev`; the home itself is `~`. A path outside the home stays as it is.
    static func display(_ path: String, home: String = NSHomeDirectory()) -> String {
        if path == home { return "~" }
        guard StorageState.contains(home, path) else { return path }
        return "~" + path.dropFirst(home.count)
    }

    /// The home itself or a folder inside it, compared by whole components, as Storage compares (FS5, FS6). Core refuses anything else
    /// before it scans; this only says so first.
    static func isInsideHome(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        path.hasPrefix("/") && StorageState.contains(home, path)
    }

    /// Whether Smart Clean may scan `path` (FS15, core's `folder_scan_allowed` and `clean_folder_root`): not in `Library`, a hidden
    /// folder of the home or a macOS package such as an `.app`, which hold apps' and tools' own files (an editor's extensions, a
    /// language's packages) that would read as build output that comes back. Core refuses the same folders; this only says so first.
    /// Large Files may scan them. `isPackage` is macOS's answer (`URLResourceValues.isPackage`), passed in by checks.
    static func smartCleanAllows(_ path: String, home: String = NSHomeDirectory(), isPackage: (String) -> Bool = FolderScopePath.isPackage)
        -> Bool {
        guard isInsideHome(path, home: home) else { return false }
        let inside = path.dropFirst(home.count).split(separator: "/").map(String.init)
        guard let first = inside.first?.lowercased() else { return true }
        if first == "library" || first.hasPrefix(".") { return false }
        var folder = home
        for name in inside {
            folder += "/" + name
            // Only a folder with an extension can be a package, as core asks.
            if name.contains("."), isPackage(folder) { return false }
        }
        return true
    }

    /// macOS treats `path` as one thing (an app, a Logic project): Finder shows it as a file.
    static func isPackage(_ path: String) -> Bool {
        (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isPackageKey]))?.isPackage == true
    }

    /// The categories a folder scan runs (core's `FOLDER_CATEGORY_IDS`, FS1).
    static let categoryIDs: Set<String> = ["node-modules", "python-caches", "rust-targets", "build-folders"]
}

/// What Storage's `Clean inside this folder` shows for one row of the list (FS4, FS5): the label and, per tool listed in the sidebar,
/// whether its row can start a folder scan and why not. Nil for a file or where neither tool is listed: the card keeps today's actions.
struct FolderScopeEntry: Equatable {
    enum Tool: Equatable { case smartClean, largeFiles, duplicates }

    struct Row: Equatable {
        let tool: Tool
        let enabled: Bool
        /// The row's tooltip when it is dim; nil when the label already says why (outside the home) or the row can run.
        let help: String?
    }

    let label: String
    /// The label says why every row is dim (outside the home).
    let explains: Bool
    /// One plain line under the label when only Smart Clean's row is dim for the kind of folder (FS15); nil otherwise.
    var note: String?
    let rows: [Row]

    /// `held`: why each tool cannot start a scan now (`AppState.smartCleanFolderHeldReason`, `.largeFilesFolderHeldReason`); a tool
    /// absent from it is not in the sidebar. `opaque`: macOS did not let TinySift open the folder.
    static func of(path: String, isDirectory: Bool, opaque: Bool, held: [Tool: String?], home: String = NSHomeDirectory(),
                   isPackage: (String) -> Bool = FolderScopePath.isPackage) -> FolderScopeEntry? {
        guard isDirectory else { return nil }
        let inside = FolderScopePath.isInsideHome(path, home: home)
        let toolFolder = inside && !FolderScopePath.smartCleanAllows(path, home: home, isPackage: isPackage)
        var note: String?
        let rows: [Row] = [Tool.smartClean, .largeFiles, .duplicates].compactMap { tool in
            guard let reason = held[tool] else { return nil }
            if tool == .smartClean, toolFolder {
                note = FolderScopeCopy.toolFolder
                return Row(tool: tool, enabled: false, help: FolderScopeCopy.toolFolder)
            }
            let why = inside ? (opaque ? FolderScopeCopy.notOpened : reason) : nil
            return Row(tool: tool, enabled: inside && !opaque && reason == nil, help: why)
        }
        guard !rows.isEmpty else { return nil }
        return FolderScopeEntry(label: inside ? FolderScopeCopy.insideLabel : FolderScopeCopy.homeOnly, explains: !inside, note: note, rows: rows)
    }
}

/// User-facing strings for the folder-scoped scan and clean flow.
enum FolderScopeCopy {
    /// One sentence for both tools, where a folder cannot be scanned (FS5, FS6).
    static let homeOnly = "Only folders in your home folder can be scanned."
    static let notOpened = "macOS did not let TinySift open this folder."
    /// Storage's reason line and Smart Clean's tooltip in `Library`, a hidden folder or an app, and `Scan Folder…`'s notice there (FS15).
    static let toolFolder = "Smart Clean looks in project folders, not in Library, hidden folders or apps."
    static let clearHelp = "Back to the whole home. These results are cleared."
    static let scanFolder = "Scan Folder…"
    static let smartCleanPickHelp = "Choose a folder in your home to find build output in it."
    static let largeFilesPickHelp = "Choose a folder in your home to find large files in it."
    static let duplicatesPickHelp = "Choose a folder in your home to find duplicate files in it."
    static let pickPrompt = "Scan"
    static let insideLabel = "Clean inside this folder"
    static let smartCleanOption = "Build output your tools make again"
    static let largeFilesOption = "Big files you made or downloaded"
    static let duplicatesOption = "Files with identical contents"
    static let scanningTitle = "Scanning for build output"
    static let heroLabel = "Build output to clean"
    static let emptyTitle = "No build output here"
    static let idleTitle = "Scan this folder"
    static let readOnly = "Read-only scan, nothing is removed"
    static let findLargeFilesHere = "Find Large Files Here"
    static let backToStorage = "Back to Storage"
    static let wholeHome = "Whole Home"

    /// The confirmation's scope sentence (FS9): `14 items in ~/dev.`
    static func confirmScope(items: Int, folder: String) -> String { "\(CleanCopy.items(items)) in \(folder)." }
}

/// The calls a folder scan of Smart Clean adds to `CleanEngine` (FS1, FS10); `Engine` in the app, fakes in checks and scenes. Preview,
/// Keep and removal stay `CleanEngine`'s: core finds the scan by the IDs.
protocol CleanFolderEngine: CleanEngine {
    func cleanDiscoverIn(_ root: String, options: FfiCleanOptions, token: CancellationToken,
                         progress: any ProgressListener) async throws -> FfiDiscovery
    func cleanFolderProtection() async throws -> FfiProtection
    func cleanFolderUnkeep(_ ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection
    func cleanDiscardFolder() async
}

extension Engine: CleanFolderEngine {}

/// `CleanEngine` for one folder: the scan walks `root`, the saved rules answer about the folder's candidates, and everything else is the
/// whole home's call. A `CleanState` built on it is Smart Clean's folder state.
struct FolderCleanEngine: CleanEngine {
    let base: any CleanFolderEngine
    let root: String
    /// The discard of the folder before this one (`AppState.leaveSmartCleanFolder`): a scan waits for it, so it never clears this one's.
    var after: Task<Void, Never>?

    /// Only the folder's build output: a scan of other categories on this state (Done's Empty Trash asks for the Trash) has nothing to
    /// find here and would clear the folder's results in core, so it is refused (`CleanFlowScreen` sends Empty Trash to the whole home).
    func cleanDiscover(_ options: FfiCleanOptions, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiscovery {
        guard options.categories.isEmpty || !Set(options.categories).isDisjoint(with: FolderScopePath.categoryIDs) else {
            throw FfiError.InvalidInput(detail: "a folder scan finds build output only")
        }
        await after?.value
        // Stopped while it waited: core never starts it.
        if token.isCancelled() { throw FfiError.Cancelled }
        return try await base.cleanDiscoverIn(root, options: options, token: token, progress: progress)
    }

    func cleanPreview(_ candidateIds: [String], mode: FfiDeleteMode) async throws -> FfiPreview {
        try await base.cleanPreview(candidateIds, mode: mode)
    }

    func cleanProtection() async throws -> FfiProtection { try await base.cleanFolderProtection() }

    func cleanKeep(_ candidateId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        try await base.cleanKeep(candidateId, expectedRevision: expectedRevision)
    }

    func cleanUnkeep(_ ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        try await base.cleanFolderUnkeep(ruleId, expectedRevision: expectedRevision)
    }

    func cleanRemove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiRemovalReport {
        try await base.cleanRemove(previewId, token: token, progress: progress)
    }

    /// A folder scan names no places (no `Currently checking`, FS9).
    func visibleCleanPlaceCount() async -> Int? { nil }
}

/// `LargeFilesEngine` for one folder: the scan always lists `root`, after the discard of the folder before it; the rest is the whole home's
/// call, which core routes by ID.
struct FolderLargeFilesEngine: LargeFilesEngine {
    let base: any LargeFilesEngine
    let root: String
    var after: Task<Void, Never>?

    func largeFilesScan(root _: String?, groups34MinBytes: UInt64, token: CancellationToken, progress: any ProgressListener) async throws
        -> FfiLargeFilesScan
    {
        await after?.value
        if token.isCancelled() { throw FfiError.Cancelled }
        return try await base.largeFilesScan(root: root, groups34MinBytes: groups34MinBytes, token: token, progress: progress)
    }

    func largeFilesPreview(_ fileIds: [String]) async throws -> FfiLargeFilesPreview { try await base.largeFilesPreview(fileIds) }

    func largeFilesMove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiLargeFilesMoveReport {
        try await base.largeFilesMove(previewId, token: token, progress: progress)
    }

    func largeFilesUndo(_ moveId: String) async throws -> FfiLargeFilesUndoReport { try await base.largeFilesUndo(moveId) }

    func largeFilesDiscardFolder() async { await base.largeFilesDiscardFolder() }
}

/// Smart Clean on one folder (FS9): its own `CleanState` on `FolderCleanEngine`, which never writes Last scan (FS11).
@MainActor final class SmartCleanFolder {
    /// The folder, absolute, as core checked it.
    let path: String
    /// The scan began in Storage Explorer: Done offers `Back to Storage Explorer` (FS14), else `Whole Home`.
    let fromStorage: Bool
    let clean: CleanState

    init(path: String, fromStorage: Bool, clean: CleanState) {
        self.path = path
        self.fromStorage = fromStorage
        self.clean = clean
    }

    var display: String { FolderScopePath.display(path) }
}

extension CleanState {
    /// A Clean or a rule change runs, a preview is being built or its confirmation is open: a folder's state in any of these stays on its
    /// page (FS8). The chip's ✕ is off and the whole home's ways in keep the folder, so an answer never reaches a state the page no longer
    /// draws and no whole-home scan runs behind it.
    var holdsFolderPage: Bool { writes || previewLoading || pendingConfirmation != nil }
}

/// What Smart Clean's page draws for one folder (FS7 to FS9, FS14), handed to it by `CleanFlowScreen`; nil on the whole home.
struct SmartCleanFolderView {
    let path: String
    /// Done offers `Back to Storage Explorer` (FS14), else `Whole Home`.
    let fromStorage: Bool
    /// ✕ on the chip and `Whole Home` (FS8).
    let clear: () -> Void
    let backToStorage: () -> Void
    /// Empty's `Find Large Files Here`: Large Files on the same folder, and why it cannot start now.
    let findLargeFiles: () -> Void
    var findLargeFilesBlocked: String?
}

/// Large Files on one folder (FS12): its own `LargeFilesState`, so the whole home's list, picks and Undo stay (FS10).
@MainActor final class LargeFilesFolder {
    let path: String
    let fromStorage: Bool
    let files: LargeFilesState

    init(path: String, fromStorage: Bool, files: LargeFilesState) {
        self.path = path
        self.fromStorage = fromStorage
        self.files = files
    }

    var display: String { FolderScopePath.display(path) }
}
