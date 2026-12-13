import AppKit
import SwiftUI

// The window's chrome (LV-B2 and section 5 "Where Search sits"; plan task 07 and the
// owner's "Follow the mock", 2026-11-22; mock diff S1). Mock:
// no titlebar band, the page toolbar (`.ntb`, 54 tall) at the window's top; the window buttons and Hide Sidebar in the
// floating sidebar card's top row (`.nsb .top`); with the sidebar hidden (axis `sidebar`) the buttons and Show Sidebar at the window's
// top-left, level with the toolbar (`.nwc`), and the toolbar starting after them. Search stays the sidebar's field and ⌘F belongs to
// the window, so it works while the sidebar is hidden.
//
// The window keeps SwiftUI's `.hiddenTitleBar` (full-size content under a transparent titlebar): the page ignores the titlebar's safe
// area, and the standard close, minimise and zoom buttons move to the mock's place. AppKit lays the titlebar out again on a resize,
// a key change or full screen, so `LookWindowButtonsPlacer` puts them back after each; in full screen they are left where AppKit
// puts them (the titlebar slides in over the page there). The same view opens the window with nothing focused.
//
// Public API
//   View.lookWindowChrome(state:)      on the main window's root: the window buttons in their place, Show Sidebar beside them while
//                                      the sidebar is hidden, the toolbar's leading room for both, ⌃⌘S and ⌘F
//   AppState.drawsSidebar              the sidebar shows: unless it was hidden
//   LookSidebarToggle                  the button alone: one VoiceOver element, its name and shortcut in the tooltip, 30 pt square
//   LookWindowLayout                   the frame's measures: the card's inset and padding, the buttons' two places
//   LookWindowFill()                   the page's fill behind the whole window, the sidebar card's margins included
//   LookWindowDragArea                 drags the window: behind the toolbar row and the sidebar card's top row

extension AppState {
    /// The sidebar shows (LV-B2). Hidden only by the Hide Sidebar button of the toolbar, for this run of the app.
    var drawsSidebar: Bool { !sidebarHidden }
}

/// The frame's measures (mock `.nsb`, `.nsb .top`, `.nwc`, `.ntb`), block-local.
enum LookWindowLayout {
    /// The sidebar card's inset from the window's edges and from the page (mock `.nsb`, `left/top/bottom: 8px`).
    static let cardInset = Theme.Space.s2
    /// The card's padding (mock `padding: 10px 8px 8px`) and its corner (`border-radius: 14px`).
    static let cardTop: CGFloat = 10
    static let cardSide = Theme.Space.s2
    static let cardRadius = WindowLayout.panelRadius
    /// The card's top row (mock `.nsb .top`: 30 tall, `padding: 0 4px 0 6px`, 8 under it).
    static let topRow = LookToolbarLayout.control
    static let topRowLeading: CGFloat = 6
    static let topRowTrailing = Theme.Space.s1
    static let underTopRow = Theme.Space.s2
    /// The window buttons in the card's top row: the close button's leading edge and the row's middle, from the window's top-left.
    static let buttonsInCard = LookWindowButtonsPlace(leading: cardInset + cardSide + topRowLeading,
                                                      middle: cardInset + cardTop + topRow / 2)
    /// The sidebar hidden (mock `.nwc`, `left: 14px; top: 12px`, 30 tall): level with the toolbar's middle.
    static let buttonsAlone = LookWindowButtonsPlace(leading: 14, middle: LookToolbarLayout.height / 2)
    /// Between the zoom button and Show Sidebar's 30 pt face. The mock's 10 is after 12 pt lights; the system's are 14 pt and 23 apart,
    /// so 2 lands the face at the mock's x 76 and the toolbar's title at its 126 (`.nwc`, `.ntb`); the bare symbol keeps 9 pt clear.
    static let toggleGap: CGFloat = 2
}

/// The page's fill behind the whole window (mock `.mat`, a standard material, never glass): `page` in Default, under the card too;
/// on Liquid Glass the content's shade under the whole window, the sidebar card and its margins included, so the strip between the
/// card and the panel reads as the panel (owner, 2026-11-22). Over the shell's glass, under the card's own glass.
struct LookWindowFill: View {
    @Environment(\.lookMaterial) private var material

    var body: some View {
        if material == .glass { Theme.Look.Glass.content } else { Theme.Look.page }
    }
}

/// Drags the window from where the mock's window is held: the toolbar row and the sidebar card's top row. The titlebar's own band
/// stays 32 pt (`contentLayoutRect`), shorter than the 54 pt toolbar, so look v2 adds the rest. Behind the controls, which keep
/// their clicks. macOS 15 and later; on 14 the titlebar's band alone drags.
struct LookWindowDragArea: View {
    var body: some View {
        if #available(macOS 15, *) {
            Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()).allowsWindowActivationEvents(true)
        }
    }
}

/// Hide Sidebar and Show Sidebar: one bare icon button, in the sidebar card's top row or beside the window buttons.
struct LookSidebarToggle: View {
    @Bindable var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lookSearchShowing) private var searching

    var body: some View {
        let title = state.sidebarHidden ? "Show Sidebar" : "Hide Sidebar"
        LookIconButton(symbol: "sidebar.left", label: title, height: LookToolbarLayout.control, action: toggle)
            .help("\(title) (⌃⌘S)")
            .background(MenuShortcut(key: "s", modifiers: [.control, .command], disabled: searching, action: toggle))
    }

    private func toggle() {
        withAnimation(reduceMotion ? nil : Theme.Motion.base) { state.sidebarHidden.toggle() }
    }
}

private struct LookWindowChrome: ViewModifier {
    @Bindable var state: AppState
    /// The window buttons' trailing edge and vertical centre, from the top-left of the window; a scene without them takes the
    /// mock's.
    @State private var buttons = LookWindowButtons.standard

    func body(content: Content) -> some View {
        let place = state.drawsSidebar ? LookWindowLayout.buttonsInCard : LookWindowLayout.buttonsAlone
        let toggleLeading = buttons.trailing + LookWindowLayout.toggleGap
        content
            .environment(\.lookToolbarLeading, state.drawsSidebar ? 0 : toggleLeading + LookToolbarLayout.control * (WidgetBoardSwitch.isOn ? 2 : 1))
            .overlay(alignment: .topLeading) {
                // With the sidebar shown the toggle sits in the card's top row (`LookSidebar`); Back to Board follows it while the
                // board is on.
                if !state.drawsSidebar {
                    HStack(spacing: 0) {
                        LookSidebarToggle(state: state)
                        if WidgetBoardSwitch.isOn { BoardBackButton(state: state) }
                    }
                    .padding(.leading, toggleLeading)
                    .padding(.top, max(0, buttons.middle - LookToolbarLayout.control / 2))
                    .ignoresSafeArea()
                }
            }
            .background(LookWindowButtonsPlacer(place: place, buttons: $buttons))
            // Section 5: ⌘F opens the search on any page, the sidebar shown or not; the sidebar's field no longer owns it.
            .background(MenuShortcut(key: "f", disabled: !state.searchOwnsCommandF) {
                state.statsSearchOpen = true
            })
    }
}

extension View {
    func lookWindowChrome(state: AppState) -> some View { modifier(LookWindowChrome(state: state)) }
}

/// Where look v2 puts the window buttons: the close button's leading edge and the buttons' middle, from the window's top-left.
struct LookWindowButtonsPlace: Equatable {
    var leading: CGFloat
    var middle: CGFloat
}

/// Where the window buttons end, in points from the window's top-left corner.
struct LookWindowButtons: Equatable {
    var trailing: CGFloat
    var middle: CGFloat

    /// The mock's buttons (`.lights`: three 12 pt circles 8 apart), for a scene, which has none to read.
    static let standard = LookWindowButtons(trailing: LookWindowLayout.buttonsAlone.leading + 52, middle: LookWindowLayout.buttonsAlone.middle)
}

/// Moves the window's close, minimise and zoom buttons to `place` and reports where they end, once the view is in a window and again
/// whenever AppKit may have laid the titlebar out anew. The titlebar's container is made tall enough to hold the buttons at their
/// middle; it stays transparent and lets the page under it take its clicks, as the 32 pt band before it did.
private struct LookWindowButtonsPlacer: NSViewRepresentable {
    let place: LookWindowButtonsPlace
    @Binding var buttons: LookWindowButtons

    func makeNSView(context: Context) -> PlacerView {
        let view = PlacerView()
        view.found = { found in DispatchQueue.main.async { if buttons != found { buttons = found } } }
        view.place = place
        return view
    }

    func updateNSView(_ nsView: PlacerView, context: Context) {
        if nsView.place != place { nsView.place = place }
    }

    static func dismantleNSView(_ nsView: PlacerView, coordinator: ()) { nsView.stop() }

    final class PlacerView: NSView {
        var found: (LookWindowButtons) -> Void = { _ in }
        var place: LookWindowButtonsPlace? { didSet { apply() } }
        private var observers: [NSObjectProtocol] = []
        /// The buttons' own spacing, read once before they are moved.
        private var spacing: CGFloat?

        /// The window notifications after which AppKit may have laid the buttons out again.
        private static let moves: [Notification.Name] = [
            NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification, NSWindow.didBecomeKeyNotification,
            NSWindow.didResignKeyNotification, NSWindow.didBecomeMainNotification, NSWindow.didResignMainNotification,
            NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification, NSWindow.didChangeScreenNotification,
        ]

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            observers = window.map { window in
                Self.moves.map { name in
                    NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                        // After AppKit's own layout of the titlebar for the same event.
                        DispatchQueue.main.async { MainActor.assumeIsolated { self?.apply() } }
                    }
                }
            } ?? []
            apply()
            clearInitialFocus()
        }

        /// SwiftUI gives the window's first focusable control keyboard focus as the window opens: Hide Sidebar, whose focus tint then
        /// reads as a button lit at rest, and a stray Space toggles the sidebar. The window opens with nothing focused instead (its
        /// first responder is the window); Tab still moves focus into the page through AppKit's key view loop.
        private var clearsInitialFocus = true

        private func clearInitialFocus() {
            guard clearsInitialFocus, window != nil else { return }
            clearsInitialFocus = false
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let window = self?.window, let content = window.contentView,
                          let responder = window.firstResponder as? NSView, responder.isDescendant(of: content) else { return }
                    window.makeFirstResponder(nil)
                }
            }
        }

        override func layout() {
            super.layout()
            apply()
        }

        func stop() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
        }

        private func apply() {
            guard let window, let place, let close = window.standardWindowButton(.closeButton),
                  let minimize = window.standardWindowButton(.miniaturizeButton), let zoom = window.standardWindowButton(.zoomButton),
                  let bar = close.superview, let container = bar.superview else { return }
            if !window.styleMask.contains(.fullScreen) {
                let step = spacing ?? (minimize.frame.minX - close.frame.minX)
                spacing = step
                let height = (place.middle * 2).rounded()
                let frame = NSRect(x: container.frame.minX, y: window.frame.height - height, width: container.frame.width, height: height)
                if container.frame != frame { container.frame = frame }
                if bar.frame != container.bounds { bar.frame = container.bounds }
                for (index, button) in [close, minimize, zoom].enumerated() {
                    let origin = NSPoint(x: place.leading + CGFloat(index) * step, y: ((height - button.frame.height) / 2).rounded())
                    if button.frame.origin != origin { button.setFrameOrigin(origin) }
                }
            }
            guard let content = window.contentView else { return }
            let rect = zoom.convert(zoom.bounds, to: nil)
            found(LookWindowButtons(trailing: rect.maxX, middle: content.frame.height - rect.midY))
        }
    }
}
