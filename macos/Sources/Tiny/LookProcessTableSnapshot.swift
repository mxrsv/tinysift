#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

// Scenes for the processes table on CPU and Memory (UR-C1 to UR-C3). The pages draw in the real window on the fixture Mac, with a typed
// query seeded through `lookFilterSeed`, a query nothing matches, and a crowded Mac (3,000 processes, a name that never fits) whose list
// scrolls inside its card. `blocks-process-count` draws the table block alone with the count at seven digits, which no real Mac reaches.
// A scene is a render, not the running app.
extension Main {
    static let lookProcessTableScenes: Set<SnapshotScene> = [
        .lookProcessCPUFilter, .lookProcessCPUNoMatch, .lookProcessCPUCrowded, .lookProcessMemoryFilter, .lookProcessMemoryNoMatch,
        .lookProcessMemoryCrowded, .lookProcessCount,
    ]

    @MainActor static func renderLookProcessTable(_ scene: SnapshotScene, to url: URL) async throws {
        if scene == .lookProcessCount {
            try await render(LookProcessCountSpecimen().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Theme.Look.page),
                             size: NSSize(width: 980, height: 560), to: url)
            return
        }
        let memory = [.lookProcessMemoryFilter, .lookProcessMemoryNoMatch, .lookProcessMemoryCrowded].contains(scene)
        let crowded = scene == .lookProcessCPUCrowded || scene == .lookProcessMemoryCrowded
        let query = scene == .lookProcessCPUNoMatch || scene == .lookProcessMemoryNoMatch ? "zzz" : crowded ? "" : "co"
        let state = try await NewLookPageFixture.state(hot: false, crowded: crowded)
        state.screen = memory ? .memory : .cpu
        try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false).environment(\.lookFilterSeed, query),
                                       size: NSSize(width: 1180, height: 760), to: url)
        print("Rendered \(scene.rawValue) to \(url.path)")
    }
}

/// The table block with a seven-digit count in its filter's prompt (top), and the same table with its name and the filter at the trailing end
/// (bottom, Applications' placement), each with a name that never fits.
private struct LookProcessCountSpecimen: View {
    @State private var empty = ""
    @State private var typed = "chrome"

    private static let rows: [LookTableRow] = (0..<3).map { index in
        LookTableRow(id: "\(index)", name: index == 0 ? "A-process-name-that-keeps-going-and-going-until-the-table-ends" : "Google Chrome",
                     processes: 1_234_567, icon: .agent(.codex), category: .apps, figure: "12,5%", share: 0.3, last: .text(nil), value: 12.5)
    }

    var body: some View {
        let count = 1_234_567
        VStack(spacing: LookFrame.gap) {
            table(title: LookProcessTableWords.title(by: "CPU", count: count),
                  filter: LookTableFilterOptions(text: $empty, prompt: LookProcessTableWords.prompt(count: count)))
            table(title: LookProcessTableWords.title(by: "Memory", count: count),
                  filter: LookTableFilterOptions(text: $typed, prompt: LookProcessTableWords.prompt(count: count), placement: .trailing))
        }
        .padding(LookFrame.side)
    }

    private func table(title: String, filter: LookTableFilterOptions) -> some View {
        LookTable(title: title, tabs: [], tab: nil, columns: LookTableColumns(main: "CPU", last: nil, barColor: Theme.Look.cpu), rows: Self.rows, maxRows: 3,
                  selected: nil, scrolls: true, pickTab: { _ in }, filter: filter, pick: { _ in }, footer: { EmptyView() })
    }
}
#endif
