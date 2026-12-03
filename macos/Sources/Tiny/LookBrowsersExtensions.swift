import AppKit
import SwiftUI
import TinyEngine

// A profile's extensions on the Browsers page (B17, R9). Mock
// `extBlock`, `flag`; `extra.css` `.xr`: the extensions the person installed,
// flagged first, each with its quiet line ("Disabled", the warning "Not updated in 1 year", or when it was updated; never "Unused"), its
// size and a `Remove in <Browser>` icon button. Nothing here removes an extension: the button opens `chrome://extensions/?id=<id>` in
// that browser, where the person removes it (deleting its folder makes Chrome re-download it). Safari's extensions live inside apps;
// Firefox's are not read.
//
// Public API
//   LookBrowserExtensions(profile:)           the card, nothing for a browser whose extensions are not read
//   BrowserExtensionPage.url(for:)            the browser's page of one extension, nil for an id that is not one
//   BrowserExtensionPage.open(_:in:)          opens it in the profile's browser

struct LookBrowserExtensions: View {
    let profile: BrowserProfileModel

    var body: some View {
        switch profile.browser.kind {
        case .safari:
            card(count: nil) { LookBrowserLine(symbol: "info.circle", text: BrowsersCopy.safariExtensions) }
        case .firefox:
            EmptyView()
        case .chrome, .arc, .brave, .edge, .vivaldi, .opera:
            card(count: profile.extensions.count) {
                if profile.extensions.isEmpty {
                    LookBrowserLine(symbol: "checkmark.circle", tint: Theme.Look.ok, text: BrowsersCopy.noExtensions)
                } else {
                    ForEach(profile.extensions, id: \.id) { item in LookBrowserExtensionRow(item: item, profile: profile) }
                }
            }
        }
    }

    private func card(count: Int?, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: "puzzlepiece.extension").font(.icon(.small, .value)).foregroundStyle(Theme.Look.ink2).accessibilityHidden(true)
                Text(BrowsersCopy.extensionsTitle).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink).accessibilityAddTraits(.isHeader)
                if let count { Text(String(count)).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).numerals() }
                Spacer(minLength: 0)
            }
            .frame(minHeight: Theme.LookSize.smallControl)
            content()
        }
        .padding(Theme.Space.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lookCard()
    }
}

/// One extension (mock `.xr`): its mark, its name over its quiet line, its size, and the button that opens it in the browser.
private struct LookBrowserExtensionRow: View {
    let item: FfiBrowserExtension
    let profile: BrowserProfileModel
    @State private var hovering = false

    var body: some View {
        let browser = profile.browser.shortName
        let flag = BrowsersCopy.extensionFlag(item)
        HStack(spacing: Theme.Space.s3) {
            // Core gives no icon for an extension: the symbol every extension shares (FE-K3), not a drawn stand-in.
            Image(systemName: "puzzlepiece.extension.fill").font(.icon(.medium)).foregroundStyle(Theme.Look.ink3)
                .frame(width: Theme.LookSize.logo).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.name).font(.scaled(.base)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
                if item.stale, !item.disabled {
                    HStack(spacing: Theme.Space.s1) {
                        Image(systemName: "exclamationmark.circle").font(.icon(.small, .value)).accessibilityLabel("Warning")
                        Text(flag)
                    }
                    .font(.scaled(.second)).foregroundStyle(Theme.Look.warning).lineLimit(1)
                } else if !flag.isEmpty {
                    Text(flag).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(BrowsersCopy.bytes(item.sizeBytes)).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink2).numerals()
                .lineLimit(1).fixedSize()
            LookIconButton(symbol: "arrow.up.forward.app", label: "Remove \(item.name) in \(browser)") {
                BrowserExtensionPage.open(item.id, in: profile)
            }
            .help("\(BrowsersCopy.removeIn(browser)). \(BrowsersCopy.removeHelp(browser))")
            .disabled(BrowserExtensionPage.url(for: item.id) == nil)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Theme.LookSize.tableRow)
        .background(hovering ? Theme.Look.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .padding(.horizontal, -Theme.Space.s2)
        .onHover { hovering = $0 }
        .help(item.name)
        .accessibilityElement(children: .combine)
    }
}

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
