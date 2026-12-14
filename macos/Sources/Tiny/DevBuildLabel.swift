import AppKit

/// Development and canary builds only: the label `scripts/build-native-app.sh` writes into `TinyDevLabel` (the worktree or branch
/// name, or `canary`), shown as the Dock badge and under the sidebar logo so several copies open at once can be told apart.
/// Distribution builds carry no such key and show nothing.
enum DevBuildLabel {
    static let maxBadgeLength = 14

    /// A snapshot render draws the app as users see it, so it never carries the label.
    private static let isSnapshotRun = CommandLine.arguments.contains("--snapshot")

    static var name: String? {
        guard !isSnapshotRun, let value = Bundle.main.object(forInfoDictionaryKey: "TinyDevLabel") as? String, !value.isEmpty else { return nil }
        return value
    }

    /// The sidebar's line under the logo: name and short commit, `main · b7ad061`.
    static var windowText: String? {
        guard let name else { return nil }
        let commit = Bundle.main.object(forInfoDictionaryKey: "TinyDevCommit") as? String ?? ""
        return commit.isEmpty ? name : "\(name) · \(commit)"
    }

    /// Long names are cut with an ellipsis so the badge stays a badge.
    static func badge(for name: String) -> String {
        name.count > maxBadgeLength ? String(name.prefix(maxBadgeLength - 1)) + "…" : name
    }

    /// Runs at launch and on each activation: the Dock icon comes and goes with the main window (`DockPresence`).
    @MainActor static func showOnDock() {
        guard let name else { return }
        NSApp.dockTile.badgeLabel = badge(for: name)
    }
}
