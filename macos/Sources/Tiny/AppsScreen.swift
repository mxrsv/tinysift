import AppKit
import SwiftUI

/// What runs a Homebrew review on the Apps screen and on the new look's Applications page: the review's sheet for an install or an
/// update, with the state's notice and the one step it offers. A run starts from the sheet's forward button and nowhere else.
struct CaskReviewHost: ViewModifier {
    let cask: CaskState
    /// Homebrew's install counts, for the install review; nil when not read.
    var installs: [String: Int]?

    func body(content: Content) -> some View {
        content.sheet(isPresented: reviewing) { reviewSheet }
    }

    private var icon: @MainActor (String) -> NSImage? { AppsFlows.icon(cask) }

    /// The sheet shows only while a review is open: a run's progress and result are the tile's, and a late dismissal never
    /// closes a finished run before its Done.
    private var reviewing: Binding<Bool> {
        Binding(
            get: { if case .reviewing = cask.flow { true } else { false } },
            set: { if !$0, case .reviewing = cask.flow { cask.close() } })
    }

    @ViewBuilder private var reviewSheet: some View {
        switch cask.subject {
        case .install(let app)?:
            CaskInstallSheet(app: app, preview: cask.installPreview, loading: cask.previewLoading, installs: installs?[app.id],
                             message: sheetMessage, blockedReason: cask.installBlockedReason, canConfirm: cask.canInstall, icon: icon,
                             cancel: { cask.close() }, confirm: { cask.install() })
        case .updates?:
            CaskUpdateSheet(preview: cask.updatePreview, loading: cask.previewLoading, selection: cask.selection, message: sheetMessage,
                            blockedReason: cask.updateBlockedReason,
                            reviewAgain: cask.updateBlockedByRunning && !cask.previewLoading ? { cask.reviewAgain() } : nil,
                            canConfirm: cask.canUpdate, icon: icon,
                            toggle: { cask.toggle($0) }, cancel: { cask.close() }, confirm: { cask.update() })
        case nil:
            EmptyView()
        }
    }

    /// The state's notice for the open review, with the one step it offers: a fresh review, or closing to read the list again.
    private var sheetMessage: CaskSheetMessage? {
        guard let notice = cask.message else { return nil }
        switch cask.recovery {
        case .none: return CaskSheetMessage(text: notice.text)
        case .reviewAgain:
            return CaskSheetMessage(text: notice.text, recoveryTitle: CaskCopy.reviewAgain, recover: { cask.reviewAgain() })
        case .listAgain:
            return CaskSheetMessage(text: notice.text, recoveryTitle: CaskCopy.closeAndRefresh) {
                let installing = cask.installApp != nil
                cask.close()
                if installing { cask.loadCatalogue() } else { cask.loadOutdated() }
            }
        }
    }
}

/// The steps an update or install run shares between the Apps screen and the new look's Applications page.
@MainActor enum AppsFlows {
    /// Done: the lists the run changed are read again, and Installed with them in the background, because the shared guard's end does not.
    /// Returns the read of the list the run changed, for a step that must wait for it.
    @discardableResult
    static func finish(cask: CaskState, uninstall: UninstallState) -> Task<Void, Never>? {
        let changed = !(cask.report?.done.isEmpty ?? true)
        let reload = cask.close()
        CaskAppIcons.invalidate()
        if changed { uninstall.list(keepingRows: true) }
        return reload
    }

    /// A row's `Update…`, or a failed row's `Try Again`, pressed while a finished run's result is still on the page: the result closes
    /// as Done closes it, the list is read again, and that app's review opens if it is still outdated. Nothing happens mid-run.
    @discardableResult
    static func updateAfterRun(_ token: String, cask: CaskState, uninstall: UninstallState) -> Task<Void, Never>? {
        guard cask.report != nil, !cask.isExecuting else { return nil }
        let name = cask.updates.first { $0.id == token }?.name ?? token
        let reload = finish(cask: cask, uninstall: uninstall)
        return Task {
            await reload?.value
            if let review = cask.openUpdate([token]) {
                await review.value
                return
            }
            // No review opened: the press is answered. A list that could not be read says so on the page itself.
            if case .failed = cask.outdated { return }
            cask.actions.post(ActionNotice(tone: .info, text: cask.waitReason ?? CaskStateCopy.noUpdateNow(name)))
        }
    }

    /// The icon of an app this Mac really has, nil for the rest (the rows draw a placeholder). An update carries the path the core
    /// gives its cask; the catalogue's bundle identifier covers the other apps. Either must pass `InstalledBundle`.
    static func icon(_ cask: CaskState) -> @MainActor (String) -> NSImage? {
        let paths = Dictionary(cask.updates.compactMap { update in update.appPath.map { (update.id, $0) } }, uniquingKeysWith: { first, _ in first })
        let identifiers = Dictionary(cask.apps.map { ($0.id, $0.bundleId) }, uniquingKeysWith: { first, _ in first })
        return { token in
            CaskAppIcons.bundle(path: paths[token], identifier: identifiers[token] ?? "").map { InstalledAppIcons.icon(for: $0.path) }
        }
    }
}

/// Where an app this Mac really has lives: the core's path when it passes `InstalledBundle`, else the copy Launch Services knows
/// under the bundle identifier that does. Launch Services also lists the Trash, mounted disk images and Caskroom, so every copy
/// is asked for and only an installed one counts. Read once per path or identifier until a run ends. An empty identifier finds
/// nothing: no matching by name.
@MainActor private enum CaskAppIcons {
    private static var bundles: [String: URL?] = [:]

    static func invalidate() { bundles = [:] }

    static func bundle(path: String?, identifier: String) -> URL? {
        if let path, InstalledBundle.accepts(path: path) { return URL(fileURLWithPath: path) }
        guard !identifier.isEmpty else { return nil }
        if let known = bundles[identifier] { return known }
        let found = InstalledBundle.first(of: NSWorkspace.shared.urlsForApplications(withBundleIdentifier: identifier))
        bundles[identifier] = found
        return found
    }
}
