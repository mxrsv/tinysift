import AppKit
import Observation

/// Swift's own read of the installed app bundles, for the Apps loading arc (waiting-states spec, W5). Core's listing
/// returns every app at once with no progress, so this reads the folder core reads, with core's filter, then each
/// bundle's icon, one at a time off the main actor. The arc and the count follow those reads; nothing waits on a timer,
/// and nothing is kept once the loading screen goes away (the view owns it).
@MainActor @Observable
final class AppBundleScan {
    /// The folder core's catalog reads (`APPLICATIONS_DIR`, tiny-core `uninstall.rs`).
    static let applications = "/Applications"
    /// The arc's slots: two interleaved half-ellipses of 11 and 10 icons.
    nonisolated static let slots = 21
    /// The arc's 54 pt icon at 2×.
    nonisolated private static let iconPixels: CGFloat = 108

    /// Bundles in the folder once it has been read; nil before, and when it cannot be read (core's listing then fails too).
    private(set) var found: Int?
    /// Bundles whose icon has been read.
    private(set) var read = 0
    /// The icons of the bundles the arc shows (`shown`), in slot order, as far as they have been read.
    private(set) var icons: [CGImage?] = []

    /// Reads `root`, then each bundle in it, until every bundle is read or the task is cancelled.
    func run(in root: String = applications) async {
        guard let paths = try? await Task.detached(operation: { try AppBundleScan.appPaths(in: root) }).value,
              !Task.isCancelled else { return }
        found = paths.count
        let shown = Set(Self.shown(of: paths.count))
        for (index, path) in paths.enumerated() {
            // Finder's icon is lazy; drawing it to pixels here is the bundle's real read (its icon file), kept off the
            // main actor. Every bundle is read this way, so the count advances evenly; only the shown ones are kept.
            let icon = await Task.detached { AppBundleScan.icon(at: path) }.value
            guard !Task.isCancelled else { return }
            read += 1
            if shown.contains(index) { icons.append(icon) }
        }
    }

    /// What core's catalog lists from `root` (`app_paths`, tiny-core `uninstall.rs`): every entry directly inside it whose
    /// extension is exactly `app`, hidden entries, symlinks and plain files included, nothing nested; joined the way
    /// core joins them and in core's order (lowercased name, then path).
    nonisolated static func appPaths(in root: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: root)
            .filter { ($0 as NSString).pathExtension == "app" }
            .map { (key: ($0 as NSString).deletingPathExtension.lowercased(), path: root + "/" + $0) }
            .sorted { ($0.key, $0.path) < ($1.key, $1.path) }
            .map(\.path)
    }

    /// The bundles the arc shows, by index: every one up to `slots`, otherwise an even spread ending with the last, so
    /// the arc is full exactly when every bundle has been read.
    nonisolated static func shown(of found: Int) -> [Int] {
        found <= slots ? Array(0..<found) : (1...slots).map { $0 * found / slots - 1 }
    }

    nonisolated private static func icon(at path: String) -> CGImage? {
        var rect = CGRect(x: 0, y: 0, width: iconPixels, height: iconPixels)
        return NSWorkspace.shared.icon(forFile: path).cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }
}
