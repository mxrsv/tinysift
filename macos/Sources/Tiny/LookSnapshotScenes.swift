#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The look v2 scenes' dispatch, split out of `Snapshot.swift`: each region's scene set and the renderer
/// that answers it. The scenes' names stay cases of `SnapshotScene` (Swift keeps an enum's cases in its declaration), grouped there under
/// `// Look v2 …` markers; the sets are disjoint from every other scene's, so asking them first changes no render.
extension Main {
    /// Renders `scene` when a look v2 region owns it; false for every other scene.
    @MainActor static func renderLookV2Scene(_ scene: SnapshotScene, markers: URL, to url: URL) async throws -> Bool {
        // Look v2 06b
        if lookV2BroomScenes.contains(scene) { try await renderLookV2Broom(to: url); return true }
        // Look v2 region smartClean
        if lookSmartCleanScenes.contains(scene) { try await renderLookSmartClean(scene, markers: markers, to: url); return true }
        // Scan automatically card
        if scanAutomaticallyScenes.contains(scene) { try await renderScanAutomatically(scene, to: url); return true }
        // Look v2 blocks B
        if lookV2BlocksScenes.contains(scene) { try await renderLookV2Blocks(scene, to: url); return true }
        // Look v2 blocks A
        if lookBlocksScenes.contains(scene) { try await renderLookBlocks(scene, to: url); return true }
        // Look v2 region cpu-memory-network
        if lookRegionScenes.contains(scene) { try await renderLookRegion(scene, to: url); return true }
        // The processes table's filter
        if lookProcessTableScenes.contains(scene) { try await renderLookProcessTable(scene, to: url); return true }
        // Look v2 region overview
        if lookOverviewScenes.contains(scene) { try await renderLookOverview(scene, to: url); return true }
        // Look v2 region browsers
        if lookBrowsersScenes.contains(scene) { try await renderLookBrowsers(scene, markers: markers, to: url); return true }
        // Login Items
        if lookLoginItemsScenes.contains(scene) { try await renderLookLoginItems(scene, markers: markers, to: url); return true }
        // Duplicates
        if lookDuplicatesScenes.contains(scene) { try await renderLookDuplicates(scene, markers: markers, to: url); return true }
        // Projects
        if lookProjectsScenes.contains(scene) { try await renderLookProjects(scene, markers: markers, to: url); return true }
        if lookDockerScenes.contains(scene) { try await renderLookDocker(scene, markers: markers, to: url); return true }
        // Smart Clean and Large Files on one folder
        if folderScopeScenes.contains(scene) { try await renderFolderScope(scene, markers: markers, to: url); return true }
        // Missing-permission warnings
        if permissionWarningScenes.contains(scene) { try await renderPermissionWarnings(scene, markers: markers, to: url); return true }
        return false
    }

    /// `-1024` on a scene name draws it with the window at its 740 × 600 minimum (`WindowLayout`; the suffix keeps the name of the old 1024 pt minimum), so a render shows the narrowest layout
    /// the app allows. Set once per `--snapshot` run by `runSnapshot`.
    @MainActor static var snapshotAtMinimum = false

    /// The window a scene draws: its own size, or the minimum under `-1024`.
    @MainActor static func snapshotWindow(_ size: NSSize) -> NSSize {
        snapshotAtMinimum ? NSSize(width: WindowLayout.minimumWidth, height: WindowLayout.minimumHeight) : size
    }

    /// The room a page alone gets beside the 200 pt sidebar, in the window `snapshotWindow` gives it: the panel's insets are off the top,
    /// right and bottom.
    @MainActor static func snapshotPage(_ size: NSSize) -> NSSize {
        guard snapshotAtMinimum else { return size }
        return NSSize(width: WindowLayout.minimumWidth - AppState.defaultSidebarWidth - WindowLayout.panelInset,
                      height: WindowLayout.minimumHeight - 2 * WindowLayout.panelInset)
    }
}
#endif
