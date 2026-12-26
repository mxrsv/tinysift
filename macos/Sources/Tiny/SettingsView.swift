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
    /// The slim switch (`LookSwitchFace`): a 38 × 22 track; OFF a small dot, ON a round knob.
    static let switchSize = CGSize(width: 38, height: 22)
    static let switchKnobOn: CGFloat = 18
    static let switchKnobOff: CGFloat = 12
    /// A switch that cannot be changed is the same picture dimmed, so ON and OFF keep their own knob and side. At 0.4 a
    /// dimmed ON fell to a mid grey that read like OFF; at 0.6 its knob still stands 6:1 or more on its track.
    static let switchDisabledOpacity = 0.6
    /// Keyboard focus tints the face with the colour opposite it, at this share: dark on a light face, light on a dark one.
    static let switchFocusShare = 0.22
}

/// One Settings scene shares permission observations, the Clean session and Sparkle with the main window.
struct SettingsView: View {
    static let minimumWidth: CGFloat = 720
    static let minimumHeight: CGFloat = 500
    static let defaultWidth: CGFloat = 800
    static let defaultHeight: CGFloat = 570
    let permissions: PermissionsState
    let clean: CleanState
    let updater: AppUpdater
    let metadata: AppMetadata
    /// The app's login item; nil in scenes and checks, whose General page then has no Open at login row.
    let launchAtLogin: LaunchAtLogin?
    /// What the scan schedule remembers, for Clean's status lines; a scene gives its own.
    let scanStore: ScheduledScanStore
    /// Drawn in the main window's Settings tab (D282), not in a window of its own: its sections are a list at the leading edge, since a
    /// second row of tabs would stand under the first, and the window's size, look and title are the main window's.
    let embedded: Bool
    @State private var section: SettingsSection
    @State private var protectionPanel: ProtectionPanel
    /// The app's alerts; without them there is no Alerts section.
    @Environment(\.alertMonitor) private var alerts
    /// The app's settings store, for the window's look.
    @Environment(\.appSettings) private var settings
    /// A section asked for from outside, such as links from the main window.
    @ObservedObject private var route = SettingsRoute.shared
    @FocusState private var navigationFocus: SettingsSection?
    @FocusState private var protectionFocus: ProtectionFocus?

    init(permissions: PermissionsState, clean: CleanState, updater: AppUpdater,
         initialSection: SettingsSection = .initial, initialProtectionPanel: ProtectionPanel = .none,
         metadata: AppMetadata = .current(), launchAtLogin: LaunchAtLogin? = nil,
         scanStore: ScheduledScanStore = ScheduledScanStore(), embedded: Bool = false) {
        self.embedded = embedded
        self.permissions = permissions
        self.clean = clean
        self.updater = updater
        self.metadata = metadata
        self.launchAtLogin = launchAtLogin
        self.scanStore = scanStore
        _section = State(initialValue: initialSection)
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
            case .clean: CleanSettingsView(clean: clean, permissions: permissions, panel: $protectionPanel, focus: $protectionFocus, scanStore: scanStore)
            case .updates: UpdatesSettingsView(updater: updater, actions: clean.actions)
            case .about: AboutSettingsView(metadata: metadata)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// A bar of panes above the pane (LV-N1); in the main window, a list of them beside it.
    @ViewBuilder private var layout: some View {
        if embedded {
            HStack(alignment: .top, spacing: 0) {
                LookSettingsSideList(sections: sections, selected: section, focus: $navigationFocus, select: pick)
                    .frame(width: SettingsStyle.sideList)
                pane
            }
            // The list's edge and the cards' stand on the board's: a page keeps `pageInset` on both sides of its cards.
            .padding(.leading, SettingsStyle.pageInset)
            .frame(maxWidth: SettingsStyle.tabWidth + 2 * SettingsStyle.pageInset)
            .padding(.top, SettingsStyle.pageInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            VStack(spacing: 0) {
                LookSettingsPaneBar(sections: sections, selected: section, focus: $navigationFocus, select: pick)
                pane.modifier(SettingsPane())
            }
        }
    }

    private func pick(_ picked: SettingsSection) {
        section = picked
        navigationFocus = picked
    }

    var body: some View {
        if embedded {
            content.onChange(of: section, initial: true) { _, now in route.last = now }
        } else {
            window
        }
    }

    private var content: some View {
        layout
        // A kept-path dialog covers the sections too; changing sections cannot abandon an open rule operation. In the main window the
        // `Board` tab waits while a rule is written (`BoardTopBarHost`).
        .protectionPanels(clean: clean, panel: $protectionPanel, focus: $protectionFocus)
        .font(.scaled(.body))
        .tint(Theme.accentFill)
        .onAppear(perform: takeRoute)
        .onChange(of: route.section, takeRoute)
    }

    private var window: some View {
        content
        .frame(minWidth: Self.minimumWidth, idealWidth: Self.defaultWidth,
               minHeight: Self.minimumHeight, idealHeight: Self.defaultHeight)
        // The page's colour behind the whole window. Liquid Glass: the main window's shell. TinySift draws dark only, so a render in the
        // light appearance draws the same palette (the Look has no light column, WL-U07).
        .lookAppearance()
        .lookSurface(.panel)
        .background { Color.clear.lookSurface(.shell, in: Rectangle()).ignoresSafeArea() }
        .lookMaterialRoot(settings)
        .lookSettingsTitle(section.title)
    }

    private func takeRoute() {
        guard let requested = route.section else { return }
        route.section = nil
        section = requested
        navigationFocus = nil
    }

    private var sections: [SettingsSection] {
        SettingsSection.listed(hasAlerts: alerts != nil)
    }
}

/// A focused page under the pane bar, which names it in the window's title bar (mock `.tl b`). Long content scrolls without changing
/// the pane bar. A page with `pinned` keeps it above the groups, which scroll (Menu Bar's Preview, BR10).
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

    @Environment(\.lookMaterial) private var material

    /// Above the first group: the pane bar's own foot gives the gap, except inside Liquid Glass's panel, which has its own edge to keep
    /// the groups off.
    private var topInset: CGFloat { material == .glass ? SettingsStyle.titleGap : 0 }

    var body: some View {
        Group {
            if let pinned {
                VStack(alignment: .leading, spacing: SettingsStyle.titleGap) {
                    VStack(alignment: .leading, spacing: SettingsStyle.titleGap) {
                        pinned
                    }
                    .padding(.horizontal, SettingsStyle.pageInset)
                    ScrollView {
                        groups.padding(.horizontal, SettingsStyle.pageInset).padding(.bottom, SettingsStyle.pageInset)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
                .padding(.top, topInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: SettingsStyle.titleGap) {
                        groups
                    }
                    .padding(.horizontal, SettingsStyle.pageInset).padding(.top, topInset).padding(.bottom, SettingsStyle.pageInset)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
        }
        // Clear on Liquid Glass, where the pane's glass panel is under it.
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

/// The content pane under the pane bar. Solid: the page, with nothing dividing it from the bar. Liquid Glass: the main window's
/// rounded glass panel, inset from the leading, trailing and bottom edges on the shell, with nothing dividing it from the bar
/// (the approved mock).
private struct SettingsPane: ViewModifier {
    @Environment(\.lookMaterial) private var material
    /// The edges the glass panel is inset from: the pane bar sits above it, so its top edge is free.
    var edges: Edge.Set = [.leading, .trailing, .bottom]

    @ViewBuilder func body(content: Content) -> some View {
        if material == .glass {
            content.lookPanel(cornerRadius: WindowLayout.panelRadius)
                .padding(edges, WindowLayout.panelInset)
        } else {
            content
        }
    }
}
