#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

// Scenes for look v2's CPU, Memory and Network pages (task 11; acceptance A12, A1; LV-C7). Rendered plain
// and with `-glass` for Liquid Glass. The data scenes are `new-look-cpu`, `new-look-memory` and
// `resource-network`; these add each page with nothing read yet, with the Mac in a state (CPU maxed, memory pressure warning, heavy
// traffic: the charts keep their tone, LV-C7) and with the worst case. CPU and Memory draw in the real window on the fixture Mac
// (`NewLookPageFixture`); Network from values, as `resource-network` does. A scene is a render, not the running app.
extension Main {
    static let lookRegionScenes: Set<SnapshotScene> = [
        .lookRegionCPUEmpty, .lookRegionCPUHot, .lookRegionCPUWorst, .lookRegionMemoryEmpty, .lookRegionMemoryHot, .lookRegionMemoryWorst,
        .lookRegionNetwork, .lookRegionNetworkEmpty, .lookRegionNetworkHot, .lookRegionNetworkWorst,
        // The page × state checklist's Error and Partial cells: a read the Mac refused, and an app whose CPU was read in part.
        .lookRegionCPUError, .lookRegionCPUPartial, .lookRegionMemoryError, .lookRegionMemoryPartial,
    ]

    @MainActor static func renderLookRegion(_ scene: SnapshotScene, to url: URL) async throws {
        switch scene {
        case .lookRegionNetworkWorst where snapshotAtMinimum:
            // At the minimum window the page draws in the real window, from the fixture Mac's record at its worst (four-digit rates).
            let state = try await NewLookPageFixture.state(hot: true, worst: true)
            state.screen = .network
            try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false), size: NSSize(width: 1180, height: 760), to: url)
        case .lookRegionNetwork, .lookRegionNetworkEmpty, .lookRegionNetworkHot, .lookRegionNetworkWorst:
            let view = LookRegionNetworkFixture.page(scene)
            try await render(view.frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Look.page), size: NSSize(width: 1180, height: 728), to: url)
        default:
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
        }
        print("Rendered \(scene.rawValue) to \(url.path)")
    }
}

/// A process engine that has not read anything: the first read is still to come, so no list, no usage and no sample.
private struct LookRegionEmptyProcessEngine: ProcessEngine {
    func list() async throws -> FfiProcessSnapshot { throw FfiError.Io(detail: "Nothing has been read yet.") }
    func detail(_ identity: ProcessIdentity) async throws -> FfiProcessDetail { throw FfiError.Io(detail: "Nothing has been read yet.") }
    func listeners() async throws -> FfiListeners { throw FfiError.Io(detail: "Nothing has been read yet.") }
}

/// Network's values for each scene: the usage the page reads and the machine record behind its lines.
@MainActor enum LookRegionNetworkFixture {
    static func page(_ scene: Main.SnapshotScene) -> some View {
        let page: LookNetworkPage
        switch scene {
        case .lookRegionNetworkEmpty:
            page = LookNetworkPage(usage: nil, record: MachineRecord())
        case .lookRegionNetworkHot:
            // 140 MB/s down: over the one constant, so the title says `Heavy traffic` and both figures read in the warning colour.
            page = LookNetworkPage(usage: usage(down: 140_000_000, up: 9_000_000), record: record(scale: 10))
        case .lookRegionNetworkWorst:
            // Four-digit figures, a record with time off in it (seams) and both lines near the top.
            page = LookNetworkPage(usage: usage(down: 1_284_600_000, up: 986_200_000), record: record(scale: 100, gap: true))
        default:
            page = LookNetworkPage(usage: usage(down: 12_400_000, up: 1_100_000), record: record(scale: 1, gap: true))
        }
        return page
    }

    private static func usage(down: UInt64, up: UInt64) -> FfiSystemUsage {
        var usage = ResourceFixture.usage()
        usage.network = FfiNetworkThroughput(receivedBytesPerSecond: down, sentBytesPerSecond: up)
        usage.networkWarmingUp = false
        return usage
    }

    /// `ResourceFixture.record`'s six hours with the two network lines multiplied by `scale`; `gap` leaves out 20 to 30 minutes back, a
    /// stretch a sleep would (a seam in the hour's chart, `Off 10 min`).
    private static func record(scale: Double, gap: Bool = false) -> MachineRecord {
        var scaled = MachineRecord()
        let newest = ResourceFixture.now
        for sample in ResourceFixture.record().samples {
            let back = newest.timeIntervalSince(sample.at)
            if gap && back > 20 * 60 && back < 30 * 60 { continue }
            var copy = sample
            copy.networkReceived = sample.networkReceived.map { $0 * scale }
            copy.networkSent = sample.networkSent.map { $0 * scale }
            scaled.append(copy)
        }
        return scaled
    }
}
#endif
