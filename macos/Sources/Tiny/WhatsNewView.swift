import SwiftUI

// What a release brought, as it shows (spec 2026-12-13-widget-board, D369): the top bar's label, and the panel under it and under
// Settings › Updates' row.
//
// Public API
//   WhatsNewLabel(release:fit:actions:)       the gray label beside the app's name, with its panel
//   WhatsNewSettingsRow(release:actions:)     Settings › Updates' way back to the panel
//   WhatsNewPanelView(release:...)            the panel from plain values, which a scene draws

struct WhatsNewActions {
    /// The panel was closed: the label goes for good.
    var putAway: () -> Void = {}
    var open: (WhatsNewItem.Place) -> Void = { _ in }
}

extension AppState {
    var whatsNewActions: WhatsNewActions {
        WhatsNewActions(putAway: { self.whatsNew.putAway() }, open: { self.openWhatsNew($0) })
    }
}

private struct WhatsNewPopover: ViewModifier {
    let release: WhatsNewRelease
    let actions: WhatsNewActions
    @Binding var shown: Bool
    /// Off while an onboarding card stands over the board: a popover is a window of its own and would stay above it.
    @Environment(\.isEnabled) private var enabled
    @State private var closing = Closing()

    /// A reference, since `shown` still reads true in the write macOS makes after a row has closed the panel.
    private final class Closing { var byRow = false }

    func body(content: Content) -> some View {
        content
            // macOS also writes `false` after a row has closed the panel; only a close by the person puts it away.
            .popover(isPresented: Binding(get: { shown }, set: { if !$0, shown, !closing.byRow { close() } }), arrowEdge: .bottom) {
                WhatsNewPanelView(release: release, close: close, open: { place in
                    closing.byRow = true
                    shown = false
                    actions.open(place)
                }, allChanges: { SupportNavigation.open(SupportNavigation.changelog) })
            }
            .onChange(of: shown) { _, on in if on { closing.byRow = false } }
            .onChange(of: enabled) { _, on in if !on { shown = false } }
    }

    private func close() {
        shown = false
        actions.putAway()
    }
}

/// Gray, since nothing waits on it.
struct WhatsNewLabel: View {
    let release: WhatsNewRelease
    let fit: WhatsNewFit
    var actions = WhatsNewActions()
    @State private var shown = false
    @State private var hovering = false
    /// Keyboard focus lightens the edge, as the disk chip's does (`BoardChipView`).
    @State private var focusShown = false

    var body: some View {
        HStack(spacing: BoardLayout.glyphGap) {
            Image(systemName: WhatsNewPanelView.symbol).font(.icon(.small)).foregroundStyle(Theme.Look.Board.caption)
            if let words = fit.words(release) {
                Text(words).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.label).lineLimit(1)
            }
        }
        .padding(.horizontal, fit == .symbol ? 0 : Theme.Space.s3)
        .frame(minWidth: LookToolbarLayout.control)
        .frame(height: LookToolbarLayout.control)
        .background(hovering || shown ? Theme.Look.Board.buttonHover : Theme.Look.Board.button, in: Capsule())
        .contentShape(Capsule())
        .fixedSize()
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: LookToolbarLayout.control / 2, focusTint: .clear, focusShown: { focusShown = $0 }) { shown = true }
        .overlay { if focusShown { Capsule().strokeBorder(Theme.Look.Board.focusRim, lineWidth: 1).allowsHitTesting(false) } }
        .handCursor()
        .help(release.title)
        .accessibilityPress { shown = true }
        .accessibilityLabel(release.title)
        .accessibilityAddTraits(.isButton)
        .modifier(WhatsNewPopover(release: release, actions: actions, shown: $shown))
    }
}

struct WhatsNewSettingsRow: View {
    let release: WhatsNewRelease
    var actions = WhatsNewActions()
    @State private var shown = false

    var body: some View {
        SettingsActionRow(icon: .symbol(WhatsNewPanelView.symbol), title: release.title, trailing: "chevron.right") { shown = true }
            .modifier(WhatsNewPopover(release: release, actions: actions, shown: $shown))
    }
}

struct WhatsNewPanelView: View {
    static let symbol = "gift"
    let release: WhatsNewRelease
    var close: () -> Void = {}
    var open: (WhatsNewItem.Place) -> Void = { _ in }
    var allChanges: () -> Void = {}
    /// A scene shows one row as under the pointer.
    var pointedRow: String?

    var body: some View {
        VStack(alignment: .leading, spacing: BoardLayout.Popover.gap) {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: Self.symbol).font(.icon(.medium)).foregroundStyle(Theme.Look.Board.label).accessibilityHidden(true)
                Text(release.title).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.Board.value).accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Space.s2)
                BoardSheetButton(symbol: "xmark", label: "Close \(release.title)", size: BoardLayout.Popover.close, action: close)
            }
            VStack(spacing: Theme.Space.s1) {
                ForEach(release.items) { item in WhatsNewRow(item: item, pointed: item.id == pointedRow) { open(item.place) } }
            }
            HStack(spacing: Theme.Space.s1) {
                Text("All changes")
                Image(systemName: "arrow.up.right").font(.icon(.micro, weight: .semibold))
            }
            .font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.actionInk)
            .contentShape(Rectangle())
            .statsActivatable(cornerRadius: Theme.Radius.control, action: allChanges)
            .handCursor()
            .accessibilityPress(allChanges)
            .accessibilityLabel("All changes, opens in your browser")
            .accessibilityAddTraits(.isLink)
        }
        .padding(BoardLayout.Popover.inset)
        .frame(width: BoardLayout.Popover.width, alignment: .leading)
        .monitorPopoverSurface()
        .environment(\.colorScheme, .dark)
    }
}

private struct WhatsNewRow: View {
    let item: WhatsNewItem
    let pointed: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius, style: .continuous)
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: item.symbol).font(.icon(.medium)).foregroundStyle(Theme.Look.Board.label)
                .frame(width: BoardLayout.popoverButton, height: BoardLayout.popoverButton)
                .background(Theme.Look.Board.button, in: shape)
            VStack(alignment: .leading, spacing: BoardLayout.Popover.partsGap) {
                Text(item.title).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value)
                Text(item.caption).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s2)
            Image(systemName: "chevron.right").font(.icon(.small, weight: .semibold)).foregroundStyle(Theme.Look.Board.caption)
        }
        .padding(Theme.Space.s2)
        .background(hovering || pointed ? Theme.Look.Board.popoverRowHover : Color.clear, in: shape)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: Theme.Look.Board.rowRadius, action: open)
        .handCursor()
        // The hover fill reaches into the panel's inset, so the tile stands under the title's icon.
        .padding(.horizontal, -Theme.Space.s2)
        .accessibilityPress(open)
        .accessibilityLabel("\(item.title). \(item.caption)")
        .accessibilityAddTraits(.isButton)
    }
}
