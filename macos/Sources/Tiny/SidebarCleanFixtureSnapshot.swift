#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The sidebar's drag scene (`sidebar-drag`) and the fixture-only review sheet scenes (`review-*`), split out of `Snapshot.swift` to keep
/// it under the file-size limit: the scene sets they answer to and the functions that render them.
extension Main {
    /// Scenes that render the fixture-only review sheet from `DisplayCleanEngine` data.
    static let fixtureReviewScenes: Set<SnapshotScene> = [.reviewFixture, .reviewAll, .reviewEmpty, .reviewRules, .reviewScope, .reviewFailed,
                                                                          .reviewClean]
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
            guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: url, options: .atomic)
        }
        guard failures == 0 else { throw NSError(domain: "Tiny", code: 6, userInfo: [NSLocalizedDescriptionKey: "\(failures) sidebar drag checks failed"]) }
    }

    /// Fixture data (`DisplayCleanEngine`) through the fixture-only review sheet: nothing is scanned or moved.
    /// `-min` renders at the sheet's minimum size; `review-all` is tall and expanded so every row can be checked.
    @MainActor static func renderFixtureReview(_ scene: SnapshotScene, minimum: Bool, markers: URL, to url: URL) async throws {
        let actions = ActionState(terminate: { _, _ in .alreadyExited }, quitApp: { _ in .alreadyExited },
                                  marker: InFlightMarker(directory: markers))
        // `review-failed`: the rules were readable at the scan, then the store failed on the next read.
        let engine = DisplayCleanEngine(protection: scene == .reviewFailed ? .failsAfterFirstRead : .rules(ReviewFixture.rules()))
        let clean = CleanState(engine: engine, actions: actions, defaults: cleanDefaults)
        await ReviewFixture.prepare(clean, selecting: scene == .reviewEmpty ? [] : scene == .reviewClean ? ReviewFixture.routes : ReviewFixture.selection)
        if scene == .reviewFailed { await clean.loadProtection(rebuildingPreview: false)?.value }
        let panel: ProtectionPanel = scene == .reviewRules ? .rules : scene == .reviewScope ? .keep(candidateID: "rust-a") : .none
        let everyID = Set(clean.categories.flatMap(\.candidates).map(\.id))
        let expanded: Set<String> = scene == .reviewAll ? everyID : scene == .reviewFixture ? ["rust-a", "cache-old"]
            : scene == .reviewClean ? ["runtime-ios"] : []
        let fixture = ReviewFixtureContext(expanded: expanded, panel: panel, revealNote: { CleanCopy.mockReveal($0, home: ReviewFixture.home) })
        var size = minimum ? CleanReviewSheet.minimumSize : CleanReviewSheet.defaultSize
        if scene == .reviewAll { size.height = 6800 }
        if scene == .reviewClean { size.height = 1180 }
        try await render(CleanReviewSheet(clean: clean, actions: actions, fixture: fixture).background(Theme.tile)
                            .environment(\.reviewHome, ReviewFixture.home),
                         size: NSSize(width: size.width, height: size.height), to: url)
        print("Rendered the fixture review sheet (\(scene.rawValue), \(Int(size.width)) × \(Int(size.height))) to \(url.path)")
    }
}
#endif
