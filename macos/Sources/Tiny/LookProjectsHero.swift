import SwiftUI
import TinyEngine

// The Projects page's hero (spec 2026-12-04-projects-page D10, D12; mock `clean-action`): what Clean takes (or what it just took),
// the picked count, the strip with its legend, and the page's one action, `Clean <size>…`, at the right of the figure row with its trash
// glyph in the page's tile. Scrolled away, it folds into one line (figure, strip, button) that sticks to the page's top, as Duplicates'.
// Every figure is `ProjectsModel.Totals`, so the hero, the strip, the sidebar mark and the button add up the same ticked folders.
//
// Public API
//   LookProjectsHero(projects:totals:folded:clean:)   the hero, or folded, the one line that sticks to the page's top

struct LookProjectsHero: View {
    let projects: ProjectsState
    let totals: ProjectsModel.Totals
    let folded: Bool
    let clean: () -> Void

    var body: some View {
        if folded { foldedLine } else { full }
    }

    private var cleanedBytes: UInt64? { projects.cleanedBytes }
    private var bytes: UInt64 { cleanedBytes ?? totals.pickedBytes }
    private var figure: CleanFigure { CleanFigure(bytes: bytes) }
    /// `<picked> of <cleanable> projects · <k> worktrees`; with only worktrees ticked just `<k> worktrees` (mock).
    private var count: String {
        let worktrees = totals.pickedWorktrees == 1 ? "1 worktree" : "\(totals.pickedWorktrees) worktrees"
        let projects = "\(totals.pickedProjects) of \(totals.cleanableProjects) projects"
        if totals.pickedWorktrees == 0 { return projects }
        return totals.pickedProjects == 0 ? worktrees : "\(projects) · \(worktrees)"
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            HStack(alignment: .center, spacing: Theme.Space.s4) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(cleanedBytes == nil ? "Ready to clean" : "Cleaned").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                        Text(figure.value).font(.scaled(.hero, .title)).numerals().lineLimit(1)
                        Text(figure.unit).font(.scaled(.heading, .title)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
                        Text(count).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).padding(.leading, Theme.Space.s1)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(cleanedBytes == nil ? "Ready to clean" : "Cleaned"), \(CleanFigure.sizeText(bytes)), \(count)")
                Spacer(minLength: Theme.Space.s3)
                button
            }
            strip.frame(height: Theme.LookSize.rowBar * 2)
            legend
        }
        .padding(.leading, Theme.Space.s1)
    }

    /// The hero folded into one line that sticks to the page's top: the figure, the strip and the button.
    private var foldedLine: some View {
        HStack(spacing: Theme.Space.s4) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                Text(figure.value).font(.scaled(.title, .title)).numerals().lineLimit(1)
                Text(figure.unit).font(.scaled(.base, .title)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
            }
            strip.frame(height: Theme.LookSize.rowBar).frame(maxWidth: .infinity)
            button
        }
        .frame(height: DuplicatesMetrics.foldedLine)
        .padding(.horizontal, LookFrame.side)
        .lookSurface(.panel(.sticky), in: Rectangle())
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.Look.border).frame(height: 1) }
        .padding(.horizontal, -LookFrame.side)
    }

    /// `Clean <size>…` with its trash glyph in the page's tile (DESIGN.md); `Cleaning…` and off while the run goes; nothing before there is
    /// something to clean.
    @ViewBuilder private var button: some View {
        if totals.cleanableProjects > 0 || totals.pickedWorktrees > 0 {
            let held = projects.cleanHeld
            let title = projects.cleaning ? "Cleaning…" : "Clean \(CleanFigure.sizeText(totals.pickedBytes))…"
            LookHeroForwardButton(title: title, symbol: "trash", enabled: held == nil && !projects.cleaning,
                                  help: projects.cleaning ? "Cleaning" : held, tile: Theme.Look.pageTile(.projects), folded: folded, action: clean)
        }
    }

    // MARK: The strip and its legend

    private var strip: some View {
        let whole = Double(max(1, totals.pickedBytes + totals.staysBytes))
        return LookStackedBar(segments: [
            .init(name: "Clean takes", value: CleanFigure.sizeText(totals.pickedBytes), share: Double(totals.pickedBytes) / whole, color: Theme.Look.action),
            .init(name: "Stays", value: CleanFigure.sizeText(totals.staysBytes), share: Double(totals.staysBytes) / whole, color: Theme.Look.track)
        ], gap: 2, minimum: 4)
    }

    private var legend: some View {
        HStack(spacing: Theme.Space.s3) {
            item("Clean takes", totals.pickedBytes, Theme.Look.action)
            item("Stays", totals.staysBytes, Theme.Look.track)
        }
    }

    private func item(_ name: String, _ bytes: UInt64, _ color: Color) -> some View {
        HStack(spacing: Theme.Space.s1) {
            Circle().fill(color).frame(width: Theme.LookSize.runDot, height: Theme.LookSize.runDot)
            Text(name).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            Text(CleanFigure.sizeText(bytes)).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.ink).numerals()
        }
        .accessibilityElement(children: .combine)
    }
}
