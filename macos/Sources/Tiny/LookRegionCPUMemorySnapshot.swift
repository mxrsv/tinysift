#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

// Scenes for the CPU and Memory pages (task 11; acceptance A12, A1; LV-C7). Rendered plain and with `-glass` for Liquid Glass. The data
// scenes are `cpu` and `memory`; these add each page with nothing read yet, with the Mac in a state (CPU maxed, memory pressure warning:
// the charts keep their tone, LV-C7), with the worst case, a refused read and a read in part. Both draw in the real window on the fixture
// Mac (`NewLookPageFixture`). A scene is a render, not the running app.
extension Main {
    static let lookRegionScenes: Set<SnapshotScene> = [
        .lookRegionCPUEmpty, .lookRegionCPUHot, .lookRegionCPUWorst, .lookRegionMemoryEmpty, .lookRegionMemoryHot, .lookRegionMemoryWorst,
        // The page × state checklist's Error and Partial cells: a read the Mac refused, and an app whose CPU was read in part.
        .lookRegionCPUError, .lookRegionCPUPartial, .lookRegionMemoryError, .lookRegionMemoryPartial,
    ]

    @MainActor static func renderLookRegion(_ scene: SnapshotScene, to url: URL) async throws {
        let memory = [.lookRegionMemoryEmpty, .lookRegionMemoryHot, .lookRegionMemoryWorst, .lookRegionMemoryError, .lookRegionMemoryPartial].contains(scene)
        let state: AppState
        switch scene {
        case .lookRegionCPUEmpty, .lookRegionMemoryEmpty:
            // Nothing read yet: no sample, no list, no record (map cells CPU and Memory Loading). The engine reads nothing, so the
            // scene shows what the page draws before the first read, not this Mac.
            let markers = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-region-\(ProcessInfo.processInfo.processIdentifier)")
            try FileManager.default.createDirectory(at: markers, withIntermediateDirectories: true)
            state = AppState(processEngine: LookRegionEmptyProcessEngine(), markerDirectory: markers, cleanDefaults: cleanDefaults)
        case .lookRegionCPUHot, .lookRegionMemoryHot:
            state = try await NewLookPageFixture.state(hot: true)
        case .lookRegionCPUError:
            // The Mac refuses the CPU read: `Unavailable` in the figure, no breakdown (it needs that read) and a flat line.
            state = try await NewLookPageFixture.state(hot: false, fault: .cpuRefused)
        case .lookRegionCPUPartial:
            // One helper of the busiest app was not measured: the app's figure in its panel ends in `+`. Search's open request opens the panel.
            state = try await NewLookPageFixture.state(hot: false, fault: .cpuUnmeasured)
            if let group = state.groups.first(where: { $0.cpuIsPartial }) {
                state.statsOpenRequest = StatsOpenRequest(screen: .cpu, item: .group(group.id, process: nil))
            }
        case .lookRegionMemoryError:
            state = try await NewLookPageFixture.state(hot: false, fault: .memoryRefused)
        case .lookRegionMemoryPartial:
            // macOS's pressure is not read: no pressure word, and the status without its icon.
            state = try await NewLookPageFixture.state(hot: false, fault: .pressureUnread)
        default:
            state = try await NewLookPageFixture.state(hot: true, worst: true)
        }
        state.screen = memory ? .memory : .cpu
        try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false), size: NSSize(width: 1180, height: 760), to: url)
        print("Rendered \(scene.rawValue) to \(url.path)")
    }
}

/// A process engine that has not read anything: the first read is still to come, so no list, no usage and no sample.
private struct LookRegionEmptyProcessEngine: ProcessEngine {
    func list() async throws -> FfiProcessSnapshot { throw FfiError.Io(detail: "Nothing has been read yet.") }
    func detail(_ identity: ProcessIdentity) async throws -> FfiProcessDetail { throw FfiError.Io(detail: "Nothing has been read yet.") }
    func listeners() async throws -> FfiListeners { throw FfiError.Io(detail: "Nothing has been read yet.") }
}
#endif
