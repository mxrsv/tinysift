import Foundation
import TinyEngine

// Share Space on the Duplicates sheet (spec 2026-12-25-duplicates-share-space): every copy keeps its place and becomes an APFS clone of
// the file it equals, so identical files use the space of one. This holds the switch, the words, the confirmation and what a run did.
// `DuplicatesState` runs it; core compares, replaces and measures (`duplicates_share`). Nothing here changes a file.
//
// Public API
//   ShareSpaceSwitch.isOn            whether the sheet offers Share Space beside Move to Trash
//   DuplicatesAction                 what the sheet's button does with the ticked copies
//   DuplicatesShareRun               a run's files and bytes, for its progress line
//   DuplicatesShareResult            the result line: the measured figure, then every file that was not shared and why
//   DuplicatesShareCopy              the words

/// Whether Duplicates offers Share Space: on in development and canary builds, where the Develop menu turns it off and on; off in a
/// release until the owner says it is on. Checks set `override`.
enum ShareSpaceSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.shareSpace) }
}

/// What the sheet does with the ticked copies.
enum DuplicatesAction: String, CaseIterable, Hashable, Sendable {
    case moveToTrash, shareSpace

    var title: String {
        switch self {
        case .moveToTrash: "Move to Trash"
        case .shareSpace: "Share Space"
        }
    }
}

/// One run's copies in core's order. A group's file that stays counts with its first copy, so the line counts every file that ends up
/// sharing.
struct DuplicatesShareRun: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        let groupID: String
        let bytes: UInt64
    }

    let items: [Item]
    var done = 0

    /// Every file that ends up sharing, the ones that stay included.
    var files: Int { items.count + Set(items.map(\.groupID)).count }
    /// The file being worked on, from 1.
    var current: Int {
        guard done < items.count else { return files }
        return done + 1 + Set(items.prefix(done + 1).map(\.groupID)).count
    }
    var bytes: UInt64 { items.reduce(0) { $0 &+ $1.bytes } }
    var bytesDone: UInt64 { items.prefix(done).reduce(0) { $0 &+ $1.bytes } }
}

/// A group's copies that were not shared, with why, for its row and for the result line.
struct DuplicatesUnshared: Equatable, Sendable {
    let groupID: String
    let line: String
}

/// What a run did, until Done or the next run.
struct DuplicatesShareResult: Equatable, Sendable {
    let title: String
    /// What the title cannot say alone: space that comes back later, a Stop, then each file not shared and why.
    let lines: [String]
    let warns: Bool
    var unshared: [DuplicatesUnshared] = []

    /// A run that never started or gave no answer.
    static func refused(_ message: String) -> DuplicatesShareResult { DuplicatesShareResult(title: message, lines: [], warns: true) }

    /// `name` is the group's file name.
    init(report: FfiDuplicatesShareReport, name: (String) -> String) {
        let run = DuplicatesShareCopy.outcome(shared: report.bytesShared, freed: report.bytesFreedNow,
                                              copies: report.results.filter(\.replaced).count)
        var lines = run.detail.map { [$0] } ?? []
        if report.notAttemptedCount > 0 { lines.append(DuplicatesShareCopy.notReached(Int(clamping: report.notAttemptedCount))) }
        var order: [String] = []
        var stayed: [String: [(why: String, name: String)]] = [:]
        var left: [String] = []
        for result in report.results {
            let why: String
            switch result.outcome {
            case .shared, .notAttempted: continue
            case .skipped(let reason): why = DuplicatesShareCopy.why(reason)
            case .failed(_, let leftPath):
                if let leftPath { left.append(DuplicatesShareCopy.leftBeside(leftPath)) }
                // The copy shares its space already; only a file beside it could not be taken away.
                if result.replaced { continue }
                why = DuplicatesShareCopy.stepFailed
            }
            if stayed[result.groupId] == nil { order.append(result.groupId) }
            stayed[result.groupId, default: []].append((why, (result.path as NSString).lastPathComponent))
        }
        unshared = order.map { group in
            // One sentence per reason, in the order the reasons came.
            var said: [String] = []
            for entry in stayed[group] ?? [] where !said.contains(entry.why) { said.append(entry.why) }
            let sentences = said.map { why -> String in
                let files = (stayed[group] ?? []).filter { $0.why == why }
                return DuplicatesShareCopy.skipped(name: files.count == 1 ? files[0].name : name(group), copies: files.count, why: why)
            }
            return DuplicatesUnshared(groupID: group, line: sentences.joined(separator: " "))
        }
        title = run.title
        self.lines = lines + left + unshared.map(\.line)
        warns = !unshared.isEmpty || !left.isEmpty || report.notAttemptedCount > 0 || run.warns
    }

    private init(title: String, lines: [String], warns: Bool) {
        self.title = title
        self.lines = lines
        self.warns = warns
    }
}

enum DuplicatesShareCopy {
    static let sections = "What to do with the copies"
    static let line = "Every file stays where it is. Identical files use the space of one."
    static let button = "Share Space…"
    static let help = "Select a group to share the space of its files"
    static let review = "Review before anything changes"
    static let nothingSelected = "Nothing selected"
    static let sharingAge = "sharing space…"
    static let sharingStatus = "Sharing space"
    static let stopHelp = "Stop before the next file"
    static let fact = "The ticked copies stay where they are and share its space. An edit to one does not change the others."
    static let cloneFact = "A clone of the copy marked Keep already shares its space, so there is nothing more to free."
    static let done = "Done"
    static let reveal = "Show in Finder"
    static let nothingChanged = "Nothing was changed."
    static let outOfDate = "The list is out of date. Nothing was changed; scan again."
    static let unknownOutcome = "TinySift could not confirm which files share their space. Scan again to see them as they are now."
    static let stepFailed = "a step failed, so it was left as it was"
    static let hardLinked = "The selected copies have hard links that would keep their space, so sharing would free nothing."

    /// `2.8 GB`, never with a mark of its own: every sentence here says `up to` itself.
    static func size(_ bytes: UInt64) -> String { LargeFilesFigure(bytes: bytes, isExact: true).measure }

    static func footer(_ bytes: UInt64, groups: Int) -> String { "Up to \(size(bytes)) · \(DuplicatesCopy.groups(groups))" }

    /// `In ~/Movies and ~/Desktop`: where a group's files stay.
    static func places(_ paths: [String], home: String = NSHomeDirectory()) -> String {
        var folders: [String] = []
        for path in paths {
            let folder = DuplicatesPaths.folder(path, home: home)
            if !folders.contains(folder) { folders.append(folder) }
        }
        switch folders.count {
        case 0, 1: return "In \(folders.first ?? "")"
        case 2: return "In \(folders[0]) and \(folders[1])"
        default: return "In \(folders[0]) and \(DuplicatesCopy.count(folders.count - 1)) other folders"
        }
    }

    // MARK: Confirmation

    static func confirmTitle(_ files: Int) -> String { "Share the space of \(DuplicatesCopy.files(files))?" }

    static func confirmMessage(files: Int, leftOut: Int) -> String {
        let all = files == 2 ? "Both files" : "All \(DuplicatesCopy.files(files))"
        var parts = ["\(all) stay in their folders and open as before. If you edit one, the others do not change.",
                     "Each file is compared again right before it is changed. One that differs is skipped."]
        if leftOut > 0 {
            parts.append("\(DuplicatesCopy.copies(leftOut)) with hard links \(leftOut == 1 ? "is" : "are") left out, because sharing would free nothing.")
        }
        return parts.joined(separator: "\n\n")
    }

    static func confirmNote(_ bytes: UInt64) -> String { "This frees up to \(size(bytes)). It cannot be undone, and no file is lost." }

    // MARK: Run

    static func sharing(_ run: DuplicatesShareRun) -> String {
        "Sharing \(DuplicatesCopy.count(run.current)) of \(DuplicatesCopy.files(run.files)) · \(size(run.bytesDone)) of \(size(run.bytes))"
    }

    static func sharingButton(_ run: DuplicatesShareRun) -> String {
        "Sharing \(DuplicatesCopy.count(run.current)) of \(DuplicatesCopy.count(run.files))…"
    }

    static func summary(_ copies: Int) -> String { "Share the space of \(DuplicatesCopy.copies(copies))" }

    /// The figure is the measured one: what the volume's free space rose by. The rest is said to come later only as something that can
    /// be, since nothing here reads which snapshot holds a block.
    static func outcome(shared: UInt64, freed: UInt64?, copies: Int) -> (title: String, detail: String?, warns: Bool) {
        guard copies > 0 else { return (nothingChanged, nil, true) }
        let still = "every file is still there"
        guard shared > 0 else { return ("The files share their space · \(still)", nil, false) }
        guard let freed else {
            return ("Up to \(size(shared)) shared · \(still)", "TinySift could not measure how much space came back.", false)
        }
        // Free space moves by itself while a run measures it, so a small gap says nothing.
        if freed >= shared - shared / 10 { return ("\(size(freed)) freed · \(still)", nil, false) }
        let later = "Time Machine snapshots on this Mac can hold the rest until macOS removes them, usually within a day."
        if freed == 0 {
            let all = "Time Machine snapshots on this Mac can hold it until macOS removes them, usually within a day."
            return ("No space freed yet · \(still)", "The files now share \(size(shared)). \(all)", false)
        }
        return ("\(size(freed)) freed so far · \(still)", "The files now share \(size(shared)). \(later)", false)
    }

    static func notReached(_ copies: Int) -> String {
        "Stopped before \(DuplicatesCopy.copies(copies)), which \(copies == 1 ? "is as it was" : "are as they were")."
    }

    /// `IMG_2041.jpg was skipped, because it changed after the scan.`
    static func skipped(name: String, copies: Int, why: String) -> String {
        copies == 1 ? "\(name) was skipped, because \(why)." : "\(DuplicatesCopy.copies(copies)) of \(name) were skipped, because \(why)."
    }

    /// The reason in words that read after one name and after a count.
    static func why(_ reason: FfiShareSkip) -> String {
        switch reason {
        case .check(.keeperChanged, _): "the file to share with changed after the scan"
        case .check(let reason, _): DuplicatesCopy.why(reason) == DuplicatesCopy.why(nil) ? "a safety check did not pass" : DuplicatesCopy.why(reason)
        case .differs: "the contents are no longer the same"
        case .hardLinked: "a hard link would keep the space"
        case .locked: "it is locked"
        case .notOwned: "it belongs to another user"
        case .cloud: "a cloud service syncs it"
        case .specialStorage: "macOS stores it compressed or with extra data"
        case .notSupported: "this disk cannot share space between files"
        case .metadataNotKept: "its dates, tags or permissions could not be kept"
        }
    }

    /// A run could not take its second file away.
    static func leftBeside(_ path: String) -> String {
        "A second file with the same contents is still beside it: \(DuplicatesPaths.display(path)). You can delete it."
    }

    /// The notice for files an earlier run left (a crash, a power cut): nothing deletes them for the user.
    static func interrupted(_ left: [FfiInterruptedShare]) -> String {
        let name = left.first.map { ($0.path as NSString).lastPathComponent } ?? ""
        let what = left.count == 1 ? "Share Space stopped beside \(name) and left a second file with the same contents."
            : "Share Space stopped and left \(DuplicatesCopy.files(left.count)) with the same contents beside yours, the first beside \(name)."
        return "\(what) Your \(left.count == 1 ? "file is" : "files are") whole. Finder shows the hidden \(left.count == 1 ? "one" : "ones") with ⇧⌘."
    }
}

extension ConfirmationCopy {
    /// The approved mock's confirmation: what stays, the comparison, the ceiling. It counts every file, the ones shared with included.
    static func shareSpace(_ preview: FfiDuplicatesSharePreview) -> ConfirmationCopy {
        let groups = Set(preview.items.map(\.groupId))
        let files = preview.items.count + groups.count
        var copy = ConfirmationCopy(title: DuplicatesShareCopy.confirmTitle(files),
                                    message: DuplicatesShareCopy.confirmMessage(files: files, leftOut: preview.hardLinkedIds.count),
                                    confirmLabel: DuplicatesAction.shareSpace.title, isDestructive: false)
        copy.note = DuplicatesShareCopy.confirmNote(preview.sharesBytes)
        return copy
    }
}
