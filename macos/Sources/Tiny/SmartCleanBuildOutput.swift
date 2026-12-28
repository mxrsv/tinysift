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

/// Why the next build restores nothing in Project Output, when it holds nothing else. The last scan keeps it for the row it shows after a
/// relaunch.
enum NoBuildRestores: String, Codable, Sendable {
    /// Every folder comes back changed or not at all (`CleanState.comesBackChanged`).
    case hardToGetBack
    /// Virtualenvs, alone or beside those: only the person creates one again.
    case byHand

    /// The row's word in place of `Next build restores it`.
    var pill: String {
        switch self {
        case .hardToGetBack: SmartCleanBuildOutputCopy.hardToGetBack
        case .byHand: "Review first"
        }
    }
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
    /// "Hard to get back (800 MB): old-client and patched-shop." A virtualenv with no package list beside it is named itself, with the folder
    /// it is in ("Documents/venv"): that folder may be no project, and only the virtualenv goes. Nil when `taken` holds none.
    @MainActor static func hardToGetBackLine(_ taken: [FfiCleanCandidate], categories: [FfiCleanCategory], mode: FfiDeleteMode) -> String? {
        let hard = CleanState.withoutOverlaps(taken.filter(CleanState.comesBackChanged))
        guard !hard.isEmpty else { return nil }
        let split = HeroFigures.CleanSplit(selecting: hard, categories: categories, mode: mode)
        var bytes: [URL: UInt64] = [:]
        var alone: Set<URL> = []
        for item in hard {
            let stands = CleanState.isVirtualenv(item) && item.evidence.contains(.hardToRestore)
            let named = stands ? URL(fileURLWithPath: item.path, isDirectory: true) : SmartCleanCards.projectFolder(of: item.path)
            if stands { alone.insert(named) }
            bytes[named, default: 0] += item.sizeBytes
        }
        let names = SmartCleanCards.listed(bytes, withFolder: alone)
        return "\(hardToGetBack) (\(CleanCopy.confirmAmount(split.total, uncertainty: split.uncertainty))): \(names)."
    }

    static func showFolders(_ count: Int) -> String { "Show \(count) \(count == 1 ? "folder" : "folders")" }
}
