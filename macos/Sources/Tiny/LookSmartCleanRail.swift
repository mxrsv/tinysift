import SwiftUI

// Smart Clean's right column in look v2 (LV-S4, LV-S5; owner item 23). Look v2 mock
// `page=smart`: one state card at the column's top, then
// `Scan automatically` last on every state (`ScanAutomaticallyCard`). Idle: the quiet
// `What Smart Clean checks`. Scanning: `Currently checking` (today's card). Results: `TinySift can't remove these for you`. Cleaning:
// `Currently cleaning`, the ticked categories only. Done: `Left to clean` as a quiet card with its ticks, footer and the one `Clean N selected…` forward button,
// then the can't-remove card. The column scrolls when its cards outgrow it.

struct LookSmartCleanRail<Panel: View>: View {
    let page: SmartCleanRefreshPage<Panel>
    /// Done's `Clean N selected…`, the foot of `Left to clean`.
    var forward: LookToolbarPrimary?

    static var byHandTitle: String { "TinySift can’t remove these for you" }
    static var cleaningTitle: String { "Currently cleaning" }
    static var nothingSelected: String { "Nothing selected" }

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: LookFrame.gap) {
                stateCards
                // A folder's page is about that folder: the schedule scans the whole home (folder-scope FS9).
                if page.folder == nil { ScanAutomaticallyCard(lastScan: page.clean.lastScan, scanning: page.clean.phase == .scanning) }
            }
        }
        .scrollIndicators(.never)
    }

    @ViewBuilder private var stateCards: some View {
        switch page.drawn {
        case .idle:
            SmartCleanRailCard(title: SmartCleanRefreshRail.checksTitle, quiet: true) {
                ForEach(CleanCatalog.Screen.allCases, id: \.self) { SmartCleanFamilyTile(family: $0) }
            }
        case .scanning:
            SmartCleanCheckingCard(tracker: page.tracker)
        case .results:
            byHand
        case .cleaning(let results, let plan, _):
            LookSmartCleanCleaningCard(results: results, plan: plan, meter: page.meter)
        case .done(let done):
            if !done.table.rows.isEmpty { notCleaned(done.table) }
            byHand
        }
    }

    @ViewBuilder private var byHand: some View {
        if !page.manual.isEmpty {
            SmartCleanRailCard(title: Self.byHandTitle) {
                ForEach(page.manual) { LookSmartCleanByHandRow(line: $0, actions: page.actions) }
            }
        }
    }

    /// Done's `Left to clean` (owner item 23): the groups still found, each with its tick; its tick box ticks it, a row click opens it.
    private func notCleaned(_ table: SmartCleanRefreshResults) -> some View {
        let locked = CleanReviewPanelModel.lockReason(page.clean) != nil
        let clean = page.clean, review = page.actions.review, openPage = page.actions.openPage
        return SmartCleanRailCard(title: SmartCleanRefreshDoneView.tableTitle, quiet: true, count: "\(table.rows.count)") {
            VStack(spacing: 0) {
                ForEach(table.rows) { row in
                    LookSmartCleanRow(row: row, picked: row.id == page.reviewing?.groupID, locked: locked, compact: true,
                                      review: { SmartCleanRefreshResults.perform(row.click, in: clean, openPage: openPage, openReview: review) },
                                      tick: { SmartCleanRefreshResults.perform(row.tickBox, in: clean, openReview: review) })
                }
                LookSmartCleanFooter(text: table.footer, forward: forward)
            }
        }
    }
}

/// `Currently cleaning` (LV-S4): each ticked category of the run with its mark, `Waiting`, `n of m items` or `Done`, and its figure. Reads
/// the meter itself, so a progress tick redraws this card and not the page.
struct LookSmartCleanCleaningCard: View {
    let results: SmartCleanRefreshResults
    let plan: SmartCleanRefreshRunPlan?
    let meter: () -> CleanRunMeter?
    @Environment(\.windowVisible) private var windowVisible

    var body: some View {
        TimelineView(LookSmartCleanRunSchedule(running: windowVisible)) { context in
            let run = plan.flatMap { plan in meter().map { SmartCleanRefreshRun(meter: $0, plan: plan, at: context.date) } }
            let rows = LookSmartCleanRunRow.rows(results, run: run)
            SmartCleanRailCard(title: LookSmartCleanRail<EmptyView>.cleaningTitle) {
                if rows.isEmpty {
                    Text(LookSmartCleanRail<EmptyView>.nothingSelected).font(.scaled(.base)).foregroundStyle(Theme.Look.ink3)
                } else {
                    ForEach(rows) { row in LookSmartCleanRunRowView(row: row) }
                }
            }
        }
    }
}

private struct LookSmartCleanRunRowView: View {
    let row: LookSmartCleanRunRow

    var body: some View {
        let running = if case .running = row.status { true } else { false }
        HStack(spacing: Theme.Space.s3) {
            SmartCleanRefreshStatusMark(status: row.status.mark)
            // The name alone on the first line, its line and figure under it, as Done's `Left to clean` rows: the rail is too narrow
            // for a name beside the figure.
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name).font(.scaled(.base)).lineLimit(1).truncationMode(.tail)
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Text(row.line).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).monospacedDigit().lineLimit(1)
                    Spacer(minLength: 0)
                    MarkedFigureText(row.figure, mark: row.figureMark, quiet: Theme.Look.ink3).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.ink2).numerals().lineLimit(1).fixedSize()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s2)
        .background(running ? Theme.Look.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .accessibilityElement(children: .combine)
    }
}

/// One item TinySift can't remove (MN1, mock `.cant`): its name and size, why, and its one action; Copy command turns into Scan again once
/// the command is on the pasteboard, as on today's page.
private struct LookSmartCleanByHandRow: View {
    let line: SmartCleanManualLine
    let actions: SmartCleanActions
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(line.name).font(.scaled(.base)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Text(line.size).font(.scaled(.base, .value)).numerals().lineLimit(1).fixedSize()
            }
            Text(line.sentence).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).fixedSize(horizontal: false, vertical: true)
            LookButton(title: copied ? SmartCleanManual.scanAgainTitle : line.actionTitle, leading: leading, action: act).fixedSize()
                .padding(.top, Theme.Space.s1)
        }
        .padding(.vertical, Theme.Space.s2)
        .accessibilityElement(children: .contain).accessibilityLabel(line.spoken)
    }

    private var leading: String? {
        if copied { return "arrow.clockwise" }
        if case .copyCommand = line.action { return "doc.on.doc" }
        return nil
    }

    private func act() {
        if copied {
            copied = false
            actions.scan()
            return
        }
        switch line.action {
        case .getXcode: actions.open(SmartCleanManual.xcodeStoreURL)
        case .copyCommand(let command):
            actions.copy(command)
            copied = true
        }
    }
}
