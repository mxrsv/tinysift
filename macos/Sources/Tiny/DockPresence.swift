import AppKit

/// The Dock icon follows the main window: present while it is open, gone once it closes, so closing the window leaves
/// TinySift in the menu bar alone.
enum DockPresence {
    static func policy(mainWindowOpen: Bool) -> NSApplication.ActivationPolicy {
        mainWindowOpen ? .regular : .accessory
    }
}
