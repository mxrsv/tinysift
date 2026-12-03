import SwiftUI
import TinyEngine

/// One Headroom screen (Caches & Logs, Developer or Files & Trash), the layout of the approved mock's Developer panel
/// (CR1–CR6, VX1, VX2): the title with Scan again, what Clean frees here, the screen's
/// slice of the disk bar, rows ranked by what their own Clean removes, the report-only sentence, and the round button docked at the
/// bottom centre. Every figure comes from `CleanHeadroomBasis`, the query the control's Clean runs (CR6, AC11). Choosing the screen
/// never scans (NV2). The Review sheet, the Done view and the buy sheet are the integrator's, reached through `hooks`.
///
/// The router builds it with `CleanCardsScreen(screen:clean:actions:navigation:)`; pass `hooks` and the startup `disk` to wire it. The
/// container supplies the 24 pt padding and the panel's canvas, as `ProcessesView` does for every screen.
struct CleanCardsScreen: View {
    let screen: CleanCatalog.Screen
    let clean: CleanState
    let actions: ActionState
    let navigation: CleanCardsNavigation
    var hooks = CleanRowsHooks()
    /// The startup disk; without it the screen reads the volume once per scan or run, never on a timer (AC8).
    var disk: FfiDiskCapacity?
    @Environment(\.permissions) private var permissions
    @State private var cache = CleanRowsCache()
    @State private var revealNote: String?
    @State private var volume: CleanDiskReading?
    /// Keeps a run on the round button until it has filled and checked, as on Smart Clean (RD10).
    @State private var dock = CleanRunDock()

    private var operations: CleanCardsOperations {
        CleanCardsOperations(clean: clean, navigation: navigation, screen: screen, permissions: permissions, hooks: hooks)
    }

    var body: some View {
        let ops = operations
        let adapter = CleanCardsAdapter(clean: clean, screen: screen, busyElsewhere: actions.isRunning)
        let content = cache.content(adapter, disk: CleanDiskReading(disk) ?? volume)
        let scanning = clean.phase == .scanning, cleaning = clean.phase == .executing
        let rows = CleanRowModel.ordered(content.rows, scanning: scanning, previous: navigation.shownOrder[screen] ?? [])
        let scanned = rows.contains { $0.state != .notScanned }
        CleanRowsPage(
            screen: screen, rows: rows, report: content.report, freed: scanned ? content.roundDeletedBytes : nil, freedMark: content.roundMark,
            reading: content.reading,
            round: CleanRoundModel.make(scanning: scanning, cleaning: cleaning, rows: rows, roundBytes: content.roundBytes,
                                        roundMark: content.roundMark, roundItems: content.roundItems),
            progress: scanning ? clean.progress?.fraction ?? 0 : nil,
            roundArcs: CleanRoundRing.arcs(roundBytes: [screen: content.roundBytes]), run: dock.active ? clean.runMeter : nil, runChecked: dock.checked,
            showsScanAgain: scanned && !scanning && !cleaning,
            inertReason: inertReason(scanning: scanning, cleaning: cleaning),
            actions: CleanRowActions(scan: { _ = ops.scan(row: $0) }, review: { ops.review(row: $0) },
                                     clean: { ops.requestClean(row: $0, busy: actions.isRunning) }, allowAccess: { ops.allowAccess(row: $0) }),
            scanAgain: { ops.scanAll() }, pressRound: { press(rows, content, ops) }, reveal: { revealNote = ops.reveal($0) }
        ) {
            notices(adapter, ops)
        }
        .onAppear { ops.syncScope(); refreshVolume(); dock.resume(clean: clean) }
        .onChange(of: clean.phase) { old, new in
            refreshVolume()
            dock.phaseChanged(clean: clean, from: old, to: new)
        }
        .onDisappear { ops.releaseScope() }
    }

    /// What the last run did (CS5), a run in progress, a failed scan, a Finder that could not show a path.
    @ViewBuilder private func notices(_ adapter: CleanCardsAdapter, _ ops: CleanCardsOperations) -> some View {
        let result = adapter.resultLine(in: adapter.screenIDs)
        if result != nil || clean.phase == .executing || clean.error != nil || revealNote != nil {
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                CleanCardsStatusBars(clean: clean, revealNote: revealNote, scanAgain: { ops.scanAll() }, stop: ops.stop)
                if let result { CleanNoticeBar(tone: .result, text: result) }
            }
            .padding(.top, Theme.Space.s3)
        }
    }

    private func inertReason(scanning: Bool, cleaning: Bool) -> String? {
        if scanning { return "Clean is available when the scan finishes." }
        if cleaning { return "Clean is available when the current Clean finishes." }
        return actions.isRunning ? ActionCopy.busy.text : clean.scanElsewhere()
    }

    /// The round button's press, by what it says now (CR5).
    private func press(_ rows: [CleanRowModel], _ content: CleanRowsContent, _ ops: CleanCardsOperations) {
        // A run is on the button: pressing it is Stop while the run goes, and nothing once it has ended (RD7).
        if dock.active {
            if clean.phase == .executing { ops.stop() }
            return
        }
        let round = CleanRoundModel.make(scanning: clean.phase == .scanning, cleaning: clean.phase == .executing, rows: rows,
                                         roundBytes: content.roundBytes, roundMark: content.roundMark, roundItems: content.roundItems)
        switch round.intent {
        case .scan: ops.scanAll()
        case .stop: ops.stop()
        case .clean: ops.requestRoundClean(busy: actions.isRunning)
        case .review(let rowID): ops.review(row: rowID)
        case .cleaning: break
        }
    }

    private func refreshVolume() { if disk == nil { volume = CleanDiskReading.startupVolume() } }
}

/// Keeps what a screen worked out until its inputs change, so a scan's progress ticks and a hover never walk every candidate again
/// (AC8). The screen owns one (`@State`).
@MainActor final class CleanRowsCache {
    private struct Key: Equatable {
        var screen: CleanCatalog.Screen
        var discovery: Int
        var held: Set<String>
        var gone: Set<String>
        var mode: FfiDeleteMode
        var ledger: CleanScopeLedger
        var disk: CleanDiskReading?
    }

    private var kept: (key: Key, content: CleanRowsContent)?

    func content(_ adapter: CleanCardsAdapter, disk: CleanDiskReading?) -> CleanRowsContent {
        let clean = adapter.clean
        // `discoveryVersion` is not observed; reading `discovery` makes the calling view follow a new scan.
        _ = clean.discovery
        let key = Key(screen: adapter.screen, discovery: clean.discoveryVersion, held: clean.protection.heldIDs, gone: adapter.gone,
                      mode: clean.deleteMode, ledger: clean.scopeLedger, disk: disk)
        if let kept, kept.key == key { return kept.content }
        let content = adapter.content(basis: clean.headroomBasis, disk: disk.map { ($0.capacity, $0.free) })
        kept = (key, content)
        return content
    }
}
