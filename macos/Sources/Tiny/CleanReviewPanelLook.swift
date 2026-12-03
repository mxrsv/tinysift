import SwiftUI

// The Review panel drawn in the new look (SC-U40, ledger SR-7): Smart Clean's new page hosts
// the built panel (RP1–RP14) with `.environment(\.cleanReviewStyle,.look)`. Only colours, type
// steps, radii and sizes change: every word, figure, tick and key is the built panel's. Today's page sets nothing and keeps `today`.
//
// Public API
//   CleanReviewPanelStyle            `today` (the built panel) or `look` (the new look's tokens), with the sizes and colours each draws
//   EnvironmentValues.cleanReviewStyle   which one a panel draws; `today` unless the new page sets `look`
//   CleanReviewLookFrame             the panel's card in the new look: a header (mark, title, a trailing line, ×), a body, a footer
//   CleanReviewLookFacts             RP4's box in the new look: one line per fact, the one that cannot be undone bold with Orange

/// Which visual system a Review panel draws with. Behaviour does not depend on it.
enum CleanReviewPanelStyle: Equatable, Sendable {
    case today, look

    /// The checkbox column: today's 18 pt list check, or the new look's 15 pt tick box.
    var checkColumn: CGFloat { self == .look ? LookTickBox.side : ListMetrics.check }
    var iconSide: CGFloat { self == .look ? CleanReviewLookLayout.iconSide : CleanReviewRowView.iconSide }
    var rowHeight: CGFloat { self == .look ? CleanReviewLookLayout.rowHeight : CleanReviewRowView.minHeight }
    /// Where a section's name and its sentence start: after the checkbox column, inside the row's padding.
    var nameInset: CGFloat { Theme.Space.s2 + checkColumn + CleanReviewRowView.gap }
    var rowRadius: CGFloat { self == .look ? Theme.Radius.row : CleanReviewLookLayout.todayRowRadius }
    /// A row's second line: the fact, then the folder.
    var lineStep: TypeScale.Step { self == .look ? .micro : .caption }

    var ink: Color { self == .look ? Theme.Look.ink : Theme.text }
    var secondary: Color { self == .look ? Theme.Look.ink2 : Theme.textSecondary }
    var muted: Color { self == .look ? Theme.Look.ink3 : Theme.textMuted }
    var hover: Color { self == .look ? Theme.Look.hover : Theme.Soft.hover }
    /// The row the keys are on: a tint, never a ring (NL-U64 has no focus token, so the new look's focus is its hover).
    var focus: Color { self == .look ? Theme.Look.focus(.solid) : Theme.Selection.hover }
    /// Show in Finder on hover (RP6).
    var reveal: Color { self == .look ? Theme.Look.dataLight : Theme.textMuted }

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

/// The new look's panel sizes (the mock's `.pt`, `.it`, `.psec`, `.pf`).
enum CleanReviewLookLayout {
    static let headerHeight: CGFloat = 47
    static let footerHeight: CGFloat = 42
    static let rowHeight: CGFloat = 36
    static let sectionHeight: CGFloat = 32
    /// A group's head in `Selected to clean` (the mock's `.psec.g`).
    static let groupHeight: CGFloat = 36
    /// The app's list icon (`ListMetrics.icon`), near the mock's 18 pt.
    static let iconSide = ListMetrics.icon.width
    /// Today's row and hover radius, kept as it was drawn.
    static let todayRowRadius: CGFloat = 8
    static let todaySectionRadius: CGFloat = 7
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

/// The panel's card in the new look (the mock's `.panel`): a 47 pt header with a hairline under it (a mark, the title, a trailing line, ×),
/// the body, and a 42 pt footer with a hairline over it. It fills the page's right column (400 pt, RP1). As `StatsDetailPanelFrame`, it
/// takes keyboard focus when it opens and when `refocusKey` changes, and Escape and × close it (RP14).
struct CleanReviewLookFrame<Mark: View, Trailing: View, Content: View, Footer: View>: View {
    let title: String
    var refocusKey: AnyHashable?
    var onClose: () -> Void
    @ViewBuilder var mark: Mark
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            footer
                .padding(.horizontal, Theme.Space.s4)
                .frame(maxWidth: .infinity, minHeight: CleanReviewLookLayout.footerHeight, alignment: .leading)
                .overlay(alignment: .top) { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .lookCard()
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.group))
        .focusable().focusEffectDisabled().focused($focused)
        .onAppear { focused = true }
        .onChange(of: refocusKey) { focused = true }
        .onExitCommand(perform: onClose)
        .detailPanelSurface(close: onClose)
        .accessibilityElement(children: .contain).accessibilityLabel("\(title), details")
    }

    private var header: some View {
        HStack(spacing: CleanReviewRowView.gap) {
            mark
            Text(verbatim: title).font(.scaled(.heading, .title)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Space.s2)
            trailing
            LookIconButton(symbol: "xmark", label: "Close details", action: onClose)
        }
        .padding(.leading, Theme.Space.s4).padding(.trailing, Theme.Space.s3)
        .frame(height: CleanReviewLookLayout.headerHeight)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
        .accessibilityElement(children: .contain)
    }
}

/// RP4 in the new look (the mock's `.conseq`): what removal does, one line per fact with its icon, on the `sunk` well. The line that
/// cannot be undone is bold with the system Orange warning icon; its text is not coloured.
struct CleanReviewLookFacts: View {
    let facts: [CleanReviewFact]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            ForEach(facts, id: \.self) { fact in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Image(systemName: fact.symbol).font(.icon(.small, weight: .medium))
                        .foregroundStyle(fact.cannotBeUndone ? Theme.warning.lit : Theme.Look.ink3).frame(width: LookTickBox.side)
                        .accessibilityHidden(true)
                    Text(verbatim: fact.text).font(.scaled(.body, fact.cannotBeUndone ? .title : .text))
                        .foregroundStyle(fact.cannotBeUndone ? Theme.Look.ink : Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, Theme.Space.s3).padding(.vertical, Theme.Space.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Look.sunk, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
    }
}
