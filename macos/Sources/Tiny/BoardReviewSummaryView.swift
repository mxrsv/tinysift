import SwiftUI

// The Smart Clean sheet's own blocks around its list (spec 2026-12-13-widget-board, D254 to D257). `BoardReviewSummary.swift` says what they
// hold; `BoardReviewSheet` places them.
//
// Public API
//   BoardReviewSummaryView   the found figure in green, the bar, and one line for the ticked amount
//   BoardReviewCleanedView   what the last clean freed, in the summary's place, with Show Result (D302)
//   BoardReviewGapRow        the groups the scan could not read in full: one row over the list
//   BoardReviewGapGroups     its groups and why, at the head of the list while the row is open
//   BoardReviewEmptyGrid     the groups with nothing to clean, three names across under one heading
//   BoardReviewLockedRow     what TinySift cannot remove: a lock where a tick would be, and its size where the figures end

/// D254, D367: the sheet's figure, with no card, on the sheet's own inset; the bar over the one line that says what is ticked.
struct BoardReviewSummaryView: View {
    let summary: BoardReviewSummary

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                if !summary.lead.isEmpty { quiet(summary.lead) }
                Text(summary.figure).font(Theme.number(.figure)).foregroundStyle(Theme.Look.Board.cleanable).lineLimit(1)
                quiet(BoardReviewSummary.foundWord)
            }
            bar
            // A live list keeps this line while nothing is ticked, so a tick never moves the list.
            if let selected = summary.selected { ticked(selected) }
        }
        .padding(.vertical, Theme.Space.s1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary.spoken)
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
    }

    /// Smart Clean's tile bar (D56), taller: green for what is ticked of all that was found.
    private var bar: some View {
        GeometryReader { geometry in
            let all: [(share: Double, fill: Color)] = [(summary.ticked, Theme.Look.Board.cleanable), (1 - summary.ticked, Theme.Look.Board.free)]
            let parts = all.filter { $0.share > 0 }
            let widths = BoardLayout.segmentWidths(parts.map(\.share), width: geometry.size.width)
            HStack(spacing: BoardLayout.segmentGap) {
                ForEach(Array(zip(parts, widths).enumerated()), id: \.offset) { _, part in
                    Rectangle().fill(part.0.fill).frame(width: part.1)
                }
            }
        }
        .frame(height: BoardLayout.sheetBar)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Look.Board.barRadius))
    }

    /// `● 4.3 GB selected · tools free up to 83 MB more`: the dot says which part of the bar the figure is.
    private func ticked(_ selected: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: BoardLayout.glyphGap) {
            if summary.hasTicks {
                Circle().fill(Theme.Look.Board.cleanable).frame(width: BoardLayout.captionDot, height: BoardLayout.captionDot)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] + BoardLayout.sheetRowLine }
            }
            let words = Text(selected).fontWeight(summary.hasTicks ? TypeScale.Weight.value.font : nil)
                .foregroundStyle(summary.hasTicks ? Theme.Look.Board.value : Theme.Look.Board.caption)
            let rest = summary.rest.map { " · \($0)" }.joined()
            Text("\(words)\(Text(verbatim: rest).foregroundStyle(Theme.Look.Board.caption))")
                .font(.scaled(.body)).numerals().fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// D302: after a clean the sheet leads with what it freed, then what is left.
struct BoardReviewCleanedView: View {
    let cleaned: BoardReviewCleaned
    /// What is left to clean, with no figure of its own over the list; nil when nothing is.
    let left: String?
    let showResult: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(spacing: Theme.Space.s3) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Text(cleaned.figure).font(Theme.number(.figure))
                        .foregroundStyle(cleaned.isCleanable ? Theme.Look.Board.cleanable : Theme.Look.Board.value).lineLimit(1)
                    Text(cleaned.word).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(cleaned.spoken)
                Spacer(minLength: Theme.Space.s3)
                BoardSheetButton(title: BoardResult.showResult, action: showResult)
            }
            if let rest = cleaned.rest { line(rest).accessibilityHidden(true) }
            if let left { line("\(left) still here") }
        }
        .padding(.vertical, Theme.Space.s1)
    }

    private func line(_ text: String) -> some View {
        Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).numerals().fixedSize(horizontal: false, vertical: true)
    }
}

/// D255: one row, in the Result sheet's Stayed recipe (`BoardStayedRowView`), for every group the scan could not read in full.
struct BoardReviewGapRow: View {
    let gap: BoardReviewGap
    let access: UnreadAccess
    let open: Bool
    let disclose: () -> Void
    let allow: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                .frame(width: BoardLayout.sheetTick).accessibilityHidden(true)
            Text(gap.sentence).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s3)
            if gap.accessHelps, access.offersReview {
                BoardRowButton(title: PermissionCopy.allowFullDisk, action: allow).help(PermissionCopy.reviewHelp)
            }
            BoardSheetButton(symbol: open ? "chevron.down" : "chevron.right", label: Self.discloseLabel(open: open),
                             size: BoardLayout.rowButton, filled: false, action: disclose)
                .help(Self.discloseLabel(open: open))
                .accessibilityValue(open ? "expanded" : "collapsed")
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, Theme.Space.s1)
        .frame(minHeight: BoardLayout.sheetRow)
        // Open, it and its groups are one card, cut by the list's edge.
        .background(hovering ? Theme.Look.Board.rowHover : Theme.Look.Board.row, in: UnevenRoundedRectangle(cornerRadii: .init(
            topLeading: Theme.Look.Board.rowRadius, bottomLeading: open ? 0 : Theme.Look.Board.rowRadius,
            bottomTrailing: open ? 0 : Theme.Look.Board.rowRadius, topTrailing: Theme.Look.Board.rowRadius)))
        .boardRowOpens(disclose)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
    }

    static func discloseLabel(open: Bool) -> String { open ? "Hide the groups" : "Show the groups" }
}

/// The opened warning row's groups: a 1 pt rule, then a 28 pt line for each with its reason.
struct BoardReviewGapGroups: View {
    let groups: [BoardReviewGap.Group]

    /// Where a group's symbol starts: under the sentence, after the tick column and its gap.
    private static var lead: CGFloat { BoardLayout.sheetRowInset + BoardLayout.sheetTick + BoardLayout.sheetRowSpace }
    /// Where a group's reason ends: before the chevron and its gap, as the figures do.
    private static var trail: CGFloat { BoardLayout.sheetRowInset + BoardLayout.rowButton + BoardLayout.sheetRowSpace }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(groups) { group in groupLine(group) }
            }
            .padding(.vertical, Theme.Space.s1)
        }
        .background(Theme.Look.Board.row, in: UnevenRoundedRectangle(bottomLeadingRadius: Theme.Look.Board.rowRadius,
                                                                    bottomTrailingRadius: Theme.Look.Board.rowRadius))
        .transition(.opacity)
        .accessibilityElement(children: .contain)
    }

    private func groupLine(_ group: BoardReviewGap.Group) -> some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            Image(systemName: SmartCleanGroupSymbol.of(group.id)).font(.icon(.small)).foregroundStyle(Theme.Look.Board.caption)
                .frame(width: BoardLayout.glyph, height: BoardLayout.glyph).accessibilityHidden(true)
            Text(group.name).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).layoutPriority(1)
            Spacer(minLength: Theme.Space.s3)
            // An app's name may be any length.
            Text(group.cause.reason).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).mayCutOff()
        }
        .padding(.leading, Self.lead).padding(.trailing, Self.trail)
        .frame(minHeight: BoardLayout.sheetItemRow)
        .accessibilityElement(children: .contain)
    }
}

/// D256: one reason's groups, every name visible.
struct BoardReviewEmptyGrid: View {
    let groups: [BoardReviewEmptySection.Group]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: BoardLayout.sheetNameColumn), spacing: 0, alignment: .leading)], alignment: .leading,
                  spacing: 0) {
            ForEach(groups) { group in
                HStack(spacing: BoardLayout.gap) {
                    Image(systemName: SmartCleanGroupSymbol.of(group.id)).font(.icon(.small)).foregroundStyle(Theme.Look.Board.caption)
                        .frame(width: BoardLayout.sheetTick, height: BoardLayout.glyph).accessibilityHidden(true)
                    Text(group.name).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).lineLimit(1)
                }
                .frame(minHeight: BoardLayout.sheetNameRow)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
    }
}

/// D257: a group TinySift cannot remove, on the rows' own columns.
struct BoardReviewLockedRow: View {
    let line: SmartCleanManualLine
    let action: () -> Void

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            Image(systemName: "lock").font(.icon(.small)).foregroundStyle(Theme.Look.Board.caption)
                .frame(width: BoardLayout.sheetTick).accessibilityHidden(true)
            Image(systemName: SmartCleanGroupSymbol.of(manual: line.id)).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
                .frame(width: BoardLayout.glyph, height: BoardLayout.glyph).accessibilityHidden(true)
            BoardRowSentence(name: line.name, sentence: line.sentence).frame(maxWidth: .infinity, alignment: .leading)
            BoardRowButton(title: line.actionTitle, action: action)
            Text(line.size).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1).fixedSize()
            // The groups' chevron column, empty: the size ends where the figures do.
            Color.clear.frame(width: BoardLayout.rowButton, height: 1)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, Theme.Space.s1)
        .frame(minHeight: BoardLayout.sheetRow)
        .boardRowFace()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(line.spoken)
    }
}
