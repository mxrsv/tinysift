import AppKit
import SwiftUI
import TinyEngine

/// Review one app's bundle and leftovers before anything moves, then the run's progress. When the run finishes the Apps
/// screen closes the sheet and its hero shows the result. Cancel is the escape key everywhere; Move has no key
/// equivalent and always asks once more.
struct UninstallReviewSheet: View {
    static let defaultSize = CGSize(width: 760, height: 720)
    static let minimumSize = CGSize(width: 640, height: 560)

    /// The running app's group for a bundle path in the last process list; nil when there is none.
    typealias RunningGroup = @MainActor (String) -> AppGroup?

    let uninstall: UninstallState
    /// Finds the reviewed app's group for the running banner's Quit; none by default, so the banner offers only Check Again.
    var runningGroup: RunningGroup = { _ in nil }
    /// Why the last Quit was refused, in the running banner until the next check (a notice would sit under the sheet).
    @State private var quitRefusal: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch uninstall.phase {
            // Finished only for the moment before the screen closes the sheet: the run shows as complete, never as a report.
            case .executing, .finished: progress
            case .reviewing, .closed: review
            }
        }
        .padding(Theme.Space.s6)
        .frame(minWidth: Self.minimumSize.width, idealWidth: Self.defaultSize.width, maxWidth: .infinity,
               minHeight: Self.minimumSize.height, idealHeight: Self.defaultSize.height, maxHeight: .infinity, alignment: .topLeading)
        .lookSurface(.floating(.sheet))
        .onChange(of: uninstall.previewLoading) { _, loading in if loading { quitRefusal = nil } }
    }

    private var appName: String { uninstall.app?.name ?? "app" }

    // MARK: Review

    @ViewBuilder private var review: some View {
        UninstallSheetHeader(path: uninstall.app?.path, title: "Uninstall \(appName)",
                             text: "Choose what moves to the Trash. Everything stays recoverable until you empty the Trash; nothing is deleted here.")
        banners
        if uninstall.previewLoading {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Checking \(appName) and the files it leaves behind…").foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let preview = uninstall.preview {
            groups(preview)
        } else {
            Spacer(minLength: 0)
        }
        footer
    }

    @ViewBuilder private var banners: some View {
        if let preview = uninstall.preview {
            switch preview.runState {
            case .running:
                banner(quitRefusal ?? UninstallCopy.running(appName), symbol: "exclamationmark.triangle", checkAgain: true,
                       quit: uninstall.app.flatMap { runningGroup($0.path) })
            case .unknown(let detail): banner(UninstallCopy.runStateUnknown(appName, detail: detail), symbol: "questionmark.circle.fill", checkAgain: true)
            case .notRunning: EmptyView()
            }
            if !preview.leftoversSearched {
                banner(UninstallCopy.leftoversNotSearched(preview.leftoversSkippedReason), symbol: "magnifyingglass", checkAgain: false)
            }
        }
        if let message = uninstall.message {
            banner(message.text, symbol: "exclamationmark.triangle", checkAgain: false, recovery: uninstall.recovery)
        }
    }

    private func banner(_ text: String, symbol: String, checkAgain: Bool, recovery: UninstallState.Recovery = .none,
                        quit group: AppGroup? = nil) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(Theme.warning.text).accessibilityHidden(true)
            Text(text).font(.scaled(.caption)).foregroundStyle(Theme.warning.text).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 8)
            if let group {
                // The one Quit path (UR-X1): it asks through the app's confirmation; once the app has quit, the review checks again.
                Button(AppQuitLabel.title(for: appName)) { quit(group) }
                    .buttonStyle(PillButtonStyle()).disabled(uninstall.previewLoading || uninstall.actions.blocker != nil)
                    .help(AppQuitLabel.spoken(for: appName))
            }
            if checkAgain || recovery == .reviewAgain {
                Button(checkAgain ? "Check Again" : "Review Again") { uninstall.requestPreview(keepingMessage: false) }
                    .buttonStyle(PillButtonStyle()).disabled(uninstall.previewLoading)
            } else if recovery == .listAgain {
                Button("Close and Refresh") { uninstall.close(); uninstall.list() }.buttonStyle(PillButtonStyle())
            }
        }
        .padding(Theme.Space.s3).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warning.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        .accessibilityElement(children: .contain)
    }

    private func quit(_ group: AppGroup) {
        Task {
            switch await AppQuitControl.quit(group, actions: uninstall.actions) {
            case .declined, .blocked: break
            case .refused(let why): quitRefusal = why
            case .gone, .stillOpen, .unconfirmed: uninstall.requestPreview(keepingMessage: false)
            }
        }
    }

    private func groups(_ preview: FfiUninstallPreview) -> some View {
        let locked = preview.runState != .notRunning
        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.s5) {
                ForEach(UninstallCopy.Group.allCases, id: \.self) { group in
                    let items = preview.items.filter { UninstallCopy.group(of: $0) == group }
                    if !items.isEmpty { UninstallReviewGroup(group: group, items: items, uninstall: uninstall, locked: locked) }
                }
            }
            .padding(.trailing, 6)
        }
        .frame(maxHeight: .infinity)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let preview = uninstall.preview {
                VStack(alignment: .leading, spacing: Theme.Space.s1) {
                    Text(UninstallCopy.selectionSummary(count: uninstall.selection.count, bytes: uninstall.selectedBytes))
                        .font(.scaled(.body, .title, today: .bold, lookV2: false)).monospacedDigit()
                    let data = preview.items.filter { $0.ownership == .data }
                    Text(UninstallCopy.selectionCaption(dataSelected: data.filter { uninstall.selection.contains($0.itemId) }.count,
                                                        hasData: !data.isEmpty, expires: uninstall.expiresAt))
                        .font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                    // A running or unknown app is explained in the banner above.
                    if preview.runState == .notRunning, let blocked = uninstall.moveBlockedReason {
                        Label(blocked, systemImage: "lock.shield").font(.scaled(.caption)).foregroundStyle(Theme.warning.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .lookSurface(.card(.well), in: RoundedRectangle(cornerRadius: Theme.Radius.group))
            }
            FinderConsentNote()
            ReviewSheetFooter(moveTitle: UninstallCopy.moveTitle(uninstall.selection.count), canMove: uninstall.canMove,
                              cancel: { uninstall.close() }, move: confirm)
        }
    }

    private func confirm() {
        guard let copy = uninstall.requestMove(), let previewId = uninstall.pendingConfirmation else { return }
        ConfirmDialog.confirmMove(copy, unavailable: { uninstall.confirmationUnavailable(previewId) },
                                      finish: { uninstall.finishConfirmation($0, previewId: previewId) })
    }

    // MARK: Progress

    @ViewBuilder private var progress: some View {
        let update = uninstall.progress
        let total = max(update?.total ?? UInt64(uninstall.executedItems.count), 1)
        let done = uninstall.phase == .finished ? total : min(update?.completed ?? 0, total)
        UninstallSheetHeader(path: uninstall.app?.path, title: "Moving to the Trash", text: progressLine(update, done: done, total: total))
        ProgressView(value: Double(done), total: Double(total)).progressViewStyle(.linear).accessibilityLabel("Uninstall progress")
        Spacer(minLength: 0)
        HStack {
            Button(uninstall.stopping ? "Stopping…" : "Stop") { uninstall.stop() }.buttonStyle(PillButtonStyle()).keyboardShortcut(.cancelAction)
                .disabled(uninstall.phase != .executing || uninstall.stopping)
            Text("Stopping finishes the current item; the rest are not attempted.").font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
            Spacer()
        }
    }

    private func progressLine(_ update: FfiProgress?, done: UInt64, total: UInt64) -> String {
        let current = update.map(\.message).flatMap { $0.hasPrefix("/") ? ($0 as NSString).lastPathComponent : nil }
            ?? uninstall.executedItems.first.map { ($0.path as NSString).lastPathComponent } ?? appName
        return "Checking \(current) again before it moves… \(done) of \(total) done"
    }
}

/// The app's icon beside the sheet's title and one line under it.
struct UninstallSheetHeader: View {
    let path: String?
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(nsImage: path.map(InstalledAppIcons.icon) ?? NSImage(named: NSImage.applicationIconName) ?? NSImage())
                .resizable().frame(width: 44, height: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(title).font(.scaled(.title, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Text(text).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
