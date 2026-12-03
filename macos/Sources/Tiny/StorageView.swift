import AppKit
import SwiftUI
import TinyEngine

/// The macOS folder picker, directories only. A chosen folder becomes a new scan root.
@MainActor enum StorageFolderPicker {
    static func choose(then storage: StorageState) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Scan"
        panel.message = "Choose a folder to see what takes space. Storage Explorer only reads it."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Core refuses a root with a symlinked ancestor (/tmp is /private/tmp), so scan the real path.
        storage.scan(url.resolvingSymlinksInPath().path)
    }
}
