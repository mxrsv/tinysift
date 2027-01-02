import Foundation
import TinyEngine

// The board's Smart Clean Result sheet (spec 2026-12-13-widget-board, track A; D39, D70 to D77, D83, D84; renders "Sift — Result Sheet —
// Stayed" and "— All clean"). Logic only: what the sheet says once Smart Clean's own run has its report, from the figures and words the
// Smart Clean page's Done already reads (`SmartCleanRefreshDone`, `CleanDoneModel`, `CleanFailureGroup`), never a scan size or a planned
// amount. The sheet has no ticks: what is left goes back to the Review sheet (D71).
//
// Public API
//   BoardResult.make(done:freeSpace:left:finishedAt:now:)   the sheet for a run's report
//   BoardResult.Figure                                      freed, moved to the Trash or stayed, the one that leads first (D72, D76)
//   BoardResult.Stayed                                      one row per cause the run left, its sentence and its one action (D73),
//                                                           and its paths largest first, which the row opens (D156)
//   BoardResult.Left                                        what the scan still lists after the run, opening the Review sheet (D71)
//   BoardResult.left(clean:)                                what is left after the run (D71)
//   BoardResult.unread(clean:)                              the groups the scan could not read in full (release 0.17 T3)

struct BoardResult: Equatable {
    enum Kind: Equatable { case freed, moved, stayed }

    /// One of the run's three figures: `17.1 GB` `freed`, `5.2 GB` `moved to the Trash`, `1.1 GB` `stayed`.
    struct Figure: Equatable, Identifiable {
        let kind: Kind
        let text: String
        let spoken: String
        var id: Kind { kind }

        var word: String {
            switch kind {
            case .freed: BoardResult.freedWord
            case .moved: BoardResult.movedWord
            case .stayed: BoardResult.stayedWord
            }
        }
    }

    /// What the run could not remove for one cause: the app's sentence with its size, and the one thing a person can do about it.
    struct Stayed: Equatable, Identifiable {
        let id: CleanFailureGroup.Kind
        let sentence: String
        let action: CleanFailureGroup.Action?
        /// The cause's paths, largest first, which the row opens inside itself (D156); read-only, no tick.
        var items: [StayedItem] = []

        /// How many paths show before `Show N more`: a Review group's ten (D81).
        static let limit = 10

        /// The ten largest, or every path once `Show N more` was pressed (D156, as a Review group's D81).
        func shown(expanded: Bool) -> [StayedItem] { expanded ? items : Array(items.prefix(Self.limit)) }

        /// `Show 38 more · 590 MB`: the paths after the ten and what they hold; nil with ten or fewer.
        var more: String? {
            let rest = items.dropFirst(Self.limit)
            guard !rest.isEmpty else { return nil }
            return "Show \(rest.count) more · \(CleanCopy.bytes(rest.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }))"
        }
    }

    /// One path a cause left: its name, its folder as one caption line (`~` for the home), its size from the run's report.
    struct StayedItem: Equatable, Identifiable {
        let id: Int
        let path: String
        let name: String
        let folder: String
        let bytes: UInt64
        /// Nil where the group kept no size for it (a group built without the report).
        let size: String?

        /// The group's paths with their sizes, largest first, then by name.
        static func of(_ group: CleanFailureGroup, home: String) -> [StayedItem] {
            group.paths.enumerated().map { index, path in
                let bytes = index < group.sizes.count ? group.sizes[index] : nil
                return StayedItem(id: index, path: path, name: (path as NSString).lastPathComponent,
                                  folder: CleanReviewPresentation.abbreviate((path as NSString).deletingLastPathComponent, home: home),
                                  bytes: bytes ?? 0, size: bytes.map(CleanCopy.bytes))
            }
            .sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.name < $1.name }
        }
    }

    /// `Left to clean`, `17.6 GB in 15 groups`: the groups the scan still lists, whose Review opens the Review sheet.
    struct Left: Equatable {
        let figure: String
        let groups: Int

        var line: String { "\(figure) in \(groups) \(groups == 1 ? "group" : "groups")" }
    }

    static let completeTitle = "Cleanup complete"
    static let stoppedTitle = "Cleanup stopped"
    /// A run that only emptied the Trash.
    static let emptiedTitle = "Trash emptied"
    /// A run that was only to empty the Trash and did not, or not all of it.
    static let notEmptiedTitle = "Trash not emptied"
    /// The row a run's moves to the Trash leave: its title, and what it says of `size`.
    static let stepTitle = "One step left"
    static func stepText(_ size: String) -> String { "\(size) still takes up space until the Trash is emptied" }
    /// The row when the Trash held things before the run: its title, the run's part, the older part, and a quiet button.
    static let olderTitle = "The Trash also holds older items"
    static let mayHoldOlderTitle = "The Trash may hold older items"
    static func fromClean(_ size: String) -> String { "\(size) from this clean" }
    static func fromBefore(_ older: FfiTrashOlder) -> String {
        guard older.items > 0 else { return "maybe more from before" }
        return "\(older.incomplete ? "at least " : "")\(older.bytes > 0 ? CleanCopy.bytes(older.bytes) : CleanCopy.items(Int(older.items))) from before"
    }
    static let reviewTrash = "Review Trash…"
    static let putBack = "Put Back…"
    /// Beside Put Back… when what is left there has no size to name. True of part of the run, and of a Trash not read yet.
    static let putBackHint = "Some of what this clean moved may still be in the Trash."
    static let freedWord = "freed"
    /// The code's Trash words (`CleanDoneModel.trashLine`, D83): what this run moved, never the whole Trash.
    static let movedWord = "moved to the Trash"
    static let stayedWord = "stayed"
    static let stayedTitle = "Stayed"
    /// Done's table title (`SmartCleanRefreshDoneView.tableTitle`), here one line (D71).
    static let leftTitle = "Left to clean"
    static let review = "Review"
    static let emptyTrash = SmartCleanRefreshDoneLine.emptyTrashTitle
    static let showResult = "Show Result"
    /// Free now's button: the Startup disk sheet in this one's place (D155).
    static let showDisk = "Show Disk"
    /// A Stayed path gone since the run: its caption begins with it.
    static let gone = "Gone"

    /// A Stayed row's disclosure, for VoiceOver and its tooltip (D156).
    static func discloseLabel(open: Bool) -> String { "\(open ? "Hide" : "Show") the items that stayed" }

    let title: String
    /// `Smart Clean · just now`.
    let subtitle: String
    /// `just now`: when the run ended; nil when that is not known.
    var age: String?
    /// The run's figures, the one that leads first: freed when it is above zero, else the larger of the Trash and stayed (D76). A figure
    /// of zero is left out, except freed when nothing else has a figure (a Stop before the first item).
    let figures: [Figure]
    /// Only freed, and only when it leads, is green (D72, D76): the board's green never marks a `0 KB`.
    let leadIsCleanable: Bool
    /// The row that offers Empty Trash (FG3), also after an Empty Trash that failed; nil when nothing moved or when the Trash was found
    /// empty since.
    var trashStep: String?
    /// The Trash held things before this run: `trashStep`'s row says both parts instead, so emptying never reads as only this run's.
    var trashOlder: Older?

    /// `1.3 GB of it put back`; nil when nothing was.
    var putBackLine: String?
    /// Put Back… opens the list of what this run moved. Never decided by a size: a clone or a file kept in iCloud measures 0 bytes.
    var offersPutBack = false

    struct Older: Equatable {
        let title: String
        let fromClean: String
        let fromBefore: String
    }

    /// `Free now 86.6 GB · was 69.5 GB`; nil without both readings.
    let freeLine: String?
    /// The disk after a run that freed something, for the bar in `freeLine`'s place (D297); nil without the disk's size.
    var disk: BoardResultDisk?
    /// One of Done's facts; `warns` when it is why core stopped the run (Done draws that line as a warning).
    struct Note: Equatable, Hashable {
        let text: String
        let warns: Bool
    }

    /// The facts under it, in Done's words and order: why core stopped the run, a removal a tool finishes later, macOS holding space.
    let notes: [Note]
    /// `var` so a scene can give a cause more paths than its fixture run leaves.
    var stayed: [Stayed]
    /// The one-time GitHub invite: a run that freed something, was not stopped and left nothing (Kept → where: under Done's rule).
    let asksStar: Bool
    /// The one-time offer to tell when the disk runs low: a clean that freed something and was not stopped, whatever stayed. Emptying the
    /// Trash alone is not one.
    let asksLowSpace: Bool
    let left: Left?
    /// The groups the scan before the run could not read in full (`SmartCleanUnread`), so neither the run nor `left` speaks for them.
    let unread: [String]

    /// The sheet for a run's report. `freeSpace`: the reading before the run and the disk now. `left`: the groups the scan still lists.
    /// `finishedAt`: when the report arrived (`CleanRunReport.finishedAt`).
    /// `home` abbreviates a Stayed path's folder to `~` (scenes pass the fixture's).
    /// `trashRun`, `trashLeft`: what the run did about the Trash row (`trashRun(_:)`, `trashLeft(_:)`). `trashGone`: Empty Trash was pressed since and found nothing in it.
    /// `trashOlder`: what the Trash held before the run began, nil until it is read.
    /// `putBack`: what the run moved that TinySift can put back, and what left the Trash since; nil with the switch off.
    static func make(done: SmartCleanRefreshDone, freeSpace: LookSmartCleanFreeSpace?, left: Left?, unread: [String] = [], finishedAt: Date?,
                     now: Date, home: String = NSHomeDirectory(), trashRun: TrashRun? = nil, trashLeft: UInt64 = 0, trashGone: Bool = false,
                     trashOlder: FfiTrashOlder? = nil, putBack: SmartCleanPutBack? = nil) -> BoardResult {
        let summary = done.summary
        let stayed = (summary?.failures ?? []).filter(\.isFailure).map {
            Stayed(id: $0.kind, sentence: $0.sentence, action: $0.action, items: StayedItem.of($0, home: home))
        }
        let stayedBytes = summary?.couldntBytes ?? 0
        let trashBytes = summary?.trashBytes ?? 0
        var figures: [Figure] = []
        if trashBytes > 0 { figures.append(Figure(kind: .moved, text: CleanCopy.bytes(trashBytes), spoken: CleanCopy.bytes(trashBytes))) }
        if stayedBytes > 0 { figures.append(Figure(kind: .stayed, text: CleanCopy.bytes(stayedBytes), spoken: CleanCopy.bytes(stayedBytes))) }
        // Beside freed they keep D72's order, the Trash then stayed; with nothing freed the larger leads (D76), the Trash on a tie.
        if done.freedBytes == 0 { figures.sort { lhs, rhs in
            let left = lhs.kind == .moved ? trashBytes : stayedBytes, right = rhs.kind == .moved ? trashBytes : stayedBytes
            return left != right ? left > right : lhs.kind == .moved
        } }
        let freed = Figure(kind: .freed, text: done.freedText, spoken: done.freedSpoken)
        if done.freedBytes > 0 || figures.isEmpty { figures.insert(freed, at: done.freedBytes > 0 ? 0 : figures.endIndex) }
        let notes = [done.stopLine.map { Note(text: $0, warns: true) }, summary?.requestedLine.map { Note(text: $0, warns: false) },
                     summary?.holdsSpaceLine.map { Note(text: $0, warns: false) }].compactMap { $0 }
        let age = finishedAt.map { CleanLastScan.age(of: $0, at: now) }
        // What the run moved there, and what a failed Empty Trash left there.
        let movedStill = trashBytes - min(trashBytes, putBack?.leftTheTrash ?? 0)
        let stillThere = trashGone ? 0 : movedStill.saturatingAdd(trashLeft)
        // Only a clean has a before; a run that failed to empty the Trash keeps the one step.
        let older = trashOlder.flatMap { older in
            stillThere > 0 && trashRun == nil && trashLeft == 0 && (older.items > 0 || older.incomplete)
                ? Older(title: older.items > 0 ? olderTitle : mayHoldOlderTitle, fromClean: fromClean(CleanCopy.bytes(movedStill)), fromBefore: fromBefore(older)) : nil
        }
        let title = switch trashRun {
        case .emptied: emptiedTitle
        case .notEmptied: notEmptiedTitle
        case nil: done.stopped ? stoppedTitle : completeTitle
        }
        return BoardResult(title: title,
                           subtitle: [BoardReview.title, age].compactMap { $0 }.joined(separator: " · "), age: age,
                           figures: figures, leadIsCleanable: done.freedBytes > 0,
                           trashStep: stillThere > 0 ? stepText(CleanCopy.bytes(stillThere)) : nil, trashOlder: older,
                           putBackLine: putBack?.line, offersPutBack: !trashGone && putBack?.offers == true,
                           freeLine: freeSpace?.line, disk: done.freedBytes > 0 ? BoardResultDisk(space: freeSpace, freed: done.freedBytes) : nil,
                           notes: notes, stayed: stayed,
                           asksStar: !done.stopped && done.freedBytes > 0 && stayed.isEmpty && done.stopLine == nil,
                           asksLowSpace: trashRun == nil && !done.stopped && done.freedBytes > 0 && done.stopLine == nil,
                           left: left, unread: unread)
    }

    enum TrashRun: Equatable { case emptied, notEmptied }

    /// How a run that had nothing but the Trash row to do ended; nil for any other run.
    static func trashRun(_ report: FfiRemovalReport) -> TrashRun? {
        guard !report.results.isEmpty, report.results.allSatisfy({ $0.categoryId == "trash" }) else { return nil }
        return report.stopped == nil && report.results.allSatisfy { $0.outcome == .trashEmptied } ? .emptied : .notEmptied
    }

    /// What the Trash still holds after a run that was to empty it and did not. Core measures what is left only when it tried; a row it
    /// skipped (the Trash changed while the dialog was up) or never reached still holds what the scan read.
    static func trashLeft(_ report: FfiRemovalReport) -> UInt64 {
        report.results.filter { $0.categoryId == "trash" }.reduce(UInt64(0)) { total, result in
            switch result.outcome {
            case .trashEmptied, .skipped(reason: .missing, detail: _): total
            case .skipped, .notAttempted: total.saturatingAdd(result.sizeBytes)
            default: total.saturatingAdd(result.bytesLeft)
            }
        }
    }

    /// What the scan still lists after the run, as the Review sheet counts it (its groups and the found figure of its header); nil when
    /// nothing is left.
    @MainActor static func left(clean: CleanState) -> Left? {
        let results = SmartCleanRefreshResults.make(clean: clean)
        // Projects in use are no part of the found figure, so a run that left only them left nothing.
        let left = results.layout.cards.filter { $0.foundBytes > 0 }
        // What open apps hold is a line of that sheet, and part of its figure, beside any group it lists.
        let held = results.layout.cards.isEmpty ? 0 : FoundMore.heldBytes(in: clean)
        guard !left.isEmpty || held > 0 else { return nil }
        let bytes = left.reduce(held) { $0.saturatingAdd($1.foundBytes) }
        return Left(figure: CleanFigure.amount(bytes, mark: CleanSizeMark.combined(left.map(\.foundMark))), groups: left.count + (held > 0 ? 1 : 0))
    }

    /// What the scan could not read, its groups in the Review sheet's order.
    @MainActor static func unread(clean: CleanState) -> [String] {
        SmartCleanUnread.names(clean: clean, rowOrder: SmartCleanRefreshResults.make(clean: clean).rows.map(\.id))
    }

    /// What VoiceOver says for the figures row.
    var spokenFigures: String {
        figures.map { "\($0.spoken) \($0.word)" }.joined(separator: ", ")
    }
}
