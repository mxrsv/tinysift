import Foundation

/// Build output in the whole home's Smart Clean, ticked once nobody works on its project (spec 2026-12-24-smart-clean-build-output): on in
/// development and canary builds only until the maintainer turns it on for release; there the Develop menu turns it off and on again
/// (`DevFlags`), which reaches the groups after the next scan. Off, Projects alone offers build output. Checks set `override`.
enum SmartCleanBuildOutputSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.smartCleanBuildOutput) }

    /// Project Output's categories. `xcode-derived` is not one: it stays with Projects.
    static let categoryIDs: Set<String> = ["node-modules", "rust-targets", "build-folders", "python-caches"]

    /// Core sorted the category's items by when the work on their projects stopped (`FfiCleanOptions.quietWorktrees`): a scan ticks its
    /// Safe items and nothing else.
    static func covers(_ categoryID: String) -> Bool { isOn && categoryIDs.contains(categoryID) }
}

/// The words of Project Output's and Recent Projects' rows while the switch is on.
enum SmartCleanBuildOutputCopy {
    static let restores = "Next build restores it"
    static let notCounted = "In use · not counted"
    /// Something in it is ticked, and that part counts.
    static let inUse = "In use"
    static let mergedOrIdle = "Merged or idle"
    static let notInGit = "Not in git"
    static let hardToGetBack = "Hard to get back"
    static let hideFolders = "Hide folders"

    static func showFolders(_ count: Int) -> String { "Show \(count) \(count == 1 ? "folder" : "folders")" }
}
