
import AppKit
import SwiftUI
import TinyEngine

/// The browser's own page of one extension, where the person removes it (B17).
@MainActor enum BrowserExtensionPage {
    /// `chrome://extensions/?id=<id>`; every Chromium browser here takes the `chrome://` scheme. Nil unless `id` is the 32 letters `a` to
    /// `p` an extension id is, so nothing else can reach the URL.
    static func url(for id: String) -> URL? {
        guard id.count == 32, id.allSatisfy({ ("a"..."p").contains($0) }) else { return nil }
        return URL(string: "chrome://extensions/?id=\(id)")
    }

    /// Opens the page in the profile's browser. The profile is named on the command line, which a browser reads only when this
    /// starts it; an open browser shows the page in the window it used last (the tooltip says so).
    static func open(_ id: String, in profile: BrowserProfileModel) {
        guard let url = url(for: id),
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: profile.browser.bundleID) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        if !profile.key.profileID.isEmpty { configuration.arguments = ["--profile-directory=\(profile.key.profileID)"] }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration)
    }
}

/// Opens Chrome's settings at its On-device AI switch, which removes the model.
@MainActor enum BrowserAISettings {
    static func open(in browser: BrowserIdentity) {
        guard let url = BrowsersCopy.aiSettingsURL,
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.bundleID) else { return }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }
}
