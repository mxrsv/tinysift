import Foundation

/// The Projects page's switch (spec 2026-12-04-projects-page). On in every build since 2026-12-06 (owner decision): the sidebar
/// lists Projects and the whole home's Smart Clean leaves DerivedData to it. Checks set `override`. The cut-over (D9) still owes
/// deleting this switch.
enum ProjectsPageSwitch {
    /// The categories whose folders a project owns (core's `PROJECT_CATEGORIES`): the page scans them.
    static let categoryIDs = ["node-modules", "rust-targets", "build-folders", "python-caches", "xcode-derived"]

    /// The part of them Smart Clean leaves to the page: DerivedData alone, since Smart Clean takes build output too.
    static let ownedIDs = categoryIDs.filter { !SmartCleanBuildOutput.covers($0) }

    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? true }
}
