import AppKit
import SwiftUI
import TinyEngine

// Applications (LV-P1, LV-B1, LV-B4, LV-C1 to LV-C4;
// items 34 and 35). Mock, page `apps`: `emptyBox` (a
// state is one icon, a title and its actions in the body) and the summary card's place under the toolbar. `LookAppsPage` draws these, so
// nothing here changes what a state says or does.
//
// Public API
//   LookAppsHero(kind:)               a state that shows no list, as a body hero card (item 34): Apps could not be read, none found,
//                                     Homebrew missing, updates loading or failed, every app current
//   LookUninstallPayoffCard           the last uninstall's result in the summary card's place until its Done (item 35): the figure moved,
//                                     the parts, `Show Details` and `Done` as quiet buttons, `result unknown` as a card with its text

/// The states of Applications that have no list to show. The words, actions and disabled rules are the app's own (`AppsQuietStage`,
/// `HomebrewMissingView`, `CaskListStage`); only the drawing is new: a neutral icon, never the stage's orange glow (LV-C1).
struct LookAppsHero: View {
    enum Kind {
        case readFailed(String, retry: () -> Void)
        case none
        case homebrewMissing(checking: Bool, checkAgain: () -> Void)
        case updatesLoading
        case updatesFailed(String, retry: () -> Void)
        case upToDate
    }

    let kind: Kind

    var body: some View {
        switch kind {
        case .readFailed(let message, let retry):
            LookMessageCard(symbol: "exclamationmark.triangle", tint: Theme.Look.warning, title: "Apps could not be read", text: message,
                            actions: [LookFolderAction(title: CaskCopy.tryAgain, symbol: "arrow.clockwise", perform: retry)]) { EmptyView() }
        case .none:
            LookMessageCard(symbol: AppState.Screen.apps.icon, tint: Theme.Look.ink3, title: "No apps found in /Applications.", actions: []) { EmptyView() }
        case .homebrewMissing(let checking, let checkAgain):
            LookMessageCard(symbol: "arrow.down.to.line", tint: Theme.Look.ink2, title: CaskCopy.missingTitle, text: CaskCopy.missingText,
                            caption: CaskCopy.missingCaption,
                            actions: [LookFolderAction(title: CaskCopy.checkAgain, symbol: "arrow.clockwise", enabled: !checking, perform: checkAgain),
                                      LookFolderAction(title: CaskCopy.openBrewSite, symbol: "arrow.up.right.square", help: "Open brew.sh in your browser") {
                                          NSWorkspace.shared.open(Self.brewSite)
                                      }]) { EmptyView() }
        case .updatesLoading:
            LookMessageCard(symbol: "arrow.down.circle", tint: Theme.Look.ink3, title: CaskCopy.listLoadingTitle(.updates), caption: CaskCopy.listLoadingCaption,
                            actions: []) {
                ProgressView().controlSize(.small).accessibilityLabel(CaskCopy.homebrewWorking)
            }
        case .updatesFailed(let message, let retry):
            LookMessageCard(symbol: "exclamationmark.triangle", tint: Theme.Look.warning, title: CaskCopy.listFailedTitle(.updates), text: message,
                            actions: [LookFolderAction(title: CaskCopy.tryAgain, symbol: "arrow.clockwise", perform: retry)]) { EmptyView() }
        case .upToDate:
            // The list is what Homebrew tracks, so the card says no more than that (functions contradiction C5).
            LookMessageCard(symbol: "checkmark.circle", tint: Theme.Look.ok, title: "Every app Homebrew installed is up to date.", actions: []) { EmptyView() }
        }
    }

    private static let brewSite = URL(string: "https://brew.sh")!
}

/// After an uninstall: what the app moved to the Trash, what the run did not move and your data left unticked, from the retained
/// `UninstallPayoff` only, in the place the summary card holds (item 35). `Show Details` opens the per-path result, read only; `Done`
/// dismisses the payoff and the summary comes back. A run whose result is unknown says so, with the app's text.
struct LookUninstallPayoffCard: View {
    let payoff: UninstallPayoff
    let done: () -> Void
    @State private var details = false
    @State private var lit: String?

    var body: some View {
        Group {
            if let report = payoff.report, let figures = payoff.figures {
                result(report, figures)
                    .sheet(isPresented: $details) { UninstallReportView(payoff: payoff, report: report) { details = false } }
            } else {
                unknown
            }
        }
        .padding(.vertical, Theme.Space.s3).padding(.horizontal, Theme.Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lookCard()
    }

    private func result(_ report: FfiUninstallReport, _ figures: HeroFigures.Uninstall) -> some View {
        let segments = Self.segments(figures)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s2) {
                Text(UninstallCopy.payoffCaption(payoff.appName, figures: figures)).font(.scaled(.lead, .title)).lineLimit(1)
                Spacer(minLength: 0)
                if figures.notMoved.count > 0 {
                    HStack(spacing: Theme.Space.s1) {
                        Image(systemName: "exclamationmark.triangle").font(.icon(.small)).foregroundStyle(Theme.Look.warning).accessibilityHidden(true)
                        Text(CleanCopy.notMoved(figures.notMoved.count)).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.ink2)
                    }
                }
                LookButton(title: "Show Details", height: Theme.LookSize.cardButton) { details = true }
                    .help("Every item of this run and what happened to it")
                LookButton(title: "Done", height: Theme.LookSize.cardButton, action: done).help("Show the installed apps again")
            }
            .frame(minHeight: Theme.LookSize.cardButton)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(CleanCopy.bytes(figures.movedBytes)).font(.scaled(.figure, .title)).numerals()
                Text("moved to the Trash").font(.scaled(.label)).foregroundStyle(Theme.Look.ink2)
            }
            .padding(.top, Theme.Space.s1)
            Group {
                if segments.isEmpty {
                    RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.Look.track)
                } else {
                    LookStackedBar(segments: segments, lit: $lit, gap: LookSteppedBar.gap, minimum: LookSteppedBar.minimum)
                }
            }
            .frame(height: Theme.LookSize.storageBar).padding(.top, Theme.Space.s2)
            LookLegend(items: Self.legend(figures), packed: true, lit: $lit).padding(.top, Theme.Space.s2)
            Text(UninstallCopy.payoffRecovery(report)).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                .fixedSize(horizontal: false, vertical: true).padding(.top, Theme.Space.s2)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(UninstallCopy.payoffSummary(payoff.appName, figures: figures))
    }

    private var unknown: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: "exclamationmark.triangle").font(.icon(.medium)).foregroundStyle(Theme.Look.warning).accessibilityHidden(true)
                Text(UninstallCopy.payoffCaption(payoff.appName, figures: nil)).font(.scaled(.lead, .title)).lineLimit(1)
                Spacer(minLength: 0)
                LookButton(title: "Done", height: Theme.LookSize.cardButton, action: done).help("Show the installed apps again")
            }
            Text(payoff.unknownDetail ?? UninstallCopy.unknownDetail).font(.scaled(.base)).foregroundStyle(Theme.Look.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Parts

    /// The run's parts as steps of Storage's tone (LV-C2: parts of one whole are steps of one tone; an orange part would be a data mark
    /// in a state colour, LV-C4); what the run left unticked is the remainder. Each part has bytes to show, as the figures count them.
    static func segments(_ figures: HeroFigures.Uninstall) -> [LookStackedBar.Segment] {
        let parts: [(name: String, bytes: UInt64, color: Color)] = [
            (moved, figures.movedBytes, Theme.Look.part(0, of: .storage)),
            (notMoved, figures.notMoved.bytes, Theme.Look.part(2, of: .storage)),
            (unselected, figures.unselectedData.bytes, Theme.Look.idle),
        ]
        let total = parts.reduce(0.0) { $0 + Double($1.bytes) }
        guard total > 0 else { return [] }
        return parts.filter { $0.bytes > 0 }.map {
            LookStackedBar.Segment(name: $0.name, value: CleanCopy.bytes($0.bytes), share: Double($0.bytes) / total, color: $0.color)
        }
    }

    /// The legend as the old payoff's: Moved always, the others when the run has any; `Left in place` has no mark.
    static func legend(_ figures: HeroFigures.Uninstall) -> [LookLegend.Item] {
        var items = [LookLegend.Item(name: moved, value: UninstallCopy.part(figures.moved), color: Theme.Look.part(0, of: .storage))]
        if figures.notMoved.count > 0 {
            items.append(LookLegend.Item(name: notMoved, value: UninstallCopy.part(figures.notMoved),
                                         color: Theme.Look.part(2, of: .storage)))
        }
        if figures.unselectedData.count > 0 {
            items.append(LookLegend.Item(name: unselected, value: UninstallCopy.part(figures.unselectedData), color: Theme.Look.idle))
        }
        if figures.leftInPlace > 0 {
            items.append(LookLegend.Item(name: "Left in place", value: CleanCopy.items(figures.leftInPlace), color: .clear))
        }
        return items
    }

    private static let moved = "Moved", notMoved = "Not moved", unselected = "Your data, not selected"
}
