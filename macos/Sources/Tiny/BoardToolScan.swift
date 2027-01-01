import Foundation

// A tool sheet's body while its first scan runs (spec 2026-12-13-widget-board, D335). Logic only: `BoardToolScanView` draws it.
//
// Public API
//   BoardToolScan.projects(_:) / largeFiles(_:) / duplicates(_:folder:) / browsers(_:)   the body of each sheet's running scan

/// One layout for every tool: the tool's symbol, what is being read, one large figure, a quiet line, and a bar only where the total is
/// known. The figure is what the scan has found, or what it has checked for a tool that reports no size.
struct BoardToolScan: Equatable {
    let symbol: String
    let title: String
    /// Nil until the scan has something to count; its room is kept.
    var figure: String?
    /// After the figure, or alone in its place.
    var words: String
    /// Its line is kept while nil, so nothing moves when it comes.
    var detail: String?
    /// How far the scan is, 0...1; nil where core reports no total.
    var share: Double?

    var spoken: String {
        let size = figure.map { "\(CleanSizeMark.spoken(written: $0)) \(words)" } ?? words
        return [title, size, detail].compactMap { $0 }.joined(separator: ", ")
    }

    static let starting = "Starting…"
    static let checkedWords = "items checked"
    static let filesWords = "files checked"
    static let browsersWords = "browsers"
    /// Core reads a browser the list does not hold (installed since, or the list failed), so there is no "2 of 3" and no bar.
    static let countless = "Reading its profiles"

    /// What Projects' scan has found so far, and how many of its kinds of build output it has read.
    @MainActor static func projects(_ projects: ProjectsState) -> BoardToolScan {
        // `scanTracker` is not observed; reading `progress` redraws this on each of core's updates.
        let counted = projects.clean.progress != nil, reading = projects.clean.phase == .scanning
        return BoardToolScan.projects(tracker: counted || !reading ? projects.clean.scanTracker : nil, grouping: !reading)
    }

    /// `grouping`: every kind is read and core sorts what it found by project.
    static func projects(tracker: SmartCleanScanTracker?, grouping: Bool) -> BoardToolScan {
        let line = tracker?.line
        let figure = tracker?.foundBytes.map(CleanFigure.sizeText)
        return BoardToolScan(symbol: AppState.Screen.projects.icon, title: ProjectsModel.Hub.scanningTitle, figure: figure,
                             words: figure == nil ? SmartCleanScanList.nothingYet : SmartCleanScanList.foundSoFar,
                             detail: grouping && line != nil ? "Sorting by project" : line.map { "\($0.completed) of \($0.total) kinds of build output" },
                             share: line.map { min(1, Double($0.completed) / Double(max($0.total, 1))) } ?? 0)
    }

    @MainActor static func largeFiles(_ files: LargeFilesState) -> BoardToolScan {
        largeFiles(checked: files.checked, folder: files.root.map { StorageState.displayName($0) }, reading: files.reading)
    }

    /// Core's first reports are markers (0 and 1), not a count. `reading`: the walk is over and files that share a size are read.
    static func largeFiles(checked: UInt64, folder: String?, reading: LargeFilesState.Reading? = nil) -> BoardToolScan {
        let counted = checked > 1
        return BoardToolScan(symbol: AppState.Screen.largeFiles.icon, title: reading == nil ? "Scanning \(folder ?? "your home folder")" : DuplicatesCopy.stageTitle(.reading),
                             figure: counted ? LargeFilesCopy.count(checked) : nil, words: counted ? checkedWords : starting,
                             detail: reading.map { "\(DuplicatesCopy.read($0.done, of: $0.of)) read" },
                             share: reading.map { min(1, Double($0.done) / Double(max($0.of, 1))) })
    }

    @MainActor static func duplicates(_ page: DuplicatesState, folder: String?) -> BoardToolScan {
        duplicates(page.progress, folder: folder)
    }

    /// `folder`: the one folder a folder scan lists, as the sheet names it.
    static func duplicates(_ progress: DuplicatesProgress, folder: String? = nil) -> BoardToolScan {
        let counted = progress.checked > 0
        let candidates = "\(DuplicatesCopy.files(Int(clamping: progress.candidates))) to compare"
        let detail: String? = switch progress.stage {
        case .listing: nil
        case .comparing: candidates
        case .reading: "\(candidates) · \(DuplicatesCopy.read(progress.read, of: max(progress.toRead, 1))) read"
        }
        let title = folder.flatMap { progress.stage == .listing ? "Listing files in \($0)" : nil } ?? DuplicatesCopy.stageTitle(progress.stage)
        return BoardToolScan(symbol: AppState.Screen.duplicates.icon, title: title,
                             figure: counted ? DuplicatesCopy.count(progress.checked) : nil, words: counted ? filesWords : starting, detail: detail,
                             share: progress.stage == .reading ? min(1, Double(progress.read) / Double(max(progress.toRead, 1))) : nil)
    }

    @MainActor static func browsers(_ browsers: BrowsersState) -> BoardToolScan {
        BoardToolScan.browsers(found: browsers.found, reading: browsers.reading)
    }

    static func browsers(found: [BrowserFound], reading: String?) -> BoardToolScan {
        let index = reading.flatMap { name in found.firstIndex { $0.name == name } }
        return BoardToolScan(symbol: AppState.Screen.browsers.icon, title: reading.map { "Scanning \($0)" } ?? "Scanning browsers",
                             figure: index.map { "\($0 + 1) of \(found.count)" }, words: index != nil ? browsersWords : reading == nil ? starting : countless,
                             share: reading == nil ? 0 : index.map { Double($0) / Double(max(found.count, 1)) })
    }
}
