import AppKit
import QuickLookUI

/// Space on a file in the app opens the system Quick Look panel on it (DP1). The panel's data source is this object, so no
/// responder-chain plumbing is needed; one file at a time, and nothing is written to disk.
@MainActor
final class QuickLookPanel: NSObject, QLPreviewPanelDataSource {
    static let shared = QuickLookPanel()
    private var url: URL?

    var isVisible: Bool { QLPreviewPanel.shared()?.isVisible ?? false }

    /// Shows `path` in the panel, or points an open panel at it.
    func show(_ path: String) {
        guard let panel = QLPreviewPanel.shared() else { return }
        url = URL(fileURLWithPath: path)
        panel.dataSource = self
        panel.reloadData()
        if !panel.isVisible { panel.makeKeyAndOrderFront(nil) }
    }

    /// The row moved while the panel is open: it follows, and never opens by itself.
    func follow(_ path: String?) {
        guard isVisible, let path else { return }
        show(path)
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { 1 }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { url as NSURL? }
    }
}
