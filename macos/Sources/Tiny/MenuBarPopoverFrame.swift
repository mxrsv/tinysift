import Observation
import SwiftUI

/// The new popover's frame (UG-PO1–UG-PO3, UG-PO9, UG-PO10; `MOCK?surface=pop2`): the search
/// field and the tabs across the top, the page in the slot under them, the Clean rail and the
/// footer. The frame owns the page's inset; the page fills the rest and is the only part that gives up height on a short screen (FU70).
/// Behind `NewPopoverSwitch`.
struct PopoverTabbedFrame<Page: View, Results: View>: View {
    let readings: PopoverReadings
    @Binding var page: PopoverPage
    /// The search field's text (QS-U02). With text in it the slot shows `results` and no tab is lit; a tab, or `N alerts`, clears it
    /// (QS-U03).
    @Binding var search: String
    /// Counts the clicks in the results that took the keyboard focus off the field: each gives it back, so typing goes on.
    var searchFocus = 0
    let actions: PopoverActions
    /// `PopoverFrameSize.height(visible:)` for the screen the popover opens on.
    var height = PopoverFrameSize.height
    /// The page's content for a tab, laid out in the slot's size.
    @ViewBuilder let content: (PopoverPage) -> Page
    /// What the search found, in the same slot.
    @ViewBuilder let results: () -> Results

    var body: some View {
        let model = PopoverFrameModel(readings)
        let searching = !PopoverSearch.text(search).isEmpty
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                PopoverSearchBar(text: $search, focusToken: readings.visit &+ searchFocus, pending: searching && readings.searchList == nil)
                PopoverTabBar(tabs: model.tabs, picked: searching ? nil : page) { show($0) }
            }
            // The window's shell under its sidebar, as here under the field and the tabs; clear on Liquid Glass.
            .lookSurface(.shell)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
            Group {
                if searching { results() } else { content(page) }
            }
            .padding(.horizontal, PopoverFrameLayout.pageSide).padding(.vertical, PopoverFrameLayout.pageTop)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .screenEntry().id(searching ? PopoverSlot.results : .page(page))
            PopoverCleanRail(entries: model.rail, open: actions.openClean)
            PopoverFrameFooter(page: page, alerts: model.alerts, open: { actions.open(page) }, showAlerts: { show($0) },
                              openSettings: actions.openSettings)
        }
        .frame(width: PopoverFrameSize.width, height: height)
        // Out of look v2's scope (spec section 7): its controls stay glass on Liquid Glass.
        .environment(\.lookGlassControls, true)
        // The page's fill; on Liquid Glass the floating shade over the popover's own glass.
        .lookSurface(.panel(.popover))
        .lookAppearance()
        .accessibilityElement(children: .contain)
    }

    /// A tab, or the footer's alerts: that page, and the search's text goes.
    private func show(_ tab: PopoverPage) {
        page = tab
        if !search.isEmpty { search = "" }
    }
}

extension PopoverTabbedFrame where Results == EmptyView {
    /// The frame with nothing typed: a scene of a tab.
    init(readings: PopoverReadings, page: Binding<PopoverPage>, actions: PopoverActions, height: CGFloat = PopoverFrameSize.height,
         @ViewBuilder content: @escaping (PopoverPage) -> Page) {
        self.init(readings: readings, page: page, search: .constant(""), actions: actions, height: height, content: content) { EmptyView() }
    }
}

/// What the slot under the tabs holds: its entry plays when this changes, never while the user types.
private enum PopoverSlot: Hashable {
    case page(PopoverPage), results
}

/// The mock's frame numbers: the window's at 0.88 where the window has the part (FU55), else as drawn.
enum PopoverFrameLayout {
    static let scale: CGFloat = 0.88
    /// The page's inset: the window's 16 at 0.88 at the sides, 12 above and below.
    static let pageSide = Theme.Space.s4 * scale
    static let pageTop = Theme.Space.s3
    static let tabHeight: CGFloat = 44
    static let tabGap: CGFloat = 2
    static let tabBarInset = EdgeInsets(top: 6, leading: Theme.Space.s2, bottom: 6, trailing: Theme.Space.s2)
    static let iconBox: CGFloat = 18
    /// Between a symbol and its name, in a tab and on the rail.
    static let tabNameGap = Theme.Space.s1
    static let railNameGap: CGFloat = 3
    static let railHeight: CGFloat = 48
    static let railGap = Theme.Space.s1
    static let railInset = EdgeInsets(top: 6, leading: Theme.Space.s2, bottom: Theme.Space.s1, trailing: Theme.Space.s2)
    static let footerHeight: CGFloat = 34
    static let footerInset = Theme.Space.s3
    /// The hairline over the footer stops short of the popover's edges.
    static let footerRuleInset: CGFloat = 6.5
    static let footerButton = Theme.LookSize.smallControl * scale
    static let footerGap: CGFloat = 10
    static let footerButtonGap: CGFloat = 7
    static let dot: CGFloat = 7
    /// The clear ring around a dot that the symbol under it gives up (`PopoverDotCut`).
    static let dotRing: CGFloat = 2
    /// Where a dot's centre sits from its symbol's centre: a tab's beside the symbol's top, the rail's on its corner.
    static let tabDot = CGSize(width: 13.5, height: -3)
    static let railDot = CGSize(width: 10, height: -7)
}

/// The tabs in their fixed order (UG-PO2): symbol over name, the picked one on `pickNav` as the window sidebar's pick, each with its dot.
/// None is picked while the search shows its results (QS-U03).
private struct PopoverTabBar: View {
    let tabs: [PopoverTab]
    let picked: PopoverPage?
    let choose: (PopoverPage) -> Void

    var body: some View {
        HStack(spacing: PopoverFrameLayout.tabGap) {
            ForEach(tabs, id: \.page) { tab in
                PopoverTabItem(tab: tab, picked: tab.page == picked) { choose(tab.page) }
            }
        }
        .padding(PopoverFrameLayout.tabBarInset)
    }
}

private struct PopoverTabItem: View {
    let tab: PopoverTab
    let picked: Bool
    let choose: () -> Void
    @State private var hovering = false
    @Environment(\.lookMaterial) private var material

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        VStack(spacing: PopoverFrameLayout.tabNameGap) {
            Image(systemName: tab.page.screen.icon).font(.icon(.medium))
                .frame(width: PopoverFrameLayout.iconBox, height: PopoverFrameLayout.iconBox)
                .modifier(PopoverDotCut(cuts: tab.mark?.isDot == true, offset: PopoverFrameLayout.tabDot))
                .overlay { PopoverTabMark(mark: tab.mark).offset(PopoverFrameLayout.tabDot) }
            Text(tab.page.title).font(.scaled(.caption, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(picked || hovering ? Theme.Look.ink : Theme.Look.ink2)
        .frame(maxWidth: .infinity).frame(height: PopoverFrameLayout.tabHeight)
        .background(picked ? Theme.Look.popoverPickNav(material) : hovering ? Theme.Look.hover(material) : .clear, in: shape)
        .animation(Theme.Motion.quick, value: hovering)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .statsActivatable(cornerRadius: Theme.Radius.control, focusTint: Theme.Look.hover, action: choose)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .help(tab.page.title)
    }

    private var spoken: String {
        switch tab.mark {
        case .warning?: "\(tab.page.title), warning"
        case .critical?: "\(tab.page.title), critical"
        case .scanning?: "\(tab.page.title), scanning"
        case .fine?, nil: tab.page.title
        }
    }
}

/// A tab's corner: a dot, green normal, amber warning, red critical; the disk scan as the rail draws it.
private struct PopoverTabMark: View {
    let mark: PopoverRailMark?

    var body: some View {
        switch mark {
        case .fine?: PopoverDot(color: Theme.Look.okDot)
        case .warning?: PopoverDot(color: Theme.Look.warning)
        case .critical?: PopoverDot(color: Theme.Look.critical)
        case .scanning?: SidebarRunningMark()
        case nil: EmptyView()
        }
    }
}

/// A 7 pt dot. Over a symbol, the symbol gives up the dot's room (`PopoverDotCut`).
private struct PopoverDot: View {
    let color: Color

    var body: some View {
        Circle().fill(color).frame(width: PopoverFrameLayout.dot, height: PopoverFrameLayout.dot).accessibilityHidden(true)
    }
}

extension PopoverRailMark {
    /// The marks drawn as a dot, which cut their room out of the symbol under them.
    var isDot: Bool {
        switch self {
        case .fine, .warning, .critical: true
        case .scanning: false
        }
    }
}

/// Cuts a dot's room, the dot and `dotRing` around it, out of the symbol under it, so the dot reads apart from the symbol on any fill.
/// A ring painted in the bar's colour showed as a dark halo wherever the fill under it was not `sidebar`: a picked tab, and the bars on
/// Liquid Glass.
private struct PopoverDotCut: ViewModifier {
    let cuts: Bool
    /// Where the dot's centre sits from the symbol's centre.
    let offset: CGSize

    func body(content: Content) -> some View {
        let room = PopoverFrameLayout.dot + 2 * PopoverFrameLayout.dotRing
        content.mask {
            // Wider than the symbol's box: a symbol may draw past its frame, and the mask must not clip it.
            Rectangle().padding(-PopoverFrameLayout.iconBox)
                .overlay { Circle().frame(width: room, height: room).offset(offset).opacity(cuts ? 1 : 0).blendMode(.destinationOut) }
                .compositingGroup()
        }
    }
}

/// The Clean rail (UG-PO9, FU52, FU58, FU72): four items, no title and no figures, a news-blue dot where something waits; hovering gives
/// the figure. A click only opens the page.
private struct PopoverCleanRail: View {
    let entries: [PopoverRailEntry]
    let open: (PopoverCleanItem) -> Void

    var body: some View {
        HStack(spacing: PopoverFrameLayout.railGap) {
            ForEach(entries, id: \.item) { entry in PopoverCleanRailItem(entry: entry) { open(entry.item) } }
        }
        .padding(PopoverFrameLayout.railInset)
        // The strip over the tabs' surface, so the popover's two ends match: on Liquid Glass a solid `sidebar` here was a dark band
        // under a clear top.
        .lookSurface(.shell)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
    }
}

private struct PopoverCleanRailItem: View {
    let entry: PopoverRailEntry
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(spacing: PopoverFrameLayout.railNameGap) {
            Image(systemName: entry.item.symbol).font(.icon(.medium)).foregroundStyle(Theme.Look.ink2)
                .frame(width: PopoverFrameLayout.iconBox, height: PopoverFrameLayout.iconBox)
                .modifier(PopoverDotCut(cuts: entry.news, offset: PopoverFrameLayout.railDot))
                .overlay { if entry.news { PopoverDot(color: Theme.Look.news).offset(PopoverFrameLayout.railDot) } }
            Text(entry.item.title).font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.Look.ink).lineLimit(1)
        }
        .padding(.horizontal, Theme.Space.s1)
        .frame(maxWidth: .infinity).frame(height: PopoverFrameLayout.railHeight)
        .background(hovering ? Theme.Look.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .animation(Theme.Motion.quick, value: hovering)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.item.title)
        .accessibilityHint(entry.hint)
        .statsActivatable(cornerRadius: Theme.Radius.control, focusTint: Theme.Look.hover, action: open)
        .help(entry.hint)
    }
}

/// The footer (UG-PO10): `Open <page>`, and while a warning is active `N alerts` with the most severe one's dot, which picks that one's
/// tab; at the trailing end a Settings button (UR-P1, icon only). No Quit TinySift (FU65).
private struct PopoverFrameFooter: View {
    let page: PopoverPage
    let alerts: PopoverAlertCount?
    let open: () -> Void
    let showAlerts: (PopoverPage) -> Void
    let openSettings: () -> Void

    var body: some View {
        HStack(spacing: PopoverFrameLayout.footerGap) {
            button(page.openTitle, label: page.openTitle, hint: nil, action: open) {
                Image(systemName: "macwindow").font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            if let alerts {
                button(alerts.title, label: alerts.title, hint: "Shows \(alerts.target.title)", action: { showAlerts(alerts.target) }) {
                    // No ring to turn off here: no dot draws one; a dot over a symbol cuts its room out of it (`PopoverDotCut`).
                    PopoverDot(color: alerts.worst.lookInk)
                }
            }
            button(nil, label: "Settings…", hint: nil, action: openSettings) {
                Image(systemName: "gearshape").font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, PopoverFrameLayout.footerInset)
        .frame(height: PopoverFrameLayout.footerHeight)
        .lookSurface(.shell)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.Look.hairline).frame(height: 1).padding(.horizontal, PopoverFrameLayout.footerRuleInset)
        }
    }

    /// The footer's own face; a nil `title` is an icon-only button, named by `label` for VoiceOver and the tooltip.
    private func button(_ title: String?, label: String, hint: String?, action: @escaping () -> Void,
                        @ViewBuilder lead: () -> some View) -> some View {
        LookButtonFace(lively: true, height: PopoverFrameLayout.footerButton, font: .caption) {
            HStack(spacing: PopoverFrameLayout.footerButtonGap) {
                lead()
                if let title { Text(title).lineLimit(1) }
            }
        }
        .modifier(LookActivation<Int>(enabled: true, action: action))
        .accessibilityElement(children: .ignore).accessibilityLabel(label)
        .help(hint ?? label)
    }
}

/// The screen the status item sits on, told as the popover opens, so the frame caps its height to it (FU70).
@MainActor @Observable
final class PopoverPlacement {
    var visibleHeight: CGFloat?

    var height: CGFloat { PopoverFrameSize.height(visible: visibleHeight) }
}
