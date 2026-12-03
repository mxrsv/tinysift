#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The Storage scenes' fixed folder tree (the approved mock's), rooted at the real home folder so Reveal in Finder resolves. Nothing
/// reads the disk: the display engine answers every scan from memory.
/// Display-only storage answers: the mock's tree under the real home path, flagged the way core flags it
/// (unreadable and too-deep marks reach every ancestor; a folder that fails to open counts zero bytes).
struct DisplayStorageEngine: StorageEngine {
    static let home = NSHomeDirectory()
    var partial = false
    /// Look v2 region storage: the worst-case tree (a folder name that runs past every column, 1,011 GB in one folder, 12,847 smaller items).
    var worst = false
    var scan: Script?
    /// Folders outside the home that answer with a folder of the tree, by its path (folder-scope's `folder-storage-outside`): a scan of
    /// the key lists the value's entries under the key's own path.
    var mounts: [String: String] = [:]
    var capacity: FfiDiskCapacity? = FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/System/Volumes/Data",
                                                     totalBytes: 494_000_000_000, availableBytes: 56_000_000_000)

    init(partial: Bool = false, scan: Script? = nil) {
        self.partial = partial
        self.scan = scan
    }

    init(capacity: FfiDiskCapacity?) { self.capacity = capacity }

    /// A held scan, sent the way core sends it (`space_lens.rs`): one status event with the entry count (files
    /// included), then one event per finished top-level entry with its full path, in finish order; then it waits for a
    /// cancel or ends with `error`.
    struct Script {
        var total: UInt64
        /// Names of the finished entries, in finish order.
        var finished: [String]
        var error: FfiError?

        /// The one folder this script holds; nil holds every scan.
        var only: String?

        init(total: UInt64, finished: [String], error: FfiError? = nil, only: String? = nil) {
            self.total = total; self.finished = finished; self.error = error; self.only = only
        }
    }

    func diskCapacity() async -> FfiDiskCapacity? { capacity }

    func storageScan(_ root: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiStorageReport {
        if let scan, scan.only == nil || scan.only == root {
            if scan.total > 0 {
                progress.onProgress(progress: FfiProgress(operation: "space-lens", completed: 0, total: scan.total, message: "Reading directory sizes"))
            }
            for (index, name) in scan.finished.enumerated() {
                progress.onProgress(progress: FfiProgress(operation: "space-lens", completed: UInt64(index + 1), total: scan.total,
                                                          message: "\(root)/\(name)"))
            }
            // Progress reaches the main actor through separate tasks; let them land before the scan ends.
            try await Task.sleep(for: .milliseconds(150))
            if let error = scan.error { throw error }
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(50)) }
            throw FfiError.Cancelled
        }
        let mount = mounts.first { StorageState.contains($0.key, root) }
        let lookup = mount.map { $0.value + root.dropFirst($0.key.count) } ?? root
        guard let entry = Self.entry(at: lookup, in: worst ? Self.worstTree : Self.tree) else { throw FfiError.Io(detail: "the display tree has no \(root)") }
        var skipped: [String] = [], deep: UInt64 = 0
        let node = build(entry, path: root, depth: 0, skipped: &skipped, deep: &deep)
        return FfiStorageReport(root: node, filesScanned: node.bytes / 2_100_000, skippedPaths: skipped,
                                skippedCount: UInt64(skipped.count), depthLimitedCount: deep, otherVolumeCount: 0,
                                incomplete: node.unreadable || node.depthLimited)
    }

    /// Core keeps the scanned folder's children and theirs; anything deeper is folded into the omitted summary.
    private func build(_ entry: Entry, path: String, depth: Int, skipped: inout [String], deep: inout UInt64) -> FfiSpaceNode {
        let opaque = partial && entry.unreadable && entry.children.isEmpty
        let limited = partial && entry.depthLimited
        if opaque { skipped.append(path) }
        if limited { deep += 1 }
        var children = entry.children.map { build($0, path: "\(path)/\($0.name)", depth: depth + 1, skipped: &skipped, deep: &deep) }
        var omittedCount = entry.omittedCount, omittedBytes = entry.omittedBytes
        let bytes = entry.children.isEmpty ? (opaque ? 0 : entry.bytes) : children.reduce(omittedBytes) { $0 + $1.bytes }
        let unreadable = opaque || children.contains(where: \.unreadable)
        let depthLimited = limited || children.contains(where: \.depthLimited)
        if depth >= 2 {
            omittedCount += UInt64(children.count)
            omittedBytes += children.reduce(0) { $0 + $1.bytes }
            children = []
        }
        return FfiSpaceNode(name: entry.name, path: path, bytes: bytes, allocatedBytes: bytes / 100 * 97,
                            ageSeconds: entry.ageDays * 86_400, isDirectory: entry.isDirectory, children: children,
                            omittedCount: omittedCount, omittedBytes: omittedBytes, unreadable: unreadable, depthLimited: depthLimited)
    }

    private static func entry(at path: String, in tree: Entry) -> Entry? {
        guard StorageState.contains(home, path) else { return nil }
        return path.dropFirst(home.count).split(separator: "/").reduce(Optional(tree)) { entry, name in
            entry?.children.first { $0.name == name }
        }
    }

    struct Entry {
        let name: String
        var bytes: UInt64 = 0
        var isDirectory = true
        var children: [Entry] = []
        var omittedCount: UInt64 = 0
        var omittedBytes: UInt64 = 0
        /// The folder itself cannot be opened (partial scene only).
        var unreadable = false
        /// The folder holds something nested too deep (partial scene only).
        var depthLimited = false
        var ageDays: UInt64 = 3
    }

    private static func d(_ name: String, _ gb: Double, _ children: [Entry] = [], omitted: (UInt64, Double) = (0, 0),
                          unreadable: Bool = false, depthLimited: Bool = false, ageDays: UInt64 = 3) -> Entry {
        Entry(name: name, bytes: UInt64(gb * 1e9), children: children, omittedCount: omitted.0, omittedBytes: UInt64(omitted.1 * 1e9),
              unreadable: unreadable, depthLimited: depthLimited, ageDays: ageDays)
    }

    private static func f(_ name: String, _ gb: Double) -> Entry {
        Entry(name: name, bytes: UInt64(gb * 1e9), isDirectory: false, ageDays: 17)
    }

    /// Home's top-level entries as core finishes them: small ones first, Library last. The first nine are the tree's
    /// folders; the rest stand for the 23 entries the tree folds away.
    static let homeFinishOrder = ["Desktop", ".zshrc", ".cache", "Music", ".gitconfig", "Public", ".npm", "Documents", ".ssh",
                                  "Applications", ".config", "Pictures", "Movies", ".cargo", ".docker", "go", "scratch", ".bun",
                                  ".codex", ".cursor", ".claude", "Postman", "CascadeProjects", ".vscode", ".local", ".rustup",
                                  "conductor", ".Trash", "Downloads", ".zsh_history", "Developer", "Library"]

    /// Look v2 region storage, the mock's worst case (`X_WORST`): one folder of 1,011.4 GB under a name that fills a sentence, with parts
    /// whose names do too, over the usual folders and 12,847 smaller items.
    static let worstTree = d("Home", 0, [
        d("A folder named by someone who had a lot of time and a lot to say about its contents", 0, [
            d("a-recording-whose-title-was-never-shortened-by-anyone-at-all-2026-07-14 12-47-31", 612.4),
            d("Notes and drafts and more notes and a few more drafts of the same notes", 240.1),
            d("Archive of everything before the move to the new studio in the old town", 120.8),
        ], omitted: (310, 38.1)),
        d("Library", 84.23), d("Developer", 41.3), d("Downloads", 23.4), d("Movies", 18.1), d("Pictures", 12.6), d("Documents", 7.4),
        d("Music", 3.1), d(".cache", 2.4), d("Desktop", 1.2),
    ], omitted: (12_847, 0.48))

    /// The approved mock's sample tree.
    static let tree = d("Home", 0, [
        d("Library", 0, [
            d("Application Support", 0, [d("Code", 6.1), d("Google", 5.4), d("Discord", 0.82), d("Spotify", 3.9), d("Cursor", 4.4),
                                         d("Telegram Desktop", 2.6), d("obs-studio", 1.1)], omitted: (214, 7.1), ageDays: 64),
            d("Containers", 0, [d("com.docker.docker", 12.4), d("com.apple.mail", 2.2, unreadable: true),
                                d("com.apple.Safari", 1.4, unreadable: true)], omitted: (96, 2.7)),
            d("Caches", 0, [d("com.spotify.client", 3.2), d("Google", 2.8), d("pip", 1.9), d("Homebrew", 1.6),
                            d("com.hnc.Discord", 1.2)], omitted: (340, 2.2), ageDays: 0),
            d("Developer", 0, [d("Xcode", 6.4), d("CoreSimulator", 3.2, depthLimited: true)]),
            d("Group Containers", 4.1), d("Mail", 1.2, unreadable: true), d("Messages", 0.9, unreadable: true),
            d("Logs", 1.4), d("Saved Application State", 0.31),
        ], omitted: (61, 3.7)),
        d("Developer", 0, [
            d("tinysift-core", 0, [d("target", 9.1), d("crates", 0.4), d(".git", 0.3)]),
            d("tinysift", 7.1), d("landing-site", 4.4), d("playground", 6.2), d("android-sdk", 11.9, depthLimited: true), d("go", 1.9),
        ], omitted: (48, 0)),
        d("Downloads", 0, [f("Xcode_26.dmg", 11.2), f("ubuntu-26.04.iso", 6.1), d("Old installers", 3.8),
                           f("Screen Recording 2026-10-02.mov", 1.6)], omitted: (187, 0.7)),
        d("Movies", 18.1), d("Pictures", 12.6), d("Documents", 7.4), d(".cache", 2.4), d("Music", 3.1), d("Desktop", 1.2),
    ], omitted: (23, 0.48))
}
#endif
