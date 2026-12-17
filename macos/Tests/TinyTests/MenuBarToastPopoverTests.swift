import AppKit
import SwiftUI

/// The alert toast's popover, shown for real from a transparent window. A full-size popover hands the arrow's room back to its content
/// as safe area, so one that takes its size from the content counts that room twice: the toast sat in the corner of a popover 26 pt
/// too wide and too tall, while every check of the toast's words and every scene of its face passed (2026-12-17).
@MainActor enum MenuBarToastPopoverTests {
    static func run() async throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 200, y: 400, width: 120, height: 22), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.orderFrontRegardless()
        defer { window.close() }
        guard let anchor = window.contentView else { return try check(false, "the anchor window has a content view") }
        // A short line and a long one, as a full disk's toast and a run-out's.
        for line in ["53.33 GB free of 494.38 GB", "Claude Code weekly runs out ~Sun 18:00, resets Mon 09:00"] {
            let toast = VStack(alignment: .leading, spacing: 2) {
                Text("Startup disk almost full")
                Text(line)
            }
            .fixedSize().padding(12).background(Color.black)
            let wanted = NSHostingController(rootView: toast).sizeThatFits(in: NSSize(width: 4_000, height: 4_000))
            let popover = MenuBarToastPopover.make(toast)
            popover.animates = false
            popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
            defer { popover.close() }
            popover.contentViewController?.view.window?.alphaValue = 0
            try check(popover.isShown, "the toast's popover shows")
            try check(popover.hasFullSizeContent, "the toast's fill runs on into the arrow (T5)")
            // The content reports its size once it is in the window.
            try await Task.sleep(for: .milliseconds(700))
            let size = popover.contentSize
            try check(abs(size.width - wanted.width) < 2 && abs(size.height - wanted.height) < 2,
                      "the popover is its toast's size: the toast wants \(wanted.width) x \(wanted.height), the popover is \(size.width) x \(size.height)")
        }
        print("PASS: 1 toast popover check (a shown popover is its toast's size, short and long, with the fill in the arrow)")
    }
}
