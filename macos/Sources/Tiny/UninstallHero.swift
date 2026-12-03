import SwiftUI
import TinyEngine

/// The Apps hero: "*total* in *N* apps", how many run, and one bar of the five largest apps plus the rest. The five are
/// system Blue split by the bar's gaps and named in the legend; the rest is neutral, as Storage draws the space outside
/// a folder. The pointer on a segment or on its legend entry dims the others, so one blue still says which app is which.
/// What Uninstall does sits in the ⓘ.
struct AppsHero: View {
    let figures: HeroFigures.Apps
    /// The index of the part under the pointer: an app of `figures.top`, or `figures.top.count` for the rest.
    @State private var lit: Int?
    @Environment(\.windowCompact) private var compact

    var body: some View {
        let total = CleanCopy.byteParts(figures.totalBytes)
        let suffix = UninstallCopy.inApps(figures.count)
        let others: [(color: Color, value: Double)] = figures.othersCount > 0 ? [(color: Self.rest, value: Double(figures.othersBytes))] : []
        let hints = figures.top.map { hint($0.name, $0.bytes) } + [hint(UninstallCopy.others(figures.othersCount), figures.othersBytes)]
        ScreenHero(caption: "", number: total.number, unit: total.unit, suffix: suffix,
                   parts: figures.top.map { (color: Theme.data, value: Double($0.bytes)) } + others, partHints: hints, lit: $lit,
                   label: "\(CleanCopy.bytes(figures.totalBytes)) \(suffix), \(UninstallCopy.runningCount(figures.runningCount))") {
            InfoButton(title: "Uninstall", text: UninstallCopy.appsRules)
        } legend: {
            if compact {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                          alignment: .leading, spacing: Theme.Space.s2) { legendItems }
            } else {
                HStack(spacing: Theme.Space.s5) { legendItems; Spacer(minLength: 0) }
            }
        }
    }

    @ViewBuilder private var legendItems: some View {
        ForEach(Array(figures.top.enumerated()), id: \.element.id) { index, app in
            legendItem(index, HeroLegendItem(color: Theme.data, label: app.name, value: CleanCopy.bytes(app.bytes)))
        }
        if figures.othersCount > 0 {
            legendItem(figures.top.count, HeroLegendItem(color: Self.rest, label: UninstallCopy.others(figures.othersCount),
                                                         value: CleanCopy.bytes(figures.othersBytes)))
        }
    }

    private func legendItem(_ index: Int, _ item: HeroLegendItem) -> some View {
        item.opacity(lit == nil || lit == index ? 1 : SegmentBar.dimmed)
            .animation(Theme.Motion.quick, value: lit)
            .onHover { SegmentBar.point($lit, at: index, inside: $0) }
    }

    /// A segment's tooltip, in the words Storage's bar uses.
    private func hint(_ name: String, _ bytes: UInt64) -> String { "\(name) · \(CleanCopy.bytes(bytes))" }

    /// Everything outside the named parts: neutral, so Blue stays with what the legend names (5.2:1 on the tile).
    static let rest = Theme.textMuted
}

/// After a run: what the app moved to the Trash, what the run did not move, your data left unticked and what stays in
/// place, from the retained `UninstallPayoff` only. Done dismisses it; Show Details opens the per-path result, read-only.
struct UninstallPayoffHero: View {
    let payoff: UninstallPayoff
    let done: () -> Void
    @State private var details = false
    @Environment(\.windowCompact) private var compact

    var body: some View {
        if let report = payoff.report, let figures = payoff.figures {
            result(report, figures)
                .sheet(isPresented: $details) { UninstallReportView(payoff: payoff, report: report) { details = false } }
        } else {
            Tile {
                VStack(alignment: .leading, spacing: Theme.Space.s3) {
                    TileHeader(title: UninstallCopy.payoffCaption(payoff.appName, figures: nil), symbol: "questionmark.circle") {
                        doneButton
                    }
                    Text(payoff.unknownDetail ?? UninstallCopy.unknownDetail).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func result(_ report: FfiUninstallReport, _ figures: HeroFigures.Uninstall) -> some View {
        let moved = CleanCopy.byteParts(figures.movedBytes)
        return ScreenHero(caption: UninstallCopy.payoffCaption(payoff.appName, figures: figures), number: moved.number, unit: moved.unit,
                          suffix: "moved to the Trash", suffixInfo: (title: "Moved to Trash", text: UninstallCopy.payoffRecovery(report)),
                          parts: [(color: Theme.data, value: Double(figures.movedBytes)),
                                  (color: Theme.warning.lit, value: Double(figures.notMoved.bytes)),
                                  (color: AppsHero.rest, value: Double(figures.unselectedData.bytes))],
                          replay: payoff.id, label: UninstallCopy.payoffSummary(payoff.appName, figures: figures)) {
            if figures.notMoved.count > 0 {
                StatusPill(CleanCopy.notMoved(figures.notMoved.count), symbol: Severity.warning.symbol, tone: Theme.warning)
            }
            Button("Show Details") { details = true }.buttonStyle(PillButtonStyle(tone: .secondary))
                .help("Every item of this run and what happened to it")
            doneButton
        } legend: {
            let layout = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.s2))
                : AnyLayout(HStackLayout(spacing: Theme.Space.s5))
            layout {
                HeroLegendItem(color: Theme.data, label: "Moved", value: UninstallCopy.part(figures.moved))
                if figures.notMoved.count > 0 {
                    HeroLegendItem(color: Theme.warning.lit, label: "Not moved", value: UninstallCopy.part(figures.notMoved))
                }
                if figures.unselectedData.count > 0 {
                    HeroLegendItem(color: AppsHero.rest, label: "Your data, not selected", value: UninstallCopy.part(figures.unselectedData))
                }
                if figures.leftInPlace > 0 {
                    HeroLegendItem(color: nil, label: "Left in place", value: CleanCopy.items(figures.leftInPlace))
                        .help("Shared, unverified or unticked items stay where they are")
                }
                if !compact { Spacer(minLength: 0) }
            }
        }
    }

    private var doneButton: some View {
        Button("Done", action: done).buttonStyle(PillButtonStyle(tone: .secondary))
            .help("Show the installed apps again")
    }
}
