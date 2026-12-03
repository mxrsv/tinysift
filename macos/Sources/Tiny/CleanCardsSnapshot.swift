#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// The Headroom screens on sample data (`CleanRowsFixture`), rendered without the sidebar: the content area of a 1440 pt window (1200
/// wide) or of the 1024 pt minimum (784 wide, with `-min`), on the panel's canvas. `-light` is the usual suffix. A scene render, not
/// the running app.
extension Main {
    static let cleanRowScenes: Set<SnapshotScene> = [.cleanRowsDeveloper, .cleanRowsStates, .cleanRowsMarked]

    @MainActor static func renderCleanRows(_ scene: SnapshotScene, minimum: Bool, to url: URL) async throws {
        let size = NSSize(width: minimum ? 784 : 1200, height: scene == .cleanRowsStates ? 1000 : 900)
        try await render(CleanRowsScene(scene: scene), size: size, to: url)
    }
}

private struct CleanRowsScene: View {
    let scene: Main.SnapshotScene
    private typealias Fixture = CleanRowsFixture

    var body: some View {
        page.padding(Theme.Space.s6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.Look.page).tint(Theme.accentFill).foregroundStyle(Theme.text)
    }

    private static func markedRows() -> [CleanRowModel] {
        var rows = CleanRowModel.ordered(Fixture.developer(), scanning: false)
        for (index, mark) in [(0, CleanSizeMark.upTo), (1, .atLeast), (2, .both)] where rows.indices.contains(index) { rows[index].mark = mark }
        return rows
    }

    @ViewBuilder private var page: some View {
        switch scene {
        case .cleanRowsStates:
            CleanRowsPage(screen: .developer, rows: Fixture.states(), freed: 25_020_000_000, reading: Fixture.developerReading(),
                          round: CleanRoundModel.make(scanning: false, cleaning: false, rows: Fixture.states(), roundBytes: 25_020_000_000,
                                                      roundMark: .exact, roundItems: 9))
        case .cleanRowsMarked:
            // One row of each kind of mark (SM1 to SM3): a ceiling, a floor and both, among exact ones.
            let rows = Self.markedRows()
            CleanRowsPage(screen: .developer, rows: rows, report: Fixture.docker, freed: 25_020_000_000, reading: Fixture.developerReading(),
                          round: CleanRoundModel.make(scanning: false, cleaning: false, rows: rows, roundBytes: 25_020_000_000, roundMark: .upTo,
                                                      roundItems: 9))
        default:
            let rows = CleanRowModel.ordered(Fixture.developer(), scanning: false)
            CleanRowsPage(screen: .developer, rows: rows, report: Fixture.docker, freed: 25_020_000_000, reading: Fixture.developerReading(),
                          round: CleanRoundModel.make(scanning: false, cleaning: false, rows: rows, roundBytes: 25_020_000_000, roundMark: .exact,
                                                      roundItems: 9))
        }
    }
}
#endif
