import Foundation
import TinyEngine

// iPhone and iPad backups on the Large Files sheet: a group of rows that can go to the Trash, each whole. Core lists a backup here only
// when it is finished and names its device and its date (`device_backups.rs`); this words it. A backup may be the only copy of what the
// device held, so it is never ticked beforehand, has no Select all, and is in no figure of space to win.
//
// Public API
//   DeviceBackupsSwitch            whether the scan asks core for them; off for release
//   FfiLargeFile.isDeviceBackup    a row of this group
//   FfiLargeFile.countsInTotal     a row the sheet's, the board's and Scan Everything's figures count
//   LargeFilesBackupCopy           the row's caption and glyph, its details and the confirmation

/// Off, every backup stays a row to remove in Finder.
enum DeviceBackupsSwitch {
    /// Set by a scene or a check.
    nonisolated(unsafe) static var override: Bool?
    static var isOn: Bool { override ?? DevFlags.shared.isOn(.deviceBackups) }
}

extension FfiLargeFile {
    var isDeviceBackup: Bool { groupKind == .deviceBackups }
    /// Not a row only another app can remove, and not a backup, which nobody should read as junk.
    var countsInTotal: Bool { !isElsewhere && !isDeviceBackup }
}

enum LargeFilesBackupCopy {
    static let dateLabel = "Backed up"
    static let spaceNote = "The space comes back when you empty the Trash. Undo works until then."

    /// `iPhone`, `iPad`, `iPod touch`; `device` for a kind core did not recognise.
    static func device(_ file: FfiLargeFile) -> String {
        switch file.backupDevice {
        case "iphone": "iPhone"
        case "ipad": "iPad"
        case "ipod": "iPod touch"
        default: "device"
        }
    }

    static func symbol(_ file: FfiLargeFile) -> String {
        switch file.backupDevice {
        case "iphone": "iphone"
        case "ipad": "ipad"
        case "ipod": "ipodtouch"
        default: "externaldrive"
        }
    }

    /// `14 Mar 2025`, in the Mac's own order.
    static func date(_ file: FfiLargeFile) -> String? {
        file.lastBackup.map { Date(timeIntervalSince1970: TimeInterval($0)).formatted(.dateTime.day().month(.abbreviated).year()) }
    }

    /// `14 Mar 2025 at 14:03`, for the confirmation: one phone can be backed up twice a day, and two phones can share a name.
    static func moment(_ file: FfiLargeFile) -> String? {
        file.lastBackup.map { Date(timeIntervalSince1970: TimeInterval($0)).formatted(date: .abbreviated, time: .shortened) }
    }

    /// A backup this recent says how long ago it was made; an older one its date.
    static let recentFor: TimeInterval = 30 * 86_400

    /// `Last backup 14 Mar 2025 · encrypted`, `Last backup 3 days ago · newest`. Without `now` always the date, which a kept list can show later.
    static func caption(_ file: FfiLargeFile, now: Date? = nil, newest: Bool = false) -> String {
        var when = date(file)
        if let now, let last = file.lastBackup.map({ Date(timeIntervalSince1970: TimeInterval($0)) }), last <= now, now.timeIntervalSince(last) < recentFor {
            when = LargeFilesDetails.age(of: last, now: now)
        }
        return [when.map { "Last backup \($0)" } ?? "Device backup", file.backupEncrypted == true ? "encrypted" : nil, newest ? "newest" : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// The newest of several backups; nil for one alone, or when two share the newest date.
    static func newest(in files: [FfiLargeFile]) -> String? {
        let dated = files.filter { $0.isDeviceBackup && $0.lastBackup != nil }.sorted { ($0.lastBackup ?? 0) > ($1.lastBackup ?? 0) }
        guard dated.count > 1, dated[0].lastBackup != dated[1].lastBackup else { return nil }
        return dated[0].id
    }

    static func whatItIs(_ file: FfiLargeFile) -> String {
        "A backup of \(file.title) that Finder keeps on this Mac\(file.backupEncrypted == true ? ", encrypted" : "")."
    }

    static func onlyCopy(_ file: FfiLargeFile) -> String {
        let name = device(file)
        return "It may be the only copy of this \(name)’s photos and messages. Check iCloud or the \(name) itself first."
    }

    /// `1 backup`, or `3 items` for backups and files together; `2 files` where no backup moved.
    static func count(_ summary: LargeFilesMoveSummary) -> String {
        count(summary.moved, of: summary.files)
    }

    /// `count` of `files`, in the word that fits what they are: backups, files, or items for both.
    static func count(_ count: Int, of files: [FfiLargeFile]) -> String {
        guard files.contains(where: \.isDeviceBackup) else { return LargeFilesCopy.files(count) }
        let word = files.allSatisfy(\.isDeviceBackup) ? "backup" : "item"
        return "\(count) \(word)\(count == 1 ? "" : "s")"
    }

    /// The confirmation when a backup is among `items`; nil without one. Every backup is listed by its device and date. Files picked
    /// with it are named under the backups' warning. `newest` is the ID of the newest backup in the list.
    static func confirmation(_ items: [FfiLargeFile], hidden: Set<String>, newest: String?) -> ConfirmationCopy? {
        let backups = items.filter(\.isDeviceBackup).sorted { $0.freesBytes > $1.freesBytes }
        guard let first = backups.first else { return nil }
        let rows = backups.map { file in
            let marks = [moment(file), file.backupEncrypted == true ? "encrypted" : nil, file.id == newest ? "newest" : nil,
                         hidden.contains(file.id) ? LargeFilesCopy.hiddenMark : nil]
            let caption = marks.compactMap { $0 }.joined(separator: " · ")
            return ConfirmationCopy.Row(id: file.id, title: file.title, caption: caption, trailing: LargeFilesFigure(files: [file]).text, symbol: symbol(file))
        }
        let others = items.filter { !$0.isDeviceBackup }
        let warning = backups.count == 1 ? onlyCopy(first)
            : "Each may be the only copy of its device’s photos and messages. Check iCloud or the devices themselves first."
        guard others.isEmpty else {
            let lead = backups.count == 1 ? "One of them is \(article(first)) backup. " : "\(backups.count) of them are device backups. "
            let only = others.filter { $0.groupKind == .onlyCopy }.count
            let also = [LargeFilesCopy.hiddenPicks(items, hidden: hidden).trimmingCharacters(in: .whitespaces),
                        only == 0 ? "" : "\(LargeFilesCopy.files(only)) may be your only copy too."].filter { !$0.isEmpty }.joined(separator: " ")
            return ConfirmationCopy(title: "Move \(count(items.count, of: items)) to the Trash?",
                                    message: lead + warning + "\n\n" + LargeFilesCopy.named(others, hidden: hidden) + (also.isEmpty ? "" : "\n\n" + also),
                                    confirmLabel: "Move to Trash", isDestructive: false, note: spaceNote, rows: rows)
        }
        let what = backups.count == 1 ? "this \(device(first)) backup" : "\(backups.count) iPhone and iPad backups"
        return ConfirmationCopy(title: "Move \(what) to the Trash?", message: warning, confirmLabel: "Move to Trash", isDestructive: false,
                                note: spaceNote, rows: rows)
    }

    /// How search shows a backup; nil for any other file.
    static func search(_ file: FfiLargeFile) -> SearchCommandSources.File.Backup? {
        file.isDeviceBackup ? .init(symbol: symbol(file), caption: caption(file), caution: onlyCopy(file)) : nil
    }

    private static func article(_ file: FfiLargeFile) -> String {
        let name = device(file)
        return name == "device" ? "a device" : "an \(name)"
    }
}
