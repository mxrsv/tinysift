import Foundation

/// One item a run was about to take, as its confirmed plan listed it.
struct PlannedRemoval: Codable, Equatable, Sendable {
    let path: String
    /// What the preview counted; nil where the page has no figure per item.
    var bytes: UInt64?
    /// Planned as a move to the Trash; false for one deleted for good or by its own tool.
    var toTrash = true
    /// What to call it when its path is a placeholder or says too little ("Trash"); nil shows the path's own name.
    var name: String?
    /// False for one its own tool or Finder clears: the folder may stay when it worked, so finding it there says nothing.
    var pathTells = true
}

/// One file per running action, written atomically and fsync'd before the action
/// starts, so it survives an abort. A file left at launch means Tiny stopped
/// mid-action and that action's outcome is unknown. A run over files also leaves the
/// list of what it was about to take beside its marker.
///
/// A full APFS volume refuses even a 100-byte file and a move to the Trash, while it still lets files be deleted (measured on
/// macOS 27.4, 2026-12-29). So the app keeps `reserveBytes` aside (`keepReserve`) and gives them back when an action starts on
/// a volume that is full or nearly so.
struct InFlightMarker: Sendable {
    struct Entry: Equatable {
        let id: UUID
        let summary: String
        /// What the action was about to take; empty when it names no files, or when the list could not be saved.
        var items: [PlannedRemoval] = []
    }

    private static let suffix = ".marker"
    private static let itemsSuffix = ".items"
    private static let reserveName = ".reserve"
    /// 1 MB was the least that let the marker and a 40 KB list through; the rest leaves room for moves to the Trash.
    static let reserveBytes = 8 << 20
    /// Below this much free space the reserve is given back before the action, not only once a write failed: the marker may still
    /// fit where the action's own moves would not.
    static let lowSpaceBytes: Int64 = 64 << 20

    let directory: URL
    /// Free bytes on the marker's volume; nil when unreadable. Checks pass their own.
    var freeBytes: @Sendable (URL) -> Int64? = InFlightMarker.volumeFree
    /// Puts bytes on the disk at a new path; checks replace it to fail as a full disk does.
    var write: @Sendable (Data, URL) throws -> Void = InFlightMarker.writeSynced

    static var defaultDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent(Bundle.main.bundleIdentifier ?? "Tiny", isDirectory: true)
            .appendingPathComponent("in-flight", isDirectory: true)
    }

    var pending: [Entry] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.sorted().compactMap { name in
            guard name.hasSuffix(Self.suffix), let id = UUID(uuidString: String(name.dropLast(Self.suffix.count))) else { return nil }
            let data = FileManager.default.contents(atPath: file(id).path)
            let items = FileManager.default.contents(atPath: itemsFile(id).path).flatMap { try? JSONDecoder().decode([PlannedRemoval].self, from: $0) }
            return Entry(id: id, summary: data.flatMap { String(data: $0, encoding: .utf8) } ?? "an earlier action", items: items ?? [])
        }
    }

    /// Throws when the marker cannot be made durable; the caller must not act then. The list of items is best effort: without it the
    /// next launch still says that the action was cut short, only not what it covered.
    func begin(_ id: UUID, summary: String, items: [PlannedRemoval] = []) throws {
        // Only a run over files needs the room: a Quit would spend a reserve that the full disk then does not let back.
        if !items.isEmpty, let free = freeBytes(directory), free < Self.lowSpaceBytes { giveBackReserve() }
        // The caller does not act after a throw, so nothing written here may outlive it: a marker left
        // behind would report an unknown outcome at the next launch for an action that never ran.
        var written = false
        defer { if !written { clear(id) } }
        try withRoom {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try save(Data(summary.utf8), at: file(id))
        }
        if !items.isEmpty, let list = try? JSONEncoder().encode(items) { try? withRoom { try save(list, at: itemsFile(id)) } }
        written = true
    }

    /// Removes only this action's files, never another operation's.
    func clear(_ id: UUID) {
        // A marker that cannot be removed only causes a cautious notice at next launch.
        try? FileManager.default.removeItem(at: itemsFile(id))
        try? FileManager.default.removeItem(at: file(id))
    }

    // MARK: The reserve

    /// Sets the reserve aside if it is not there, once the volume has room to spare. Best effort: with no reserve a full disk is
    /// refused with its reason, as `ActionCopy.markerFailed` says.
    func keepReserve() {
        // One at a time: launch and a quick action's end may both ask. An action never waits for this lock.
        Self.reserving.lock()
        defer { Self.reserving.unlock() }
        let kept = (try? FileManager.default.attributesOfItem(atPath: reserve.path)[.size] as? NSNumber)?.intValue
        guard kept != Self.reserveBytes else { return }
        giveBackReserve()
        guard (try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)) != nil,
              let free = freeBytes(directory), free >= Self.lowSpaceBytes + Int64(Self.reserveBytes) else { return }
        // Random, so no file system stores it in less room than it has to give back.
        var bytes = [UInt64](repeating: 0, count: Self.reserveBytes / MemoryLayout<UInt64>.size)
        for index in bytes.indices { bytes[index] = .random(in: .min ... .max) }
        try? save(bytes.withUnsafeBytes { Data($0) }, at: reserve)
    }

    private static let reserving = NSLock()

    /// Frees the reserve, and what a write of it left unfinished; whether there was either. A write still going then fails its rename.
    @discardableResult private func giveBackReserve() -> Bool {
        [reserve, temporary(for: reserve)].reduce(false) { freed, url in (try? FileManager.default.removeItem(at: url)) != nil || freed }
    }

    /// Runs `body`, and once more with the reserve given back when the disk was full.
    private func withRoom(_ body: () throws -> Void) throws {
        do { try body() } catch {
            guard Self.isDiskFull(error), giveBackReserve() else { throw error }
            try body()
        }
    }

    /// Whether `error`, or the error under it, says that the volume has no room left.
    static func isDiskFull(_ error: any Error) -> Bool {
        let error = error as NSError
        if error.domain == NSPOSIXErrorDomain { return error.code == Int(ENOSPC) || error.code == Int(EDQUOT) }
        if error.domain == NSCocoaErrorDomain, error.code == CocoaError.Code.fileWriteOutOfSpace.rawValue { return true }
        return (error.userInfo[NSUnderlyingErrorKey] as? NSError).map(isDiskFull) ?? false
    }

    // MARK: Files

    private func file(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + Self.suffix) }
    private func itemsFile(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + Self.itemsSuffix) }
    private var reserve: URL { directory.appendingPathComponent(Self.reserveName) }
    private func temporary(for url: URL) -> URL { directory.appendingPathComponent(".\(url.lastPathComponent).tmp") }

    /// `data` at `url`, whole and durable or not there: written beside it, synced, renamed, and the folder synced.
    private func save(_ data: Data, at url: URL) throws {
        let temporary = temporary(for: url)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try write(data, temporary)
        guard rename(temporary.path, url.path) == 0 else { throw Self.posixError() }
        let descriptor = open(directory.path, O_RDONLY)
        guard descriptor >= 0 else { throw Self.posixError() }
        defer { close(descriptor) }
        guard fsync(descriptor) == 0 else { throw Self.posixError() }
    }

    @Sendable static func writeSynced(_ data: Data, to url: URL) throws {
        // `FileManager.createFile` says only that it failed; `open` says why.
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else { throw posixError() }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try handle.write(contentsOf: data)
        try handle.synchronize()
        try handle.close()
    }

    @Sendable static func volumeFree(at directory: URL) -> Int64? {
        // The folder may not be there yet; the one that will hold it is on the same volume.
        var url = directory
        while !FileManager.default.fileExists(atPath: url.path), url.path != "/" { url.deleteLastPathComponent() }
        return (try? FileManager.default.attributesOfFileSystem(forPath: url.path)[.systemFreeSize] as? NSNumber)?.int64Value
    }

    private static func posixError() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}
