import Foundation
import TinyEngine

/// Build output in the whole home's Smart Clean, ticked once nobody works on its project (spec 2026-12-24-smart-clean-build-output).
enum SmartCleanBuildOutput {
    /// Project Output's categories. `xcode-derived` is not one: it stays with Projects.
    static let categoryIDs: Set<String> = ["node-modules", "rust-targets", "build-folders", "python-caches"]

    /// Core sorted the category's items by when the work on their projects stopped (`FfiCleanOptions.quietWorktrees`): a scan ticks its
    /// Safe items and nothing else.
    static func covers(_ categoryID: String) -> Bool { categoryIDs.contains(categoryID) }
}

/// The words of Project Output's and Recent Projects' rows.
enum SmartCleanBuildOutputCopy {
    static let notCounted = "In use · not counted"
    /// Something in it is ticked, and that part counts.
    static let inUse = "In use"
    static let mergedOrIdle = "Merged or idle"
    static let notInGit = "Not in git"
    static let hardToGetBack = "Hard to get back"
    static let hideFolders = "Hide folders"

    /// The confirmation's orange line: what of the Clean no build gives back as it was, its size and the projects it is in, largest first.
    /// "Hard to get back (800 MB): old-client and patched-shop." Nil when `taken` holds none.
    @MainActor static func hardToGetBackLine(_ taken: [FfiCleanCandidate], categories: [FfiCleanCategory], mode: FfiDeleteMode) -> String? {
        let hard = CleanState.withoutOverlaps(taken.filter(CleanState.comesBackChanged))
        guard !hard.isEmpty else { return nil }
        let split = HeroFigures.CleanSplit(selecting: hard, categories: categories, mode: mode)
        var bytes: [String: UInt64] = [:]
        for item in hard { bytes[SmartCleanCards.projectName(of: item.path), default: 0] += item.sizeBytes }
        return "\(hardToGetBack) (\(CleanCopy.confirmAmount(split.total, uncertainty: split.uncertainty))): \(SmartCleanCards.listed(bytes))."
    }

    static func showFolders(_ count: Int) -> String { "Show \(count) \(count == 1 ? "folder" : "folders")" }
}
