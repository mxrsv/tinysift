import SwiftUI
import TinyEngine

/// After a scan: the hero with what is selected and Clean… or Move to Trash…, then every category as one row in a grouped
/// inset per trust section.
struct CleanSelectionView: View {
    let clean: CleanState
    /// Opens the full result of the last run from the hero's Details link.
    var showRunDetails: () -> Void = {}
    @Environment(\.permissions) private var permissions

    var body: some View {
        VStack(spacing: Theme.Space.s3) {
            CleanSelectionHero(clean: clean, showRunDetails: showRunDetails)
            if let permissions, clean.categories.contains(where: { CleanState.isSelectable($0) && CleanCopy.isLowerBound($0) }) {
                PermissionWarning(text: CleanHeroCopy.unreadableBanner, symbol: "questionmark.folder", neutral: true,
                                  action: (title: PermissionCopy.scanWarningAction, run: {
                                      permissions.showGuide(.fullDiskAccess)
                                  }))
            }
            CleanCategoryList(clean: clean)
        }
        // The hero's live union: Rust previews the selection whenever no preview applies (read-only, no disk walk).
        .task(id: clean.needsTotals) { if clean.needsTotals { clean.requestPreview() } }
    }
}

/// "*selected* selected of *movable* you can clean" with the item count as caption, one bar split by section (selected
/// Blue, the rest neutral) and the screen's forward action, which names the amount and goes straight to the confirmation
/// of the previewed selection; a row's › opens the review for one category. A mark (`+` after, `up to` or `about` before) stands by an
/// uncertain size; the section shares, what the selection frees, moves and requests, and the marks' meaning sit in the ⓘ
/// (D7). Only the administrator share (OC8) stays in view, and after a run one result line leads the tile (CL11). A tick
/// crossfades the figures, it never counts them.
private struct CleanSelectionHero: View {
    let clean: CleanState
    let showRunDetails: () -> Void

    var body: some View {
        // One pass over the selection per render: it splits and sorts every selected path.
        let hero = clean.heroFigures
        // Rust's union once previewed (blocks shared inside the selection count once), a plain sum before.
        let split = clean.selectionSplit
        let selected = CleanCopy.byteParts(split.total)
        let nothing = hero.selectedCount == 0
        let title = CleanHeroCopy.buttonLabel(count: hero.selectedCount, split: split)
        // Right after a run the figure is its result, not the empty selection; the first tick brings the selection back.
        let outcome = clean.showsResult ? clean.runSummary : nil
        let result = outcome.flatMap(CleanHeroCopy.resultFigure)
        let shown = result.map { CleanCopy.byteParts($0.bytes) } ?? selected
        let mark = result?.mark ?? CleanSizeMark(split.uncertainty)
        ScreenHero(caption: outcome.map(CleanHeroCopy.resultCaption) ?? CleanHeroCopy.itemCount(hero.selectedCount),
                   symbol: result == nil ? nil : "checkmark.circle",
                   prefix: mark.lead,
                   number: shown.number, unit: shown.unit, trail: mark.trail,
                   suffix: result?.suffix ?? CleanHeroCopy.selectedOf(hero.movableBytes, uncertainty: hero.uncertainty),
                   parts: result != nil ? [] : hero.sections.flatMap { section in
                       [(color: Theme.data, value: Double(section.selectedBytes)),
                        (color: Self.unselected, value: Double(section.movableBytes) - Double(section.selectedBytes))]
                   },
                   label: CleanHeroCopy.spoken(split, movable: hero.movableBytes, uncertainty: hero.uncertainty, count: hero.selectedCount),
                   lead: result == nil ? clean.runSummary.flatMap(resultLine) : nil) {
            InfoButton(title: "Selected to clean", text: CleanHeroCopy.details(hero, split: split))
        } trailing: {
            Button { clean.presentHeroConfirmation() } label: { Text(title) }
                .buttonStyle(ForwardButtonStyle(symbol: split.removesForGood || nothing ? "sparkles" : "trash", tone: Theme.cleanTone)).disabled(!clean.canConfirmPreview).fixedSize()
                .help(CleanHeroCopy.buttonHelp(canReview: clean.canReview, loading: clean.previewLoading, failed: clean.previewFailed))
                .accessibilityHint("Asks you to confirm. Nothing changes until you do.")
        } legend: {
            if let outcome, result != nil {
                Button(action: showRunDetails) { Text(CleanHeroCopy.resultDetails).underline() }
                    .buttonStyle(.handPlain).font(.scaled(.body)).foregroundStyle(Theme.text)
                    .accessibilityLabel("\(CleanHeroCopy.resultLine(outcome) ?? "Result"). \(CleanHeroCopy.resultDetails)")
            }
            if let admin = CleanHeroCopy.adminLine(split) {
                HStack(spacing: 5) {
                    Image(systemName: "lock.fill").font(.icon(.small, weight: .semibold)).accessibilityHidden(true)
                    Text(admin)
                    Spacer(minLength: 0)
                }
                .font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(CleanHeroCopy.adminSpokenLine(split) ?? admin)
            }
        }
    }

    /// What is movable but not selected: neutral, as Storage draws the space outside a folder (5.2:1 on the tile in both
    /// appearances; a faded Blue falls under 3:1).
    private static let unselected = Theme.textMuted

    private func resultLine(_ summary: CleanRunSummary) -> AnyView? {
        guard let line = CleanHeroCopy.resultLine(summary) else { return nil }
        return AnyView(HStack(spacing: Theme.Space.s2) {
            Image(systemName: "checkmark").font(.icon(.small, weight: .semibold)).accessibilityHidden(true)
            Text(line).lineLimit(1)
            Button(action: showRunDetails) { Text(CleanHeroCopy.resultDetails).underline() }
                .buttonStyle(.handPlain).foregroundStyle(Theme.text)
            Spacer(minLength: 0)
        }
        .font(.scaled(.body)).foregroundStyle(Theme.textSecondary))
    }
}
