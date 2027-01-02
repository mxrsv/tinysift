import Foundation
import TinyEngine

// What the Large Files details panel says about one file (DP1, RW1, LR1). Logic only, no
// SwiftUI. Every sentence is built from a fact this code checks: the matched app is the one core found installed, the age is the
// file's own modification date; with a fact missing the sentence is left out, never guessed.

struct LargeFilesDetails: Equatable {
    let file: FfiLargeFile
    /// "Installer · .dmg".
    let kind: String
    let figure: LargeFilesFigure
    /// The figure split for the panel's large number and its small unit: "1.2" and "GB", with `up to` before a ceiling and `+` after a floor.
    let figureLead: String
    let figureNumber: String
    let figureUnit: String
    let figureTrail: String
    /// "5 months ago", from the file's modification date; nil when it could not be read.
    let age: String?
    let fileName: String
    /// The folder the file sits in, with the home folder as `~`.
    let folder: String
    let appName: String?
    /// Group 5, a file that frees nothing: "8.53 GB, shared with UTM's Windows VM".
    let onDisk: String?
    /// Group 5's main action ("Open in UTM"); nil for a file with no known app and for every other group.
    let openTitle: String?
    let whatItIs: String
    let ifRemoved: String
    /// Group 1: the file that goes and the file that stays, each with its length; nil for every other group.
    let goes: String?
    let stays: String?
    /// Groups 3 and 4: the site the file was downloaded from, host only (core's checked where-from fact); nil when none is known.
    let from: String?

    static let ageLabel = "Modified"
    static let trashSentence = "It goes to the Trash. Undo restores the last move only."

    init(file: FfiLargeFile, modified: Date?, now: Date = Date()) {
        self.file = file
        let url = URL(fileURLWithPath: file.path)
        fileName = url.lastPathComponent
        folder = (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        let ext = url.pathExtension
        kind = file.isElsewhere ? LargeFilesElsewhereCopy.kind(file)
            : [Self.kindName(file), ext.isEmpty ? nil : ".\(ext)"].compactMap { $0 }.joined(separator: " · ")
        figure = LargeFilesFigure(files: [file])
        let parts = figure.parts
        // FN1 says what the 0 is: freed.
        figureLead = parts.lead
        figureNumber = parts.number
        figureUnit = parts.unit + (file.freesNothing ? " freed" : "")
        figureTrail = parts.trail
        // Group 5 knows when the newest file inside a bundle changed; the folder's own date says little.
        age = (file.lastChanged.map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? modified).map { Self.age(of: $0, now: now) }
        appName = file.matchedAppPath.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension }
        onDisk = LargeFilesElsewhereCopy.onDisk(file)
        openTitle = file.isElsewhere ? LargeFilesElsewhereCopy.openTitle(file) : nil
        goes = file.isCopy || file.isUnpackedArchive ? LargeFilesCopiesCopy.goes(file) : nil
        stays = file.isCopy ? LargeFilesCopiesCopy.stays(file) : file.isUnpackedArchive ? LargeFilesCopiesCopy.unpacked(file) : nil
        from = file.downloadedFrom
        switch file.groupKind {
        case .copies where file.isUnpackedArchive:
            whatItIs = LargeFilesCopiesCopy.archiveWhatItIs(file)
            ifRemoved = LargeFilesCopiesCopy.archiveIfRemoved(file)
        case .copies:
            whatItIs = LargeFilesCopiesCopy.whatItIs(file)
            ifRemoved = LargeFilesCopiesCopy.ifRemoved(file)
        case .elsewhere:
            whatItIs = LargeFilesElsewhereCopy.whatItIs(file)
            ifRemoved = LargeFilesElsewhereCopy.ifRemoved(file)
        case .installers:
            whatItIs = appName.map { "The disk image \($0) was installed from." } ?? "An installer for an app."
            ifRemoved = appName.map { "\($0) keeps working. \(Self.trashSentence)" } ?? Self.trashSentence
        default:
            whatItIs = file.reason
            // Empty unless the file is in "May be your only copy": the panel and its confirmation say so, as the list's does (TR1).
            ifRemoved = LargeFilesCopy.onlyCopies([file]) + Self.trashSentence
        }
    }

    /// The single move's question: the file, what it frees, and what removing it does.
    var confirmationTitle: String { "Move “\(file.title)” (\(figure.text)) to the Trash?" }

    /// The single move's confirmation. Moving to the Trash can be undone, so the action is not red.
    var confirmation: ConfirmationCopy {
        ConfirmationCopy(title: confirmationTitle, message: ifRemoved, confirmLabel: "Move to Trash", isDestructive: false)
    }

    /// A Copies row is a recording saved twice, an archive unpacked beside it (LV-L6) or any file compared by content; the lens tells which.
    static func kindName(_ file: FfiLargeFile) -> String {
        switch file.groupKind {
        case .installers: "Installer"
        case .copies: copyKind(file.lensKind)
        default: "File"
        }
    }

    private static func copyKind(_ lens: LargeFilesLens) -> String {
        switch lens {
        case .video: "Video"
        case .installer: "Disk image"
        case .archive: "Archive"
        case .virtualMachine: "Virtual disk"
        case .audio: "Audio"
        case .other: "File"
        }
    }

    private final class RelativeFormatterBox: @unchecked Sendable {
        private let lock = NSLock()
        private let formatter: RelativeDateTimeFormatter = {
            let created = RelativeDateTimeFormatter()
            created.unitsStyle = .full
            return created
        }()

        func string(for date: Date, relativeTo now: Date) -> String {
            lock.lock()
            defer { lock.unlock() }
            return formatter.localizedString(for: date, relativeTo: now)
        }
    }
    private static let relativeFormatter = RelativeFormatterBox()

    static func age(of date: Date, now: Date) -> String {
        relativeFormatter.string(for: date, relativeTo: now)
    }

    /// The file's modification date, read when the panel opens; nil for a file that is gone or unreadable.
    static func modificationDate(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }
}
