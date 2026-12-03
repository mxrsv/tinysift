import AppKit
import SwiftUI
import UniformTypeIdentifiers

// The Browsers page's profile list (B13, B15, B34, R15). Mock
// `dirA`, `profRow`; `extra.css` `.bl`, `.bh`, `.bp`: a browser with several
// profiles is a band (its logo, its name, `Running`) over one row per profile (the avatar, the name over the signed-in email or
// "Not signed in", the Space figure over the cookie count); a browser with one profile is one row with its logo. A click shows the
// profile's detail beside the list and starts nothing (FE-I2). The picked row takes the tables' picked fill and bar, as Large Files'.
//
// Public API
//   LookBrowsersList(page:browsers:selected:)    the list column, scrolling inside the page
//   BrowserPictures                              the browsers' app icons and the account photos, read once per run

struct LookBrowsersList: View {
    let page: BrowsersPageModel
    let browsers: BrowsersState
    let selected: BrowserProfileKey?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                ForEach(page.groups) { group in
                    if group.profiles.count > 1 {
                        LookGroupBand(title: group.browser.name, logo: BrowserPictures.icon(group.browser.bundleID)) {
                            if group.browser.isRunning { LookRunningChip() }
                        }
                        .padding(.top, group.id == page.groups.first?.id ? 0 : Theme.Space.s1)
                    }
                    ForEach(group.profiles) { profile in
                        LookBrowserProfileRow(profile: profile, picked: profile.key == selected) { browsers.select(profile.key) }
                    }
                }
            }
            .padding(.bottom, browsers.notice == nil ? 0 : LookFloatingNotice.clearance)
        }
        .scrollIndicators(.never)
    }
}

/// One profile (mock `.bp`): a solo browser shows its logo and name; a profile its avatar, name and account under its band.
private struct LookBrowserProfileRow: View {
    let profile: BrowserProfileModel
    let picked: Bool
    let pick: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            avatar.frame(width: LookBrowsersMetrics.avatar)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.scaled(.base)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
                if !profile.solo {
                    Text(profile.account ?? BrowsersCopy.notSignedIn).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3)
                        .lineLimit(1).truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            figures.fixedSize()
        }
        .padding(.leading, profile.solo ? Theme.Space.s2 : LookBrowsersMetrics.indent).padding(.trailing, Theme.Space.s2)
        .padding(.vertical, Theme.Space.s1)
        .frame(minHeight: LookBrowsersMetrics.row)
        .background { background }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: Theme.Radius.control, action: pick)
        .help(title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
    }

    private var title: String { profile.solo ? profile.browser.name : profile.name }

    @ViewBuilder private var avatar: some View {
        if profile.solo {
            Image(nsImage: BrowserPictures.icon(profile.browser.bundleID)).resizable().interpolation(.high).scaledToFit()
                .frame(width: Theme.LookSize.logo, height: Theme.LookSize.logo)
        } else {
            LookProfileAvatar(name: profile.name, picture: BrowserPictures.picture(profile.picture), tone: BrowserPictures.tone(profile.toneIndex))
        }
    }

    /// The Space figure over the cookies (mock `.bp .r`); a lock while macOS keeps the data private; `Scanning…` while it is read.
    @ViewBuilder private var figures: some View {
        if profile.locked {
            Image(systemName: "lock").font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
        } else if profile.space == .scanning {
            Text("Scanning…").font(.scaled(.second)).foregroundStyle(Theme.Look.ink3)
        } else {
            VStack(alignment: .trailing, spacing: 0) {
                Text(space).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink).numerals()
                if let cookies { Text(cookies).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).numerals() }
            }
            .lineLimit(1)
        }
    }

    private var space: String {
        guard let bytes = profile.space.bytes else { return BrowsersCopy.unread }
        return BrowsersCopy.bytes(bytes.bytes, floor: bytes.isFloor)
    }

    private var cookies: String? { profile.privacy.counts.map { BrowsersCopy.cookies($0.cookies) } }

    @ViewBuilder private var background: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        if picked {
            shape.fill(LinearGradient(colors: [Theme.Look.pickRowLeading, Theme.Look.pickRowTrailing], startPoint: .leading, endPoint: .trailing))
                .overlay(alignment: .leading) { LookPickBar() }
        } else if hovering {
            shape.fill(Theme.Look.hover)
        }
    }

    private var spoken: String {
        [profile.solo ? profile.browser.name : "\(profile.name), \(profile.browser.name)", profile.solo ? nil : profile.account ?? BrowsersCopy.notSignedIn,
         profile.locked ? BrowsersCopy.accessTitle : space, cookies].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The pictures the page draws, read once per run: a browser's icon by its bundle id (the system's generic app icon when it is not
/// installed), an account photo by its path, and a profile's tone.
@MainActor enum BrowserPictures {
    private static var icons: [String: NSImage] = [:]
    private static var pictures: [String: NSImage] = [:]

    static func icon(_ bundleID: String) -> NSImage {
        if let kept = icons[bundleID] { return kept }
        let image = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSWorkspace.shared.icon(for: .application)
        icons[bundleID] = image
        return image
    }

    static func picture(_ path: String?) -> NSImage? {
        guard let path else { return nil }
        if let kept = pictures[path] { return kept }
        let image = NSImage(contentsOfFile: path)
        if let image { pictures[path] = image }
        return image
    }

    /// The browser keeps a colour for the profile: one of the page's part tones in its order, never a typed colour (DESIGN.md).
    static func tone(_ index: Int?) -> Color? {
        guard let index else { return nil }
        return Theme.Look.parts[index % Theme.Look.parts.count]
    }
}
