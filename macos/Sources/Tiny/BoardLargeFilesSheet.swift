import Foundation
import TinyEngine

// What the board's Large Files sheet says (spec 2026-12-13-widget-board, track B; D90 to D94, D104 to D111; render "TinySift — Large Files
// Sheet"), from `LargeFilesState` and its own words. Logic only: every figure is the page's (`LargeFilesSummary`, `LargeFilesFigure`,
// `LargeFilesToast`), every sentence the code's. The sheet moves files only through `LargeFilesState.requestMove`.
//
// Public API
//   BoardLargeFilesSheet.make(files:folder:now:)   the header's caption, the card, the chips, the footer and the result line
//   BoardLargeFilesSheet.Result                    the result line: the move's own sentence with Undo, Empty Trash or Stop (D92, D104)

@MainActor struct BoardLargeFilesSheet {
    static let title = AppState.Screen.largeFiles.title

    /// `Home folder · scanned 2 days ago`: the scope and the age, never the figure (D106).
    let caption: String
    /// The card: a ceiling's words, the number with its unit, what it counts, the selection's legend and share of the bar.
    let figureLead: String
    let figure: String
    let counts: String
    let legend: String
    let share: Double
    /// The chips (`All` with no count, each kind that has files) and the size floor's label.
    let chips: [BoardToolChip]
    let sizeLabel: String
    /// The age filter's label.
    let ageLabel: String
    /// What the end of the list opens.
    let leftOut: LargeFilesLeftOut
    /// The footer: the selection's words (no size), the button's name with its size, and why it waits.
    let footerWords: String
    let moveTitle: String
    let moveHeld: String?
    /// Every pick the filters hide, which `Show` brings back (build line: `N selected · N hidden by filter`).
    let hiddenPicks: Int?
    let selectedCount: Int

    /// `scope` is the folder's display name on a folder scan; nil on the whole home. `saved` is the whole home's last finished scan kept
    /// across launches (the tile's own, `AppState.foundTotals`): it dates a sheet that holds no list this session.
    static func make(files: LargeFilesState, folder: String?, now: Date, saved: CleanLastScan? = nil) -> BoardLargeFilesSheet {
        let summary = files.summary
        let picked = files.pickedFiles
        let line = files.pickLine
        // The card counts what the figure counts: a pick the size floor hides is in the footer's words, not in the bar.
        let counted = files.found.filter { $0.countsInTotal && files.filter.passesLimits($0) }
        let pickedCounted = counted.filter { files.isPicked($0.id) }
        let whole = summary.total.bytes
        let share = whole == 0 ? 0 : min(Double(LargeFilesFigure(files: pickedCounted).bytes) / Double(whole), 1)
        let parts = summary.total.parts
        // A backup's size is not in the card's figure, so beside it a picked backup is a count, never more GB than the whole.
        let pickedBackups = picked.filter(\.isDeviceBackup), pickedFiles = picked.filter { !$0.isDeviceBackup }
        let backupCount = pickedBackups.isEmpty ? nil : LargeFilesBackupCopy.count(pickedBackups.count, of: pickedBackups)
        let legend = picked.isEmpty ? Self.nothingSelected
            : pickedFiles.isEmpty ? "\(backupCount ?? "") selected"
            : ["\(LargeFilesFigure(files: pickedFiles).text) selected", backupCount].compactMap { $0 }.joined(separator: " · ")
        let scope = folder ?? LookLargeFilesHubModel.homeScope
        // Move waits for another feature's scan (`moveBlockedReason`), or, with the list whole, for a write elsewhere or a running action
        // (`writeBlocked`), which the Scan button names the same way (`writeHeldReason`).
        let waiting = files.phase == .found && !files.isBusy && files.writeBlocked && files.moveBlockedReason == nil
        let held = files.keepsList ? CleanCopy.waitForScan : files.moveBlockedReason.map { "\($0). Wait for it to finish." }
            ?? (files.isEndingScan ? Self.waitForOperation : waiting ? files.writeHeldReason ?? Self.waitForOperation : nil)
        let words: String
        // A hold comes before `Nothing selected`: the header's Scan Again waits on it too and says why only here (D152).
        if let held {
            words = held
        } else if picked.isEmpty {
            words = Self.nothingSelected
        } else if let hidden = line.hidden {
            words = "\(picked.count) selected · \(hidden) hidden by filter"
        } else if picked.contains(where: \.isDeviceBackup) {
            // A backup is not one of the card's files, so there is no "of N" to count it in.
            words = "\(picked.count) selected"
        } else {
            words = "\(picked.count) of \(summary.files) selected"
        }
        return BoardLargeFilesSheet(
            caption: [scope, age(files, now: now, saved: folder == nil ? saved : nil)].joined(separator: " · "), figureLead: parts.lead,
            figure: parts.number + "\u{00A0}" + parts.unit + parts.trail, counts: "in \(summary.files) \(summary.files == 1 ? "file" : "files")", legend: legend,
            share: share, chips: chips(files), sizeLabel: files.filter.floorLabel, ageLabel: files.filter.age.label,
            leftOut: LargeFilesLeftOut(unchecked: files.uncheckedProjects, libraries: files.librariesLeftOut), footerWords: words,
            moveTitle: picked.isEmpty ? "Move to Trash…" : "Move \(LargeFilesFigure(files: picked).text) to Trash…",
            moveHeld: held, hiddenPicks: line.hidden, selectedCount: picked.count)
    }

    /// A group lists ten files before `Show N more` (D108), not the page's five.
    static let sectionLimit = 10
    /// The line beside Other large files' title: the size it starts at.
    static func otherLargeNote(_ files: LargeFilesState) -> String {
        "\(LargeFilesFigure(bytes: files.filter.minBytes, isExact: true).text) or more"
    }

    static let nothingSelected = "Nothing selected"
    static let waitForOperation = "Wait for the current task to finish."

    /// `scanned 2 days ago`, or what the state says before a list: the page's own status words in lower case.
    static func age(_ files: LargeFilesState, now: Date, saved: CleanLastScan? = nil) -> String {
        switch files.phase {
        // After a relaunch the tile dates the saved scan, one that found nothing or is past 7 days too (D251); the caption dates the same
        // one, its body is the page's idle hub.
        case .idle: return saved.map { "scanned \(CleanLastScan.age(of: $0.finishedAt, at: now))" } ?? "not scanned yet"
        case .scanning where !files.keepsList: return "scanning…"
        case .cancelled: return "scan stopped"
        case .failed(let message): return message == LargeFilesState.busyMessage ? "another operation is running" : "scan failed"
        case .found, .scanning:
            return files.scannedAt.map { "scanned \(CleanLastScan.age(of: $0, at: now))" } ?? "scanned"
        }
    }

    /// D93, D105: `All` with no count, then only the kinds that have files at this size (a selected kind stays so the way back shows);
    /// Virtual machines says its rows are listed only, and a kind with device backups how many of its rows the card leaves out, so the chips
    /// never contradict the card's file count.
    static func chips(_ files: LargeFilesState) -> [BoardToolChip] {
        let all = files.found, filter = files.filter
        var chips = [BoardToolChip(id: "all", title: "All", selected: filter.kind == nil, spoken: "All kinds")]
        for kind in LargeFilesLens.allCases {
            let count = filter.count(of: kind, in: all)
            guard count > 0 || filter.kind == kind else { continue }
            let listedOnly = kind == .virtualMachine && LargeFilesFilter.machinesListedOnly(all, minBytes: filter.minBytes)
            let note = listedOnly ? filter.machinesNote(all) : filter.backupsNote(kind, all)
            chips.append(BoardToolChip(id: kind.rawValue, title: kind.name, count: count, note: note, selected: filter.kind == kind,
                                       spoken: [kind.fullName, "\(count)", note].compactMap { $0 }.joined(separator: ", ")))
        }
        return chips
    }

    /// The card read as one sentence for VoiceOver.
    var spoken: String { "\(figureLead) \(figure) \(counts), \(legend)".trimmingCharacters(in: .whitespaces) }

    // MARK: The result line

    /// The result line (D92, D104): the notice the page floats, with the actions the code offers on it; a × only on a line with no Undo.
    struct Result: Equatable {
        enum Action: Equatable { case stop(enabled: Bool), undo, emptyTrash(enabled: Bool), openAutomation }

        let mark: BoardToolMark
        let title: String
        let detail: String?
        /// Undo's own help, which was the notice's second line (`Undo restores the last move only`).
        let undoHelp: String?
        let actions: [Action]
        /// A line with no Undo keeps its × (D104); one that carries Undo has none, so Undo is never dropped, nor while a stopped scan
        /// that ends in core holds Undo back.
        let dismissable: Bool

        @MainActor static func of(_ files: LargeFilesState, finder: PermissionObservation) -> Result? {
            // A new scan ends the last move's line; Stop brings it back.
            if files.isScanning { return nil }
            if files.holdsActionGuard, files.moving == nil {
                return Result(mark: .running, title: BoardRun.puttingBack.caption, detail: nil, undoHelp: nil, actions: [], dismissable: false)
            }
            guard let toast = LargeFilesToast.of(files, finder: finder) else { return nil }
            let mark: BoardToolMark = switch toast.mark {
            case .running: .running
            case .ok: .symbol("trash")
            case .info: .symbol("info.circle")
            case .warning: .warning
            }
            // UR-L1: while files move the line's one action is Stop; the move's own line then brings Undo and Empty Trash.
            if files.moving != nil { return Result(mark: mark, title: toast.title, detail: nil, undoHelp: nil, actions: [.stop(enabled: !files.stopping)], dismissable: false) }
            var actions: [Action] = []
            if files.canUndo { actions.append(.undo) }
            if let move = files.lastMove, move.moved > 0 {
                actions.append(toast.finderOff ? .openAutomation : .emptyTrash(enabled: !files.isBusy && files.moveBlockedReason == nil))
            }
            let undoLine = toast.detail == LargeFilesToast.undoLine
            // Scan Again stays on while Undo stands, as on Browsers, so the line says what it costs (detail review 2026-12-19).
            let details = [undoLine ? nil : toast.detail, files.canUndo ? BoardBrowsersSheet.scanEndsUndo : nil].compactMap { $0 }
            return Result(mark: mark, title: toast.title, detail: details.isEmpty ? nil : details.joined(separator: "\n"),
                          undoHelp: files.canUndo ? LargeFilesToast.undoLine : nil, actions: actions,
                          dismissable: !actions.contains(.undo) && !files.isEndingScan)
        }
    }
}
