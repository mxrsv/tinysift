import Foundation
import TinyEngine

/// The last finished disk measurement, kept across launches: one JSON beside the disk
/// samples in the app's Application Support folder, replaced atomically. It only shows the last result again; opening Storage still never
/// measures (D7). A missing, unreadable, corrupt or other-version file is no result, and the next finished measurement replaces it.
///
/// The file holds its own copy of the report's shape, not core's FFI encoding, so a core change cannot make an old file read as garbage:
/// a value it does not know (a group, a kind) makes the whole file unread.
struct DiskBreakdownStore: Equatable, Sendable {
    static let fileName = "disk-breakdown.json"
    /// Raised when the saved shape changes; a file of another version is not read.
    static let version = 1

    let file: URL

    /// Beside the disk samples, in the app's own folder; nil when that folder cannot be named.
    static func standard() -> DiskBreakdownStore? {
        DiskRecordStore.standard().map { DiskBreakdownStore(file: $0.file.deletingLastPathComponent().appendingPathComponent(fileName)) }
    }

    /// The saved measurement, or nil. A finish dated after `now` (a clock that was wrong when it was written) reads as `now`.
    func load(now: Date = Date()) -> DiskBreakdownState.Result? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let data = try? Data(contentsOf: file), let saved = try? decoder.decode(Saved.self, from: data),
              saved.version == Self.version, let report = saved.report() else { return nil }
        return DiskBreakdownState.Result(report: report, at: min(saved.at, now), measuredWithAccess: saved.measuredWithAccess)
    }

    /// Writes the whole result. The caller keeps the result in memory if the write fails.
    @discardableResult
    func save(_ result: DiskBreakdownState.Result) -> Bool {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(Saved(result)).write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}

/// The file's shape: the report's fields, its enums as names.
private struct Saved: Codable {
    struct Group: Codable {
        let group: String
        let bytes: UInt64
        let items: [Item]
        let smallerCount: UInt64
        let smallerBytes: UInt64
    }

    struct Item: Codable {
        let name: String
        let path: String?
        let bytes: UInt64
        let kind: String
    }

    struct Refused: Codable {
        let refusal: String
        let count: UInt64
        let paths: [String]
    }

    let version: Int
    let at: Date
    let measuredWithAccess: Bool
    let containerBytes: UInt64
    let availableBytes: UInt64
    let usedBytes: UInt64
    let measuredBytes: UInt64
    let notMeasuredBytes: UInt64
    let inexact: Bool
    let entriesWalked: UInt64
    let groups: [Group]
    let refused: [Refused]

    init(_ result: DiskBreakdownState.Result) {
        let report = result.report
        version = DiskBreakdownStore.version
        at = result.at
        measuredWithAccess = result.measuredWithAccess
        containerBytes = report.containerBytes
        availableBytes = report.availableBytes
        usedBytes = report.usedBytes
        measuredBytes = report.measuredBytes
        notMeasuredBytes = report.notMeasuredBytes
        inexact = report.inexact
        entriesWalked = report.entriesWalked
        groups = report.groups.map { group in
            Group(group: SavedNames.name(group.group), bytes: group.bytes,
                  items: group.items.map { Item(name: $0.name, path: $0.path, bytes: $0.bytes, kind: SavedNames.name($0.kind)) },
                  smallerCount: group.smallerCount, smallerBytes: group.smallerBytes)
        }
        refused = report.refused.map { Refused(refusal: SavedNames.name($0.refusal), count: $0.count, paths: $0.paths) }
    }

    /// The report again, or nil when any name is one this build does not know.
    func report() -> FfiDiskBreakdown? {
        var reports: [FfiDiskGroupReport] = []
        for saved in groups {
            guard let group = SavedNames.groups.first(where: { SavedNames.name($0) == saved.group }) else { return nil }
            var items: [FfiDiskItem] = []
            for item in saved.items {
                guard let kind = SavedNames.kinds.first(where: { SavedNames.name($0) == item.kind }) else { return nil }
                items.append(FfiDiskItem(name: item.name, path: item.path, bytes: item.bytes, kind: kind))
            }
            reports.append(FfiDiskGroupReport(group: group, bytes: saved.bytes, items: items, smallerCount: saved.smallerCount,
                                              smallerBytes: saved.smallerBytes))
        }
        var refusals: [FfiDiskRefusedPaths] = []
        for saved in refused {
            guard let refusal = SavedNames.refusals.first(where: { SavedNames.name($0) == saved.refusal }) else { return nil }
            refusals.append(FfiDiskRefusedPaths(refusal: refusal, count: saved.count, paths: saved.paths))
        }
        return FfiDiskBreakdown(containerBytes: containerBytes, availableBytes: availableBytes, usedBytes: usedBytes, measuredBytes: measuredBytes,
                                notMeasuredBytes: notMeasuredBytes, inexact: inexact, entriesWalked: entriesWalked, groups: reports,
                                refused: refusals)
    }
}

/// The names the file uses for core's enums. Writing switches over every case, so a new case in core stops the build here; reading looks
/// the name up in the lists, so a name missing from them leaves the file unread rather than misread.
private enum SavedNames {
    static let groups: [FfiDiskGroup] = [.applications, .documents, .developer, .iCloudDrive, .otherUsers, .macOs, .systemData]
    static let kinds: [FfiDiskItemKind] = [.folder, .file, .app, .container, .volume]
    static let refusals: [FfiDiskRefusal] = [.privacy, .otherAccount, .system]

    static func name(_ group: FfiDiskGroup) -> String {
        switch group {
        case .applications: "applications"
        case .documents: "documents"
        case .developer: "developer"
        case .iCloudDrive: "iCloudDrive"
        case .otherUsers: "otherUsers"
        case .macOs: "macOS"
        case .systemData: "systemData"
        }
    }

    static func name(_ kind: FfiDiskItemKind) -> String {
        switch kind {
        case .folder: "folder"
        case .file: "file"
        case .app: "app"
        case .container: "container"
        case .volume: "volume"
        }
    }

    static func name(_ refusal: FfiDiskRefusal) -> String {
        switch refusal {
        case .privacy: "privacy"
        case .otherAccount: "otherAccount"
        case .system: "system"
        }
    }
}
