#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Scenes for Smart Clean's board (AC3, AC7): `SmartCleanRefreshPage` with
/// `SmartCleanBoardSwitch` on (every `smart-clean-board-*` scene), on the busy Mac of `SmartCleanFixture` through a real `CleanState` and
/// the fixture engines, never a real cleanup, as `LookSmartCleanSnapshot` draws today's page. Each state of the mock: Results, a Review
/// panel open, a clean running, Done, the worst case at the 1024 × 640 minimum, a Mac with only caches, nothing found, the
/// `Not cleaned` panel, and the ConfirmDialog over the board with Caches, Developer data and Trash ticked (R9), and with every card ticked
/// on the worst case at the minimum window. A scene render, not the running app.
extension Main {
    static let smartCleanBoardScenes: Set<SnapshotScene> = Set(SmartCleanBoardShot.all.keys)

    @MainActor static func renderSmartCleanBoard(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        guard let shot = SmartCleanBoardShot.all[scene] else { throw CocoaError(.fileNoSuchFile) }
        let actions = ActionState(terminate: { _, _ in .alreadyExited }, quitApp: { _ in .alreadyExited }, marker: InFlightMarker(directory: markers))
        let found = shot.data.found(SmartCleanFixture.busy)
        let live = CleanCardsLiveEngine(found: found)
        let engine: any CleanEngine = switch shot.state {
        case .running: CleanCardsLiveEngine(runsNamingItems: SmartCleanRefreshScene.namedItems, found: found)
        case .done: SmartCleanRefreshFinishingEngine(inner: live, ending: .complete)
        default: live
        }
        let clean = CleanState(engine: engine, actions: actions, defaults: cleanDefaults)
        let worst = shot.data == .worst
        let before = worst ? SmartCleanBoardShot.worstFreeBefore : SmartCleanBoardShot.freeBefore
        let after = worst ? SmartCleanBoardShot.worstFreeAfter : SmartCleanBoardShot.freeAfter
        var readings: [Int64] = [before, after]
        clean.runRecorder.readFreeSpace = { readings.isEmpty ? nil : readings.removeFirst() }
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        if shot.ticksAll {
            for card in SmartCleanBoard.make(clean: clean, basis: clean.cachedHeadroomBasis).cards where card.mark != .on { clean.toggle(board: card.id) }
        }
        if shot.state == .confirm, !shot.ticksAll {
            for id in [SmartCleanBoard.CardID.developer, .trash] { clean.toggle(board: id) }
        }
        if shot.state == .done, let developer = SmartCleanBoard.make(clean: clean, basis: clean.cachedHeadroomBasis).cards.first(where: { $0.id == .developer }),
           developer.mark != .on {
            clean.toggle(board: .developer)
        }
        var plan: SmartCleanRefreshRunPlan?
        var began: SmartCleanRefreshResults?
        if shot.state == .running || shot.state == .done {
            plan = SmartCleanRefreshRunPlan(board: clean)
            began = SmartCleanRefreshResults.make(clean: clean)
            try await SmartCleanRefreshScene.clean(clean, finishing: shot.state == .done)
        }
        let status = SmartCleanStatus.of(clean)
        let drawn: SmartCleanRefreshDrawn = .make(.of(clean, status: status, ranHere: true), clean: clean, scanStartedAt: Date(), plan: plan, began: began)
        var column = SmartCleanReviewColumn()
        if shot.state == .review {
            // The mock's Review state: Your files' panel, its two largest downloads ticked by hand, so the card and Clean show a part.
            let rows = CleanReviewPanelModel(clean: clean, board: .card(.yourFiles), home: ReviewFixture.home)?.sections.first?.rows ?? []
            for row in rows.prefix(2) where row.showsCheckbox { clean.setTicks(of: [row.id], to: [row.id]) }
            column.review(SmartCleanBoard.reviewID(.yourFiles))
        }
        let reviewing = column.shown(table: drawn.opensReview, phase: clean.phase, cards: drawn.cards)
        let disk = CleanDiskReading(capacity: worst ? SmartCleanBoardShot.worstCapacity : SmartCleanBoardShot.capacity, free: shot.state == .done ? after : before)
        let page = SmartCleanRefreshPage(drawn: drawn, clean: clean, status: status, actions: SmartCleanActions(),
                                         tracker: { SmartCleanRefreshScene.tracker() }, meter: { clean.runMeter },
                                         manual: SmartCleanManual.lines(clean: clean, xcode: .absent), reviewing: reviewing,
                                         notices: SmartCleanRefreshPageRules.showsNotices(state: drawn.state, clean: clean), disk: disk,
                                         panel: { SmartCleanRefreshReviewPanel(shown: reviewing, table: drawn.table, clean: clean, close: {}) })
        // The board's Clean confirmation as `CleanFlowScreen` builds it, before the preview answers (`confirmationBase`), over the board.
        let layout = SmartCleanBoard.make(clean: clean, basis: clean.cachedHeadroomBasis)
        let confirm = shot.state != .confirm ? nil : CleanCardsConfirmation.copy(
            SmartCleanSelectedToClean.confirmationBase(removal: layout.selection, clean: clean),
            scope: SmartCleanRefreshConfirmation.boardScope(removal: layout.selection, clean: clean))
        let shown = page.environment(\.reviewHome, ReviewFixture.home).environment(\.openKeepPath) { _ in }
            .environment(\.smartCleanBoardOpensDetails, shot.details)
            .overlay { if let confirm { ConfirmDialogScene(copy: confirm, covers: true) { _ in } } }
        try await render(shown, size: NSSize(width: shot.window.width - SmartCleanRefreshScene.sidebar, height: shot.window.height), to: url)
        if clean.phase == .executing { clean.cancel() }
        if let confirm { print("Confirm: \(confirm.title) | \(confirm.message.replacingOccurrences(of: "\n", with: " / "))") }
        print("Rendered \(scene.rawValue) (\(drawn.state), board \(page.drawsBoard ? "on" : "off"), \(layout.cards.map(\.id.rawValue)), "
              + "a \(Int(shot.window.width)) × \(Int(shot.window.height)) window beside a 200 pt sidebar) to \(url.path)")
    }
}

private struct SmartCleanBoardShot {
    enum State { case results, review, running, done, confirm }

    /// The Mac a scene scans: the busy fixture; the worst case (every figure twenty times, three groups held by open apps); only a few
    /// small caches; nothing found.
    enum Data {
        case busy, worst, little, none

        func found(_ busy: [FfiCleanCategory]) -> [FfiCleanCategory] {
            switch self {
            case .busy: return busy
            case .none: return []
            case .little:
                return busy.filter { SmartCleanBoardShot.little.contains($0.id) }.map { SmartCleanBoardShot.resized($0, by: 1, over: 100) }
            case .worst:
                return busy.map { category in
                    var category = SmartCleanBoardShot.resized(category, by: 20, over: 1)
                    category = SmartCleanBoardShot.longNamed(category)
                    if let app = SmartCleanBoardShot.held[category.id] {
                        category.candidates = []
                        category.totalBytes = 0
                        category.status = .appRunning(app: app)
                    }
                    return category
                }
            }
        }
    }

    let state: State
    var data = Data.busy
    var window = SmartCleanRefreshScene.reference
    var ticksAll = false
    var details = false

    static let little: Set<String> = ["npm", "user-logs", "browser-caches"]
    static let held = [
        "xcode-previews": "Xcode Beta Release Candidate With A Very Long Marketing Name For Internal Distribution Only (Enterprise Edition)",
        "chat-caches": "Docker Desktop", "jetbrains": "Android Studio", "vscode": "Visual Studio Code - Insiders Edition Nightly",
        "browser-caches": "Google Chrome Canary With Experimental Flags", "user-logs": "Console", "cargo": "RustRover Early Access Program Preview",
    ]
    /// Names past 100 characters, a TB-scale first item and 48,213 items in node_modules (the spec's worst case, AC7).
    static let longName = "Quarterly-Financial-Reconciliation-Archive-Export-Including-Every-Attachment-And-Every-Revision-Of-The-Board-Deck-FINAL-v12-reviewed-by-legal-and-finance"
    static func longNamed(_ category: FfiCleanCategory) -> FfiCleanCategory {
        var category = category
        category.candidates = category.candidates.enumerated().map { index, item in
            var item = item
            if index == 0 { item.path = (item.path as NSString).deletingLastPathComponent + "/" + longName + (item.path as NSString).lastPathComponent }
            return item
        }
        if category.id == "node_modules" || category.id == "node-modules" {
            let template = category.candidates.first
            category.candidates += (category.candidates.count..<48_213).compactMap { number in
                guard var item = template else { return nil }
                item.id = "nm-worst-\(number)"
                item.path = "/Users/sample/Developer/project-\(number)/node_modules"
                item.sizeBytes = 1_000_000 + UInt64(number)
                return item
            }
            category.totalBytes = category.candidates.reduce(0) { $0 + $1.sizeBytes }
        }
        if category.id == "trash" { category.totalBytes = 987_650_000_000_000; if !category.candidates.isEmpty { category.candidates[0].sizeBytes = category.totalBytes } }
        return category
    }
    static let capacity: Int64 = 494_380_000_000
    static let freeBefore: Int64 = 48_380_000_000
    static let freeAfter: Int64 = 96_380_000_000
    /// A 2 TB disk nearly full, then 1.3 TB freed.
    static let worstCapacity: Int64 = 2_000_000_000_000
    static let worstFreeBefore: Int64 = 11_200_000_000
    static let worstFreeAfter: Int64 = 1_301_200_000_000

    static func resized(_ category: FfiCleanCategory, by times: UInt64, over divisor: UInt64) -> FfiCleanCategory {
        var category = category
        category.candidates = category.candidates.map { var item = $0; item.sizeBytes = item.sizeBytes * times / divisor; return item }
        category.totalBytes = category.totalBytes * times / divisor
        return category
    }

    static let all: [Main.SnapshotScene: Self] = [
        .smartCleanBoardResults: Self(state: .results),
        .smartCleanBoardReview: Self(state: .review),
        .smartCleanBoardRunning: Self(state: .running),
        .smartCleanBoardDone: Self(state: .done),
        .smartCleanBoardWorst1024: Self(state: .results, data: .worst, window: SmartCleanRefreshScene.small, ticksAll: true),
        .smartCleanBoardLittle: Self(state: .results, data: .little),
        .smartCleanBoardNone: Self(state: .results, data: .none),
        .smartCleanBoardDetails: Self(state: .results, data: .worst, details: true),
        .smartCleanBoardConfirm: Self(state: .confirm),
        .smartCleanBoardConfirm1024: Self(state: .confirm, data: .worst, window: SmartCleanRefreshScene.small, ticksAll: true),
        .smartCleanBoardNone1024: Self(state: .results, data: .none, window: SmartCleanRefreshScene.small),
    ].merging(Self.worstMatrix) { first, _ in first }

    /// Every state on the worst Mac at both minimum sizes (the break test, AC7).
    static let worstMatrix: [Main.SnapshotScene: Self] = [
        .smartCleanBoardWResults1024: Self(state: .results, data: .worst, window: SmartCleanRefreshScene.small),
        .smartCleanBoardWResults1180: Self(state: .results, data: .worst),
        .smartCleanBoardWReview1024: Self(state: .review, data: .worst, window: SmartCleanRefreshScene.small),
        .smartCleanBoardWReview1180: Self(state: .review, data: .worst),
        .smartCleanBoardWRunning1024: Self(state: .running, data: .worst, window: SmartCleanRefreshScene.small),
        .smartCleanBoardWRunning1180: Self(state: .running, data: .worst),
        .smartCleanBoardWDone1024: Self(state: .done, data: .worst, window: SmartCleanRefreshScene.small),
        .smartCleanBoardWDone1180: Self(state: .done, data: .worst),
        .smartCleanBoardWDoneDetails1024: Self(state: .done, data: .worst, window: SmartCleanRefreshScene.small, details: true),
        .smartCleanBoardWDoneDetails1180: Self(state: .done, data: .worst, details: true),
        .smartCleanBoardWDetails1024: Self(state: .results, data: .worst, window: SmartCleanRefreshScene.small, details: true),
        .smartCleanBoardWDetails1180: Self(state: .results, data: .worst, details: true),
    ]
}
#endif
