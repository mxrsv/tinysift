import Observation
import SwiftUI

/// The popover's frame (spec 2026-12-05-visual-axis-fixes, P1): the search field on top, then the Disk card, the CPU / Memory /
/// Agents strip and Top Processes, or the search's results in their place while text is typed (QS-U03), and the footer: the state
/// pill, `Open TinySift` and Settings. No tabs and no Clean rail: Clean lives in the window, reached through `Open TinySift` and
/// `Review cleanup`. A warning outside the disk moves the strip above the Disk card (`PopoverFrameModel.stripFirst`).
struct PopoverFrame<Results: View>: View {
    let readings: PopoverReadings
    /// The search field's text (QS-U02). With text in it the cards give their place to `results`.
    @Binding var search: String
    /// Counts the clicks in the results that took the keyboard focus off the field: each gives it back, so typing goes on.
    var searchFocus = 0
    let actions: PopoverActions
    /// `PopoverFrameSize.height(visible:rows:)` for the screen the popover opens on.
    var height = PopoverFrameSize.maxHeight
    /// What the search found.
    @ViewBuilder let results: () -> Results
    /// The cards' order as the open began: a warning that comes and goes while the popover is open (CPU about its 70%) never swaps
    /// the strip and the Disk card under the pointer.
    @State private var held: HeldOrder?

    private struct HeldOrder: Equatable {
        let visit: Int
        let stripFirst: Bool
    }

    var body: some View {
        let model = PopoverFrameModel(readings)
        let stripFirst = held.flatMap { $0.visit == readings.visit ? $0.stripFirst : nil } ?? model.stripFirst
        let searching = !PopoverSearch.text(search).isEmpty
        VStack(spacing: PopoverLayout.gap) {
            PopoverSearchBar(text: $search, focusToken: readings.visit &+ searchFocus, pending: searching && readings.searchList == nil)
            Group {
                if searching {
                    results()
                } else {
                    cards(stripFirst: stripFirst)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            PopoverFrameFooter(pill: model.pill, open: actions.openWindow, openSettings: actions.openSettings)
        }
        .padding(PopoverLayout.inset)
        .frame(width: PopoverFrameSize.width, height: height, alignment: .top)
        // Out of look v2's scope (spec section 7): its controls stay glass on Liquid Glass.
        .environment(\.lookGlassControls, true)
        // The page's fill; on Liquid Glass the floating shade over the popover's own glass.
        .lookSurface(.panel(.popover))
        .lookAppearance()
        .accessibilityElement(children: .contain)
        .onChange(of: readings.visit, initial: true) { held = HeldOrder(visit: readings.visit, stripFirst: model.stripFirst) }
    }

    /// The table takes the rows left under the cap; the cards above keep their heights.
    private func cards(stripFirst: Bool) -> some View {
        GeometryReader { space in
            let rows = PopoverLayout.rowsFitting(space.size.height + Self.cardsChrome)
            VStack(spacing: PopoverLayout.gap) {
                if stripFirst {
                    strip
                    disk
                } else {
                    disk
                    strip
                }
                PopoverProcessTable(processes: readings.processes, rows: rows) { actions.openApp($0) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    /// What the frame draws around the cards: its inset, the search field, the footer and the two gaps beside them.
    private static var cardsChrome: CGFloat { 2 * PopoverLayout.inset + PopoverLayout.search + PopoverLayout.footer + 2 * PopoverLayout.gap }

    private var disk: some View {
        PopoverDiskCard(readings: readings, review: actions.reviewCleanup) { actions.open(.disk) }
    }

    private var strip: some View {
        PopoverReadingsStrip(readings: readings, open: actions.open)
    }
}

extension PopoverFrame where Results == EmptyView {
    /// The frame with nothing typed: a scene of the cards.
    init(readings: PopoverReadings, actions: PopoverActions, height: CGFloat = PopoverFrameSize.maxHeight) {
        self.init(readings: readings, search: .constant(""), actions: actions, height: height) { EmptyView() }
    }
}

/// The footer: the state pill (the worst active warning, or `Normal`), then `Open TinySift` and Settings (UR-P1, icon only). No Quit
/// TinySift (FU65): the status item's right-click menu keeps it.
private struct PopoverFrameFooter: View {
    let pill: PopoverStatePill
    let open: () -> Void
    let openSettings: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            statePill.help(pill.detail)
            Spacer(minLength: 0)
            LookButtonFace(lively: true, height: Theme.LookSize.smallControl, font: .body) {
                HStack(spacing: Theme.Space.s2) {
                    Image(systemName: "macwindow").font(.icon(.small)).accessibilityHidden(true)
                    Text("Open TinySift").lineLimit(1)
                }
            }
            .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Radius.controlFace, action: open))
            .accessibilityElement(children: .ignore).accessibilityLabel("Open TinySift").accessibilityAddTraits(.isButton)
            .fixedSize()
            LookIconButton(symbol: "gearshape", label: "Settings…", boxed: true, height: PopoverLayout.footer, action: openSettings)
                .help("Settings…")
        }
        .frame(height: PopoverLayout.footer)
    }

    @ViewBuilder private var statePill: some View {
        if pill.severity == .normal {
            HStack(spacing: Theme.Space.s1 + Theme.Space.s1 / 2) {
                Image(systemName: "checkmark.circle").font(.icon(.small)).foregroundStyle(Theme.Look.ok)
                Text(pill.text).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(pill.text)
        } else {
            PopoverWarningPill(text: pill.text, severity: pill.severity)
                .accessibilityElement(children: .ignore).accessibilityLabel(pill.detail)
        }
    }
}

/// The screen the status item sits on, told as the popover opens, so the frame caps its height to it (FU70), and the rows the table had
/// then, so the frame ends at its last whole row.
@MainActor @Observable
final class PopoverPlacement {
    var visibleHeight: CGFloat?
    var rows: Int?

    var height: CGFloat { PopoverFrameSize.height(visible: visibleHeight, rows: rows) }
}
