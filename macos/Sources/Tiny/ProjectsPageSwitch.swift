import Foundation

/// The Projects page's dev switch (spec 2026-12-04-projects-page, phase 3). On only in development builds (`TINY_SNAPSHOTS`, which
/// `build-native-app.sh` sets and `--distribution` omits); `TINY_PROJECTS_PAGE=0` turns it off there. A release build never lists the page,
/// so Smart Clean keeps its build-output cards. Checks set `override`. The cut-over deletes this switch and the old cards (D9).
enum ProjectsPageSwitch {
    /// The categories whose folders a project owns (core's `PROJECT_CATEGORIES`): the page scans them, Smart Clean leaves them out.
    static let categoryIDs = ["node-modules", "rust-targets", "build-folders", "python-caches", "xcode-derived"]

    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool {
        if let override { return override }
        #if TINY_SNAPSHOTS
        return ProcessInfo.processInfo.environment["TINY_PROJECTS_PAGE"] != "0"
        #else
        return false
        #endif
    }
}
