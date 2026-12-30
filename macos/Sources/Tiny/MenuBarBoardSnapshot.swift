#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The popover's scenes (spec 2026-12-14-menubar-board, layout B), each at the height the app gives it, over fixture readings; nothing
/// reads the Mac. Each is a render, not the running app. `popover-calm`: the Stitch "B — Calm" Mac (36% CPU on 12 cores, 14.8 of 24 GB,
/// 158.2 GB free of 494.4 GB) with a Smart Clean scan that has something ticked, both agents' limits with a session each, and the second
/// Top apps row pointed at, its Quit shown. `popover-warning`: CPU at 93% and the disk 96% full, both critical, the footer leading with
/// CPU (`ActiveWarnings` lists readings before the disk), one limit beside four sessions, a Smart Clean scan kept from 2 days ago, and
/// the long app names of the worst data. `popover-short`: the calm Mac on a 1024 × 640 screen, fewer Top apps rows.
/// `popover-first-open`: before the popover's own sample and any scan: CPU collecting, no agents, the list's measuring mark. The search's
/// scenes (`popover-search-*`) draw the same frame.
extension Main {
    static let menuBarBoardScenes: Set<SnapshotScene> = [.popoverCalm, .popoverWarning, .popoverShort, .popoverFirstOpen]

    /// A 1024 × 640 screen's visible frame, under the menu bar and above a Dock (AC-PO9).
    static let shortScreen: CGFloat = 556

    @MainActor static func renderMenuBarBoard(_ scene: SnapshotScene, to url: URL) async throws {
        for source in PopoverFixture.iconSources {
            _ = await ItemIconLoader.shared.load(source, points: CGSize(width: MenuBarBoardSize.icon, height: MenuBarBoardSize.icon), scale: 2)
        }
        let margin = Theme.Space.s4
        let fixture = MenuBarBoardFixture(scene)
        let height = MenuBarBoardSize.height(visible: scene == .popoverShort ? shortScreen : nil, rows: fixture.readings.searchList?.count)
        try await render(MenuBarBoardScene(board: fixture.board, height: height, pointedApp: fixture.pointedApp).padding(margin)
                            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Look.Board.window),
                         size: NSSize(width: MenuBarBoardSize.width + 2 * margin, height: height + 2 * margin), to: url)
        print("Rendered \(scene.rawValue) on fixture readings to \(url.path)")
    }
}

/// One scene's readings, built as the app builds them: the popover's readings from one sample and one disk reading, and the board
/// popover from the same two.
@MainActor struct MenuBarBoardFixture {
    let readings: PopoverReadings
    let board: MenuBarBoard
    /// The Top apps row drawn as pointed at.
    let pointedApp: String?

    init(_ scene: Main.SnapshotScene) {
        let warning = scene == .popoverWarning, firstOpen = scene == .popoverFirstOpen
        let usage = BoardFixture.usage(cpu: firstOpen ? nil : warning ? 93 : 36, memoryGiB: 14.8, pressure: .normal, swapGiB: 0)
        let disk = BoardFixture.disk(freeGB: warning ? 19.8 : 158.2)
        var readings = PopoverReadings(usage: usage, groups: nil, sessions: nil, disk: disk, diskAlmostFull: warning, lastScan: nil)
        if !firstOpen {
            readings.searchList = PopoverFixture.processes(worst: warning, cores: 12)
        }
        let ready = !firstOpen && !warning
        let clean = firstOpen ? BoardClean(phase: .never, cards: [], lastScan: nil, pills: BoardFixture.pills, now: BoardFixture.now)
            : BoardClean(phase: .results, cards: BoardFixture.cards(BoardFixture.cleanBytes, ticked: ready ? Set(BoardFixture.cleanBytes.map(\.0)) : []),
                         lastScan: BoardFixture.lastScan(BoardFixture.cleanBytes, at: BoardFixture.twoDaysAgo), pills: BoardFixture.pills,
                         cleanable: ready, now: BoardFixture.now)
        let codex = BoardAgents.Limit(tool: .codex, window: "5-hour", percentLeft: 72, share: 0.72, resets: "15:30")
        let claude = BoardAgents.Limit(tool: .claudeCode, window: "5-hour", percentLeft: 41, share: 0.41, resets: "18:10")
        // The longest reset beside a caption.
        let weekly = BoardAgents.Limit(tool: .codex, window: "Weekly", percentLeft: 72, share: 0.72, resets: "Wed 12:59 PM")
        let limits = firstOpen ? [] : warning ? [weekly] : [codex, claude]
        let two = [BoardAgents.Session(id: "a", tool: .claudeCode, label: "website", cpu: 130, working: true),
                   BoardAgents.Session(id: "b", tool: .codex, label: "api-server", cpu: 40)]
        let more = [BoardAgents.Session(id: "c", tool: .claudeCode, label: "notes", cpu: 12),
                    BoardAgents.Session(id: "d", tool: .openCode, label: "scratch", cpu: 3)]
        let sessions = firstOpen ? [] : warning ? two + more : two
        self.readings = readings
        pointedApp = ready ? readings.searchList?.dropFirst().first?.id : nil
        board = MenuBarBoard(usage: usage, disk: disk, sampling: true, awaitsDisk: true, clean: clean, limits: limits, sessions: sessions, readings: readings)
    }
}

/// The popover with its rim and corners, as macOS's popover window draws them around the content; `results` while text is typed.
struct MenuBarBoardScene<Results: View>: View {
    let board: MenuBarBoard
    var query = ""
    let height: CGFloat
    var pointedApp: String?
    @ViewBuilder var results: () -> Results

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.popoverRadius, style: .continuous)
        MenuBarBoardFrame(board: board, search: .constant(query), actions: PopoverActions(), height: height, pointedApp: pointedApp, results: results)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Look.Board.popoverRim))
    }
}

extension MenuBarBoardScene where Results == EmptyView {
    init(board: MenuBarBoard, height: CGFloat, pointedApp: String? = nil) {
        self.init(board: board, height: height, pointedApp: pointedApp) { EmptyView() }
    }
}
#endif
