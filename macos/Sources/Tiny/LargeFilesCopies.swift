import Foundation
import TinyEngine

// "Copies — the original stays" (GR1 group 1, CP1, RW1, LR1): one recording saved twice, or with `LargeFilesContentsSwitch` any file. Core
// compared every byte of both files; this words it. Every sentence is built here from
// core's structured fields (extensions, folders, milliseconds), so no number is formatted in core text and a missing fact leaves
// its sentence out.
//
// Public API
//   FfiLargeFile.isCopy / title / lengthText / frameSource   a Copies row's name, length and the video frame that stands for it
//   LargeFilesCopiesCopy                                      the row's reason, "What it is" and "If you remove it", the panel's two files
//   RecordingName.make(...)                                   "Livestream · 13 Jul, 11:57" from the folder and a date-time file name
//   LargeFilesPickConflict.first(in:)                         a copy picked with what must stay for it, named before core refuses them

extension FfiLargeFile {
    /// Group 1: core found the file that stays.
    var isCopy: Bool { groupKind == .copies && keeperPath != nil }
    /// Group 1, an archive whose every file core found unpacked beside it at the same sizes (LV-L6).
    var isUnpackedArchive: Bool { groupKind == .copies && extractedPath != nil }

    /// The row's name as people say it: a recording's date and time when the file name carries them, else core's name.
    var title: String {
        // A dump or an archive named after its date is no recording.
        guard isCopy, lensKind == .video || ComparedCopy(self) == nil, let keeperPath else { return name }
        return RecordingName.make(stem: name, folder: RecordingName.sharedFolder(path, keeperPath)) ?? name
    }

    /// "19:55", or "1:02:03" past an hour; nil for a file with no length.
    var lengthText: String? { durationMs.map(LargeFilesCopiesCopy.length) }

    /// What Quick Look can draw a frame of. An MKV is not on the list: macOS has no thumbnail for it, and its twin shows the same picture.
    private static let thumbnailExtensions: Set<String> = ["mp4", "mov", "m4v"]

    /// The video frame for the row and the panel: the app's own picture when core gave one, else Quick Look's frame of the file or of
    /// the file that stays (the same bytes), else the file's Finder icon.
    var frameSource: ItemIconSource {
        if let previewPath { return .thumbnail(previewPath) }
        for candidate in [path, keeperPath].compactMap({ $0 }) where Self.thumbnailExtensions.contains(URL(fileURLWithPath: candidate).pathExtension.lowercased()) {
            return .thumbnail(candidate)
        }
        return .file(path)
    }
}

enum LargeFilesCopiesCopy {
    /// "19:55" or "1:02:03" from milliseconds, rounded to the second.
    static func length(_ milliseconds: UInt64) -> String {
        let seconds = Int((Double(milliseconds) / 1000).rounded())
        let (hours, minutes, rest) = (seconds / 3600, seconds % 3600 / 60, seconds % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }

    /// ".mp4" for a path.
    static func kind(_ path: String) -> String {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        return ext.isEmpty ? "file" : ".\(ext)"
    }

    /// "the .mp4 in Raw": the file that stays, by kind and folder; "in this folder" when both sit together.
    static func keeperPhrase(_ file: FfiLargeFile) -> String? {
        guard let keeper = file.keeperPath else { return nil }
        let folder = URL(fileURLWithPath: keeper).deletingLastPathComponent()
        let same = folder == URL(fileURLWithPath: file.path).deletingLastPathComponent()
        return "the \(kind(keeper)) \(same ? "in this folder" : "in \(folder.lastPathComponent)")"
    }

    /// LR1: the row's line, from the checked facts: what this file is and which one stays, in one short clause (UI review
    /// 2026-12-07: "is the same length and stays" read as a riddle). Without the file that stays it says only what core's own reason says.
    static func reason(_ file: FfiLargeFile) -> String {
        if let compared = ComparedCopy(file) { return compared.reason }
        guard let phrase = keeperPhrase(file) else { return file.reason }
        return "Copy of \(phrase), which stays"
    }

    /// The facts both files share, then which one stays and why when it is not the `.mp4`.
    static func whatItIs(_ file: FfiLargeFile) -> String {
        guard let phrase = keeperPhrase(file) else { return file.reason }
        let compared = ComparedCopy(file)
        var facts = [compared?.same ?? "Saved twice: this file and \(phrase) hold the same recording"]
        var picture = [file.durationMs.map { "\(length($0)) long" }]
        if let width = file.width, let height = file.height { picture.append("\(width) × \(height)") }
        if let tracks = file.audioTracks { picture.append("\(tracks) audio \(tracks == 1 ? "track" : "tracks")") }
        let detail = picture.compactMap { $0 }
        if !detail.isEmpty { facts[0] += ": \(detail.joined(separator: ", "))" }
        facts[0] += "."
        if let compared { return "\(facts[0]) \(compared.why)" }
        let own = kind(file.path)
        switch file.keepRule {
        case "mov": facts.append("There is no .mp4 in the pair, so the .mov stays.")
        case "either": facts.append("Both are \(own) with the same contents, so either could stay.")
        default: break
        }
        return facts.joined(separator: " ")
    }

    /// "If you remove it": what stays, so the recording is not lost.
    static func ifRemoved(_ file: FfiLargeFile) -> String {
        guard let keeper = file.keeperPath else { return LargeFilesDetails.trashSentence }
        if let compared = ComparedCopy(file) { return compared.ifRemoved }
        let other = file.keepRule == "either" ? "other " : ""
        return "The \(other)\(kind(keeper)) stays, so the recording is not lost."
    }

    /// The panel's two lines: the file that goes and the file that stays, each with its length.
    static func goes(_ file: FfiLargeFile) -> String {
        [URL(fileURLWithPath: file.path).lastPathComponent, file.lengthText].compactMap { $0 }.joined(separator: " · ")
    }

    /// An unpacked archive's "Stays": the folder beside it and how many items it holds, as core counted them.
    static func unpacked(_ file: FfiLargeFile) -> String? {
        guard let folder = file.extractedPath else { return nil }
        let name = URL(fileURLWithPath: folder).lastPathComponent
        return [name, file.extractedEntries.map { "\($0.formatted()) \($0 == 1 ? "item" : "items")" }].compactMap { $0 }.joined(separator: " · ")
    }

    /// "What it is" for an unpacked archive: the checked fact, in words.
    static func archiveWhatItIs(_ file: FfiLargeFile) -> String {
        guard let folder = file.extractedPath else { return file.reason }
        return "An archive whose files all sit unpacked beside it in \(URL(fileURLWithPath: folder).lastPathComponent), at the same sizes."
    }

    /// "If you remove it": the unpacked copy stays.
    static func archiveIfRemoved(_ file: FfiLargeFile) -> String {
        guard let folder = file.extractedPath else { return LargeFilesDetails.trashSentence }
        return "\(URL(fileURLWithPath: folder).lastPathComponent) stays, with every file the archive holds. \(LargeFilesDetails.trashSentence)"
    }

    static func stays(_ file: FfiLargeFile) -> String? {
        guard let keeper = file.keeperPath else { return nil }
        // Two identical files often have one name: the folder tells them apart.
        if ComparedCopy(file) != nil { return (keeper as NSString).abbreviatingWithTildeInPath }
        return [URL(fileURLWithPath: keeper).lastPathComponent, file.keeperDurationMs.map(length)].compactMap { $0 }.joined(separator: " · ")
    }
}

/// A copy core found by reading both files (`keep_rule` is then a place, not a video kind), of any kind and under any name.
struct ComparedCopy: Equatable {
    /// "Same as Demo.mov in Movies, which stays".
    let reason: String
    /// "This file and Demo.mov in Movies hold the same contents", to which a video adds its length and picture.
    let same: String
    /// Why that one stays.
    let why: String
    let ifRemoved: String

    /// Nil for a row that is no copy, and for a pair core found by its name.
    init?(_ file: FfiLargeFile) {
        guard file.isCopy, let keeper = file.keeperPath, let rule = file.keepRule, !["mp4", "mov", "either"].contains(rule) else { return nil }
        let url = URL(fileURLWithPath: keeper)
        let folder = url.deletingLastPathComponent()
        let beside = folder == URL(fileURLWithPath: file.path).deletingLastPathComponent()
        let place = beside ? "in this folder" : folder.path == NSHomeDirectory() ? "in your home folder" : "in \(folder.lastPathComponent)"
        let named = "\(url.lastPathComponent) \(place)"
        reason = "Same as \(named), which stays"
        same = "This file and \(named) hold the same contents"
        why = Self.why(rule)
        ifRemoved = "\(named) stays, so nothing in this file is lost. \(LargeFilesDetails.trashSentence)"
    }

    /// Duplicates' rule in a sentence; a rule this build does not know is left unsaid.
    private static func why(_ rule: String) -> String {
        switch rule {
        case "kept_by_tool": "That one stays because it is in a hidden folder, where a tool may use it."
        case "installer": "That one is listed under Installers, so only one of the two can go."
        case "not_offered": "That one stays because this list does not offer it."
        case "not_in_downloads_or_backup": "That one stays because it is not in Downloads, Desktop or a backup folder."
        case "original_name": "That one stays because it has the original name."
        case "oldest_copy": "That one stays because it is the oldest."
        case "shortest_path": "That one stays because its path is the shortest."
        default: "That one stays."
        }
    }
}

/// "Livestream · 13 Jul, 11:57" for a file named after its date and time ("2026-07-13 11-57-38"); nil for any other stem, which then
/// keeps its own name. The leading word is the folder the recording set sits in, tidied ("01_Livestream" -> "Livestream"), or
/// "Recording" when that folder says nothing about the content.
enum RecordingName {
    /// Folders whose name says where a file is, not what it is.
    private static let generic: Set<String> = ["movies", "videos", "desktop", "documents", "downloads", "pictures", "public", "recordings"]

    private final class TemplateFormatterCache: @unchecked Sendable {
        private let lock = NSLock()
        private var formatters: [String: DateFormatter] = [:]

        func format(_ date: Date, template: String, locale: Locale, calendar: Calendar) -> String {
            lock.lock()
            defer { lock.unlock() }
            let key = "\(locale.identifier)|\(calendar.identifier)|\(calendar.timeZone.identifier)|\(template)"
            let formatter: DateFormatter
            if let cached = formatters[key] {
                formatter = cached
            } else {
                let created = DateFormatter()
                created.locale = locale
                created.calendar = calendar
                created.timeZone = calendar.timeZone
                created.setLocalizedDateFormatFromTemplate(template)
                formatters[key] = created
                formatter = created
            }
            return formatter.string(from: date)
        }
    }
    private static let formatters = TemplateFormatterCache()

    static func make(stem: String, folder: String?, locale: Locale = .current, calendar: Calendar = .current, home: String = NSHomeDirectory()) -> String? {
        guard let date = date(stem, calendar: calendar) else { return nil }
        // Two pieces joined by a comma: the locale's own date-and-time pattern would say "13 Jul at 11:57".
        let day = formatters.format(date, template: "dMMM", locale: locale, calendar: calendar)
        let time = formatters.format(date, template: "HHmm", locale: locale, calendar: calendar)
        return "\(word(folder, home: home)) · \(day), \(time)"
    }

    /// The folder holding both files: their own folder when they sit together, else the one above both (`Raw` and `Backup_MKV`).
    static func sharedFolder(_ path: String, _ other: String) -> String {
        let a = URL(fileURLWithPath: path).deletingLastPathComponent().pathComponents
        let b = URL(fileURLWithPath: other).deletingLastPathComponent().pathComponents
        let common = zip(a, b).prefix { $0 == $1 }.map(\.0)
        return NSString.path(withComponents: common)
    }

    /// "2026-07-13 11-57-38" (a space, `T` or `_` between date and time) read in the user's calendar; nil when it is not a real moment.
    static func date(_ stem: String, calendar: Calendar) -> Date? {
        guard let match = stem.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})[ T_](\d{2})-(\d{2})-(\d{2})/) else { return nil }
        let parts = [match.1, match.2, match.3, match.4, match.5, match.6].compactMap { Int($0) }
        guard parts.count == 6 else { return nil }
        let components = DateComponents(calendar: calendar, year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4], second: parts[5])
        guard let date = calendar.date(from: components) else { return nil }
        // 31 February rolls over into March: the stem was not a date.
        let back = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return back.year == parts[0] && back.month == parts[1] && back.day == parts[2] && back.hour == parts[3] ? date : nil
    }

    static func word(_ folder: String?, home: String) -> String {
        guard let folder, folder != home else { return "Recording" }
        let name = (folder as NSString).lastPathComponent
        let tidy = name.replacingOccurrences(of: #"^[\d\s_.-]+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        return tidy.isEmpty || generic.contains(tidy.lowercased()) ? "Recording" : tidy
    }
}

/// Two picks one move cannot take (CP1, LV-L6): a video copy with the original that stays, or an archive with a file of its unpacked
/// copy. Core's preview refuses the whole request for that (`large_files_preview`, the same `starts_with` test); the page checks first so
/// the refusal names the pair and says which pick to drop, instead of an unnamed error.
struct LargeFilesPickConflict: Equatable {
    /// The pick that goes only while `stays` stays.
    let copy: FfiLargeFile
    let stays: FfiLargeFile

    /// The first such pair among `files`, in their order; nil when the move can take them all.
    static func first(in files: [FfiLargeFile]) -> LargeFilesPickConflict? {
        for copy in files {
            for other in files where other.id != copy.id {
                if let keeper = copy.keeperPath, other.path == keeper { return LargeFilesPickConflict(copy: copy, stays: other) }
                if let folder = copy.extractedPath, other.path == folder || other.path.hasPrefix(folder + "/") {
                    return LargeFilesPickConflict(copy: copy, stays: other)
                }
            }
        }
        return nil
    }

    /// "Unpick “Projects-2025” or “talk”: an archive goes only while its unpacked copy stays."
    var text: String {
        let why = copy.isUnpackedArchive ? "an archive goes only while its unpacked copy stays" : "a copy goes only while its original stays"
        return "Unpick “\(copy.title)” or “\(stays.title)”: \(why)."
    }
}
