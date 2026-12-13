import AppKit

/// Whether Xcode is installed, asked of the system and injectable for checks (SC4): without it, simulator runtime images can
/// only be removed in System Settings, so their row offers Open System Settings… instead of a cleanup.
@MainActor struct XcodePresence {
    var isInstalled: @MainActor () -> Bool

    nonisolated static let bundleIdentifier = "com.apple.dt.Xcode"

    /// Launch Services knows an Xcode app anywhere on the Mac, not only in /Applications.
    static let system = XcodePresence { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) != nil }
    static let installed = XcodePresence { true }
    static let absent = XcodePresence { false }
}
