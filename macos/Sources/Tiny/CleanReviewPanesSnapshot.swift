#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// The three-pane Review sheet on a real `CleanState` driven by `CleanCardsLiveEngine`, rendered alone at the sheet's default
/// size or at its minimum (`-min`). A scene render, not the running app: the window around the sheet is not drawn.
enum CleanReviewPanesScene: String, CaseIterable {
    /// The mock's frame: Developer, opened on Project build files.
    case developer = "review-panes-developer"
    /// Opens on the largest group; App Caches' Review items and the private-looking ones start unticked.
    case caches = "review-panes-caches"
    /// Your files: nothing ticked ahead, a private-looking file listed.
    case files = "review-panes-files"
    /// Xcode & Simulators: a report-only category and a runtime without a path.
    case xcode = "review-panes-xcode"

    var screen: CleanCatalog.Screen {
        switch self {
        case .developer, .xcode: .developer
        case .caches: .cachesLogs
        case .files: .filesTrash
        }
    }

    var groupID: String? {
        switch self {
        case .developer: "out"
        case .caches: nil
        case .files: "downloads-old"
        case .xcode: "xc"
        }
    }
}

extension Main {
    @MainActor static func renderCleanReviewPanes(_ scene: CleanReviewPanesScene, minimum: Bool, markers: URL, to url: URL) async throws {
        let actions = ActionState(terminate: { _, _ in .alreadyExited }, quitApp: { _ in .alreadyExited }, marker: InFlightMarker(directory: markers))
        // The fixture dates are early October 2026; a fixed clock keeps "Idle for 21 days" from drifting.
        let now = Date(timeIntervalSince1970: TimeInterval(DisplayCleanEngine.day(2026, 10, 21)))
        let clean = CleanState(engine: CleanCardsLiveEngine(), actions: actions, defaults: cleanDefaults, now: { now })
        await clean.scanAll(screen: scene.screen)?.value
        let size = minimum ? CleanReviewPanesSheet.minimumSize : CleanReviewPanesSheet.defaultSize
        try await render(
            CleanReviewPanesSheet(clean: clean, screen: scene.screen, groupID: scene.groupID, onClean: { _, _ in }, onClose: {})
                .tint(Theme.accentFill).environment(\.reviewHome, ReviewFixture.home),
            size: NSSize(width: size.width, height: size.height), to: url)
        print("Rendered the Review sheet (\(scene.rawValue), \(Int(size.width)) × \(Int(size.height))) to \(url.path)")
    }
}
#endif
