import AppKit
import SwiftUI

private struct PermissionsKey: EnvironmentKey { static let defaultValue: PermissionsState? = nil }

extension EnvironmentValues {
    /// The permission guides, for the warnings that open them. Nil in fixtures and snapshots that show no guide,
    /// where those warnings simply do not appear.
    var permissions: PermissionsState? {
        get { self[PermissionsKey.self] }
        set { self[PermissionsKey.self] = newValue }
    }
}

extension View {
    /// Presents the open guide as a sheet of this window, and hands the state to the views below.
    func permissionSheet(_ permissions: PermissionsState, host: PermissionSheetHost = .main,
                         relaunchActivity: @escaping @MainActor () -> AppRelaunch.Activity = { AppRelaunch.Activity() },
                         relauncher: any AppRelauncher = SystemAppRelauncher(),
                         onDismiss: @escaping () -> Void = {}) -> some View {
        environment(\.permissions, permissions)
            .sheet(item: Binding(get: { permissions.sheet(in: host) }, set: { if $0 == nil { permissions.dismiss(in: host) } }),
                   onDismiss: onDismiss) { _ in
                PermissionSheetContent(permissions: permissions, relaunchActivity: relaunchActivity, relauncher: relauncher)
            }
    }
}

struct PermissionSheetContent: View {
    let permissions: PermissionsState
    var relaunchActivity: @MainActor () -> AppRelaunch.Activity = { AppRelaunch.Activity() }
    var relauncher: any AppRelauncher = SystemAppRelauncher()

    var body: some View {
        switch permissions.sheet {
        case .guide(let kind):
            PermissionGuideView(permissions: permissions, kind: kind, relaunchActivity: relaunchActivity, relauncher: relauncher)
        case nil: EmptyView()
        }
    }
}

/// The glyph tile the guides open with.
private struct PermissionGlyph: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol).font(.icon(.large, weight: .medium)).foregroundStyle(Theme.textSecondary)
            .frame(width: 52, height: 52).background(Theme.Soft.quiet, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
            .accessibilityHidden(true)
    }
}

// MARK: Guide

/// One reusable guide per permission: what it is for, what it cannot promise, how to grant it, and what macOS
/// currently reports. Opening System Settings is a convenience; the steps work without it.
struct PermissionGuideView: View {
    let permissions: PermissionsState
    let kind: PermissionKind
    var relaunchActivity: @MainActor () -> AppRelaunch.Activity = { AppRelaunch.Activity() }
    var relauncher: any AppRelauncher = SystemAppRelauncher()
    @State private var returnedFromSettings: Bool
    @State private var relaunchOutcome: AppRelaunch.Outcome?

    init(permissions: PermissionsState, kind: PermissionKind,
         relaunchActivity: @escaping @MainActor () -> AppRelaunch.Activity = { AppRelaunch.Activity() },
         relauncher: any AppRelauncher = SystemAppRelauncher(),
         initialReturned: Bool = false) {
        self.permissions = permissions
        self.kind = kind
        self.relaunchActivity = relaunchActivity
        self.relauncher = relauncher
        _returnedFromSettings = State(initialValue: initialReturned)
    }

    private var observation: PermissionObservation { permissions.observation(kind) }

    private var isObserved: Bool { if case .observed = observation { true } else { false } }

    /// Offers Quit & Reopen in the Full Disk Access guide only after the user opened System Settings or returned to the app, and only
    /// while access is still blocked or unverified (B10 / G1).
    private var offersRelaunch: Bool {
        kind == .fullDiskAccess && (permissions.openedSettingsFor == .fullDiskAccess || returnedFromSettings)
            && AppRelaunch.offered(for: observation)
    }

    private var relaunchNote: String? {
        switch relaunchOutcome {
        case .blocked: AppRelaunch.blockedReason(relaunchActivity())
        case .couldNotStart: AppRelaunch.failedNote
        case .secondCopyOpen: AppRelaunch.secondCopyNote
        case .relaunching, nil: nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            header
            switch kind {
            case .fullDiskAccess: fullDiskBody
            case .finderAutomation: finderBody
            }
            if permissions.settingsOpenFailed == kind {
                warningBanner(PermissionCopy.openedSettingsFallback(kind))
            }
            if kind == .fullDiskAccess, let note = relaunchNote {
                warningBanner(note)
            }
            footer
        }
        .padding(Theme.Space.s6).frame(width: 540)
        .task { permissions.refresh([kind]) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            returnedFromSettings = true
            permissions.refresh([kind])
        }
    }

    /// Three short steps, gone once access is observed, and what macOS reports (T6). macOS 27.3 took dragging an app into the list away,
    /// so every version is told to use `+`.
    @ViewBuilder private var fullDiskBody: some View {
        if !isObserved {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                ForEach(Array(PermissionCopy.fullDiskSteps.enumerated()), id: \.offset) { index, step in
                    numberedRow(index, spoken: step.spoken) { step.text(icon: Self.appIcon) }
                }
            }.font(.scaled(.lead)).foregroundStyle(Theme.text)
        }
        PermissionStatusRow(permissions: permissions, kind: kind)
    }

    @ViewBuilder private var finderBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.s4) {
                section("What to know") { bullets(PermissionCopy.finderFacts) }
                section("How to allow it") { numbered(PermissionCopy.finderSteps) }
            }
        }
        .frame(maxHeight: 390)
        // Pinned below the scroll so the identity note, the current observation and Check Again are always in view.
        Text(PermissionCopy.identityNote).font(Theme.caption).foregroundStyle(Theme.textMuted)
            .fixedSize(horizontal: false, vertical: true)
        PermissionStatusBlock(permissions: permissions, kind: kind)
    }

    /// The running app's icon at the size of a line of text, so the person knows which app to add.
    static var appIcon: Image {
        let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        let small = (icon.copy() as? NSImage) ?? icon
        small.size = NSSize(width: 18, height: 18)
        return Image(nsImage: small)
    }

    private func warningBanner(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.scaled(.caption)).foregroundStyle(Theme.warning.text)
            .fixedSize(horizontal: false, vertical: true).padding(Theme.Space.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.warning.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
            .task(id: text) { AccessibilityNotification.Announcement(text).post() }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Theme.Space.s3) {
            PermissionGlyph(symbol: kind.symbol)
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(kind.title).font(.scaled(.title, weight: .semibold)).accessibilityAddTraits(.isHeader)
                switch kind {
                case .fullDiskAccess:
                    Text(PermissionCopy.fullDiskLead).font(.scaled(.body)).foregroundStyle(Theme.textMuted)
                case .finderAutomation:
                    HStack(spacing: Theme.Space.s2) {
                        Text("For").foregroundStyle(Theme.textMuted)
                        Pill(text: PermissionCopy.appName)
                    }.font(.scaled(.body))
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var footer: some View {
        HStack(spacing: Theme.Space.s2) {
            // Observed with a scan kept by `Allow Full Disk Access`, the guide has closed and the scan runs (B10): only a guide opened
            // another way reaches Done.
            if kind == .fullDiskAccess, isObserved {
                Spacer()
                Button(PermissionCopy.done) { permissions.dismiss() }
                    .buttonStyle(ForwardButtonStyle(symbol: "checkmark")).keyboardShortcut(.defaultAction)
            } else {
                Button(PermissionCopy.notNow) { permissions.dismiss() }.buttonStyle(.handDefault).keyboardShortcut(.cancelAction)
                Spacer()
                if offersRelaunch {
                    let blocked = AppRelaunch.blockedReason(relaunchActivity())
                    Button(AppRelaunch.title) { reopen() }
                        .buttonStyle(.handDefault)
                        .disabled(blocked != nil)
                        .help(blocked ?? "Starts a new copy of TinySift and quits this one, so it can see the access you granted")
                }
                Button(PermissionCopy.openSettings) { permissions.openSystemSettings(kind) }
                    .buttonStyle(ForwardButtonStyle(symbol: "gearshape")).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func reopen() {
        relaunchOutcome = nil
        Task { @MainActor in
            relaunchOutcome = await AppRelaunch.perform(relaunchActivity, using: relauncher)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            Text(title).font(.scaled(.body, weight: .semibold)).foregroundStyle(Theme.textSecondary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func bullets(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            ForEach(items, id: \.self) { item in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Circle().fill(Theme.ink).frame(width: 5, height: 5).offset(y: -2).accessibilityHidden(true)
                    Text(item).fixedSize(horizontal: false, vertical: true)
                }
            }
        }.font(.scaled(.body)).foregroundStyle(Theme.text)
    }

    private func numbered(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                numberedRow(index, spoken: item) { Text(item) }
            }
        }.font(.scaled(.body)).foregroundStyle(Theme.text)
    }

    private func numberedRow(_ index: Int, spoken: String, text: () -> Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            Text("\(index + 1)").font(.scaled(.caption, weight: .semibold).monospacedDigit())
                .foregroundStyle(Theme.textSecondary).frame(width: 20, height: 20)
                .background(Theme.Soft.quiet, in: Circle()).accessibilityHidden(true)
            text().fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Step \(index + 1): \(spoken)")
    }
}

/// The Full Disk Access guide's one line on what macOS reports. The scope of the check, which the line leaves out, is its tooltip and
/// VoiceOver's hint; Settings › Permissions spells it out.
private struct PermissionStatusRow: View {
    let permissions: PermissionsState
    let kind: PermissionKind

    private var tint: Color {
        switch permissions.observation(kind) {
        case .observed: Theme.Look.ok
        case .blocked: Theme.Look.warning
        case .checking, .notVerified: Theme.Look.ink3
        }
    }

    var body: some View {
        let observation = permissions.observation(kind)
        let observed: Bool = if case .observed = observation { true } else { false }
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            Divider()
            HStack(spacing: Theme.Space.s2) {
                HStack(spacing: Theme.Space.s2) {
                    Circle().fill(tint).frame(width: 8, height: 8).accessibilityHidden(true)
                    Text(observation.label).font(.scaled(.body)).foregroundStyle(Theme.textSecondary)
                }
                .help(observation.scope ?? "")
                .accessibilityElement(children: .combine).accessibilityHint(observation.scope ?? "")
                Spacer(minLength: Theme.Space.s2)
                if !observed {
                    Button { permissions.refresh([kind]) } label: { Text(PermissionCopy.checkAgain).underline() }
                        .buttonStyle(.handPlain).font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.textMuted)
                }
            }
        }
    }
}

/// What macOS currently reports, with the scope of the check and an explicit way to look again.
struct PermissionStatusBlock: View {
    let permissions: PermissionsState
    let kind: PermissionKind

    var body: some View {
        let observation = permissions.observation(kind)
        let observed: Bool = if case .observed = observation { true } else { false }
        HStack(alignment: .top, spacing: Theme.Space.s3) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Label(observation.label, systemImage: observation.symbol).font(.scaled(.body, weight: .semibold))
                if let scope = observation.scope {
                    Text(scope).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if !observed {
                Button(PermissionCopy.checkAgain) { permissions.refresh([kind]) }.buttonStyle(PillButtonStyle())
            }
        }
        .padding(Theme.Space.s3).lookSurface(.card(.well), in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        .accessibilityElement(children: .contain)
    }
}

/// Above Move to Trash: why macOS may ask about Finder, or that it is switched off. It never asks by itself;
/// the system prompt appears only when the confirmed run first controls Finder. Hidden once access is observed.
struct FinderConsentNote: View {
    var removesForGood = false
    var emptiesTrash = false
    @Environment(\.permissions) private var permissions

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            if let permissions {
                switch permissions.observation(.finderAutomation) {
                case .observed: EmptyView()
                case .blocked:
                    Label(PermissionCopy.finderConsent(blocked: true, removesForGood: removesForGood, emptiesTrash: emptiesTrash),
                          systemImage: "lock.shield")
                    Button("Open Automation Settings") { permissions.openSystemSettings(.finderAutomation) }
                        .buttonStyle(PillButtonStyle()).foregroundStyle(Theme.text)
                case .checking, .notVerified:
                    Label(PermissionCopy.finderConsent(blocked: false, removesForGood: removesForGood, emptiesTrash: emptiesTrash),
                          systemImage: "folder.badge.gearshape")
                }
            }
        }
        .font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
        .task { permissions?.refresh([.finderAutomation]) }
    }
}

/// After a run stopped on a Finder denial: the way to the Automation pane. Opening it replays nothing.
struct FinderRecoveryAction: View {
    @Environment(\.permissions) private var permissions

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            if let permissions {
                Button("Open Automation Settings") { permissions.openSystemSettings(.finderAutomation) }
                    .buttonStyle(PillButtonStyle()).foregroundStyle(Theme.text)
                if permissions.settingsOpenFailed == .finderAutomation {
                    Text(PermissionCopy.openedSettingsFallback(.finderAutomation)).font(Theme.caption)
                        .foregroundStyle(Theme.warning.text).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .task { permissions?.noteAutomationDenied() }
    }
}
