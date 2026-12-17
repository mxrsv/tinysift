import SwiftUI

/// Done (SC-U70, SC-U71, SC-F61, SC-F62, SC-F70, SC-F71): the green band with `Cleanup
/// Complete` or `Cleanup Stopped`, what was cleaned, Scan Again and Clean for what is ticked now; today's done facts as lines under it
/// (what moved to the Trash with Empty Trash, the causes the run left but in-use, macOS holding part of the space); then the `Left to clean`
/// table with the rules of Results (a row click opens Review, only the tick box ticks, `Review Selected…`). Every word comes from
/// `SmartCleanRefreshDone`.
struct SmartCleanRefreshDoneView: View {
    let done: SmartCleanRefreshDone
    /// Ticks go through `SmartCleanRefreshResults.perform(_:in:openPage:openReview:)`, as on Results.
    let clean: CleanState
    let status: SmartCleanStatus
    var scanBlockedReason: String?
    let actions: SmartCleanActions
    /// The group whose Review panel is open, marked in the table.
    var reviewing: String?
    /// `Review Selected…` (SC-F40), as on Results.
    var reviewSelected: () -> Void = {}
    /// Done just arrived from the run (SC-M05): the band, the lines and the table rise in.
    var enters = false
    /// SC-F71: Empty Trash on the Trash line.
    var emptyTrash: () -> Void = {}
    /// A cause's action on its line (RM2).
    var perform: (CleanFailureGroup.Action) -> Void = { _ in }
    @State private var arrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Causes whose command was copied: their action now reads Scan again (as today's `CleanRunFindings`).
    @State private var copied: Set<String> = []

    static let tableTitle = "Left to clean"
    static let scanAgain = "Scan Again"

    private var cleanInertReason: String? { status.inertReason ?? status.cleanHeldBy }

    var body: some View {
        // Reduce Motion: no rise, whatever the router says (SC-M06).
        let enters = self.enters && !reduceMotion
        let entering = enters && !arrived
        VStack(alignment: .leading, spacing: LookFrame.gap) {
            band.heroRising(entering, after: 0, moves: enters, arrived: arrived)
            ForEach(done.lines) { line in
                SmartCleanRefreshNoteLine(text: line.text, warning: line.warning, action: title(of: line),
                                          blockedReason: line.action == .emptyTrash ? scanBlockedReason : nil) { act(line) }
                    .heroRising(entering, after: 0, moves: enters, arrived: arrived)
            }
            if !done.table.rows.isEmpty {
                SmartCleanRefreshTable(title: Self.tableTitle, results: done.table, clean: clean, reviewing: reviewing, review: actions.review,
                                       openPage: actions.openPage, reviewSelected: reviewSelected, enters: enters)
                    .heroRising(entering, after: SmartCleanRefreshEntrance.tableDelay, moves: enters, arrived: arrived)
                    .frame(maxHeight: .infinity, alignment: .top)
            } else {
                Spacer(minLength: 0)
            }
        }
        .onAppear { arrived = true }
    }

    private var band: some View {
        SmartCleanRefreshBand(minHeight: Self.bandHeight, lit: true) {
            // The green check is a run that reached its end; a stopped one keeps the band's own tile with a stop mark.
            SmartCleanRefreshBandTile(symbol: done.stopped ? "stop.circle" : "checkmark.circle", done: !done.stopped)
        } words: {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(done.title).font(.scaled(.total, .title)).lineLimit(1).truncationMode(.tail)
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                    Text(done.freedText).font(.scaled(.subfigure, .title)).numerals()
                    Text(SmartCleanRefreshDone.cleanedWord).font(.scaled(.label)).foregroundStyle(Theme.Look.ink2)
                }
                .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
        } actions: {
            // Side by side (the mock's `.dbt.row2`); stacked, right-aligned, when the band is too narrow for both on one line.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Space.s2) { scanAgain; cleanLeft }
                VStack(alignment: .trailing, spacing: Theme.Space.s2) { scanAgain; cleanLeft }
            }
        }
    }

    private var scanAgain: some View {
        SmartCleanRefreshButton(title: Self.scanAgain, symbol: "arrow.clockwise", kind: .quiet, size: .run, action: actions.scan)
            .disabled(scanBlockedReason != nil).help(scanBlockedReason ?? "")
    }

    /// `Clean <figure>…` for what is ticked now (HC39); the "…" opens the confirmation.
    private var cleanLeft: some View {
        SmartCleanRefreshButton(title: done.table.band.cleanTitle, size: .run) { actions.cleanRoundButton(done.table.layout.selection) }
            .disabled(!done.table.band.canClean || cleanInertReason != nil).help(cleanInertReason ?? "")
            // Its confirmation's Cancel keeps the Review panel (AC-R6), so its press does not close it.
            .keepsDetailPanelOpen()
    }

    private func title(of line: SmartCleanRefreshDoneLine) -> String? {
        guard let action = line.action else { return nil }
        return copied.contains(line.id) ? CleanFailureGroup.Action.scanAgain.title : action.title
    }

    private func act(_ line: SmartCleanRefreshDoneLine) {
        if copied.contains(line.id) {
            copied.remove(line.id)
            actions.scan()
            return
        }
        switch line.action {
        case .emptyTrash?: emptyTrash()
        case .cause(let action)?:
            if case .copyCommand = action { copied.insert(line.id) }
            perform(action)
        case nil: break
        }
    }

    /// The mock's Done band: 119 pt.
    private static let bandHeight: CGFloat = 119
}
