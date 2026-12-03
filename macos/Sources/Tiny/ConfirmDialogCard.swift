import AppKit
import SwiftUI

/// What `ConfirmDialogPanel` shows: over a host, the card centred on the scrim; alone, the card with room for its shadow.
struct ConfirmDialogScene: View {
    private static let standaloneMargin: CGFloat = 32
    let copy: ConfirmationCopy
    let covers: Bool
    let respond: @MainActor (ConfirmResponse) -> Void

    var body: some View {
        if covers {
            ZStack {
                Theme.scrim.accessibilityHidden(true)
                ConfirmDialogCard(copy: copy, respond: respond)
            }
        } else {
            ConfirmDialogCard(copy: copy, respond: respond).padding(Self.standaloneMargin)
        }
    }
}

/// The confirmation card: the app icon, a short title, a line or two of consequence, then Cancel and the action side by
/// side (`DialogButtonRow`). Cancel is quiet; the action carries the colour, red when it cannot be undone.
struct ConfirmDialogCard: View {
    static let width: CGFloat = 280
    let copy: ConfirmationCopy
    let respond: @MainActor (ConfirmResponse) -> Void

    var body: some View {
        if let list = copy.list {
            ConfirmDialogListCard(copy: copy, list: list, respond: respond)
        } else {
            standard
        }
    }

    private var standard: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.dialog)
        return VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64).accessibilityHidden(true)
            Text(copy.title).font(.scaled(.lead, .title, today: .bold, lookV2: false)).padding(.top, Theme.Space.s3)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(copy.message).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).padding(.top, 6)
                .fixedSize(horizontal: false, vertical: true)
            if let detail = copy.detail {
                let field = RoundedRectangle(cornerRadius: Theme.Radius.control)
                Text(detail).font(.scaled(.caption, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                    .textSelection(.enabled).help(detail)
                    .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 28)
                    .background(Theme.Soft.field, in: field).overlay(field.strokeBorder(Theme.Hairline.border))
                    .padding(.top, Theme.Space.s3)
            }
            DialogButtonRow(spacing: Theme.Space.s2) {
                Button(copy.cancelLabel) { respond(.cancel) }.buttonStyle(DialogButtonStyle(tone: .quiet))
                Button(copy.confirmLabel) { respond(.confirm) }
                    .buttonStyle(DialogButtonStyle(tone: copy.isDestructive ? .destructive : .primary))
            }
            .padding(.top, 14)
        }
        .multilineTextAlignment(.center)
        .padding(Theme.Space.s5).frame(width: Self.width)
        // Out of look v2's scope (spec section 7): its controls stay glass on Liquid Glass.
        .environment(\.lookGlassControls, true)
        .lookSurface(.floating(.deep), in: shape)
        .lookCastShadow(radius: 24, y: 12)
        .accessibilityElement(children: .contain).accessibilityLabel(copy.title).accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { respond(.cancel) }
    }
}

/// The list form, Smart Clean's board's only (R9, D14; mock `confirmDialog`): Clean's own
/// figure as the title, one row per ticked card (its symbol in its tone, name, consequence, figure), the row that cannot be undone first
/// and bold with the orange triangle, one quiet line when the Trash is emptied, then Cancel and Clean at their own width on the right.
/// Cancel takes Return and Escape (`ConfirmDialogPanel`).
struct ConfirmDialogListCard: View {
    let copy: ConfirmationCopy
    let list: SmartCleanBoardConfirmation.List
    let respond: @MainActor (ConfirmResponse) -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.group)
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            Text(copy.title).font(.scaled(.subfigure, .title)).foregroundStyle(Theme.Look.ink).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(list.rows.enumerated()), id: \.offset) { _, row in rowView(row) }
            }
            if let note = list.note {
                Text(note).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.ink3).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Theme.Space.s2) {
                Spacer(minLength: 0)
                Button(copy.cancelLabel) { respond(.cancel) }.buttonStyle(DialogButtonStyle(tone: .quiet, fills: false))
                Button(copy.confirmLabel) { respond(.confirm) }
                    .buttonStyle(DialogButtonStyle(tone: copy.isDestructive ? .destructive : .primary, fills: false))
            }
            .padding(.top, Theme.Space.s1)
        }
        .padding(Theme.Space.s5).frame(width: Theme.LookSize.confirmList)
        .environment(\.lookGlassControls, true)
        .lookSurface(.floating(.deep), in: shape)
        .lookCastShadow(radius: 24, y: 12)
        .accessibilityElement(children: .contain).accessibilityLabel(copy.title).accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { respond(.cancel) }
    }

    private func rowView(_ row: SmartCleanBoardConfirmation.Row) -> some View {
        let weight: TypeScale.Weight = row.cannotBeUndone ? .title : .value
        return HStack(spacing: Theme.Space.s2) {
            mark(row).frame(width: Theme.LookSize.logo)
            Text(row.name).font(.scaled(.label, weight)).foregroundStyle(Theme.Look.ink).lineLimit(1).fixedSize()
            Text(row.consequence).font(.scaled(.label, row.cannotBeUndone ? .title : .value))
                .foregroundStyle(row.cannotBeUndone ? Theme.Look.ink : Theme.Look.ink3).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: Theme.Space.s2)
            Text(row.figure).font(.scaled(.label, weight)).numerals()
                .foregroundStyle(row.cannotBeUndone ? Theme.Look.ink : Theme.Look.ink2).lineLimit(1).fixedSize()
        }
        .frame(height: Theme.LookSize.confirmRow)
        .accessibilityElement(children: .combine)
    }

    /// The card's symbol in its tone, as on the board; the row that cannot be undone draws the orange triangle in its place.
    @ViewBuilder private func mark(_ row: SmartCleanBoardConfirmation.Row) -> some View {
        if row.cannotBeUndone {
            Image(systemName: "exclamationmark.triangle.fill").font(.icon(.medium)).foregroundStyle(Theme.Look.warning)
        } else if row.card == .caches {
            BroomGlyph(icon: .medium).foregroundStyle(Theme.Look.BoardTone.card(row.card).mark)
        } else {
            Image(systemName: SmartCleanBoard.symbol(row.card)).font(.icon(.medium)).foregroundStyle(Theme.Look.BoardTone.card(row.card).mark)
        }
    }
}

/// Cancel then the action. At equal width while both labels fit their half; else the action takes its own width and Cancel the
/// rest, so a figure on the action ("Move to Trash 16,62 GB") is never cut (FU29, FU41); when even that does not fit, the action
/// sits above Cancel, each the whole row.
struct DialogButtonRow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let height = ideal.map(\.height).max() ?? 0
        let width = proposal.width ?? 2 * (ideal.map(\.width).max() ?? 0) + spacing
        return CGSize(width: width, height: Self.stacks(ideal, in: width, spacing: spacing) ? 2 * height + spacing : height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let height = ideal.map(\.height).max() ?? 0
        let (cancel, action) = (subviews[0], subviews[1])
        if Self.stacks(ideal, in: bounds.width, spacing: spacing) {
            let whole = ProposedViewSize(width: bounds.width, height: height)
            action.place(at: bounds.origin, proposal: whole)
            cancel.place(at: CGPoint(x: bounds.minX, y: bounds.minY + height + spacing), proposal: whole)
            return
        }
        let half = (bounds.width - spacing) / 2
        let actionWidth = max(half, ideal[1].width)
        let cancelWidth = bounds.width - spacing - actionWidth
        cancel.place(at: bounds.origin, proposal: ProposedViewSize(width: cancelWidth, height: height))
        action.place(at: CGPoint(x: bounds.minX + cancelWidth + spacing, y: bounds.minY),
                     proposal: ProposedViewSize(width: actionWidth, height: height))
    }

    /// Side by side needs each label whole: the action at its own width at least, Cancel at its own in what is left.
    static func stacks(_ ideal: [CGSize], in width: CGFloat, spacing: CGFloat) -> Bool {
        guard ideal.count == 2 else { return false }
        return ideal[0].width + spacing + max((width - spacing) / 2, ideal[1].width) > width
    }
}

/// The dialog's buttons: a 32 pt capsule that fills its half of the row (or, in the buy sheet, the whole row). `plain` has no fill.
struct DialogButtonStyle: ButtonStyle {
    enum Tone { case quiet, primary, destructive, plain }
    let tone: Tone
    /// Fills its half of the row; false: its own width (the board's list form, R9).
    var fills = true

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, tone: tone, fills: fills) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let tone: Tone
        let fills: Bool

        var body: some View {
            // The native checks compile this file without the screens' blocks.
            #if TINY_LOGIC_CHECKS
            older
            #else
            LookButtonFace(filled: tone == .primary, fill: tone == .destructive ? Theme.destructiveFill : nil,
                           pressedFill: Theme.destructivePressed, bare: tone == .plain, lively: true, pressed: configuration.isPressed,
                           height: Theme.LookSize.cardFilledButton, fills: fills) { configuration.label.lineLimit(1) }
                .handCursor()
            #endif
        }

        private var older: some View {
            let pressed = configuration.isPressed
            let fill: Color = switch tone {
            case .quiet: pressed ? Theme.Track.quietHover : Theme.Soft.quiet
            case .primary: pressed ? Theme.forwardPressed : Theme.forwardFill
            case .destructive: pressed ? Theme.destructivePressed : Theme.destructiveFill
            case .plain: .clear
            }
            let ink: Color = switch tone {
            case .quiet: Theme.text
            case .primary: Theme.forwardInk
            case .destructive: .white
            case .plain: Theme.textSecondary
            }
            return configuration.label.font(.scaled(.body, weight: .semibold)).lineLimit(1)
                .padding(.horizontal, fills ? 0 : Theme.Space.s3).frame(maxWidth: fills ? .infinity : nil).frame(height: 32)
                .foregroundStyle(ink).background(fill, in: Capsule()).contentShape(Capsule()).handCursor()
        }
    }
}
