#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// The first clean in the welcome (spec 2026-12-24-onboarding-and-tour, Part C) over the board, one scene a page, over fixed figures that agree
/// from page to page. A render, not the running app. `first-clean-found-many`: the most a Mac full of tools finds, one group open.
extension Main {
    static let firstCleanScenes: Set<SnapshotScene> = [.firstCleanWelcome, .firstCleanScanning, .firstCleanFound, .firstCleanFoundMany, .firstCleanNothing,
                                                       .firstCleanAccess, .firstCleanCleaning, .firstCleanDone]

    @MainActor static func renderFirstClean(_ scene: SnapshotScene, to url: URL) async throws {
        // Written by the app's own formatter, as the disk's figures are: both follow this Mac's region.
        func size(_ gigabytes: Double) -> String { CleanCopy.bytes(UInt64((gigabytes * 1_000_000_000).rounded())) }
        let groups = [("user-caches", "App Caches", size(5.1)), ("pkg", "Package Caches", size(3.2)), ("logs", "Logs & Crash Reports", size(1.5))]
        let more = [("browser-caches", "Browser Caches", size(1.2)), ("xc", "Xcode & Simulators", size(0.94)), ("chat", "Chat & Streaming", size(0.61)),
                    ("ed", "Editors", size(0.42)), ("homebrew", "Homebrew", size(0.3)), ("test-browsers", "Test Browsers", size(0.21)),
                    ("font-quicklook-caches", "Font & Quick Look", size(0.08))]
        func found(_ groups: [(String, String, String)], figure: String) -> FirstCleanFound {
            FirstCleanFound(figure: figure, groups: groups.map { .init(id: $0.0, name: $0.1, symbol: SmartCleanGroupSymbol.of($0.0), size: $0.2) },
                            comesBack: true, findsMore: false)
        }
        let gigabyte: Int64 = 1_000_000_000
        let space = LookSmartCleanFreeSpace(before: 46 * gigabyte, now: 55_800_000_000, capacity: 494 * gigabyte)
        let body: FirstCleanModel.Body = switch scene {
        case .firstCleanScanning: .scanning(.init(figure: size(6.4), words: FirstCleanCopy.foundSoFar, share: 0.6, line: FirstCleanCopy.looking("Xcode caches")))
        case .firstCleanFound: .found(found(groups, figure: size(9.8)), asksAccess: true, held: nil)
        case .firstCleanFoundMany: .found(found(groups + more, figure: size(13.6)), asksAccess: false, held: nil)
        case .firstCleanNothing: .found(FirstCleanFound(figure: size(0), groups: [], comesBack: true, findsMore: false), asksAccess: true, held: nil)
        case .firstCleanAccess: .access(relaunches: true)
        case .firstCleanCleaning: .cleaning(.init(figure: size(4.2), words: FirstCleanCopy.cleaned, share: 0.43, line: "Cleaning… 32 of 98"))
        case .firstCleanDone:
            .done(BoardResult(title: BoardResult.completeTitle, subtitle: BoardReview.title, figures: [.init(kind: .freed, text: size(9.8), spoken: size(9.8))],
                              leadIsCleanable: true, freeLine: nil, disk: BoardResultDisk(space: space, freed: 9_800_000_000), notes: [], stayed: [],
                              asksStar: false, asksLowSpace: true, left: nil, unread: []), lowSpace: .ask(levelGB: 20))
        default: .welcome
        }
        let window = BoardLayout.defaultWindow
        let items = [("Spotify", size(2.1)), ("Slack", size(1.6)), ("Figma", size(0.9)), ("Notion", size(0.32)), ("Zoom", size(0.11)), ("Linear", size(0.07))]
        try await renderInTitledWindow(
            BoardView(content: BoardFixture.busy(), openSearch: {})
                .overlay {
                    FirstCleanCardView(model: FirstCleanModel(body: body), items: { _ in items.map { .init(id: $0.0, name: $0.0, size: $0.1) } },
                                       opened: scene == .firstCleanFoundMany ? "user-caches" : nil)
                }
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
            size: NSSize(width: window.width, height: window.height), to: url, pageScrolls: true)
        print("Rendered \(scene.rawValue) to \(url.path)")
    }
}
#endif
