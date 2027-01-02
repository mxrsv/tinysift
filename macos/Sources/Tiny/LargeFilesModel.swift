import Foundation
import TinyEngine

// What the Large Files page shows and says, from core's records. Logic only, no SwiftUI.
// Core decides what a file is, what it frees and why; Swift names the groups, formats the figures and words the confirmation.
//
// Public API
//   LargeFilesGroup          the groups the page draws, in order (iPhone and iPad backups, Copies, Installers, May be your only copy, Other large files, Remove these elsewhere)
//   LargeFilesSection        one group on screen: its files, what they free and what is picked
//   LargeFilesFigure         one figure the way the app's other Clean figures read (FG-L1; an inexact one is an upper bound)
//   LargeFilesCopy           the bar, the confirmation and the outcome sentences

/// The raw values are core's group identifiers; the cases are in GR1's order, after the backups.
enum LargeFilesGroup: String, CaseIterable, Sendable {
    /// Only while `DeviceBackupsSwitch` is on; each may be the only copy of what the device held.
    case deviceBackups = "device_backups"
    case copies
    case installers
    case onlyCopy = "only_copy"
    case otherLarge = "other_large"
    /// Listed, never picked or moved from here (OW1, FN1).
    case elsewhere

    var title: String {
        switch self {
        case .deviceBackups: "iPhone and iPad backups"
        case .copies: "Copies"
        case .installers: "Installers"
        // Core groups these by kind and hashes nothing: another copy may be anywhere, so the title claims none.
        case .onlyCopy: "May be your only copy"
        case .otherLarge: "Other large files"
        case .elsewhere: "Remove these elsewhere"
        }
    }

    /// Beside the title, only where the rows do not say it themselves: each Copies, Installers and Only copy row gives its own reason.
    var detail: String {
        switch self {
        case .deviceBackups, .copies, .installers, .onlyCopy, .otherLarge: ""
        case .elsewhere: "from here they free nothing, or leave an app’s list pointing at nothing"
        }
    }

    /// GR1: Copies and Installers can be picked as a whole; the groups that need a look first have no Pick all.
    var canPickAll: Bool { self == .copies || self == .installers }
    /// Group 5 has no pick circle and no total: its rows free nothing by being moved from here.
    var canPick: Bool { self != .elsewhere }
}

/// One group on screen. Rows keep core's order (what each frees, largest first) and do not move when picked.
struct LargeFilesSection: Equatable, Identifiable {
    let group: LargeFilesGroup
    let files: [FfiLargeFile]
    let picked: Set<String>

    var id: String { group.rawValue }

    /// What the whole group frees once the Trash is emptied.
    var total: LargeFilesFigure { LargeFilesFigure(files: files) }
    var pickedFiles: [FfiLargeFile] { files.filter { picked.contains($0.id) } }
    var pickedTotal: LargeFilesFigure { LargeFilesFigure(files: pickedFiles) }
    /// Pick all picks every row; with every row picked the same button clears them (the mock's "Clear").
    var allPicked: Bool { !files.isEmpty && files.allSatisfy { picked.contains($0.id) } }

    /// The rows drawn: all of them, or the first `LargeFilesCopy.sectionLimit` until the "N more" row is opened (GR2).
    /// `limit` is ten on a board sheet (D108); the page keeps its five.
    func shown(expanded: Bool, limit: Int = LargeFilesCopy.sectionLimit) -> [FfiLargeFile] { expanded ? files : Array(files.prefix(limit)) }
    /// What the "N more" row stands for; empty while the group fits its limit.
    func hidden(limit: Int = LargeFilesCopy.sectionLimit) -> [FfiLargeFile] { Array(files.dropFirst(limit)) }
    var hidden: [FfiLargeFile] { hidden() }

    /// The sections of `files` in group order; an empty group is not drawn (GR1).
    static func sections(of files: [FfiLargeFile], picked: Set<String>) -> [LargeFilesSection] {
        LargeFilesGroup.allCases.compactMap { group in
            let inGroup = files.filter { $0.group == group.rawValue }
            return inGroup.isEmpty ? nil : LargeFilesSection(group: group, files: inGroup, picked: picked)
        }
    }
}

/// What some files free together. A file the volume could not vouch for makes the sum an upper bound ("up to"), the app's mark for a
/// figure that may be high: private bytes fall back to the allocated blocks there.
struct LargeFilesFigure: Equatable {
    let bytes: UInt64
    let isExact: Bool

    init(bytes: UInt64, isExact: Bool) {
        self.bytes = bytes
        self.isExact = isExact
    }

    init(files: [FfiLargeFile]) {
        bytes = files.reduce(0) { $0 &+ $1.freesBytes }
        isExact = files.allSatisfy(\.freesIsExact)
    }

    var mark: CleanSizeMark { isExact ? .exact : .upTo }
    /// "1.2 GB", or "up to 1.2 GB" when it may be high. The amount never breaks between its number and its unit.
    var text: String { mark.write(measure).replacingOccurrences(of: " ", with: "\u{00A0}") }
    /// "1.2 GB" without its mark, its number and unit apart by a no-break space: what a view draws beside the mark's own parts.
    var measure: String {
        // Nothing frees "0 MB" (FN1), not Clean's "0 KB".
        (bytes == 0 ? "0 \(ResourceFormat.mb)" : CleanFigure(bytes: bytes).measure).replacingOccurrences(of: " ", with: "\u{00A0}")
    }
    var spoken: String { [mark.spokenLead, measure.replacingOccurrences(of: "\u{00A0}", with: " ")].filter { !$0.isEmpty }.joined(separator: " ") }

    /// The figure in parts for a big number with a small unit: a ceiling's words, the number, the unit and a floor's `+`. Nothing frees "0 MB".
    var parts: (lead: String, number: String, unit: String, trail: String) {
        if bytes == 0 { return ("", "0", ResourceFormat.mb, "") }
        let figure = CleanFigure(bytes: bytes, mark: mark)
        return (figure.lead, figure.value, figure.unit, figure.trail)
    }
}

enum LargeFilesCopy {
    static let sectionLimit = 5

    /// The row that closes a long group: how many rows it hides, and how many of those are picked.
    static func more(_ hidden: [FfiLargeFile], picked: Set<String>) -> (name: String, note: String?) {
        let pickedCount = hidden.filter { picked.contains($0.id) }.count
        return ("\(hidden.count) more", pickedCount == 0 ? nil : "\(pickedCount) picked")
    }

    static func files(_ count: Int) -> String { "\(count) \(count == 1 ? "file" : "files")" }

    static let scanning = "Scanning for large files…"
    /// "18,420", the count in the scanning ring's centre (status-display SR7), in the Mac's own number format like the sizes on the page;
    /// shown from the second report, so the start marker never reads "1".
    static func count(_ count: UInt64) -> String { count.formatted() }
    /// "18,420 checked", what VoiceOver reads for the ring.
    static func checked(_ count: UInt64) -> String { "\(Self.count(count)) checked" }

    /// "3 picked · 1.2 GB", the bar's left side.
    static func bar(_ picked: [FfiLargeFile]) -> String {
        picked.isEmpty ? "Nothing picked" : "\(picked.count) picked · \(LargeFilesFigure(files: picked).text)"
    }

    /// The confirmation of Move to Trash…: the files, largest five then "and N more", and what happens (TR1). Moving to the Trash
    /// can be undone, so the action is not red. `items` are the preview's, in the order core will move them. `hidden` are the IDs of
    /// picks the kind chip or the size filter hides: the list behind the dialog does not show them, so they come first, each says so,
    /// and a sentence counts them, so a move whose picks are all hidden never reads as a move of nothing.
    /// A device backup changes the whole dialog (`LargeFilesBackupCopy`): it names the device and the date, and asks to look at iCloud first.
    static func confirmation(_ items: [FfiLargeFile], hidden: Set<String> = [], newestBackup: String? = nil) -> ConfirmationCopy {
        LargeFilesBackupCopy.confirmation(items, hidden: hidden, newest: newestBackup) ?? filesConfirmation(items, hidden: hidden)
    }

    /// The files by name and size, hidden ones first, the largest `sectionLimit` and how many more.
    static func named(_ items: [FfiLargeFile], hidden: Set<String>) -> String {
        let bySize = items.sorted { $0.freesBytes > $1.freesBytes }
        let named = (bySize.filter { hidden.contains($0.id) } + bySize.filter { !hidden.contains($0.id) }).prefix(sectionLimit)
        var lines = named.map { "\($0.title) · \(LargeFilesFigure(files: [$0]).text)\(hidden.contains($0.id) ? " · \(hiddenMark)" : "")" }
        if items.count > named.count { lines.append("and \(items.count - named.count) more") }
        return lines.joined(separator: "\n")
    }

    static func filesConfirmation(_ items: [FfiLargeFile], hidden: Set<String>) -> ConfirmationCopy {
        let frees = LargeFilesFigure(files: items).text
        let one = items.count == 1
        let message = named(items, hidden: hidden) + "\n\n" + hiddenPicks(items, hidden: hidden) + onlyCopies(items)
            + "\(one ? "It goes" : "They go") to the Trash and \(one ? "frees" : "free") \(frees) once it is emptied. Undo works until then."
        return ConfirmationCopy(title: "Move \(files(items.count)) to the Trash?", message: message, confirmLabel: "Move to Trash",
                                isDestructive: false)
    }

    static let hiddenMark = "hidden by filter"

    /// How many of the files the current filter hides, as the confirmation's own sentence; empty when it hides none.
    static func hiddenPicks(_ items: [FfiLargeFile], hidden: Set<String>) -> String {
        let count = items.filter { hidden.contains($0.id) }.count
        if count == 0 { return "" }
        if items.count == 1 { return "It is hidden by the current filter. " }
        if count == items.count { return "All of them are hidden by the current filter. " }
        return "\(count) of these \(count == 1 ? "is" : "are") hidden by the current filter. "
    }

    /// How many of the files may be the only copy (the group is by kind, nothing is compared), as the confirmation's own sentence (TR1);
    /// empty when none is.
    static func onlyCopies(_ items: [FfiLargeFile]) -> String {
        let only = items.filter { $0.groupKind == .onlyCopy }.count
        if only == 0 { return "" }
        if items.count == 1 { return "It may be your only copy. " }
        if only == items.count { return "Each may be your only copy. " }
        return "\(only) of them may be your only copy. "
    }

    /// A scan that found nothing but could not read every folder (the sentence naming them comes first).
    static let unreadTitle = "Some folders couldn’t be read"
    static let uncheckedTitle = "Some projects couldn’t be checked"
    static let unreadRest = "The other folders hold no large files to move."
    static let emptyTrashHelp = "Empties the whole Trash, in iCloud Drive and on your other disks too"

    /// Why a move ended before its last file, and how many files it did not attempt (they are not moved, whatever they were doing).
    static func stopped(_ reason: FfiStopReason, notAttempted: Int, of items: [FfiLargeFile] = []) -> String {
        let left = notAttempted > 0 ? " \(LargeFilesBackupCopy.count(notAttempted, of: items)) \(notAttempted == 1 ? "was" : "were") not moved." : ""
        switch reason {
        case .cancelled: return "The move was stopped." + left
        case .automationDenied: return "macOS denied Automation access, so the move stopped." + left
        case .protectionChanged: return "The list of kept paths changed, so the move stopped." + left
        case .protectionUnavailable: return "TinySift could not read its list of kept paths again, so the move stopped." + left
        }
    }

    /// UR-L1: the floating notice's line while files go to the Trash.
    static func moving(_ count: Int, of items: [FfiLargeFile] = []) -> String { "Large Files is moving \(LargeFilesBackupCopy.count(count, of: items)) to the Trash…" }

    static let held = "Kept: a path you always keep covers it, so it stays where it is."
    static let moveFailed = "Nothing was moved."

    /// The line under the list after a move: what went to the Trash, what stayed and why.
    static func moved(_ summary: LargeFilesMoveSummary) -> String {
        [movedHead(summary), stayed(summary)].compactMap { $0 }.joined(separator: ". ")
    }

    /// "3 files in the Trash · frees 1.31 GB once it is emptied", the first part of `moved`.
    static func movedHead(_ summary: LargeFilesMoveSummary) -> String {
        "\(LargeFilesBackupCopy.count(summary)) in the Trash · frees \(summary.freed.text) once it is emptied"
    }

    /// `moved` once another Clean emptied the Trash: "3 files moved · the Trash was emptied. 2 stayed where they were".
    static func emptied(_ summary: LargeFilesMoveSummary) -> String {
        ["\(LargeFilesBackupCopy.count(summary)) moved · the Trash was emptied", stayed(summary)].compactMap { $0 }.joined(separator: ". ")
    }

    /// "2 stayed where they were", the second part of `moved`; nil when every file moved.
    static func stayed(_ summary: LargeFilesMoveSummary) -> String? {
        summary.stayed > 0 ? "\(summary.stayed) stayed where \(summary.stayed == 1 ? "it was" : "they were")" : nil
    }

    /// Why files stayed, one line per file: all of them while they are few, else the first `reasonLimit` and how many more stayed, so
    /// no file's reason is dropped in silence and a long run does not fill the page. Nil when every file moved.
    static func stayedReasons(_ reasons: [String]) -> String? {
        guard !reasons.isEmpty else { return nil }
        let more = reasons.count - reasonLimit
        let shown = reasons.prefix(reasonLimit).joined(separator: " ")
        return more > 0 ? "\(shown) \(more) more stayed too." : shown
    }

    static let reasonLimit = 3

    /// What one file that stayed says, by core's cause (RM2).
    static func cause(_ cause: FfiFailureCause?) -> String {
        switch cause {
        case .noPermission: "TinySift is not allowed to move it. Full Disk Access may fix that."
        case .inUse: "It is in use."
        case .needsAdministrator: "Only an administrator can move it."
        case .protectedByMacos: "macOS protects it."
        case .changedSinceScan: "It changed after the scan. Scan again."
        case .automationDenied: "macOS denied Automation access."
        case .alreadyGone: "It was already gone."
        case .diskFull: "The disk is full. Empty the Trash, then try again."
        case .other, nil: "It could not be moved."
        }
    }

    /// What Undo did: how many went back, and for the rest why not.
    static func undone(_ report: FfiLargeFilesUndoReport, of items: [FfiLargeFile] = []) -> String {
        let stayed = report.results.count - Int(report.restoredCount)
        let back = LargeFilesBackupCopy.count(Int(report.restoredCount), of: items)
        guard stayed > 0 else { return "\(back) put back." }
        let why = report.results.compactMap { result -> String? in
            switch result.outcome {
            case .restored: nil
            case .originalExists: "something is at its old path now"
            case .folderMissing: "its folder is gone"
            case .notInTrash: "it is no longer in the Trash"
            case .replaced: "the Trash holds something else under that name"
            case .unknownLocation: "macOS did not say where it went"
            case .failed(let detail): detail
            }
        }
        let first = Array(Set(why)).sorted().first.map { " (\($0))" } ?? ""
        return "\(back) put back; \(stayed) could not be\(first)."
    }
}

/// What a finished move leaves on screen: how much went where, with the ID Undo needs.
struct LargeFilesMoveSummary: Equatable {
    /// Core's ID for Undo; nil when nothing can be put back by path.
    let moveID: String?
    let moved: Int
    /// Files that were tried and stayed (in use, protected, kept): each has a reason. Not the ones a stopped move never reached.
    let stayed: Int
    /// Files a stopped move did not attempt (core's `notAttemptedCount`).
    let notAttempted: Int
    /// Freed once the Trash is emptied, measured by core right before each move.
    let freed: LargeFilesFigure
    /// The files that moved, as the list showed them, so Undo can draw them again.
    let files: [FfiLargeFile]
    /// One line per file that stayed, for the sentence under the list.
    let reasons: [String]
}

extension LargeFilesMoveSummary {
    init(report: FfiLargeFilesMoveReport, files shown: [FfiLargeFile]) {
        let byID = Dictionary(shown.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        moveID = report.moveId
        moved = Int(report.movedCount)
        notAttempted = Int(report.notAttemptedCount)
        stayed = max(report.results.count - moved - notAttempted, 0)
        freed = LargeFilesFigure(bytes: report.bytesMovedToTrash, isExact: !report.bytesMovedIsUpperBound)
        files = report.results.compactMap { result in
            if case .movedToTrash = result.outcome { byID[result.fileId] } else { nil }
        }
        reasons = report.results.compactMap { result in
            if case .movedToTrash = result.outcome { return nil }
            if case .notAttempted = result.outcome { return nil }
            let name = byID[result.fileId]?.title ?? URL(fileURLWithPath: result.path).lastPathComponent
            // A path the user always keeps is a choice, not a failure: no cause, its own sentence.
            if case .skipped(let reason, _) = result.outcome, reason == .kept || reason == .holdsKept { return "\(name): \(LargeFilesCopy.held)" }
            return "\(name): \(LargeFilesCopy.cause(result.cause))"
        }
    }
}

/// Storage Explorer's way to Large Files (LF4): beside a disk reading that is not
/// normal, and only while the page is in the sidebar. It opens the page and starts nothing.
enum LargeFilesEntry {
    static let title = "Find large files"

    static func isOffered(disk severity: Severity, pageListed: Bool) -> Bool { severity != .normal && pageListed }
}
