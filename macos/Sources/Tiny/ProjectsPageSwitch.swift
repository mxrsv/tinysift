import Foundation

/// The Projects page's switch (spec 2026-12-04-projects-page). On in every build since 2026-12-06 (owner decision): the sidebar
/// lists Projects and the whole home's Smart Clean drops its build-output cards. Checks set `override`. The cut-over (D9) still owes
/// deleting this switch; the build-output cards stay, since a folder's Smart Clean keeps them (`CleanState.smartCards`).
enum ProjectsPageSwitch {
    /// The categories whose folders a project owns (core's `PROJECT_CATEGORIES`): the page scans them, Smart Clean leaves them out.
    static let categoryIDs = ["node-modules", "rust-targets", "build-folders", "python-caches", "xcode-derived"]

    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? true }
}
