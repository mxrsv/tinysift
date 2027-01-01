#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The Large Files scenes' fixture installers, videos and old large files: real app icons from this Mac's Applications folder, invented
/// sizes and files that do not exist. The display engine answers every call from memory and moves nothing.
/// Plain gradient pictures standing in for an app's screenshots, written once into the temp folder.
enum DisplayPreviews {
    static func image(_ name: String, hue: Double) -> String? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-large-files-previews")
        let url = folder.appendingPathComponent("\(name).png")
        if FileManager.default.fileExists(atPath: url.path) { return url.path }
        let size = NSSize(width: 640, height: 360)
        let picture = NSImage(size: size, flipped: false) { rect in
            NSGradient(starting: NSColor(hue: hue, saturation: 0.55, brightness: 0.85, alpha: 1),
                       ending: NSColor(hue: hue + 0.08, saturation: 0.7, brightness: 0.35, alpha: 1))?.draw(in: rect, angle: 315)
            NSColor.white.withAlphaComponent(0.85).setFill()
            NSBezierPath(roundedRect: NSRect(x: 70, y: 60, width: 500, height: 240), xRadius: 10, yRadius: 10).fill()
            NSColor.black.withAlphaComponent(0.12).setFill()
            NSBezierPath(rect: NSRect(x: 70, y: 270, width: 500, height: 30)).fill()
            return true
        }
        guard let tiff = picture.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (try? png.write(to: url, options: .atomic)) == nil ? nil : url.path
    }
}

/// Holds a fixture's scans from the moment a scene says so: its first scan lists the files, the next one runs until it is stopped.
actor DisplayScanHold {
    private(set) var holds = false
    func hold() { holds = true }
}

/// Display-only Large Files answers: a scan finds the fixture files, a preview lists the asked ones, a move reports each as in the
/// Trash (nothing is touched) and Undo reports each as put back.
struct DisplayLargeFilesEngine: LargeFilesEngine {
    var empty = false
    var unreadable: [String] = []
    /// The scan reports 18,420 entries, then waits until it is stopped.
    var held = false
    /// The same wait for a scan after the first (`board-large-files-rescanning`).
    var rescans: DisplayScanHold?
    /// Look v2's worst case: huge figures, long names, one group far past its limit, a kind with no file.
    var worst = false
    /// UTM is open: group 5's panel says so (look v2, mock `elsewhere_run`).
    var ownerRunning = false
    /// The scan fails with core's I/O error (map cell Error), saying `failure`.
    var fails = false
    var failure = "The volume stopped answering while the scan read ~/Documents."
    /// Core refuses the scan: a write or another scan holds its gate (`FfiError.Busy`).
    var busy = false
    /// The scan lists only the three installers a move takes, so moving them leaves no list (the hub under the notice, LV-L8).
    var few = false
    /// The preview finds the list out of date (`FfiError.PreviewInvalid`): the page goes back to Idle under the notice.
    var stale = false
    /// UR-L1: a move that takes the first of its files, then waits for the token as core's does between files; the rest are not attempted.
    var stoppableMove = false
    /// The scan compared contents (`LargeFilesContentsSwitch`): copies of any kind, and files nothing matched.
    var compared = false
    /// With `held`: the walk is over and the scan reads files that share a size.
    var reads = false

    private static let home = NSHomeDirectory()
    /// (installer file, app, version in the name, MB, reason) — the apps are real, so their icons are the Mac's own.
    private static let rows: [(file: String, app: String, megabytes: UInt64, newer: Bool)] = [
        ("Cap-1.4.2-darwin-arm64.dmg", "Cap", 612, true), ("Discord.dmg", "Discord", 398, false),
        ("Ghostty-1.2.3.dmg", "Ghostty", 301, false), ("Telegram-12.1.dmg", "Telegram", 244, true),
        ("OBS-Studio-31.0.2-macOS-Apple.dmg", "OBS", 187, false), ("Raycast.dmg", "Raycast", 132, false)
    ]

    /// (file under the home, name, MB, days since it changed): videos for "May be your only copy", largest first.
    private static let videos: [(file: String, name: String, megabytes: UInt64, days: Int)] = [
        ("Documents/Creator/Day-43-live/stream.mp4", "Day 43 - Vibe Coding", 1_690, 31),
        ("Documents/Creator/Day-48-live/day48-source-1080p.mp4", "day48-source-1080p", 1_420, 14),
        ("Documents/Creator/Day-47-live/day47-source-1080p.mp4", "day47-source-1080p", 1_160, 19),
        ("Documents/Creator/Day-46-live/day46-source-1080p.mp4", "day46-source-1080p", 1_120, 23),
        ("Movies/Trip/clip-0412.mov", "clip-0412", 910, 66),
        ("Movies/Trip/clip-0415.mov", "clip-0415", 780, 66),
        ("Movies/Talks/keynote-rehearsal.mkv", "keynote-rehearsal", 640, 9)
    ]
    /// (file under the home, name, kind, MB, days, lens): other files of 500 MB or more.
    private static let others: [(file: String, name: String, kind: String, megabytes: UInt64, days: Int, lens: String)] = [
        ("Documents/Backups/photos-2023.zip", "photos-2023", "Archive", 3_800, 212, "archive"),
        ("Downloads/ubuntu-26.04-desktop-arm64.iso", "ubuntu-26.04-desktop-arm64", "Disk image", 2_400, 131, "installer"),
        ("Documents/Old/VirtualBox-disk.vmdk", "VirtualBox-disk", "Virtual disk", 1_150, 402, "virtual_machine")
    ]
    /// Under 500 MB (LV-L5): shown at the default 100 MB filter, hidden once the filter is raised.
    private static let small: [(file: String, name: String, megabytes: UInt64, days: Int)] = [
        ("Music/Podcast/episode-12-raw.wav", "episode-12-raw", 310, 44)
    ]

    static var files: [FfiLargeFile] {
        installers + groupFiles + elsewhere + copies + smallFiles
    }

    /// The same home once contents are compared: three copies, each with the file that stays, and the videos and old files nothing matched.
    static var comparedFiles: [FfiLargeFile] {
        let copies: [(file: String, stays: String, rule: String, megabytes: UInt64, milliseconds: UInt64?, lens: String)] = [
            ("Desktop/Demo final.mov", "Movies/Demo.mov", "not_in_downloads_or_backup", 4_100, 754_000, "video"),
            ("Downloads/photos-2022 (1).zip", "Documents/Backups/photos-2022.zip", "original_name", 2_200, nil, "archive"),
            ("Movies/Talks/keynote copy.mov", "Movies/Talks/keynote.mov", "original_name", 1_300, 2_412_000, "video")
        ]
        let rows = copies.enumerated().map { index, row in
            FfiLargeFile(id: "c-\(index)", path: "\(home)/\(row.file)", name: ((row.file as NSString).lastPathComponent as NSString).deletingPathExtension,
                         group: "copies", reason: "Same content as \((row.stays as NSString).lastPathComponent)", freesBytes: row.megabytes * 1_000_000,
                         freesIsExact: true, matchedAppPath: nil,
                         previewPath: row.milliseconds == nil ? nil : DisplayPreviews.image("compared\(index)", hue: 0.55 + Double(index) * 0.06),
                         keeperPath: "\(home)/\(row.stays)", keeperBytes: row.megabytes * 1_000_000, keepRule: row.rule,
                         durationMs: row.milliseconds, keeperDurationMs: row.milliseconds, lens: row.lens)
        }
        let alone = (groupFiles + smallFiles).map { file in
            var file = file
            file.group = "no_copy_found"
            return file
        }
        return rows + installers + alone.sorted { $0.freesBytes > $1.freesBytes } + elsewhere
    }

    private static var smallFiles: [FfiLargeFile] {
        let first = installers.count + videos.count + others.count + elsewhere.count + recordingCopies.count
        return small.enumerated().map { index, row in
            FfiLargeFile(id: "l1-\(first + index)", path: "\(home)/\(row.file)", name: row.name, group: "only_copy",
                         reason: "Audio · changed \(row.days) days ago", freesBytes: row.megabytes * 1_000_000, freesIsExact: true,
                         matchedAppPath: nil, lens: "audio")
        }
    }

    /// Group 1 (CP1): livestreams saved twice, the `.mov` in Backup goes and the `.mp4` in Raw, the same bytes, stays. (date-time stem, MB, length in ms)
    private static let recordingCopies: [(stem: String, megabytes: UInt64, milliseconds: UInt64)] = [
        ("2026-07-14 12-47-59", 767, 995_333), ("2026-07-13 11-57-38", 921, 1_195_300), ("2026-07-13 00-49-36", 720, 935_200),
        ("2026-07-13 01-05-32", 695, 902_200), ("2026-07-16 15-05-58", 563, 730_733), ("2026-07-13 11-49-36", 325, 422_733),
        ("2026-07-16 15-48-28", 252, 327_500)
    ]

    private static var copies: [FfiLargeFile] {
        let first = installers.count + videos.count + others.count + elsewhere.count
        let set = "\(home)/Documents/Creator/01_Livestream"
        return recordingCopies.enumerated().map { index, row in
            FfiLargeFile(id: "l1-\(first + index)", path: "\(set)/Backup/\(row.stem).mov", name: row.stem, group: "copies",
                         reason: "Same content as \(row.stem).mp4", freesBytes: row.megabytes * 1_000_000, freesIsExact: true,
                         matchedAppPath: nil, previewPath: DisplayPreviews.image("copy\(index)", hue: 0.55 + Double(index) * 0.06),
                         keeperPath: "\(set)/Raw/\(row.stem).mp4", keeperBytes: row.megabytes * 1_000_000, keepRule: "mp4",
                         durationMs: row.milliseconds, keeperDurationMs: row.milliseconds, width: 1920, height: 1080,
                         audioTracks: 1, lens: "video")
        }
    }

    /// Group 5 (OW1, FN1): a UTM virtual machine, Cap recordings, and the Windows installer that frees nothing because UTM's copy is a
    /// clone of it. The pictures are drawn here, so the render never reads anyone's own screenshots.
    private static let recordings: [(stamp: String, megabytes: UInt64)] = [
        ("30 Oct, 5:10 PM", 2_200), ("30 Oct, 3:50 PM", 1_600), ("30 Oct, 4:58 PM", 1_200), ("30 Oct, 4:12 PM", 1_200),
        ("29 Oct, 2:50 PM", 980), ("29 Oct, 1:34 PM", 760), ("29 Oct, 1:03 PM", 540)
    ]

    private static var elsewhere: [FfiLargeFile] {
        let first = installers.count + videos.count + others.count
        let utm = "/Applications/UTM.app", cap = "/Applications/Cap.app"
        let changed = Int64(Date().addingTimeInterval(-86_400 * 7).timeIntervalSince1970)
        let vmPath = "\(home)/Library/Containers/com.utmapp.UTM/Data/Documents/Windows.utm"
        let vm = FfiLargeFile(id: "l1-\(first)", path: vmPath, name: "Windows · UTM virtual machine", group: "elsewhere",
                              reason: "Remove it in UTM, not here · it sits in UTM's library", freesBytes: 32_000_000_000, freesIsExact: true,
                              matchedAppPath: utm, kind: "Virtual machine", appName: "UTM", appBundleId: "com.utmapp.UTM", appRunning: false,
                              previewPath: DisplayPreviews.image("vm", hue: 0.58), sharedBytes: nil, sharedWith: nil, lastChanged: changed,
                              lens: "virtual_machine")
        let iso = FfiLargeFile(id: "l1-\(first + 1)", path: "\(home)/Downloads/Windows11_Client_arm64_en-us_26300_9457.iso",
                               name: "Windows11_Client_arm64_en-us_26300_9457", group: "elsewhere",
                               reason: "Frees nothing: UTM's Windows VM holds the same data", freesBytes: 0, freesIsExact: true,
                               matchedAppPath: utm, kind: "Installer", appName: "UTM", appBundleId: "com.utmapp.UTM", appRunning: false,
                               previewPath: nil, sharedBytes: 8_530_000_000, sharedWith: "UTM's Windows VM", lastChanged: changed,
                               lens: "installer")
        let caps = recordings.enumerated().map { index, row in
            FfiLargeFile(id: "l1-\(first + 2 + index)",
                         path: "\(home)/Library/Application Support/so.cap.desktop/recordings/DELL U2723QE (Display) 2026-10-\(30 - index) 05.10 PM.cap",
                         name: "Cap recording · \(row.stamp)", group: "elsewhere",
                         reason: "Remove it in Cap, not here · it sits in Cap's library", freesBytes: row.megabytes * 1_000_000, freesIsExact: true,
                         matchedAppPath: cap, kind: "Screen recording", appName: "Cap", appBundleId: "so.cap.desktop", appRunning: false,
                         previewPath: DisplayPreviews.image("cap\(index)", hue: 0.08 + Double(index) * 0.07), sharedBytes: nil, sharedWith: nil,
                         lastChanged: changed - 86_400 * Int64(index), lens: "video")
        }
        return [vm, iso] + caps
    }

    private static var groupFiles: [FfiLargeFile] {
        let first = installers.count
        let only = videos.enumerated().map { index, row in
            FfiLargeFile(id: "l1-\(first + index)", path: "\(home)/\(row.file)", name: row.name, group: "only_copy",
                         reason: "Video · changed \(row.days) days ago", freesBytes: row.megabytes * 1_000_000, freesIsExact: true,
                         matchedAppPath: nil, lens: "video")
        }
        let other = others.enumerated().map { index, row in
            FfiLargeFile(id: "l1-\(first + videos.count + index)", path: "\(home)/\(row.file)", name: row.name, group: "other_large",
                         reason: "\(row.kind) · not changed for \(row.days) days", freesBytes: row.megabytes * 1_000_000,
                         freesIsExact: true, matchedAppPath: nil, lens: row.lens, downloadedFrom: row.lens == "installer" ? "ubuntu.com" : nil)
        }
        return only + other
    }

    private static var installers: [FfiLargeFile] {
        rows.enumerated().map { index, row in
            let app = "/Applications/\(row.app).app"
            let name = row.app == "OBS" ? "OBS installer" : "\(row.app) installer"
            return FfiLargeFile(id: "l1-\(index)", path: "\(home)/Downloads/\(row.file)", name: name, group: "installers",
                                reason: row.newer ? "A newer \(row.app) is installed in Applications" : "\(row.app) is installed in Applications",
                                freesBytes: row.megabytes * 1_000_000, freesIsExact: true, matchedAppPath: app, lens: "installer")
        }
    }

    func largeFilesScan(root: String?, groups34MinBytes: UInt64, mediaLibraries: Bool, compareContents: Bool, token: CancellationToken, progress: any ProgressListener) async throws
        -> FfiLargeFilesScan {
        let waits = await rescans?.holds ?? false
        if held || waits {
            for completed: UInt64 in [0, 18_420] {
                progress.onProgress(progress: FfiProgress(operation: "scan", completed: completed, total: nil, message: "", foundBytes: nil,
                                                          category: nil, currentCategory: nil))
            }
            if reads {
                progress.onProgress(progress: FfiProgress(operation: "read", completed: 3_400_000_000, total: 12_600_000_000, message: "", foundBytes: nil,
                                                          category: nil, currentCategory: nil))
            }
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(20)) }
            throw FfiError.Cancelled
        }
        if busy { throw FfiError.Busy }
        if fails { throw FfiError.Io(detail: failure) }
        let listed = empty ? [] : worst ? Self.worstFiles : few ? Array(Self.files.prefix(3)) : compared ? Self.comparedFiles : Self.files
        let running = listed.map { file in
            var file = file
            if ownerRunning, file.appName == "UTM" { file.appRunning = true }
            return file
        }
        return FfiLargeFilesScan(scanId: "l1", files: running, unreadableFolders: unreadable)
    }

    /// Worst case: names that must truncate, figures in terabytes, Copies with 40 rows behind `Show N more`, a group 5 row whose owner is
    /// unknown, and no audio at all.
    static var worstFiles: [FfiLargeFile] {
        let long = "A very long recording name exported from a camera that keeps going well past any column width it could be given"
        let copies: [FfiLargeFile] = (0..<45).map { (index: Int) -> FfiLargeFile in
            let bytes: UInt64 = 987_654_321_098_765 - UInt64(index) * 1_000_000_000
            let name = "\(long) \(index)"
            return FfiLargeFile(id: "w-c\(index)", path: "\(home)/Movies/Exports/\(name).mov", name: name, group: "copies",
                                reason: "Same content as the .mp4 in a folder whose name is also far too long to fit beside it; the .mp4 stays",
                                freesBytes: bytes, freesIsExact: index % 2 == 0, matchedAppPath: nil, lens: "video")
        }
        let archive = FfiLargeFile(id: "w-a", path: "\(home)/Downloads/\(long).zip", name: long, group: "copies",
                                   reason: "Its contents sit unpacked beside it in \(long)", freesBytes: 123_456_789_012, freesIsExact: true,
                                   matchedAppPath: nil, lens: "archive", extractedPath: "\(home)/Downloads/\(long)", extractedEntries: 123_456)
        let other = FfiLargeFile(id: "w-o", path: "\(home)/Documents/\(long).bin", name: long, group: "other_large",
                                 reason: "File from a-very-long-host-name.example.com · not changed for 4,321 days", freesBytes: 1_000_000_000,
                                 freesIsExact: false, matchedAppPath: nil, lens: "other", downloadedFrom: "a-very-long-host-name.example.com")
        let machine = FfiLargeFile(id: "w-e", path: "\(home)/Parallels/\(long).pvm", name: long, group: "elsewhere",
                                   reason: "Remove it in an app TinySift could not find, not here · it sits in a folder only that app reads",
                                   freesBytes: 999_000_000_000_000, freesIsExact: true, matchedAppPath: nil, kind: "Virtual machine",
                                   appName: nil, appBundleId: nil, appRunning: false, previewPath: nil, sharedBytes: nil, sharedWith: nil,
                                   lastChanged: nil, lens: "virtual_machine")
        return copies + [archive, other, machine]
    }

    func largeFilesPreview(_ fileIds: [String]) async throws -> FfiLargeFilesPreview {
        if stale { throw FfiError.PreviewInvalid(detail: "the list changed") }
        let items = (worst ? Self.worstFiles : Self.files).filter { fileIds.contains($0.id) && !$0.isElsewhere }
        return FfiLargeFilesPreview(previewId: "lp1", items: items, heldIds: [], freesBytes: items.reduce(0) { $0 + $1.freesBytes },
                                    freesIsExact: true, expiresInSeconds: 900)
    }

    func largeFilesMove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiLargeFilesMoveReport {
        let items = Self.files.prefix(3)
        if stoppableMove {
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(20)) }
            let first = items.first!
            let done = FfiLargeFileMoveResult(fileId: first.id, path: first.path, outcome: .movedToTrash, cause: nil, rawError: nil,
                                              bytesMoved: first.freesBytes, bytesMovedIsUpperBound: false,
                                              trashedPath: "\(Self.home)/.Trash/\((first.path as NSString).lastPathComponent)")
            let rest = items.dropFirst().map {
                FfiLargeFileMoveResult(fileId: $0.id, path: $0.path, outcome: .notAttempted, cause: nil, rawError: nil, bytesMoved: 0,
                                       bytesMovedIsUpperBound: false, trashedPath: nil)
            }
            return FfiLargeFilesMoveReport(moveId: "lm1", results: [done] + rest, bytesMovedToTrash: first.freesBytes, bytesMovedIsUpperBound: false,
                                           movedCount: 1, failedCount: 0, skippedCount: 0, notAttemptedCount: UInt64(rest.count), stopped: .cancelled)
        }
        let results = items.map {
            FfiLargeFileMoveResult(fileId: $0.id, path: $0.path, outcome: .movedToTrash, cause: nil, rawError: nil, bytesMoved: $0.freesBytes,
                                   bytesMovedIsUpperBound: false, trashedPath: "\(Self.home)/.Trash/\(($0.path as NSString).lastPathComponent)")
        }
        return FfiLargeFilesMoveReport(moveId: "lm1", results: results, bytesMovedToTrash: results.reduce(0) { $0 + $1.bytesMoved },
                                       bytesMovedIsUpperBound: false, movedCount: UInt64(results.count), failedCount: 0, skippedCount: 0,
                                       notAttemptedCount: 0, stopped: nil)
    }

    func largeFilesUndo(_ moveId: String) async throws -> FfiLargeFilesUndoReport {
        let results = Self.files.prefix(3).map { FfiLargeFileUndoResult(fileId: $0.id, path: $0.path, outcome: .restored) }
        return FfiLargeFilesUndoReport(results: results, restoredCount: UInt64(results.count))
    }
}
#endif
