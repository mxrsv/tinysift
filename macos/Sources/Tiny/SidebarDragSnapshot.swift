#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The sidebar's drag scene (`sidebar-drag`), split out of `Snapshot.swift` to keep it under the file-size limit.
extension Main {
    /// Drives the sidebar's drag handle with synthesized events on an offscreen window at its minimum size: the width follows
    /// the pointer within its limits while the window stays its original size. Throws on a mismatch.
    /// It never sends the mouse-up, so the saved width in the app's defaults is left alone.
    @MainActor static func renderSidebarDrag(markers: URL, to url: URL) async throws {
        let state = AppState(cleanEngine: DisplayCleanEngine(data: .matrix, protection: .rules(ReviewFixture.rules())),
                             storageEngine: DisplayStorageEngine(), uninstallEngine: DisplayUninstallEngine(), markerDirectory: markers,
                             cleanDefaults: cleanDefaults)
        state.screen = .storage
        let size = NSSize(width: ProcessesView.minimumWidth, height: ProcessesView.minimumHeight)
        let host = NSHostingView(rootView: ProcessesView(state: state, startsPolling: false).environment(\.playsEntryMotion, false))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: snapshotAppearance)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(500))
        var pending: [NSView] = [host], handle: NSView?
        while let view = pending.popLast() {
            if String(describing: type(of: view)).contains("HandleView") { handle = view }
            pending += view.subviews
        }
        guard let handle else { throw NSError(domain: "Tiny", code: 5, userInfo: [NSLocalizedDescriptionKey: "No sidebar handle in the view tree"]) }
        var failures = 0
        func drag(to x: CGFloat, expectSidebar: CGFloat, expectWindow: CGFloat) {
            let event = NSEvent.mouseEvent(with: .leftMouseDragged, location: NSPoint(x: x, y: 400), modifierFlags: [], timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            handle.mouseDragged(with: event)
            let ok = state.sidebarWidth == expectSidebar && window.frame.width == expectWindow
            if !ok { failures += 1 }
            print("\(ok ? "PASS" : "FAIL"): pointer at \(Int(x)) → sidebar \(Int(state.sidebarWidth)) (want \(Int(expectSidebar))), window \(Int(window.frame.width)) (want \(Int(expectWindow)))")
        }
        let minimum = ProcessesView.minimumWidth, narrow = AppState.sidebarWidths.lowerBound, wide = AppState.sidebarWidths.upperBound
        drag(to: 250, expectSidebar: 250, expectWindow: minimum)
        drag(to: 500, expectSidebar: wide, expectWindow: minimum)
        drag(to: 40, expectSidebar: narrow, expectWindow: minimum)
        drag(to: wide, expectSidebar: wide, expectWindow: minimum)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(500))
        try withExtendedLifetime(window) {
            host.layoutSubtreeIfNeeded()
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileWriteUnknown) }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            CutTextCensus.report(size: host.bounds.size)
            guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: url, options: .atomic)
        }
        guard failures == 0 else { throw NSError(domain: "Tiny", code: 6, userInfo: [NSLocalizedDescriptionKey: "\(failures) sidebar drag checks failed"]) }
    }
}
#endif
