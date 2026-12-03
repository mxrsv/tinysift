#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// Get apps and Updates snapshot scenes over the approved mock's data (apps-actions.html, 2026-10-25). Nothing is fetched,
/// previewed or run: the views take plain values, so a scene only picks them. Counts are Homebrew's real 30-day figures; versions
/// and download hosts are placeholders, as in the mock. Icons come from `/Applications` where the app is installed, else the generic one.
enum CaskFixture {
    private struct Entry {
        let token: String
        let name: String
        let blurb: String
        let group: CaskApp.Group
        var availability = CaskApp.Availability.available
        /// What `brew info` would report; only apps that can be installed need them.
        var version = ""
        var host = ""
    }

    /// Alphabetical, as a hand-picked list might arrive: the view orders each group by installs.
    private static let catalogue: [Entry] = [
        Entry(token: "brave-browser", name: "Brave", blurb: "Browser", group: .more, version: "1.73.89", host: "updates-cdn.bravesoftware.com"),
        Entry(token: "chatgpt", name: "ChatGPT", blurb: "Chat app from OpenAI", group: .more, version: "1.2024.318", host: "persistent.oaistatic.com"),
        Entry(token: "cursor", name: "Cursor", blurb: "Code editor", group: .recommended, availability: .onThisMac),
        Entry(token: "ghostty", name: "Ghostty", blurb: "Terminal emulator", group: .recommended, version: "1.0.1", host: "release.files.ghostty.org"),
        Entry(token: "iterm2", name: "iTerm2", blurb: "Terminal with split panes", group: .recommended, version: "3.5.10", host: "iterm2.com"),
        Entry(token: "lm-studio", name: "LM Studio", blurb: "Run language models locally", group: .more, version: "0.3.5", host: "installers.lmstudio.ai"),
        Entry(token: "obsidian", name: "Obsidian", blurb: "Notes", group: .more, availability: .onThisMac),
        Entry(token: "raycast", name: "Raycast", blurb: "Launcher", group: .recommended, availability: .onThisMac),
        Entry(token: "rectangle", name: "Rectangle", blurb: "Snap windows with shortcuts", group: .recommended, version: "0.83", host: "github.com"),
        Entry(token: "visual-studio-code", name: "Visual Studio Code", blurb: "Code editor", group: .recommended, version: "1.95.0",
              host: "update.code.visualstudio.com"),
    ]

    static let apps: [CaskApp] = catalogue.map {
        CaskApp(id: $0.token, name: $0.name, blurb: $0.blurb, group: $0.group, availability: $0.availability)
    }

    /// Homebrew's public 30-day cask installs, read 2026-10-25.
    static let counts: [String: Int] = [
        "visual-studio-code": 36_857, "ghostty": 29_531, "iterm2": 18_776, "rectangle": 9_973, "chatgpt": 12_935, "brave-browser": 7_966,
        "lm-studio": 5_914,
    ]

    static let updates: [CaskUpdate] = [
        CaskUpdate(id: "cursor", name: "Cursor", from: "0.41.3", to: "0.42.0", isRunning: true),
        CaskUpdate(id: "obsidian", name: "Obsidian", from: "1.6.7", to: "1.7.4", isRunning: false, appPath: "/Applications/Obsidian.app"),
        CaskUpdate(id: "postman", name: "Postman", from: "11.2.0", to: "11.9.1", isRunning: false),
    ]

    /// Real versions from this Mac's `brew outdated` (2026-10-26): the longest ones must show in full, one above the other.
    static let longUpdates: [CaskUpdate] = [
        CaskUpdate(id: "google-chrome", name: "Google Chrome", from: "156.0.8078.47", to: "156.0.8078.58", isRunning: false,
                   appPath: "/Applications/Google Chrome.app"),
        CaskUpdate(id: "github", name: "GitHub Desktop", from: "3.6.6", to: "3.6.9-e0ba6bb8", isRunning: false, appPath: "/Applications/GitHub Desktop.app"),
        CaskUpdate(id: "gonhanh", name: "Gõ Nhanh", from: "1.0.157", to: "1.0.165", isRunning: false),
        CaskUpdate(id: "visual-studio-code", name: "Visual Studio Code", from: "1.139.1", to: "1.143.1", isRunning: false,
                   appPath: "/Applications/Visual Studio Code.app"),
    ]

    /// This Mac's real case (2026-10-26): Homebrew still lists updates for EVKey, Mos and RepoBar, whose apps are gone (dangling Caskroom
    /// records), next to one that is installed. The list leaves the three out; a review that meets them leaves them unticked and says
    /// TinySift could not find them.
    static let missingUpdates: [CaskUpdate] = [
        CaskUpdate(id: "evkey", name: "EVKey", from: "3.3.8", to: "3.3.10", isRunning: false, appPath: "/Applications/EVKeyMac.app", appMissing: true),
        CaskUpdate(id: "firefox", name: "Firefox", from: "150.0.3", to: "158.0.1", isRunning: false, appPath: "/Applications/Firefox.app"),
        CaskUpdate(id: "mos", name: "Mos", from: "3.5.0", to: "4.2.1", isRunning: false, appPath: "/Applications/Mos.app", appMissing: true),
        CaskUpdate(id: "repobar", name: "RepoBar", from: "0.4.0", to: "0.10.3", isRunning: false, appPath: "/Applications/RepoBar.app", appMissing: true),
    ]

    static var ghostty: CaskApp { app("ghostty") }

    static func app(_ token: String) -> CaskApp {
        guard let app = apps.first(where: { $0.id == token }) else { preconditionFailure("No fixture app \(token)") }
        return app
    }

    static func installPreview(_ app: CaskApp, needsAdministrator: Bool = false, warnings: [CaskEnvWarning] = []) -> CaskInstallPreview {
        let entry = catalogue.first { $0.token == app.id }
        return CaskInstallPreview(previewId: "fixture-\(app.id)", app: app, version: entry?.version ?? "1.0", downloadHost: entry?.host ?? "github.com",
                                  command: "brew install --cask \(app.id)", needsAdministrator: needsAdministrator, lifetime: 300, warnings: warnings)
    }

    static func updatePreview(warnings: [CaskEnvWarning] = [], updates: [CaskUpdate] = CaskFixture.updates) -> CaskUpdatePreview {
        CaskUpdatePreview(previewId: "fixture-updates", updates: updates, lifetime: 300, warnings: warnings)
    }

    /// What a user's `~/.homebrew/brew.env` can set that the core relies on; the home folder is this Mac's, as the core reports it.
    static let envWarnings = [
        CaskEnvWarning(file: NSHomeDirectory() + "/.homebrew/brew.env", variable: "HOMEBREW_NO_SUDO"),
        CaskEnvWarning(file: "/opt/homebrew/etc/homebrew/brew.env", variable: "HOMEBREW_NO_AUTO_UPDATE"),
    ]

    /// What `AppsScreen` would show: the real icon of an app this Mac has, nothing (the placeholder) for the rest. An update carries
    /// the core's path (only Obsidian does here); the apps the Mac has are found under /Applications by name. Either must pass
    /// `InstalledBundle`, so an app this Mac does not have shows the placeholder.
    @MainActor static func icon(for token: String) -> NSImage? {
        let onThisMac = apps.first { $0.id == token && $0.availability == .onThisMac }.map { "/Applications/\($0.name).app" }
        guard let path = (updates + longUpdates + missingUpdates).first(where: { $0.id == token })?.appPath ?? onThisMac, InstalledBundle.accepts(path: path) else { return nil }
        return NSWorkspace.shared.icon(forFile: path)
    }
}

/// The Apps screen without its sidebar: header and one tab's content, as `ProcessesView` lays them out.
private struct CaskScreenFixture<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: ResourceLayout.gap) {
            ScreenHeader(title: AppState.Screen.apps.rawValue, subtitle: "") {
                Button {} label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.clockwise").font(.icon(.small, weight: .medium))
                        Text("Refresh")
                    }
                }
                .buttonStyle(SmartCleanButtonStyle(kind: .ghost)).focusEffectDisabled()
            }
            content
        }
        .padding(Theme.Space.s6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Backdrop())
        .tint(Theme.accentFill)
        .foregroundStyle(Theme.text)
    }
}

extension Main {
    static let caskScenes: Set<SnapshotScene> = [.appsGetReview, .appsGetAdmin, .appsGetWarning,
                                                 .appsUpdates, .appsUpdatesReview, .appsUpdatesBlocked,
                                                 .appsUpdatesWarning, .appsUpdatesWorking, .appsUpdatesWorkingNext, .appsUpdatesDone, .appsUpdatesFailed,
                                                 .appsNoBrew, .appsGetLoading, .appsGetUnread, .appsUpdatesLoading, .appsUpdatesUnread, .appsUpdatesLong, .appsUpdatesReviewMissing]

    /// `apps-get-review`, `apps-get-admin` and `apps-get-warning`: the install sheet, the one for a cask that needs a password, and
    /// the one with `brew.env` warnings.
    /// `apps-updates`, `apps-updates-review`, `apps-updates-working`, `apps-updates-working-next`, `apps-updates-done` and
    /// `apps-updates-failed` follow the update story: Cursor is running and is left out of the run; Obsidian then Postman run one at a
    /// time (`-working` is on Obsidian, `-working-next` on Postman); in `-failed` Postman did not update. `apps-updates-blocked` is the
    /// review with Cursor ticked, which Homebrew cannot replace while it runs; `apps-updates-warning` the one with `brew.env` warnings.
    /// `apps-nobrew`: Get apps on a Mac without Homebrew. `apps-get-loading` and `apps-updates-loading`: a list being read;
    /// `apps-get-unread` and `apps-updates-unread`: a list that could not be read, with Try Again. `apps-updates-versions`: real version
    /// strings from this Mac (Chrome, GitHub Desktop) that must show in full, with one app that has no icon path.
    /// `apps-updates-review-missing`: the review of updates whose app TinySift could not find (unticked, one installed app ticked).
    @MainActor static func renderCask(_ scene: SnapshotScene, minimum: Bool, to url: URL) async throws {
        let ghostty = CaskFixture.ghostty, preview = CaskFixture.installPreview(ghostty)
        let icon: @MainActor (String) -> NSImage? = CaskFixture.icon
        let size = NSSize(width: (minimum ? ProcessesView.minimumWidth : ProcessesView.defaultWidth) - AppState.defaultSidebarWidth,
                          height: minimum ? ProcessesView.minimumHeight : ProcessesView.defaultHeight)
        let unreadMessage = CaskStateCopy.listError(CaskBridgeError(detail: "The installed app list is unreadable."))
        let updates = { (activity: UpdatesActivity?) in
            CaskScreenFixture {
                UpdatesView(updates: CaskFixture.updates, activity: activity, icon: icon, stop: {}, update: { _ in }, updateAll: {}, dismiss: {})
            }
        }
        switch scene {
        case .appsUpdates: try await render(updates(nil), size: size, to: url)
        case .appsUpdatesReviewMissing:
            try await renderSheet(CaskUpdateSheet(preview: CaskFixture.updatePreview(updates: CaskFixture.missingUpdates), selection: ["firefox"], canConfirm: true,
                                                  icon: icon, toggle: { _ in }, cancel: {}, confirm: {}), width: CaskUpdateSheet.width, to: url)
        case .appsUpdatesLong:
            try await render(CaskScreenFixture {
                UpdatesView(updates: CaskFixture.longUpdates, icon: icon, update: { _ in }, updateAll: {}, dismiss: {})
            }, size: size, to: url)
        case .appsUpdatesWorking:
            try await render(updates(.working(queue: ["obsidian", "postman"], stage: .downloading, current: "obsidian")), size: size, to: url)
        case .appsUpdatesWorkingNext:
            try await render(updates(.working(queue: ["obsidian", "postman"], stage: .installing, current: "postman")), size: size, to: url)
        case .appsUpdatesDone:
            try await render(updates(.finished(CaskRunReport(done: ["obsidian", "postman"], failed: [], skipped: ["cursor"]))), size: size, to: url)
        case .appsUpdatesFailed:
            let failure = CaskRunReport.Failure(token: "postman", problem: "Homebrew could not download Postman.",
                                                recovery: "Check the network connection, then update it again.")
            try await render(updates(.finished(CaskRunReport(done: ["obsidian"], failed: [failure], skipped: ["cursor"]))), size: size, to: url)
        case .appsGetLoading: try await render(CaskScreenFixture { CaskListStage(tab: .getApps, phase: .loading) }, size: size, to: url)
        case .appsUpdatesLoading:
            try await render(CaskScreenFixture { CaskListStage(tab: .updates, phase: .loading) }, size: size, to: url)
        case .appsGetUnread:
            try await render(CaskScreenFixture { CaskListStage(tab: .getApps, phase: .failed(unreadMessage)) }, size: size, to: url)
        case .appsUpdatesUnread:
            try await render(CaskScreenFixture { CaskListStage(tab: .updates, phase: .failed(unreadMessage)) }, size: size, to: url)
        case .appsNoBrew:
            try await render(CaskScreenFixture { HomebrewMissingView(checkAgain: {}) }, size: size, to: url)
        case .appsGetReview, .appsGetAdmin, .appsGetWarning:
            let admin = scene == .appsGetAdmin
            let review = CaskFixture.installPreview(ghostty, needsAdministrator: admin, warnings: scene == .appsGetWarning ? Array(CaskFixture.envWarnings.prefix(1)) : [])
            let reason = admin ? CaskStateCopy.needsAdministrator(ghostty.name, command: review.command) : nil
            try await renderSheet(CaskInstallSheet(app: ghostty, preview: review, installs: CaskFixture.counts[ghostty.id], blockedReason: reason,
                                                   canConfirm: !admin, icon: icon, cancel: {}, confirm: {}), width: CaskInstallSheet.width, to: url)
        case .appsUpdatesReview, .appsUpdatesBlocked, .appsUpdatesWarning:
            // The state starts with the apps that are not running ticked; the blocked scene ticks Cursor too.
            let blocked = scene == .appsUpdatesBlocked
            let warnings = scene == .appsUpdatesWarning ? CaskFixture.envWarnings : []
            try await renderSheet(CaskUpdateSheet(preview: CaskFixture.updatePreview(warnings: warnings), selection: blocked ? ["cursor", "obsidian", "postman"] : ["obsidian", "postman"],
                                                  blockedReason: blocked ? CaskStateCopy.quitFirst(["Cursor"]) : nil, canConfirm: !blocked, icon: icon,
                                                  toggle: { _ in }, cancel: {}, confirm: {}), width: CaskUpdateSheet.width, to: url)
        default: throw CocoaError(.fileReadUnknown)
        }
        print("Rendered the fixture Apps screen (\(scene.rawValue)) to \(url.path)")
    }

    /// A sheet at its own height: the hosting view reports what the content needs at `width`.
    @MainActor private static func renderSheet(_ sheet: some View, width: CGFloat, to url: URL) async throws {
        let fitting = NSHostingView(rootView: sheet).fittingSize
        try await render(sheet, size: NSSize(width: width, height: ceil(fitting.height)), to: url)
    }
}
#endif
