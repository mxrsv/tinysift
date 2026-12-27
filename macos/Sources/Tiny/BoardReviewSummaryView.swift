import SwiftUI

// The Smart Clean sheet's own blocks around its list (spec 2026-12-13-widget-board, D254 to D257). `BoardReviewSummary.swift` says what they
// hold; `BoardReviewSheet` places them.
//
// Public API
//   BoardReviewSummaryView   the found figure in green, the ticked amount, the bar and the confirmation's split
//   BoardReviewCleanedView   what the last clean freed, in the summary's place, with Show Result (D295)
//   BoardReviewGapRow        the groups the scan could not read in full: one row over the list
//   BoardReviewGapGroups     its groups and why, at the head of the list while the row is open
//   BoardReviewEmptyGrid     the groups with nothing to clean, three names across under one heading
//   BoardReviewLockedRow     what TinySift cannot remove: a lock where a tick would be, and its size where the figures end

/// D254: the sheet's figure, with no card, on the sheet's own inset.
struct BoardReviewSummaryView: View {
    let summary: BoardReviewSummary

    var body: some View {
        VStack(alignment: .leading, spacing: BoardLayout.gap) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                if !summary.lead.isEmpty { quiet(summary.lead) }
                Text(summary.figure).font(Theme.number(.hero)).foregroundStyle(Theme.Look.Board.cleanable).lineLimit(1)
                quiet(BoardReviewSummary.foundWord)
                Spacer(minLength: Theme.Space.s3)
                if let selected = summary.selected {
                    Text(selected).font(.scaled(.body, .value)).numerals().lineLimit(1)
                        .foregroundStyle(summary.hasTicks ? Theme.Look.Board.value : Theme.Look.Board.caption)
                }
            }
            bar
            // A live list keeps the split's line while nothing is ticked, so a tick never moves the list.
            if summary.selected != nil {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
                    split
                    Spacer(minLength: Theme.Space.s3)
                    if let more = summary.more {
                        Text(more).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).numerals()
                            .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.vertical, Theme.Space.s1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([summary.spoken, summary.more].compactMap { $0 }.joined(separator: ", "))
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
    }

    /// Smart Clean's tile bar (D56), taller and by group: a part's green is its ticked share.
    private var bar: some View {
        GeometryReader { geometry in
            let widths = BoardLayout.segmentWidths(summary.parts.map(\.share), width: geometry.size.width)
            HStack(spacing: BoardLayout.segmentGap) {
                ForEach(Array(zip(summary.parts, widths)), id: \.0.id) { part, width in
                    Rectangle().fill(Theme.Look.Board.free)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Theme.Look.Board.cleanable).frame(width: width * part.ticked)
                        }
                        .frame(width: width)
                }
            }
        }
        .frame(height: BoardLayout.sheetBar)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Look.Board.barRadius))
    }

    private var split: some View {
        let line = summary.split.enumerated().reduce(Text(verbatim: " ")) { line, part in
            let words = Text(part.element.words).foregroundStyle(Theme.Look.Board.caption)
            let figure = Text(part.element.figure).fontWeight(.value).numerals().foregroundStyle(Theme.Look.Board.value)
            let amount = part.element.figure.isEmpty ? words : Text("\(words) \(figure)")
            return part.offset == 0 ? amount : Text("\(line)\(Text(verbatim: "  ·  ").foregroundStyle(Theme.Look.Board.caption))\(amount)")
        }
        return line.font(.scaled(.body)).fixedSize(horizontal: false, vertical: true)
    }
}

/// D295: after a clean the sheet leads with what it freed; what is left is counted over the list.
struct BoardReviewCleanedView: View {
    let cleaned: BoardReviewCleaned
    /// What is left, where no Select all line says it.
    let left: String?
    /// `2.8 GB more if you quit Google Chrome`.
    let more: String?
    let showResult: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: BoardLayout.gap) {
            HStack(spacing: Theme.Space.s3) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Text(cleaned.figure).font(Theme.number(.hero))
                        .foregroundStyle(cleaned.isCleanable ? Theme.Look.Board.cleanable : Theme.Look.Board.value).lineLimit(1)
                    Text(cleaned.word).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(cleaned.spoken)
                Spacer(minLength: Theme.Space.s3)
                BoardSheetButton(title: BoardResult.showResult, action: showResult)
            }
            if let rest = cleaned.rest { line(rest).accessibilityHidden(true) }
            if let left { line("\(left) \(BoardReview.stillHere)") }
            if let more { line(more) }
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
    /// Why a scan cannot start now.
    let locked: String?
    let open: Bool
    let disclose: () -> Void
    let allow: () -> Void
    let scanAgain: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                .frame(width: LookTickBox.side).accessibilityHidden(true)
            Text(gap.sentence).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s3)
            if gap.heldOnly {
                BoardReviewHeldAction(apps: gap.heldApps, face: .sheet, locked: locked, scanAgain: scanAgain)
            } else {
                if gap.accessHelps, access.offersReview {
                    BoardSheetButton(title: PermissionCopy.allowFullDisk, action: allow).help(PermissionCopy.reviewHelp)
                }
                BoardSheetButton(symbol: open ? "chevron.down" : "chevron.right", label: Self.discloseLabel(open: open),
                                 size: BoardLayout.rowButton, action: disclose)
                    .help(Self.discloseLabel(open: open))
                    .accessibilityValue(open ? "expanded" : "collapsed")
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, Theme.Space.s2)
        .frame(minHeight: BoardLayout.sheetRow)
        // Open, it and its groups are one card, cut by the list's edge.
        .background(Theme.Look.Board.row, in: UnevenRoundedRectangle(cornerRadii: .init(
            topLeading: Theme.Look.Board.rowRadius, bottomLeading: open ? 0 : Theme.Look.Board.rowRadius,
            bottomTrailing: open ? 0 : Theme.Look.Board.rowRadius, topTrailing: Theme.Look.Board.rowRadius)))
        .accessibilityElement(children: .contain)
    }

    static func discloseLabel(open: Bool) -> String { open ? "Hide the groups" : "Show the groups" }
}

/// The opened warning row's groups: a 1 pt rule, then a 36 pt line for each with its reason.
struct BoardReviewGapGroups: View {
    let groups: [BoardReviewGap.Group]
    let locked: String?
    let scanAgain: () -> Void

    /// Where a group's symbol starts: under the sentence, after the tick column and its gap.
    private static var lead: CGFloat { BoardLayout.sheetRowInset + LookTickBox.side + Theme.Space.s3 }
    /// Where a group's reason ends: before the chevron and its gap, as the figures do.
    private static var trail: CGFloat { BoardLayout.sheetRowInset + BoardLayout.rowButton + Theme.Space.s3 }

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
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: SmartCleanGroupSymbol.of(group.id)).font(.icon(.small)).foregroundStyle(Theme.Look.Board.caption)
                .frame(width: BoardLayout.glyph, height: BoardLayout.glyph).accessibilityHidden(true)
            Text(group.name).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).layoutPriority(1)
            Spacer(minLength: Theme.Space.s3)
            // An app's name may be any length.
            Text(group.cause.reason).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).mayCutOff()
            if case .held(let app, let process) = group.cause {
                BoardReviewHeldAction(apps: [(app, process)], face: .line, locked: locked, scanAgain: scanAgain)
            }
        }
        .padding(.leading, Self.lead).padding(.trailing, Self.trail)
        .frame(minHeight: BoardLayout.sheetItemRow)
        .accessibilityElement(children: .contain)
    }
}

/// What a held group's line does: Quit, which scans again once the apps are gone, where every one is an app TinySift can quit
/// (`SmartCleanHeldQuitRules`); Scan Again otherwise, for a command-line tool the person ends.
private struct BoardReviewHeldAction: View {
    let apps: [(app: String, process: String)]
    let face: SmartCleanHeldQuitButton.Face
    let locked: String?
    let scanAgain: () -> Void
    @Environment(\.smartCleanHeldQuit) private var held

    var body: some View {
        // An item line's button does not dim itself (`BoardRowButton`).
        action.opacity(face == .line && locked != nil ? Theme.Look.Board.dimmed : 1)
    }

    @ViewBuilder private var action: some View {
        let processes = apps.map(\.process)
        if let held, SmartCleanHeldQuitRules.groups(named: processes, in: held.groups()) != nil {
            SmartCleanHeldQuitButton(processes: processes, names: apps.map(\.app), blockedReason: locked, rescan: scanAgain, face: face)
        } else {
            Group {
                if face == .line {
                    BoardRowButton(title: BoardReview.scanAgain, action: scanAgain)
                } else {
                    BoardSheetButton(title: BoardReview.scanAgain, action: scanAgain)
                }
            }
            .disabled(locked != nil).help(locked ?? "")
        }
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
                        .frame(width: LookTickBox.side, height: BoardLayout.glyph).accessibilityHidden(true)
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
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: "lock").font(.icon(.small)).foregroundStyle(Theme.Look.Board.caption)
                .frame(width: LookTickBox.side).accessibilityHidden(true)
            Image(systemName: SmartCleanGroupSymbol.of(manual: line.id)).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
                .frame(width: BoardLayout.glyph, height: BoardLayout.glyph).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(line.name).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                Text(line.sentence).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Theme.Space.s3)
            BoardSheetButton(title: line.actionTitle, action: action)
            Text(line.size).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1).fixedSize()
                .padding(.leading, Theme.Space.s2)
            // The groups' chevron column, empty: the size ends where the figures do.
            Color.clear.frame(width: BoardLayout.rowButton, height: 1)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, Theme.Space.s2)
        .frame(minHeight: BoardLayout.sheetRow)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(line.spoken)
    }
}
