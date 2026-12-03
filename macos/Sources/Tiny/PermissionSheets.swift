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
                         onDismiss: @escaping () -> Void = {}) -> some View {
        environment(\.permissions, permissions)
            .sheet(item: Binding(get: { permissions.sheet(in: host) }, set: { if $0 == nil { permissions.dismiss(in: host) } }),
                   onDismiss: onDismiss) { _ in
                PermissionSheetContent(permissions: permissions)
            }
    }
}

struct PermissionSheetContent: View {
    let permissions: PermissionsState

    var body: some View {
        switch permissions.sheet {
        case .guide(let kind): PermissionGuideView(permissions: permissions, kind: kind)
        case nil: EmptyView()
        }
    }
}

// MARK: Introduction (the Welcome page's second step)

/// The Welcome page's permission step (R6), in the page's own frame: after `Choose a look`
/// → Continue on macOS 26, or the whole page before it. Shown once per app identity while Full Disk Access is not observed; it explains
/// and offers the guide, and requests nothing from macOS. `Not Now`, Esc or a closed window go to the app; `Set Up Permissions` (Return)
/// goes to the app with the Full Disk Access guide over it. Mock screen
/// `first`.
struct PermissionWelcomeStep: View {
    let permissions: PermissionsState

    var body: some View {
        VStack(spacing: 0) {
            PermissionGlyph(symbol: "lock.shield")
            Text(PermissionCopy.introTitle).font(.scaled(.figure, weight: .semibold)).foregroundStyle(Theme.Look.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, Theme.Space.s4)
            Text(PermissionCopy.introLead).font(.scaled(.lead)).foregroundStyle(Theme.Look.ink2)
                .padding(.top, Theme.Space.s1)
            VStack(spacing: Theme.Space.s2) {
                ForEach(PermissionKind.allCases) { PermissionSummaryRow(kind: $0) }
            }
            .padding(.top, Theme.Space.s5)
            HStack(spacing: Theme.Space.s3) {
                Button(PermissionCopy.notNow, action: permissions.skipWelcomeStep)
                    .buttonStyle(PermissionStepButtonStyle(filled: false))
                    .keyboardShortcut(.cancelAction)
                Button(action: permissions.setUpFromWelcomeStep) {
                    HStack(spacing: Theme.Space.s2) {
                        Image(systemName: "lock.open").font(.icon(.small, .value)).accessibilityHidden(true)
                        Text(PermissionCopy.setUp)
                    }
                }
                .buttonStyle(PermissionStepButtonStyle(filled: true))
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, Theme.Space.s6)
            Text(PermissionCopy.introNote).font(.scaled(.body)).foregroundStyle(Theme.Look.ink3)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.Space.s4)
        }
        .frame(width: Self.width)
        .padding(Theme.Space.s6)
        .frame(minWidth: ProcessesView.minimumWidth, maxWidth: .infinity, minHeight: ProcessesView.minimumHeight, maxHeight: .infinity)
        .lookSurface(.panel)
        // Closing the window on the step is Not Now, as Esc is.
        .background(WindowCloseWatch(onClose: permissions.skipWelcomeStep))
        // The Welcome page is Default and dark whatever the window around it was set to (LG-U12).
        .environment(\.lookMaterial, .solid)
        .environment(\.lookActive, true)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(Theme.Look.ink)
    }

    /// The column's width, as the mock draws it.
    static let width: CGFloat = 460
}

/// The step's two buttons at the forward action's height, as the Welcome page's `Continue`: `Not Now` quiet, `Set Up Permissions` filled.
private struct PermissionStepButtonStyle: ButtonStyle {
    let filled: Bool

    func makeBody(configuration: Configuration) -> some View {
        LookButtonFace(filled: filled, lively: true, pressed: configuration.isPressed, height: LookButtonFace<EmptyView>.forwardHeight,
                       font: .lead) { configuration.label.padding(.horizontal, Theme.Space.s2) }
            .handCursor()
    }
}

/// One permission on the step: its symbol, its name and what it is for.
private struct PermissionSummaryRow: View {
    let kind: PermissionKind

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s3) {
            Image(systemName: kind.symbol).font(.icon(.medium, weight: .medium)).foregroundStyle(Theme.Look.ink)
                .frame(width: Theme.Space.s5).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.s1 / 2) {
                Text(kind.title).font(.scaled(.label, weight: .semibold)).foregroundStyle(Theme.Look.ink)
                Text(PermissionCopy.summary(kind)).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, Theme.Space.s3).padding(.horizontal, Theme.Space.s4)
        .lookSurface(.card(.well), in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        .accessibilityElement(children: .combine)
    }
}

/// The glyph tile the introduction and the guides open with.
private struct PermissionGlyph: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol).font(.icon(.large, weight: .medium)).foregroundStyle(StorageTone.glyphInk)
            .frame(width: 52, height: 52).background(StorageTone.glyphFill, in: RoundedRectangle(cornerRadius: 15))
            .accessibilityHidden(true)
    }
}

// MARK: Guide

/// The running app's own icon, draggable into a privacy list so the user skips the + button and its file picker.
struct PermissionDragIcon: View {
    private let bundleURL = Bundle.main.bundleURL

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: bundleURL.path)).resizable().frame(width: 40, height: 40)
                .draggable(bundleURL)
                .accessibilityLabel("\(PermissionCopy.appName) icon")
            Text(PermissionCopy.dragHint).font(Theme.caption).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(PermissionCopy.revealApp) { Finder.reveal(bundleURL.path) }.buttonStyle(PillButtonStyle())
        }
        .padding(Theme.Space.s3).lookSurface(.card(.well), in: RoundedRectangle(cornerRadius: Theme.Radius.group))
    }
}

/// One reusable guide per permission: what it is for, what it cannot promise, how to grant it, and what macOS
/// currently reports. Opening System Settings is a convenience; the steps work without it.
struct PermissionGuideView: View {
    let permissions: PermissionsState
    let kind: PermissionKind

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
                Label(PermissionCopy.openedSettingsFallback(kind), systemImage: "exclamationmark.triangle")
                    .font(.scaled(.caption)).foregroundStyle(Theme.warning.text)
                    .fixedSize(horizontal: false, vertical: true).padding(Theme.Space.s3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.warning.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
                    .task { AccessibilityNotification.Announcement(PermissionCopy.openedSettingsFallback(kind)).post() }
            }
            footer
        }
        .padding(26).frame(width: 540)
        .task { permissions.refresh([kind]) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permissions.refresh([kind])
        }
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
            Button(PermissionCopy.notNow) { permissions.dismiss() }.buttonStyle(.handDefault).keyboardShortcut(.cancelAction)
            Spacer()
            Button(PermissionCopy.openSettings) { permissions.openSystemSettings(kind) }
                .buttonStyle(ForwardButtonStyle(symbol: "gearshape")).keyboardShortcut(.defaultAction)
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
                        .foregroundStyle(StorageTone.glyphInk).frame(width: 20, height: 20)
                        .background(StorageTone.glyphFill, in: Circle()).accessibilityHidden(true)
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
        HStack(alignment: .top, spacing: Theme.Space.s3) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Label(observation.label, systemImage: observation.symbol).font(.scaled(.body, weight: .semibold))
                if let scope = observation.scope {
                    Text(scope).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Button(PermissionCopy.checkAgain) { permissions.refresh([kind]) }.buttonStyle(PillButtonStyle())
        }
        .padding(14).lookSurface(.card(.well), in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        .accessibilityElement(children: .contain)
    }
}

// MARK: A result with folders left unread (R1–R3)

/// `Review Permissions` in a scan page's toolbar (R1–R3, R11): the Full Disk Access guide. Its lock draws in the warning tone, the
/// pill's (R12). The page shows it only where `UnreadAccess.offersReview` says the guide has something to do (R8).
struct ReviewPermissionsButton: View {
    let permissions: PermissionsState

    var body: some View {
        LookButton(title: PermissionCopy.scanWarningAction, leading: "lock.open", leadingTint: Theme.Look.warning,
                   height: LookToolbarLayout.control) { permissions.showGuide(.fullDiskAccess) }
            .help(PermissionCopy.reviewHelp)
    }
}

// MARK: The first scan after a skipped step (R7)

/// What a scan control offers in its own place while `PermissionsState.asksBeforeScan` holds: scan now, remembered, or the guide with
/// the scan kept for the relaunch macOS offers (FX4).
struct ScanAccessAsk {
    let scanWithout: () -> Void
    let allow: () -> Void

    /// The pair for `permissions`, around the page's own scan: `Scan Without It` answers the question and scans; `Allow Full Disk Access`
    /// opens the guide and keeps `pending` for the relaunch. Nil when the question does not stand.
    @MainActor static func of(_ permissions: PermissionsState?, pending: PendingScan, scan: @escaping () -> Void) -> ScanAccessAsk? {
        guard let permissions, permissions.asksBeforeScan else { return nil }
        return ScanAccessAsk(scanWithout: {
            permissions.scanWithoutAccess()
            scan()
        }, allow: { permissions.allowAccess(thenScan: pending) })
    }
}

/// R7's pair in a page's body, where Start Scan was: `Scan Without It` quiet, `Allow Full Disk Access` filled, both at the forward
/// action's height (mock screen `first`, state `worst`). No default key: the person picks one.
struct ScanAccessAskButtons: View {
    let ask: ScanAccessAsk
    /// Why a scan cannot start now (another operation holds it); `Scan Without It` waits, the guide does not.
    var blockedReason: String?

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            face(filled: false, title: PermissionCopy.scanWithoutIt, enabled: blockedReason == nil, action: ask.scanWithout)
                .help(blockedReason ?? "")
                .accessibilityLabel(PermissionCopy.scanWithoutItSpoken)
                .accessibilityHint(blockedReason ?? "")
            face(filled: true, title: PermissionCopy.allowFullDisk, enabled: true, action: ask.allow)
                .accessibilityLabel(PermissionCopy.allowFullDisk)
        }
    }

    private func face(filled: Bool, title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        LookButtonFace(filled: filled, lively: true, enabled: enabled, height: LookButtonFace<EmptyView>.forwardHeight, font: .lead) {
            Text(title).lineLimit(1).padding(.horizontal, Theme.Space.s1)
        }
        .modifier(LookActivation<Int>(enabled: enabled, cornerRadius: Theme.Radius.controlFace, offIsButton: true, filledFace: filled,
                                      action: action))
        .accessibilityElement(children: .ignore)
    }
}

// MARK: Warning at the point of use

/// A tinted line for an incomplete scan, with the way to the guide. It is inline, never a recurring modal.
struct PermissionWarning: View {
    let text: String
    var symbol = "lock"
    /// A soft neutral line instead of the warning tint, for an estimate rather than a fault.
    var neutral = false
    var action: (title: String, run: () -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.icon(.small, weight: .medium)).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            Spacer(minLength: 8)
            if let action {
                Button(action.title, action: action.run).buttonStyle(PillButtonStyle()).foregroundStyle(Theme.text)
            }
        }
        .font(.scaled(.caption)).foregroundStyle(neutral ? Theme.textSecondary : Theme.warning.text)
        .padding(.horizontal, Theme.Space.s3).padding(.vertical, 10)
        .background(neutral ? Theme.Soft.sunk : Theme.warning.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        .accessibilityElement(children: .contain)
    }
}

// MARK: Finder Automation at the point of use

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
