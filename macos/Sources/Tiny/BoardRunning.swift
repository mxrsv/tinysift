import Foundation
import TinyEngine

/// The one way a tool says that it is at work (widget-board D290, D291): its tile names the work and how far it is, and its sheet keeps the
/// list with one progress line over it. On in development and canary builds only until the maintainer turns it on for release
/// (`DevFlags`). Checks set `override`.
enum RunningStatesSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.runningStates) }
}

/// Work under way as a tile says it: `Cleaning · 3 of 12` with a white bar, or its words alone while the code knows no total.
struct BoardRun: Equatable {
    let caption: String
    /// What a 1x tile falls back to (`3 of 12`); nil when the caption has no shorter form.
    var short: String?
    /// What comes between the two where the tile is narrower (`1.3M of 9.5M files`).
    var middle: String?
    /// The share done, 0 to 1; nil draws no bar, never one the code cannot fill.
    var share: Double?

    /// `verb` and its count: `Moving 2 of 3`, `Cleaning · 3 of 12`; the words alone (`Cleaning…`) before the first count.
    static func counted(_ verb: String, separator: String = " · ", done: UInt64, of total: UInt64) -> BoardRun {
        guard total > 0 else { return BoardRun(caption: "\(verb)…") }
        let count = "\(min(done, total)) of \(total)"
        return BoardRun(caption: verb + separator + count, short: count, share: Double(min(done, total)) / Double(total))
    }

    static let cleaning = "Cleaning"
    static let moving = "Moving"
    static let removing = "Removing"
    static let stopping = BoardRun(caption: "Stopping…")
    static let puttingBack = BoardRun(caption: "Putting back…")

    /// `Measuring · 1.3M of 9.5M files`, the Startup disk sheet's own words; a Disk tile too narrow for them shows the count alone.
    static func measuring(_ progress: FfiProgress?, share: Double?) -> BoardRun {
        BoardRun(caption: BoardDiskSheet.measuringWords(progress), short: "Measuring", middle: progress.map(LookDiskRows.walked), share: share)
    }
}

/// A scan over the list it will replace, as the line on top of that list says it (D291): `Scanning again · 41,203 checked`.
struct BoardRescan: Equatable {
    let words: String
    /// The share done, 0 to 1; nil draws a spinner alone.
    var share: Double?

    /// `detail` is what the tool counts, in its own words; nil before the first count, or where core reports none.
    static func again(_ detail: String?) -> BoardRescan {
        BoardRescan(words: detail.map { "Scanning again · \($0)" } ?? "Scanning again…")
    }
}

extension BoardTileContent {
    /// The tile while its tool works: the last figure dimmed, the work under it, and its bar. A click opens the sheet, which holds Stop.
    mutating func show(_ run: BoardRun, target sheet: BoardTarget) {
        state = figure.map { .rescanning($0) } ?? .scanning
        caption = run.caption
        shortCaption = run.short
        middleCaption = run.middle
        progress = run.share
        target = sheet
    }
}

@MainActor extension LargeFilesState {
    /// The line over the kept list; nil while no scan keeps one.
    var rescan: BoardRescan? { keepsList ? .again(checked > 1 ? LargeFilesCopy.checked(checked) : nil) : nil }

    var boardRun: BoardRun? {
        if let moving {
            return stopping ? .stopping : .counted(BoardRun.moving, separator: " ", done: UInt64(movedSoFar), of: UInt64(moving))
        }
        return holdsActionGuard ? .puttingBack : nil
    }
}

@MainActor extension DuplicatesState {
    var rescan: BoardRescan? {
        guard keepsList else { return nil }
        return switch progress.stage {
        case .listing: .again(progress.checked > 1 ? LargeFilesCopy.checked(progress.checked) : nil)
        case .comparing: .again("comparing files that share a size")
        case .reading: .again("\(DuplicatesCopy.read(progress.read, of: max(progress.toRead, 1))) read")
        }
    }

    var boardRun: BoardRun? {
        guard holdsActionGuard else { return nil }
        guard phase == .moving else { return .puttingBack }
        return stopping ? .stopping : .counted(BoardRun.moving, separator: " ", done: UInt64(moved.done), of: UInt64(moved.total))
    }
}

@MainActor extension PageCleanRunNotice {
    /// The page's running notice as its tile says it: Clean's count while its run goes, else the notice's own words.
    func boardRun(progress: FfiProgress?) -> BoardRun {
        if stopTitle == Self.stopping { return .stopping }
        guard canStop, let progress, let total = progress.total else { return BoardRun(caption: title, short: canStop ? nil : CleanCopy.cleaning) }
        return .counted(BoardRun.cleaning, done: progress.completed, of: total)
    }
}

@MainActor extension ProjectsState {
    /// Words alone (D153): the size so far belongs to the new list, not to the one shown.
    var rescan: BoardRescan? { keepsList ? .again(nil) : nil }

    var boardRun: BoardRun? {
        if movingWorktrees { return BoardRun(caption: ProjectsCleanCopy.movingWorktrees, short: "\(BoardRun.moving)…") }
        return runNotice?.boardRun(progress: clean.progress)
    }
}

@MainActor extension BrowsersState {
    var rescan: BoardRescan? { keepsList ? .again(reading) : nil }

    var boardRun: BoardRun? { runNotice?.boardRun(progress: clean.progress) ?? (cleaning ? .puttingBack : nil) }
}

@MainActor extension DockerState {
    var rescan: BoardRescan? { keepsList ? .again(nil) : nil }

    var boardRun: BoardRun? {
        guard cleaning else { return nil }
        guard !stopping else { return .stopping }
        let done = marks.values.filter { $0 != .waiting && $0 != .removing }.count
        return .counted(BoardRun.removing, done: UInt64(done), of: UInt64(marks.count))
    }
}

@MainActor extension DiskBreakdownState {
    /// The disk's figure stays current, so its tile never dims.
    var boardRun: BoardRun? {
        isMeasuring ? .measuring(progress, share: fraction) : nil
    }
}

extension AppState {
    /// What each tool's tile says while the tool cleans, moves or puts back; empty with the switch off. A folder's list works on the same
    /// tile, whose sheet shows that folder.
    var boardRuns: [Screen: BoardRun] {
        guard RunningStatesSwitch.isOn else { return [:] }
        let runs: [(Screen, BoardRun?)] = [
            (.largeFiles, largeFiles.boardRun ?? largeFilesFolder?.files.boardRun),
            (.duplicates, duplicates.boardRun ?? duplicatesFolder?.state.boardRun),
            (.projects, projects.boardRun),
            (.browsers, browsers.boardRun),
            (.docker, docker.boardRun),
        ]
        return Dictionary(uniqueKeysWithValues: runs.compactMap { screen, run in run.map { (screen, $0) } })
    }

    var boardMeasuring: BoardRun? { RunningStatesSwitch.isOn ? breakdown.boardRun : nil }
}
