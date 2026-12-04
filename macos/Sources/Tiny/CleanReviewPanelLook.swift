import SwiftUI

// The Review panel drawn in the new look (SC-U40, ledger SR-7): Smart Clean's new page hosts
// the built panel (RP1–RP14) with `.environment(\.cleanReviewStyle,.look)`. Only colours, type
// steps, radii and sizes change: every word, figure, tick and key is the built panel's. Today's page sets nothing and keeps `today`.
//
// Public API
//   CleanReviewPanelStyle            `today` (the built panel) or `look` (the new look's tokens), with the sizes and colours each draws
//   EnvironmentValues.cleanReviewStyle   which one a panel draws; `today` unless the new page sets `look`
//   CleanReviewLookFacts             RP4's box in the new look: one line per fact, the one that cannot be undone bold with Orange

/// Which visual system a Review panel draws with. Behaviour does not depend on it. `modal` is the Smart Clean modal's
/// (RM5, RM7): the look's colours at one step smaller, regular weights, tight rows and no row icon.
enum CleanReviewPanelStyle: Equatable, Sendable {
    case today, look, modal

    /// The new look's colours and controls: the panel in the new look and the modal.
    var isLook: Bool { self != .today }
    var isModal: Bool { self == .modal }
    /// The checkbox column: today's 18 pt list check, the new look's 15 pt tick box, or the modal's 13 pt one.
    var checkColumn: CGFloat {
        switch self {
        case .today: ListMetrics.check
        case .look: LookTickBox.side
        case .modal: Theme.LookSize.modalTick
        }
    }
    /// The row icon's column; the modal's rows carry none.
    var iconSide: CGFloat {
        switch self {
        case .today: CleanReviewRowView.iconSide
        case .look: CleanReviewLookLayout.iconSide
        case .modal: 0
        }
    }
    var rowHeight: CGFloat {
        switch self {
        case .today: CleanReviewRowView.minHeight
        case .look: CleanReviewLookLayout.rowHeight
        case .modal: Theme.LookSize.modalRow
        }
    }
    /// The gap between a row's parts.
    var gap: CGFloat { self == .modal ? Theme.Space.s2 : CleanReviewRowView.gap }
    /// Where a section's name and its sentence start: after the checkbox column, inside the row's padding.
    var nameInset: CGFloat { Theme.Space.s2 + checkColumn + gap }
    var rowRadius: CGFloat { isLook ? Theme.Radius.row : CleanReviewLookLayout.todayRowRadius }
    /// A row's second line: the fact, then the folder.
    var lineStep: TypeScale.Step {
        switch self {
        case .today, .modal: .caption
        case .look: .micro
        }
    }
    /// A row's name and size, and a head's name: the modal sits one step below the page (RM7).
    var bodyStep: TypeScale.Step { .body }
    /// The weight of a row's name and size: the modal draws every text regular except its title (RM7).
    var rowWeight: TypeScale.Weight { self == .modal ? .text : .value }

    var ink: Color { isLook ? Theme.Look.ink : Theme.text }
    var secondary: Color { isLook ? Theme.Look.ink2 : Theme.textSecondary }
    var muted: Color { isLook ? Theme.Look.ink3 : Theme.textMuted }
    var hover: Color { isLook ? Theme.Look.hover : Theme.Soft.hover }
    /// The row the keys are on: a tint, never a ring (NL-U64 has no focus token, so the new look's focus is its hover).
    var focus: Color { isLook ? Theme.Look.focus(.solid) : Theme.Selection.hover }
    /// Show in Finder on hover (RP6).
    var reveal: Color { isLook ? Theme.Look.dataLight : Theme.textMuted }

    /// The icon's frame scaled from today's 32 pt column, so a video keeps its 16:10 frame with its length (RP7).
    func iconSize(_ icon: CleanReviewIcon) -> CGSize {
        let scale = iconSide / CleanReviewRowView.iconSide
        return CGSize(width: icon.size.width * scale, height: icon.size.height * scale)
    }
}

private struct CleanReviewStyleKey: EnvironmentKey { static let defaultValue = CleanReviewPanelStyle.today }

extension EnvironmentValues {
    /// The Review panel's visual system: `look` on Smart Clean's new page, `today` everywhere else.
    var cleanReviewStyle: CleanReviewPanelStyle {
        get { self[CleanReviewStyleKey.self] }
        set { self[CleanReviewStyleKey.self] = newValue }
    }
}

/// The new look's panel sizes (the mock's `.it`).
enum CleanReviewLookLayout {
    static let rowHeight: CGFloat = 36
    /// The app's list icon (`ListMetrics.icon`), near the mock's 18 pt.
    static let iconSide = ListMetrics.icon.width
    /// Today's row and hover radius, kept as it was drawn.
    static let todayRowRadius: CGFloat = 8
    /// A locked tick box, as the table's (`SmartCleanRefreshTableLayout.lockedOpacity`).
    static var lockedOpacity: Double { SmartCleanRefreshTableLayout.lockedOpacity }
}

extension ListCheck {
    /// The new look's tick box draws a card's mark.
    var lookMark: SmartCleanCard.Mark {
        switch self {
        case .on: .on
        case .off: .off
        case .mixed: .mixed
        }
    }
}

/// RP4 in the new look (the mock's `.conseq`): what removal does, one line per fact with its icon, on the `sunk` well. The line that
/// cannot be undone is bold with the system Orange warning icon; its text is not coloured.
struct CleanReviewLookFacts: View {
    let facts: [CleanReviewFact]
    @Environment(\.cleanReviewStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            ForEach(facts, id: \.self) { fact in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Image(systemName: fact.symbol).font(.icon(.small, weight: .medium))
                        .foregroundStyle(fact.cannotBeUndone ? Theme.warning.lit : Theme.Look.ink3).frame(width: style.checkColumn)
                        .accessibilityHidden(true)
                    // The modal draws every text regular (RM7).
                    Text(verbatim: fact.text).font(.scaled(.body, fact.cannotBeUndone && !style.isModal ? .title : .text))
                        .foregroundStyle(fact.cannotBeUndone ? Theme.Look.ink : Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, Theme.Space.s3).padding(.vertical, Theme.Space.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Look.sunk, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
    }
}
