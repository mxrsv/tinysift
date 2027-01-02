import AppKit
import SwiftUI

/// Settings' sizes and spacing, direction B of the 2026-11-20 mock (SW5, SW6). Colours and radii are `Theme.Look` tokens; the steps
/// below are the mock's measures, named once so no page types its own.
enum SettingsStyle {
    static let pageInset = Theme.Space.s6
    /// Between a page's title and its first group, and between groups.
    static let titleGap = Theme.Space.s4
    static let groupSpacing: CGFloat = 22
    /// Between the row cards of a group, and between a group's heading and its first row.
    static let rowGap: CGFloat = 6
    static let headingGap: CGFloat = 2
    /// A row card: at least 52 pt, 14 pt in from its leading edge and 12 from its trailing one; its icon's box and the gap between a
    /// title and its note.
    static let rowMinHeight: CGFloat = 52
    static let rowLeading: CGFloat = 14
    static let rowTrailing: CGFloat = 12
    static let rowVertical = Theme.Space.s2
    static let rowIcon: CGFloat = 22
    static let noteGap: CGFloat = 2
    /// Menu Bar's picture cards: the gap between them and the width of the picked one's ring.
    static let cardGap = Theme.Space.s3
    static let pickedRing: CGFloat = 2
    /// A draggable row's grip.
    static let gripWidth: CGFloat = 10
    /// The main window's Settings tab (D282): the board's three rows are this wide, and the list of sections is this much of it.
    static let tabWidth: CGFloat = 810, sideList: CGFloat = 172
    /// A switch that cannot be changed is the same picture dimmed, so ON and OFF keep their own knob and side. At 0.4 a
    /// dimmed ON fell to a mid grey that read like OFF; at 0.6 its knob still stands 6:1 or more on its track.
    static let switchDisabledOpacity = 0.6
    /// Keyboard focus tints the face with the colour opposite it, at this share: dark on a light face, light on a dark one.
    static let switchFocusShare = 0.22
}

/// Settings, the main window's second tab (D282), over the window's own permission observations, Clean session and Sparkle: the sections as
/// a list at the leading edge, since a second row of tabs would stand under the first, and the picked section's page beside it.
struct SettingsView: View {
    let permissions: PermissionsState
    let clean: CleanState
    let updater: AppUpdater
    let metadata: AppMetadata
    /// The app's login item; nil in scenes and checks, whose General page then has no Open at login row.
    let launchAtLogin: LaunchAtLogin?
    /// What the scan schedule remembers, for Clean's status lines; a scene gives its own.
    let scanStore: ScheduledScanStore
    /// The startup disk's free space as the app last read it, for Clean's `When space runs low`.
    let freeSpace: () -> UInt64?
    let lowSpaceWaits: () -> Bool
    /// The newest release's row on Updates; nil in scenes of something else.
    let whatsNew: WhatsNewRelease?
    let whatsNewActions: WhatsNewActions
    @State private var section: SettingsSection
    @State private var protectionPanel: ProtectionPanel
    /// What is typed in the search field, and the match that was chosen (S5).
    @State private var query: String
    @State private var found: SearchWords.Setting?
    /// The row something outside Settings opened it on (`SettingsRoute.row`), marked as a found one is.
    @State private var asked: String?
    @Environment(\.appSettings) private var settings
    /// The app's alerts; without them there is no Alerts section.
    @Environment(\.alertMonitor) private var alerts
    /// A section asked for from outside, such as links from the main window.
    @ObservedObject private var route = SettingsRoute.shared
    @FocusState private var navigationFocus: SettingsSection?
    @FocusState private var protectionFocus: ProtectionFocus?

    init(permissions: PermissionsState, clean: CleanState, updater: AppUpdater,
         initialSection: SettingsSection = .initial, initialProtectionPanel: ProtectionPanel = .none,
         metadata: AppMetadata = .current(), launchAtLogin: LaunchAtLogin? = nil,
         scanStore: ScheduledScanStore = ScheduledScanStore(), query: String = "", freeSpace: @escaping () -> UInt64? = { nil }, lowSpaceWaits: @escaping () -> Bool = { false },
         whatsNew: WhatsNewRelease? = nil, whatsNewActions: WhatsNewActions = WhatsNewActions()) {
        self.permissions = permissions
        self.clean = clean
        self.updater = updater
        self.metadata = metadata
        self.launchAtLogin = launchAtLogin
        self.scanStore = scanStore
        self.freeSpace = freeSpace
        self.lowSpaceWaits = lowSpaceWaits
        self.whatsNew = whatsNew
        self.whatsNewActions = whatsNewActions
        _section = State(initialValue: initialSection)
        _query = State(initialValue: query)
        _protectionPanel = State(initialValue: initialProtectionPanel)
    }

    /// The pane's content, one page per section.
    private var pane: some View {
        Group {
            switch section {
            case .permissions: PermissionsSettingsView(permissions: permissions, clean: clean)
            case .general: GeneralSettingsView(launchAtLogin: launchAtLogin)
            case .menuBar: MenuBarSettingsView()
            case .monitor: MonitorSettingsView()
            case .alerts: AlertsSettingsView()
            case .agents: AgentsSettingsView()
            case .clean: CleanSettingsView(clean: clean, permissions: permissions, panel: $protectionPanel, focus: $protectionFocus, scanStore: scanStore,
                                           freeSpace: freeSpace, lowSpaceWaits: lowSpaceWaits)
            case .updates: UpdatesSettingsView(updater: updater, actions: clean.actions, whatsNew: whatsNew, whatsNewActions: whatsNewActions,
                                               // A row goes to the board, where a Kept rule being written could not say a refusal.
                                               waits: clean.protection.isWriting)
            case .about: AboutSettingsView(metadata: metadata)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var layout: some View {
        HStack(alignment: .top, spacing: 0) {
            LookSettingsSearch(query: $query, results: SettingsSearch.results(query, in: SettingsSearch.entries(alerts: alerts != nil, tuning: settings.alertTuning)),
                               chosen: found, choose: open) { list }
                .frame(width: SettingsStyle.sideList)
            pane.environment(\.settingsFound, found?.title ?? asked)
        }
        // The list's edge and the cards' stand on the board's: a page keeps `pageInset` on both sides of its cards.
        .padding(.leading, SettingsStyle.pageInset)
        .frame(maxWidth: SettingsStyle.tabWidth + 2 * SettingsStyle.pageInset)
        .padding(.top, SettingsStyle.pageInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var list: some View {
        LookSettingsSideList(sections: sections, selected: section, focus: $navigationFocus, select: pick)
    }

    /// A match opens its section with its row marked, until the search ends or another section is picked.
    private func open(_ result: SearchWords.Setting) {
        section = result.section
        asked = nil
        found = result
    }

    private func pick(_ picked: SettingsSection) {
        found = nil
        asked = nil
        section = picked
        navigationFocus = picked
    }

    var body: some View {
        layout
            // A kept-path dialog covers the sections too; changing sections cannot abandon an open rule operation. The `Board` tab waits
            // while a rule is written (`BoardTopBarHost`).
            .protectionPanels(clean: clean, panel: $protectionPanel, focus: $protectionFocus)
            .font(.scaled(.body))
            .tint(Theme.accentFill)
            .onAppear(perform: takeRoute)
            .onChange(of: route.section, takeRoute)
            .onChange(of: section, initial: true) { _, now in route.last = now }
            .onChange(of: query) { _, now in if now.isEmpty { found = nil } }
    }

    private func takeRoute() {
        guard let requested = route.section else { return }
        route.section = nil
        query = ""
        found = nil
        asked = route.row
        route.row = nil
        section = requested
        navigationFocus = nil
    }

    private var sections: [SettingsSection] {
        SettingsSection.listed(hasAlerts: alerts != nil)
    }
}

private struct SettingsFoundKey: EnvironmentKey { static let defaultValue: String? = nil }

extension EnvironmentValues {
    /// The title of the row a search chose: that row is marked and scrolled to (S5).
    var settingsFound: String? {
        get { self[SettingsFoundKey.self] }
        set { self[SettingsFoundKey.self] = newValue }
    }
}

/// Marks the row called `title` while a search has chosen it, and is what the page scrolls to.
private struct SettingsFoundMark: ViewModifier {
    let title: String
    @Environment(\.settingsFound) private var found

    func body(content: Content) -> some View {
        content.background {
            if found == title {
                RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.Look.pickFill).padding(.horizontal, -Theme.Space.s2)
                    .id(title).accessibilityHidden(true)
            }
        }
    }
}

extension View {
    func settingsFoundMark(_ title: String) -> some View { modifier(SettingsFoundMark(title: title)) }
}

/// A page's scrolling part, which goes to the row a search chose.
private struct SettingsScroll<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.settingsFound) private var found

    var body: some View {
        ScrollViewReader { reader in
            ScrollView { content }
                // After the page, which the same choice may have opened, is laid out.
                .task(id: found) { if let found { reader.scrollTo(found, anchor: .center) } }
        }
    }
}

/// A focused page beside the sections' list, which names it. Long content scrolls without moving the list. A page with
/// `pinned` keeps it above the groups, which scroll (Menu Bar's Preview, BR10).
struct SettingsPage<Content: View, Pinned: View>: View {
    let title: String
    let pinned: Pinned?
    let content: Content

    init(title: String, @ViewBuilder pinned: () -> Pinned, @ViewBuilder content: () -> Content) {
        self.title = title
        self.pinned = pinned()
        self.content = content()
    }

    private var groups: some View {
        VStack(alignment: .leading, spacing: SettingsStyle.groupSpacing) { content }
    }

    var body: some View {
        Group {
            if let pinned {
                VStack(alignment: .leading, spacing: SettingsStyle.titleGap) {
                    VStack(alignment: .leading, spacing: SettingsStyle.titleGap) {
                        pinned
                    }
                    .padding(.horizontal, SettingsStyle.pageInset)
                    SettingsScroll {
                        groups.padding(.horizontal, SettingsStyle.pageInset).padding(.bottom, SettingsStyle.pageInset)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                SettingsScroll {
                    VStack(alignment: .leading, spacing: SettingsStyle.titleGap) {
                        groups
                    }
                    .padding(.horizontal, SettingsStyle.pageInset).padding(.bottom, SettingsStyle.pageInset)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
        }
        // Clear on Liquid Glass, where the window's shell is under it.
        .lookSurface(.panel)
        .tint(Theme.accentFill)
    }
}

extension SettingsPage where Pinned == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.pinned = nil
        self.content = content()
    }
}

/// Settings' switch, drawn by the app: the slim switch (`LookSwitchFace`). A native switch keeps a white knob and macOS dims a
/// near-white tint under it, so in dark either the knob fades into the track or ON reads like OFF; here ON is the action track with
/// a white knob and OFF a quiet track with a small grey dot. VoiceOver is given the system's switch, with the row's title and value.
struct SettingsSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { LookSwitchFace(configuration: configuration) }
}

struct UpdatesSettingsView: View {
    @ObservedObject var updater: AppUpdater
    let actions: ActionState
    var whatsNew: WhatsNewRelease?
    var whatsNewActions = WhatsNewActions()
    var waits = false

    var body: some View {
        SettingsPage(title: "Updates") {
            SettingsGroup {
                SettingsSwitchRow(title: "Automatically check for updates", isOn: Binding(
                    get: { updater.automaticallyChecksForUpdates }, set: { updater.setAutomaticallyChecksForUpdates($0) }),
                    disabled: !updater.isAvailable, icon: .symbol("clock"),
                    note: updater.isAvailable ? nil : "Updates unavailable in this build.")
                SettingsActionRow(icon: .symbol("arrow.down.circle"), title: "Check for Updates…", trailing: "arrow.clockwise") {
                    updater.checkForUpdates()
                }
                .disabled(!updater.canCheckForUpdates)
                if let whatsNew { WhatsNewSettingsRow(release: whatsNew, actions: whatsNewActions).disabled(waits) }
                if actions.isRunning {
                    Label("Installation must wait until the current operation finishes.", systemImage: "clock")
                        .font(.scaled(.caption)).foregroundStyle(Theme.Look.warning)
                        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, Theme.Space.s1)
                }
            }
        }
    }
}

struct AboutSettingsView: View {
    let metadata: AppMetadata
    @ObservedObject private var star = GitHubStar.shared

    var body: some View {
        SettingsPage(title: "About & Support") {
            SettingsGroup {
                SettingsRow(icon: .symbol("app.badge.checkmark"), title: metadata.name, value: metadata.versionAndBuild)
                    .textSelection(.enabled)
            }
            SettingsGroup { GitHubStarRow(model: star) }
            SettingsGroup {
                SettingsActionRow(icon: .symbol("book"), title: "User Guide", label: "User Guide, opens in your browser") {
                    SupportNavigation.open(SupportNavigation.userGuide)
                }
                SettingsActionRow(icon: .symbol("hand.raised"), title: "Privacy Policy", label: "Privacy Policy, opens in your browser") {
                    SupportNavigation.open(SupportNavigation.privacyPolicy)
                }
            }
        }
    }
}
