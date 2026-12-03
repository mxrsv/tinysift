import SwiftUI

/// Cleaning, in place (SC-U60, SC-F60 to SC-F62, SC-M04, SC-U80): the band turned into the
/// run (what is processed so far `of` what was confirmed, a bar, `Cleaning… N of M`, `N%`, and `Stop` where Clean was), and the same
/// table with each group's status, ticks locked. Once the report is in, the router keeps this view while the band settles and the groups
/// the run emptied collapse (`leaving`), then turns to Done. The meter is read here through `meter`, so a progress tick redraws this
/// view, not the page.
struct SmartCleanRefreshCleaningView: View {
    /// The table as it stood when the run began.
    let results: SmartCleanRefreshResults
    /// Read when the run began; nil only if the page could not read it.
    let plan: SmartCleanRefreshRunPlan?
    let meter: () -> CleanRunMeter?
    let clean: CleanState
    let actions: SmartCleanActions
    var leaving: Set<String> = []

    static let stop = "Stop"
    /// How often the band reads the meter's paced level; the bar eases between readings.
    private static let tick: TimeInterval = 0.25
    @Environment(\.windowVisible) private var windowVisible

    var body: some View {
        // Paused while no one can see the window, as the scanning loops (DESIGN.md Motion): the next tick catches up with the meter.
        TimelineView(.animation(minimumInterval: Self.tick, paused: !windowVisible)) { context in
            let run = plan.flatMap { plan in meter().map { SmartCleanRefreshRun(meter: $0, plan: plan, at: context.date) } }
            VStack(alignment: .leading, spacing: LookFrame.gap) {
                SmartCleanRefreshRunBand(run: run, stop: actions.stop)
                SmartCleanRefreshTable(title: SmartCleanRefreshResults.title, results: results, clean: clean, review: { _ in },
                                       running: SmartCleanRefreshTableRun(statuses: run?.statuses ?? [:], footer: run?.footer ?? results.footer,
                                                                          leaving: leaving))
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }
}

/// SC-U60, SC-U80: the run's band (the mock's `.band.clr`): the tile, the figure processed so far over `of <total>`, the bar with
/// `Cleaning… N of M` and `N%` under it, and Stop. When the band is narrower than the mock's 600 pt the bar takes its own row under the
/// figure, Stop staying at the right.
struct SmartCleanRefreshRunBand: View {
    let run: SmartCleanRefreshRun?
    let stop: () -> Void
    @State private var width: CGFloat?

    static let narrowWidth: CGFloat = 600
    private static let barHeight: CGFloat = 10

    var body: some View {
        let narrow = (width ?? .infinity) < Self.narrowWidth
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            HStack(spacing: Theme.Space.s4) {
                SmartCleanRefreshBandTile(symbol: "trash")
                figure.layoutPriority(1)
                if narrow { Spacer(minLength: Theme.Space.s4) } else { progress.padding(.horizontal, Theme.Space.s2) }
                SmartCleanRefreshButton(title: SmartCleanRefreshCleaningView.stop, kind: .quiet, size: .runStop, action: stop)
            }
            if narrow { progress }
        }
        .smartCleanRefreshBandFrame()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private var figure: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(run?.processedText ?? CleanFigure.amount(0, mark: .exact)).font(.scaled(.hero, .title)).numerals().lineLimit(1)
            Text(run?.ofTotal ?? "").font(.scaled(.heading)).foregroundStyle(Theme.Look.ink2).monospacedDigit().lineLimit(1)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private var progress: some View {
        VStack(spacing: Theme.Space.s2) {
            LookBar(share: run.map(\.level).flatMap { $0 > 0 ? $0 : nil }, height: Self.barHeight)
            HStack(spacing: Theme.Space.s3) {
                Text(run?.line ?? "").foregroundStyle(Theme.Look.ink2)
                Spacer(minLength: 0)
                Text(run.map { "\($0.percent)%" } ?? "").fontWeight(.title).numerals()
            }
            .font(.scaled(.label)).monospacedDigit().lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(run.map { "\($0.line), \($0.percent)%" } ?? "")
    }
}
