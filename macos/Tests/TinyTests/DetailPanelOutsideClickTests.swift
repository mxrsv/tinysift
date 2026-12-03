import AppKit
import Foundation

/// A click outside an open detail panel closes it (owner, 2026-11-17; `DetailPanelOutsideClick`): a press on the panel, on a control
/// that keeps it, in the title bar or in another window leaves it open; a press anywhere else closes it on its release, never on the
/// press. Real views in a real window, fed made-up presses; nothing is clicked on screen.
@MainActor enum DetailPanelOutsideClickTests {
    static func run() throws {
        try theRuleCountsOnlyTheContentOutsideThePanelAndItsControls()
        try aPressOutsideClosesOnItsRelease()
        try aControlScrolledOutOfSightKeepsNothing()
        print("PASS: 3 detail panel outside-click checks (a press on the panel, on a control that keeps it, in the title bar or in another window keeps the panel; one outside closes it on its release, once; a control scrolled out of sight keeps nothing, one in sight keeps it)")
    }

    // MARK: Fixtures

    private static let content = CGRect(x: 0, y: 0, width: 800, height: 600)
    /// The panel on the right, a row on the left, in window coordinates (origin at the bottom left).
    private static let panel = CGRect(x: 400, y: 0, width: 400, height: 600)
    private static let row = CGRect(x: 20, y: 500, width: 300, height: 30)

    private static func window() -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: content, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    private static func probe(_ frame: CGRect, watcher: DetailPanelClickWatcher, close: (() -> Void)?) -> DetailPanelProbeView {
        let view = DetailPanelProbeView(frame: frame)
        view.watcher = watcher
        view.close = close
        return view
    }

    private static func event(_ type: NSEvent.EventType, at point: CGPoint, in window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                           eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
    }

    /// Presses and releases at `point`; returns how many times the panel was closed.
    private static func click(_ watcher: DetailPanelClickWatcher, at point: CGPoint, in window: NSWindow, closes: () -> Int) -> Int {
        let before = closes()
        watcher.hear(event(.leftMouseDown, at: point, in: window))
        watcher.hear(event(.leftMouseUp, at: point, in: window))
        return closes() - before
    }

    // MARK: Checks

    private static func theRuleCountsOnlyTheContentOutsideThePanelAndItsControls() throws {
        typealias R = DetailPanelOutsideClick
        try check(R.closes(at: CGPoint(x: 200, y: 300), content: content, panel: panel, keeping: [row]), "a press on the page closes")
        try check(!R.closes(at: CGPoint(x: 600, y: 300), content: content, panel: panel, keeping: [row]), "a press on the panel keeps it")
        try check(!R.closes(at: CGPoint(x: 100, y: 510), content: content, panel: panel, keeping: [row]),
                  "a press on a control that keeps it (the row it opened on, another row) keeps it")
        try check(!R.closes(at: CGPoint(x: 200, y: 610), content: content, panel: panel, keeping: [row]),
                  "a press in the title bar, outside the content, keeps it: the window moves")
    }

    private static func aPressOutsideClosesOnItsRelease() throws {
        let window = window()
        defer { window.close() }
        let other = Self.window()
        defer { other.close() }
        let watcher = DetailPanelClickWatcher()
        var closed = 0
        let page = NSView(frame: content)
        window.contentView = page
        page.addSubview(probe(row, watcher: watcher, close: nil))
        let surface = probe(panel, watcher: watcher, close: { closed += 1 })
        page.addSubview(surface)

        try check(click(watcher, at: CGPoint(x: 600, y: 300), in: window) { closed } == 0, "a click on the panel keeps it")
        try check(click(watcher, at: CGPoint(x: 100, y: 510), in: window) { closed } == 0, "a click on a row keeps it (the row switches it)")
        try check(click(watcher, at: CGPoint(x: 200, y: 300), in: other) { closed } == 0, "a click in another window keeps it")
        // A surface over every page (the action toast) keeps it too, though no page handed it this watcher (audit U10, 2026-11-24).
        let toast = DetailPanelEverywhereProbeView(frame: CGRect(x: 150, y: 20, width: 200, height: 40))
        page.addSubview(toast)
        DetailPanelKeptEverywhere.views.add(toast)
        try check(click(watcher, at: CGPoint(x: 200, y: 40), in: window) { closed } == 0, "a click on a surface over every page keeps it")
        toast.removeFromSuperview()
        try check(click(watcher, at: CGPoint(x: 200, y: 40), in: window) { closed } == 1, "and the same spot closes it once that surface is gone")
        closed = 0

        watcher.hear(event(.leftMouseDown, at: CGPoint(x: 200, y: 300), in: window))
        try check(closed == 0, "a press outside does not close yet: what it was aimed at must not move before the release")
        watcher.hear(event(.leftMouseUp, at: CGPoint(x: 200, y: 300), in: window))
        try check(closed == 1, "its release closes the panel")
        watcher.hear(event(.leftMouseUp, at: CGPoint(x: 200, y: 300), in: window))
        try check(closed == 1, "a release with no press outside before it closes nothing")

        watcher.hear(event(.leftMouseDown, at: CGPoint(x: 200, y: 300), in: window))
        watcher.hear(event(.leftMouseDown, at: CGPoint(x: 600, y: 300), in: window))
        watcher.hear(event(.leftMouseUp, at: CGPoint(x: 600, y: 300), in: window))
        try check(closed == 1, "each press decides afresh: one on the panel after one outside keeps it")

        surface.removeFromSuperview()
        try check(click(watcher, at: CGPoint(x: 200, y: 300), in: window) { closed } == 0, "a panel that left the window hears nothing")
    }

    /// A row a list has scrolled out of sight still has its frame where the page's header is; a press there must close the panel.
    private static func aControlScrolledOutOfSightKeepsNothing() throws {
        let window = window()
        defer { window.close() }
        let watcher = DetailPanelClickWatcher()
        var closed = 0
        let page = NSView(frame: content)
        window.contentView = page
        let scroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
        let document = NSView(frame: CGRect(x: 0, y: 0, width: 400, height: 900))
        scroll.documentView = document
        page.addSubview(scroll)
        let hiddenRow = probe(CGRect(x: 0, y: 400, width: 400, height: 30), watcher: watcher, close: nil)
        let shownRow = probe(CGRect(x: 0, y: 100, width: 400, height: 30), watcher: watcher, close: nil)
        document.addSubview(hiddenRow)
        document.addSubview(shownRow)
        page.addSubview(probe(panel, watcher: watcher, close: { closed += 1 }))
        scroll.contentView.scroll(to: .zero)
        let underRow = hiddenRow.convert(CGPoint(x: 100, y: 15), to: nil)
        try check(!scroll.frame.contains(underRow), "the row's frame lies outside the list's visible part")
        try check(click(watcher, at: underRow, in: window) { closed } == 1, "a press where only a hidden row's frame lies closes the panel")
        try check(click(watcher, at: shownRow.convert(CGPoint(x: 100, y: 15), to: nil), in: window) { closed } == 0,
                  "a row in sight in the same list keeps it")
    }
}
