import AppKit
import SwiftUI

/// A notice above a sheet's buttons and the one step that recovers it, when there is one ("Review Again"). The sentence comes
/// from the state; the sheet only draws it, with a symbol and words beside the tone.
struct CaskSheetMessage {
    let text: String
    var recoveryTitle: String?
    var recover: () -> Void = {}
}

/// What Install reviews before anything runs (A4): the app, its cask, version,
/// install count, the download host and the exact command. The sheet's capsule is the only forward action; there is no second
/// alert after it. Cancel is the escape key. `preview` is `nil` while core reads the cask (`loading`) and after it failed
/// (`message` says why); either way the capsule waits.
struct CaskInstallSheet: View {
    static let width: CGFloat = 540

    let app: CaskApp
    let preview: CaskInstallPreview?
    var loading = false
    /// The exact 30-day figure, when Homebrew's feed was read.
    var installs: Int?
    /// Why the review stopped or could not be built: the preview expired, another action is running.
    var message: CaskSheetMessage?
    /// Why the capsule is unavailable though the preview is fine (a cask that needs an administrator password).
    var blockedReason: String?
    /// The state's own answer: a preview, nothing blocking it and no other action running.
    let canConfirm: Bool
    var icon: (@MainActor (String) -> NSImage?)?
    let cancel: @MainActor () -> Void
    let confirm: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CaskSheetHeader(token: app.id, name: app.name, icon: icon, title: CaskCopy.installTitle(app.name), text: CaskCopy.installLine)
            if let message { CaskSheetNotice(text: message.text, recoveryTitle: message.recoveryTitle, recover: message.recover) }
            if let preview {
                facts(preview)
                if let blockedReason {
                    CaskSheetNotice(text: blockedReason)
                } else {
                    CaskSheetSummary(title: CaskCopy.needsNetwork)
                }
                CaskSheetEnvWarnings(warnings: preview.warnings)
            } else if loading {
                CaskSheetChecking(text: CaskCopy.checking(app.name))
            }
            ReviewSheetFooter(moveTitle: CaskCopy.installForward(app.name), symbol: "arrow.down.to.line", canMove: canConfirm,
                              cancel: cancel, move: confirm)
        }
        .padding(Theme.Space.s6)
        .frame(width: Self.width)
        .lookSurface(.floating(.sheet))
    }

    private func facts(_ preview: CaskInstallPreview) -> some View {
        VStack(spacing: 0) {
            CaskFact(label: CaskCopy.factApp) { Text(app.name) }
            CaskFact(label: CaskCopy.factCask) { Text(app.id).font(.scaled(.caption, design: .monospaced)).textSelection(.enabled) }
            CaskFact(label: CaskCopy.factVersion) { Text(preview.version) }
            if let installs {
                CaskFact(label: CaskCopy.factInstalls) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(CaskCopy.installsFact(installs))
                        Text(CaskCopy.analyticsSource).font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
                    }
                }
            }
            CaskFact(label: CaskCopy.factHost) { Text(preview.downloadHost).textSelection(.enabled) }
            CaskFact(label: CaskCopy.factRuns, last: true) {
                Text(preview.command).font(.scaled(.caption, design: .monospaced)).textSelection(.enabled)
            }
        }
        .padding(.horizontal, Theme.Space.s3).groupSurface()
        .accessibilityElement(children: .contain)
    }
}

/// What Update All… or one Update… reviews: each app with its versions, ticked unless it is running. Homebrew cannot replace a
/// running app, so a ticked one blocks the capsule (`blockedReason` names it) until it is unticked or quit. `preview` is `nil`
/// while core reads the updates (`loading`) and after it failed (`message` says why). The user's `brew.env` warnings sit above the
/// buttons and never block them.
struct CaskUpdateSheet: View {
    static let width: CGFloat = 540

    let preview: CaskUpdatePreview?
    var loading = false
    /// Cask tokens ticked now; the state owns it and starts with the apps that are not running.
    let selection: Set<String>
    var message: CaskSheetMessage?
    var blockedReason: String?
    /// A fresh review, offered beside `blockedReason` when that is a ticked app still running: the notice says "then review again",
    /// and the review on screen was read before the app was quit.
    var reviewAgain: (@MainActor () -> Void)?
    /// The state's own answer: a preview, something ticked, nothing blocking it and no other action running.
    let canConfirm: Bool
    var icon: (@MainActor (String) -> NSImage?)?
    let toggle: (String) -> Void
    let cancel: @MainActor () -> Void
    let confirm: @MainActor () -> Void

    private var chosen: Int { preview.map { $0.updates.filter { selection.contains($0.id) }.count } ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(CaskCopy.updateSheetTitle(preview?.updates.count)).font(.scaled(.title, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(CaskCopy.updateLine).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            if let message { CaskSheetNotice(text: message.text, recoveryTitle: message.recoveryTitle, recover: message.recover) }
            if let preview {
                apps(preview.updates)
                CaskSheetSummary(title: CaskCopy.selected(chosen, of: preview.updates.count), text: CaskCopy.needsNetwork)
                if let blockedReason {
                    CaskSheetNotice(text: blockedReason, recoveryTitle: reviewAgain == nil ? nil : CaskCopy.reviewAgain, recover: { reviewAgain?() })
                }
                CaskSheetEnvWarnings(warnings: preview.warnings)
            } else if loading {
                CaskSheetChecking(text: CaskCopy.checkingUpdates)
            }
            ReviewSheetFooter(moveTitle: CaskCopy.updateForward(chosen), symbol: "arrow.up.to.line", canMove: canConfirm,
                              cancel: cancel, move: confirm)
        }
        .padding(Theme.Space.s6)
        .frame(width: Self.width)
        .lookSurface(.floating(.sheet))
    }

    private func apps(_ updates: [CaskUpdate]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(updates) { item in
                        UpdateSheetRow(update: item, ticked: selection.contains(item.id), icon: icon) { toggle(item.id) }
                        if item.id != updates.last?.id { Divider().overlay(Theme.hairline) }
                    }
                }
            }
            .frame(maxHeight: 330)
        }
        .padding(.horizontal, Theme.Space.s3).groupSurface()
        .accessibilityElement(children: .contain)
    }
}

/// One app of the update review: checkbox, icon, name, token, and both versions on a line of their own so neither is ever cut off.
private struct UpdateSheetRow: View {
    let update: CaskUpdate
    let ticked: Bool
    var icon: (@MainActor (String) -> NSImage?)?
    let toggle: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s3) {
            Toggle(CaskCopy.updateRowSpoken(update), isOn: Binding(get: { ticked }, set: { _ in toggle() }))
                .tickBoxToggleStyle().labelsHidden().handCursor().padding(.top, 5)
            CaskIconView(token: update.id, name: update.name, icon: icon)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: Theme.Space.s2) {
                    Text(update.name).font(.scaled(.body, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    if update.isRunning { RunningPill() }
                }
                Text(update.id).font(.scaled(.caption)).foregroundStyle(Theme.textMuted).lineLimit(1)
                Text(CaskCopy.versions(update)).font(.scaled(.caption, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if update.isRunning {
                    StatusPill(CaskCopy.quitFirst, symbol: "exclamationmark.triangle", tone: Theme.warning)
                }
                if update.appMissing { CaskAppMissingNote() }
                // A row core would refuse starts unticked: it says why here, not only once it is ticked.
                if let refusal = update.refusal {
                    Label(CaskStateCopy.refusal(refusal), systemImage: "exclamationmark.triangle").font(.scaled(.caption))
                        .foregroundStyle(Theme.warning.text).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
    }
}

// MARK: Parts

/// The app's icon beside the sheet's title and one line under it.
private struct CaskSheetHeader: View {
    let token: String
    let name: String
    var icon: (@MainActor (String) -> NSImage?)?
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            CaskIconView(token: token, name: name, icon: icon, size: 44)
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(title).font(.scaled(.title, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Text(text).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// One line of the facts list: a label, then its value, with a hairline under it.
private struct CaskFact<Value: View>: View {
    let label: String
    var last = false
    @ViewBuilder var value: Value

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
            Text(label).foregroundStyle(Theme.textSecondary).frame(width: 118, alignment: .leading)
            value.frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .font(.scaled(.body)).padding(.vertical, 9)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(Theme.hairline).frame(height: 1) } }
        .accessibilityElement(children: .combine)
    }
}

/// What the run needs, in one block above the buttons.
private struct CaskSheetSummary: View {
    let title: String
    var text: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            Text(title).font(.scaled(.body, .title, today: .bold, lookV2: false)).monospacedDigit()
            if let text { Text(text).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .lookSurface(.card(.well), in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        .accessibilityElement(children: .combine)
    }
}

/// A reason the review cannot go on, with its symbol and words beside the tone, and the step that recovers it.
private struct CaskSheetNotice: View {
    let text: String
    var recoveryTitle: String?
    var recover: () -> Void = {}

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Theme.warning.text).accessibilityHidden(true)
            Text(text).font(.scaled(.caption)).foregroundStyle(Theme.warning.text).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 8)
            if let recoveryTitle { Button(recoveryTitle, action: recover).buttonStyle(PillButtonStyle()) }
        }
        .padding(Theme.Space.s3).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warning.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        .accessibilityElement(children: .contain)
    }
}

/// The user's `brew.env` settings that Homebrew applies over TinySift's: one notice each, with the file and the variable. They say what
/// the setting can do; nothing here blocks the review.
private struct CaskSheetEnvWarnings: View {
    let warnings: [CaskEnvWarning]

    var body: some View {
        ForEach(Array(warnings.enumerated()), id: \.offset) { CaskSheetNotice(text: CaskCopy.envWarning($0.element)) }
    }
}

private struct CaskSheetChecking: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Text(text).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 120)
        .accessibilityElement(children: .combine)
    }
}
