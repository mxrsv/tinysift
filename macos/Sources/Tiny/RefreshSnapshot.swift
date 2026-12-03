#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The desktop-refresh scenes: warning and critical readings, and the
/// detail popovers, over `LandingFixture` data so every render shows the same Mac. An offscreen render has no popover
/// window, so a popover scene draws that one popover inline (`previewedPopover`) with the same content a click shows.
/// Nothing here scans, stops or moves anything.
extension Main {
    static let refreshScenes: Set<SnapshotScene> = [.overviewWarning, .overviewCritical, .overviewPopover, .overviewPopoverRAM,
                                                    .overviewPopoverDisk, .cpuPopover, .ramPopover, .cpuFixture, .ramFixture,
                                                    .overviewHealthy, .overviewStale,
                                                    .overviewUnavailable, .overviewIncomplete, .overviewPaused]

    /// Startup disk used fractions that cross the provisional cut-offs: 86% (warning) and 96.7% (critical) of 1 TB.
    private static func disk(availableGB: UInt64) -> FfiDiskCapacity {
        FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/System/Volumes/Data", totalBytes: 1_000_000_000_000,
                        availableBytes: availableGB * 1_000_000_000)
    }

    @MainActor static func renderRefresh(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let profile: LandingFixture.Profile
        let capacity: FfiDiskCapacity?
        var popover: String?
        switch scene {
        case .overviewWarning: (profile, capacity) = (.warning, disk(availableGB: 140))
        case .overviewCritical: (profile, capacity) = (.critical, disk(availableGB: 33))
        case .overviewPopover: (profile, capacity, popover) = (.landing, disk(availableGB: 582), "cpu-tile")
        case .overviewPopoverRAM: (profile, capacity, popover) = (.warning, disk(availableGB: 582), "ram-tile")
        case .overviewPopoverDisk: (profile, capacity, popover) = (.landing, disk(availableGB: 140), "disk-tile")
        case .cpuPopover, .cpuFixture: (profile, capacity) = (.landing, disk(availableGB: 582))
        case .ramPopover, .ramFixture: (profile, capacity) = (.warning, disk(availableGB: 582))
        case .overviewHealthy, .overviewStale, .overviewPaused: (profile, capacity) = (.landing, disk(availableGB: 582))
        case .overviewUnavailable: (profile, capacity) = (.landing, nil)
        case .overviewIncomplete: (profile, capacity) = (.warning, nil)
        default: throw NSError(domain: "Tiny", code: 13, userInfo: [NSLocalizedDescriptionKey: "\(scene.rawValue) is not a refresh scene"])
        }
        let failed = scene == .overviewStale || scene == .overviewUnavailable
        let state = AppState(processEngine: failed ? UnavailableSnapshotProcessEngine() : nil,
                             storageEngine: DisplayStorageEngine(capacity: capacity), markerDirectory: markers, cleanDefaults: cleanDefaults)
        if let width = ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SIDEBAR_WIDTH"].flatMap(Double.init) {
            state.sidebarWidth = AppState.clampSidebar(width)
        }
        if scene != .overviewUnavailable { LandingFixture.fill(state, profile: profile) }
        await state.storage.refreshCapacity().value
        if failed {
            state.requestRefresh()
            await state.waitForRefresh()
        }
        if scene == .overviewPaused { state.visible = false }
        // CPU and RAM: the busiest app's row popover, drawn inline (an offscreen render has no popover window).
        if [.cpuPopover, .cpuFixture, .ramPopover, .ramFixture].contains(scene) {
            state.screen = [.cpuPopover, .cpuFixture].contains(scene) ? .cpu : .memory
            if [.cpuPopover, .ramPopover].contains(scene), let app = state.visibleGroups.first(where: \.isApplication) {
                state.inspectGroup(app.id)
                popover = "row-\(app.id)"
            }
        }
        let window = ProcessesView(state: state, startsPolling: false).environment(\.previewedPopover, popover)
        try await render(window, size: NSSize(width: ProcessesView.defaultWidth, height: ProcessesView.defaultHeight), to: url)
        print("Rendered \(scene.rawValue) to \(url.path)")
    }
}

/// Drives the real failed-refresh path; only snapshot builds include this engine.
private struct UnavailableSnapshotProcessEngine: ProcessEngine {
    func list() async throws -> FfiProcessSnapshot {
        throw FfiError.Io(detail: "The resource sample could not be refreshed.")
    }
    func detail(_ identity: ProcessIdentity) async throws -> FfiProcessDetail {
        throw FfiError.Io(detail: "Process details unavailable.")
    }
    func listeners() async throws -> FfiListeners {
        throw FfiError.Io(detail: "Listening ports unavailable.")
    }
}
#endif
