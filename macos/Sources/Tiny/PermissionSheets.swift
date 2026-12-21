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
                         onResumeScan: @escaping @MainActor (PendingScan) -> Void = { _ in },
                         onDismiss: @escaping () -> Void = {}) -> some View {
        environment(\.permissions, permissions)
            .sheet(item: Binding(get: { permissions.sheet(in: host) }, set: { if $0 == nil { permissions.dismiss(in: host) } }),
                   onDismiss: onDismiss) { _ in
                PermissionSheetContent(permissions: permissions, relaunchActivity: relaunchActivity, relauncher: relauncher,
                                       onResumeScan: onResumeScan)
            }
    }
}

struct PermissionSheetContent: View {
    let permissions: PermissionsState
    var relaunchActivity: @MainActor () -> AppRelaunch.Activity = { AppRelaunch.Activity() }
    var relauncher: any AppRelauncher = SystemAppRelauncher()
    var onResumeScan: @MainActor (PendingScan) -> Void = { _ in }

    var body: some View {
        switch permissions.sheet {
        case .guide(let kind):
            PermissionGuideView(permissions: permissions, kind: kind, relaunchActivity: relaunchActivity, relauncher: relauncher,
                                onResumeScan: onResumeScan)
        case nil: EmptyView()
        }
    }
}

/// The glyph tile the guides open with.
private struct PermissionGlyph: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol).font(.icon(.large, weight: .medium)).foregroundStyle(Theme.textSecondary)
            .frame(width: 52, height: 52).background(Theme.Soft.quiet, in: RoundedRectangle(cornerRadius: 15))
            .accessibilityHidden(true)
    }
}

// MARK: Guide

/// The running app's own icon, draggable into a privacy list so the user skips the + button and its file picker.
struct PermissionDragIcon: View {
    private let bundleURL = Bundle.main.bundleURL

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            AppIconDragSource(url: bundleURL).frame(width: 40, height: 40)
                .accessibilityLabel("\(PermissionCopy.appName) icon")
            Text(PermissionCopy.dragHint).font(Theme.caption).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(PermissionCopy.revealApp) { Finder.reveal(bundleURL.path) }.buttonStyle(PillButtonStyle())
        }
        .padding(Theme.Space.s3).lookSurface(.card(.well), in: RoundedRectangle(cornerRadius: Theme.Radius.group))
    }
}

/// The app's icon as an AppKit drag source (T6), writing `AppIconDrag.writer`: SwiftUI's `.draggable` did not drop into the Full Disk
/// Access list. The steps beside it keep the non-drag ways: `+` in the list, and Show in Finder.
private struct AppIconDragSource: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> IconView { IconView(url: url) }
    func updateNSView(_ view: IconView, context: Context) { view.url = url }

    final class IconView: NSView, NSDraggingSource {
        var url: URL {
            didSet {
                icon = NSWorkspace.shared.icon(forFile: url.path)
                needsDisplay = true
            }
        }
        private var icon: NSImage

        init(url: URL) {
            self.url = url
            icon = NSWorkspace.shared.icon(forFile: url.path)
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func draw(_ dirtyRect: NSRect) { icon.draw(in: bounds) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        // The press is the drag's start: nothing else happens on a click.
        override func mouseDown(with event: NSEvent) {}

        override func mouseDragged(with event: NSEvent) {
            let item = NSDraggingItem(pasteboardWriter: AppIconDrag.writer(for: url))
            item.setDraggingFrame(bounds, contents: icon)
            beginDraggingSession(with: [item], event: event, source: self)
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? AppIconDrag.operations : []
        }
    }
}

/// One reusable guide per permission: what it is for, what it cannot promise, how to grant it, and what macOS
/// currently reports. Opening System Settings is a convenience; the steps work without it.
struct PermissionGuideView: View {
    let permissions: PermissionsState
    let kind: PermissionKind
    var relaunchActivity: @MainActor () -> AppRelaunch.Activity = { AppRelaunch.Activity() }
    var relauncher: any AppRelauncher = SystemAppRelauncher()
    var onResumeScan: @MainActor (PendingScan) -> Void = { _ in }
    @State private var returnedFromSettings: Bool
    @State private var relaunchOutcome: AppRelaunch.Outcome?

    init(permissions: PermissionsState, kind: PermissionKind,
         relaunchActivity: @escaping @MainActor () -> AppRelaunch.Activity = { AppRelaunch.Activity() },
         relauncher: any AppRelauncher = SystemAppRelauncher(),
         onResumeScan: @escaping @MainActor (PendingScan) -> Void = { _ in },
         initialReturned: Bool = false) {
        self.permissions = permissions
        self.kind = kind
        self.relaunchActivity = relaunchActivity
        self.relauncher = relauncher
        self.onResumeScan = onResumeScan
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
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    section("What to know") { bullets(PermissionCopy.facts(kind)) }
                    section("How to allow it") {
                        numbered(PermissionCopy.steps(kind, resumes: kind == .fullDiskAccess ? permissions.pendingScan : nil))
                        if kind == .fullDiskAccess { PermissionDragIcon() }
                    }
                }
            }
            .frame(maxHeight: 390)
            // Pinned below the scroll so the identity note, the current observation and Check Again are always in view.
            Text(PermissionCopy.identityNote).font(Theme.caption).foregroundStyle(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            PermissionStatusBlock(permissions: permissions, kind: kind)
            if permissions.settingsOpenFailed == kind {
                warningBanner(PermissionCopy.openedSettingsFallback(kind))
            }
            if kind == .fullDiskAccess, let note = relaunchNote {
                warningBanner(note)
            }
            footer
        }
        .padding(26).frame(width: 540)
        .task { permissions.refresh([kind]) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            returnedFromSettings = true
            permissions.refresh([kind])
        }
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
        HStack(alignment: .center, spacing: 14) {
            PermissionGlyph(symbol: kind.symbol)
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(kind.title).font(.scaled(.title, weight: .semibold)).accessibilityAddTraits(.isHeader)
                HStack(spacing: 6) {
                    Text("For").foregroundStyle(Theme.textMuted)
                    Pill(text: PermissionCopy.appName)
                }.font(.scaled(.body))
            }
            Spacer(minLength: 0)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if kind == .fullDiskAccess, isObserved {
                if let pending = permissions.pendingScan {
                    Button(PermissionCopy.notNow) { permissions.dismiss() }.buttonStyle(.handDefault).keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(pending.startButtonTitle) {
                        if let scan = permissions.consumePendingScanFromGuide() { onResumeScan(scan) }
                    }
                    .buttonStyle(ForwardButtonStyle(symbol: "magnifyingglass")).keyboardShortcut(.defaultAction)
                } else {
                    Spacer()
                    Button(PermissionCopy.done) { permissions.dismiss() }
                        .buttonStyle(ForwardButtonStyle(symbol: "checkmark")).keyboardShortcut(.defaultAction)
                }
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
            permissions.noteRelaunching(true)
            let outcome = await AppRelaunch.perform(relaunchActivity, using: relauncher)
            if outcome != .relaunching { permissions.noteRelaunching(false) }
            relaunchOutcome = outcome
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
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle().fill(Theme.ink).frame(width: 5, height: 5).offset(y: -2).accessibilityHidden(true)
                    Text(item).fixedSize(horizontal: false, vertical: true)
                }
            }
        }.font(.scaled(.body)).foregroundStyle(Theme.text)
    }

    private func numbered(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(index + 1)").font(.scaled(.caption, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.textSecondary).frame(width: 20, height: 20)
                        .background(Theme.Soft.quiet, in: Circle()).accessibilityHidden(true)
                    Text(item).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine).accessibilityLabel("Step \(index + 1): \(item)")
            }
        }.font(.scaled(.body)).foregroundStyle(Theme.text)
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
        .padding(14).lookSurface(.card(.well), in: RoundedRectangle(cornerRadius: Theme.Radius.group))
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
        VStack(alignment: .leading, spacing: 6) {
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
        VStack(alignment: .leading, spacing: 6) {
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
