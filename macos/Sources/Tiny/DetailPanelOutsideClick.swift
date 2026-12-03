import AppKit
import SwiftUI

/// A click anywhere outside an open detail panel closes it (owner, 2026-11-17), except on a control that keeps it: one that opens or
/// switches the panel (a row, a tile, a card) or acts on what it shows (Smart Clean's Clean, whose Cancel keeps the panel, AC-R6). The
/// click still does what it was aimed at; the panel goes when the press ends, so nothing under the pointer moves between press and
/// release.
///
/// - A page: `detailPanel(isOpen:)` and `statsDetailOverlay(isOpen:)` hold the watcher; a page that lays its panel out itself calls
///   `detailPanelClicks(isOpen:)`.
/// - A panel: `StatsDetailPanelFrame` and `CleanReviewLookFrame` mark their surface with `detailPanelSurface(close:)`.
/// - A control: `keepsDetailPanelOpen()`.
/// - A surface over every page: `keepsEveryDetailPanelOpen()` (the action toast, whose Undo and × act on what was just done, not on
///   the page under it).
enum DetailPanelOutsideClick {
    /// Whether a press at `point` closes the panel, every rect in window coordinates: only a press in the window's content counts (the
    /// title bar moves the window), and never one on the panel or on a control that keeps it.
    static func closes(at point: CGPoint, content: CGRect, panel: CGRect, keeping: [CGRect]) -> Bool {
        content.contains(point) && !panel.contains(point) && !keeping.contains { $0.contains(point) }
    }
}

/// What floats over every page from the window's frame, where no page's watcher is handed down: a press on one of these keeps whichever
/// panel is open. Held weakly; a view that left its window no longer counts.
@MainActor enum DetailPanelKeptEverywhere {
    static let views = NSHashTable<NSView>.weakObjects()
}

/// Hears the presses in the panel's window while a panel is on screen and closes it after one that landed outside.
@MainActor final class DetailPanelClickWatcher {
    private weak var surface: NSView?
    private var close: (() -> Void)?
    private let keeping = NSHashTable<NSView>.weakObjects()
    private var monitor: Any?
    /// The last press landed outside: its release closes the panel.
    private var armed = false

    /// The panel's surface is in a window: its presses are heard from now on. `close` is the panel's ×.
    func attach(_ view: NSView, close: @escaping () -> Void) {
        surface = view
        self.close = close
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.hear(event) }
            return event
        }
    }

    /// The surface left its window. A panel that replaced it has already attached its own, which stays.
    func detach(_ view: NSView) {
        guard surface === view else { return }
        surface = nil
        close = nil
        armed = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    func keep(_ view: NSView) { keeping.add(view) }

    func release(_ view: NSView) { keeping.remove(view) }

    /// A press decides; its release closes. Never swallows the event: the click goes on to what it was aimed at.
    func hear(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            armed = closes(event)
            guard armed else { return }
            // A control that tracks the press itself (a text field, a scroller, an AppKit button) takes the release before this monitor
            // can see it. Its loop runs in the tracking mode, so this runs once it has ended, when the event it ended on is the release.
            RunLoop.main.perform(inModes: [.default]) { [weak self] in
                MainActor.assumeIsolated {
                    if NSApp.currentEvent?.type == .leftMouseUp { self?.fire() }
                }
            }
        case .leftMouseUp:
            fire()
        default:
            break
        }
    }

    private func fire() {
        guard armed else { return }
        armed = false
        close?()
    }

    private func closes(_ event: NSEvent) -> Bool {
        guard let surface, let window = surface.window, event.window === window, !surface.isHiddenOrHasHiddenAncestor else { return false }
        let kept = (keeping.allObjects + DetailPanelKeptEverywhere.views.allObjects)
            .filter { $0.window === window && !$0.isHiddenOrHasHiddenAncestor }.map(Self.shown)
        return DetailPanelOutsideClick.closes(at: event.locationInWindow, content: window.contentLayoutRect, panel: Self.shown(surface),
                                              keeping: kept)
    }

    /// The part of `view` drawn, in window coordinates: a row a list has scrolled away has none. `visibleRect` alone can run past the
    /// view's own bounds in a window that is not on screen.
    private static func shown(_ view: NSView) -> CGRect { view.convert(view.visibleRect.intersection(view.bounds), to: nil) }

    isolated deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
}

/// What a page hands down while it can show a detail panel: the watcher, and whether a panel is open (only then do the controls that keep
/// it put down their probes).
struct DetailPanelClicks: Equatable {
    let watcher: DetailPanelClickWatcher
    let open: Bool

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.watcher === rhs.watcher && lhs.open == rhs.open }
}

/// A plain key, not `@Entry`: the command-line toolchain has no SwiftUI macro plugin.
private struct DetailPanelClicksKey: EnvironmentKey { static let defaultValue: DetailPanelClicks? = nil }

extension EnvironmentValues {
    var detailPanelClicks: DetailPanelClicks? {
        get { self[DetailPanelClicksKey.self] }
        set { self[DetailPanelClicksKey.self] = newValue }
    }
}

extension View {
    /// A page that shows a detail panel: while `isOpen`, a click outside the panel and outside every control that keeps it closes it.
    func detailPanelClicks(isOpen: Bool) -> some View { modifier(DetailPanelClicksHost(isOpen: isOpen)) }

    /// A control whose click keeps an open detail panel: it opens or switches the panel, or acts on what the panel shows.
    func keepsDetailPanelOpen() -> some View { modifier(DetailPanelKeeper()) }

    /// A surface drawn over every page (the action toast): a press on it keeps any page's open panel.
    func keepsEveryDetailPanelOpen() -> some View { background { DetailPanelEverywhereProbe().accessibilityHidden(true) } }

    /// The panel's own surface; `close` is its ×. Inert on a page that holds no watcher (a scene).
    func detailPanelSurface(close: @escaping () -> Void) -> some View { modifier(DetailPanelSurface(close: close)) }
}

private struct DetailPanelClicksHost: ViewModifier {
    let isOpen: Bool
    @State private var watcher = DetailPanelClickWatcher()

    func body(content: Content) -> some View {
        content.environment(\.detailPanelClicks, DetailPanelClicks(watcher: watcher, open: isOpen))
    }
}

private struct DetailPanelKeeper: ViewModifier {
    @Environment(\.detailPanelClicks) private var clicks

    func body(content: Content) -> some View {
        content.background { if let clicks, clicks.open { DetailPanelProbe(watcher: clicks.watcher, close: nil).accessibilityHidden(true) } }
    }
}

private struct DetailPanelSurface: ViewModifier {
    let close: () -> Void
    @Environment(\.detailPanelClicks) private var clicks

    func body(content: Content) -> some View {
        content.background { if let clicks, clicks.open { DetailPanelProbe(watcher: clicks.watcher, close: close).accessibilityHidden(true) } }
    }
}

/// An empty view the size of what it backs, so the watcher can tell where that is in the window, scrolled and clipped as drawn. It never
/// takes a click.
private struct DetailPanelProbe: NSViewRepresentable {
    let watcher: DetailPanelClickWatcher
    /// The panel's ×: the surface. Nil: a control that keeps the panel.
    let close: (() -> Void)?

    func makeNSView(context: Context) -> DetailPanelProbeView { DetailPanelProbeView() }

    func updateNSView(_ view: DetailPanelProbeView, context: Context) {
        view.watcher = watcher
        view.close = close
        view.register()
    }

    static func dismantleNSView(_ view: DetailPanelProbeView, coordinator: Void) { view.unregister() }
}

/// The probe of `keepsEveryDetailPanelOpen()`: the size of what it backs, known to every watcher, never taking a click.
private struct DetailPanelEverywhereProbe: NSViewRepresentable {
    func makeNSView(context: Context) -> DetailPanelEverywhereProbeView {
        let view = DetailPanelEverywhereProbeView()
        DetailPanelKeptEverywhere.views.add(view)
        return view
    }

    func updateNSView(_ view: DetailPanelEverywhereProbeView, context: Context) {}

    static func dismantleNSView(_ view: DetailPanelEverywhereProbeView, coordinator: Void) { DetailPanelKeptEverywhere.views.remove(view) }
}

final class DetailPanelEverywhereProbeView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class DetailPanelProbeView: NSView {
    weak var watcher: DetailPanelClickWatcher?
    var close: (() -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { unregister() } else { register() }
    }

    func register() {
        guard window != nil, let watcher else { return }
        if let close { watcher.attach(self, close: close) } else { watcher.keep(self) }
    }

    func unregister() {
        watcher?.detach(self)
        watcher?.release(self)
    }
}
