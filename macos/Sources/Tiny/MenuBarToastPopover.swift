import AppKit
import SwiftUI

/// The popover an alert's toast shows in (spec 2026-12-16-menubar-toasts, T5). Its own file, so the native checks can show it.
///
/// The toast is measured here and the popover sized before it shows. A full-size popover hands the arrow's room back to its content
/// as safe area, so a size taken from the content (`sizingOptions = .preferredContentSize`) counts that room twice and draws the
/// toast in the corner of a popover 26 pt too wide and too tall.
@MainActor enum MenuBarToastPopover {
    static func make(_ view: some View) -> NSPopover {
        let content = NSHostingController(rootView: view)
        content.sizingOptions = []
        let fitting = content.sizeThatFits(in: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        let size = NSSize(width: fitting.width.rounded(.up), height: fitting.height.rounded(.up))
        // Without a frame of its own the content gets AppKit's 10 x 10 default at the show, whatever `contentSize` says.
        content.view.frame = NSRect(origin: .zero, size: size)
        let popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // Dark on either menu bar, as the board's popovers are.
        popover.appearance = NSAppearance(named: .darkAqua)
        // The fill runs on into the arrow, as the menu bar popover's strip does.
        popover.hasFullSizeContent = true
        popover.contentViewController = content
        popover.contentSize = size
        return popover
    }
}
