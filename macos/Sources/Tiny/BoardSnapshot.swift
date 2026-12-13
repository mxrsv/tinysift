#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The widget board's scenes (spec 2026-12-13-widget-board, build step 1), over fixture readings; nothing is sampled. Each is a
/// render, not the running app. `board`: the board at the default window size with the busy Mac of the other scenes (36% CPU on 12
/// cores, 14.8 of 24 GB, 69.5 GB free of 494.4 GB). `board-worst`: CPU warming up, Memory unreadable, critical pressure with swap, the
/// disk nearly full, at the board's minimum width. `blocks-board-tiles`: `BoardTile` in each width class and each state, in strips.
extension Main {
    static let boardScenes: Set<SnapshotScene> = [.board, .boardWorst, .boardTiles]

    @MainActor static func renderBoard(_ scene: SnapshotScene, to url: URL) async throws {
        switch scene {
        case .boardTiles:
            try await render(BoardTilesSpecimen().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Look.Board.window),
                             size: NSSize(width: 1200, height: 620), to: url)
        default:
            let worst = scene == .boardWorst
            let system = worst
                ? BoardSystem(usage: BoardFixture.usage(cpu: nil, memoryGiB: nil, pressure: .critical, swapGiB: 6.4), capacity: BoardFixture.disk(freeGB: 3.2),
                              sampling: false, awaitsDisk: false)
                : BoardSystem(usage: BoardFixture.usage(cpu: 36, memoryGiB: 14.8, pressure: .normal, swapGiB: 0), capacity: BoardFixture.disk(freeGB: 69.5),
                              sampling: false, awaitsDisk: false)
            let size = worst ? NSSize(width: WindowLayout.minimumWidth, height: WindowLayout.minimumHeight)
                : NSSize(width: WindowLayout.defaultWidth, height: WindowLayout.defaultHeight)
            try await renderInTitledWindow(BoardView(system: system, openSearch: {}, openSettings: {}).environment(\.colorScheme, .dark),
                                           size: size, to: url)
        }
        print("Rendered \(scene.rawValue) on fixture readings to \(url.path)")
    }
}

/// The scenes' readings: plain values, as the sampler would hand them over.
enum BoardFixture {
    static let gibibyte = Double(1 << 30)

    /// `cpu` nil: the sampler is warming up. `memoryGiB` nil: memory could not be read.
    static func usage(cpu: Double?, memoryGiB: Double?, pressure: FfiMemoryPressure, swapGiB: Double) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: cpu.map(Float.init), cpuWarmingUp: cpu == nil, memoryUsedBytes: memoryGiB.map { UInt64($0 * gibibyte) },
                       memoryTotalBytes: memoryGiB == nil ? nil : 24 << 30, memoryAppsBytes: nil, memoryWiredBytes: nil,
                       memoryCompressedBytes: nil, cpuCores: [], cpuBrand: "Apple M4 Pro", logicalCores: 12, loadAverage: nil,
                       swapUsedBytes: UInt64(swapGiB * gibibyte), swapTotalBytes: swapGiB > 0 ? UInt64(8 * gibibyte) : 0,
                       memoryPressure: pressure, network: nil, networkWarmingUp: true)
    }

    /// The busy Mac's startup disk: 494.4 GB, as Overview's and Storage's scenes draw it.
    static func disk(freeGB: Double) -> FfiDiskCapacity {
        FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: 494_384_795_648, availableBytes: UInt64(freeGB * 1_000_000_000))
    }
}

/// Every width class and every state of `BoardTile`, in strips, with the ring glyph at three levels.
private struct BoardTilesSpecimen: View {
    var body: some View {
        VStack(alignment: .leading, spacing: BoardLayout.stripGap) {
            BoardStrip(label: "Width classes") {
                ForEach(BoardLayout.Width.allCases, id: \.self) { width in
                    BoardTile(content: tile("w\(width.rawValue)", "\(width.rawValue)x tile", width: width, .value("\(Int(width.points)) pt"), caption: "100 pt tall"))
                }
            }
            BoardStrip(label: "Live readings") {
                BoardTile(content: tile("cpu", "CPU", glyph: .ring(.cpu, level: 0.36), .value("36%"), caption: "4.3 of 12 cores"))
                BoardTile(content: tile("mem", "Memory", glyph: .ring(.memory, level: 0.62), .value("62%"), caption: "14.8 of 24 GB"))
                BoardTile(content: tile("full", "CPU", glyph: .ring(.cpu, level: 1), .value("100%"), caption: "12.0 of 12 cores"))
                BoardTile(content: tile("warm", "CPU", glyph: .ring(.cpu, level: nil), .warming))
                BoardTile(content: tile("off", "Memory", glyph: .ring(.memory, level: nil), .unavailable))
            }
            BoardStrip(label: "Scan states") {
                BoardTile(content: tile("never", "Duplicates", glyph: .symbol("doc.on.doc"), .neverScanned))
                BoardTile(content: tile("scan", "Large files", glyph: .symbol("doc"), .scanning))
                BoardTile(content: tile("again", "Large files", glyph: .symbol("doc"), .rescanning("23"), caption: "over 100 MB"))
                BoardTile(content: tile("fail", "Browsers", glyph: .symbol("globe"), .failed("4")))
                BoardTile(content: tile("none", "Docker", glyph: .symbol("shippingbox"), .notInstalled("Docker isn't on this Mac")))
                BoardTile(content: tile("long", "Application Support caches of every app", glyph: .symbol("folder"), width: .two,
                                        .value("1,234.5 GB"), caption: "of 2,000.4 GB"))
            }
        }
        .padding(BoardLayout.stripGap)
    }

    private func tile(_ id: String, _ label: String, glyph: BoardTileContent.Glyph = .symbol("square.grid.2x2"), width: BoardLayout.Width = .one,
                      _ state: BoardTileContent.State, caption: String? = nil) -> BoardTileContent {
        BoardTileContent(id: id, label: label, glyph: glyph, width: width, state: state, caption: caption)
    }
}
#endif
