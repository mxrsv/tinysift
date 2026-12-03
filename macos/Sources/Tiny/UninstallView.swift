import AppKit
import SwiftUI
import TinyEngine
import UniformTypeIdentifiers

/// What a screen listing the installed apps owes them, on the Apps screen and on the new look's Applications page: it lists them
/// once on opening and again each second while core's gate is held elsewhere, and it holds the uninstall review's sheet, closing it
/// when a run finishes.
struct UninstallReviewHost: ViewModifier {
    let uninstall: UninstallState
    /// The reviewed app's group in the last process list, for the running banner's Quit; none by default.
    var runningGroup: UninstallReviewSheet.RunningGroup = { _ in nil }

    func body(content: Content) -> some View {
        content
            .task { uninstall.listIfNeeded() }
            // Core gives a write its gate alone and says nothing when it is free again, so a waiting list asks each second.
            .task(id: uninstall.isWaitingToList) {
                while uninstall.isWaitingToList, (try? await Task.sleep(for: .seconds(1))) != nil { await uninstall.listIfNeeded()?.value }
            }
            // `initial`: a screen shown again while a run sits finished closes its sheet too.
            .onChange(of: uninstall.phase, initial: true) { _, phase in if phase == .finished { uninstall.close() } }
            .sheet(isPresented: Binding(get: { uninstall.isOpen }, set: { if !$0 { uninstall.close() } })) {
                UninstallReviewSheet(uninstall: uninstall, runningGroup: runningGroup)
                    .interactiveDismissDisabled(uninstall.phase == .executing)
            }
    }
}

/// A green dot and "Running": status carries a label, never colour alone.
struct RunningPill: View {
    // The chip the new Applications page draws beside a running app (NL-F41).
    var body: some View { LookRunningChip() }
}

/// Finder's icon for a bundle path, read once per path. A missing path gets the generic app icon, not a document.
@MainActor enum InstalledAppIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(for path: String) -> NSImage {
        if let icon = cache[path] { return icon }
        let icon = FileManager.default.fileExists(atPath: path) ? NSWorkspace.shared.icon(forFile: path)
            : NSWorkspace.shared.icon(for: .applicationBundle)
        cache[path] = icon
        return icon
    }
}
