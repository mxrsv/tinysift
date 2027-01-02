#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// The first clean in the welcome (spec 2026-12-24-onboarding-and-tour, Part C) over the board, one scene a page, over fixed figures that agree
/// from page to page. A render, not the running app. `first-clean-found-many`: the most a Mac full of tools finds, one group open.
extension Main {
    static let firstCleanScenes: Set<SnapshotScene> = [.firstCleanWelcome, .firstCleanScanning, .firstCleanFound, .firstCleanFoundMany, .firstCleanNothing,
                                                       .firstCleanAccess, .firstCleanCleaning, .firstCleanDone]

    @MainActor static func renderFirstClean(_ scene: SnapshotScene, to url: URL) async throws {
        let groups = [("user-caches", "App Caches", "5.1 GB"), ("pkg", "Package Caches", "3.2 GB"), ("logs", "Logs & Crash Reports", "1.5 GB")]
        let more = [("browser-caches", "Browser Caches", "1.2 GB"), ("xc", "Xcode & Simulators", "940 MB"), ("chat", "Chat & Streaming", "610 MB"),
                    ("ed", "Editors", "420 MB"), ("homebrew", "Homebrew", "300 MB"), ("test-browsers", "Test Browsers", "210 MB"),
                    ("font-quicklook-caches", "Font & Quick Look", "80 MB")]
        func found(_ groups: [(String, String, String)], figure: String) -> FirstCleanFound {
            FirstCleanFound(figure: figure, groups: groups.map { .init(id: $0.0, name: $0.1, symbol: SmartCleanGroupSymbol.of($0.0), size: $0.2) },
                            comesBack: true, findsMore: false)
        }
        let gigabyte: Int64 = 1_000_000_000
        let space = LookSmartCleanFreeSpace(before: 46 * gigabyte, now: 55_800_000_000, capacity: 494 * gigabyte)
        let body: FirstCleanModel.Body = switch scene {
        case .firstCleanScanning: .scanning(.init(figure: "6.4 GB", words: FirstCleanCopy.foundSoFar, share: 0.6, line: FirstCleanCopy.looking("Xcode caches")))
        case .firstCleanFound: .found(found(groups, figure: "9.8 GB"), asksAccess: true, held: nil)
        case .firstCleanFoundMany: .found(found(groups + more, figure: "13.6 GB"), asksAccess: false, held: nil)
        case .firstCleanNothing: .found(FirstCleanFound(figure: "0 KB", groups: [], comesBack: true, findsMore: false), asksAccess: true, held: nil)
        case .firstCleanAccess: .access(relaunches: true)
        case .firstCleanCleaning: .cleaning(.init(figure: "4.2 GB", words: FirstCleanCopy.cleaned, share: 0.43, line: "Cleaning… 32 of 98"))
        case .firstCleanDone:
            .done(BoardResult(title: BoardResult.completeTitle, subtitle: BoardReview.title, figures: [.init(kind: .freed, text: "9.8 GB", spoken: "9.8 GB")],
                              leadIsCleanable: true, freeLine: nil, disk: BoardResultDisk(space: space, freed: 9_800_000_000), notes: [], stayed: [],
                              asksStar: false, asksLowSpace: true, left: nil, unread: []), lowSpace: .ask(levelGB: 20))
        default: .welcome
        }
        let window = BoardLayout.defaultWindow
        let items = [("Spotify", "2.1 GB"), ("Slack", "1.6 GB"), ("Figma", "900 MB"), ("Notion", "320 MB"), ("Zoom", "110 MB"), ("Linear", "70 MB")]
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
